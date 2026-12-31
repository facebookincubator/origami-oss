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

#import "DEDeviceBuilderPreviewView.h"

#import <DEDevice/DEDeviceInfo.h>
#import <diamond/foundation/device_orientation.h>

#import "DECustomDeviceDraft.h"
#import <ViewerEditorLib/DEViewerView.h>
// After DEViewerView.h, which it extends.
#import <ViewerEditorLib/DEViewerView+Private.h>

#include <algorithm>

NS_ASSUME_NONNULL_BEGIN

using diamond::engine::DeviceOrientation;

/// The four orientations in counterclockwise order, with the draft's flag for each.
static const struct {
  DeviceOrientation orientation;
  DECustomDeviceOrientationMask mask;
} kDECounterclockwiseOrder[] = {
  {DeviceOrientation::DevicePortrait, DECustomDeviceOrientationMaskPortrait},
  {DeviceOrientation::DeviceLandscapeLeft, DECustomDeviceOrientationMaskLandscapeLeft},
  {DeviceOrientation::DevicePortraitUpsideDown, DECustomDeviceOrientationMaskPortraitUpsideDown},
  {DeviceOrientation::DeviceLandscapeRight, DECustomDeviceOrientationMaskLandscapeRight},
};

@class DEDeviceBuilderSampleScreenView;

/// Draws the sample screen whole. DEViewerView places the screen with its layers' transforms, which AppKit does not
/// know about, so a layer-backed view would draw only the part AppKit thinks is visible. This layer is hosted
/// instead, and draws everything, as a prototype's renderer does.
@interface DEDeviceBuilderSampleLayer : CALayer
@property (nullable, nonatomic, weak) DEDeviceBuilderSampleScreenView *sampleView;
@end

/// Stands in for a prototype on the preview's screen: a wallpaper, the screen's size, and the safe area marked.
@interface DEDeviceBuilderSampleScreenView : NSView
@property (nonatomic, assign) NSEdgeInsets safeArea;
@property (nonatomic, assign) BOOL showsSafeArea;
@property (nonatomic, copy) NSString *caption;
- (void)drawSampleInBounds:(NSRect)bounds;
@end

@implementation DEDeviceBuilderSampleLayer

- (nullable id<CAAction>)actionForKey:(NSString *)event
{
  // A hosted layer animates its changes, which AppKit spares the layers it backs views with. The viewer moves the
  // screen itself.
  return nil;
}

- (void)drawInContext:(CGContextRef)context
{
  DEDeviceBuilderSampleScreenView *view = _sampleView;
  if (!view) {
    return;
  }
  // Draw top down, as the flipped view would. Core Animation has already flipped the context when the layer's
  // ancestors flip its contents, as the viewer's do.
  const CGRect bounds = self.bounds;
  if (!self.contentsAreFlipped) {
    CGContextTranslateCTM(context, 0, bounds.size.height);
    CGContextScaleCTM(context, 1, -1);
  }
  NSGraphicsContext *previous = NSGraphicsContext.currentContext;
  NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:YES];
  [view drawSampleInBounds:bounds];
  NSGraphicsContext.currentContext = previous;
}

@end

@implementation DEDeviceBuilderSampleScreenView

- (instancetype)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame:frameRect];
  if (!self) {
    return nil;
  }
  DEDeviceBuilderSampleLayer *layer = [DEDeviceBuilderSampleLayer layer];
  layer.sampleView = self;
  layer.needsDisplayOnBoundsChange = YES;
  layer.contentsScale = 2;
  // Setting the layer before wantsLayer makes the view host it: AppKit leaves its drawing to the layer.
  self.layer = layer;
  self.wantsLayer = YES;
  _caption = @"";
  return self;
}

- (void)viewDidChangeBackingProperties
{
  [super viewDidChangeBackingProperties];
  self.layer.contentsScale = std::max((CGFloat)2, self.window.backingScaleFactor);
  [self.layer setNeedsDisplay];
}

- (void)setNeedsDisplay:(BOOL)needsDisplay
{
  [super setNeedsDisplay:needsDisplay];
  if (needsDisplay) {
    [self.layer setNeedsDisplay];
  }
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawSampleInBounds:(NSRect)bounds
{
  NSGradient *wallpaper =
    [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithSRGBRed:0.13 green:0.42 blue:0.55 alpha:1],
                                                   0.0,
                                                   [NSColor colorWithSRGBRed:0.24 green:0.25 blue:0.58 alpha:1],
                                                   0.55,
                                                   [NSColor colorWithSRGBRed:0.47 green:0.22 blue:0.52 alpha:1],
                                                   1.0,
                                                   nil];
  [wallpaper drawInRect:bounds angle:70];

  const NSEdgeInsets s = _safeArea;
  const NSRect safe = NSMakeRect(s.left,
                                 s.top,
                                 std::max((CGFloat)0, bounds.size.width - s.left - s.right),
                                 std::max((CGFloat)0, bounds.size.height - s.top - s.bottom));
  const CGFloat unit = std::max((CGFloat)8, std::min(bounds.size.width, bounds.size.height) / 24);

  // A card in the safe area with the screen's size on it.
  const NSRect card =
    NSInsetRect(NSMakeRect(safe.origin.x, safe.origin.y + unit * 2, safe.size.width, unit * 7), unit, 0);
  if (card.size.width > 0) {
    [[NSColor colorWithWhite:1 alpha:0.9] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:card xRadius:unit yRadius:unit] fill];
    NSMutableParagraphStyle *centered = [NSMutableParagraphStyle new];
    centered.alignment = NSTextAlignmentCenter;
    NSDictionary *attributes = @{
      NSFontAttributeName : [NSFont systemFontOfSize:unit * 1.1 weight:NSFontWeightSemibold],
      NSForegroundColorAttributeName : [NSColor colorWithWhite:0.15 alpha:1],
      NSParagraphStyleAttributeName : centered,
    };
    const CGFloat textHeight = [_caption sizeWithAttributes:attributes].height;
    [_caption drawInRect:NSMakeRect(card.origin.x, NSMidY(card) - textHeight / 2, card.size.width, textHeight)
          withAttributes:attributes];
  }

  // A home indicator where one would be.
  if (s.bottom > 0) {
    const CGFloat width = std::min(bounds.size.width * 0.36, (CGFloat)140);
    const NSRect pill = NSMakeRect(NSMidX(bounds) - width / 2, NSMaxY(bounds) - s.bottom / 2 - 2.5, width, 5);
    [[NSColor colorWithWhite:1 alpha:0.85] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:2.5 yRadius:2.5] fill];
  }

  if (_showsSafeArea) {
    [[[NSColor systemOrangeColor] colorWithAlphaComponent:0.35] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, bounds.size.width, s.top), NSCompositingOperationSourceOver);
    NSRectFillUsingOperation(NSMakeRect(0, NSMaxY(bounds) - s.bottom, bounds.size.width, s.bottom),
                             NSCompositingOperationSourceOver);
    NSRectFillUsingOperation(NSMakeRect(0, s.top, s.left, safe.size.height), NSCompositingOperationSourceOver);
    NSRectFillUsingOperation(NSMakeRect(NSMaxX(bounds) - s.right, s.top, s.right, safe.size.height),
                             NSCompositingOperationSourceOver);
    NSBezierPath *edge = [NSBezierPath bezierPathWithRect:NSInsetRect(safe, 0.5, 0.5)];
    const CGFloat dash[] = {4, 3};
    [edge setLineDash:dash count:2 phase:0];
    [[NSColor systemOrangeColor] setStroke];
    [edge stroke];
  }
}

@end

typedef NS_ENUM(NSInteger, DEHandsDrag) {
  DEHandsDragNone,
  DEHandsDragMove,
  DEHandsDragResize,
};

static const CGFloat kDEHandsHandleRadius = 6;

/// Over the viewer: outlines the hands under the pointer and takes the drags that move and resize them. Clicks
/// anywhere else pass through.
@interface DEDeviceBuilderHandsOverlay : NSView
@property (nullable, nonatomic, weak) DEDeviceBuilderPreviewView *preview;
@end

@interface DEDeviceBuilderPreviewView ()
- (CGRect)_handsRectInView:(NSView *)view;
- (void)_handsDragBegan:(DEHandsDrag)drag at:(NSPoint)point inView:(NSView *)view;
- (void)_handsDraggedTo:(NSPoint)point inView:(NSView *)view;
- (void)_handsDragEnded;
@end

@implementation DEDeviceBuilderHandsOverlay {
  NSTrackingArea *_Nullable _trackingArea;
  BOOL _hovering;
  DEHandsDrag _drag;
}

- (BOOL)isFlipped
{
  return YES;
}

- (CGRect)_handsRect
{
  return [_preview _handsRectInView:self];
}

/// Inside the visible part of the hands, so it can be reached however large they are.
- (NSPoint)_handlePoint
{
  const CGRect visible = CGRectIntersection(self._handsRect, NSInsetRect(self.bounds, 16, 16));
  return CGRectIsNull(visible) ? NSMakePoint(NAN, NAN) : NSMakePoint(CGRectGetMaxX(visible), CGRectGetMaxY(visible));
}

- (DEHandsDrag)_dragAtPoint:(NSPoint)point
{
  const NSPoint handle = self._handlePoint;
  if (!isnan(handle.x) && hypot(point.x - handle.x, point.y - handle.y) <= kDEHandsHandleRadius + 4) {
    return DEHandsDragResize;
  }
  return CGRectContainsPoint(self._handsRect, point) ? DEHandsDragMove : DEHandsDragNone;
}

- (nullable NSView *)hitTest:(NSPoint)point
{
  const NSPoint local = [self convertPoint:point fromView:self.superview];
  return [self _dragAtPoint:local] == DEHandsDragNone ? nil : self;
}

- (void)updateTrackingAreas
{
  [super updateTrackingAreas];
  if (_trackingArea) {
    [self removeTrackingArea:_trackingArea];
  }
  _trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                               options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                               NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                                 owner:self
                                              userInfo:nil];
  [self addTrackingArea:_trackingArea];
}

- (void)_updateHoverAt:(NSPoint)point
{
  const DEHandsDrag drag = [self _dragAtPoint:point];
  const BOOL hovering = drag != DEHandsDragNone;
  if (hovering != _hovering) {
    _hovering = hovering;
    [self setNeedsDisplay:YES];
  }
  if (drag == DEHandsDragResize) {
    [[NSCursor crosshairCursor] set];
  } else if (drag == DEHandsDragMove) {
    [[NSCursor openHandCursor] set];
  } else {
    [[NSCursor arrowCursor] set];
  }
}

- (void)mouseMoved:(NSEvent *)event
{
  if (_drag == DEHandsDragNone) {
    [self _updateHoverAt:[self convertPoint:event.locationInWindow fromView:nil]];
  }
}

- (void)mouseExited:(NSEvent *)event
{
  if (_drag == DEHandsDragNone && _hovering) {
    _hovering = NO;
    [[NSCursor arrowCursor] set];
    [self setNeedsDisplay:YES];
  }
}

- (void)mouseDown:(NSEvent *)event
{
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  _drag = [self _dragAtPoint:point];
  if (_drag == DEHandsDragNone) {
    return;
  }
  if (_drag == DEHandsDragMove) {
    [[NSCursor closedHandCursor] set];
  }
  [_preview _handsDragBegan:_drag at:point inView:self];
}

- (void)mouseDragged:(NSEvent *)event
{
  if (_drag != DEHandsDragNone) {
    [_preview _handsDraggedTo:[self convertPoint:event.locationInWindow fromView:nil] inView:self];
    [self setNeedsDisplay:YES];
  }
}

- (void)mouseUp:(NSEvent *)event
{
  if (_drag == DEHandsDragNone) {
    return;
  }
  _drag = DEHandsDragNone;
  [_preview _handsDragEnded];
  [self _updateHoverAt:[self convertPoint:event.locationInWindow fromView:nil]];
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect
{
  if (!_hovering && _drag == DEHandsDragNone) {
    return;
  }
  const CGRect hands = self._handsRect;
  if (CGRectIsNull(hands)) {
    return;
  }
  NSBezierPath *outline = [NSBezierPath bezierPathWithRect:NSInsetRect(hands, 0.5, 0.5)];
  const CGFloat dash[] = {5, 4};
  [outline setLineDash:dash count:2 phase:0];
  // The accent color shows on any background, as the handle's ring does.
  [[NSColor controlAccentColor] setStroke];
  [outline stroke];

  const NSPoint handle = self._handlePoint;
  if (!isnan(handle.x)) {
    NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(handle.x - kDEHandsHandleRadius,
                                                                          handle.y - kDEHandsHandleRadius,
                                                                          kDEHandsHandleRadius * 2,
                                                                          kDEHandsHandleRadius * 2)];
    [[NSColor whiteColor] setFill];
    [dot fill];
    [[NSColor controlAccentColor] setStroke];
    dot.lineWidth = 2;
    [dot stroke];
  }
}

@end

@implementation DEDeviceBuilderPreviewView {
  DEViewerView *_viewer;
  DEDeviceBuilderSampleScreenView *_sample;
  DEDeviceBuilderHandsOverlay *_handsOverlay;
  DECustomDeviceDraft *_Nullable _draft;

  NSPoint _dragStart;
  CGPoint _dragHandsCenter;
  CGSize _dragStartOffset;
  CGFloat _dragStartScale;
  DEHandsDrag _drag;
}

- (instancetype)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame:frameRect];
  if (!self) {
    return nil;
  }
  _showsHands = YES;
  _showsSafeArea = YES;

  _sample = [[DEDeviceBuilderSampleScreenView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];

  _viewer = [[DEViewerView alloc] initWithFrame:self.bounds];
  _viewer.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _viewer.showTouchPoint = NO;
  _viewer.shouldUpdateMousePointer = NO;
  [_viewer unregisterDraggedTypes]; // It takes files for a document.
  _viewer.showHand = NO;
  // Expanded is the viewer window's mode that shows the device around the screen. Start there rather than animate to it.
  _viewer.expanded = YES;
  _viewer.showDevice = YES;
  _viewer.expandProgress = 1;
  _viewer.showDeviceProgress = 1;
  _viewer.rendererView = _sample;
  [self addSubview:_viewer];
  self.backgroundColor = [NSColor whiteColor];

  _handsOverlay = [[DEDeviceBuilderHandsOverlay alloc] initWithFrame:self.bounds];
  _handsOverlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _handsOverlay.preview = self;
  [self addSubview:_handsOverlay];

  self.accessibilityRole = NSAccessibilityImageRole;
  self.accessibilityLabel =
    NSLocalizedString(@"Device preview", @"Accessibility label of the device builder's preview");
  return self;
}

- (DEViewerView *)viewerView
{
  return _viewer;
}

- (void)setBackgroundColor:(NSColor *)backgroundColor
{
  _backgroundColor = [backgroundColor copy];
  // The viewer reads the color's RGB components.
  _viewer.backgroundColor = [backgroundColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: NSColor.whiteColor;
}

- (void)viewDidUnhide
{
  [super viewDidUnhide];
  // The viewer skips laying out while it is hidden.
  _viewer.needsLayout = YES;
}

- (DeviceOrientation)_currentOrientation
{
  const DeviceOrientation orientation = _viewer.deviceOrientation;
  return orientation == diamond::engine::DeviceOrientationInvalid ? DeviceOrientation::DevicePortrait : orientation;
}

- (void)_setOrientation:(DeviceOrientation)orientation
{
  _viewer.deviceOrientation = orientation;
  _viewer.interfaceOrientation = diamond::engine::interfaceOrientationForDeviceOrientation(orientation);
}

- (void)_updateSample
{
  if (!_draft) {
    return;
  }
  const BOOL landscapeInterface = diamond::engine::deviceOrientationIsLandscape(self._currentOrientation);
  const NSEdgeInsets safeArea = landscapeInterface ? _draft.landscapeSafeArea : _draft.portraitSafeArea;
  CGSize size = _draft.screenSize;
  if (landscapeInterface != DECustomDeviceOrientationIsLandscape(_draft.defaultOrientation)) {
    size = CGSizeMake(size.height, size.width);
  }
  NSString *caption =
    [NSString stringWithFormat:NSLocalizedString(@"%@ × %@ pt @%@x", @"Device builder: sample screen"),
                               [DEDeviceInfo stringForScale:size.width],
                               [DEDeviceInfo stringForScale:size.height],
                               [DEDeviceInfo stringForScale:_draft.screenScale]];
  if (!NSEdgeInsetsEqual(_sample.safeArea, safeArea) || _sample.showsSafeArea != _showsSafeArea ||
      ![_sample.caption isEqualToString:caption]) {
    _sample.safeArea = safeArea;
    _sample.showsSafeArea = _showsSafeArea;
    _sample.caption = caption;
    [_sample setNeedsDisplay:YES];
  }

  // Only where a document's viewer would show them: it turns hands off when the device turns from its default
  // orientation. At once, not sliding in as the viewer window's do.
  [_viewer setShowHand:_showsHands && _draft.hands != DECustomDeviceHandsNone && _viewer.canShowHands animated:NO];
  _handsOverlay.needsDisplay = YES;
}

- (void)updateWithDraft:(DECustomDeviceDraft *)draft colorName:(nullable NSString *)colorName
{
  const BOOL turned = _draft && _draft.defaultOrientation != draft.defaultOrientation;
  _draft = [draft copy];
  _viewer.device = draft.previewDevice;
  _viewer.deviceColor = colorName ?: @"";
  if (turned) {
    // The viewer keeps its orientation while the device has the same key.
    [self _setOrientation:_viewer.device.defaultDeviceOrientation];
  }
  [self _updateSample];
}

- (void)setShowsHands:(BOOL)showsHands
{
  _showsHands = showsHands;
  [self _updateSample];
}

- (void)setShowsSafeArea:(BOOL)showsSafeArea
{
  _showsSafeArea = showsSafeArea;
  [self _updateSample];
}

- (BOOL)canRotate
{
  const DECustomDeviceOrientationMask supported = _draft.supportedOrientations;
  return supported != 0 && (supported & (supported - 1)) != 0;
}

#pragma mark - Hands

- (CGRect)_handsRectInView:(NSView *)view
{
  const CGRect rect = _viewer.handsRect;
  return CGRectIsNull(rect) ? CGRectNull : [view convertRect:rect fromView:_viewer];
}

- (void)_handsDragBegan:(DEHandsDrag)drag at:(NSPoint)point inView:(NSView *)view
{
  if (!_draft || CGRectIsNull([self _handsRectInView:view])) {
    _drag = DEHandsDragNone;
    return;
  }
  _drag = drag;
  // First: it takes a value being typed in the inspector, which can move the hands.
  [_delegate previewWillBeginChange:self];
  const CGRect hands = [self _handsRectInView:view];
  _dragStart = point;
  _dragHandsCenter = CGPointMake(CGRectGetMidX(hands), CGRectGetMidY(hands));
  _dragStartOffset = _draft.handsOffset;
  _dragStartScale = _draft.handsScale;
}

- (void)_handsDraggedTo:(NSPoint)point inView:(NSView *)view
{
  if (_drag == DEHandsDragNone) {
    return;
  }
  CGSize offset = _dragStartOffset;
  CGFloat scale = _dragStartScale;
  if (_drag == DEHandsDragMove) {
    // The drag in the viewer's coordinates, turned back into an offset by the viewer, which placed the hands.
    const NSPoint start = [_viewer convertPoint:_dragStart fromView:view];
    const NSPoint now = [_viewer convertPoint:point fromView:view];
    offset = [_viewer handsImageOffset:_dragStartOffset movedBy:CGSizeMake(now.x - start.x, now.y - start.y)];
    offset = CGSizeMake(std::round(offset.width), std::round(offset.height));
  } else {
    // The hands grow about their center, in proportion to their scale.
    const CGFloat from = hypot(_dragStart.x - _dragHandsCenter.x, _dragStart.y - _dragHandsCenter.y);
    const CGFloat to = hypot(point.x - _dragHandsCenter.x, point.y - _dragHandsCenter.y);
    if (from > 1) {
      scale = std::clamp(std::round(_dragStartScale * to / from * 100) / 100, (CGFloat)0.1, (CGFloat)10);
    }
  }
  [_delegate preview:self didChangeHandsOffset:offset scale:scale];
}

- (void)_handsDragEnded
{
  if (_drag == DEHandsDragNone) {
    return;
  }
  _drag = DEHandsDragNone;
  [_delegate previewDidEndChange:self];
}

#pragma mark - Rotation

- (void)rotateCounterclockwise
{
  if (!_draft || !self.canRotate) {
    return;
  }
  NSInteger index = 0;
  for (NSInteger i = 0; i < 4; i++) {
    if (kDECounterclockwiseOrder[i].orientation == self._currentOrientation) {
      index = i;
    }
  }
  for (NSInteger n = 1; n <= 4; n++) {
    const auto next = kDECounterclockwiseOrder[(index + n) % 4];
    if (_draft.supportedOrientations & next.mask) {
      [self _setOrientation:next.orientation];
      break;
    }
  }
  [self _updateSample];
}

@end

NS_ASSUME_NONNULL_END
