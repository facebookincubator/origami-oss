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

#pragma once

#import <AppKit/AppKit.h>

#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@protocol DEDeviceBuilderCanvasViewDelegate;

/// A number without grouping separators, with at most this many decimals.
D_EXTERN NSString *DEFormatNumber(CGFloat value, NSInteger fractionDigits);

/**
 The device builder's layout editor: the frame image with the screen on it, to line up by hand.

 Drag the screen to move it, drag its corners to resize it (Option resizes from the center), drag the yellow dot to
 round its corners and drag the orange edges to set the safe area. Arrow keys nudge the screen a pixel, ten with
 Shift. Pinch or Command-scroll to zoom, scroll or drag the background to pan. Drop an image to use it as the frame.

 Everything is in frame image pixels, from the top left. The canvas only reports changes; the delegate applies them
 and sets the new values back.
 */
D_FINAL_CLASS
@interface DEDeviceBuilderCanvasView : NSView

@property (nullable, nonatomic, weak) id<DEDeviceBuilderCanvasViewDelegate> delegate;

/// The frame drawn behind the screen. Without one the canvas draws a plain bezel, and the screen cannot be moved.
@property (nullable, nonatomic, strong) NSImage *frameImage;
/// The frame drawn over the screen, when showsOverlay is on.
@property (nullable, nonatomic, strong) NSImage *overlayImage;
/// The size of everything drawn: the frame image's pixel size, or the bezel's.
@property (nonatomic, assign) CGSize contentSize;

@property (nonatomic, assign) CGRect screenRect;
/// Height over width, kept while resizing.
@property (nonatomic, assign) CGFloat screenAspectRatio;
@property (nonatomic, assign) CGFloat cornerRadius;
/// Relative to the screen as drawn: with the device turned, the top inset is along its side.
@property (nonatomic, assign) NSEdgeInsets safeArea;
/// Draws the device turned, for editing the other orientation's safe area: 1 is counterclockwise, -1 is clockwise.
@property (nonatomic, assign) NSInteger quarterTurn;
@property (nonatomic, assign) BOOL showsSafeArea;
@property (nonatomic, assign) BOOL showsOverlay;
/// Behind the device. White by default, as the viewer's.
@property (nonatomic, copy) NSColor *backgroundColor;
/// Screen points per frame pixel, for the measurements shown while dragging.
@property (nonatomic, assign) CGFloat pointsPerPixel;

@property (nonatomic, readonly) CGFloat zoom;
- (void)zoomToFit;
- (void)zoomIn;
- (void)zoomOut;
/// One frame pixel per point: 100%.
- (void)zoomToActualSize;

@end

@protocol DEDeviceBuilderCanvasViewDelegate <NSObject>

/// A drag or a nudge is about to change something: one undo step.
- (void)canvasWillBeginChange:(DEDeviceBuilderCanvasView *)canvas;
- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didChangeScreenRect:(CGRect)screenRect;
- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didChangeCornerRadius:(CGFloat)cornerRadius;
- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didChangeSafeArea:(NSEdgeInsets)safeArea;
- (void)canvasDidEndChange:(DEDeviceBuilderCanvasView *)canvas;
- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didReceiveImageAtURL:(NSURL *)url;
/// The Choose Frame Image… button the canvas shows while there is no frame image.
- (void)canvasChooseFrameImage:(DEDeviceBuilderCanvasView *)canvas;
- (void)canvasDidChangeZoom:(DEDeviceBuilderCanvasView *)canvas;

@end

NS_ASSUME_NONNULL_END
