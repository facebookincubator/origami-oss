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

#import <Model/DEIdentifier.h>
#import <Model/DEValueType.h>
#import <Utils/DDefines.h>
#import <ViewUtils/DEDragDestinationView.h>
#import <diamond/foundation/device_orientation.h>

#import "DEViewerViewAppearanceDelegate.h"

@class DEDeviceInfo;
@class DEViewerDragInformationView;

@protocol DEViewerViewInteractionDelegate;
@protocol DEViewerViewAppearanceDelegate;

@interface DEViewerView : DEDragDestinationView

D_INIT_AND_NEW_UNAVAILABLE

@property (nonatomic, strong) NSView *rendererView;

@property (nonatomic, assign) BOOL showHand;
- (void)setShowHand:(BOOL)showHand animated:(BOOL)animated;
/// Whether the device has hands and is in its default orientation.
@property (nonatomic, readonly) BOOL canShowHands;
/// Where the hands are drawn, or CGRectNull while they are hidden.
@property (nonatomic, readonly) CGRect handsRect;
/// The hands image offset that moves hands drawn at offset by delta, in view coordinates.
- (CGSize)handsImageOffset:(CGSize)offset movedBy:(CGSize)delta;
@property (nonatomic, assign) BOOL showDevice;
@property (nonatomic, assign) BOOL scale1x;
@property (nonatomic, assign) BOOL autoHideTouchHint;
@property (nonatomic, assign) BOOL scaleTouchHintWithForce;
@property (nonatomic, assign) BOOL showTouchPoint;
@property (nonatomic, assign) BOOL paused;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, assign) CGFloat touchForce;
@property (nonatomic, assign) diamond::engine::DeviceOrientation deviceOrientation;
@property (nonatomic, assign) diamond::engine::InterfaceOrientation interfaceOrientation;

@property (nonatomic, copy) DEDeviceInfo *device;
@property (nonatomic, copy) NSString *deviceColor;

// Used in recording to hide everything except the screen, but keep spacing/sizing the same.
@property (nonatomic, assign) BOOL onlyShowScreen;

@property (nonatomic, readonly, strong) DEViewerDragInformationView *dragInfoView;

@property (nonatomic, readonly, assign) CGRect screenRect;
@property (nonatomic, readonly, assign) CGRect deviceRect;
@property (nonatomic, readonly, assign) CGFloat renderedPadding;

@property (nonatomic, readwrite, weak) id<DEViewerViewInteractionDelegate> delegate;

@property (nonatomic, readwrite, weak) id<DEViewerViewAppearanceDelegate> appearanceDelegate;

- (void)cycleHands;
- (void)flipHand;

// Whether the mouse pointer is inside the viewer.
@property (nonatomic, assign) BOOL mousePointerInside;

// Whether to possibly update the mouse pointer based on the device. Disabled while recording.
@property (nonatomic, assign) BOOL shouldUpdateMousePointer;

@end

#pragma mark - DEViewerViewInteractionDelegate

@protocol DEViewerViewInteractionDelegate <NSObject>

// Points defined as from the top left of the renderer's outputView
- (void)viewer:(DEViewerView *)viewer receivedLeftMouseDownAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedRightMouseDownAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedMiddleMouseDownAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedMouseDraggedAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedLeftMouseUpAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedRightMouseUpAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedMiddleMouseUpAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedMouseMoveAtPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer
  receivedPressureUpdate:(CGFloat)pressure
                   point:(CGPoint)point
       forceTouchEnabled:(BOOL)forceTouchEnabled
         forceTouchStage:(NSUInteger)forceTouchStage;
- (void)viewer:(DEViewerView *)viewer receivedMouseScrollWithDelta:(CGVector)scrollingDelta;

- (void)viewer:(DEViewerView *)viewer
  receivedDraggedFiles:(NSArray *)files
                  type:(DEValueType)type
               atPoint:(CGPoint)point;
- (void)viewer:(DEViewerView *)viewer receivedPasteboardData:(NSPasteboard *)pasteboard atPoint:(CGPoint)point;

- (void)viewer:(DEViewerView *)viewer receivedKeyDown:(NSString *)key;
- (void)viewer:(DEViewerView *)viewer receivedKeyUp:(NSString *)key;

- (void)viewer:(DEViewerView *)viewer updatedTrackpadTouches:(NSSet *)touches;

- (void)viewer:(DEViewerView *)viewer
  didRotateToDeviceOrientation:(diamond::engine::DeviceOrientation)deviceOrientation;

@end
