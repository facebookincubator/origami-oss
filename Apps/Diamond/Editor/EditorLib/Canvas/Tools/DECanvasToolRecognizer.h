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

#ifndef DE_DECanvasToolRecognizer_h
#define DE_DECanvasToolRecognizer_h

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#import <Model/DEIdentifier.h>

NS_ASSUME_NONNULL_BEGIN

@class DECanvasDrawingToolbarItem;
@class DEInsertionModel;
@class DELayer;
@class DEVisualLayoutScenario;
@class DRRenderer;

@protocol DEMainLookup;

struct DELibraryInstance;

@protocol DECanvasToolInterface;

// Events are already pre-processed by canvas before ending up here
@protocol DECanvasToolRecognizer <NSObject>

- (instancetype)initWithDrawingToolbarItem:(DECanvasDrawingToolbarItem *)tool;

- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseDownAtPoint:(CGPoint)point
           inState:(DEIdentifier)ident
          renderer:(DRRenderer *)renderer;
- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseDraggedAtPoint:(CGPoint)point
              inState:(DEIdentifier)ident
          translation:(CGPoint)translation
             renderer:(DRRenderer *)renderer;
- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseUpAtPoint:(CGPoint)point
         inState:(DEIdentifier)ident
        renderer:(DRRenderer *)renderer;

- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseCancelledAtPoint:(CGPoint)point
                inState:(DEIdentifier)ident
               renderer:(DRRenderer *)renderer;

@end

// Implemented by the canvas controller, specifying the API tools can use
// DO NOT cast this to DECanvasController
@protocol DECanvasToolInterface <NSObject>

- (DELibraryInstance)libraryPatchWithPrototype:(NSString *)prototype;

- (DEInsertionModel *)currentContainerInsertionModelForCanvasTool;

- (DELibraryInstance)layoutPlaceholderInstance;

// If this is nil we should just insert with the default focus
- (DELayer *)hierarchyModelToInsertLayerInto;

- (BOOL)tool:(DECanvasDrawingToolbarItem *)tool
  insertInsertionModel:(DEInsertionModel *)model
      priorityRenderer:(nullable DRRenderer *)priorityRenderer;

// After you perform your mutation, you should tell canvas which layer you've inserted
- (void)setToolInteractingLayer:(DEIdentifier)ident;

- (void)tool:(DECanvasDrawingToolbarItem *)tool
  didBeginRecognizing:(id<DECanvasToolRecognizer>)recognizer
              atPoint:(CGPoint)point
              inState:(DEIdentifier)state
             renderer:(DRRenderer *)renderer;

- (void)tool:(DECanvasDrawingToolbarItem *)tool didEndRecognizing:(id<DECanvasToolRecognizer>)recognizer;

// Resizing only works if the layer has reached the renderer. This will return NO until then. If this returns NO then tool:resizeLayerWithRect:translation: will be a no-op.
- (BOOL)toolCanBeginResizing:(DECanvasDrawingToolbarItem *)tool;

// For rectangle-drawing things. Returns false if resize didn't happen (usually because layer isn't yet in renderer)
- (BOOL)tool:(DECanvasDrawingToolbarItem *)tool resizeLayerWithRect:(CGRect)rect translation:(CGPoint)translation;

// For anything that wants to start text editing afterwards
- (void)tool:(nullable DECanvasDrawingToolbarItem *)tool
  beginTextEditingForLayer:(DEIdentifier)layer
                  textPort:(DEIdentifier)layerTextPort;

/**
 Returns the position in the current selected parent coordinate system.

 @param point The initial position in the state's coordinate system
 @return the transformed position if there's a group selected, otherwise the initial position.
 */
- (CGPoint)transformedPointFromSelectedParent:(CGPoint)point;

- (DEVisualLayoutScenario *)selectedVisualLayoutScenario;

- (nullable id<DEMainLookup>)mainLookup;

@end

NS_ASSUME_NONNULL_END

#endif // DE_DECanvasToolRecognizer_h
