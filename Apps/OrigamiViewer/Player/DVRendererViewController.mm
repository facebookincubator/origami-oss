/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#import "DVRendererViewController.h"

#import <algorithm>
#import <initializer_list>
#import <map>
#import <memory>
#import <optional>

#import <sys/utsname.h>

#import <Common/DDocument.h>
#import <Common/DFontManager.h>
#import <Common/NSURL+OrigamiDocument.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DiamondPreferences/DEPreferences.h>
#import <EngineBridge/DEEngineBridge.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Log/DLog.h>
#import <Model/DEFileMetadata.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Renderer/DRAbstractTouch.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DREvaluator.h>
#import <Renderer/DRGameController.h>
#import <Renderer/DRRenderStateInspector.h>
#import <Renderer/DRRenderer.h>
#import <Renderer/DRRendererEngineBridge.h>
#import <Renderer/DRRendererFactory.h>
#import <Renderer/KeyEventManagerImpl.h>
#import <RendererBase/DRMediaManager.h>
#import <Utils/CGGeometry+DAdditions.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSFileWrapper+PathDictionary.h>
#import <Utils/NSURL+TempDirectory.h>

#import <DeviceClient/IDeviceClientFactory.h>
#import <DeviceClient/motion/IMotionManager.h>
#import <Engine/core/engine.h>
#import <EngineAPI/basic_message_channel.h>
#import <diamond/ViewerCore/DVDeviceFallbackInfo.h>
#import <diamond/dispatch/QueueApple.h>
#import <diamond/foundation/content_mode.h>
#import <diamond/foundation/device_info_generated.h>
#import <diamond/text/DTParseFont.h>

#import "DVPlayerMenu.h"
#import "DVRendererViewController+Mirroring.h"
#import "DVPrototypeFiles.h"
#import "DVSoftKeyboardAnimator.h"

NS_ASSUME_NONNULL_BEGIN

using namespace diamond;
using namespace diamond::engine;
using namespace diamond::client;
using namespace diamond::client::input::apple;

namespace {

// Information about the prototype's screen.
struct DVPrototypeScreenInfo {
  CGSize size;
  CGFloat scale;
};

// Information about the prototype's device.
struct DVPrototypeDeviceInfo {
  DeviceType type;
  DevicePlatform platform;
};

BOOL DVShouldUpdateEditorSize(const std::optional<DVPrototypeDeviceInfo> &deviceInfo)
{
  if (!deviceInfo.has_value()) {
    // Without enough information, keep the old behavior.
    return YES;
  }
  const DevicePlatform platform = deviceInfo->platform;
  const DeviceType type = deviceInfo->type;
  return ((platform == DevicePlatform::iOS || platform == DevicePlatform::Android) &&
          (type == DeviceType::tablet || type == DeviceType::phone));
}

BOOL DVDeviceTypeIsPortrait(DeviceType type)
{
  switch (type) {
    case DeviceType::phone:
    case DeviceType::watch:
      return YES;
    case DeviceType::computer:
    case DeviceType::tablet:
    case DeviceType::tv:
    case DeviceType::window:
      return NO;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DeviceType, type);
  }
}

/// The screen rect in portrait, in points (rounded, as Display Zoom can yield fractional points).
CGRect DVDefaultScreenRect(UIScreen *screen)
{
  const CGRect nativeBounds = screen.nativeBounds;
  const CGFloat scale = screen.nativeScale;
  return (CGRect) {
    .origin = CGPointZero,
    .size =
      (CGSize) {
        .width = std::ceil(nativeBounds.size.width / scale),
        .height = std::ceil(nativeBounds.size.height / scale),
      },
  };
}

std::optional<DevicePlatform> DVDevicePlatformFromString(NSString *_Nullable platformString)
{
  if (platformString == nil) {
    return std::nullopt;
  }
  const auto value = diamond::fromNSString(platformString);
  for (short i = static_cast<short>(DevicePlatform::MIN); i <= static_cast<short>(DevicePlatform::MAX); i++) {
    const auto platform = static_cast<DevicePlatform>(i);
    if (value == EnumNameDevicePlatform(platform)) {
      return platform;
    }
  }
  return std::nullopt;
}

std::optional<DeviceType> DVDeviceTypeFromString(NSString *_Nullable typeString)
{
  if (typeString == nil) {
    return std::nullopt;
  }
  const auto value = diamond::fromNSString(typeString);
  for (short i = static_cast<short>(DeviceType::MIN); i <= static_cast<short>(DeviceType::MAX); i++) {
    const auto type = static_cast<DeviceType>(i);
    if (value == EnumNameDeviceType(type)) {
      return type;
    }
  }
  return std::nullopt;
}

UIKeyboardType DVKeyboardType(const KeyboardType keyboardType)
{
  switch (keyboardType) {
    case KeyboardType::Default:
      return UIKeyboardTypeDefault;
    case KeyboardType::ASCIICapable:
      return UIKeyboardTypeASCIICapable;
    case KeyboardType::NumbersAndPunctuation:
      return UIKeyboardTypeNumbersAndPunctuation;
    case KeyboardType::URL:
      return UIKeyboardTypeURL;
    case KeyboardType::NumberPad:
      return UIKeyboardTypeNumberPad;
    case KeyboardType::PhonePad:
      return UIKeyboardTypePhonePad;
    case KeyboardType::NamePhonePad:
      return UIKeyboardTypeNamePhonePad;
    case KeyboardType::EmailAddress:
      return UIKeyboardTypeEmailAddress;
    case KeyboardType::DecimalPad:
      return UIKeyboardTypeDecimalPad;
    case KeyboardType::Twitter:
      return UIKeyboardTypeTwitter;
    case KeyboardType::WebSearch:
      return UIKeyboardTypeWebSearch;
    case KeyboardType::ASCIICapableNumberPad:
      return UIKeyboardTypeASCIICapableNumberPad;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(KeyboardType, keyboardType);
  }
}

UIKeyboardAppearance DVKeyboardAppearance(const KeyboardTheme theme)
{
  switch (theme) {
    case KeyboardTheme::Default:
      return UIKeyboardAppearanceDefault;
    case KeyboardTheme::Light:
      return UIKeyboardAppearanceLight;
    case KeyboardTheme::Dark:
      return UIKeyboardAppearanceDark;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(KeyboardTheme, theme);
  }
}

DeviceOrientation DVDeviceOrientation(UIDeviceOrientation orientation, DeviceOrientation current)
{
  switch (orientation) {
    case UIDeviceOrientationPortrait:
      return DeviceOrientation::DevicePortrait;
    case UIDeviceOrientationLandscapeLeft:
      return DeviceOrientation::DeviceLandscapeLeft;
    case UIDeviceOrientationLandscapeRight:
      return DeviceOrientation::DeviceLandscapeRight;
    case UIDeviceOrientationPortraitUpsideDown:
      return DeviceOrientation::DevicePortraitUpsideDown;
    case UIDeviceOrientationFaceUp:
    case UIDeviceOrientationFaceDown:
    case UIDeviceOrientationUnknown:
    default:
      // Face up/down keep the previous orientation.
      return current;
  }
}

} // namespace

@interface DVRendererViewController () <DRRendererDelegate,
                                        DRRendererTextInputDelegate,
                                        DRGameControllerDelegate,
                                        DVPlayerMenuDelegate,
                                        UITextFieldDelegate>
@property (nonatomic, readwrite, assign) DeviceOrientation deviceOrientation;
@property (nonatomic, readonly, assign) BOOL defaultDeviceOrientationIsPortrait;
@property (nonatomic, readonly, assign) BOOL currentDeviceOrientationIsPortrait;
@property (nonatomic, readonly, assign) BOOL prototypeSupportsCurrentDeviceOrientation;
@end

@implementation DVRendererViewController {
  RendererServerChannel::Ptr _localEngineChannel;
  RendererClientChannel::Ptr _localRendererClientChannel;

  DEEngineBridge *_Nullable _engineBridge; // Only set when using the local engine
  DRRendererEngineBridge *_Nullable _rendererEngineBridge;
  DREvaluator *_Nullable _evaluator;
  DRRenderer *_Nullable _renderer;

  std::map<engine::ID, double> _touchIDToStartTime;
  NSDictionary<NSNumber *, NSArray<DEPatchIndexPathModel *> *> *_Nullable _hitResultsForTouches;

  NSURL *_cacheDirectoryURL;
  NSURL *_Nullable _temporaryBundleURL;

  // Registers the prototype's embedded fonts for the lifetime of this view controller.
  DFontManager *_Nullable _fontManager;
  // Font files arriving chunk by chunk over the mirroring channel, keyed by file name.
  NSMutableDictionary<NSString *, NSFileHandle *> *_mirroredFontHandles;

  // Text input
  PatchIndexPath _editingTextLayerPath;
  UITextField *_Nullable _textField;
  DVSoftKeyboardAnimator *_Nullable _softKeyboardAnimator;
  UIView *_Nullable _fakeSoftKeyboardView;
  CGFloat _viewerScale;

  DeviceOrientation _deviceOrientation;
  InterfaceOrientation _interfaceOrientation;
  InterfaceOrientationMask _supportedInterfaceOrientations;
  InterfaceOrientationMask _supportedInterfaceOrientationsRaw; // before filtering unsupported device orientations
  DeviceOrientationMask _supportedDeviceOrientations;
  UIInterfaceOrientationMask _uiSupportedInterfaceOrientations;

  DRGameController *_Nullable _gameController;

  std::optional<DVPrototypeScreenInfo> _prototypeScreenInfo;
  std::optional<DVPrototypeDeviceInfo> _prototypeDeviceInfo;

  CGRect _deviceDefaultScreenRect;
  CGRect _deviceCurrentScreenRect;
  CGSize _defaultScreenSize;

  BOOL _prototypeDiffersFromDevice;
  BOOL _shownTips;

  NSString *_deviceIdentifier;
  UIActivityIndicatorView *_loadingIndicator;

  std::shared_ptr<DeviceClient> _deviceClient;
  std::shared_ptr<KeyEventManagerImpl> _keyEventManager;
}

- (void)_setUp
{
  struct utsname systemInfo;
  uname(&systemInfo);
  _deviceIdentifier = [NSString stringWithCString:systemInfo.machine encoding:NSUTF8StringEncoding] ?: @"";

  _cacheDirectoryURL = [NSURL randomTempDirWithError:nil] ?: [NSURL fileURLWithPath:NSTemporaryDirectory()];
  _mirroredFontHandles = [NSMutableDictionary dictionary];

  [[UIDevice currentDevice] beginGeneratingDeviceOrientationNotifications];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(_orientationChanged:)
                                               name:UIDeviceOrientationDidChangeNotification
                                             object:nil];

  _deviceOrientation = DVDeviceOrientation(UIDevice.currentDevice.orientation, DeviceOrientation::DevicePortrait);
  _supportedDeviceOrientations = DeviceOrientationAllMask;

  // Match DRRenderer's defaults so its first updates are processed.
  _interfaceOrientation = InterfaceOrientationInvalid;
  _supportedInterfaceOrientationsRaw = InterfaceOrientationMask::NONE;
  [self _updateSupportedInterfaceOrientations];

  _displayStyle = DVRendererDisplayStyleDeviceNative;
  _deviceDefaultScreenRect = DVDefaultScreenRect(self._screen);
  _deviceCurrentScreenRect = self._screen.bounds;
  _viewerScale = 1.0;

  self.modalPresentationStyle = UIModalPresentationFullScreen;
}

- (instancetype)initWithPrototypeAtURL:(NSURL *)url
{
  self = [super initWithNibName:nil bundle:nil];
  if (!self) {
    return self;
  }
  [self _setUp];
  _prototypeURL = [url copy];
  [self _loadPrototypeAtURL:url];
  return self;
}

- (instancetype)initWithRemoteEngineBridge:(DRRendererEngineBridge *)bridge
{
  self = [super initWithNibName:nil bundle:nil];
  if (!self) {
    return self;
  }
  [self _setUp];
  _isMirroring = YES;
  auto __weak weakSelf = self;
  [self _createRendererWithBridge:bridge
                           remote:YES
                       completion:^(DRRenderer *_Nullable renderer) {
                         [weakSelf _didCreateRemoteRenderer:renderer];
                       }];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [[UIDevice currentDevice] endGeneratingDeviceOrientationNotifications];
  [[NSFileManager defaultManager] removeItemAtURL:_cacheDirectoryURL error:nil];
  if (_temporaryBundleURL) {
    [[NSFileManager defaultManager] removeItemAtURL:_temporaryBundleURL error:nil];
  }
}

/// The screen showing the player; the main screen until the view is in a window.
- (UIScreen *)_screen
{
  return self.viewIfLoaded.window.windowScene.screen ?: UIScreen.mainScreen;
}

- (BOOL)prefersStatusBarHidden
{
  return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden
{
  return YES;
}

- (BOOL)canBecomeFirstResponder
{
  return YES;
}

#pragma mark - Loading

- (void)_loadPrototypeAtURL:(NSURL *)url
{
  _engineBridge = [DEEngineBridge newForExecution];
  [_engineBridge setFrameRate:[DRDisplayLink sharedDisplayLink].frameRate completion:nullptr];

  const auto &rendererBridge = _engineBridge.engine->rendererBridgeForEvaluatorID(DefaultEvaluatorID);
  _localEngineChannel = std::make_shared<RendererServerChannel>();
  auto engineCallbackQueue = diamond::dispatch::QueueApple::create(
    "com.origami.viewer.engine.callback", diamond::dispatch::IQueue::Type::Serial, {.marked = true});
  _localRendererClientChannel = std::make_shared<RendererClientChannel>(engineCallbackQueue);
  _localEngineChannel->connect(_localRendererClientChannel);
  _localRendererClientChannel->connect(_localEngineChannel);
  rendererBridge->addChannel(_localEngineChannel);

  _rendererEngineBridge = [[DRRendererEngineBridge alloc] initWithChannel:_localRendererClientChannel
                                                              engineQueue:_engineBridge.engineQueue
                                                      engineCallbackQueue:engineCallbackQueue];

  auto __weak weakSelf = self;
  [self _createRendererWithBridge:_rendererEngineBridge
                           remote:NO
                       completion:^(DRRenderer *_Nullable renderer) {
                         [weakSelf _didCreateLocalRenderer:renderer];
                       }];
}

- (void)_didCreateLocalRenderer:(nullable DRRenderer *)renderer
{
  if (renderer == nil || _prototypeURL == nil) {
    return;
  }
  _renderer = renderer;
  [self _attachRendererView];
  [self _finishLoadingPrototypeAtURL:_prototypeURL];
}

- (void)_didCreateRemoteRenderer:(nullable DRRenderer *)renderer
{
  if (renderer == nil) {
    return;
  }
  _renderer = renderer;
  [self _attachRendererView];
}

- (void)_finishLoadingPrototypeAtURL:(NSURL *)fileURL
{
  // `.origami` files are zipped bundles; the engine reads the unzipped `.diamond` bundle.
  BOOL isTemporary = NO;
  NSError *bundleError = nil;
  NSURL *const bundleURL = [fileURL origamiFileURL:&isTemporary error:&bundleError];
  if (bundleURL == nil) {
    [self _showLoadingError:bundleError];
    return;
  }
  if (isTemporary) {
    _temporaryBundleURL = bundleURL;
  }

  // Tell the engine about the cache before it deserializes, so it can copy resources there.
  [_engineBridge setResourceCachePath:_cacheDirectoryURL completion:NULL];

  // Register embedded fonts so text renders with them (they win over installed fonts of the same name).
  [DDocument copyEmbeddedFontsFromBundleURL:bundleURL toCacheDirectory:_cacheDirectoryURL error:nil];
  NSURL *const fontsDirectoryURL = [_cacheDirectoryURL URLByAppendingPathComponent:DDocumentFontsPath isDirectory:YES];
  if (fontsDirectoryURL) {
    _fontManager = [[DFontManager alloc] initWithFontsDirectoryURL:fontsDirectoryURL];
    [_fontManager registerEmbeddedFonts];
  }

  NSFileWrapper *const fileWrapper = [[NSFileWrapper alloc] initWithURL:bundleURL options:0 error:NULL];
  NSDictionary *const serialized = [fileWrapper recursiveTransformToSerializedWithBaseURL:bundleURL];

  [self _setLoading:YES];

  auto __weak weakSelf = self;
  [_engineBridge loadFromSerializedRepresentation:serialized
                                     documentType:nil
                                      resetOnLoad:YES
                     additionalForcedUpgradeBlock:nil
                                   withCompletion:^(DEFileMetadata *fileMetadata,
                                                    DEComposition *composition,
                                                    DEDeviceInfo *device,
                                                    DIdentifierDictionary<DEValue *> *rootValues,
                                                    DIdentifierDictionary<DEResourceInfo *> *rootResources,
                                                    NSDictionary<NSString *, DEComponentAndValues *> *components,
                                                    NSDictionary<NSString *, DEStyledSystemInfo *> *systemStyles,
                                                    NSDictionary<id, id> *_Nullable oldEditorData,
                                                    NSArray<NSError *> *_Nullable warnings,
                                                    NSError *_Nullable error) {
                                     [weakSelf _didLoadPrototypeWithEditorData:oldEditorData error:error];
                                   }];
}

- (void)_didLoadPrototypeWithEditorData:(nullable NSDictionary<id, id> *)editorData error:(nullable NSError *)error
{
  if (error != nil) {
    auto __weak weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      [weakSelf _showLoadingError:error];
    });
    return;
  }

  NSString *const deviceKey = DESafeString(editorData[@"selectedDevice"]);
  NSNumber *const screenScaleNumber = DESafeNumber(editorData[@"selectedScreenScale"]);
  const CGFloat screenScale = (screenScaleNumber != nil) ? screenScaleNumber.doubleValue : 0.0;
  CGSize screenSize = CGSizeZero;
  if (NSArray<id> *size = DESafeArray(editorData[@"selectedScreenSize"])) {
    NSNumber *const width = size.count > 0 ? DESafeNumber(size[0]) : @(0.0);
    NSNumber *const height = size.count > 1 ? DESafeNumber(size[1]) : @(0.0);
    screenSize = CGSizeMake(width.doubleValue, height.doubleValue);
  }

  [self _updatePrototypeWithDeviceKey:deviceKey
                           screenSize:screenSize
                          screenScale:screenScale
                       devicePlatform:DVDevicePlatformFromString(DESafeString(editorData[@"selectedPlatform"]))
                           deviceType:DVDeviceTypeFromString(DESafeString(editorData[@"selectedType"]))
                      onPrototypeLoad:YES];
}

- (void)_showLoadingError:(nullable NSError *)error
{
  [self _setLoading:NO];
  NSString *const title = error.localizedDescription ?: NSLocalizedString(@"Could not open the prototype", nil);
  UIAlertController *const alert = [UIAlertController alertControllerWithTitle:title
                                                                       message:error.localizedRecoverySuggestion
                                                                preferredStyle:UIAlertControllerStyleAlert];
  auto __weak weakSelf = self;
  [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"OK", nil)
                                            style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *action) {
                                            [weakSelf _requestExit];
                                          }]];
  [self _presentWhenVisible:alert];
}

- (void)_createRendererWithBridge:(DRRendererEngineBridge *)bridge
                           remote:(BOOL)remote
                       completion:(void (^)(DRRenderer *_Nullable renderer))completion
{
  _deviceClient = IDeviceClientFactory::createDeviceClient(DeviceClientType::Viewer, nullptr);
  _keyEventManager = std::dynamic_pointer_cast<KeyEventManagerImpl>(_deviceClient->keyEventManager());
  _evaluator = [[DREvaluator alloc] initWithRendererBridge:bridge deviceClient:_deviceClient];
  _evaluator.selfishlyUtilizeEngineForFPS = YES;
  _evaluator.isRemote = remote;

  NSURL *const cacheDirectoryURL = _cacheDirectoryURL;
  auto __weak weakSelf = self;
  [DRRendererFactory createRendererOfClass:[DRRendererFactory preferredRendererClass]
                             withEvaluator:_evaluator
                                completion:^(DRRenderer *_Nullable renderer) {
                                  renderer.delegate = weakSelf;
                                  renderer.textInputDelegate = weakSelf;
                                  renderer.shouldHandleMediaPlaybackAndCapture = YES;
                                  renderer.mediaManager.cacheDirectoryURL = cacheDirectoryURL;
                                  // The screen size depends on the device, the display style and the orientation.
                                  renderer.forceScreenSizeOnRootLayer = YES;
                                  completion(renderer);
                                }];

  const auto deviceClient = _deviceClient;
  const auto orientation = _deviceOrientation;
  const auto interfaceOrientation = _interfaceOrientation;
  const BOOL updateEditorSize = DVShouldUpdateEditorSize(_prototypeDeviceInfo);
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    if (updateEditorSize) {
      input.deviceOrientation = orientation;
      input.interfaceOrientation = interfaceOrientation;
    }
    if (const auto motionManager = deviceClient->motionManager()) {
      input.motionManager = motionManager->weak_from_this();
    }
    if (const auto headphoneMotionManager = deviceClient->headphoneMotionManager()) {
      input.headphoneMotionManager = headphoneMotionManager->weak_from_this();
    }
  }];
}

#pragma mark - Views

- (void)loadView
{
  UIView *const root = [[UIView alloc] initWithFrame:self._screen.bounds];
  root.multipleTouchEnabled = YES;
  root.backgroundColor = UIColor.blackColor;

  if (DEPreferences.multiFingerTapToExitEnabled) {
    UITapGestureRecognizer *const tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                action:@selector(_exitTapTriggered:)];
    tap.numberOfTouchesRequired = std::max<NSUInteger>(2, DEPreferences.numberOfTouchesRequiredToExitPrototype);
    tap.cancelsTouchesInView = NO;
    [root addGestureRecognizer:tap];
  }

  // A fake view animated along with the real keyboard tells the engine about the keyboard animation.
  _fakeSoftKeyboardView = [[UIView alloc] initWithFrame:CGRectMake(0, root.bounds.size.height + 1000., 1, 1)];
  _fakeSoftKeyboardView.backgroundColor = UIColor.clearColor;
  _softKeyboardAnimator = [DVSoftKeyboardAnimator animatorWithView:_fakeSoftKeyboardView];
  [root addSubview:_fakeSoftKeyboardView];

  _loadingIndicator =
    [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
  _loadingIndicator.color = UIColor.whiteColor;
  _loadingIndicator.hidesWhenStopped = YES;
  _loadingIndicator.translatesAutoresizingMaskIntoConstraints = NO;
  [root addSubview:_loadingIndicator];
  [NSLayoutConstraint activateConstraints:@[
    [_loadingIndicator.centerXAnchor constraintEqualToAnchor:root.centerXAnchor],
    [_loadingIndicator.centerYAnchor constraintEqualToAnchor:root.centerYAnchor],
  ]];

  self.view = root;
  [self registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ] withAction:@selector(_updateAppearance)];
  [self _attachRendererView];
}

- (void)_attachRendererView
{
  if (!self.isViewLoaded || _renderer == nil || _renderer.outputView.superview == self.view) {
    return;
  }
  UIView *const outputView = _renderer.outputView;
  outputView.userInteractionEnabled = _renderer.outputViewSupportsNativeInteraction;
  outputView.accessibilityIdentifier = @"OrigamiPrototype";
  [self.view insertSubview:outputView atIndex:0];
  [self _updateRendererView];
}

- (void)_setLoading:(BOOL)loading
{
  if (loading) {
    [_loadingIndicator startAnimating];
  } else {
    [_loadingIndicator stopAnimating];
  }
}

- (void)viewWillAppear:(BOOL)animated
{
  [super viewWillAppear:animated];
  if (DEPreferences.multiFingerTapToExitEnabled) {
    UIAccessibilityRegisterGestureConflictWithZoom();
  }
  [UIApplication sharedApplication].idleTimerDisabled = YES;
  _gameController = [[DRGameController alloc] initWithDelegate:self];
  [_gameController startListeningGameControllerEvents];
  [self _updateAppearance];

  NSNotificationCenter *const center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(_appMovedToBackground:)
                 name:UIApplicationDidEnterBackgroundNotification
               object:nil];
  [center addObserver:self
             selector:@selector(_appCameToForeground:)
                 name:UIApplicationWillEnterForegroundNotification
               object:nil];
}

- (void)viewDidAppear:(BOOL)animated
{
  [super viewDidAppear:animated];
  [self becomeFirstResponder];
  [self _updateDeviceCurrentScreenRect];
}

- (void)viewWillDisappear:(BOOL)animated
{
  [super viewWillDisappear:animated];
  NSNotificationCenter *const center = [NSNotificationCenter defaultCenter];
  [center removeObserver:self name:UIApplicationDidEnterBackgroundNotification object:nil];
  [center removeObserver:self name:UIApplicationWillEnterForegroundNotification object:nil];
}

- (void)viewWillTransitionToSize:(CGSize)size
       withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
  [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
  auto __weak weakSelf = self;
  [coordinator
    animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
      [weakSelf _updateDeviceCurrentScreenRect];
    }
                    completion:nil];
}

- (void)_updateDeviceCurrentScreenRect
{
  const CGRect rect = self.view.window ? self.view.window.bounds : self._screen.bounds;
  if (!CGRectEqualToRect(_deviceCurrentScreenRect, rect)) {
    _deviceCurrentScreenRect = rect;
    [self _updateRendererScreenSizeAndScale];
  }
}

- (void)_appMovedToBackground:(NSNotification *)notification
{
  [_engineBridge setPaused:YES completion:nil];
}

- (void)_appCameToForeground:(NSNotification *)notification
{
  [_engineBridge setPaused:NO completion:nil];
}

- (void)_updateAppearance
{
  const DeviceAppearance appearance = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark
    ? DeviceAppearance::Dark
    : DeviceAppearance::Light;
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.appearance = appearance;
  }];
}

#pragma mark - Public

- (void)closePrototype
{
  [_renderer stopRunning];
  _renderer = nil;
  [UIApplication sharedApplication].idleTimerDisabled = NO;
  [_gameController stopListeningGameControllerEvents];
  _gameController = nil;
  if (_localEngineChannel) {
    _localEngineChannel->disconnect();
  }
  if (_localRendererClientChannel) {
    _localRendererClientChannel->disconnect();
  }
}

- (void)restartPrototype
{
  [_engineBridge restartEngine:NULL];
}

- (void)setDisplayStyle:(DVRendererDisplayStyle)displayStyle
{
  DSetterReturnIfSameValue(_displayStyle, displayStyle);
  _displayStyle = displayStyle;
  [self _updateRendererScreenSizeAndScale];
}

- (void)showOptionsMenu
{
  if (self.presentedViewController != nil) {
    return;
  }
  UIAlertController *const menu = [DVPlayerMenu menuWithDelegate:self
                                                     isMirroring:_isMirroring
                                                        canScale:_prototypeDiffersFromDevice
                                                        canShare:_prototypeURL != nil];
  [self _presentPopover:menu];
}

- (void)_requestExit
{
  [self.delegate playerViewControllerDidRequestExit:self];
}

#pragma mark - Exit gestures, tips

- (void)_exitTapTriggered:(UITapGestureRecognizer *)recognizer
{
  [self showOptionsMenu];
}

- (void)motionEnded:(UIEventSubtype)motion withEvent:(nullable UIEvent *)event
{
  if (motion == UIEventSubtypeMotionShake && DEPreferences.rageShakeEnabled) {
    [self showOptionsMenu];
    return;
  }
  [super motionEnded:motion withEvent:event];
}

- (void)_showTipsIfNeeded
{
  if (_shownTips || _isMirroring) {
    return;
  }
  _shownTips = YES;
  if (NSProcessInfo.processInfo.lowPowerModeEnabled) {
    UIAlertController *const alert = [UIAlertController
      alertControllerWithTitle:NSLocalizedString(@"Low Power Mode", nil)
                       message:
                         NSLocalizedString(
                           @"Low Power Mode is on, which may cause animations to run slowly. You can turn it off in Settings.",
                           nil)
                preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"OK", nil)
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self _presentWhenVisible:alert];
    return;
  }
  if (!DEPreferences.showInformationBeforeOpeningPrototype) {
    return;
  }
  const BOOL shake = DEPreferences.rageShakeEnabled;
  const BOOL tap = DEPreferences.multiFingerTapToExitEnabled;
  NSString *title;
  NSString *message = NSLocalizedString(@"You can change this in Settings.", nil);
  if (tap) {
    NSString *const format = shake
      ? NSLocalizedString(@"To exit the prototype, shake your device or tap with %lu fingers.", nil)
      : NSLocalizedString(@"To exit the prototype, tap with %lu fingers.", nil);
    const NSUInteger fingers = std::max<NSUInteger>(2, DEPreferences.numberOfTouchesRequiredToExitPrototype);
    title = [NSString stringWithFormat:format, static_cast<unsigned long>(fingers)];
  } else if (shake) {
    title = NSLocalizedString(@"To exit the prototype, shake your device.", nil);
  } else {
    title = NSLocalizedString(@"To exit the prototype, quit and reopen Viewer.", nil);
    message = NSLocalizedString(@"Both exit gestures are turned off. You can change this in Settings.", nil);
  }
  UIAlertController *const alert = [UIAlertController alertControllerWithTitle:title
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Don't show this again", nil)
                                            style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *action) {
                                            DEPreferences.showInformationBeforeOpeningPrototype = NO;
                                          }]];
  [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"OK", nil)
                                            style:UIAlertActionStyleCancel
                                          handler:nil]];
  [self _presentWhenVisible:alert];
}

- (void)_presentWhenVisible:(UIViewController *)controller
{
  if (self.view.window == nil || self.presentedViewController != nil) {
    // Not on screen yet: try again shortly.
    auto __weak weakSelf = self;
    dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf _presentWhenVisible:controller];
      });
    return;
  }
  [self presentViewController:controller animated:YES completion:nil];
}

- (void)_presentPopover:(UIViewController *)controller
{
  UIPopoverPresentationController *const popover = controller.popoverPresentationController;
  popover.sourceView = self.view;
  popover.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
  popover.permittedArrowDirections = 0;
  [self presentViewController:controller animated:YES completion:nil];
}

#pragma mark - DVPlayerMenuDelegate

- (void)playerMenuDidChooseRestart
{
  [self restartPrototype];
}

- (void)playerMenuDidChooseChangeScale
{
  auto __weak weakSelf = self;
  UIAlertController *const menu = [DVPlayerMenu scaleMenuWithCurrentStyle:_displayStyle
                                                                  handler:^(DVRendererDisplayStyle style) {
                                                                    weakSelf.displayStyle = style;
                                                                  }];
  dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf _presentPopover:menu];
  });
}

- (void)playerMenuDidChooseShare
{
  NSURL *const url = _prototypeURL;
  if (url == nil) {
    return;
  }
  NSError *error = nil;
  NSURL *const shareURL = [DVPrototypeFiles shareableURLForPrototypeAtURL:url error:&error];
  if (shareURL == nil) {
    DLogDebug(@"Could not share prototype: %@", error);
    return;
  }
  UIActivityViewController *const share = [[UIActivityViewController alloc] initWithActivityItems:@[ shareURL ]
                                                                            applicationActivities:nil];
  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf _presentPopover:share];
  });
}

- (void)playerMenuDidChooseExit
{
  [self _requestExit];
}

#pragma mark - Orientation

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
  return _uiSupportedInterfaceOrientations;
}

- (void)_orientationChanged:(NSNotification *)notification
{
  self.deviceOrientation = DVDeviceOrientation(UIDevice.currentDevice.orientation, _deviceOrientation);
}

- (void)setDeviceOrientation:(DeviceOrientation)deviceOrientation
{
  DSetterReturnIfSameValue(_deviceOrientation, deviceOrientation);
  if ((_supportedDeviceOrientations & deviceOrientationMask(deviceOrientation)) == DeviceOrientationMask::NONE) {
    return;
  }
  _deviceOrientation = deviceOrientation;
  if (DVShouldUpdateEditorSize(_prototypeDeviceInfo)) {
    [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      input.deviceOrientation = deviceOrientation;
    }];
  }
  [self _updateInterfaceOrientation];
}

- (void)_updateInterfaceOrientation
{
  const InterfaceOrientation interfaceOrientation =
    desiredInterfaceOrientation(_deviceOrientation, _supportedInterfaceOrientations, _interfaceOrientation);
  DSetterReturnIfSameValue(_interfaceOrientation, interfaceOrientation);
  _interfaceOrientation = interfaceOrientation;
  if (!DVShouldUpdateEditorSize(_prototypeDeviceInfo)) {
    return;
  }
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.interfaceOrientation = interfaceOrientation;
  }];
  [self setNeedsUpdateOfSupportedInterfaceOrientations];
  [self _updateRendererScreenSizeAndScale];
}

- (BOOL)defaultDeviceOrientationIsPortrait
{
  if (_prototypeDeviceInfo.has_value()) {
    return DVDeviceTypeIsPortrait(_prototypeDeviceInfo->type);
  }
  if (_prototypeScreenInfo.has_value()) {
    return _prototypeScreenInfo->size.height >= _prototypeScreenInfo->size.width;
  }
  return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone;
}

- (BOOL)currentDeviceOrientationIsPortrait
{
  return _deviceCurrentScreenRect.size.height > _deviceCurrentScreenRect.size.width;
}

- (BOOL)prototypeSupportsCurrentDeviceOrientation
{
  const InterfaceOrientationMask currentMask = self.currentDeviceOrientationIsPortrait
    ? (InterfaceOrientationMask::InterfacePortraitMask | InterfaceOrientationMask::InterfacePortraitUpsideDownMask)
    : (InterfaceOrientationMask::InterfaceLandscapeLeftMask | InterfaceOrientationMask::InterfaceLandscapeRightMask);
  return (_supportedInterfaceOrientations & currentMask) != InterfaceOrientationMask::NONE;
}

- (void)_updateSupportedInterfaceOrientations
{
  UIInterfaceOrientationMask uiMask = 0;
  InterfaceOrientationMask mask = InterfaceOrientationMask::NONE;
  const auto raw = _supportedInterfaceOrientationsRaw;
  const auto device = _supportedDeviceOrientations;

  if (to_underlying(raw & InterfaceOrientationMask::InterfacePortraitMask) &&
      to_underlying(device & DeviceOrientationMask::DevicePortraitMask)) {
    mask = mask | InterfaceOrientationMask::InterfacePortraitMask;
    uiMask |= UIInterfaceOrientationMaskPortrait;
  }
  // Interface landscape left is device landscape right, and the other way around.
  if (to_underlying(raw & InterfaceOrientationMask::InterfaceLandscapeLeftMask) &&
      to_underlying(device & DeviceOrientationMask::DeviceLandscapeRightMask)) {
    mask = mask | InterfaceOrientationMask::InterfaceLandscapeLeftMask;
    uiMask |= UIInterfaceOrientationMaskLandscapeLeft;
  }
  if (to_underlying(raw & InterfaceOrientationMask::InterfaceLandscapeRightMask) &&
      to_underlying(device & DeviceOrientationMask::DeviceLandscapeLeftMask)) {
    mask = mask | InterfaceOrientationMask::InterfaceLandscapeRightMask;
    uiMask |= UIInterfaceOrientationMaskLandscapeRight;
  }
  if (to_underlying(raw & InterfaceOrientationMask::InterfacePortraitUpsideDownMask) &&
      to_underlying(device & DeviceOrientationMask::DevicePortraitUpsideDownMask)) {
    mask = mask | InterfaceOrientationMask::InterfacePortraitUpsideDownMask;
    uiMask |= UIInterfaceOrientationMaskPortraitUpsideDown;
  }

  if (mask != InterfaceOrientationMask::NONE) {
    _supportedInterfaceOrientations = mask;
    _uiSupportedInterfaceOrientations = uiMask;
  } else if (self.defaultDeviceOrientationIsPortrait) {
    // At least one orientation must be supported. Tablets default to device landscape left,
    // which is interface landscape right.
    _supportedInterfaceOrientations = InterfaceOrientationMask::InterfacePortraitMask;
    _uiSupportedInterfaceOrientations = UIInterfaceOrientationMaskPortrait;
  } else {
    _supportedInterfaceOrientations = InterfaceOrientationMask::InterfaceLandscapeRightMask;
    _uiSupportedInterfaceOrientations = UIInterfaceOrientationMaskLandscapeRight;
  }
  [self _updateInterfaceOrientation];
}

#pragma mark - Screen size and scale

- (void)_updatePrototypeWithDeviceKey:(nullable NSString *)deviceKey
                           screenSize:(CGSize)screenSize
                          screenScale:(CGFloat)screenScale
                       devicePlatform:(std::optional<DevicePlatform>)devicePlatform
                           deviceType:(std::optional<DeviceType>)deviceType
                      onPrototypeLoad:(BOOL)onPrototypeLoad
{
  const std::optional<DVDeviceFallbackInfo> fallback =
    DVDeviceFallbackInfoForDeviceKey(deviceKey ? diamond::fromNSString(deviceKey) : std::string());
  if ((!devicePlatform.has_value() || !deviceType.has_value()) && fallback.has_value()) {
    devicePlatform = fallback->devicePlatform;
    deviceType = fallback->deviceType;
  }

  std::optional<DVPrototypeDeviceInfo> deviceInfo;
  if (deviceType.has_value() && devicePlatform.has_value()) {
    deviceInfo = DVPrototypeDeviceInfo {.type = *deviceType, .platform = *devicePlatform};
  }

  if (CGSizeEqualToSize(screenSize, CGSizeZero) && math::FloatIsZero(screenScale)) {
    if (fallback.has_value()) {
      screenSize = diamond::toCGSize(fallback->screenSize);
      screenScale = diamond::toCGFloat(fallback->screenScale);
    }
  } else if (deviceInfo.has_value() && !CGSizeEqualToSize(screenSize, CGSizeZero)) {
    // Some documents store the size flipped; portrait devices are taller than wide.
    const BOOL portrait = DVDeviceTypeIsPortrait(deviceInfo->type);
    if (portrait ? screenSize.width > screenSize.height : screenSize.height > screenSize.width) {
      screenSize = CGSizeRotate(screenSize);
    }
  }

  std::optional<DVPrototypeScreenInfo> screenInfo;
  if (!math::FloatIsZero(screenScale) || !CGSizeEqualToSize(screenSize, CGSizeZero)) {
    screenInfo = DVPrototypeScreenInfo {.size = screenSize, .scale = screenScale};
  }

  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf _applyPrototypeDeviceInfo:deviceInfo screenInfo:screenInfo onPrototypeLoad:onPrototypeLoad];
  });
}

- (void)_applyPrototypeDeviceInfo:(std::optional<DVPrototypeDeviceInfo>)deviceInfo
                       screenInfo:(std::optional<DVPrototypeScreenInfo>)screenInfo
                  onPrototypeLoad:(BOOL)onPrototypeLoad
{
  _prototypeDeviceInfo = deviceInfo;
  _prototypeScreenInfo = screenInfo;
  _deviceDefaultScreenRect = DVDefaultScreenRect(self._screen);

  _supportedInterfaceOrientationsRaw = InterfaceOrientationMask::NONE;
  [self _updateSupportedInterfaceOrientations];

  // Scaling options matter only when the prototype differs from this device.
  if (_prototypeScreenInfo.has_value()) {
    _prototypeDiffersFromDevice = !math::FloatsEqual(_prototypeScreenInfo->scale, self._screen.scale) ||
      !CGSizeEqualToSize(_prototypeScreenInfo->size, _deviceDefaultScreenRect.size);
  }
  _displayStyle = _prototypeDiffersFromDevice ? DVRendererDisplayStyleAspectFit : DVRendererDisplayStyleDeviceNative;
  [self _updateRendererScreenSizeAndScale];

  if (onPrototypeLoad) {
    [self _setLoading:NO];
    [self _showTipsIfNeeded];
  }
  // Safe to call again when the information changes.
  [_renderer startRunning];
}

- (void)_updateRendererScreenSizeAndScale
{
  CGSize screenSize = _deviceCurrentScreenRect.size;
  CGFloat screenScale = self._screen.nativeScale;
  CGSize defaultScreenSize = _deviceDefaultScreenRect.size;

  if (_prototypeScreenInfo.has_value()) {
    switch (_displayStyle) {
      case DVRendererDisplayStyleDeviceNative:
        break;
      case DVRendererDisplayStyleActualSize:
      case DVRendererDisplayStyleAspectFit: {
        const BOOL rotated = self.defaultDeviceOrientationIsPortrait != self.currentDeviceOrientationIsPortrait &&
          self.prototypeSupportsCurrentDeviceOrientation;
        screenSize = rotated ? CGSizeRotate(_prototypeScreenInfo->size) : _prototypeScreenInfo->size;
        screenScale = _prototypeScreenInfo->scale;
        defaultScreenSize = _prototypeScreenInfo->size;
        break;
      }
      default:
        DE_SWITCH_UNEXPECTED_VALUE_REPORT(DVRendererDisplayStyle, _displayStyle);
        break;
    }
  }

  _renderer.screenSize = screenSize;
  _renderer.screenScale = screenScale;
  _defaultScreenSize = defaultScreenSize;
  [self _sendDeviceInfo];

  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf _updateRendererView];
  });
}

- (void)_sendDeviceInfo
{
  if (_engineBridge == nil || _renderer == nil) {
    return;
  }
  const UIEdgeInsets insets = self.view.window.safeAreaInsets;
  const BOOL portrait = self.defaultDeviceOrientationIsPortrait;
  [_engineBridge
     setConfig:ConfigKeys::DEVICE_INFO
         value:engine::Unstructured::Map {
                 {"screenSize", engine::Unstructured::Array {_renderer.screenSize.width, _renderer.screenSize.height}},
                 {"defaultScreenSize",
                  engine::Unstructured::Array {_defaultScreenSize.width, _defaultScreenSize.height}},
                 {"safeArea", engine::Unstructured::Array {insets.top, insets.left, insets.bottom, insets.right}},
                 {"screenScale", _renderer.screenScale},
                 {"deviceCornerRadius", 0.0},
                 {"key", portrait ? "iPhone" : "iPad"},
                 {"displayName", [UIDevice currentDevice].name.UTF8String},
                 {"defaultDeviceOrientation", portrait ? "Portrait" : "LandscapeLeft"},
                 {"deviceIdentifier", _deviceIdentifier.UTF8String},
               }
    completion:NULL];
}

- (void)_updateRendererView
{
  if (_renderer == nil) {
    return;
  }
  CGSize rendererSize = _renderer.screenSize;
  CGAffineTransform transform = CGAffineTransformIdentity;

  if (_prototypeScreenInfo.has_value()) {
    switch (_displayStyle) {
      case DVRendererDisplayStyleDeviceNative:
        rendererSize = _deviceCurrentScreenRect.size;
        _viewerScale = 1.;
        break;
      case DVRendererDisplayStyleAspectFit:
        _viewerScale = diamond::foundation::aspectFitScaleFactor(diamond::fromCGSize(rendererSize),
                                                                 diamond::fromCGSize(_deviceCurrentScreenRect.size));
        transform = CGAffineTransformScale(transform, _viewerScale, _viewerScale);
        break;
      case DVRendererDisplayStyleActualSize:
        _viewerScale = 1.;
        break;
      default:
        DE_SWITCH_UNEXPECTED_VALUE_REPORT(DVRendererDisplayStyle, _displayStyle);
        break;
    }
  }

  UIView *const outputView = _renderer.outputView;
  outputView.transform = CGAffineTransformIdentity;
  outputView.frame = (CGRect) {.size = rendererSize};
  // Centered at the bottom.
  outputView.anchorPoint = (CGPoint) {0.5, 1.};
  outputView.center = (CGPoint) {
    .x = CGRectGetMidX(_deviceCurrentScreenRect),
    .y = CGRectGetHeight(_deviceCurrentScreenRect),
  };
  outputView.transform = transform;
}

#pragma mark - Touches

- (NSArray<DRAbstractTouch *> *)_engineTouches:(NSSet<UITouch *> *)touches
{
  NSArray<UITouch *> *const ordered =
    [[touches allObjects] sortedArrayUsingComparator:^NSComparisonResult(UITouch *t1, UITouch *t2) {
      const double s1 = self->_touchIDToStartTime[t1.hash];
      const double s2 = self->_touchIDToStartTime[t2.hash];
      return s1 > s2 ? NSOrderedDescending : (s1 == s2 ? NSOrderedSame : NSOrderedAscending);
    }];

  NSMutableArray<DRAbstractTouch *> *const result = [NSMutableArray arrayWithCapacity:touches.count];
  for (UITouch *touch in ordered) {
    const engine::ID touchIdentifier = touch.hash;
    [result addObject:[DRAbstractTouch touchForHitLayers:_hitResultsForTouches[@(touchIdentifier)]
                                                 atPoint:[touch locationInView:_renderer.outputView]
                                               withForce:touch.force
                                                  button:MouseButton::Left
                                         touchIdentifier:touchIdentifier
                                       rendererInspector:_renderer.evaluator.renderStateInspector]];
  }
  return result;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(nullable UIEvent *)event
{
  NSSet<UITouch *> *const onScreen = [event touchesForView:self.view] ?: touches;
  NSMutableDictionary<NSNumber *, NSArray<DEPatchIndexPathModel *> *> *const hits =
    [(_hitResultsForTouches ?: @{}) mutableCopy];
  for (UITouch *touch in touches) {
    const CGPoint point = [touch locationInView:_renderer.outputView];
    hits[@(touch.hash)] = [_renderer.evaluator.renderStateInspector hitLayerAndInteractiveAncestorsForPoint:point];
    _touchIDToStartTime[touch.hash] = touch.timestamp;
  }
  _hitResultsForTouches = [hits copy];
  NSArray<DRAbstractTouch *> *const engineTouches = [self _engineTouches:onScreen];
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = engineTouches;
  }];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(nullable UIEvent *)event
{
  NSArray<DRAbstractTouch *> *const engineTouches = [self _engineTouches:[event touchesForView:self.view] ?: touches];
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = engineTouches;
  }];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(nullable UIEvent *)event
{
  NSMutableSet<UITouch *> *const onScreen = [([event touchesForView:self.view] ?: [NSSet set]) mutableCopy];
  [onScreen minusSet:touches];
  NSMutableDictionary<NSNumber *, NSArray<DEPatchIndexPathModel *> *> *const hits =
    [(_hitResultsForTouches ?: @{}) mutableCopy];
  for (UITouch *touch in touches) {
    _touchIDToStartTime.erase(touch.hash);
    [hits removeObjectForKey:@(touch.hash)];
  }
  _hitResultsForTouches = [hits copy];
  NSArray<DRAbstractTouch *> *const engineTouches = [self _engineTouches:onScreen];
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = engineTouches;
  }];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(nullable UIEvent *)event
{
  [self touchesEnded:touches withEvent:event];
}

#pragma mark - Keyboard and game controller

- (NSArray<NSString *> *)_keysDown
{
  NSMutableArray<NSString *> *const keys = [NSMutableArray array];
  if (_keyEventManager == nullptr) {
    return keys;
  }
  const auto next = _keyEventManager->dequeueNextKeysDown();
  if (next.has_value()) {
    for (const auto &key : next.value()) {
      if (NSString *const string = [NSString stringWithUTF8String:key.c_str()]) {
        [keys addObject:string];
      }
    }
  }
  return keys;
}

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(nullable UIPressesEvent *)event
{
  if (_keyEventManager) {
    _keyEventManager->onPressBegan(presses);
    NSArray<NSString *> *const keys = [self _keysDown];
    [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      input.keysDown = keys;
    }];
  }
  [super pressesBegan:presses withEvent:event];
}

- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(nullable UIPressesEvent *)event
{
  if (_keyEventManager) {
    _keyEventManager->onPressEnded(presses);
    NSArray<NSString *> *const keys = [self _keysDown];
    [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      input.keysDown = keys;
    }];
  }
  [super pressesEnded:presses withEvent:event];
}

- (void)gameControllerUpdate:(DRGameControllerEvent)event gameController:(const GameController &)gameController
{
  const GameController state = gameController;
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.gameController = state;
  }];
}

#pragma mark - DRRendererTextInputDelegate

- (void)renderer:(DRRenderer *)renderer
  beganTextEditingWithText:(NSString *)initialText
                 multiLine:(BOOL)multiLine
              keyboardType:(const KeyboardType)keyboardType
                     theme:(const KeyboardTheme)theme
         spellcheckEnabled:(BOOL)spellcheckEnabled
              forLayerPath:(const PatchIndexPath &)layerPath
{
  _textField = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 100, 44)];
  _textField.delegate = self;
  _textField.text = initialText;
  _textField.keyboardType = DVKeyboardType(keyboardType);
  _textField.keyboardAppearance = DVKeyboardAppearance(theme);
  _textField.spellCheckingType = spellcheckEnabled ? UITextSpellCheckingTypeYes : UITextSpellCheckingTypeNo;
  _textField.alpha = 0.01;
  _textField.autocorrectionType = UITextAutocorrectionTypeNo;
  _editingTextLayerPath = layerPath;
  [self.view addSubview:_textField];
  [_textField becomeFirstResponder];
  [_textField addTarget:self action:@selector(_textDidChange:) forControlEvents:UIControlEventEditingChanged];

  // The initial text goes out with any other input changes.
  const PatchIndexPath path = layerPath;
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    [input setInitialText:initialText forTextField:path];
  }];
}

- (void)renderer:(DRRenderer *)renderer
  updateEditingText:(NSString *)editingText
       forLayerPath:(const PatchIndexPath &)layerPath
{
  if (layerPath != _editingTextLayerPath) {
    return;
  }
  // Only take the engine's text once a frame was rendered after our last change.
  const int64_t lastFrame = renderer.nextFrameNumber - 1;
  __block BOOL hasRenderedFrame = NO;
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    hasRenderedFrame = lastFrame > input.textFieldLastChanged;
  }];
  // Setting the same string resets the selection.
  if (hasRenderedFrame && ![_textField.text isEqualToString:editingText]) {
    _textField.text = editingText;
  }
}

- (void)renderer:(DRRenderer *)renderer endedTextEditingForLayerPath:(const PatchIndexPath &)layerPath
{
  [_textField removeFromSuperview];
  _textField = nil;
  _editingTextLayerPath = emptyPatchIndexPath();
  [self becomeFirstResponder];
}

- (void)renderer:(DRRenderer *)renderer
  switchTextEditingInputFromLayer:(const PatchIndexPath &)fromLayer
                          toLayer:(const PatchIndexPath &)toLayer
                     startingText:(NSString *)initialText
                        multiLine:(BOOL)multiLine
                     keyboardType:(const KeyboardType)keyboardType
                            theme:(const KeyboardTheme)theme
                spellcheckEnabled:(BOOL)spellcheckEnabled
{
  [self renderer:renderer endedTextEditingForLayerPath:fromLayer];
  [self renderer:renderer
    beganTextEditingWithText:initialText
                   multiLine:multiLine
                keyboardType:keyboardType
                       theme:theme
           spellcheckEnabled:spellcheckEnabled
                forLayerPath:toLayer];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
  if (textField == _textField) {
    const PatchIndexPath path = _editingTextLayerPath;
    const int64_t nextFrame = _renderer.nextFrameNumber;
    [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      [input setTextFieldEnterPressed:path nextFrameNumber:nextFrame];
    }];
  }
  return NO;
}

- (void)_textDidChange:(UITextField *)sender
{
  if (sender != _textField) {
    return;
  }
  NSString *const text = sender.text ?: @"";
  const PatchIndexPath path = _editingTextLayerPath;
  const int64_t nextFrame = _renderer.nextFrameNumber;
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    [input sendUpdateText:text forTextField:path nextFrameNumber:nextFrame];
  }];
}

#pragma mark - DRRendererDelegate

- (void)renderer:(DRRenderer *)renderer
  updatedSupportedInterfaceOrientations:(InterfaceOrientationMask)supportedInterfaceOrientations
{
  DSetterReturnIfSameValue(_supportedInterfaceOrientationsRaw, supportedInterfaceOrientations);
  _supportedInterfaceOrientationsRaw = supportedInterfaceOrientations;
  [self _updateSupportedInterfaceOrientations];
  [self _updateRendererScreenSizeAndScale];
}

- (void)renderer:(DRRenderer *)renderer
  updatedSupportedDeviceOrientations:(DeviceOrientationMask)supportedDeviceOrientations
{
  DSetterReturnIfSameValue(_supportedDeviceOrientations, supportedDeviceOrientations);
  _supportedDeviceOrientations = supportedDeviceOrientations;

  // Switch to a supported device orientation if the current one is not.
  if ((_supportedDeviceOrientations & deviceOrientationMask(_deviceOrientation)) == DeviceOrientationMask::NONE) {
    for (const DeviceOrientation orientation : {DeviceOrientation::DevicePortrait,
                                                DeviceOrientation::DeviceLandscapeRight,
                                                DeviceOrientation::DevicePortraitUpsideDown,
                                                DeviceOrientation::DeviceLandscapeLeft}) {
      if ((_supportedDeviceOrientations & deviceOrientationMask(orientation)) != DeviceOrientationMask::NONE) {
        self.deviceOrientation = orientation;
        break;
      }
    }
  }
  [self _updateSupportedInterfaceOrientations];
}

- (void)renderer:(DRRenderer *)renderer didRenderFrameNumber:(int64_t)frameNumber
{
  if (!_softKeyboardAnimator.keyboardIsTransitioning) {
    return;
  }
  const CGFloat height = _softKeyboardAnimator.currentKeyboardHeight / _viewerScale;
  const CGFloat progress = _softKeyboardAnimator.progress;
  const PatchIndexPath path = _editingTextLayerPath;
  const int64_t nextFrame = renderer.nextFrameNumber;
  [_evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    [input setKeyboardHeight:height
                    progress:progress
         forFocusedTextField:path
          fakeKeyboardTapped:NO
             nextFrameNumber:nextFrame];
  }];
}

- (void)renderer:(DRRenderer *)renderer
  updatedDefaultInterfaceOrientation:(InterfaceOrientation)defaultInterfaceOrientation
{
}

- (void)renderer:(DRRenderer *)renderer updatedDeviceOrientation:(DeviceOrientation)deviceOrientation
{
}

- (void)renderer:(DRRenderer *)renderer updatedInfo:(DRRendererInfo *)info
{
}

- (void)renderer:(DRRenderer *)renderer updatedInterfaceOrientation:(InterfaceOrientation)interfaceOrientation
{
}

#pragma mark - Mirroring

- (void)updateMirroredDeviceInfo:(const diamond::engine::DeviceInfo *)deviceInfo
{
  const CGSize screenSize = (CGSize) {
    static_cast<CGFloat>(deviceInfo->screenSize()->x()),
    static_cast<CGFloat>(deviceInfo->screenSize()->y()),
  };
  [self _updatePrototypeWithDeviceKey:nil
                           screenSize:screenSize
                          screenScale:deviceInfo->screenScale()
                       devicePlatform:deviceInfo->platform()
                           deviceType:deviceInfo->type()
                      onPrototypeLoad:NO];
}

- (void)receiveMirroredFontChunkForFileName:(NSString *)fileName totalSize:(NSUInteger)totalSize data:(NSData *)data
{
  if (fileName.length == 0 || fileName.lastPathComponent.length != fileName.length) {
    return;
  }
  NSFileManager *const fileManager = [NSFileManager defaultManager];
  NSURL *const fontsDirectoryURL = [_cacheDirectoryURL URLByAppendingPathComponent:DDocumentFontsPath isDirectory:YES];
  if (fontsDirectoryURL == nil) {
    return;
  }
  [fileManager createDirectoryAtURL:fontsDirectoryURL withIntermediateDirectories:YES attributes:nil error:nil];
  if (_fontManager == nil) {
    _fontManager = [[DFontManager alloc] initWithFontsDirectoryURL:fontsDirectoryURL];
  }

  NSURL *const fontURL = [fontsDirectoryURL URLByAppendingPathComponent:fileName];
  NSFileHandle *handle = _mirroredFontHandles[fileName];
  if (handle == nil) {
    // First chunk: replace any stale copy so the cache matches what Studio sends now.
    [fileManager removeItemAtURL:fontURL error:nil];
    [fileManager createFileAtPath:fontURL.path contents:nil attributes:nil];
    handle = [NSFileHandle fileHandleForWritingAtPath:fontURL.path];
    if (handle == nil) {
      return;
    }
    _mirroredFontHandles[fileName] = handle;
  }
  [handle writeData:data];
  if (handle.offsetInFile >= totalSize) {
    [handle closeFile];
    [_mirroredFontHandles removeObjectForKey:fileName];
    [_fontManager registerFontAtURL:fontURL];
    // Text that already fell back to a system font re-resolves to the embedded font.
    DTParseFontClearCache();
  }
}

@end

NS_ASSUME_NONNULL_END
