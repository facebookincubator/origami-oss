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

#import "DEViewerView.h"
#import "DEViewerView+Private.h"

#import <Carbon/Carbon.h>
#import <Common/DRColor+MainColorSpace.h>
#import <Common/DRCursor.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <DesktopUIUtils/NSWindow+DEAdditions.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DEStyle.h>
#import <EditorUtils/DEAnimationUtils.h>
#import <EditorUtils/NSBundle+ImageLoading.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSEvent+DAdditions.h>
#import <ViewUtils/DELayerUtils.h>
#import <ViewUtils/DENodeMacCompatibility.h>
#import <ViewUtils/NSView+BackingScaleFactor.h>
#import <diamond/foundation/device_orientation.h>
#import <diamond/utils/random.h>
#import <pop/POP.h>

#import "DEViewerDragInformationView.h"
#import "DEViewerOverlayView.h"
#import "DEViewerWindowController.h"

using diamond::engine::DeviceOrientation;
using diamond::engine::InterfaceOrientation;

static inline DEEdgeInsets DEEdgeInsetsRotateRight(DEEdgeInsets inset)
{
  return (DEEdgeInsets) {
    .top = inset.left,
    .left = inset.bottom,
    .bottom = inset.right,
    .right = inset.top,
  };
}

static inline DEEdgeInsets DEEdgeInsetsRotateLeft(DEEdgeInsets inset)
{
  return (DEEdgeInsets) {
    .top = inset.right,
    .left = inset.top,
    .bottom = inset.left,
    .right = inset.bottom,
  };
}

static inline DEEdgeInsets DEEdgeInsetsInvert(DEEdgeInsets inset)
{
  return (DEEdgeInsets) {
    .top = inset.bottom,
    .left = inset.right,
    .bottom = inset.top,
    .right = inset.left,
  };
}

@implementation DEViewerView {
  CALayer *_deviceBackgroundLayer;
  // The device's images, kept while their files are unchanged so a device updated again and again doesn't reload them.
  NSDictionary<NSString *, NSImage *> *_deviceImagesByFile;
  DEView *_deviceOverlay;
  DEView *_screen;
  NSView *_rendererView;

  // Everything that must show up above the renderer should be in DEViewerOverlayView.
  DEViewerOverlayView *_overlay;

  // Prevents bleed-through of the screen around the antialiased edges
  CALayer *_screenBackingLayer;
  CALayer *_handsLayer;
  CALayer *_shadowLeft;
  CALayer *_shadowCenter;
  CALayer *_shadowRight;

  NSTextField *_pausedText;
  DEView *_pausedOverlay;

  uint64_t _randomHandSeed;

  CGFloat _defaultDeviceOrientationDegrees;
  CGFloat _deviceOrientationDegreesStatic;
  // How the last layout placed the hands, kept to invert it.
  CGFloat _handsTargetScale;
  CGSize _handSideFactor;
  CGFloat _interfaceOrientationDegreesStatic;

  CGSize _deviceImageSize;
  DEEdgeInsets _screenInsets;
  DEEdgeInsets _deviceInsets;

  NSColor *_washColor;

  NSMutableDictionary *_specialModifiersCharacterMap;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (!self) {
    return nil;
  }

  self.layer.backgroundColor = [NSColor whiteColor].CGColor;
  self.userInteractionEnabled = YES;

  self.wantsMouseMovedEvents = YES;
  self.mouseEventTrackingMode = DEViewTrackingModeActiveApp;

  _showDevice = NO;
  _showDeviceProgress = 0;

  _showHand = (DEPreferences.rememberAdditionalWindowSettings && DEPreferences.deviceHandVisible);
  _showHandProgress = _showHand;
  _handIndex = DEPreferences.rememberAdditionalWindowSettings ? DEPreferences.lastSelectedHand : 0;
  _leftHanded = DEPreferences.rememberAdditionalWindowSettings ? DEPreferences.lastLeftHanded : YES;
  _randomHandSeed = DEPreferences.rememberAdditionalWindowSettings ? 0 : randomSeedWithTime();

  _onlyShowScreen = NO;
  _onlyShowScreenProgress = 0;
  _showTouchPoint = YES;

  _shadowLeft = [CALayer new];
  [_shadowLeft de_disableActions];
  _shadowLeft.contents = [self.class bundleImageNamed:@"ShadowLeft"];
  _shadowLeft.contentsGravity = kCAGravityResize;
  [self.layer addSublayer:_shadowLeft];

  _shadowCenter = [CALayer new];
  [_shadowCenter de_disableActions];
  _shadowCenter.contents = [self.class bundleImageNamed:@"ShadowMiddle"];
  _shadowCenter.contentsGravity = kCAGravityResize;
  [self.layer addSublayer:_shadowCenter];

  _shadowRight = [CALayer new];
  [_shadowRight de_disableActions];
  _shadowRight.contents = [self.class bundleImageNamed:@"ShadowRight"];
  _shadowRight.contentsGravity = kCAGravityResize;
  [self.layer addSublayer:_shadowRight];

  _handsLayer = [CALayer new];
  [_handsLayer de_disableActions];
  _handsLayer.minificationFilter = kCAFilterTrilinear;
  _handsLayer.minificationFilterBias = -0.5;
  _handsLayer.contentsGravity = kCAGravityCenter;
  _handsLayer.bounds = (CGRect) {.size = {100, 100}};
  [self.layer addSublayer:_handsLayer];

  _deviceBackgroundLayer = [CALayer new];
  [_deviceBackgroundLayer de_disableActions];
  _deviceBackgroundLayer.minificationFilter = kCAFilterTrilinear;
  _deviceBackgroundLayer.minificationFilterBias = -0.5;
  _deviceBackgroundLayer.contentsGravity = kCAGravityTopRight;
  [self.layer addSublayer:_deviceBackgroundLayer];

  _screenBackingLayer = [CALayer new];
  [_screenBackingLayer de_disableActions];
  _screenBackingLayer.backgroundColor = [NSColor blackColor].CGColor;
  [self.layer addSublayer:_screenBackingLayer];

  _screen = [[DEView alloc] initWithFrame:NSZeroRect];
  _screen.layer.masksToBounds = YES;
  _screen.layer.shouldRasterize = YES;
  _screen.layer.rasterizationScale = 2.0;
  _screen.layer.minificationFilter = @"lanczos";
  _screen.layer.backgroundColor = [NSColor colorWithWhite:0.12 alpha:1].CGColor;
  _screen.userInteractionEnabled = NO;
  [_screen.layer setValue:@NO forKey:@"allowsEdgeAntialiasing"];
  [self addSubview:_screen];

  _deviceOverlay = [DEView new];
  [_deviceOverlay.layer de_disableActions];
  _deviceOverlay.layer.minificationFilter = kCAFilterTrilinear;
  _deviceOverlay.layer.minificationFilterBias = -0.5;
  _deviceOverlay.layer.contentsGravity = kCAGravityTopRight;
  [self addSubview:_deviceOverlay];

  _overlay = [[DEViewerOverlayView alloc] initWithFrame:frame];
  _overlay.autoHideTouchHint = _autoHideTouchHint;
  _overlay.scaleTouchHintWithForce = _scaleTouchHintWithForce;
  [self addSubview:_overlay];

  _pausedText = [NSTextField new];
  _pausedText.bezeled = NO;
  _pausedText.drawsBackground = NO;
  _pausedText.selectable = NO;
  _pausedText.editable = NO;
  _pausedText.stringValue =
    NSLocalizedString(@"Paused", @"Text overlaid on viewer to indicate that the prototype is paused");
  _pausedText.textColor = [NSColor whiteColor];
  _pausedOverlay = [[DEView alloc] initWithFrame:CGRectZero];
  _pausedOverlay.backgroundColor = [NSColor grayColor];
  [self addSubview:_pausedOverlay];
  [_pausedOverlay addSubview:_pausedText];

  _dragInfoView = [[DEViewerDragInformationView alloc] initWithFrame:self.bounds];
  _dragInfoView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [self addSubview:_dragInfoView];

  self.acceptsTouchEvents = YES;
  _shouldUpdateMousePointer = YES;

  _interfaceOrientation = diamond::engine::InterfaceOrientationInvalid;
  _deviceOrientation = diamond::engine::DeviceOrientationInvalid;

  _specialModifiersCharacterMap = [NSMutableDictionary new];

  self.expanded = YES;
  return self;
}

- (void)setBackgroundColor:(NSColor *)backgroundColor
{
  _washColor = backgroundColor;
  [self setNeedsLayout];
}

- (nullable NSImage *)_deviceImageAtURL:(nullable NSURL *)url
                            loadingInto:(NSMutableDictionary<NSString *, NSImage *> *)imagesByFile
{
  if (!url) {
    return nil;
  }
  NSDate *modified;
  [url removeCachedResourceValueForKey:NSURLContentModificationDateKey];
  [url getResourceValue:&modified forKey:NSURLContentModificationDateKey error:nil];
  NSString *const file = [NSString stringWithFormat:@"%@ %f", url.path, modified.timeIntervalSinceReferenceDate];
  NSImage *image = _deviceImagesByFile[file] ?: [[NSImage alloc] initWithContentsOfURL:url];
  imagesByFile[file] = image;
  return image;
}

- (void)_updateDeviceImage
{
  if (_device) {
    _screen.frame = (CGRect) {.size = _device.defaultScreenSize};
    _screen.layer.rasterizationScale = _device.screenScale;

    if (!_device.viewerWindowNative) {
      // Make sure that we are using a supported color for this device.
      NSString *deviceColor = _deviceColor;
      if (![_device hasImageForColor:deviceColor]) {
        if (NSString *const deviceImageDefault = _device.deviceImageDefault;
            deviceImageDefault.length && [_device hasImageForColor:deviceImageDefault]) {
          deviceColor = deviceImageDefault;
        } else if ([_device hasImageForColor:kDeviceDefaultColor]) {
          deviceColor = kDeviceDefaultColor;
        } else {
          deviceColor = _device.deviceImages.allKeys.firstObject ?: _device.deviceOverlayImages.allKeys.firstObject;
        }
      }

      // Get the background image, if there is one for this device.
      NSURL *deviceBackgroundImageURL = _device.deviceImages[deviceColor]; // Can be nil
      NSMutableDictionary<NSString *, NSImage *> *imagesByFile = [NSMutableDictionary dictionary];
      NSImage *deviceBackgroundImage = [self _deviceImageAtURL:deviceBackgroundImageURL loadingInto:imagesByFile];

      // Get the overlay image, if there is one for this device.
      NSURL *deviceOverlayImageURL = _device.deviceOverlayImages[deviceColor]; // Can be nil
      NSImage *deviceOverlayImage = [self _deviceImageAtURL:deviceOverlayImageURL loadingInto:imagesByFile];
      _deviceImagesByFile = imagesByFile;

      // Both device images should be the same size, so we just use whichever one exists for calculations.
      NSImage *deviceImage = deviceBackgroundImage ?: deviceOverlayImage;
      CGFloat contentsScale = _device.screenScale * _device.deviceImageScale;
      // At a scale of 0 the image would be infinitely large, which Core Animation raises an exception for.
      BOOL hasImage = deviceImage != nil && contentsScale > 0;

      CGSize imageSize = hasImage ? (CGSize) {
          deviceImage.size.width / contentsScale,
          deviceImage.size.height / contentsScale,
        } : CGSizeZero;

      // Figure out the actual scale of the image
      CGFloat deviceImageScale = 1.0;
      if (hasImage) {
        NSImageRep *rep = deviceImage.representations.firstObject;
        deviceImageScale = imageSize.width / rep.pixelsWide ?: 1.0;
      }

      // Compute device image size with adjustments to expand/contract for offsets
      _deviceImageSize = {
        imageSize.width - _device.deviceImageOffset.width * deviceImageScale,
        imageSize.height - _device.deviceImageOffset.height * deviceImageScale,
      };

      _deviceInsets = {
        .top = _device.deviceInsets.top * deviceImageScale,
        .left = _device.deviceInsets.left * deviceImageScale,
        .bottom = _device.deviceInsets.bottom * deviceImageScale,
        .right = _device.deviceInsets.right * deviceImageScale,
      };

      // If the default device orientation is rotated, then we need to rotate the screen insets.
      switch (_device.defaultDeviceOrientation) {
        case diamond::engine::DeviceOrientation::DevicePortrait:
        default:
          _screenInsets = _deviceInsets;
          break;
        case diamond::engine::DeviceOrientation::DeviceLandscapeLeft:
          _screenInsets = DEEdgeInsetsRotateRight(_deviceInsets);
          break;
        case diamond::engine::DeviceOrientation::DeviceLandscapeRight:
          _screenInsets = DEEdgeInsetsRotateLeft(_deviceInsets);
          break;
        case diamond::engine::DeviceOrientation::DevicePortraitUpsideDown:
          _screenInsets = DEEdgeInsetsInvert(_deviceInsets);
          break;
      }

      NSRect deviceLayerBounds = {.size = _deviceImageSize};

      _deviceBackgroundLayer.contents = deviceBackgroundImage;
      _deviceBackgroundLayer.contentsScale = contentsScale;
      _deviceBackgroundLayer.bounds = deviceLayerBounds;

      _deviceOverlay.layer.contents = deviceOverlayImage;
      _deviceOverlay.layer.contentsScale = contentsScale;
      _deviceOverlay.frame = deviceLayerBounds;

      _handsLayer.contentsScale = _device.screenScale / _device.handsImageScale;
      if (_showHand) {
        _handsLayer.contents = _showHand ? [self currentHandAtIndex:_handIndex] : nil;
      }

      // Hide the device and screen backing if there is no image for the device.
      _deviceBackgroundLayer.hidden = deviceBackgroundImage == nil;
      _deviceOverlay.layer.hidden = deviceOverlayImage == nil;
      if (!hasImage) {
        CGFloat outset = 40;
        // Round the corners on this guy to show something
        _screenBackingLayer.cornerRadius = outset;

        // TODO: this probably doesn't work well
        _screenBackingLayer.bounds = CGRectInset((CGRect) {.size = _device.defaultScreenSize}, -outset, -outset);
      } else {
        _screenBackingLayer.bounds = CGRectInset((CGRect) {.size = _device.defaultScreenSize}, -1, -1);
      }
    } else {
      _deviceImagesByFile = nil;
      _deviceImageSize = CGSizeZero;
      _deviceInsets = NSEdgeInsetsZero;
      _screenInsets = NSEdgeInsetsZero;

      _deviceBackgroundLayer.hidden = YES;
      _deviceBackgroundLayer.contents = nil;

      _deviceOverlay.layer.hidden = YES;
      _deviceOverlay.layer.contents = nil;

      _handsLayer.hidden = YES;
      _handsLayer.contents = nil;

      _screenBackingLayer.bounds = CGRectInset(_screen.bounds, -4, -4);
    }
  }
  [self setNeedsLayout];
}

- (void)setRendererView:(NSView *)rendererView
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_rendererView, rendererView);

  [_rendererView removeFromSuperview];

  _rendererView = rendererView;
  _overlay.mouseEventPassthroughView = rendererView;

  [_screen addSubview:_rendererView];

  [self setNeedsLayout];
}

- (void)setDeviceOrientation:(diamond::engine::DeviceOrientation)deviceOrientation
{
  DSetterReturnIfSameValue(_deviceOrientation, deviceOrientation);

  BOOL initial = _deviceOrientation == diamond::engine::DeviceOrientationInvalid;

  _deviceOrientation = deviceOrientation;

  [self _updateDeviceOrientationAnimated:!initial];
}

- (void)_updateDeviceOrientationAnimated:(BOOL)animated
{
  CGFloat deviceOrientationDegreesStatic =
    [self _orientationDegreesToRotateToOrientation:_deviceOrientation
                            fromOrientationDegrees:_deviceOrientationDegreesStatic];

  DSetterReturnIfSameValue(_deviceOrientationDegreesStatic, deviceOrientationDegreesStatic);
  _deviceOrientationDegreesStatic = deviceOrientationDegreesStatic;

  // Turns off hands on non-default orientation.
  if (_deviceOrientation != _device.defaultDeviceOrientation) {
    self.showHand = NO;
  }

  // Animate the device rotation if the device is showing.
  if (animated && self.showDevice) {
    auto __weak weakSelf = self;
    [self _setValue:_deviceOrientationDegreesStatic
      forAnimatedKey:@"deviceOrientationDegrees"
      configureBlock:^(POPPropertyAnimation *p) {
        p.animationDidReachToValueBlock = ^(POPAnimation *anim) {
          [weakSelf _didUpdateDeviceOrientation];
        };
      }];
  } else {
    [self pop_removeAnimationForKey:@"deviceOrientationDegrees"];
    self.deviceOrientationDegrees = _deviceOrientationDegreesStatic;
    [self _didUpdateDeviceOrientation];
  }

  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (void)_didUpdateDeviceOrientation
{
  [self.delegate viewer:self didRotateToDeviceOrientation:_deviceOrientation];
}

- (void)setInterfaceOrientation:(diamond::engine::InterfaceOrientation)interfaceOrientation
{
  DSetterReturnIfSameValue(_interfaceOrientation, interfaceOrientation);

  BOOL initial = _interfaceOrientation == diamond::engine::InterfaceOrientationInvalid;

  _interfaceOrientation = interfaceOrientation;

  [self _updateInterfaceOrientationAnimated:!initial];
}

- (void)_updateInterfaceOrientationAnimated:(BOOL)animated
{
  CGFloat interfaceOrientationDegreesStatic =
    [self _orientationDegreesToRotateToOrientation:deviceOrientationForInterfaceOrientation(_interfaceOrientation)
                            fromOrientationDegrees:_interfaceOrientationDegreesStatic];

  DSetterReturnIfSameValue(_interfaceOrientationDegreesStatic, interfaceOrientationDegreesStatic);

  _interfaceOrientationDegreesStatic = interfaceOrientationDegreesStatic;

  if (animated) {
    [self _setValue:_interfaceOrientationDegreesStatic forLinearAnimatedKey:@"interfaceOrientationDegrees"];
  } else {
    [self pop_removeAnimationForKey:@"interfaceOrientationDegrees"];
    self.interfaceOrientationDegrees = _interfaceOrientationDegreesStatic;
  }

  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (CGFloat)_orientationDegreesToRotateToOrientation:(diamond::engine::DeviceOrientation)deviceOrientation
                             fromOrientationDegrees:(CGFloat)fromOrientationDegrees
{
  // NOTE: This is tricky because we cannot just animate to the new degrees, since we animate from
  // the current value to the new one, so rotating from 0 to 270 would go the long way around. Thus,
  // we have to compute the delta and figure out the degrees to move to that requires the least
  // amount of movement.

  // NOTE: This doesn't actually know which direction you rotated to get into this orientation, so
  // if some orientations are disabled, then it may appear to rotate opposite of what you told it
  // to get into the next valid orientation in that direction.

  // Get the desired counter-clockwise rotation of degrees standardized to [0-360).
  CGFloat desiredDegreesStandardized = 0; // DeviceOrientation::DevicePortrait
  if (deviceOrientation == DeviceOrientation::DeviceLandscapeLeft) {
    desiredDegreesStandardized = 90;
  } else if (deviceOrientation == DeviceOrientation::DevicePortraitUpsideDown) {
    desiredDegreesStandardized = 180;
  } else if (deviceOrientation == DeviceOrientation::DeviceLandscapeRight) {
    desiredDegreesStandardized = 270;
  }

  // Get the current rotation of degrees standardized to [0-360).
  CGFloat currentDegreesStandardized = fmod(fromOrientationDegrees, 360);
  if (currentDegreesStandardized < 0) {
    currentDegreesStandardized += 360;
  }

  // Compute the change to the previous degrees needed to reach the new degrees.
  CGFloat deltaDegrees = desiredDegreesStandardized - currentDegreesStandardized;
  // Make sure that it wouldn't be a shorter rotation if considering a full rotation forward or backwards.
  if (ABS(desiredDegreesStandardized - (currentDegreesStandardized + 360)) < ABS(deltaDegrees)) {
    deltaDegrees = desiredDegreesStandardized - (currentDegreesStandardized + 360);
  } else if (ABS(desiredDegreesStandardized - (currentDegreesStandardized - 360)) < ABS(deltaDegrees)) {
    deltaDegrees = desiredDegreesStandardized - (currentDegreesStandardized - 360);
  }

  // Use the delta to determine what the resulting orientation degrees should be.
  return fromOrientationDegrees + deltaDegrees;
}

- (void)setPaused:(BOOL)paused
{
  DSetterReturnIfSameValue(_paused, paused);
  _paused = paused;
  [self setNeedsLayout];
}

- (void)setDevice:(DEDeviceInfo *)device
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_device, device);

  BOOL sameBaseDevice = [_device isSameBaseDevice:device];

  _device = device;
  _overlay.useTouchPoint = (!_device.mouseInput && _showTouchPoint);

  [self _updateDeviceImage];

  // Determine if the device supports the current device orientation.
  BOOL deviceSupportsCurrentDeviceOrientation = 0 !=
    to_underlying(diamond::engine::deviceOrientationMask(_deviceOrientation) & _device.supportedDeviceOrientations);

  if (!sameBaseDevice || !deviceSupportsCurrentDeviceOrientation) {
    _deviceOrientation = diamond::engine::DeviceOrientationInvalid;
    _interfaceOrientation = diamond::engine::InterfaceOrientationInvalid;
  }

  // Device assets will be in the default orientation, so we adjust our rotations by that amount.
  using diamond::engine::DeviceOrientation;
  DeviceOrientation defaultDeviceOrientation = _device.defaultDeviceOrientation;

  switch (defaultDeviceOrientation) {
    case diamond::engine::DeviceOrientation::DeviceLandscapeRight:
      _defaultDeviceOrientationDegrees = 90;
      break;
    case diamond::engine::DeviceOrientation::DevicePortraitUpsideDown:
      _defaultDeviceOrientationDegrees = 180;
      break;
    case diamond::engine::DeviceOrientation::DeviceLandscapeLeft:
      _defaultDeviceOrientationDegrees = 270;
      break;
    case diamond::engine::DeviceOrientation::DevicePortrait:
    default:
      _defaultDeviceOrientationDegrees = 0;
      break;
  }

  // If we haven't set a device orientation or the current one is not supported, use the default for the device.
  if (_deviceOrientation == diamond::engine::DeviceOrientationInvalid) {
    self.deviceOrientation = defaultDeviceOrientation;
  }

  if (_interfaceOrientation == diamond::engine::InterfaceOrientationInvalid) {
    self.interfaceOrientation = interfaceOrientationForDeviceOrientation(_deviceOrientation);
  }

  // If you switch from a no-cursor device to a cursor device, you would be stuck otherwise
  [self.window invalidateCursorRectsForView:self];

  // TODO: There is a weird bug here where when we change the device, it seems
  // like the layout gets stuck one frame behind stable. If the window is animating, it forces
  // layout enough to stabilize this, but if the window is not changing, then we get stuck.
  // Reproduce by changing between two iPhone devices with the same screen size. Without
  // this change, the renderer is stuck in the wrong orientation. This is a hack to avoid it
  // but the root cause still needs to be determined.
  [self layout];

  [self setNeedsLayout];
}

- (void)setDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfEqualObjects(_deviceColor, deviceColor);

  _deviceColor = [deviceColor copy];

  [self _updateDeviceImage];
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (void)setScaleTouchHintWithForce:(BOOL)scaleTouchHintWithForce
{
  DSetterReturnIfSameValue(_scaleTouchHintWithForce, scaleTouchHintWithForce);

  _scaleTouchHintWithForce = scaleTouchHintWithForce;

  _overlay.scaleTouchHintWithForce = _scaleTouchHintWithForce;
}

- (void)setShowTouchPoint:(BOOL)showTouchPoint
{
  DSetterReturnIfSameValue(_showTouchPoint, showTouchPoint);

  _showTouchPoint = showTouchPoint;

  _overlay.useTouchPoint = (!_device.mouseInput && _showTouchPoint);
}

- (void)setAutoHideTouchHint:(BOOL)autoHideTouchHint
{
  DSetterReturnIfSameValue(_autoHideTouchHint, autoHideTouchHint);

  _autoHideTouchHint = autoHideTouchHint;

  _overlay.autoHideTouchHint = _autoHideTouchHint;
}

- (void)setTouchForce:(CGFloat)touchForce
{
  _overlay.touchForce = touchForce;
}

- (void)setShouldUpdateMousePointer:(BOOL)shouldUpdateMousePointer
{
  DSetterReturnIfSameValue(_shouldUpdateMousePointer, shouldUpdateMousePointer);

  _shouldUpdateMousePointer = shouldUpdateMousePointer;

  [self _updateMousePointerInside];
}

- (void)setMousePointerInside:(BOOL)mousePointerInside
{
  DSetterReturnIfSameValue(_mousePointerInside, mousePointerInside);

  _mousePointerInside = mousePointerInside;

  [self _updateMousePointerInside];
}

- (void)_updateMousePointerInside
{
  if (!_mousePointerInside) {
    [DRCursor clearActiveTag:[DRCursor viewerTag]];
  } else {
    [DRCursor setActiveTag:[DRCursor viewerTag]];
  }
  _overlay.mousePointerInside = _shouldUpdateMousePointer && _mousePointerInside;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)theEvent
{
  return YES;
}

static CGFloat transition(CGFloat a, CGFloat b, CGFloat progress)
{
  return b * progress + a * (1.0 - progress);
}

- (CGRect)visibleRectForCurrentState
{
  if (self.expanded) {
    return [self visibleRectInWindowForRect:self.bounds];
  }
  return self.bounds;
}

#define FB_DEGREES_TO_RADIANS(degrees) ((M_PI * degrees) / 180)

- (void)layout
{
  [super layout];

  if (self.hiddenOrHasHiddenAncestor) {
    return;
  }

  // Precomputation

  BOOL landscape = deviceOrientationIsLandscape(_deviceOrientation);

  // Used to know the insets around the device screen after all rotations are applied.
  DEEdgeInsets rotatedScreenInsets;
  switch (_deviceOrientation) {
    case DeviceOrientation::DevicePortrait:
    default:
      rotatedScreenInsets = _screenInsets;
      break;
    case DeviceOrientation::DevicePortraitUpsideDown:
      rotatedScreenInsets = DEEdgeInsetsInvert(_screenInsets);
      break;
    case DeviceOrientation::DeviceLandscapeRight:
      rotatedScreenInsets = DEEdgeInsetsRotateRight(_screenInsets);
      break;
    case DeviceOrientation::DeviceLandscapeLeft:
      rotatedScreenInsets = DEEdgeInsetsRotateLeft(_screenInsets);
      break;
  }

  CGFloat showHandProgress = 0.0;
  if (!_device.viewerWindowNative && _device.handsImages.count != 0) {
    showHandProgress = _showHandProgress * _expandProgress * (1 - _onlyShowScreenProgress);
  }
  CGFloat showDeviceProgress = 0.0;
  if (!_device.viewerWindowNative) {
    showDeviceProgress = _showDeviceProgress * _expandProgress * (1 - _onlyShowScreenProgress);
  }

  CGRect ourVisibleRect = self.visibleRectForCurrentState;
  _overlay.frame = ourVisibleRect;

  // Scaling/Transform

  CGSize ourSize = ourVisibleRect.size;
  CGSize sizeToFit = _device.defaultScreenSize;
  sizeToFit.width += (_screenInsets.left + _screenInsets.right) * showDeviceProgress;
  sizeToFit.height += (_screenInsets.top + _screenInsets.bottom) * showDeviceProgress;
  if (landscape) {
    sizeToFit = (CGSize) {sizeToFit.height, sizeToFit.width};
  }

  CGFloat washProgress = MAX(_showDeviceProgress * _expandProgress, _onlyShowScreenProgress);
  DRColor *wash = [DRColor colorWithMainColorSpaceRed:transition(0, _washColor.redComponent, washProgress)
                                                green:transition(0, _washColor.greenComponent, washProgress)
                                                 blue:transition(0, _washColor.blueComponent, washProgress)
                                                alpha:transition(1, _washColor.alphaComponent, washProgress)];
  self.layer.backgroundColor = wash.CGColor;

  CGFloat spacing = showDeviceProgress * (100 + 40 * showHandProgress) + _onlyShowScreenProgress * 10;
  CGFloat xScaleToFit = ourSize.width / (sizeToFit.width + 2 * spacing);
  CGFloat yScaleToFit = ourSize.height / (sizeToFit.height + 2 * spacing);
  CGFloat scaleFor1xView = _device.screenScale / self.de_backingScaleFactor;
  CGFloat targetScale =
    transition(fmin(xScaleToFit, yScaleToFit), scaleFor1xView, (_scale1xProgress * _expandProgress));

  CATransform3D t = CATransform3DMakeScale(targetScale, targetScale, targetScale);
  CATransform3D tRotated = CATransform3DRotate(t, -FB_DEGREES_TO_RADIANS(_deviceOrientationDegrees), 0.0, 0.0, 1.0);

  CGPoint center = {
    CGRectGetMidX(ourVisibleRect),
    CGRectGetMidY(ourVisibleRect),
  };

  // Touch Indicator
  _overlay.touchTransform = t;

  // Screen

  CGPoint screenAnchor = {
    0.5 +
      (showDeviceProgress * (_screenInsets.right - _screenInsets.left) * (_device.screenScale / 2) /
       (_device.defaultScreenSize.width * _device.screenScale)),
    0.5 +
      (showDeviceProgress * (_screenInsets.bottom - _screenInsets.top) * (_device.screenScale / 2) /
       (_device.defaultScreenSize.height * _device.screenScale)),
  };
  const CGFloat deviceCornerRadius = _device.deviceCornerRadius;

  _screen.layer.transform = tRotated;
  _screen.layer.position = center;
  _screen.layer.anchorPoint = screenAnchor;
  _screen.layer.cornerRadius = deviceCornerRadius * showDeviceProgress;

  _screenBackingLayer.transform = tRotated;
  _screenBackingLayer.position = center;
  _screenBackingLayer.anchorPoint = screenAnchor;
  _screenBackingLayer.cornerRadius = deviceCornerRadius * showDeviceProgress;

  _rendererView.layer.transform =
    CATransform3DMakeRotation(FB_DEGREES_TO_RADIANS(_interfaceOrientationDegrees), 0.0, 0.0, 1.0);
  CGSize rendererViewFrameSize = _screen.bounds.size;
  CGPoint rendererViewFrameOrigin = (CGPoint) {rendererViewFrameSize.width / 2, rendererViewFrameSize.height / 2};
  if (interfaceOrientationIsLandscape(_interfaceOrientation)) {
    rendererViewFrameSize = (CGSize) {rendererViewFrameSize.height, rendererViewFrameSize.width};
  }
  _rendererView.frame = (CGRect) {rendererViewFrameOrigin, rendererViewFrameSize};
  _rendererView.layer.anchorPoint = CGPointMake(0.5, 0.5);

  // Device

  CGPoint deviceAnchor = {
    0.5 + (showDeviceProgress * (_deviceInsets.right - _deviceInsets.left) / 2 / (_deviceImageSize.width)),
    0.5 + (showDeviceProgress * (_deviceInsets.bottom - _deviceInsets.top) / 2 / (_deviceImageSize.height)),
  };

  CGFloat deviceImageOpacity = (1 - _onlyShowScreenProgress) * showDeviceProgress;

  _deviceBackgroundLayer.anchorPoint = deviceAnchor;
  _deviceBackgroundLayer.position = center;
  _deviceBackgroundLayer.opacity = deviceImageOpacity;

  _deviceOverlay.layer.anchorPoint = deviceAnchor;
  _deviceOverlay.layer.position = center;
  _deviceOverlay.layer.opacity = deviceImageOpacity;

  // Adjust device rotation if the device assets are rotated to a non-portrait orientation.
  if (_defaultDeviceOrientationDegrees) {
    CATransform3D deviceTransform =
      CATransform3DRotate(tRotated, -FB_DEGREES_TO_RADIANS(_defaultDeviceOrientationDegrees), 0.0, 0.0, 1.0);
    _deviceBackgroundLayer.transform = deviceTransform;
    _deviceOverlay.layer.transform = deviceTransform;
  } else {
    _deviceBackgroundLayer.transform = tRotated;
    _deviceOverlay.layer.transform = tRotated;
  }

  // Hands

  // When we flip the hand side, we shift the device so that it still lines up in the hand.
  CGSize handSideFactor = {_leftHanded ? 1.0 : -1.0, 1.};
  if (_defaultDeviceOrientationDegrees == 90) {
    handSideFactor = (CGSize) {handSideFactor.height, -handSideFactor.width};
  } else if (_defaultDeviceOrientationDegrees == 180) {
    handSideFactor = (CGSize) {-handSideFactor.height, -handSideFactor.width};
  } else if (_defaultDeviceOrientationDegrees == 270) {
    handSideFactor = (CGSize) {-handSideFactor.height, handSideFactor.width};
  }

  CGPoint handsPosition = {
    center.x + _device.handsImageOffset.width * targetScale * handSideFactor.width,
    center.y + _device.handsImageOffset.height * targetScale * handSideFactor.height,
  };
  _handsTargetScale = targetScale;
  _handSideFactor = handSideFactor;

  // Show hands based on hand and device showing progress.
  CGFloat handsOpacity = showHandProgress * showDeviceProgress;
  // Hide the hands if only showing the screen
  handsOpacity *= (1 - _onlyShowScreenProgress);
  // Hide the hands while rotating
  handsOpacity *= (CGFloat)ABS(_deviceOrientationDegreesStatic - _deviceOrientationDegrees) < 1;
  _handsLayer.opacity = handsOpacity;

  _handsLayer.transform = CATransform3DScale(t, _leftHanded ? -1.0 : 1.0, 1, 1);
  _handsLayer.position = handsPosition;
  _handsLayer.zPosition = _device.handsOnTop ? 1 : 0;

  if (_paused) {
    _pausedOverlay.layer.opacity = 0.4;
    _pausedOverlay.frame = ourVisibleRect;
    CGFloat textWidth = 200;
    _pausedText.frame = frameToPlaceTextBaselineAtPointSlowDoNotUse(
      _pausedText.font, (CGPoint) {ourSize.width / 2 - textWidth / 2, ourSize.height / 2}, textWidth);
    _pausedText.alignment = NSTextAlignmentCenter;
  } else {
    _pausedOverlay.layer.opacity = 0.0;
  }

  // Shadows

  // Providing no offset for the shadow implies that you don't want a shadow.
  BOOL showShadow = _device.shadowOffset.width != 0 || _device.shadowOffset.height != 0;
  // If we are rotating, then we only show the shadow if we are close to the final orientation.
  showShadow = showShadow && ABS(_deviceOrientationDegreesStatic - _deviceOrientationDegrees) < 1;
  // If we are only showing the screen, then hide the shadow.
  showShadow = showShadow && !_onlyShowScreen;

  // Shown when the device is shown, but hidden when hands are shown.
  CGFloat showShadowProgress = showShadow ? (1 - showHandProgress) * showDeviceProgress : 0.0;

  _shadowLeft.opacity = showShadowProgress;
  _shadowCenter.opacity = showShadowProgress;
  _shadowRight.opacity = showShadowProgress;

  if (showShadow && showShadowProgress > 0.0001) {
    CGSize fullDeviceSize = _device.defaultScreenSize;
    if (landscape) {
      fullDeviceSize = (CGSize) {fullDeviceSize.height, fullDeviceSize.width};
    }
    fullDeviceSize.width += (rotatedScreenInsets.left + rotatedScreenInsets.right);
    fullDeviceSize.height += (rotatedScreenInsets.top + rotatedScreenInsets.bottom);

    CGFloat shadowScale = 0.6;
    CGFloat shadowHeight = ceil(84 * targetScale * shadowScale);
    CGFloat shadowWidth = ceil(220 * targetScale * shadowScale);
    CGFloat shadowTop =
      ceil(center.y + (fullDeviceSize.height / 2 + _device.shadowOffset.height) * targetScale - shadowHeight / 2);

    CGFloat currentShadowLeft = ceil(center.x - (fullDeviceSize.width / 2 - _device.shadowOffset.width) * targetScale);
    _shadowLeft.frame = CGRectMake(currentShadowLeft, shadowTop, shadowWidth, shadowHeight);
    currentShadowLeft += shadowWidth;

    CGFloat shadowCenterWidth =
      ceil((fullDeviceSize.width - 2 * _device.shadowOffset.width) * targetScale - 2 * shadowWidth);
    _shadowCenter.frame = CGRectMake(currentShadowLeft, shadowTop, shadowCenterWidth, shadowHeight);
    currentShadowLeft += shadowCenterWidth;

    _shadowRight.frame = CGRectMake(currentShadowLeft, shadowTop, shadowWidth, shadowHeight);
  }

  CGFloat newX = ceil(_screen.layer.frame.origin.x);
  CGFloat deltaW = newX - _screen.layer.frame.origin.x;

  CGFloat newY = ceil(_screen.layer.frame.origin.y);
  CGFloat deltaH = newY - _screen.layer.frame.origin.y;

  // Cache the screen rect by grabbing/rounding the layer's frame. This will account for rotation.
  _screenRect = (CGRect) {
    .origin =
      {
        newX,
        newY,
      },
    .size =
      {
        floor(_screen.layer.frame.size.width - deltaW),
        floor(_screen.layer.frame.size.height - deltaH),
      },
  };

  // Cache the device rect by extending around the screen rect with the device insets.
  _deviceRect = (CGRect) {
    .origin =
      {
        floor(_screenRect.origin.x - rotatedScreenInsets.left * targetScale),
        floor(_screenRect.origin.y - rotatedScreenInsets.top * targetScale),
      },
    .size =
      {
        ceil(_screenRect.size.width + (rotatedScreenInsets.left + rotatedScreenInsets.right) * targetScale),
        ceil(_screenRect.size.height + (rotatedScreenInsets.top + rotatedScreenInsets.bottom) * targetScale),
      },
  };

  // Store the rendered padding so that we can know how much space is around the device.
  _renderedPadding = floor(targetScale * spacing);
}

// Animates linearly, used for interface rotation.
- (void)_setValue:(CGFloat)value forLinearAnimatedKey:(NSString *)animationKey
{
  [self _setValue:value forAnimatedKey:animationKey configureBlock:nil spring:NO];
}

// Animates using spring model, used for everything else.
- (void)_setValue:(CGFloat)value forAnimatedKey:(NSString *)animationKey
{
  [self _setValue:value forAnimatedKey:animationKey configureBlock:nil];
}

- (void)_setValue:(CGFloat)value
   forAnimatedKey:(NSString *)animationKey
   configureBlock:(void (^)(POPPropertyAnimation *ps))configureBlock
{
  [self _setValue:value forAnimatedKey:animationKey configureBlock:configureBlock spring:YES];
}

- (void)_setValue:(CGFloat)value
   forAnimatedKey:(NSString *)animationKey
   configureBlock:(void (^)(POPPropertyAnimation *ps))configureBlock
           spring:(BOOL)spring
{
  POPPropertyAnimation *ps = [self pop_animationForKey:animationKey];
  if (!ps) {
    ps = spring ? [POPSpringAnimation animation] : [POPBasicAnimation linearAnimation];
    ps.property = [POPAnimatableProperty propertyWithName:animationKey
                                              initializer:^(POPMutableAnimatableProperty *prop) {
                                                prop.readBlock = ^(DEViewerView *view, CGFloat *vs) {
                                                  vs[0] = [(NSNumber *)[view valueForKey:animationKey] floatValue];
                                                };
                                                prop.writeBlock = ^(DEViewerView *view, const CGFloat *vs) {
                                                  [view setValue:@(vs[0]) forKey:animationKey];
                                                  [view setNeedsLayout];
                                                };
                                                prop.threshold = 0.0001;
                                              }];
    if (spring) {
      ((POPSpringAnimation *)ps).dynamicsFriction = fromQCFriction(8);
      ((POPSpringAnimation *)ps).dynamicsTension = fromQCTension(30);
    } else {
      ((POPBasicAnimation *)ps).duration = 10. / 60.;
    }
    [self pop_addAnimation:ps forKey:animationKey];
  }
  if (configureBlock) {
    configureBlock(ps);
  }
  ps.toValue = @(value);
}

- (void)setShowDevice:(BOOL)showDevice
{
  DSetterReturnIfSameValue(_showDevice, showDevice);

  _showDevice = showDevice;

  [self _setValue:showDevice ? 1.0 : 0.0 forAnimatedKey:@"showDeviceProgress"];

  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (void)setOnlyShowScreen:(BOOL)onlyShowScreen
{
  DSetterReturnIfSameValue(_onlyShowScreen, onlyShowScreen);

  _onlyShowScreen = onlyShowScreen;

  [self _setValue:onlyShowScreen ? 1.0 : 0.0 forAnimatedKey:@"onlyShowScreenProgress"];

  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (void)cycleHands
{
  NSInteger handsCount = _device.handsImages.count;

  if (handsCount > 1) {
    if (!_showHand) {
      self.showHand = true;
      _handIndex = 0;
      _handsLayer.hidden = NO;
    } else if (_handIndex < handsCount - 1) {
      _handIndex++;
      // Add animation to new hand
      CATransition *ts = [CATransition animation];
      ts.type = kCATransitionFade;
      ts.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
      ts.duration = 0.5;
      [_handsLayer addAnimation:ts forKey:@"contents"];
      _handsLayer.contents = [self currentHandAtIndex:_handIndex];
    } else {
      self.showHand = false;
    }
  } else {
    self.showHand = !self.showHand;
  }
  if (_showHand && !_showDevice) {
    self.showDevice = YES;
  }

  DEPreferences.lastSelectedHand = _handIndex;
  DEPreferences.deviceHandVisible = _showHand;
  _handsLayer.contents = [self currentHandAtIndex:_handIndex];
  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (void)flipHand
{
  self.leftHanded = !self.leftHanded;

  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (void)setScale1x:(BOOL)scale1x
{
  DSetterReturnIfSameValue(_scale1x, scale1x);

  _scale1x = scale1x;

  [self _setValue:scale1x forAnimatedKey:@"scale1xProgress"];

  [self.appearanceDelegate viewerDidUpdateAppearance];
  [self setNeedsLayout];
}

- (BOOL)allowTouchEvents
{
  return self.expanded || self.window.isFullscreen;
}

- (void)setExpanded:(BOOL)expanded
{
  DSetterReturnIfSameValue(_expanded, expanded);

  _expanded = expanded;

  _overlay.expanded = _expanded;

  [self _setValue:expanded forAnimatedKey:@"expandProgress"];
  [self setNeedsLayout];
}

- (NSImage *)cachedHandImage:(NSURL *)url
{
  NSImage *image = [[NSBundle __dim_imageCache] objectForKey:url];
  if (!image) {
    image = [[NSImage alloc] initWithContentsOfURL:url];
    if (image) {
      [[NSBundle __dim_imageCache] setObject:image forKey:url];
    } else {
      [[NSBundle __dim_imageCache] setObject:[NSNull null] forKey:url];
    }
  }
  return image;
}

- (NSImage *)currentHandAtIndex:(NSUInteger)index
{
  NSUInteger count = _device.handsImages.count;
  if (count > 0) {
    // It's important to randomly sort the images of hands so one race isn't depicted as the "default"
    NSUInteger randomizedIndex = (index + _randomHandSeed) % count;
    NSURL *imageURL = _device.handsImages[randomizedIndex];
    return [self cachedHandImage:imageURL];
  }
  return nil;
}

- (BOOL)canShowHands
{
  return !_device.viewerWindowNative && _device.handsImages.count > 0 &&
    _deviceOrientation == _device.defaultDeviceOrientation;
}

- (CGRect)handsRect
{
  NSImage *hand = [_handsLayer.contents isKindOfClass:[NSImage class]] ? _handsLayer.contents : nil;
  if (!_showHand || !self.canShowHands || _handsLayer.hidden || !hand || _handsLayer.contentsScale <= 0) {
    return CGRectNull;
  }
  CGSize pixels = CGSizeZero;
  for (NSImageRep *rep in hand.representations) {
    if (rep.pixelsWide > pixels.width) {
      pixels = CGSizeMake(rep.pixelsWide, rep.pixelsHigh);
    }
  }
  // The layer centers the hand on its bounds at the hand's own size, its pixels over the contents scale.
  const CGSize size = {pixels.width / _handsLayer.contentsScale, pixels.height / _handsLayer.contentsScale};
  const CGRect bounds = _handsLayer.bounds;
  const CGRect content = {{CGRectGetMidX(bounds) - size.width / 2, CGRectGetMidY(bounds) - size.height / 2}, size};
  return [self.layer convertRect:content fromLayer:_handsLayer];
}

- (CGSize)handsImageOffset:(CGSize)offset movedBy:(CGSize)delta
{
  if (_handsTargetScale <= 0 || _handSideFactor.width == 0 || _handSideFactor.height == 0) {
    return offset;
  }
  return {
    offset.width + delta.width / (_handsTargetScale * _handSideFactor.width),
    offset.height + delta.height / (_handsTargetScale * _handSideFactor.height),
  };
}

- (void)setShowHand:(BOOL)showHand
{
  [self setShowHand:showHand animated:YES];
}

- (void)setShowHand:(BOOL)showHand animated:(BOOL)animated
{
  const BOOL changed = showHand != _showHand;
  // Unanimated, it still finishes a slide under way.
  if (!changed && animated) {
    return;
  }

  _showHand = showHand;
  if (changed && showHand) {
    // setDevice: loads the hand only while hands show, so a hand turned on afterwards needs its image now.
    _handsLayer.hidden = NO;
    _handsLayer.contents = [self currentHandAtIndex:_handIndex];
  }

  if (animated) {
    [self _setValue:showHand forAnimatedKey:@"showHandProgress"];
  } else {
    [self pop_removeAnimationForKey:@"showHandProgress"];
    self.showHandProgress = showHand ? 1 : 0;
  }

  if (changed) {
    [self.appearanceDelegate viewerDidUpdateAppearance];
  }
  [self setNeedsLayout];
}

- (void)setLeftHanded:(BOOL)leftHanded
{
  DSetterReturnIfSameValue(_leftHanded, leftHanded);

  _leftHanded = leftHanded;

  DEPreferences.lastLeftHanded = _leftHanded;

  [self setNeedsLayout];
}

// Converts a point in the window to the rendererView's layer, rounding it
- (CGPoint)convertWindowPointToRendererViewPoint:(CGPoint)p
{
  CGPoint converted = [_rendererView.layer convertPoint:p fromLayer:nil];
  if (!_rendererView.isFlipped) {
    converted.y = _rendererView.bounds.size.height - converted.y;
  }
  CGPoint rounded = {
    .x = round(converted.x),
    .y = round(converted.y),
  };
  return rounded;
}

#pragma mark - Keyboard Events

// In the case that command is released while a non-modifier key is pressed, no events are sent by default. Here we add our own event listener for this case.
- (void)listenForModifiedCommandKeyUpEvents
{
  [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyUp
                                        handler:^NSEvent *(NSEvent *event) {
                                          if (([event modifierFlags] & NSEventModifierFlagCommand) &&
                                              ([event type] == NSEventTypeKeyUp)) {
                                            [self keyUp:event];
                                          }
                                          return event;
                                        }];
}

// Storing all modified characters (A, å, @, ™, etc) in _specialModifiersCharacterMap which is a dictionary where keys are the modifiers, and the value is a set of special modified characters created by the key. Needed so that when a modifier is released, we can send keyUp events for all the special characters created by the modifier and prevent these keys from getting stuck in the down state.
- (void)storeCharacter:(NSString *)character withKey:(NSString *)key
{
  if (key == nil) {
    return;
  }
  NSMutableSet *set = [_specialModifiersCharacterMap objectForKey:key];
  if (!set) {
    set = [NSMutableSet new];
  }
  if (![set containsObject:(character)]) {
    [set addObject:(character)];
    _specialModifiersCharacterMap[key] = set;
  }
}

// When a modifier key is released, also send a keyUp event for any characters created from that modifier.
- (void)sendKeyUpForCharactersWithModifier:(NSString *)modifierString
{
  NSMutableSet *set = [_specialModifiersCharacterMap objectForKey:modifierString];
  if (set) {
    for (NSString *character in set) {
      [self.delegate viewer:self receivedKeyUp:character];
    }
    [_specialModifiersCharacterMap removeObjectForKey:modifierString];
  }
  [self.delegate viewer:self receivedKeyUp:modifierString];
}

- (void)sendKeyDownForCharactersWithModifier:(NSString *)modifierString
{
  [self.delegate viewer:self receivedKeyDown:modifierString];
}

// Received on the press and release of a modifier key
// Some modifier keys have alternatives that mean the same thing (e.g. shift and right shift)
// These modifier keys are handled independently as presses but grouped together when deciding whether to fire key down or key up
- (void)flagsChanged:(NSEvent *)theEvent
{
  NSNumber *const keyCode = @(theEvent.keyCode);
  NSNumber *const normalizedKeyCode = modifierKeyCodeNormalized[keyCode];
  NSString *const normalizedKeyCodeString = modifierKeyCodeToString[normalizedKeyCode];
  const NSUInteger modifierFlag = [modifierKeyCodeToNSEventFlag[normalizedKeyCode] unsignedIntegerValue];
  if (normalizedKeyCodeString) {
    NSUInteger modifierFlags = [theEvent modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
    BOOL isDown = (modifierFlags & modifierFlag) != 0;
    if (isDown) {
      [self sendKeyDownForCharactersWithModifier:normalizedKeyCodeString];
    } else {
      [self sendKeyUpForCharactersWithModifier:normalizedKeyCodeString];
    }
  }
}

- (void)keyDown:(NSEvent *)theEvent
{
  // Bubble up to our controller so we can also handle keyboard shortcuts when the viewer is focused
  [self.nextResponder keyDown:theEvent];
  // Send characters as they were received to view controller ("a", "A", "å", etc)
  [self.delegate viewer:self receivedKeyDown:theEvent.characters];

  if ([theEvent keyCode] == kVK_Escape) {
    // escape button was pressed
    [self.delegate viewer:self receivedKeyDown:[DEKeyboardHelper functionKeyFromString:kDESpecialKeyEscape]];
  }
  // Send to the controller the keyboard character used to create the special modified character.
  // For example, if the character receieved was "å" (created by option+"a"), we want to also send "a" to our controller.
  if (theEvent.controlIsDown || theEvent.optionIsDown || theEvent.commandIsDown) {
    [self.delegate viewer:self receivedKeyDown:theEvent.charactersIgnoringModifiers];
  } else if (theEvent.shiftIsDown || theEvent.capsLockIsDown) {
    [self.delegate viewer:self receivedKeyDown:[theEvent.characters localizedLowercaseString]];
  }
  // Keep track of all specially modified keys down (A, å, B, ∫, etc) with _specialModifiersCharacterMap.
  [self storeCharacter:theEvent.characters withKey:[DEKeyboardHelper getModifierDown:theEvent]];
}

- (void)keyUp:(NSEvent *)theEvent
{
  // Send keyUp for the modified character (A, å, etc.)
  [self.delegate viewer:self receivedKeyUp:theEvent.characters];

  if ([theEvent keyCode] == kVK_Escape) {
    // escape button was pressed
    [self.delegate viewer:self receivedKeyUp:[DEKeyboardHelper functionKeyFromString:kDESpecialKeyEscape]];
  }
  // Send key up for the unmodified character version
  if (theEvent.controlIsDown || theEvent.optionIsDown || theEvent.commandIsDown) {
    [self.delegate viewer:self receivedKeyUp:theEvent.charactersIgnoringModifiers];
  } else if (theEvent.shiftIsDown || theEvent.capsLockIsDown) {
    [self.delegate viewer:self receivedKeyUp:[theEvent.characters localizedLowercaseString]];
  }
}

#pragma mark - Mouse Events

- (void)mouseDown:(NSEvent *)event
{
  [super mouseDown:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedLeftMouseDownAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)rightMouseDown:(NSEvent *)event
{
  [super rightMouseDown:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedRightMouseDownAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)otherMouseDown:(NSEvent *)event
{
  [super otherMouseDown:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedMiddleMouseDownAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)_mouseDragged:(NSEvent *)event
{
  if (!self.allowTouchEvents) {
    return;
  }

  CGPoint point = [self convertWindowPointToRendererViewPoint:event.locationInWindow];
  [self.delegate viewer:self receivedMouseDraggedAtPoint:point];

  if ((event.associatedEventsMask & NSEventTypePressure) != NSEventTypePressure &&
      event.subtype == NSEventSubtypeTabletPoint) {
    // This device will not make a pressureChangeWithEvent call, so we should update our pressure now
    [self.delegate viewer:self
      receivedPressureUpdate:event.pressure
                       point:point
           forceTouchEnabled:NO
             forceTouchStage:0];
  }
}

- (void)rightMouseDragged:(NSEvent *)event
{
  [super rightMouseDragged:event];
  [self _mouseDragged:event];
}

- (void)otherMouseDragged:(NSEvent *)event
{
  [super otherMouseDragged:event];
  [self _mouseDragged:event];
}

- (void)mouseDragged:(NSEvent *)event
{
  [super mouseDragged:event];
  [self _mouseDragged:event];
}

- (void)mouseUp:(NSEvent *)event
{
  [super mouseUp:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedLeftMouseUpAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)rightMouseUp:(NSEvent *)event
{
  [super rightMouseUp:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedRightMouseUpAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)otherMouseUp:(NSEvent *)event
{
  [super otherMouseUp:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedMiddleMouseUpAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)mouseMoved:(NSEvent *)event
{
  [super mouseMoved:event];
  if (!self.allowTouchEvents) {
    return;
  }

  [self.delegate viewer:self
    receivedMouseMoveAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)mouseExited:(NSEvent *)event
{
  [super mouseExited:event];
  if (!self.allowTouchEvents) {
    return;
  }

  // Make sure we clear any hover state when we exit the view by giving a mouse move outside the view.
  [self.delegate viewer:self
    receivedMouseMoveAtPoint:[self convertWindowPointToRendererViewPoint:event.locationInWindow]];
}

- (void)tabletPoint:(NSEvent *)event
{
  CGPoint point = [self convertWindowPointToRendererViewPoint:event.locationInWindow];
  [self.delegate viewer:self receivedPressureUpdate:event.pressure point:point forceTouchEnabled:NO forceTouchStage:0];
}

- (void)pressureChangeWithEvent:(NSEvent *)event
{
  CGPoint point = [self convertWindowPointToRendererViewPoint:event.locationInWindow];
  [self.delegate viewer:self
    receivedPressureUpdate:event.pressure
                     point:point
         forceTouchEnabled:YES
           forceTouchStage:event.stage];
}

- (void)touchesBeganWithEvent:(NSEvent *)event
{
  [self.delegate viewer:self updatedTrackpadTouches:[event touchesMatchingPhase:NSTouchPhaseTouching inView:self]];
}

- (void)touchesMovedWithEvent:(NSEvent *)event
{
  [self.delegate viewer:self updatedTrackpadTouches:[event touchesMatchingPhase:NSTouchPhaseTouching inView:self]];
}

- (void)touchesEndedWithEvent:(NSEvent *)event
{
  [self.delegate viewer:self updatedTrackpadTouches:[event touchesMatchingPhase:NSTouchPhaseTouching inView:self]];
}

- (void)touchesCancelledWithEvent:(NSEvent *)event
{
  [self.delegate viewer:self updatedTrackpadTouches:[event touchesMatchingPhase:NSTouchPhaseTouching inView:self]];
}

- (void)scrollWheel:(NSEvent *)event
{
  CGFloat dx = event.scrollingDeltaX;
  CGFloat dy = event.scrollingDeltaY;
  [self.delegate viewer:self receivedMouseScrollWithDelta:CGVectorMake(dx, dy)];
}

#pragma mark Drag and Drop

+ (BOOL)acceptsDraggedImages
{
  return YES;
}

- (void)acceptDraggedImages:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport type:DEValueType::IMAGE atPoint:point];
}

+ (BOOL)acceptsDraggedVideos
{
  return YES;
}

- (void)acceptDraggedVideos:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport type:DEValueType::VIDEO atPoint:point];
}

+ (BOOL)acceptsDraggedKeyframes
{
  return YES;
}

- (void)acceptDraggedKeyframes:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport type:DEValueType::KEYFRAMES atPoint:point];
}

- (void)_acceptDraggedFiles:(NSArray<NSString *> *)files type:(DEValueType)type atPoint:(NSPoint)point
{
  NSPoint windowPoint = [self convertPoint:point toView:nil];
  NSPoint contentPoint = [self convertWindowPointToRendererViewPoint:windowPoint];
  [self.delegate viewer:self receivedDraggedFiles:files type:type atPoint:contentPoint];
}

+ (BOOL)acceptsDraggedPasteboardData
{
  return YES;
}

- (void)acceptDraggedPasteboardData:(NSPasteboard *)pasteboard atPoint:(NSPoint)point
{
  NSPoint windowPoint = [self convertPoint:point toView:nil];
  NSPoint contentPoint = [self convertWindowPointToRendererViewPoint:windowPoint];
  [self.delegate viewer:self receivedPasteboardData:pasteboard atPoint:contentPoint];
}

@end
