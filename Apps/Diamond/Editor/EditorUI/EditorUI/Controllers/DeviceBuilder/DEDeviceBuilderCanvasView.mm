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

#import "DEDeviceBuilderCanvasView.h"

#include <algorithm>
#include <cmath>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DECanvasDrag) {
  DECanvasDragNone = 0,
  DECanvasDragPan,
  DECanvasDragMove,
  DECanvasDragResize,
  DECanvasDragRadius,
  DECanvasDragSafeTop,
  DECanvasDragSafeLeft,
  DECanvasDragSafeBottom,
  DECanvasDragSafeRight,
};

static const CGFloat kDEHandleHitRadius = 8;
static const CGFloat kDESnapDistance = 6;
static const CGFloat kDEFitMargin = 36;
/// Room kept below the device, while it has no frame image, for the hint and the button that adds one.
static const CGFloat kDEChooseImageSpace = 64;
static const CGFloat kDEMinZoom = 0.02;
static const CGFloat kDEMaxZoom = 16;

static NSColor *DEScreenColor()
{
  return [NSColor controlAccentColor];
}

static NSColor *DESafeAreaColor()
{
  return [NSColor systemOrangeColor];
}

static NSColor *DERadiusColor()
{
  return [NSColor systemYellowColor];
}

static NSColor *DEGuideColor()
{
  return [NSColor systemPinkColor];
}

static CGFloat DEDistance(CGPoint a, CGPoint b)
{
  return std::hypot(a.x - b.x, a.y - b.y);
}

NSString *DEFormatNumber(CGFloat value, NSInteger fractionDigits)
{
  static NSNumberFormatter *formatter;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    formatter = [NSNumberFormatter new];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    formatter.usesGroupingSeparator = NO;
  });
  formatter.maximumFractionDigits = fractionDigits;
  return [formatter stringFromNumber:@(value)] ?: @"";
}

@implementation DEDeviceBuilderCanvasView {
  CGFloat _zoom;
  CGPoint _pan;
  BOOL _fitsAutomatically;

  DECanvasDrag _drag;
  CGPoint _dragStartViewPoint;
  CGPoint _dragStartPan;
  CGRect _dragStartScreenRect;
  CGFloat _dragStartCornerRadius;
  NSEdgeInsets _dragStartSafeArea;
  CGPoint _resizeAnchor;
  CGVector _resizeGrab;

  BOOL _snappedX;
  BOOL _snappedY;
  NSString *_Nullable _hudText;
  CGPoint _hudPoint;
  BOOL _dropHighlighted;
  NSTrackingArea *_Nullable _trackingArea;
  NSButton *_chooseImageButton;
}

- (instancetype)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame:frameRect];
  if (!self) {
    return nil;
  }
  _zoom = 1;
  _fitsAutomatically = YES;
  _screenAspectRatio = 1;
  _pointsPerPixel = 1;
  _showsSafeArea = YES;
  _backgroundColor = [NSColor whiteColor];
  [self registerForDraggedTypes:@[ NSPasteboardTypeFileURL ]];

  _chooseImageButton = [NSButton buttonWithTitle:NSLocalizedString(@"Choose Frame Image…", nil)
                                          target:self
                                          action:@selector(_chooseFrameImage:)];
  _chooseImageButton.toolTip = NSLocalizedString(@"Choose a picture of the device to place the screen on.", nil);
  _chooseImageButton.translatesAutoresizingMaskIntoConstraints = NO;
  [self addSubview:_chooseImageButton];
  [NSLayoutConstraint activateConstraints:@[
    [_chooseImageButton.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
    [_chooseImageButton.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-18],
  ]];

  self.accessibilityRole = NSAccessibilityGroupRole;
  self.accessibilityLabel = NSLocalizedString(@"Device layout", @"Accessibility label of the device builder's canvas");
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)acceptsFirstMouse:(nullable NSEvent *)event
{
  return YES;
}

#pragma mark - Properties

- (void)setFrameImage:(nullable NSImage *)frameImage
{
  const BOOL hadFrameImage = _frameImage != nil;
  _frameImage = frameImage;
  _chooseImageButton.hidden = frameImage != nil;
  // The room kept for the button comes and goes with it.
  if (hadFrameImage != (frameImage != nil) && _fitsAutomatically) {
    [self zoomToFit];
  }
  [self setNeedsDisplay:YES];
}

- (void)_chooseFrameImage:(id)sender
{
  [_delegate canvasChooseFrameImage:self];
}

- (void)setOverlayImage:(nullable NSImage *)overlayImage
{
  _overlayImage = overlayImage;
  [self setNeedsDisplay:YES];
}

- (void)setContentSize:(CGSize)contentSize
{
  if (CGSizeEqualToSize(_contentSize, contentSize)) {
    return;
  }
  _contentSize = contentSize;
  if (_fitsAutomatically) {
    [self zoomToFit];
  }
  [self setNeedsDisplay:YES];
}

- (void)setScreenRect:(CGRect)screenRect
{
  _screenRect = screenRect;
  [self setNeedsDisplay:YES];
}

- (void)setCornerRadius:(CGFloat)cornerRadius
{
  _cornerRadius = cornerRadius;
  [self setNeedsDisplay:YES];
}

- (void)setSafeArea:(NSEdgeInsets)safeArea
{
  _safeArea = safeArea;
  [self setNeedsDisplay:YES];
}

- (void)setQuarterTurn:(NSInteger)quarterTurn
{
  if (_quarterTurn == quarterTurn) {
    return;
  }
  _quarterTurn = quarterTurn;
  if (_fitsAutomatically) {
    [self zoomToFit];
  }
  [self setNeedsDisplay:YES];
}

- (void)setShowsSafeArea:(BOOL)showsSafeArea
{
  _showsSafeArea = showsSafeArea;
  [self setNeedsDisplay:YES];
}

- (void)setShowsOverlay:(BOOL)showsOverlay
{
  _showsOverlay = showsOverlay;
  [self setNeedsDisplay:YES];
}

- (void)setFrameSize:(NSSize)newSize
{
  [super setFrameSize:newSize];
  if (_fitsAutomatically) {
    [self zoomToFit];
  }
}

#pragma mark - Geometry

/// The content's size as drawn, after the optional quarter turn.
- (CGSize)_drawnContentSize
{
  return _quarterTurn ? CGSizeMake(_contentSize.height, _contentSize.width) : _contentSize;
}

/// Frame pixels to view points.
- (CGAffineTransform)_modelToView
{
  // In y-down coordinates, counterclockwise is (x, y) -> (y, width - x) and clockwise is (x, y) -> (height - y, x).
  const CGAffineTransform rotation = _quarterTurn > 0 ? CGAffineTransformMake(0, -1, 1, 0, 0, _contentSize.width)
    : _quarterTurn < 0                                ? CGAffineTransformMake(0, 1, -1, 0, _contentSize.height, 0)
                                                      : CGAffineTransformIdentity;
  const CGSize drawn = self._drawnContentSize;
  const CGPoint center = {NSMidX(self.bounds) + _pan.x, NSMidY(self.bounds) + _pan.y};
  const CGAffineTransform placement =
    CGAffineTransformMake(_zoom, 0, 0, _zoom, center.x - _zoom * drawn.width / 2, center.y - _zoom * drawn.height / 2);
  return CGAffineTransformConcat(rotation, placement);
}

- (CGPoint)_modelPointForViewPoint:(CGPoint)point
{
  return CGPointApplyAffineTransform(point, CGAffineTransformInvert(self._modelToView));
}

/// A view-space movement as a frame-space one.
- (CGVector)_modelDeltaForViewDelta:(CGVector)delta
{
  const CGPoint a = [self _modelPointForViewPoint:CGPointZero];
  const CGPoint b = [self _modelPointForViewPoint:CGPointMake(delta.dx, delta.dy)];
  return CGVectorMake(b.x - a.x, b.y - a.y);
}

- (CGRect)_viewRectForModelRect:(CGRect)rect
{
  return CGRectApplyAffineTransform(rect, self._modelToView);
}

- (CGRect)_screenViewRect
{
  return [self _viewRectForModelRect:_screenRect];
}

- (CGFloat)_clampedCornerRadius
{
  return std::clamp(
    _cornerRadius, (CGFloat)0, std::max<CGFloat>(0, std::min(_screenRect.size.width, _screenRect.size.height) / 2));
}

- (CGPoint)_radiusHandlePoint
{
  const CGRect screen = self._screenViewRect;
  // Where the rounded corner crosses the corner's diagonal, but never on top of the corner handle.
  const CGFloat inset = std::max(self._clampedCornerRadius * _zoom * (1 - M_SQRT1_2), (CGFloat)12);
  return CGPointMake(CGRectGetMinX(screen) + inset, CGRectGetMinY(screen) + inset);
}

- (CGPoint)_safeAreaHandlePoint:(DECanvasDrag)edge
{
  const CGRect s = self._screenViewRect;
  switch (edge) {
    case DECanvasDragSafeTop:
      return CGPointMake(CGRectGetMidX(s), CGRectGetMinY(s) + _safeArea.top * _zoom);
    case DECanvasDragSafeLeft:
      return CGPointMake(CGRectGetMinX(s) + _safeArea.left * _zoom, CGRectGetMidY(s));
    case DECanvasDragSafeBottom:
      return CGPointMake(CGRectGetMidX(s), CGRectGetMaxY(s) - _safeArea.bottom * _zoom);
    case DECanvasDragSafeRight:
      return CGPointMake(CGRectGetMaxX(s) - _safeArea.right * _zoom, CGRectGetMidY(s));
    default:
      return CGPointZero;
  }
}

- (DECanvasDrag)_dragForViewPoint:(CGPoint)point resizeAnchor:(CGPoint *)anchor
{
  if (_contentSize.width <= 0) {
    return DECanvasDragNone;
  }
  const CGRect s = self._screenViewRect;

  if (_frameImage) {
    const CGPoint corners[] = {
      {CGRectGetMinX(s), CGRectGetMinY(s)},
      {CGRectGetMaxX(s), CGRectGetMinY(s)},
      {CGRectGetMinX(s), CGRectGetMaxY(s)},
      {CGRectGetMaxX(s), CGRectGetMaxY(s)},
    };
    for (int i = 0; i < 4; i++) {
      if (DEDistance(point, corners[i]) <= kDEHandleHitRadius) {
        // The opposite corner stays put.
        *anchor = [self _modelPointForViewPoint:corners[3 - i]];
        return DECanvasDragResize;
      }
    }
  }
  if (DEDistance(point, self._radiusHandlePoint) <= kDEHandleHitRadius) {
    return DECanvasDragRadius;
  }
  if (_showsSafeArea) {
    for (DECanvasDrag edge :
         {DECanvasDragSafeTop, DECanvasDragSafeLeft, DECanvasDragSafeBottom, DECanvasDragSafeRight}) {
      if (DEDistance(point, [self _safeAreaHandlePoint:edge]) <= kDEHandleHitRadius) {
        return edge;
      }
    }
  }
  if (_frameImage && CGRectContainsPoint(s, point)) {
    return DECanvasDragMove;
  }
  return DECanvasDragPan;
}

#pragma mark - Zoom

- (void)_setZoom:(CGFloat)zoom pan:(CGPoint)pan
{
  const CGFloat previous = _zoom;
  _zoom = std::clamp(zoom, kDEMinZoom, kDEMaxZoom);
  _pan = pan;
  [self setNeedsDisplay:YES];
  if (_zoom != previous) {
    [_delegate canvasDidChangeZoom:self];
  }
}

- (void)zoomToFit
{
  _fitsAutomatically = YES;
  const CGSize drawn = self._drawnContentSize;
  const CGFloat reserved = _frameImage ? 0 : kDEChooseImageSpace;
  const CGSize available = {
    NSWidth(self.bounds) - 2 * kDEFitMargin,
    NSHeight(self.bounds) - 2 * kDEFitMargin - reserved,
  };
  // Up by half the room kept below.
  const CGPoint pan = {0, -reserved / 2};
  if (drawn.width <= 0 || drawn.height <= 0 || available.width <= 0 || available.height <= 0) {
    [self _setZoom:1 pan:pan];
    return;
  }
  [self _setZoom:std::min(available.width / drawn.width, available.height / drawn.height) pan:pan];
}

/// Zooms keeping the point under the given view point where it is.
- (void)_zoomBy:(CGFloat)factor aroundViewPoint:(CGPoint)point
{
  _fitsAutomatically = NO;
  const CGFloat zoom = std::clamp(_zoom * factor, kDEMinZoom, kDEMaxZoom);
  const CGPoint mid = {NSMidX(self.bounds), NSMidY(self.bounds)};
  const CGFloat ratio = zoom / _zoom;
  const CGPoint pan = {
    (point.x - mid.x) - ratio * (point.x - mid.x - _pan.x),
    (point.y - mid.y) - ratio * (point.y - mid.y - _pan.y),
  };
  [self _setZoom:zoom pan:pan];
}

- (void)zoomIn
{
  [self _zoomBy:1.25 aroundViewPoint:CGPointMake(NSMidX(self.bounds), NSMidY(self.bounds))];
}

- (void)zoomOut
{
  [self _zoomBy:1 / 1.25 aroundViewPoint:CGPointMake(NSMidX(self.bounds), NSMidY(self.bounds))];
}

- (void)zoomToActualSize
{
  [self _zoomBy:1 / _zoom aroundViewPoint:CGPointMake(NSMidX(self.bounds), NSMidY(self.bounds))];
}

- (void)magnifyWithEvent:(NSEvent *)event
{
  [self _zoomBy:1 + event.magnification aroundViewPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)scrollWheel:(NSEvent *)event
{
  const CGFloat lineHeight = event.hasPreciseScrollingDeltas ? 1 : 10;
  if (event.modifierFlags & NSEventModifierFlagCommand) {
    const CGFloat factor = std::exp(event.scrollingDeltaY * lineHeight * 0.01);
    [self _zoomBy:factor aroundViewPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    return;
  }
  _fitsAutomatically = NO;
  [self _setZoom:_zoom
             pan:CGPointMake(_pan.x + event.scrollingDeltaX * lineHeight, _pan.y + event.scrollingDeltaY * lineHeight)];
}

#pragma mark - Mouse

- (void)mouseDown:(NSEvent *)event
{
  [self.window makeFirstResponder:self];
  const CGPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  CGPoint anchor = CGPointZero;
  _drag = [self _dragForViewPoint:point resizeAnchor:&anchor];
  _resizeAnchor = anchor;
  // The corner opposite the anchor follows the pointer from where it was grabbed.
  const CGPoint corner = CGPointApplyAffineTransform(
    CGPointMake(2 * CGRectGetMidX(_screenRect) - anchor.x, 2 * CGRectGetMidY(_screenRect) - anchor.y),
    self._modelToView);
  _resizeGrab = CGVectorMake(corner.x - point.x, corner.y - point.y);
  _dragStartViewPoint = point;
  _dragStartPan = _pan;
  _dragStartScreenRect = _screenRect;
  _dragStartCornerRadius = self._clampedCornerRadius;
  _dragStartSafeArea = _safeArea;

  if (_drag == DECanvasDragPan) {
    [[NSCursor closedHandCursor] push];
  } else if (_drag != DECanvasDragNone) {
    [_delegate canvasWillBeginChange:self];
    if (_drag == DECanvasDragMove) {
      [[NSCursor closedHandCursor] push];
    }
  }
}

- (void)mouseDragged:(NSEvent *)event
{
  const CGPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  CGVector delta = CGVectorMake(point.x - _dragStartViewPoint.x, point.y - _dragStartViewPoint.y);
  _hudPoint = point;

  switch (_drag) {
    case DECanvasDragNone:
      return;

    case DECanvasDragPan:
      _fitsAutomatically = NO;
      [self _setZoom:_zoom pan:CGPointMake(_dragStartPan.x + delta.dx, _dragStartPan.y + delta.dy)];
      return;

    case DECanvasDragMove: {
      const BOOL oneAxis = (event.modifierFlags & NSEventModifierFlagShift) != 0;
      if (oneAxis) {
        if (std::fabs(delta.dx) > std::fabs(delta.dy)) {
          delta.dy = 0;
        } else {
          delta.dx = 0;
        }
      }
      const CGVector modelDelta = [self _modelDeltaForViewDelta:delta];
      CGRect rect = CGRectOffset(_dragStartScreenRect, modelDelta.dx, modelDelta.dy);

      // Snap the screen's center to the frame's center lines.
      _snappedX = _snappedY = NO;
      if (!(event.modifierFlags & NSEventModifierFlagCommand)) {
        const CGFloat centerX = _contentSize.width / 2, centerY = _contentSize.height / 2;
        if ((!oneAxis || modelDelta.dx != 0) && std::fabs(CGRectGetMidX(rect) - centerX) * _zoom < kDESnapDistance) {
          rect.origin.x = centerX - rect.size.width / 2;
          _snappedX = YES;
        }
        if ((!oneAxis || modelDelta.dy != 0) && std::fabs(CGRectGetMidY(rect) - centerY) * _zoom < kDESnapDistance) {
          rect.origin.y = centerY - rect.size.height / 2;
          _snappedY = YES;
        }
      }
      _hudText = [NSString stringWithFormat:NSLocalizedString(@"x %@  y %@ px", @"Device builder: screen position"),
                                            DEFormatNumber(rect.origin.x, 1),
                                            DEFormatNumber(rect.origin.y, 1)];
      [_delegate canvas:self didChangeScreenRect:rect];
      break;
    }

    case DECanvasDragResize: {
      const CGPoint m = [self _modelPointForViewPoint:CGPointMake(point.x + _resizeGrab.dx, point.y + _resizeGrab.dy)];
      const CGFloat aspect = _screenAspectRatio > 0 ? _screenAspectRatio : 1;
      const CGFloat minWidth = 16;
      CGRect rect;
      if (event.modifierFlags & NSEventModifierFlagOption) {
        const CGPoint c = {CGRectGetMidX(_dragStartScreenRect), CGRectGetMidY(_dragStartScreenRect)};
        const CGFloat width = std::max(minWidth, 2 * std::max(std::fabs(m.x - c.x), std::fabs(m.y - c.y) / aspect));
        rect = CGRectMake(c.x - width / 2, c.y - width * aspect / 2, width, width * aspect);
      } else {
        const CGFloat dx = m.x - _resizeAnchor.x, dy = m.y - _resizeAnchor.y;
        const CGFloat width = std::max(minWidth, std::max(std::fabs(dx), std::fabs(dy) / aspect));
        const CGFloat height = width * aspect;
        rect = CGRectMake(dx < 0 ? _resizeAnchor.x - width : _resizeAnchor.x,
                          dy < 0 ? _resizeAnchor.y - height : _resizeAnchor.y,
                          width,
                          height);
      }
      _hudText = [NSString stringWithFormat:NSLocalizedString(@"%@ × %@ px", @"Device builder: screen size in pixels"),
                                            DEFormatNumber(rect.size.width, 1),
                                            DEFormatNumber(rect.size.height, 1)];
      [_delegate canvas:self didChangeScreenRect:rect];
      break;
    }

    case DECanvasDragRadius: {
      // Moving along the corner's diagonal; the corner crosses it at r * (1 - 1/sqrt(2)).
      const CGFloat along = (delta.dx + delta.dy) / 2;
      const CGFloat maxRadius = std::min(_screenRect.size.width, _screenRect.size.height) / 2;
      const CGFloat radius =
        std::clamp(_dragStartCornerRadius + along / (1 - M_SQRT1_2) / _zoom, (CGFloat)0, maxRadius);
      _hudText = [NSString stringWithFormat:NSLocalizedString(@"Corner radius %@ pt", @"Device builder"),
                                            DEFormatNumber(std::round(radius * _pointsPerPixel * 2) / 2, 1)];
      [_delegate canvas:self didChangeCornerRadius:radius];
      break;
    }

    case DECanvasDragSafeTop:
    case DECanvasDragSafeLeft:
    case DECanvasDragSafeBottom:
    case DECanvasDragSafeRight: {
      const CGRect s = self._screenViewRect;
      const CGFloat height = s.size.height / _zoom, width = s.size.width / _zoom;
      NSEdgeInsets insets = _dragStartSafeArea;
      NSString *name;
      CGFloat value = 0;
      switch (_drag) {
        case DECanvasDragSafeTop:
          insets.top =
            std::clamp(insets.top + delta.dy / _zoom, (CGFloat)0, std::max<CGFloat>(0, height - insets.bottom));
          value = insets.top;
          name = NSLocalizedString(@"Top", @"Device builder: safe area edge");
          break;
        case DECanvasDragSafeLeft:
          insets.left =
            std::clamp(insets.left + delta.dx / _zoom, (CGFloat)0, std::max<CGFloat>(0, width - insets.right));
          value = insets.left;
          name = NSLocalizedString(@"Left", @"Device builder: safe area edge");
          break;
        case DECanvasDragSafeBottom:
          insets.bottom =
            std::clamp(insets.bottom - delta.dy / _zoom, (CGFloat)0, std::max<CGFloat>(0, height - insets.top));
          value = insets.bottom;
          name = NSLocalizedString(@"Bottom", @"Device builder: safe area edge");
          break;
        default:
          insets.right =
            std::clamp(insets.right - delta.dx / _zoom, (CGFloat)0, std::max<CGFloat>(0, width - insets.left));
          value = insets.right;
          name = NSLocalizedString(@"Right", @"Device builder: safe area edge");
          break;
      }
      _hudText = [NSString stringWithFormat:NSLocalizedString(@"%@ safe area %@ pt", @"Device builder"),
                                            name,
                                            DEFormatNumber(std::round(value * _pointsPerPixel), 1)];
      [_delegate canvas:self didChangeSafeArea:insets];
      break;
    }
  }
  [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event
{
  const DECanvasDrag drag = _drag;
  _drag = DECanvasDragNone;
  _hudText = nil;
  _snappedX = _snappedY = NO;
  if (drag == DECanvasDragPan || drag == DECanvasDragMove) {
    [NSCursor pop];
  }
  if (drag != DECanvasDragNone && drag != DECanvasDragPan) {
    [_delegate canvasDidEndChange:self];
  }
  [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas
{
  [super updateTrackingAreas];
  if (_trackingArea) {
    [self removeTrackingArea:_trackingArea];
  }
  _trackingArea = [[NSTrackingArea alloc]
    initWithRect:NSZeroRect
         options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect | NSTrackingCursorUpdate
           owner:self
        userInfo:nil];
  [self addTrackingArea:_trackingArea];
}

- (void)_updateCursorForEvent:(NSEvent *)event
{
  if (_drag != DECanvasDragNone) {
    return;
  }
  CGPoint anchor;
  switch ([self _dragForViewPoint:[self convertPoint:event.locationInWindow fromView:nil] resizeAnchor:&anchor]) {
    case DECanvasDragMove:
      [[NSCursor openHandCursor] set];
      break;
    case DECanvasDragResize:
    case DECanvasDragRadius:
      [[NSCursor crosshairCursor] set];
      break;
    case DECanvasDragSafeTop:
    case DECanvasDragSafeBottom:
      [[NSCursor resizeUpDownCursor] set];
      break;
    case DECanvasDragSafeLeft:
    case DECanvasDragSafeRight:
      [[NSCursor resizeLeftRightCursor] set];
      break;
    default:
      [[NSCursor arrowCursor] set];
      break;
  }
}

- (void)mouseMoved:(NSEvent *)event
{
  [self _updateCursorForEvent:event];
}

- (void)cursorUpdate:(NSEvent *)event
{
  [self _updateCursorForEvent:event];
}

#pragma mark - Keyboard

- (void)keyDown:(NSEvent *)event
{
  if (_drag != DECanvasDragNone) {
    return; // The drag is one change, and goes on from where it started.
  }
  if (event.charactersIgnoringModifiers.length == 0) {
    [super keyDown:event];
    return;
  }
  CGVector direction = CGVectorMake(0, 0);
  switch ([event.charactersIgnoringModifiers characterAtIndex:0]) {
    case NSLeftArrowFunctionKey:
      direction.dx = -1;
      break;
    case NSRightArrowFunctionKey:
      direction.dx = 1;
      break;
    case NSUpArrowFunctionKey:
      direction.dy = -1;
      break;
    case NSDownArrowFunctionKey:
      direction.dy = 1;
      break;
    default:
      [super keyDown:event];
      return;
  }
  if (!_frameImage) {
    NSBeep();
    return;
  }
  // One frame pixel (ten with Shift) in the direction of the arrow as drawn.
  const CGFloat step = (event.modifierFlags & NSEventModifierFlagShift) ? 10 : 1;
  CGVector modelDirection = [self _modelDeltaForViewDelta:direction];
  modelDirection.dx *= _zoom * step;
  modelDirection.dy *= _zoom * step;
  [_delegate canvasWillBeginChange:self];
  [_delegate canvas:self
    didChangeScreenRect:CGRectOffset(_screenRect, std::round(modelDirection.dx), std::round(modelDirection.dy))];
  [_delegate canvasDidEndChange:self];
}

#pragma mark - Drag and drop

- (nullable NSURL *)_imageURLFromDrag:(id<NSDraggingInfo>)info
{
  NSArray<NSURL *> *urls =
    [info.draggingPasteboard readObjectsForClasses:@[ [NSURL class] ]
                                           options:@{
                                             NSPasteboardURLReadingFileURLsOnlyKey : @YES,
                                             NSPasteboardURLReadingContentsConformToTypesKey : @[ @"public.image" ],
                                           }];
  return urls.firstObject;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
  if (![self _imageURLFromDrag:sender]) {
    return NSDragOperationNone;
  }
  _dropHighlighted = YES;
  [self setNeedsDisplay:YES];
  return NSDragOperationCopy;
}

- (void)draggingExited:(nullable id<NSDraggingInfo>)sender
{
  _dropHighlighted = NO;
  [self setNeedsDisplay:YES];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
  _dropHighlighted = NO;
  [self setNeedsDisplay:YES];
  NSURL *url = [self _imageURLFromDrag:sender];
  if (!url) {
    return NO;
  }
  [_delegate canvas:self didReceiveImageAtURL:url];
  return YES;
}

#pragma mark - Drawing

- (void)setBackgroundColor:(NSColor *)backgroundColor
{
  _backgroundColor = [backgroundColor copy];
  [self setNeedsDisplay:YES];
}

- (BOOL)_backgroundIsLight
{
  NSColor *rgb = [_backgroundColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
  return rgb && 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.5;
}

- (void)_drawCheckerboardInRect:(CGRect)rect visibleRect:(CGRect)visibleRect
{
  // Shows the frame's transparent parts, such as its opening for the screen, in a shade of the background.
  const CGRect visible = CGRectIntersection(rect, visibleRect);
  if (CGRectIsEmpty(visible)) {
    return;
  }
  const BOOL light = self._backgroundIsLight;
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(visible);
  [[NSColor colorWithWhite:light ? 0.93 : 0.17 alpha:1] setFill];
  NSRectFill(visible);
  [[NSColor colorWithWhite:light ? 0.85 : 0.21 alpha:1] setFill];
  // Only the cells that show, in step with the content's corner however far it is zoomed and panned.
  const CGFloat cell = 8;
  const NSInteger firstRow = (NSInteger)std::floor((CGRectGetMinY(visible) - CGRectGetMinY(rect)) / cell);
  const NSInteger firstColumn = (NSInteger)std::floor((CGRectGetMinX(visible) - CGRectGetMinX(rect)) / cell);
  for (NSInteger row = firstRow; CGRectGetMinY(rect) + row * cell < CGRectGetMaxY(visible); row++) {
    for (NSInteger column = firstColumn + ((firstColumn + row) & 1);
         CGRectGetMinX(rect) + column * cell < CGRectGetMaxX(visible);
         column += 2) {
      NSRectFill(NSMakeRect(CGRectGetMinX(rect) + column * cell, CGRectGetMinY(rect) + row * cell, cell, cell));
    }
  }
  [NSGraphicsContext restoreGraphicsState];
}

- (void)_drawHandleAt:(CGPoint)point
{
  NSRect rect = NSMakeRect(point.x - 4, point.y - 4, 8, 8);
  [[NSColor whiteColor] setFill];
  NSRectFill(rect);
  [DEScreenColor() setStroke];
  NSBezierPath *border = [NSBezierPath bezierPathWithRect:NSInsetRect(rect, 0.5, 0.5)];
  border.lineWidth = 1;
  [border stroke];
}

- (void)_drawDotAt:(CGPoint)point color:(NSColor *)color
{
  NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(point.x - 5, point.y - 5, 10, 10)];
  [color setFill];
  [dot fill];
  [[NSColor colorWithWhite:0 alpha:0.6] setStroke];
  dot.lineWidth = 1;
  [dot stroke];
}

- (void)_drawPillAt:(CGPoint)point vertical:(BOOL)vertical
{
  const NSRect rect =
    vertical ? NSMakeRect(point.x - 3, point.y - 9, 6, 18) : NSMakeRect(point.x - 9, point.y - 3, 18, 6);
  NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:3 yRadius:3];
  [DESafeAreaColor() setFill];
  [pill fill];
  [[NSColor colorWithWhite:0 alpha:0.6] setStroke];
  pill.lineWidth = 1;
  [pill stroke];
}

- (void)_drawHUD
{
  if (!_hudText) {
    return;
  }
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium],
    NSForegroundColorAttributeName : [NSColor whiteColor],
  };
  const NSSize textSize = [_hudText sizeWithAttributes:attributes];
  NSRect box = NSMakeRect(_hudPoint.x + 14, _hudPoint.y + 14, textSize.width + 12, textSize.height + 6);
  box.origin.x = std::min(box.origin.x, NSMaxX(self.bounds) - box.size.width - 4);
  box.origin.y = std::min(box.origin.y, NSMaxY(self.bounds) - box.size.height - 4);
  [[NSColor colorWithWhite:0 alpha:0.75] setFill];
  [[NSBezierPath bezierPathWithRoundedRect:box xRadius:5 yRadius:5] fill];
  [_hudText drawAtPoint:NSMakePoint(box.origin.x + 6, box.origin.y + 3) withAttributes:attributes];
}

- (void)drawRect:(NSRect)dirtyRect
{
  // Views do not clip to their bounds on macOS 14 and later, and the dirty rect can reach past them.
  [NSBezierPath clipRect:self.bounds];
  dirtyRect = NSIntersectionRect(dirtyRect, self.bounds);
  [_backgroundColor setFill];
  NSRectFill(dirtyRect);
  if (_contentSize.width <= 0 || _contentSize.height <= 0) {
    return;
  }

  NSGraphicsContext *context = NSGraphicsContext.currentContext;
  const CGRect contentRect = {CGPointZero, _contentSize};
  const CGRect contentViewRect = [self _viewRectForModelRect:contentRect];
  const CGFloat radius = self._clampedCornerRadius;

  if (_frameImage) {
    [self _drawCheckerboardInRect:contentViewRect visibleRect:dirtyRect];
  }

  // Frame-space drawing.
  [NSGraphicsContext saveGraphicsState];
  NSAffineTransform *transform = [NSAffineTransform transform];
  const CGAffineTransform m = self._modelToView;
  transform.transformStruct = (NSAffineTransformStruct) {m.a, m.b, m.c, m.d, m.tx, m.ty};
  [transform concat];
  context.imageInterpolation = _zoom >= 2 ? NSImageInterpolationNone : NSImageInterpolationHigh;

  NSBezierPath *screenPath = [NSBezierPath bezierPathWithRoundedRect:_screenRect xRadius:radius yRadius:radius];
  if (_frameImage) {
    [_frameImage drawInRect:contentRect];
    [[DEScreenColor() colorWithAlphaComponent:0.28] setFill];
    [screenPath fill];
  } else {
    // No frame yet: a plain bezel, so the screen still reads as a device.
    const CGFloat bezel =
      std::min(contentRect.size.width - _screenRect.size.width, contentRect.size.height - _screenRect.size.height) / 2;
    NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:contentRect
                                                         xRadius:radius + bezel
                                                         yRadius:radius + bezel];
    NSGradient *bodyGradient = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0.30 alpha:1]
                                                             endingColor:[NSColor colorWithWhite:0.20 alpha:1]];
    [bodyGradient drawInBezierPath:body angle:90];
    NSGradient *screenGradient =
      [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.20 green:0.30 blue:0.62 alpha:1]
                                    endingColor:[NSColor colorWithSRGBRed:0.42 green:0.22 blue:0.55 alpha:1]];
    [screenGradient drawInBezierPath:screenPath angle:-60];
  }
  if (_showsOverlay && _overlayImage) {
    [_overlayImage drawInRect:contentRect];
  }
  [DEScreenColor() setStroke];
  screenPath.lineWidth = 1.5 / _zoom;
  [screenPath stroke];

  if (_snappedX || _snappedY) {
    [DEGuideColor() setStroke];
    NSBezierPath *guides = [NSBezierPath bezierPath];
    if (_snappedX) {
      [guides moveToPoint:NSMakePoint(contentRect.size.width / 2, 0)];
      [guides lineToPoint:NSMakePoint(contentRect.size.width / 2, contentRect.size.height)];
    }
    if (_snappedY) {
      [guides moveToPoint:NSMakePoint(0, contentRect.size.height / 2)];
      [guides lineToPoint:NSMakePoint(contentRect.size.width, contentRect.size.height / 2)];
    }
    guides.lineWidth = 1 / _zoom;
    [guides stroke];
  }
  [NSGraphicsContext restoreGraphicsState];

  // View-space drawing: the safe area is relative to the screen as drawn, and handles keep their size.
  const CGRect screen = self._screenViewRect;
  if (_showsSafeArea) {
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRoundedRect:screen xRadius:radius * _zoom yRadius:radius * _zoom] addClip];
    const CGFloat top = _safeArea.top * _zoom, left = _safeArea.left * _zoom;
    const CGFloat bottom = _safeArea.bottom * _zoom, right = _safeArea.right * _zoom;
    const NSRect inner = NSMakeRect(screen.origin.x + left,
                                    screen.origin.y + top,
                                    std::max((CGFloat)0, screen.size.width - left - right),
                                    std::max((CGFloat)0, screen.size.height - top - bottom));
    NSBezierPath *band = [NSBezierPath bezierPathWithRect:screen];
    [band appendBezierPathWithRect:inner];
    band.windingRule = NSWindingRuleEvenOdd;
    [[DESafeAreaColor() colorWithAlphaComponent:0.22] setFill];
    [band fill];
    NSBezierPath *innerPath = [NSBezierPath bezierPathWithRect:NSInsetRect(inner, 0.5, 0.5)];
    const CGFloat dash[] = {4, 3};
    [innerPath setLineDash:dash count:2 phase:0];
    innerPath.lineWidth = 1;
    [DESafeAreaColor() setStroke];
    [innerPath stroke];
    [NSGraphicsContext restoreGraphicsState];

    [self _drawPillAt:[self _safeAreaHandlePoint:DECanvasDragSafeTop] vertical:NO];
    [self _drawPillAt:[self _safeAreaHandlePoint:DECanvasDragSafeBottom] vertical:NO];
    [self _drawPillAt:[self _safeAreaHandlePoint:DECanvasDragSafeLeft] vertical:YES];
    [self _drawPillAt:[self _safeAreaHandlePoint:DECanvasDragSafeRight] vertical:YES];
  }

  if (_frameImage) {
    [self _drawHandleAt:CGPointMake(CGRectGetMinX(screen), CGRectGetMinY(screen))];
    [self _drawHandleAt:CGPointMake(CGRectGetMaxX(screen), CGRectGetMinY(screen))];
    [self _drawHandleAt:CGPointMake(CGRectGetMinX(screen), CGRectGetMaxY(screen))];
    [self _drawHandleAt:CGPointMake(CGRectGetMaxX(screen), CGRectGetMaxY(screen))];
  } else {
    NSString *hint = NSLocalizedString(@"Drop a picture of the device here, or",
                                       @"Device builder: hint above the Choose Frame Image… button on the canvas");
    NSDictionary *attributes = @{
      NSFontAttributeName : [NSFont systemFontOfSize:12],
      NSForegroundColorAttributeName : [NSColor colorWithWhite:self._backgroundIsLight ? 0 : 1 alpha:0.55],
    };
    const NSSize size = [hint sizeWithAttributes:attributes];
    const CGFloat y = NSMinY(_chooseImageButton.frame) - size.height - 6;
    [hint drawAtPoint:NSMakePoint(NSMidX(self.bounds) - size.width / 2, y) withAttributes:attributes];
  }
  [self _drawDotAt:self._radiusHandlePoint color:DERadiusColor()];

  [self _drawHUD];

  if (_dropHighlighted) {
    NSBezierPath *border = [NSBezierPath bezierPathWithRect:NSInsetRect(self.bounds, 2, 2)];
    border.lineWidth = 3;
    [[NSColor controlAccentColor] setStroke];
    [border stroke];
  }
}

@end

NS_ASSUME_NONNULL_END
