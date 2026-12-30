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

#ifndef DE_DECanvasInterface_h
#define DE_DECanvasInterface_h

#import <EditorLib/DECanvasAlignmentOperations.h>

@class DEPortModel;
@class DRRenderer;
@class NSImage;

/**
 Instead of passing around DECanvasController we pass around this protocol.
 Sometimes we need access to canvas specific things in other places (e.g. getting the suggested position of a new artboard)
 */
@protocol DECanvasInterface <NSObject>

- (void)alignLayersWithAlignmentOperation:(DECanvasAlignmentOperation)operation;

- (void)portsDidBeginUpdateOnInspector:(nonnull NSArray<DEPortModel *> *)ports;

- (void)portsDidEndUpdateOnInspector:(nonnull NSArray<DEPortModel *> *)ports;

- (void)setPosition:(CGPoint)position ofState:(DEIdentifier)state;

- (void)centerArtboard:(DEIdentifier)artboardId;

- (void)setZoom:(CGFloat)magnification;

/// Call to have the canvas insert a new artboard.
- (void)addScreenArtboard;

/**
 Allows for a preview image of a state to be rendered. Preview images are rendered at 1x and should only be used for UI representations such as lists

 @param stateId The identifier of state to render
 @return An image of the state or nil if no image could be generated
 */
- (nullable NSImage *)previewImageForCanvasStateID:(DEIdentifier)stateId;

/**
 For Debugger console
 */

@property (nullable, nonatomic, readonly) DRRenderer *activeRenderer;

@end

#endif // DE_DECanvasInterface_h
