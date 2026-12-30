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

#ifndef DE_DECanvasStateRenderersView_h
#define DE_DECanvasStateRenderersView_h

#import <DEView/DEView.h>
#import <Model/DEIdentifier.h>
#import <Utils/DDefines.h>
#import <folly/container/F14Map-fwd.h>

NS_ASSUME_NONNULL_BEGIN

@class DECanvasComponentStyle;
@class DECanvasStateModel;
@class DEDeviceInfo;
@class DEEngineBridge;
@class DEPatchIndexPathModel;
@class DRRenderer;
@protocol DECanvasResponder;

/// Responsible for rendering the renderers for states in canvas.
D_FINAL_CLASS
@interface DECanvasStateRenderersView : DEView

D_INIT_AND_NEW_UNAVAILABLE
D_INIT_WITH_CODER_UNAVAILABLE

// Canvas UI State
- (void)setZoomLevel:(CGFloat)zoomLevel;
- (void)setEngineBridge:(nullable DEEngineBridge *)engineBridge;
- (void)setCanvasResponder:(id<DECanvasResponder>)canvasResponder;
- (void)setCanvasStates:(NSArray<DECanvasStateModel *> *)canvasStates;
- (void)setCanvasStateFrames:(folly::F14FastMap<DEIdentifier, CGRect>)canvasStateFrames;
- (void)setDevice:(nullable DEDeviceInfo *)device;
- (void)setStyle:(DECanvasComponentStyle *)style;
- (void)setCalloutLayers:(nullable NSArray<NSNumber *> *)calloutLayers;
- (void)setTopObservedInstancePath:(nullable DEPatchIndexPathModel *)topObservedInstancePath;
- (void)setIsLiveZooming:(BOOL)isLiveZooming;

// Outputs
- (nullable DRRenderer *)rendererForStateID:(DEIdentifier)stateID;

@end

NS_ASSUME_NONNULL_END

#endif // DE_DECanvasStateRenderersView_h
