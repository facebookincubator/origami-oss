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

#include <algorithm>

#import "DEViewerController.h"
#import "DEViewerController+DEAnalytics.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEFakeSoftKeyboard/DEFakeSoftKeyboard.h>
#import <DEReportObjC/DEReportObjC.h>
#import <Devices/FBAHDevice.h>
#import <Devices/FBAHDiscovery.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DELogHistory.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DERendererInspector+Utils.h>
#import <EditorLib/NSView+FirstResponder.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorUtils/NSBundle+ImageLoading.h>
#import <Engine/core/engine.h>
#import <EngineAPI/basic_message_channel.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Log/DLog.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DEComposition.h>
#import <Model/DELogMessage.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <Networking/peertalk_channel.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <Renderer/DRAbstractTouch.h>
#import <Renderer/DRRenderer.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DREvaluator.h>
#import <Renderer/DRGameController.h>
#import <Renderer/DRGlobalEvaluator.h>
#import <Renderer/DROffscreenRendererImage.h>
#import <Renderer/DRRendererEngineBridge.h>
#import <Renderer/DRRendererFactory.h>
#import <Renderer/DRRendererInfo.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSEvent+DAdditions.h>
#import <diamond/dispatch/IQueue.h>
#import <diamond/foundation/PatchIndexPath.h>
#import <diamond/foundation/animation.h>
#import <diamond/foundation/device_orientation.h>
#import <diamond/foundation/game_controller.h>

#import "DEMovieFileScreenRecorder.h"
#import "DERecordController.h"
#import "DERecordSourceConfig.h"
#import "DERemoteViewersManager.h"
#import "DEViewerView.h"
#import "DEViewerWindowController.h"

static NSString *const kDERecordingModeTouchBarIdentifier = @"com.facebook.origami.recordingmode";
NSString *const DEViewerControllerEvaluatorReadyNotification = @"DEViewerControllerEvaluatorReady";

using namespace diamond;

using diamond::engine::DeviceOrientation;
using diamond::engine::InterfaceOrientation;

static const DRIdentifier kMouseIdentifier = 1;
static const CGFloat kInitialClickPressure = 1;
static const CGFloat kSecondaryClickPressure = 3;
static const CGFloat kMaxClickPressure = 6.667;

static inline CGFloat scaleRange(CGFloat value, CGFloat baseMin, CGFloat baseMax, CGFloat scaledMin, CGFloat scaledMax)
{
  return ((scaledMax - scaledMin) * (value - baseMin) / (baseMax - baseMin)) + scaledMin;
}

#pragma mark - DEViewerTextView

/// A simple subclass of NSTextView that will not resign first responder.
/// This is used for text input to avoid random changes in the responder
/// chain from stealing first responder.
@interface DEViewerTextView : NSTextView
+ (instancetype)new NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
@end

@implementation DEViewerTextView
- (BOOL)resignFirstResponder
{
  return NO;
}

@end

#pragma mark - DEViewerController

@interface DEViewerController () <DEPreferencesObserver,
                                  DEViewerViewInteractionDelegate,
                                  DRRendererDelegate,
                                  DRRendererTextInputDelegate,
                                  DRGameControllerDelegate,
                                  NSTextViewDelegate,
                                  NSTouchBarDelegate>
@property (nonatomic, strong) DEViewerView *view;
@property (nonatomic, readonly) DEViewerWindowController *windowController;
@end

@implementation DEViewerController {
  DRGlobalEvaluator *_globalEvaluator;
  DRRenderer *_renderer;
  std::shared_ptr<engine::IRendererBridge> _rendererBridge;

  __weak id<DEEditorControllerInterface> _editor;
  __weak id<DEViewerViewAppearanceDelegate> _viewerAppearanceDelegate;

  RemoteRendererServerChannel::Ptr _remoteRendererClientChannel;

  std::shared_ptr<diamond::dispatch::IQueue> _engineQueue;
  __weak DEEngineBridge *_editorEngineBridge;

  DEMovieFileScreenRecorder *_recorder;
  BOOL _wasFullscreenWhenStartingRecord;
  BOOL _forcedDeviceFrameWhenStartingRecord;
  DERecordSourceConfig _recordSourceConfig;

  BOOL _leftMouseDown;
  BOOL _rightMouseDown;
  BOOL _middleMouseDown;
  CGPoint _mousePoint;
  CGFloat _mouseForce;
  NSArray *_mouseHits;

  // Text editing
  diamond::engine::PatchIndexPath _editingTextLayerPath;
  DEViewerTextView *_textView;
  DEFakeSoftKeyboard *_fakeKeyboard;
  NSArray *_currentTrackpadTouchPoints;
  NSMutableSet<NSString *> *_currentKeysDown;

  DRGameController *_gameController;

  diamond::engine::DeviceOrientation _deviceOrientation;
  diamond::engine::InterfaceOrientation _interfaceOrientation;
  diamond::engine::InterfaceOrientation _defaultInterfaceOrientationComp;
  diamond::engine::InterfaceOrientation _defaultInterfaceOrientationDevice;
  diamond::engine::InterfaceOrientationMask _supportedInterfaceOrientations;
  diamond::engine::InterfaceOrientationMask _supportedInterfaceOrientationsComp;
  diamond::engine::DeviceOrientationMask _supportedDeviceOrientations;

  diamond::engine::DeviceAppearance _deviceAppearance;
  BOOL _fakeKeyboardCapturedLastMouseDown;
}

@dynamic view;

- (instancetype)initWithEngineBridge:(DEEngineBridge *)editorEngineBridge
                     editorInterface:(id<DEEditorControllerInterface>)editor
            viewerAppearanceDelegate:(id<DEViewerViewAppearanceDelegate>)appearanceDelegate
                       initialDevice:(DEDeviceInfo *)device
                  initialDeviceColor:(NSString *)deviceColor
{
  self = [super init];
  if (!self) {
    return nil;
  }

  if (!editorEngineBridge) {
    return nil;
  }

  _device = device;
  _deviceColor = deviceColor;
  _editor = editor;
  _viewerAppearanceDelegate = appearanceDelegate;

  _editorEngineBridge = editorEngineBridge;
  _engineQueue = editorEngineBridge.engineQueue;
  _rendererBridge = nullptr;

  _deviceOrientation = diamond::engine::DeviceOrientationInvalid;
  _interfaceOrientation = diamond::engine::InterfaceOrientationInvalid;
  _defaultInterfaceOrientationComp = diamond::engine::InterfaceOrientationInvalid;
  _defaultInterfaceOrientationDevice = diamond::engine::InterfaceOrientationInvalid;
  _deviceAppearance = diamond::engine::DeviceAppearance::Undefined;

  [self _updateOrientationBasedOnDeviceWithForceUpdate:YES];

  _recordSourceConfig = (DERecordSourceConfig) {
    .source = DEPreferences.recordPreferredSource,
    .quality = DEPreferences.recordPreferredQuality,
    .codec = DEPreferences.recordPreferredCodec,
    .audioDeviceID = DEPreferences.recordPreferredAudioDevice,
  };

  _fakeKeyboardCapturedLastMouseDown = NO;
  _softKeyboardEnabled = YES;
  _currentKeysDown = [NSMutableSet new];

  return self;
}

- (void)loadView
{
  self.view = [[DEViewerView alloc] initWithFrame:{.size = CGSizeMake(640, 480)}];
}

- (void)viewDidLoad
{
  [super viewDidLoad];
  // Set up our initial view state
  self.view.device = _device;
  self.view.deviceColor = _deviceColor;
  self.view.delegate = self;

  _gameController = [[DRGameController alloc] initWithDelegate:self];
  [_gameController startListeningGameControllerEvents];

  self.view.appearanceDelegate = _viewerAppearanceDelegate;
  self.touchPointVisibility = DEPreferences.touchPointVisibility;
  self.scaleTouchHintWithForce = DEPreferences.scaleTouchHintWithForce;

  // Create our renderer and hook everything up
  [self _connectLocalViewerToEngine:_editorEngineBridge];
  [self _updateDeviceOrientationWithForceUpdate:YES];
  [self _updateInterfaceOrientationWithForceUpdate:YES];
}

- (void)_updateViewerBackgroundColor
{
  self.view.backgroundColor = DEPreferences.viewerBackgroundColor;
}

- (void)viewWillAppear
{
  [super viewWillAppear];

  [self _updateViewerBackgroundColor];
  [[DEPreferencesObservationManager sharedInstance] addObserver:self];
}

- (void)viewWillDisappear
{
  [super viewWillDisappear];

  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];
}

- (DEViewerWindowController *)windowController
{
  return self.view.window.windowController;
}

- (void)_connectLocalViewerToEngine:(DEEngineBridge *)editorEngineBridge
{
  DEReportMustFixIfNotMainThread();

  const auto evaluatorID = DefaultEvaluatorID;
  _rendererBridge = [editorEngineBridge rendererBridgeForEvaluator:evaluatorID];

  _globalEvaluator = [DRGlobalEvaluator globalEvaluatorForEngine:editorEngineBridge
                                                     evaluatorID:evaluatorID
                                                analyticsManager:nullptr];
  _globalEvaluator.evaluator.selfishlyUtilizeEngineForFPS = YES;
  [[NSNotificationCenter defaultCenter] postNotificationName:DEViewerControllerEvaluatorReadyNotification
                                                      object:_globalEvaluator];
  [self _createRenderer];
}

- (void)_connectRemoteDeviceChannel:(id<FBAHChannel>)channel
{
  DEReportMustFixIfNotMainThread();
  _remoteRendererClientChannel = std::make_shared<RemoteRendererServerChannel>(channel, _engineQueue);
  _rendererBridge->addChannel(_remoteRendererClientChannel);
  _globalEvaluator.evaluator.hasRemoteViewerDrivingFrames = YES;
  _renderer.shouldHandleMediaPlaybackAndCapture = NO;
}

- (void)_disconnectRemoteRendererClientChannel
{
  @synchronized(self) {
    if (_remoteRendererClientChannel == nullptr) {
      return;
    }
    _rendererBridge->removeChannel(_remoteRendererClientChannel);
    _remoteRendererClientChannel = nullptr;
    _globalEvaluator.evaluator.hasRemoteViewerDrivingFrames = NO;
    _renderer.shouldHandleMediaPlaybackAndCapture = YES;
  }
}

- (void)_configureRenderer
{
  _renderer.delegate = self;
  _renderer.textInputDelegate = self;
  _renderer.screenSize = _device.screenSize;
  _renderer.screenScale = _device.screenScale;
  _renderer.shouldHandleMediaPlaybackAndCapture = YES;
  // For the viewer we only show callouts in the selection style.
  _renderer.calloutType = DRCalloutTypeSelection;
  [_renderer startRunning];

  self.view.rendererView = _renderer.outputView;

  const auto interfaceOrientation =
    desiredInterfaceOrientation(_device.deviceOrientation, _supportedInterfaceOrientations, _interfaceOrientation);

  _fakeKeyboard = [[DEFakeSoftKeyboard alloc] initWithDevice:_device
                                           currentAppearance:diamond::engine::DeviceAppearance::Undefined
                                        interfaceOrientation:interfaceOrientation
                                                keyboardType:diamond::engine::KeyboardType::Default
                                                       theme:diamond::engine::KeyboardTheme::Default
                                           spellcheckEnabled:NO];

  [self.view.rendererView addSubview:_fakeKeyboard.view];
}

- (void)_createRenderer
{
  [_renderer stopRunning];
  self.view.rendererView = nil;

  auto __weak weakSelf = self;
  [DRRendererFactory createRendererOfClass:[DRRendererFactory preferredRendererClass]
                             withEvaluator:_globalEvaluator.evaluator
                                completion:^(DRRenderer *_Nullable renderer) {
                                  if (renderer) {
                                    if (auto strongSelf = weakSelf) {
                                      strongSelf->_renderer = renderer;
                                      [strongSelf _configureRenderer];
                                    }
                                  }
                                }];
}

- (void)removeEvaluatorObserver:(id<DREvaluatorObserver>)observer
{
  if (_globalEvaluator && _globalEvaluator.evaluator) {
    [_globalEvaluator.evaluator removeObserver:observer];
  }
}

#pragma mark - Viewer Properties

- (void)setSoftKeyboardEnabled:(BOOL)softKeyboardEnabled
{
  DSetterReturnIfSameValue(_softKeyboardEnabled, softKeyboardEnabled);

  _softKeyboardEnabled = softKeyboardEnabled;
  _fakeKeyboard.enable = _softKeyboardEnabled;
}

- (NSView *)viewToMakeFirstResponder
{
  return _textView ?: self.view;
}

- (void)setDevice:(DEDeviceInfo *)device
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_device, device);

  BOOL sameDevice = [_device isSameBaseDevice:device];

  _device = [device copy];

  self.view.device = device;

  _renderer.screenSize = _device.screenSize;
  _renderer.screenScale = _device.screenScale;

  [self _updateOrientationBasedOnDeviceWithForceUpdate:!sameDevice];
  const auto interfaceOrientation =
    desiredInterfaceOrientation(_device.deviceOrientation, _supportedInterfaceOrientations, _interfaceOrientation);
  [_fakeKeyboard reconfigureForDevice:_device
                    currentAppearance:_deviceAppearance
                 interfaceOrientation:interfaceOrientation];
}

- (void)_updateOrientationBasedOnDeviceWithForceUpdate:(BOOL)forceUpdate
{
  DeviceOrientation defaultDeviceOrientation = _device.defaultDeviceOrientation;
  _defaultInterfaceOrientationDevice = interfaceOrientationForDeviceOrientation(defaultDeviceOrientation);

  _supportedDeviceOrientations = _device.supportedDeviceOrientations;

  [self _updateSupportedInterfaceOrientations];

  [self _updateDeviceOrientationWithForceUpdate:forceUpdate];
  [self _updateInterfaceOrientationWithForceUpdate:forceUpdate];
}

- (void)setDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfEqualObjects(_deviceColor, deviceColor);

  _deviceColor = [deviceColor copy];
  self.view.deviceColor = deviceColor;
}

- (void)setPaused:(BOOL)paused
{
  DSetterReturnIfSameValue(_paused, paused);

  _paused = paused;
  self.view.paused = paused;
  _renderer.paused = paused;
}

- (void)setTouchPointVisibility:(DETouchPointVisibility)touchPointVisibility
{
  DSetterReturnIfSameValue(_touchPointVisibility, touchPointVisibility);
  _touchPointVisibility = touchPointVisibility;
  switch (_touchPointVisibility) {
    case DETouchPointVisibilityVisible: {
      self.view.showTouchPoint = YES;
      self.view.autoHideTouchHint = NO;
      break;
    }
    case DETouchPointVisibilityAutoHides: {
      self.view.showTouchPoint = YES;
      self.view.autoHideTouchHint = YES;
      break;
    }
    case DETouchPointVisibilityHidden: {
      self.view.showTouchPoint = NO;
      self.view.autoHideTouchHint = NO;
      break;
    }
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(DETouchPointVisibility, _touchPointVisibility);
      break;
  }
}

- (void)setScaleTouchHintWithForce:(BOOL)scaleTouchHintWithForce
{
  DSetterReturnIfSameValue(_scaleTouchHintWithForce, scaleTouchHintWithForce);

  _scaleTouchHintWithForce = scaleTouchHintWithForce;
  self.view.scaleTouchHintWithForce = scaleTouchHintWithForce;
}

- (void)setHoveredLayers:(nullable NSArray<NSNumber *> *)hoveredLayers
{
  [_renderer setCalloutLayers:hoveredLayers];
}

- (void)setTopObservedInstancePath:(nullable DEPatchIndexPathModel *)topObservedInstancePath
{
  [_renderer setTopObservedInstancePath:topObservedInstancePath];
}

- (void)setShowHand:(BOOL)showHand
{
  self.view.showHand = showHand;
}

- (BOOL)showHand
{
  return self.view.showHand;
}

- (void)setShowDevice:(BOOL)showDevice
{
  self.view.showDevice = showDevice;
}

- (BOOL)showDevice
{
  return self.view.showDevice;
}

- (void)setScale1x:(BOOL)scale1x
{
  self.view.scale1x = scale1x;
}

- (BOOL)scale1x
{
  return self.view.scale1x;
}

- (void)setExpanded:(BOOL)expanded
{
  self.view.expanded = expanded;
}

- (BOOL)expanded
{
  return self.view.expanded;
}

- (void)cycleDeviceHand
{
  if (![self canShowHands]) {
    return;
  }

  [self.view cycleHands];
}

- (void)flipDeviceHand
{
  if (![self showHand]) {
    return;
  }

  [self.view flipHand];
}

- (DEViewerDragInformationView *)dragInfoView
{
  return self.view.dragInfoView;
}

- (void)setMousePointerInside:(BOOL)mousePointerInside
{
  self.view.mousePointerInside = mousePointerInside;
}

- (BOOL)canRotateDevice
{
  // We can only rotate the device if this is the primary renderer and the device supports rotation.
  return !_globalEvaluator.evaluator.hasRemoteViewerDrivingFrames && self.deviceSupportsRotation;
}

- (BOOL)remoteDeviceDrivingFrames
{
  return _globalEvaluator.evaluator.hasRemoteViewerDrivingFrames;
}

- (BOOL)deviceSupportsRotation
{
  return _device.supportsRotation;
}

- (BOOL)canShowHands
{
  // Cannot show hands if no hands images.
  if (_device.handsImages.count == 0) {
    return NO;
  }

  // Cannot show hands on native window.
  if (_device.viewerWindowNative) {
    return NO;
  }

  // We only want to show hands on the default device orientation (which can be portrait or landscape
  // based on the device). If the device orientation hasn't been set, then we are definitely in the
  // default. Otherwise, make sure the device orientation is the one corresponding to the default
  // interface orientation.
  if (_deviceOrientation != diamond::engine::DeviceOrientationInvalid &&
      _deviceOrientation !=
        diamond::engine::deviceOrientationForInterfaceOrientation(_defaultInterfaceOrientationDevice)) {
    return NO;
  }

  return YES;
}

- (void)enableInterfaceOrientation
{
  [_editor updateCompositionToEnableDeviceRotation];
}

- (void)rotateDeviceInClockwiseDirection:(BOOL)inClockwiseDirection
{
  // Whether the device allows rotation, if not, then nothing to do here.
  BOOL canRotateDevice = self.canRotateDevice;
  if (!canRotateDevice) {
    return;
  }

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.deviceOrientation = [self _nextSupportedDeviceOrientation:self.view.deviceOrientation
                                               inClockwiseDirection:inClockwiseDirection];
  }];
}

- (void)setDeviceAppearance:(const diamond::engine::DeviceAppearance)appearance
{
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.appearance = appearance;
  }];

  DSetterReturnIfSameValue(_deviceAppearance, appearance);
  _deviceAppearance = appearance;
  const auto interfaceOrientation =
    desiredInterfaceOrientation(_device.deviceOrientation, _supportedInterfaceOrientations, _interfaceOrientation);
  [_fakeKeyboard reconfigureForDevice:_device
                    currentAppearance:_deviceAppearance
                 interfaceOrientation:interfaceOrientation];
}

- (DeviceOrientation)_nextSupportedDeviceOrientation:(DeviceOrientation)deviceOrientation
                                inClockwiseDirection:(BOOL)inClockwiseDirection
{
  // Finds the next orientation in the specified direction that is in the orientation mask.
  NSArray *orientations = @[
    @(to_underlying(DeviceOrientation::DevicePortrait)),
    @(to_underlying(DeviceOrientation::DeviceLandscapeRight)),
    @(to_underlying(DeviceOrientation::DevicePortraitUpsideDown)),
    @(to_underlying(DeviceOrientation::DeviceLandscapeLeft))
  ];

  NSInteger count = orientations.count;
  NSInteger increment = inClockwiseDirection ? 1 : -1;

  NSInteger currentIndex = [orientations indexOfObject:@(to_underlying(deviceOrientation))];
  NSInteger nextIndex = currentIndex + increment;
  if (nextIndex < 0) {
    nextIndex += count;
  }

  // Loop until we hit ourself again; will break inside if a new orientation found.
  while ((nextIndex % count) != currentIndex) {
    DeviceOrientation nextOrientation = (DeviceOrientation)[orientations[nextIndex % count] integerValue];
    if ((_supportedDeviceOrientations & deviceOrientationMask(nextOrientation)) !=
        diamond::engine::DeviceOrientationMask::NONE) {
      deviceOrientation = nextOrientation;
      break;
    }

    nextIndex += increment;
    if (nextIndex < 0) {
      nextIndex += count;
    }
  }

  return deviceOrientation;
}

- (InterfaceOrientation)_nextSupportedInterfaceOrientation:(InterfaceOrientation)interfaceOrientation
                                      inClockwiseDirection:(BOOL)inClockwiseDirection
{
  // Finds the next orientation in the specified direction that is in the orientation mask.
  NSArray *orientations = @[
    @(to_underlying(InterfaceOrientation::InterfacePortrait)),
    @(to_underlying(InterfaceOrientation::InterfaceLandscapeLeft)),
    @(to_underlying(InterfaceOrientation::InterfacePortraitUpsideDown)),
    @(to_underlying(InterfaceOrientation::InterfaceLandscapeRight))
  ];

  NSInteger count = orientations.count;
  NSInteger increment = inClockwiseDirection ? 1 : -1;

  NSInteger currentIndex = [orientations indexOfObject:@(to_underlying(interfaceOrientation))];
  NSInteger nextIndex = currentIndex + increment;
  if (nextIndex < 0) {
    nextIndex += count;
  }

  // Loop until we hit ourself again; will break inside if a new orientation found.
  while ((nextIndex % count) != currentIndex) {
    InterfaceOrientation nextOrientation = (InterfaceOrientation)[orientations[nextIndex % count] integerValue];
    if ((_supportedInterfaceOrientations & interfaceOrientationMask(nextOrientation)) !=
        diamond::engine::InterfaceOrientationMask::NONE) {
      interfaceOrientation = nextOrientation;
      break;
    }

    nextIndex += increment;
    if (nextIndex < 0) {
      nextIndex += count;
    }
  }

  return interfaceOrientation;
}

- (void)viewer:(DEViewerView *)viewer didRotateToDeviceOrientation:(diamond::engine::DeviceOrientation)deviceOrientation
{
  if (_globalEvaluator.evaluator.hasRemoteViewerDrivingFrames) {
    return;
  }

  // When the device has rotated, update the desired interface orientation.
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.interfaceOrientation = desiredInterfaceOrientation(
      deviceOrientation, self->_supportedInterfaceOrientations, self->_interfaceOrientation);
  }];
}

- (void)setSlowAnimationsEnabled:(BOOL)slowAnimationsEnabled
{
  diamond::engine::Animation::SetAnimationsSlowed(slowAnimationsEnabled);
}

- (BOOL)slowAnimationsEnabled
{
  return diamond::engine::Animation::AnimationsSlowed();
}

#pragma mark - NSTouchBar Support

- (void)toggleRecordingMode:(id)sender
{
  self.recordingMode = !self.recordingMode;
}

- (NSTouchBar *)makeTouchBar
{
  NSTouchBar *bar = [NSTouchBar new];
  bar.delegate = self;
  if (self.recordingMode) {
    bar.defaultItemIdentifiers = @[ NSTouchBarItemIdentifierOtherItemsProxy ];
  } else {
    bar.defaultItemIdentifiers = @[ kDERecordingModeTouchBarIdentifier, NSTouchBarItemIdentifierOtherItemsProxy ];
  }
  return bar;
}

- (NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier
{
  if ([identifier isEqualToString:kDERecordingModeTouchBarIdentifier]) {
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    NSImage *image = [[NSBundle bundleForClass:self.class] cachedImageNamed:@"touchbar_record"];
    [image setTemplate:YES]; // can't use image.template because it's a C++ keyword
    item.view = [NSButton buttonWithImage:image target:self action:@selector(toggleRecordingMode:)];
    return item;
  }
  return nil;
}

#pragma mark - Recording

- (void)recordClicked:(NSButton *)sender
{
  if (self.recordingMode) {
    [self.view.window makeKeyAndOrderFront:sender];
  } else {
    // Make sure to remove the callout layer when going into record mode.
    [_renderer setCalloutLayers:nil];
    self.recordingMode = YES;
  }
}

- (void)recordStopOrCancelRequested
{
  [self.windowController recordStopOrCancelRequested];
}

- (void)setRecordingMode:(BOOL)recordingMode
{
  DSetterReturnIfSameValue(_recordingMode, recordingMode);

  // On 10.15 and above, we have to have permission to record. Do something that will trigger this
  // check, which if we are fine, will continue onwards, but if it fails, we can alert the user on
  // how to fix it.
  if (recordingMode && ![DERecordController canAccessScreenRecording]) {
    return;
  }

  _recordingMode = recordingMode;
  if (recordingMode) {
    _wasFullscreenWhenStartingRecord = NO;
  }

  if (recordingMode) {
    _forcedDeviceFrameWhenStartingRecord = !self.showDevice && !_device.viewerWindowNative;
    if (_forcedDeviceFrameWhenStartingRecord) {
      self.showDevice = YES;
    }
  } else if (_forcedDeviceFrameWhenStartingRecord) {
    self.showDevice = NO;
  }
  [self _updateOnlyShowScreen];

  // If we are recording and already in fullscreen then make sure to update our recording state
  if (recordingMode && self.windowController.fullscreenViewer) {
    _wasFullscreenWhenStartingRecord = YES;
    [self.windowController updateRecordingState];
  }

  // Only change fullscreen status if we need to and only restore status if we actually changed it
  if ((!recordingMode && !_wasFullscreenWhenStartingRecord) ||
      (recordingMode && !self.windowController.fullscreenViewer)) {
    // We may be calling this while exiting fullscreen, so dispatch async so that this
    // will not compete with the existing call to exit fullscreen and cause an ARC crash.
    auto __weak weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      weakSelf.windowController.fullscreenViewer = recordingMode;
    });
  }

  if (!_recordingMode && _recorder) {
    [self endRecordingWithCompletion:NULL];
  }

  self.touchBar = nil;
}

- (void)updateRecordSourceConfig:(const DERecordSourceConfig &)sourceConfig
{
  _recordSourceConfig = sourceConfig;

  [self _updateOnlyShowScreen];
}

- (void)_updateOnlyShowScreen
{
  // Only show the screen if we are in recording mode and the specified source is the screen.
  self.view.onlyShowScreen = self.recordingMode && _recordSourceConfig.source == DERecordSourceScreenOnly;
}

- (void)prepareForRecording:(void (^)(NSError *_Nullable error))completionBlock
{
  _recorder = [[DEMovieFileScreenRecorder alloc] initWithViewerView:self.view
                                                             device:_device
                                                       sourceConfig:_recordSourceConfig];
  [_recorder prepareForRecording:completionBlock];
  [self focusForRecording];
}

- (void)beginRecording
{
  // The countdown window doesn't go away immediately after calling orderOut method. That's known problem on macOS, and is not even related to the animation
  // We need to add some delay here so we do not record it.
  // 0.5s seems a bit high (as the traditional animations on macOS are .25s) but lower values often ended up with the countdown view still in it.
  NSURL *videoURL = [DERecordController temporaryVideoURL];
  [_recorder willStartCapture];
  [_recorder performSelector:@selector(startCaptureToURL:) withObject:videoURL afterDelay:.5];
  [self focusForRecording];
}

- (void)focusForRecording
{
  [self.view.window makeKeyAndOrderFront:nil];
  [self.view.window makeFirstResponder:self.view];
}

- (void)endRecordingWithCompletion:(void (^_Nullable)(NSError *_Nullable error, NSURL *_Nullable fileURL))completion
{
  auto __weak weakSelf = self;
  [_recorder completeCaptureWithCompletion:^(NSError *_Nullable error, NSURL *_Nullable fileURL) {
    if (completion) {
      completion(error, fileURL);
    }
    if (auto strongSelf = weakSelf) {
      strongSelf->_recorder = nil;
    }
  }];
}

#pragma mark - DRGameControllerDelegate

- (void)gameControllerUpdate:(DRGameControllerEvent)event gameController:(const diamond::engine::GameController &)gc
{
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.gameController = gc;
  }];
}

#pragma mark - View Delegate

- (void)viewer:(DEViewerView *)viewer receivedKeyDown:(NSString *)key
{
  [_currentKeysDown addObject:key];

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.keysDown = self->_currentKeysDown.allObjects;
  }];
}

- (void)viewer:(DEViewerView *)viewer receivedKeyUp:(NSString *)key
{
  [_currentKeysDown removeObject:key];

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.keysDown = self->_currentKeysDown.allObjects;
  }];
}

- (void)viewer:(DEViewerView *)viewer receivedMouseMoveAtPoint:(CGPoint)point
{
  _mousePoint = [_renderer.evaluator.renderStateInspector convertPointToRoot:point
                                                              rootIdentifier:_renderer.renderRootIdentifier
                                                                    rootSize:_renderer.screenSize];

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.mousePosition = self.currentMousePosition;
    input.mouseHovers = [self currentMouseHoversAtPoint:point];
  }];
}

- (void)viewer:(DEViewerView *)viewer receivedLeftMouseDownAtPoint:(CGPoint)point
{
  _leftMouseDown = YES;
  [self viewer:viewer receivedMouseDownAtPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedRightMouseDownAtPoint:(CGPoint)point
{
  _rightMouseDown = YES;
  [self viewer:viewer receivedMouseDownAtPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedMiddleMouseDownAtPoint:(CGPoint)point
{
  _middleMouseDown = YES;
  [self viewer:viewer receivedMouseDownAtPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedMouseDownAtPoint:(CGPoint)point
{
  _fakeKeyboardCapturedLastMouseDown = [_fakeKeyboard needsToCaptureTouchEventAtPoint:point];
  if (_fakeKeyboardCapturedLastMouseDown) {
    // Inform the engine the fake keyboard has been clicked
    const auto value = _fakeKeyboard.currentKeyboardHeight;
    const auto progress = _fakeKeyboard.progress;
    const auto textFieldId = _editingTextLayerPath;
    const auto nextFrame = _renderer.nextFrameNumber;
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      [input setKeyboardHeight:value
                      progress:progress
           forFocusedTextField:textFieldId
            fakeKeyboardTapped:YES
               nextFrameNumber:nextFrame];
    }];
    return;
  }

  _mousePoint = [_renderer.evaluator.renderStateInspector convertPointToRoot:point
                                                              rootIdentifier:_renderer.rootIdentifier
                                                                    rootSize:_renderer.screenSize];
  _mouseForce = [[NSApp currentEvent] pressure];
  _mouseHits = [_renderer.evaluator.renderStateInspector hitLayerAndInteractiveAncestorsForPoint:point];

  if (DEPatchIndexPathModel *const pressedLayer = _mouseHits.firstObject) {
    [self _recordViewerInteraction:@"Press" onLayer:pressedLayer];
  }

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = [self currentTouchesAtPoint:point];
    input.mousePosition = self.currentMousePosition;
    input.mouseHovers = [self currentMouseHoversAtPoint:point];
  }];

  _editor.editor.focus = [DEEditorFocus viewer];
}

- (void)viewer:(DEViewerView *)viewer receivedMouseDraggedAtPoint:(CGPoint)point
{
  if (_fakeKeyboardCapturedLastMouseDown) {
    return;
  }
  _mousePoint = [_renderer.evaluator.renderStateInspector convertPointToRoot:point
                                                              rootIdentifier:_renderer.rootIdentifier
                                                                    rootSize:_renderer.screenSize];

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = [self currentTouchesAtPoint:point];
    input.mousePosition = self.currentMousePosition;
    input.mouseHovers = [self currentMouseHoversAtPoint:point];
  }];
}

- (void)viewer:(DEViewerView *)viewer receivedLeftMouseUpAtPoint:(CGPoint)point
{
  _leftMouseDown = NO;
  [self viewer:viewer receivedMouseUpAtPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedRightMouseUpAtPoint:(CGPoint)point
{
  _rightMouseDown = NO;
  [self viewer:viewer receivedMouseUpAtPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedMiddleMouseUpAtPoint:(CGPoint)point
{
  _middleMouseDown = NO;
  [self viewer:viewer receivedMouseUpAtPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedMouseUpAtPoint:(CGPoint)point
{
  if (_fakeKeyboardCapturedLastMouseDown) {
    return;
  }
  _mousePoint = [_renderer.evaluator.renderStateInspector convertPointToRoot:point
                                                              rootIdentifier:_renderer.rootIdentifier
                                                                    rootSize:_renderer.screenSize];
  if (DEPatchIndexPathModel *const pressedLayer = _mouseHits.firstObject) {
    [self _recordViewerInteraction:@"Release" onLayer:pressedLayer];
  }
  _mouseHits = nil;
  _mouseForce = 0;

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = [self currentTouchesAtPoint:point];
    input.mousePosition = self.currentMousePosition;
    input.mouseHovers = [self currentMouseHoversAtPoint:point];
  }];
}

- (void)viewer:(DEViewerView *)viewer
  receivedPressureUpdate:(CGFloat)pressure
                   point:(CGPoint)point
       forceTouchEnabled:(BOOL)forceTouchEnabled
         forceTouchStage:(NSUInteger)forceTouchStage
{
  if (_fakeKeyboardCapturedLastMouseDown) {
    return;
  }
  CGFloat normalizedPressure = pressure;

  if (forceTouchEnabled) {
    // This will give us pressure in the range of 0 to ~3
    CGFloat pressureWithStage = pressure + forceTouchStage;
    // We want to scale the range of 1 - 2 to kInitialClickPressure - kSecondaryClickPressure
    // We want to scale the range of 2 - 3 to kSecondaryClickPressure - kMaxClickPressure
    if (pressureWithStage >= 1 && pressureWithStage <= 2) {
      normalizedPressure = scaleRange(pressureWithStage, 1, 2, kInitialClickPressure, kSecondaryClickPressure);
    } else if (pressureWithStage > 2) {
      normalizedPressure = scaleRange(pressureWithStage, 2, 3, kSecondaryClickPressure, kMaxClickPressure);
    }
    viewer.touchForce = scaleRange(pressureWithStage, 0, 3, 0, 2);
  } else {
    // If force touch is not enabled assume we get pressure from 0-1 so just scale to 3D touch range
    normalizedPressure = scaleRange(pressure, 0, 1, 0, kMaxClickPressure);
    viewer.touchForce = scaleRange(pressure, 0, 1, 0, 2);
  }

  _mouseForce = normalizedPressure;

  // TODO: FACTOR OUT??
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.touches = [self currentTouchesAtPoint:point];
    input.mousePosition = self.currentMousePosition;
    input.mouseHovers = [self currentMouseHoversAtPoint:point];
  }];
}

- (void)viewer:(DEViewerView *)viewer receivedMouseScrollWithDelta:(CGVector)scrollingDelta
{
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.mouseScrollingDelta = scrollingDelta;
  }];
}

- (void)viewer:(DEViewerView *)viewer updatedTrackpadTouches:(NSSet *)touches
{
  NSMutableArray *ms = [NSMutableArray array];
  for (NSTouch *t in touches) {
    // Use the pointer value here, since it doesn't give
    DEIdentifier identifier = (UInt64)t.identity;
    if ([_fakeKeyboard needsToCaptureTouchEventAtPoint:t.normalizedPosition]) {
      continue;
    }
    [ms addObject:[DRAbstractTouch normalizedTouchWithPoint:t.normalizedPosition
                                                      force:_mouseForce
                                                     button:self._mouseButtonPressed
                                                 identifier:identifier]];
  }
  [ms sortUsingComparator:^NSComparisonResult(DRAbstractTouch *obj1, DRAbstractTouch *obj2) {
    if (obj1.identifier == obj2.identifier) {
      return NSOrderedSame;
    } else {
      return obj1.identifier > obj2.identifier ? NSOrderedAscending : NSOrderedDescending;
    }
  }];
  _currentTrackpadTouchPoints = ms;

  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.trackpadTouches = ms;
  }];
}

- (void)viewer:(DEViewerView *)viewer
  receivedDraggedFiles:(NSArray *)files
                  type:(DEValueType)type
               atPoint:(CGPoint)point
{
  bool optionDown = NSApp.currentEvent.optionIsDown;
  if (type == DEValueType::SCRIPT) {
    optionDown = false;
  }
  [_editor addResourcesFromFiles:files live:optionDown type:type asLayerWithContentPoint:point];
}

- (void)viewer:(DEViewerView *)viewer receivedPasteboardData:(NSPasteboard *)pasteboard atPoint:(CGPoint)point
{
  CGPoint screenPoint = [_renderer.evaluator.renderStateInspector convertPointToRoot:point
                                                                      rootIdentifier:_renderer.rootIdentifier
                                                                            rootSize:_renderer.screenSize];
  bool optionDown = NSApp.currentEvent.optionIsDown;
  if (optionDown) {
    [_editor pasteAlternateFromPasteboard:pasteboard position:screenPoint usePosition:YES];
  } else {
    [_editor pasteFromPasteboard:pasteboard position:screenPoint usePosition:YES insertInsideIfPossible:YES];
  }
}

/// Records a press or release on a layer in the log history, with the frame, its time and the point in the prototype.
- (void)_recordViewerInteraction:(NSString *)event onLayer:(DEPatchIndexPathModel *)layerPath
{
  const NSUInteger frameRate = std::max<NSUInteger>(1, [DRDisplayLink sharedDisplayLink].frameRate);
  const int64_t frame = _renderer.frameNumber;
  NSString *const position = [NSString stringWithFormat:@"%.0f, %.0f", _mousePoint.x, _mousePoint.y];
  DELogMessage *const message =
    [[DELogMessage alloc] initWithPatchPath:layerPath
                                    message:event
                                      value:position
                                    logType:DELogType::INFO
                                      frame:frame
                                       time:std::max<int64_t>(0, frame - 1) / static_cast<double>(frameRate)
                                  loopIndex:-1
                                  valueType:nil];
  [_editor.modelController.logHistory recordMessages:@[ message ] kind:DELogHistoryEntryKindViewerClick];
}

- (NSArray<DRAbstractTouch *> *)currentTouchesAtPoint:(CGPoint)point
{
  NSMutableArray<DRAbstractTouch *> *touches = [NSMutableArray new];
  if (_leftMouseDown) {
    [touches addObject:[self currentTouchAtPoint:point withButton:diamond::engine::MouseButton::Left]];
  }
  if (_rightMouseDown) {
    [touches addObject:[self currentTouchAtPoint:point withButton:diamond::engine::MouseButton::Right]];
  }
  if (_middleMouseDown) {
    [touches addObject:[self currentTouchAtPoint:point withButton:diamond::engine::MouseButton::Middle]];
  }
  return touches.count ? [touches copy] : nil;
}

- (DRAbstractTouch *)currentTouchAtPoint:(CGPoint)point withButton:(diamond::engine::MouseButton)button
{
  return [DRAbstractTouch touchForHitLayers:_mouseHits
                                    atPoint:point
                                  withForce:_mouseForce
                                     button:button
                            touchIdentifier:kMouseIdentifier
                          rendererInspector:_renderer.evaluator.renderStateInspector];
}

- (DRAbstractTouch *)currentMousePosition
{
  if (!_device.mouseInput) {
    return nil;
  }
  return [DRAbstractTouch touchWithPoint:_mousePoint
                                   force:0.0
                                  button:diamond::engine::MouseButton::None
                              identifier:kMouseIdentifier
                               layerPath:emptyPatchIndexPath()
                           layerLocation:CGPointZero
                         ancestorTouches:nil];
}

- (NSArray<DRAbstractTouch *> *)currentMouseHoversAtPoint:(CGPoint)point
{
  if (!_device.mouseInput) {
    return nil;
  }

  NSArray<DEPatchIndexPathModel *> *layers =
    [_renderer.evaluator.renderStateInspector hoveredLayerAndAncestorsForPoint:point];
  DRAbstractTouch *hover = [DRAbstractTouch touchForHitLayers:layers
                                                      atPoint:point
                                                    withForce:_mouseForce
                                                       button:diamond::engine::MouseButton::None
                                              touchIdentifier:kMouseIdentifier
                                            rendererInspector:_renderer.evaluator.renderStateInspector];
  return hover ? @[ hover ] : nil;
}

- (diamond::engine::MouseButton)_mouseButtonPressed
{
  if (_leftMouseDown) {
    return diamond::engine::MouseButton::Left;
  }
  if (_rightMouseDown) {
    return diamond::engine::MouseButton::Right;
  }
  if (_middleMouseDown) {
    return diamond::engine::MouseButton::Middle;
  }
  return diamond::engine::MouseButton::None;
}

- (void)restart
{
}

- (void)invalidate
{
  [_renderer tearDown];
  [[DERemoteViewersManager sharedInstance] setDesiredDevice:nil forViewerOwner:self documentID:nil];
  [_globalEvaluator tearDown];
  [_renderer stopRunning];
  _renderer = nil;
  _globalEvaluator = nil;
}

#pragma mark - DRRendererDelegate

- (void)renderer:(DRRenderer *)renderer updatedInfo:(DRRendererInfo *)info
{
  _rendererInfo = info;
  self.windowController.rendererInfo = info;
}

- (void)renderer:(DRRenderer *)renderer updatedDeviceOrientation:(diamond::engine::DeviceOrientation)deviceOrientation
{
  // Ignore any updates to device orientation that are invalid. This can
  // happen when the document is first loading or when restarting and can
  // cause things to get really out of whack for landscape devices.
  if (deviceOrientation == diamond::engine::DeviceOrientationInvalid) {
    return;
  }

  DSetterReturnIfSameValue(_deviceOrientation, deviceOrientation);

  _deviceOrientation = deviceOrientation;

  self.view.deviceOrientation = deviceOrientation;

  [self _updateDeviceOrientationWithForceUpdate:NO];

  [_editor updateViewerDeviceOrientation:@(to_underlying(_deviceOrientation))];
  [self.view.appearanceDelegate viewerDidUpdateAppearance];
}

- (void)renderer:(DRRenderer *)renderer
  updatedInterfaceOrientation:(diamond::engine::InterfaceOrientation)interfaceOrientation
{
  // Ignore any updates to interface orientation that are invalid. This can
  // happen when the document is first loading or when restarting and can
  // cause things to get really out of whack for landscape devices.
  if (interfaceOrientation == diamond::engine::InterfaceOrientationInvalid) {
    return;
  }

  DSetterReturnIfSameValue(_interfaceOrientation, interfaceOrientation);

  _interfaceOrientation = interfaceOrientation;

  self.view.interfaceOrientation = _interfaceOrientation;

  [self _updateInterfaceOrientationWithForceUpdate:NO];

  [_editor updateViewerInterfaceOrientation:@(to_underlying(_interfaceOrientation))];
}

- (void)renderer:(DRRenderer *)renderer
  updatedSupportedInterfaceOrientations:(diamond::engine::InterfaceOrientationMask)supportedInterfaceOrientations
{
  DSetterReturnIfSameValue(_supportedInterfaceOrientationsComp, supportedInterfaceOrientations);

  _supportedInterfaceOrientationsComp = supportedInterfaceOrientations;

  [self _updateSupportedInterfaceOrientations];

  [self _updateInterfaceOrientationWithForceUpdate:NO];
}

- (void)renderer:(DRRenderer *)renderer
  updatedDefaultInterfaceOrientation:(diamond::engine::InterfaceOrientation)defaultInterfaceOrientation
{
  DSetterReturnIfSameValue(_defaultInterfaceOrientationComp, defaultInterfaceOrientation);

  // If this is the first time that this is being set, then we want to force the device to rotate to this
  // orientation. This guarantees that on composition start, we will rotate to the default orientation.
  BOOL initial = _defaultInterfaceOrientationComp == diamond::engine::InterfaceOrientationInvalid;

  _defaultInterfaceOrientationComp = defaultInterfaceOrientation;

  [self _updateSupportedInterfaceOrientations];

  if (initial) {
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      input.deviceOrientation =
        diamond::engine::deviceOrientationForInterfaceOrientation(self->_defaultInterfaceOrientationComp);
      input.interfaceOrientation = self->_defaultInterfaceOrientationComp;
    }];
  }

  [_editor updateViewerDefaultInterfaceOrientation:@(to_underlying(_defaultInterfaceOrientationComp))];
}

- (void)_updateSupportedInterfaceOrientations
{
  using diamond::engine::InterfaceOrientationMask;

  InterfaceOrientationMask supportedInterfaceOrientations;

  if (_defaultInterfaceOrientationComp == diamond::engine::InterfaceOrientationInvalid) {
    // If nothing specified in the composition, then we should only support the default orientation from the device.
    supportedInterfaceOrientations = interfaceOrientationMask(_defaultInterfaceOrientationDevice);
  } else {
    // If something specified in the composition, then we want the intersection of what is specified in the device
    // and what is specified in the composition.
    InterfaceOrientationMask supportedInterfaceOrientationsDevice =
      diamond::engine::interfaceOrientationMask(_supportedDeviceOrientations);
    supportedInterfaceOrientations =
      (InterfaceOrientationMask)(supportedInterfaceOrientationsDevice & _supportedInterfaceOrientationsComp);
  }

  // If nothing supported, then default to only what the device specifies as the default.
  if (supportedInterfaceOrientations == diamond::engine::InterfaceOrientationMask::NONE) {
    supportedInterfaceOrientations = interfaceOrientationMask(_defaultInterfaceOrientationDevice);
  }

  // If the supported interface orientations becomes empty, then say that we support whatever the current one is, so
  // we have something to work with.
  if (supportedInterfaceOrientations == diamond::engine::InterfaceOrientationMask::NONE) {
    supportedInterfaceOrientations = interfaceOrientationMask(_interfaceOrientation);
  }

  DSetterReturnIfSameValue(_supportedInterfaceOrientations, supportedInterfaceOrientations);

  _supportedInterfaceOrientations = supportedInterfaceOrientations;
}

- (void)_updateDeviceOrientationWithForceUpdate:(BOOL)forceUpdate
{
  if (_globalEvaluator.evaluator.hasRemoteViewerDrivingFrames) {
    // Allow the remote viewer to control orientation
    return;
  }

  if (!forceUpdate && [self _supportsDeviceOrientation:_deviceOrientation]) {
    return;
  }

  using diamond::engine::DeviceOrientationInvalid;
  DeviceOrientation deviceOrientation = DeviceOrientationInvalid;

  // First, if the composition specifies a default device orientation, try to use that.
  if (_defaultInterfaceOrientationComp != diamond::engine::InterfaceOrientationInvalid) {
    deviceOrientation = deviceOrientationForInterfaceOrientation(_defaultInterfaceOrientationComp);

    // Make sure that we support it.
    if (![self _supportsDeviceOrientation:deviceOrientation]) {
      deviceOrientation = DeviceOrientationInvalid;
    }
  }

  // Second, check what the device specifies.
  if (deviceOrientation == DeviceOrientationInvalid) {
    deviceOrientation = _device.defaultDeviceOrientation;

    // Make sure that we support it.
    if (![self _supportsDeviceOrientation:deviceOrientation]) {
      deviceOrientation = DeviceOrientationInvalid;
    }
  }

  // Finally, just choose the first supported interface starting with portrait.
  if (deviceOrientation == DeviceOrientationInvalid) {
    // Since we want to default to portrait, but do not know if it exists, start one to the left
    // of portrait, and rotate right until we find one. This way, if portrait is supported, we
    // will use it and otherwise, we will find the next valid orientation.
    deviceOrientation = [self _nextSupportedDeviceOrientation:DeviceOrientation::DeviceLandscapeLeft
                                         inClockwiseDirection:YES];
  }

  if (_deviceOrientation != deviceOrientation) {
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      input.deviceOrientation = deviceOrientation;
    }];
  }
}

- (BOOL)_supportsDeviceOrientation:(DeviceOrientation)deviceOrientation
{
  return (deviceOrientation != diamond::engine::DeviceOrientationInvalid) &&
    to_underlying(_supportedDeviceOrientations & deviceOrientationMask(deviceOrientation));
}

- (void)_updateInterfaceOrientationWithForceUpdate:(BOOL)forceUpdate
{
  if (_globalEvaluator.evaluator.hasRemoteViewerDrivingFrames) {
    return;
  }

  if (!forceUpdate && [self _supportsInterfaceOrientation:_interfaceOrientation]) {
    return;
  }

  using diamond::engine::InterfaceOrientationInvalid;
  InterfaceOrientation interfaceOrientation = InterfaceOrientationInvalid;

  // First, if the composition specifies a default device orientation, try to use that.
  if (_defaultInterfaceOrientationComp != InterfaceOrientationInvalid) {
    interfaceOrientation = _defaultInterfaceOrientationComp;

    // Make sure that we support it.
    if (![self _supportsInterfaceOrientation:interfaceOrientation]) {
      interfaceOrientation = InterfaceOrientationInvalid;
    }
  }

  // Second, check what the composition specifies.
  if (interfaceOrientation == InterfaceOrientationInvalid) {
    interfaceOrientation = interfaceOrientationForDeviceOrientation(_device.defaultDeviceOrientation);

    // Make sure that we support it.
    if (![self _supportsInterfaceOrientation:interfaceOrientation]) {
      interfaceOrientation = InterfaceOrientationInvalid;
    }
  }

  // Finally, just choose the first supported interface starting with portrait.
  if (interfaceOrientation == InterfaceOrientationInvalid) {
    // We want to default to Portrait for phones and LandscapeLeft for tablets, but if we had enough device info
    // we would already know the orientation to use. Thus, we will guess whether it a phone or tablet based on
    // the screen ratio and then start one to the left of the desired orientation and rotate right, so we will
    // default to the desired rotation and keep looking if not supported.
    BOOL isProbablyTablet = _device.screenSize.width > _device.screenSize.height;

    InterfaceOrientation startFromInterfaceOrientation =
      isProbablyTablet ? InterfaceOrientation::InterfaceLandscapeRight : InterfaceOrientation::InterfacePortrait;

    interfaceOrientation = [self _nextSupportedInterfaceOrientation:startFromInterfaceOrientation
                                               inClockwiseDirection:YES];
  }

  if (_interfaceOrientation != interfaceOrientation) {
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      input.interfaceOrientation = interfaceOrientation;
    }];
  }
}

- (BOOL)_supportsInterfaceOrientation:(InterfaceOrientation)interfaceOrientation
{
  return (interfaceOrientation != diamond::engine::InterfaceOrientationInvalid) &&
    to_underlying(_supportedInterfaceOrientations & interfaceOrientationMask(interfaceOrientation));
}

- (void)backForwardButtonClicked:(NSSegmentedControl *)control
{
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    if (control.selectedSegment == 0) {
      [input setBrowserBackButtonClicked];
    } else if (control.selectedSegment == 1) {
      [input setBrowserForwardButtonClicked];
    }
  }];
}

- (BOOL)becomeFirstResponder
{
  return YES;
}

- (void)renderer:(nonnull DRRenderer *)renderer
  beganTextEditingWithText:(nonnull NSString *)initialText
                 multiLine:(BOOL)multiLine
              keyboardType:(const diamond::engine::KeyboardType)keyboardType
                     theme:(const diamond::engine::KeyboardTheme)theme
         spellcheckEnabled:(BOOL)spellcheckEnabled
              forLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
{
  DEReportMustFixIfNotNil(_textView, @"Unbalanced begin/end text editing");

  // Make sure that input is set with initial text, so it will be sent with any other input changes.
  const auto textFieldLayerPath = layerPath;
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    [input setInitialText:initialText forTextField:textFieldLayerPath];
  }];

  const auto interfaceOrientation =
    desiredInterfaceOrientation(_device.deviceOrientation, _supportedInterfaceOrientations, _interfaceOrientation);

  [_fakeKeyboard reconfigureForDevice:_device
                    currentAppearance:_deviceAppearance
                 interfaceOrientation:interfaceOrientation
                         keyboardType:keyboardType
                                theme:theme
                    spellcheckEnabled:spellcheckEnabled];

  [_fakeKeyboard present];

  _textView = [[DEViewerTextView alloc] initWithFrame:CGRect {.origin = {100, 150}, .size = {100, 100}}];
  _textView.hidden = YES;
  _textView.automaticTextCompletionEnabled = NO;

  _textView.delegate = self;
  _textView.string = initialText;

  _editingTextLayerPath = layerPath;

  [self.view addSubview:_textView positioned:NSWindowBelow relativeTo:_renderer.outputView];
  [self.view.window makeFirstResponder:_textView];
}

- (void)renderer:(DRRenderer *)renderer
  updateEditingText:(NSString *)editingText
       forLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
{
  if (layerPath != _editingTextLayerPath) {
    DEReportMustFix(@"Update for wrong layer.");
    return;
  }

  // Is this frame after the frame where we last updated the text?
  // See DVRendererViewController to update similar code
  __block BOOL hasRenderedFrame;
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    hasRenderedFrame = self->_renderer.frameNumber > input.textFieldLastChanged;
  }];
  if (hasRenderedFrame) {
    // If you set the string to the same value, it kills your selection... :(
    if (![_textView.string isEqualToString:editingText]) {
      _textView.string = editingText;
    }
  }
}

- (void)renderer:(DRRenderer *)renderer endedTextEditingForLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
{
  DEReportMustFixIfNil(_textView, @"Unbalanced begin/end text editing");
  if ([_textView de_isFirstResponder]) {
    [self.view.window makeFirstResponder:self.view];
  }
  [_textView removeFromSuperview];
  _textView = nil;

  _editingTextLayerPath = diamond::engine::emptyPatchIndexPath();
  [_fakeKeyboard dismiss];

  // Make sure to reset first responder if the viewer is the focus.
  if (_editor.editor.focus.responder == DEEditorResponderViewer) {
    NSView *viewToMakeFirstResponder = self.viewToMakeFirstResponder;
    [viewToMakeFirstResponder.window makeFirstResponder:viewToMakeFirstResponder];
  }
}

- (void)renderer:(DRRenderer *)renderer
  switchTextEditingInputFromLayer:(const diamond::engine::PatchIndexPath &)fromLayer
                          toLayer:(const diamond::engine::PatchIndexPath &)toLayer
                     startingText:(NSString *)initialText
                        multiLine:(BOOL)multiLine
                     keyboardType:(const diamond::engine::KeyboardType)keyboardType
                            theme:(const diamond::engine::KeyboardTheme)theme
                spellcheckEnabled:(BOOL)spellcheckEnabled
{
  if (nil == _textView) {
    DEReportMustFix(@"Unbalanced begin/end text editing");
    [self renderer:renderer
      beganTextEditingWithText:initialText
                     multiLine:multiLine
                  keyboardType:keyboardType
                         theme:theme
             spellcheckEnabled:spellcheckEnabled
                  forLayerPath:toLayer];
    return;
  }

  // Make sure that input is updated with initial text, so it will be sent with any other input changes.
  const auto textFieldLayerPath = toLayer;
  [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    [input setInitialText:initialText forTextField:textFieldLayerPath];
  }];

  const auto interfaceOrientation =
    desiredInterfaceOrientation(_device.deviceOrientation, _supportedInterfaceOrientations, _interfaceOrientation);

  [_fakeKeyboard reconfigureForDevice:_device
                    currentAppearance:_deviceAppearance
                 interfaceOrientation:interfaceOrientation
                         keyboardType:keyboardType
                                theme:theme
                    spellcheckEnabled:spellcheckEnabled];

  _textView.string = initialText;
  _editingTextLayerPath = toLayer;
}

- (BOOL)textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector
{
  if (commandSelector == @selector(insertNewline:)) {
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      [input setTextFieldEnterPressed:self->_editingTextLayerPath nextFrameNumber:self->_renderer.nextFrameNumber];
    }];
    return YES;
  } else if (commandSelector == @selector(complete:)) {
    return YES; // Disable auto-complete
  } else if (commandSelector == @selector(deleteBackward:) ||
             commandSelector == @selector(deleteBackwardByDecomposingPreviousCharacter:) ||
             commandSelector == @selector(deleteWordBackward:) ||
             commandSelector == @selector(deleteToBeginningOfLine:) ||
             commandSelector == @selector(deleteToBeginningOfParagraph:)) {
    return NO; // Allow delete operations to go through by explicitly not handling them.
  } else {
    // Claim to handle everything else, so that we don't allow commands that we do not track:
    // - Avoids all commands that could move the cursor (e.g. moveLeft:)
    return YES;
  }
}

- (void)textDidChange:(NSNotification *)notification
{
  if (notification.object == _textView) {
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      [input sendUpdateText:self->_textView.string
               forTextField:self->_editingTextLayerPath
            nextFrameNumber:self->_renderer.nextFrameNumber];
    }];
  }
}

- (void)renderer:(DRRenderer *)renderer didRenderFrameNumber:(int64_t)frame
{
  if (frame == 1) {
    DEPatchIndexPathModel *const emptyPath =
      [DEPatchIndexPathModel modelWithEnginePatchIndexPath:diamond::engine::emptyPatchIndexPath()];
    DELogMessage *const restartMessage = [[DELogMessage alloc] initWithPatchPath:emptyPath
                                                                         message:@"Prototype restarted"
                                                                           value:nil
                                                                         logType:DELogType::INFO
                                                                           frame:frame
                                                                            time:0
                                                                       loopIndex:-1
                                                                       valueType:nil];
    [_editor.modelController.logHistory prototypeDidRestartWithMessage:restartMessage];
  }

  // If this has just been restarted, we need to send the current device/interface orientation if it's not the default.
  // frame has to be one after the restart (2) for the changes to take effect.
  if (frame == 2 && _defaultInterfaceOrientationComp != _interfaceOrientation &&
      !_globalEvaluator.evaluator.hasRemoteViewerDrivingFrames) {
    if ([self _supportsDeviceOrientation:_deviceOrientation] &&
        [self _supportsInterfaceOrientation:_interfaceOrientation]) {
      [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
        input.deviceOrientation = self->_deviceOrientation;
        input.interfaceOrientation = self->_interfaceOrientation;
      }];
    }
  }
  if (_fakeKeyboard.keyboardIsTransitioning) {
    const auto value = _fakeKeyboard.currentKeyboardHeight;
    const auto progress = _fakeKeyboard.progress;
    const auto textFieldId = _editingTextLayerPath;
    const auto nextFrame = renderer.nextFrameNumber;
    [_globalEvaluator.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
      [input setKeyboardHeight:value
                      progress:progress
           forFocusedTextField:textFieldId
            fakeKeyboardTapped:NO
               nextFrameNumber:nextFrame];
    }];
  }
}

- (void)renderer:(DRRenderer *)renderer
  updatedSupportedDeviceOrientations:(diamond::engine::DeviceOrientationMask)supportedDeviceOrientations
{
  // No-op
}

- (DERendererInspector *)rendererInspector
{
  return [DERendererInspector
          newWithInspector:_renderer.evaluator.renderStateInspector
    rootRendererIdentifier:_renderer.renderRootIdentifier
              canvasStates:@[] /* viewer does not need canvas states as it always operates on the main hierarchy*/];
}

#pragma mark - Remote Viewers

// You own the device
- (void)didConnectToRemoteDeviceViewer:(FBAHDevice *)device channel:(id<FBAHChannel>)channel
{
  [self _connectRemoteDeviceChannel:channel];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.RemoteViewerAttached
                                           userInfo:[self analyticsUserInfoForRemoteViewer:device]];
  [[DEFalcoAnalytics sharedAnalytics] logRemoteViewerAttached:[self analyticsModelFromDevice:device]
                                          connectedDeviceSize:[self analyticsSizeFromDevice:device]
                                       connectedDeviceDensity:[self analyticsDensityFromDevice:device]];
}

// You don't own the device anymore, or it was disconnected
- (void)didDisconnectFromRemoteDeviceViewer:(FBAHDevice *)device
{
  [self _disconnectRemoteRendererClientChannel];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.RemoteViewerUnattached
                                           userInfo:[self analyticsUserInfoForRemoteViewer:device]];
  [[DEFalcoAnalytics sharedAnalytics] logRemoteViewerUnattached:[self analyticsModelFromDevice:device]
                                            connectedDeviceSize:[self analyticsSizeFromDevice:device]
                                         connectedDeviceDensity:[self analyticsDensityFromDevice:device]];
}

#pragma mark - Image Export

- (DRImage *)imageFromLayer:(DEIdentifier)layer scale:(CGFloat)scale
{
  auto mainImage = [_renderer imageFromLegacyLayerID:layer
                                               scale:scale
                                             flipped:YES
                                       updateShadows:YES
                                shouldPauseExecution:YES
                                              opaque:YES
                                             maxSize:CGSizeZero];
  return DEIdentifierInvalid == layer ? [self _imageAddingKeyboard:mainImage scale:scale] : mainImage;
}

- (void)compositedImageWithScale:(CGFloat)scale completion:(void (^)(DRImage *_Nullable image))completion
{
  if (!_renderer) {
    DESafeCallBlock(completion, nil);
    return;
  }
  auto __weak weakSelf = self;
  [DROffscreenRendererImage
    imageOfRenderer:_renderer
              scale:scale
         completion:^(DRImage *_Nullable image) {
           DESafeCallBlock(completion, [weakSelf _imageAddingKeyboard:image scale:scale] ?: image);
         }];
}

/// `mainImage` of the whole Viewer with the fake keyboard drawn over its bottom when it shows.
- (nullable DRImage *)_imageAddingKeyboard:(nullable DRImage *)mainImage scale:(CGFloat)scale
{
  if (!mainImage || _fakeKeyboard.currentKeyboardHeight <= 1) {
    return mainImage;
  }
  NSImage *keyboardImage = _fakeKeyboard.imageRepresentation;
  CGImage *kbImg = [keyboardImage CGImageForProposedRect:nil context:nil hints:nil];

  CGContextRef context = NULL;
  CGColorSpaceRef colorSpace;
  const int pixelsWide = (int)mainImage.size.width;
  const int pixelsHigh = (int)mainImage.size.height;
  const int bitmapBytesPerRow = (pixelsWide * 4);

  colorSpace = [[NSScreen mainScreen] colorSpace].CGColorSpace;

  context = CGBitmapContextCreate(
    NULL, pixelsWide, pixelsHigh, 8, bitmapBytesPerRow, colorSpace, kCGImageAlphaPremultipliedLast);

  CGContextDrawImage(context, CGRectMake(0, 0, mainImage.size.width, mainImage.size.height), mainImage.CGImage);
  CGContextDrawImage(
    context, CGRectMake(0, 0, mainImage.size.width, _fakeKeyboard.currentKeyboardHeight * scale), kbImg);

  CGImageRef imgRef = CGBitmapContextCreateImage(context);
  auto snapshotImage = [DRImage imageWithCGImage:imgRef scale:scale];

  CGImageRelease(imgRef);
  CGContextRelease(context);

  return snapshotImage;
}

#pragma mark - DEPreferenceObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[
    kDEPreferenceViewerBackgroundColor,
  ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  if ([preference isEqualToString:kDEPreferenceViewerBackgroundColor]) {
    [self _updateViewerBackgroundColor];
  }
}

@end
