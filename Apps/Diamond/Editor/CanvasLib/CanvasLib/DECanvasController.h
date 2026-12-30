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

#ifndef DE_DECanvasController_h
#define DE_DECanvasController_h

#import <CanvasLib/DECanvasInterface.h>
#import <EditorLib/DEFloatingViewerContainer.h>
#import <EditorLib/DELayerEditorSurfaceController.h>
#import <EditorLib/DESelectedDrawingToolObserver.h>
#import <EditorLib/DESplitViewContainedController.h>
#import <EditorLib/DESplitViewItem.h>
#import <EditorUtils/DEDrawingToolReceiverProtocol.h>

@class DECanvasValueApplicator;
@class DERendererInspector;
@class DRImage;
@class DRRenderer;

@interface DECanvasController : DELayerEditorSurfaceController <DECanvasDrawingToolSubscriber,
                                                                DECanvasInterface,
                                                                DEDrawingToolReceiverProtocol,
                                                                DESplitViewContainedController,
                                                                DESplitViewItemObserver,
                                                                DEFloatingViewerContainer>

- (BOOL)canvasIsEnabledForCurrentContainer:(nullable DEPatchContainer *)currentContainer;

@property (nonatomic, weak) DECanvasValueApplicator *valueApplicator;

/**
 Pauses/Resumes all renderers within canvas components.
 */
@property (nonatomic, assign) BOOL paused;

/**
 Returns an Image from the selected layer using the active renderer.

 @param layer Identifier of the layer.
 @param scale Use 2.0 for retina.
 @param canvasStateID Canvas state from which to capture. Automatic if DEIdentifierInvalid specified.
 @return generated image.
 */
- (nullable DRImage *)imageFromLayer:(DEIdentifier)layer scale:(CGFloat)scale canvasStateID:(DEIdentifier)canvasStateID;

/**
 Whether this can return an Image from the selected layer using the active renderer.

 @param layer Identifier of the layer.
 @param canvasStateID Canvas state from which to capture. Automatic if DEIdentifierInvalid specified.
 @return Whether an image could be returned for this layer.
 */
- (BOOL)canProvideImageFromLayer:(DEIdentifier)layer canvasStateID:(DEIdentifier)canvasStateID;

/**
 Tries to guess what would be the best canvas state to represent an array of layers.

 @param selection an array of identifiers to look for the best canvas state
 @return The canvas state identifier.
 */
- (DEIdentifier)canvasStateIDFromSelection:(nonnull NSArray<NSNumber *> *)selection;

/**
 Returns the renderer associated with the given stateId, if any.

  @param stateID Identifier of the state
  @return The associated renderer state info.
*/
- (nullable DERendererInspector *)rendererInfoForStateID:(DEIdentifier)stateID;

@property (nullable, nonatomic, readonly) DERendererInspector *activeRenderStateInfo;

/**
 This returns the renderer for the selected artboard. This can be used
 to measure performance using DEQPLTimedAction. Do not modify this
 renderer please.
 */
@property (nullable, nonatomic, readonly) DRRenderer *activeRenderer;

@property (nonatomic, readwrite, assign) BOOL invertedZoomDirection;

@end

#endif // DE_DECanvasController_h
