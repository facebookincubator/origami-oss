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

#import "DEViewerWindowController.h"

#import <Common/DRCursor.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <DesktopUIUtils/NSWindow+DEAdditions.h>
#import <EditorLib/DEAnalyticsWithPatchStatistics.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorWindowChild.h>
#import <EditorLib/DEModelController.h>
#import <EngineBridge/DEEngineBridge.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Renderer/DRRendererInfo.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSString+DAdditions.h>
#import <Utils/NSTimer+DEWeakTarget.h>
#import <ViewUtils/DEGraphicsUtils.h>

#import "DERecordController.h"
#import "DERecordProcessingView.h"
#import "DERecordReviewView.h"
#import "DERecordSourceConfig.h"
#import "DESafariToolbarController.h"
#import "DEViewerController.h"
#import "DEViewerDragInformationView.h"
#import "DEViewerView.h"
#import "DEViewerViewAppearanceDelegate.h"
#import "DEViewerWindow.h"

static NSString *const DEViewerWindowAutosaveName = @"Viewer";
static NSString *const kDEFullScreenTouchBarIdentifier = @"com.facebook.origami.fullscreen";

typedef NS_ENUM(NSUInteger, DEViewerDockCorner) {
  DEViewerDockCornerTopLeft,
  DEViewerDockCornerTopRight,
  DEViewerDockCornerBottomLeft,
  DEViewerDockCornerBottomRight,
  DEViewerDockCornerNone,
};

static DEViewerDockCorner const kDEViewerDefaultDockEdge = DEViewerDockCornerTopLeft;

// Make sure we always make the expanded viewer big enough to show the toolbar
static CGSize const kDEViewerMinimumSize = {500, 500};

// Default ratio of the viewer vs editor when minimized
static CGFloat const kDEViewerMiniRatio = 1.f / 3.f;
// Default ratio of the viewer vs editor when expanded
static CGFloat const kDEViewerExpandedRatio = 1.f / 2.f;
// Padding around the editor window before the docked viewer
static CGFloat const kDEViewerParentWindowPadding = 20.f;

@interface DEViewerWindowController () <NSWindowDelegate,
                                        DERecordControllerDelegate,
                                        DEEditorWindowChild,
                                        DEViewerWindowDelegate,
                                        DEViewerViewAppearanceDelegate,
                                        NSTouchBarDelegate>

@property (nonatomic, readwrite, assign) BOOL recordingMode;
@property (nonatomic, readwrite, assign) BOOL processingRecording;
@property (nonatomic, assign) BOOL deviceIsLandscape;
@property (nonatomic, assign) DEViewerDockCorner dockCorner;
@property (nonatomic, strong) DEViewerWindow *window;
@end

@implementation DEViewerWindowController {
  DESafariToolbarController *_toolbarController;
  DEViewerWindowToolbarController *_viewerToolbarController;
  BOOL _showBrowserChrome;
  BOOL _dockedWhenBeginDragging;
  BOOL _expandedWhenUndocked;
  BOOL _wasChildWhenClosed;
  BOOL _preventFullscreenWhenShowingViewer;
  BOOL _viewerHasSetInitialFrame;

  DEViewerController *_viewerController;

  DERecordController *_recordController;
  DERecordProcessingView *_processingView;

  __weak NSTextField *_addressBarTextField;

  __weak id<DEEditorControllerInterface> _editor;
  __weak DEEngineBridge *_engineBridge;

  BOOL _computedForLandscape;
  CGSize _miniViewerSize;
  CGSize _expandedViewerSize;
  CGSize _expandedViewerSizeWithDeviceFrame;

  NSString *_lastDeviceKey;

  NSTimer *_undockTimer;
}

@dynamic window;
@dynamic contentViewController;

- (instancetype)initWithEditorInterface:(id<DEEditorControllerInterface>)editor
                           engineBridge:(DEEngineBridge *)engineBridge
                          initialDevice:(DEDeviceInfo *)device
                     initialDeviceColor:(NSString *)deviceColor
{
  self = [super initWithWindow:nil];
  if (!self) {
    return nil;
  }

  _showBrowserChrome = NO;
  _editor = editor;
  _engineBridge = engineBridge;

  // Default these to be the minimum size
  _expandedViewerSize = kDEViewerMinimumSize;
  _miniViewerSize = kDEViewerMinimumSize;
  self.device = device;
  self.deviceColor = deviceColor;

  return self;
}

- (void)loadWindow
{
  NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
    NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskUnifiedTitleAndToolbar | NSWindowStyleMaskFullSizeContentView;
  DEViewerWindow *w = [[DEViewerWindow alloc]
    initWithContentRect:CGRectMake(0, 0, kDEViewerMinimumSize.width, kDEViewerMinimumSize.height)
              styleMask:style
                backing:NSBackingStoreBuffered
                  defer:YES];

  w.excludedFromWindowsMenu = YES;
  w.acceptsMouseMovedEvents = YES;
  w.collectionBehavior = NSWindowCollectionBehaviorFullScreenDisallowsTiling;
  // We don't allow a transition to fullscreen until after the user first brings up the Viewer window manually.
  // Otherwise, when creating a new document in fullscreen mode the system chooses the new Viewer to be fullscreen and
  // it is very confusing. This must be done before the window is added as a child window of the new Editor window.
  w.fullscreenAllowed = NO;
  w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
  // Don't restore the floating viewer for now
  w.restorable = NO;
  w.identifier = DEViewerWindowAutosaveName;
  // Avoid hairline separator when minimized.
  [w setTitlebarSeparatorStyle:NSTitlebarSeparatorStyleNone];
  self.window = w;
}

- (void)showViewerWindow
{
  // Make sure that frame has been set before showing.
  if (!_viewerHasSetInitialFrame) {
    [self _updateViewerWindowFrame];
  }

  [self.window makeKeyAndOrderFront:self];

  // If we were a child window then we should stay as one
  if (_wasChildWhenClosed) {
    NSWindow *potentialParent = [self.delegate viewerWindowParentWindow];
    if (potentialParent) {
      [potentialParent addChildWindow:self.window ordered:NSWindowAbove];
    }
  }
  _isOpen = YES;
  [self.delegate viewerWindowControllerDidOpenWindow:self];
  [self _updateVisibleState];

  // Now that it has been shown as a child window, the user is allowed to
  // hit the button to make it fullscreen.
  self.window.fullscreenAllowed = YES;

  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(windowDidBecomeMain:)
                                               name:NSWindowDidBecomeMainNotification
                                             object:self.delegate.viewerWindowParentWindow];

  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(windowDidResignMain:)
                                               name:NSWindowDidResignMainNotification
                                             object:self.delegate.viewerWindowParentWindow];

  [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                         selector:@selector(activeSpaceDidChange:)
                                                             name:NSWorkspaceActiveSpaceDidChangeNotification
                                                           object:nil];
}

- (void)windowDidLoad
{
  [super windowDidLoad];

  _viewerController = [[DEViewerController alloc] initWithEngineBridge:_engineBridge
                                                       editorInterface:_editor
                                              viewerAppearanceDelegate:self
                                                         initialDevice:_device
                                                    initialDeviceColor:_deviceColor];
  self.window.contentViewController = _viewerController;

  // We need to be the window's delegate so we can know when the window is being closed
  self.window.delegate = self;
  self.window.viewerWindowDelegate = self;

  // Start our viewer in the correct state
  [self _forceViewerExpansionChange:YES animated:NO];

  [self configureWindow];

  _dockCorner = kDEViewerDefaultDockEdge;
  _isOpen = YES;
}

- (DERendererInspector *)rendererInspector
{
  return _viewerController.rendererInspector;
}

- (DEViewerController *)viewerController
{
  return _viewerController;
}

- (void)startAnimatingViewerFrameChanges
{
  self.window.allowAnimatedFrameChanges = YES;
}

- (void)configureWindow
{
  if (!self.isWindowLoaded) {
    return;
  }

  if (!_viewerToolbarController) {
    _viewerToolbarController = [DEViewerWindowToolbarController new];
  }

  DEViewerWindow *w = self.window;

  if (_showBrowserChrome && !_toolbarController) {
    _toolbarController = [DESafariToolbarController new];
    _toolbarController.backForwardTarget = self.window.contentViewController;
    _toolbarController.backForwardSelector = @selector(backForwardButtonClicked:);
    self.window.appearance = [NSAppearance currentAppearance];
    w.toolbar = _toolbarController.toolbar;
  } else if (!_showBrowserChrome && _toolbarController) {
    _toolbarController = nil;
    w.toolbar = nil;
  }

  if (!w.toolbar) {
    w.toolbar = _viewerToolbarController.toolbar;
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
  }

  _toolbarController.addressBarText = _rendererInfo.addressBarText;
  _toolbarController.enableBackButton = _rendererInfo.enableBackButton;
  _toolbarController.enableForwardButton = _rendererInfo.enableForwardButton;
}

- (void)setFullscreenViewer:(BOOL)fullscreenViewer
{
  if (fullscreenViewer) {
    [self.window makeKeyAndOrderFront:nil];
  } else {
    [self.delegate.viewerWindowParentWindow makeKeyAndOrderFront:nil];
  }

  // Add a way to no-op if for some reason our state gets out of sync
  if (fullscreenViewer != self.window.isFullscreen) {
    [self.window toggleFullScreen:nil];
  }
  self.touchBar = nil;
}

- (BOOL)fullscreenViewer
{
  return self.window.isFullscreen;
}

- (CGSize)viewerSize
{
  return self.isWindowLoaded ? [self.window contentRectForFrameRect:self.window.frame].size : CGSizeZero;
}

- (NSWindow *)viewerParentWindow
{
  return self.delegate.viewerWindowParentWindow;
}

- (CGRect)parentWindowRectForFloatingViewer
{
  CGRect rect = self.delegate.floatingViewerDockableBounds;
  rect = [self.viewerParentWindow convertRectToScreen:rect];
  return rect;
}

- (void)setDevice:(DEDeviceInfo *)device
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_device, device);

  const CGSize oldDefaultSize = _device.defaultScreenSize;
  _device = [device copy];
  _viewerController.device = device;

  // Only update our initial device frames when the actual device changes, or a custom device's screen is edited, and
  // not just the size
  const BOOL edited = !device.viewerWindowIsResizable && !CGSizeEqualToSize(oldDefaultSize, device.defaultScreenSize);
  if (edited || ![_lastDeviceKey isEqualToString:device.key]) {
    _lastDeviceKey = [device.key copy];
    if (![self fullscreenViewer]) {
      [self updateViewerWindowFramesForDevice:device animated:YES];
    }
  }
}

- (void)setDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfSameValue(_deviceColor, deviceColor);

  _deviceColor = [deviceColor copy];
  _viewerController.deviceColor = deviceColor;
}

- (void)setRendererInfo:(DRRendererInfo *)rendererInfo
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_rendererInfo, rendererInfo);

  _rendererInfo = [rendererInfo copy];
  _viewerController.rendererInfo = rendererInfo;
  _showBrowserChrome = rendererInfo.showBrowserChrome;

  [self configureWindow];
}

- (void)setHoveredLayers:(nullable NSArray<NSNumber *> *)hoveredLayers
{
  [_viewerController setHoveredLayers:hoveredLayers];
}

- (void)setTopObservedInstancePath:(nullable DEPatchIndexPathModel *)topObservedInstancePath
{
  [_viewerController setTopObservedInstancePath:topObservedInstancePath];
}

- (void)setInterfaceHidden:(BOOL)interfaceHidden
{
  DSetterReturnIfSameValue(_interfaceHidden, interfaceHidden);
  _interfaceHidden = interfaceHidden;

  // Update our dock position to be closer to the smaller title bar, but only if we are actually docked
  if (self.currentlyDocked) {
    [self.window setFrame:[self frameByDockingToEdgeOfFrame:self.window.frame dockCorner:_dockCorner] display:YES];
  }
}

- (void)updateViewerWindowFramesForDevice:(DEDeviceInfo *)device animated:(BOOL)animated
{
  CGRect parentFrame = self.parentWindowRectForFloatingViewer;
  // Make sure our parent frame is always at least the minimum size the viewer can be with the toolbar
  parentFrame.size = CGSizeMake(MAX(parentFrame.size.width, kDEViewerMinimumSize.width),
                                MAX(parentFrame.size.height, kDEViewerMinimumSize.height));

  _miniViewerSize = [self bestSizeForSize:CGSizeZero
                                   device:device
                        constrainedToSize:parentFrame.size
                                    ratio:kDEViewerMiniRatio
                              forceResize:YES
                    accountForWindowTitle:NO];
  _expandedViewerSize = [self bestSizeForSize:CGSizeZero
                                       device:device
                            constrainedToSize:parentFrame.size
                                        ratio:kDEViewerExpandedRatio
                                  forceResize:NO
                        accountForWindowTitle:YES];
  _expandedViewerSizeWithDeviceFrame = _expandedViewerSize;

  CGPoint centerOfParent = CGPointMake(CGRectGetMidX(parentFrame), CGRectGetMidY(parentFrame));
  CGSize frameSize = [self frameSizeForViewerStateExpanded:_viewerController.expanded];
  CGRect frame;
  if (_dockCorner == DEViewerDockCornerNone) {
    frame = {self.window.frame.origin, frameSize};
  } else {
    frame = [self frameByDockingToEdgeOfFrame:(CGRect) {centerOfParent, frameSize} dockCorner:_dockCorner];
  }

  if (animated) {
    [self.window animateWindowFrame:frame];
  } else {
    [self.window setFrame:frame display:YES];
  }
}

- (BOOL)deviceShouldSizeToWindow
{
  return [_device viewerWindowIsResizable];
}

- (void)updateMinimizedViewerFocusOutline
{
  BOOL hasFocusOutline = NO;
  // Don't show focus outline when either expanded or fullscreen
  if ([self.window isHovered] && !self.viewerExpanded && !self.window.isFullscreen) {
    hasFocusOutline = YES;
  }

  CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"borderWidth"];
  animation.duration = 0.08;
  animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
  animation.fromValue = @(_viewerController.view.layer.borderWidth);
  [_viewerController.view.layer addAnimation:animation forKey:@"borderWidth"];

  _viewerController.view.layer.borderWidth = hasFocusOutline ? 3 : 0;
  _viewerController.view.layer.borderColor = [NSColor fbeAccentColor].CGColor;
}

- (void)updateMinimizedWindowStyleMask
{
  if (self.viewerExpanded) {
    [self.window addWindowStyleMask:NSWindowStyleMaskResizable];
  } else {
    [self.window removeWindowStyleMask:NSWindowStyleMaskResizable];
  }
}

#pragma mark - NSTouchBar Support

- (void)toggleFullscreenViewer:(id)sender
{
  self.fullscreenViewer = !self.fullscreenViewer;
}

- (NSTouchBar *)makeTouchBar
{
  NSTouchBar *bar = [NSTouchBar new];
  bar.delegate = self;
  bar.defaultItemIdentifiers = @[ kDEFullScreenTouchBarIdentifier, NSTouchBarItemIdentifierOtherItemsProxy ];
  return bar;
}

- (NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier
{
  if ([identifier isEqualToString:kDEFullScreenTouchBarIdentifier]) {
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    NSString *imageName =
      self.fullscreenViewer ? NSImageNameTouchBarExitFullScreenTemplate : NSImageNameTouchBarEnterFullScreenTemplate;
    item.view = [NSButton buttonWithImage:[NSImage imageNamed:imageName]
                                   target:self
                                   action:@selector(toggleFullscreenViewer:)];
    return item;
  }
  return nil;
}

#pragma mark - DEViewerViewAppearanceDelegate

- (void)viewerDidUpdateAppearance
{
  [self _updateViewerWindowFrame];
}

- (void)_updateViewerWindowFrame
{
  if (self.window.isFullscreen) {
    return;
  }

  const auto setFrameWithAnimationIfRequired = [&](CGRect frame) {
    if (_viewerHasSetInitialFrame) {
      [self.window animateWindowFrame:frame];
    } else {
      [self.window setFrameWithoutAnimation:frame];
      _viewerHasSetInitialFrame = YES;
    }
  };

  // Flip everything if the orientation changed from when it was computed.
  BOOL landscape = self.deviceIsLandscape;
  if (_computedForLandscape != landscape && !(_device.isOnlyPortrait || _device.isOnlyLandscape)) {
    _computedForLandscape = landscape;

    // Flip all the sizes, shifting the toolbar height from the old height to the new one.
    _miniViewerSize = CGSizeMake(_miniViewerSize.height, _miniViewerSize.width);
    _expandedViewerSize = CGSizeMake(_expandedViewerSize.height, _expandedViewerSize.width);
    _expandedViewerSizeWithDeviceFrame =
      CGSizeMake(_expandedViewerSizeWithDeviceFrame.height, _expandedViewerSizeWithDeviceFrame.width);
  }

  if (self.viewerExpanded && !_viewerController.showDevice) {
    CGSize restrictedToSize = [self ensureSizeIsLargerThanMiniViewerAndFitsInParentWindow:_expandedViewerSize];
    _expandedViewerSize = [self optimalViewerSizeForDevice:_device
                                          restrictedToSize:restrictedToSize
                                     accountForWindowTitle:YES];

    CGRect viewerFrame = (CGRect) {self.window.frame.origin, _expandedViewerSize};
    CGRect windowFrame = [self frameByDockingToEdgeOfFrame:viewerFrame dockCorner:_dockCorner];
    setFrameWithAnimationIfRequired(windowFrame);
  } else if (self.viewerExpanded && _viewerController.showDevice) {
    // If our frame with device is smaller than our expanded frame then match the expanded frame to avoid weird animations
    if (_expandedViewerSizeWithDeviceFrame.width < _expandedViewerSize.width &&
        _expandedViewerSizeWithDeviceFrame.height < _expandedViewerSize.height) {
      _expandedViewerSizeWithDeviceFrame = _expandedViewerSize;
    }

    CGRect viewerFrame = (CGRect) {self.window.frame.origin, _expandedViewerSizeWithDeviceFrame};
    CGRect windowFrame = [self frameByDockingToEdgeOfFrame:viewerFrame dockCorner:_dockCorner];
    setFrameWithAnimationIfRequired(windowFrame);
  }
}

- (void)viewerDidUpdateFloatingHostContainerBounds
{
  if (!self.currentlyDocked) {
    // No-op when not docked
    return;
  }

  [self.window setFrameWithoutAnimation:[self frameByDockingToEdgeOfFrame:self.window.frame dockCorner:_dockCorner]];
}

- (BOOL)currentlyDocked
{
  return _dockCorner != DEViewerDockCornerNone;
}

- (BOOL)frame:(CGRect)frame isInsideEditorWindowWhenDocked:(BOOL)docked
{
  CGPoint cursorPosition = NSEvent.mouseLocation;
  NSInteger parentWindowNumber = [self viewerParentWindow].windowNumber;
  NSInteger windowNumber = [NSWindow windowNumberAtPoint:cursorPosition
                             belowWindowWithWindowNumber:self.window.windowNumber];
  return windowNumber == parentWindowNumber;
}

#pragma mark - DESafariToolbarControllerDelegate

- (void)tappedBack
{
  // Need to send to renderer
}

- (void)tappedForward
{
  // Need to send to renderer
}

#pragma mark - Recording

- (void)setRecordingMode:(BOOL)recordingMode
{
  DSetterReturnIfSameValue((BOOL)(_recordController != nil), recordingMode);

  _viewerController.recordingMode = recordingMode;

  if (recordingMode) {
    _recordController = [[DERecordController alloc] initWithDevice:_viewerController.device
                                                      sourceConfig:_viewerController.recordSourceConfig
                                                documentIdentifier:_editor.documentIdentifier
                                               documentEditorState:_editor.documentEditorState
                                               pixelcloudShortCode:_editor.pixelcloudShortCode
                                                   analyticsLogger:_editor.analyticsWithPatchStatistics];
    _recordController.delegate = self;
    [_recordController didEnterFullScreenWithWindow:self.window];
    _viewerToolbarController.recordingState = DEToolbarPreparedForRecording;

    [_editor.analyticsWithPatchStatistics trackRecordingWindowOpened];
  } else {
    self.processingRecording = NO; // Make sure we do not leave up the processing view.
    [_recordController didExitFullScreen];
    _viewerToolbarController.recordingState = DEToolbarNotRecording;
    _recordController = nil;
  }
}

- (void)recordStopOrCancelRequested
{
  [_recordController stopOrCancelRequested];
}

- (void)updateRecordingState
{
  // Sync up with recording mode from viewer controller when going fullscreen
  self.recordingMode = _viewerController.recordingMode;
}

#pragma mark - DERecordControllerDelegate

- (void)recordController:(DERecordController *)recordController
  shouldUpdateSourceConfig:(const DERecordSourceConfig &)sourceConfig
{
  [_viewerController updateRecordSourceConfig:sourceConfig];
}

- (void)recordControllerShouldPrepareForRecording:(DERecordController *)recordController
{
  auto __weak weakSelf = self;
  [_viewerController prepareForRecording:^(NSError *_Nullable error) {
    if (auto strongSelf = weakSelf) {
      [strongSelf->_recordController preloadFinished:error];
    }
  }];
}

- (void)recordControllerShouldBeginRecording:(DERecordController *)recordController
{
  _viewerToolbarController.recordingState = DEToolbarRecording;
  [_viewerController beginRecording];
}

- (void)recordController:(DERecordController *)recordController
  shouldEndRecordingWithCompletion:(void (^)(NSError *, NSURL *))completion
{
  _viewerToolbarController.recordingState = DEToolbarProcessingRecording;
  [_viewerController endRecordingWithCompletion:completion];

  self.processingRecording = YES;
}

- (void)recordControllerDidFailRecording:(DERecordController *)recordController
{
  self.processingRecording = NO;
}

- (void)recordController:(DERecordController *)recordController shouldUseVideoAsPreviewURL:(NSURL *)videoURL
{
  NSError *error;
  if (![_editor updatePreviewVideoURL:videoURL error:&error] && error) {
    [self.window presentError:error];
  }
}

- (void)recordControllerShouldEndRecordingMode:(DERecordController *)recordController
{
  self.recordingMode = NO;
}

- (NSString *)recordControllerDefaultNameForVideoFile:(DERecordController *)recordController
{
  NSString *fileName = [[[_editor documentTitle] stringByDeletingPathExtension] stringBySanitizingFileName];
  return [NSString stringWithFormat:@"%@.mov", fileName];
}

- (void)recordController:(DERecordController *)recordController
  shouldBeginShowingReviewView:(DERecordReviewView *)recordReviewView
{
  self.processingRecording = NO;

  DEViewerView *viewerView = (DEViewerView *)_viewerController.view;

  viewerView.shouldUpdateMousePointer = NO;

  // Position the record review view completely over the main viewer view.
  recordReviewView.frame = _viewerController.view.bounds;
  [viewerView addSubview:recordReviewView];
}

- (void)recordController:(DERecordController *)recordController
  shouldEndShowingReviewView:(DERecordReviewView *)recordReviewView
{
  // Remove the record review view from the main viewer view.
  [recordReviewView removeFromSuperview];

  DEViewerView *viewerView = (DEViewerView *)_viewerController.view;
  viewerView.shouldUpdateMousePointer = YES;
}

- (void)recordController:(DERecordController *)recordController
  zipDocumentWithCallback:(void (^)(NSURL *zipURL, NSError *zipError))callback
{
  [_editor zipDocumentWithCallback:callback];
}

- (NSArray<NSString *> *)recordControllerTagsForSharing:(DERecordController *)recordController
{
  return [_editor tagsForSharing];
}

// Grays out the screen and shows a spinner while processing
- (void)setProcessingRecording:(BOOL)processingRecording
{
  if (processingRecording) {
    if (!_processingView) {
      _processingView = [[DERecordProcessingView alloc] initWithFrame:NSZeroRect];
      NSView *contentView = self.window.contentView;
      _processingView.frame = contentView.bounds;
      [contentView addSubview:_processingView];
    }
  } else {
    [_processingView removeFromSuperview];
    _processingView = nil;
  }
}

#pragma mark - NSWindowDelegate

- (void)_handleWindowCloseOrMinimize
{
  if (!self.window.isFullscreen) {
    if (_dockCorner == DEViewerDockCornerNone) {
      // Re-dock into the editor
      _dockCorner = [self dockCornerForProposedFrame:self.window.frame velocity:{0, 0}];
      self.window.excludedFromWindowsMenu = YES;
      [self.viewerParentWindow addChildWindow:self.window ordered:NSWindowAbove];
    }
    // Minimize the viewer
    [self setViewerExpanded:NO];
    _editor.editor.focus = [DEEditorFocus graph];
  }
}

- (BOOL)windowShouldMinimizeToDock:(NSWindow *)window
{
  if (!self.currentlyDocked || window.isFullscreen) {
    return YES;
  }

  [self _handleWindowCloseOrMinimize];
  return NO;
}

- (void)orderOut
{
  _wasChildWhenClosed = self.window.parentWindow != nil;
  [self.window orderOut:self];
  self.window.fullscreenAllowed = NO; // Make sure it doesn't go fullscreen automatically when presented again
  _isOpen = NO;
  [self.delegate viewerWindowControllerDidCloseWindow:self];
  [self _updateVisibleState];

  // Unhide the cursor when the Viewer window closes.
  [DRCursor clearActiveTag:[DRCursor viewerTag]];

  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSWindowDidBecomeMainNotification
                                                object:self.delegate.viewerWindowParentWindow];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSWindowDidResignMainNotification
                                                object:self.delegate.viewerWindowParentWindow];
}

- (BOOL)windowShouldClose:(NSWindow *)sender
{
  // Don't close in fullscreen - just minimize
  if (self.window.isFullscreen) {
    [self.window toggleFullScreen:self];
  } else {
    [self orderOut];
  }
  return NO;
}

- (void)windowWillEnterFullScreen:(NSNotification *)notification
{
  // Make sure we can resize for fullscreen!
  [self.window addWindowStyleMask:NSWindowStyleMaskResizable];
  self.window.movableByWindowBackground = NO;
  [self.window setTitleBarHidden:NO];

  _editor.editor.focus = [DEEditorFocus viewer];
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification
{
  [self updateRecordingState];
  [self updateMinimizedViewerFocusOutline];
  [self.window setWindowHovered:YES];
}

- (void)windowWillExitFullScreen:(NSNotification *)notification
{
  self.recordingMode = NO;

  // Reset our window state
  self.window.movableByWindowBackground = !self.viewerExpanded;
  [self.window setTitleBarHidden:!self.viewerExpanded];
}

- (void)windowDidExitFullScreen:(NSNotification *)notification
{
  [self updateMinimizedWindowStyleMask];
  [self updateMinimizedViewerFocusOutline];

  // Make sure to update the mousePointer inside to NO, after exit full screen.
  // Otherwise the value is never updated during the animation and the mouse stays hidden until you hover the viewer again to cleanup the state.
  [self.window setWindowHovered:NO];
}

- (NSString *)windowTitleForDocumentDisplayName:(NSString *)displayName
{
  return NSLocalizedString(@"Viewer", nil);
}

- (NSArray<NSWindow *> *)customWindowsToExitFullScreenForWindow:(NSWindow *)window
{
  // Only do custom fullscreen animation when docked
  if (self.currentlyDocked) {
    return @[ self.window ];
  }
  return nil;
}

- (void)window:(NSWindow *)window startCustomAnimationToExitFullScreenWithDuration:(NSTimeInterval)duration
{
  CGSize frameSize = [self frameSizeForViewerStateExpanded:self.viewerExpanded];
  CGRect originalFrame = [self frameByDockingToEdgeOfFrame:(CGRect) {self.window.frame.origin, frameSize}
                                                dockCorner:self->_dockCorner];

  // Calculate frame based on potential parent so that we animate back to the right place
  // Don't animate with pop so we fit in with OS X fullscreen animations
  [NSAnimationContext
    runAnimationGroup:^(NSAnimationContext *_Nonnull context) {
      context.duration = duration;
      [self.window.animator setFrame:originalFrame display:YES];
    }
    completionHandler:^{
      // Add ourselves back as a floating viewer if required
      NSWindow *potentialParent = [self.delegate viewerWindowParentWindow];
      if (potentialParent) {
        [potentialParent addChildWindow:self.window ordered:NSWindowAbove];
      }
    }];
}

- (NSApplicationPresentationOptions)window:(NSWindow *)window
      willUseFullScreenPresentationOptions:(NSApplicationPresentationOptions)proposedOptions
{
  return (NSApplicationPresentationFullScreen | NSApplicationPresentationHideDock |
          NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationAutoHideToolbar);
}

- (void)windowWillStartLiveResize:(NSNotification *)notification
{
  [self.window invalidateWindowAnimation];
}

- (void)windowDidEndLiveResize:(NSNotification *)notification
{
  if (self.window.isFullscreen) {
    return;
  }

  if (_viewerController.expanded) {
    _expandedViewerSize = self.window.frame.size;
    if (_viewerController.showDevice) {
      _expandedViewerSizeWithDeviceFrame = self.window.frame.size;
    }
  }
  [self setWindowFrameToBeExpanded:_viewerController.expanded animated:YES];
}

- (void)animateWindowToEdgeOfEditorWithFrame:(CGRect)frame
{
  [self.window animateWindowFrame:[self frameByDockingToEdgeOfFrame:frame dockCorner:_dockCorner]];
}

- (void)setViewerExpanded:(BOOL)expanded
{
  DSetterReturnIfSameValue(_viewerController.expanded, expanded);
  [self _forceViewerExpansionChange:expanded animated:YES];
}

- (void)_forceViewerExpansionChange:(BOOL)expanded animated:(BOOL)animated
{
  if (_device.viewerWindowNative) {
    [self notifyDelegateOfViewerSize:expanded];
  }

  _viewerController.expanded = expanded;
  self.window.movableByWindowBackground = !expanded;
  [self.window setTitleBarHidden:!expanded];
  [self updateMinimizedViewerFocusOutline];
  [self updateMinimizedWindowStyleMask];
  [self setWindowFrameToBeExpanded:expanded animated:animated];
}

- (BOOL)viewerExpanded
{
  return _viewerController.expanded;
}

- (void)windowDidResignKey:(NSNotification *)notification
{
  [self _updateVisibleState];

  if (self.window.isFullscreen) {
    return;
  }

  // Reset focus to the canvas
  [_editor focusFirstArtboardIfNoPatchesSelected];
}

- (void)windowDidBecomeKey:(NSNotification *)notification
{
  _editor.editor.focus = [DEEditorFocus viewer];
  [self _updateVisibleState];
}

// This notification is for the parent window (the Editor window)
- (void)windowDidBecomeMain:(NSNotification *)notification
{
  [self _updateVisibleState];
}

// This notification is for the parent window (the Editor window)
- (void)windowDidResignMain:(NSNotification *)notification
{
  [self _updateVisibleState];
}

- (void)windowDidChangeOcclusionState:(NSNotification *)notification
{
  // Called when window is no longer visible, such as when fullscreened and swiped away.
  [self _updateVisibleState];
}

- (void)activeSpaceDidChange:(NSNotification *)notification
{
  // Called when the Space changes. When switching between fullscreen apps this is the notification we get
  [self _updateVisibleState];
}

// Computes current paused state based window status and passes to content view controller.
- (void)_updateVisibleState
{
  BOOL windowVisible = NO;
  if (self.window.isKeyWindow || self.viewerParentWindow.isMainWindow) {
    BOOL nonOccluded = 0 != (self.window.occlusionState & NSWindowOcclusionStateVisible);
    windowVisible = self.window.isVisible && nonOccluded && self.window.isOnActiveSpace && !self.window.isMiniaturized;
  }

  [self.delegate viewerWindowUpdatedVisibleState:windowVisible];
}

- (void)willRestart
{
  [_editor dismissPopovers];
}

- (BOOL)windowShouldZoom:(NSWindow *)window toFrame:(NSRect)newFrame
{
  return !self.currentlyDocked;
}

- (NSSize)windowWillResize:(NSWindow *)sender toSize:(NSSize)frameSize
{
  // Always clear the cursor on resize or we would risk the mouse to disappear.
  [DRCursor clearActiveTag:[DRCursor viewerTag]];

  // Don't try to restrict sizing when fullscreen or not docked
  if (!self.currentlyDocked || sender.isFullscreen) {
    return frameSize;
  }

  // Prevent resizing the mini viewer
  if (!_viewerController.expanded) {
    return self.window.frame.size;
  }

  // Don't restrict when the device frame is visible
  if (_viewerController.expanded && (_device.viewerWindowNative || _viewerController.showDevice)) {
    return frameSize;
  }

  // Maintain aspect ratio for the current device and ensure it fits nicely
  return [self optimalViewerSizeForDevice:_device
                         restrictedToSize:[self ensureSizeIsLargerThanMiniViewerAndFitsInParentWindow:frameSize]
                    accountForWindowTitle:self.viewerExpanded];
}

- (void)notifyDelegateOfViewerSize:(BOOL)expanded
{
  CGSize size = self.viewerSize;
  if (expanded) {
    size = [self viewerSizeByRemovingTitleBarHeight:size];
  }
  [self.delegate viewerWindowController:self didResizeToSize:size];
}

- (void)windowDidResize:(NSNotification *)notification
{
  [self notifyDelegateOfViewerSize:self.viewerExpanded];
}

#pragma mark - DEViewerWindowDelegate

- (NSWindow *)floatingWindowParent
{
  return [self.delegate viewerWindowParentWindow];
}

- (void)window:(NSWindow *)window hoverUpdated:(BOOL)hovered
{
  [self updateMinimizedViewerFocusOutline];
}

- (void)windowBeganDragging:(NSWindow *)window
{
  _dockedWhenBeginDragging = self.currentlyDocked;
  [self.window invalidateWindowAnimation];
}

- (void)window:(NSWindow *)window draggingUpdatedWithCalculatedFrame:(CGRect)frame
{
  BOOL insideParentFrame = [self frame:frame isInsideEditorWindowWhenDocked:_dockedWhenBeginDragging];

  // Only allow undocking when viewer is expanded
  if (_dockedWhenBeginDragging && !insideParentFrame) {
    [self scheduleDockChangeWithContext:DEViewerDragInformationContextUndocking];
  } else if (!_dockedWhenBeginDragging && insideParentFrame) {
    [self scheduleDockChangeWithContext:DEViewerDragInformationContextDocking];
  } else {
    [self invalidateDockChange];
    _viewerController.dragInfoView.visible = NO;
  }
}

- (void)window:(NSWindow *)window endedDraggingWithVelocity:(CGVector)velocity resultingFrame:(CGRect)resultingFrame
{
  [self invalidateDockChange];
  BOOL canChangeDockStatus = _viewerController.dragInfoView.visible;
  _viewerController.dragInfoView.visible = NO;

  BOOL insideParentFrame = [self frame:resultingFrame isInsideEditorWindowWhenDocked:_dockedWhenBeginDragging];
  BOOL calculateDockCorner = YES;
  BOOL animateFrameAfterDockingChange = NO;
  CGRect animateFrame = resultingFrame;

  // Don't try to dock if we are outside of the window
  if (!insideParentFrame) {
    if (canChangeDockStatus && _dockedWhenBeginDragging) {
      // Undock from parent
      _dockCorner = DEViewerDockCornerNone;
      _expandedWhenUndocked = self.viewerExpanded;
      self.viewerExpanded = YES;
      animateFrame.size = [self frameSizeForViewerStateExpanded:YES]; // Force expanded/device expanded
      self.window.excludedFromWindowsMenu = NO;
      [self.window.parentWindow removeChildWindow:self.window];
      animateFrameAfterDockingChange = YES;
      self.window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    }
    calculateDockCorner = NO;
  }

  if ((self.currentlyDocked || canChangeDockStatus) && calculateDockCorner) {
    if (canChangeDockStatus && !_dockedWhenBeginDragging) {
      // Redock in parent
      self.viewerExpanded = _expandedWhenUndocked;
      [self setWindowFrameToBeExpanded:self.viewerExpanded animated:YES];
      animateFrame.size = [self frameSizeForViewerStateExpanded:self.viewerExpanded];
      self.window.excludedFromWindowsMenu = YES;
      [self.viewerParentWindow addChildWindow:self.window ordered:NSWindowAbove];
      // Only animate if our frame is going to change size
      animateFrameAfterDockingChange = !_expandedWhenUndocked;
      self.window.collectionBehavior =
        NSWindowCollectionBehaviorFullScreenPrimary | NSWindowCollectionBehaviorFullScreenDisallowsTiling;
    }
    _dockCorner = [self dockCornerForProposedFrame:resultingFrame velocity:{0, 0}];
  }

  [self.window setFrameWithoutAnimation:resultingFrame];
  if (animateFrameAfterDockingChange) {
    resultingFrame = animateFrame;
  }
  [self.window invalidateWindowAnimation];
  if (self.currentlyDocked) {
    [self animateWindowToEdgeOfEditorWithFrame:resultingFrame];
  } else {
    [self.window animateWindowFrame:resultingFrame];
  }
}

- (void)windowWasClicked:(NSWindow *)window
{
  if (self.window.isFullscreen) {
    return;
  }

  // We only care if we aren't expanded
  if (_viewerController.expanded) {
    return;
  }
  [self setViewerExpanded:YES];
  _editor.editor.focus = [DEEditorFocus viewer];
}

- (void)window:(NSWindow *)window updateCursorForMouseInside:(BOOL)mouseInside
{
  _viewerController.mousePointerInside = mouseInside;
}

- (void)windowReceivedCancelOperation:(NSWindow *)window
{
  if (_recordController) {
    [_recordController stopOrCancelRequested];
  } else if (self.fullscreenViewer) {
    self.fullscreenViewer = NO;
  }
}

#pragma mark - Frame Helpers

- (CGSize)bestSizeForSize:(CGSize)size
                   device:(DEDeviceInfo *)device
        constrainedToSize:(CGSize)constraintSize
                    ratio:(CGFloat)ratio
              forceResize:(BOOL)forceResize
    accountForWindowTitle:(BOOL)accountForWindowTitle
{
  CGFloat ratioConstraint = MIN(constraintSize.width, constraintSize.height) * ratio;
  CGSize optimalSize = [self optimalViewerSizeForDevice:device
                                       restrictedToSize:{ratioConstraint, ratioConstraint}
                                  accountForWindowTitle:accountForWindowTitle];
  if ((size.width < optimalSize.width || size.height < optimalSize.height) || forceResize) {
    return optimalSize;
  }
  return [self optimalViewerSizeForDevice:device restrictedToSize:size accountForWindowTitle:accountForWindowTitle];
}

- (CGSize)frameSizeForViewerStateExpanded:(BOOL)expanded
{
  CGSize frameSize = CGSizeZero;
  if (expanded) {
    if (_viewerController.showDevice) {
      frameSize = _expandedViewerSizeWithDeviceFrame;
    } else {
      frameSize = _expandedViewerSize;
    }
  } else {
    frameSize = _miniViewerSize;
  }
  return frameSize;
}

- (void)setWindowFrameToBeExpanded:(BOOL)expanded animated:(BOOL)animated
{
  CGSize frameSize = [self frameSizeForViewerStateExpanded:expanded];
  CGRect finalFrame = [self frameByDockingToEdgeOfFrame:(CGRect) {self.window.frame.origin, frameSize}
                                             dockCorner:_dockCorner];
  if (animated) {
    [self.window invalidateWindowAnimation];
    [self.window animateWindowFrame:finalFrame];
  } else {
    [self.window setFrameWithoutAnimation:finalFrame];
  }
}

- (CGSize)viewerSizeByRemovingTitleBarHeight:(CGSize)sizeToFit
{
  // We need to remove the height of the title bar to ensure the screen takes up all available space
  CGRect contentRect = [_viewerController.view visibleRectInWindowForRect:_viewerController.view.bounds];
  sizeToFit.height -= (_viewerController.view.bounds.size.height - contentRect.size.height);
  return sizeToFit;
}

- (CGSize)optimalViewerSizeForDevice:(DEDeviceInfo *)device
                    restrictedToSize:(CGSize)constraint
               accountForWindowTitle:(BOOL)accountForWindowTitle
{
  // Make sure we fit inside the constraint
  CGSize sizeToFit = device.defaultScreenSize;
  if (self.deviceIsLandscape) {
    sizeToFit = (CGSize) {sizeToFit.height, sizeToFit.width};
  }
  CGFloat constraintAspect = constraint.width / constraint.height;
  CGFloat screenAspect = sizeToFit.width / sizeToFit.height;

  CGFloat scaleFactor = 1;
  if (constraintAspect > screenAspect) {
    scaleFactor = (constraint.height / sizeToFit.height);
    sizeToFit = CGSizeMake(sizeToFit.width * scaleFactor, constraint.height);
  } else {
    scaleFactor = (constraint.width / sizeToFit.width);
    sizeToFit = CGSizeMake(constraint.width, sizeToFit.height * scaleFactor);
  }

  if (accountForWindowTitle) {
    CGRect contentRect = [_viewerController.view visibleRectInWindowForRect:_viewerController.view.bounds];
    sizeToFit.height += (_viewerController.view.bounds.size.height - contentRect.size.height);
  }

  return roundSizeToPixelGrid(constrainSizeToSize(sizeToFit, constraint),
                              std::max(self.window.backingScaleFactor, 1.0));
}

- (DEViewerDockCorner)dockCornerForProposedFrame:(CGRect)frame velocity:(CGVector)velocity
{
  // Take velocity into account so you can flick the window between edges
  frame.origin = CGPointMake(frame.origin.x + velocity.dx, frame.origin.y + velocity.dy);
  CGPoint frameCenter = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
  CGRect parentFrame = self.parentWindowRectForFloatingViewer;
  CGPoint parentCenter = CGPointMake(CGRectGetMidX(parentFrame), CGRectGetMidY(parentFrame));
  if (frameCenter.x < parentCenter.x && frameCenter.y > parentCenter.y) {
    return DEViewerDockCornerTopLeft;
  } else if (frameCenter.x < parentCenter.x && frameCenter.y < parentCenter.y) {
    return DEViewerDockCornerBottomLeft;
  } else if (frameCenter.x > parentCenter.x && frameCenter.y > parentCenter.y) {
    return DEViewerDockCornerTopRight;
  } else if (frameCenter.x > parentCenter.x && frameCenter.y < parentCenter.y) {
    return DEViewerDockCornerBottomRight;
  }
  return DEViewerDockCornerBottomRight;
}

- (CGRect)frameByDockingToEdgeOfFrame:(CGRect)frame dockCorner:(DEViewerDockCorner)dockCorner
{
  CGRect parentFrame = self.parentWindowRectForFloatingViewer;

  CGPoint frameOrigin = frame.origin;

  CGPoint (^pointByDockingTop)(CGPoint point) = ^(CGPoint point) {
    point.y = parentFrame.origin.y + ((parentFrame.size.height - frame.size.height) - kDEViewerParentWindowPadding);
    return point;
  };
  CGPoint (^pointByDockingBottom)(CGPoint point) = ^(CGPoint point) {
    point.y = parentFrame.origin.y + kDEViewerParentWindowPadding;
    return point;
  };
  CGPoint (^pointByDockingLeft)(CGPoint point) = ^(CGPoint point) {
    point.x = parentFrame.origin.x + kDEViewerParentWindowPadding;
    return point;
  };
  CGPoint (^pointByDockingRight)(CGPoint point) = ^(CGPoint point) {
    point.x = parentFrame.origin.x + ((parentFrame.size.width - frame.size.width) - kDEViewerParentWindowPadding);
    return point;
  };

  switch (dockCorner) {
    case DEViewerDockCornerTopLeft:
      frameOrigin = pointByDockingLeft(pointByDockingTop(frameOrigin));
      break;
    case DEViewerDockCornerTopRight:
      frameOrigin = pointByDockingRight(pointByDockingTop(frameOrigin));
      break;
    case DEViewerDockCornerBottomLeft:
      frameOrigin = pointByDockingLeft(pointByDockingBottom(frameOrigin));
      break;
    case DEViewerDockCornerBottomRight:
      frameOrigin = pointByDockingRight(pointByDockingBottom(frameOrigin));
      break;
    case DEViewerDockCornerNone:
      // Don't do any docking here
      break;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEViewerDockCorner, dockCorner);
      break;
  }

  return (CGRect) {frameOrigin, frame.size};
}

- (CGSize)ensureSizeIsLargerThanMiniViewerAndFitsInParentWindow:(CGSize)size
{
  CGSize parentSize = self.parentWindowRectForFloatingViewer.size;
  CGSize expandedMinimumSize = {MAX(kDEViewerMinimumSize.width, _miniViewerSize.width),
                                MAX(kDEViewerMinimumSize.height, _miniViewerSize.height)};
  if (size.width < expandedMinimumSize.width) {
    size.width = expandedMinimumSize.width;
  }
  if (size.height < expandedMinimumSize.height) {
    size.height = expandedMinimumSize.height;
  }
  if (size.width > parentSize.width - (kDEViewerParentWindowPadding * 2)) {
    size.width = parentSize.width - (kDEViewerParentWindowPadding * 2);
  }
  if (size.height > parentSize.height - (kDEViewerParentWindowPadding * 2)) {
    size.height = parentSize.height - (kDEViewerParentWindowPadding * 2);
  }
  return {
    roundToPixelGrid(MAX(kDEViewerMinimumSize.width, size.width), std::max(self.window.backingScaleFactor, 1.0)),
    roundToPixelGrid(MAX(kDEViewerMinimumSize.height, size.height), std::max(self.window.backingScaleFactor, 1.0))};
}

- (BOOL)deviceIsLandscape
{
  diamond::engine::DeviceOrientation deviceOrientation = ((DEViewerView *)_viewerController.view).deviceOrientation;
  return deviceOrientationIsLandscape(deviceOrientation);
}

#pragma mark - Docking/Undocking Helpers

- (void)invalidateDockChange
{
  if (_undockTimer.isValid) {
    [_undockTimer invalidate];
  }
}

- (void)scheduleDockChangeWithContext:(DEViewerDragInformationContext)context
{
  // If we already have a valid undock timer with the same context then we shouldn't schedule new ones
  if (_undockTimer.isValid) {
    if ([_undockTimer.userInfo[@"dock"] unsignedIntegerValue] == context) {
      return;
    }
  }
  _undockTimer = [NSTimer scheduledTimerWithTimeInterval:0.2
                                              weakTarget:self
                                                selector:@selector(dockChangeOccured:)
                                                userInfo:@{@"dock" : @(context)}
                                                 repeats:NO];
}

- (void)dockChangeOccured:(NSTimer *)timer
{
  DEViewerDragInformationContext context =
    (DEViewerDragInformationContext)[timer.userInfo[@"dock"] unsignedIntegerValue];
  _viewerController.dragInfoView.context = context;
  _viewerController.dragInfoView.visible = YES;
}

#pragma mark - DEEditorWindowChild

- (NSWindow *)editorWindowChildWindow
{
  return self.window;
}

- (void)editorWindowDidAdjustDividerPosition:(CGFloat)dividerPosition
{
  [self.window setFrame:[self frameByDockingToEdgeOfFrame:self.window.frame dockCorner:_dockCorner] display:YES];
}

- (void)editorWindowWillBeginMoving
{
  if (!self.currentlyDocked) {
    return;
  }

  [self.window invalidateWindowAnimation];
}

- (void)editorWindowDidMove
{
  if (!self.currentlyDocked) {
    return;
  }

  [self.window invalidateWindowAnimation];
  if (!self.window.isFullscreen) {
    CGRect newFrame = {CGPointZero, [self frameSizeForViewerStateExpanded:_viewerController.expanded]};
    [self.window setFrame:[self frameByDockingToEdgeOfFrame:newFrame dockCorner:_dockCorner] display:YES];
  }
}

- (void)editorWindowDidResizeToFrame:(CGRect)frame
{
  // Update our device sizes
  DEDeviceInfo *device = _device;
  _miniViewerSize = [self bestSizeForSize:_miniViewerSize
                                   device:device
                        constrainedToSize:frame.size
                                    ratio:kDEViewerMiniRatio
                              forceResize:YES
                    accountForWindowTitle:NO];
  // Constrain to a size that's smaller than the parent and larger than the mini viewer
  _expandedViewerSize = [self ensureSizeIsLargerThanMiniViewerAndFitsInParentWindow:_expandedViewerSize];
  _expandedViewerSize = [self bestSizeForSize:_expandedViewerSize
                                       device:device
                            constrainedToSize:frame.size
                                        ratio:kDEViewerExpandedRatio
                                  forceResize:NO
                        accountForWindowTitle:YES];

  // If we haven't set the device frame size then set to match the expanded size
  if (CGSizeEqualToSize(_expandedViewerSizeWithDeviceFrame, CGSizeZero)) {
    _expandedViewerSizeWithDeviceFrame = _expandedViewerSize;
  } else {
    _expandedViewerSizeWithDeviceFrame =
      [self ensureSizeIsLargerThanMiniViewerAndFitsInParentWindow:_expandedViewerSizeWithDeviceFrame];
  }

  if (!self.window.isFullscreen && self.currentlyDocked) {
    CGRect newFrame = {CGPointZero, [self frameSizeForViewerStateExpanded:_viewerController.expanded]};
    [self.window setFrame:[self frameByDockingToEdgeOfFrame:newFrame dockCorner:_dockCorner] display:YES];
  }
}

@end
