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

#import <EditorLib/DEEditorControllerInterface.h>
#import <Model/DEIdentifier.h>
#import <Renderer/DRRenderer.h>
#import <Utils/DDefines.h>
#import <diamond/foundation/device_info_generated.h>

#import "DERecordSourceConfig.h"
#import "DEViewerOwner.h"
#import "DEViewerViewAppearanceDelegate.h"

@class DEDeviceInfo;
@class DEEngineBridge;
@class DERendererInspector;
@class DEViewerDragInformationView;
@class DRRendererInfo;

typedef NS_ENUM(NSInteger, DETouchPointVisibility) {
  DETouchPointVisibilityVisible = 0,
  DETouchPointVisibilityAutoHides = 1,
  DETouchPointVisibilityHidden = 2,
};

extern NSString *const DEViewerControllerEvaluatorReadyNotification;

@interface DEViewerController : NSViewController <DEViewerOwner>

D_INIT_AND_NEW_UNAVAILABLE
D_INIT_WITH_CODER_UNAVAILABLE
D_INIT_WITH_NIB_NAME_UNAVAILABLE

- (instancetype)initWithEngineBridge:(DEEngineBridge *)editorEngineBridge
                     editorInterface:(id<DEEditorControllerInterface>)editor
            viewerAppearanceDelegate:(id<DEViewerViewAppearanceDelegate>)appearanceDelegate
                       initialDevice:(DEDeviceInfo *)device
                  initialDeviceColor:(NSString *)deviceColor;

// Viewer Properties
@property (nonatomic, assign) BOOL showHand;
@property (nonatomic, assign) BOOL showDevice;
@property (nonatomic, assign) BOOL scale1x;
@property (nonatomic, assign) DETouchPointVisibility touchPointVisibility;
@property (nonatomic, assign) BOOL scaleTouchHintWithForce;
@property (nonatomic, assign) BOOL paused;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, assign) BOOL canRotateDevice;
@property (nonatomic, assign) BOOL remoteDeviceDrivingFrames;
@property (nonatomic, assign) BOOL deviceSupportsRotation;
@property (nonatomic, assign) BOOL canShowHands;
@property (nonatomic, assign) BOOL slowAnimationsEnabled;
@property (nonatomic, assign) BOOL softKeyboardEnabled;

- (void)setHoveredLayers:(nullable NSArray<NSNumber *> *)hoveredLayers;
- (void)setTopObservedInstancePath:(nullable DEPatchIndexPathModel *)topObservedInstancePath;

@property (nonatomic, readonly) DRRenderer *renderer;
@property (nonnull, nonatomic, readonly) DERendererInspector *rendererInspector;

// Device Info
@property (nonatomic, copy) DEDeviceInfo *device;
@property (nonatomic, copy) NSString *deviceColor;

// To show informtion about floating viewer dock/undock status
@property (nonatomic, readonly, strong) DEViewerDragInformationView *dragInfoView;

// Used by the recording
@property (nonatomic, assign) CGRect screenRect;

/// When editing text, this will be the text field, otherwise the viewer view.
@property (nonatomic, readonly, strong) NSView *viewToMakeFirstResponder;

// Info from the engine about how the renderer should behave
@property (nonatomic, strong) DRRendererInfo *rendererInfo;

- (void)backForwardButtonClicked:(NSSegmentedControl *)control;

- (void)restart;
- (void)invalidate;

- (void)cycleDeviceHand;
- (void)flipDeviceHand;

// Whether the mouse pointer is inside the viewer.
@property (nonatomic, assign) BOOL mousePointerInside;

- (void)enableInterfaceOrientation;
- (void)rotateDeviceInClockwiseDirection:(BOOL)inClockwiseDirection;
- (void)setDeviceAppearance:(const diamond::engine::DeviceAppearance)appearance;
- (void)removeEvaluatorObserver:(id<DREvaluatorObserver>)observer;

#pragma mark - Recording

- (void)recordClicked:(NSButton *)sender;
@property (nonatomic, readwrite, assign) BOOL recordingMode;
- (void)recordStopOrCancelRequested;
@property (nonatomic, readonly) DERecordSourceConfig recordSourceConfig;

- (void)updateRecordSourceConfig:(const DERecordSourceConfig &)sourceConfig;
- (void)prepareForRecording:(void (^)(NSError *_Nullable error))completionBlock;
- (void)beginRecording;
- (void)endRecordingWithCompletion:(void (^_Nullable)(NSError *_Nullable error, NSURL *_Nullable fileURL))completion;

#pragma mark - Image Export.

/**
 Returns an Image from the selected layer using the active renderer.

 @param layer Identifier of the layer.
 @param scale use 2.0 for retina.
 @return generated image.
 */
- (DRImage *)imageFromLayer:(DEIdentifier)layer scale:(CGFloat)scale;

/// An image of the whole Viewer as the screen composites it (3D transforms, filters, shaders included), with the keyboard
/// when it shows; drawn offscreen, so the Viewer is not touched. Calls `completion` on the main thread.
- (void)compositedImageWithScale:(CGFloat)scale completion:(void (^)(DRImage *_Nullable image))completion;

@end
