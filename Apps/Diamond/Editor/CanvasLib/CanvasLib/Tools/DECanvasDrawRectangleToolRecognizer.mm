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

#import "DECanvasDrawRectangleToolRecognizer.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DELayout.h>
#import <EditorLib/DEQPLTimedAction.h>
#import <EditorLib/DEVisualLayout.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DECanvasProperty.h>
#import <EditorUtils/DEGestureUtils.h>
#import <Model/DECommonPorts.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEValue.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DRRenderer.h>
#import <Utils/CGGeometry+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <diamond/foundation/types.h>
#import <perflogger/c_api/qpl.h>

#import "DECanvasDrawingToolbarItem.h"
#import "DECanvasLayerModel.h"

using namespace diamond::engine;

@implementation DECanvasDrawRectangleToolRecognizer {
  DECanvasDrawingToolbarItem *_tool;
  BOOL _recognizing;
  DEPatchInstance *_patch;
  DECanvasLayerModel *_canvasLayerModel;
  BOOL _aspectRatioConstrained;
  BOOL _measureNextResizeFrame;
}

- (instancetype)init
{
  [NSException raise:NSInvalidArgumentException format:@"Not designated initializer."];
  return nil;
}

- (instancetype)initWithDrawingToolbarItem:(DECanvasDrawingToolbarItem *)tool
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _tool = tool;
  _aspectRatioConstrained = NO;

  return self;
}

- (DELibraryInstance)_canvas:(id<DECanvasToolInterface>)canvas
  newPatchModelAndValuesFrom:(DELibraryInstance)placeholder
                    autoSize:(BOOL)autoSize
{
  DELibraryInstance layer = [canvas libraryPatchWithPrototype:_tool.layerPrototype];

  DECanvasLayerModel *oldLayerModel = [DECanvasLayerModel modelWithLayerPatch:placeholder.instance bindingsState:nil];
  DECanvasLayerModel *newLayerModel = [DECanvasLayerModel modelWithLayerPatch:layer.instance bindingsState:nil];

  DEIdentifier oldSizeId = oldLayerModel.sizeProperty.layerPort.identifier;
  DEIdentifier newSizeId = newLayerModel.sizeProperty.layerPort.identifier;

  DEValue *sizeValue = placeholder.values[@(oldSizeId)];
  if (autoSize) {
    // Create an auto sized dimension
    sizeValue = [DEValue valueWithDimensionVec2:DimensionVec2MakeAuto()];
  }

  DEReportMustFixIfNil(sizeValue, @"placeholder should have a size");

  NSDictionary<NSNumber *, DEValue *> *values = @{
    @(newSizeId) : sizeValue,
  };

  if (_tool.initialValuesBlock) {
    values = [values dictionaryByAddingDictionary:_tool.initialValuesBlock(newLayerModel)];
  }

  layer.values = [layer.values dictionaryByAddingDictionary:values];
  return layer;
}

- (DELibraryInstance)_canvas:(id<DECanvasToolInterface>)canvas
  newPatchModelAndValuesAtPoint:(CGPoint)point
                       autoSize:(BOOL)autosize
{
  DELibraryInstance layer = [canvas libraryPatchWithPrototype:_tool.layerPrototype];
  _patch = layer.instance;
  DECanvasLayerModel *clm = [DECanvasLayerModel modelWithLayerPatch:layer.instance bindingsState:nil];

  DEIdentifier positionId = clm.positionProperty.layerPort.identifier;
  DEIdentifier sizeId = clm.sizeProperty.layerPort.identifier;
  DEIdentifier anchorId = clm.anchorProperty.layerPort.identifier;

  point = [canvas transformedPointFromSelectedParent:point];

  CGPoint rendererPoint = point;
  DEFloatVec3 position = {rendererPoint.x, rendererPoint.y, 0};
  DimensionVec2 dimensionVec2 = DimensionVec2Make({0, 0});
  if (autosize) {
    // Create an auto sized dimension
    dimensionVec2 = DimensionVec2MakeAuto();
  }
  DEFloatVec2 anchor = {};

  NSDictionary<NSNumber *, DEValue *> *values = @{
    @(positionId) : [DEValue valueWithFloatVec3:position],
    @(sizeId) : [DEValue valueWithDimensionVec2:dimensionVec2],
    @(anchorId) : [DEValue valueWithFloatVec2:anchor],
  };

  if (_tool.initialValuesBlock) {
    values = [values dictionaryByAddingDictionary:_tool.initialValuesBlock(clm)];
  }

  layer.values = [layer.values dictionaryByAddingDictionary:values];
  return layer;
}

- (void)_canvas:(id<DECanvasToolInterface>)canvas
  insertPatchAtPoint:(CGPoint)point
            autoSize:(BOOL)autosize
            renderer:(DRRenderer *)renderer
{
  id<DEMainLookup> mainLookup = canvas.mainLookup;
  if (!mainLookup) {
    return;
  }
  DELibraryInstance layer;
  DEInsertionModel *mutation;
  DEPatchContainer *newRoot;
  // If there's a placeholder we want to do a 'replace' by using the same values and then removing the placeholder.
  if (canvas.layoutPlaceholderInstance.instance) {
    layer = [self _canvas:canvas newPatchModelAndValuesFrom:canvas.layoutPlaceholderInstance autoSize:autosize];

    auto insertionModel = canvas.currentContainerInsertionModelForCanvasTool;
    auto scenario = canvas.selectedVisualLayoutScenario;
    auto parentLayerHierarchy = [insertionModel.patch.layerHierarchy find:scenario.parent.identifier];
    mutation = [insertionModel insertLayerInstanceFromLibrary:layer
                                                    asChildOf:parentLayerHierarchy
                                                      atIndex:scenario.insertionPoint
                                                   mainLookup:mainLookup];
    newRoot = mutation.patch;
  } else {
    layer = [self _canvas:canvas newPatchModelAndValuesAtPoint:point autoSize:autosize];

    DELayer *parent = canvas.hierarchyModelToInsertLayerInto;
    if (parent) {
      mutation = [canvas.currentContainerInsertionModelForCanvasTool insertLayerInstanceFromLibrary:layer
                                                                                          asChildOf:parent
                                                                                         mainLookup:mainLookup];
    } else {
      mutation = [canvas.currentContainerInsertionModelForCanvasTool insertLayerInstanceFromLibrary:layer
                                                                                         mainLookup:mainLookup];
    }
    newRoot = mutation.patch;
  }

  _patch = layer.instance;
  DECanvasLayerModel *clm = [DECanvasLayerModel modelWithLayerPatch:layer.instance bindingsState:nil];
  _canvasLayerModel = clm;

  // Update patch
  mutation = [mutation insertionModelWithPatch:newRoot];

  // If group layer, expand by default
  if ([layer.instance canContainChildLayers:mainLookup]) {
    DEPatchEditorData * (^updateEditorDataBlock)(DEPatchEditorData *) =
      ^DEPatchEditorData *(DEPatchEditorData *editorData) {
        NSSet *expandedLayerGroups = [NSSet setWithObject:@(layer.instance.identifier)];
        return [editorData withExpandedLayerGroups:expandedLayerGroups];
      };
    mutation = [mutation modelByUpdatingEditorDataWithBlock:updateEditorDataBlock];
  }

  [canvas tool:_tool insertInsertionModel:mutation priorityRenderer:renderer];
  [canvas setToolInteractingLayer:layer.instance.identifier];
}

- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseDraggedAtPoint:(CGPoint)point
              inState:(DEIdentifier)ident
          translation:(CGPoint)translation
             renderer:(DRRenderer *)renderer
{
  if (!_recognizing) {
    if (!_tool.supportsAutoSize ||
        (_tool.supportsAutoSize && CGPointMagnitude(translation) > allowedMovementForValidGesture())) {
      _recognizing = YES;
      _measureNextResizeFrame = YES;

      int32_t actionID = (canvas.layoutPlaceholderInstance.instance ? QPLOrigamiStudioModule.DRAW_LAYER_WITH_LAYOUT
                                                                    : QPLOrigamiStudioModule.DRAW_LAYER_NON_LAYOUT);
      DEQPLTimedAction *timedAction = [[DEQPLTimedAction alloc] initWithActionID:actionID];
      [renderer trackAction:timedAction];

      [canvas tool:_tool didBeginRecognizing:self atPoint:point inState:ident renderer:renderer];
      [self _canvas:canvas insertPatchAtPoint:point autoSize:NO renderer:renderer];
    }
  } else {
    DRTimedAction *timedAction;
    if (_measureNextResizeFrame) {
      QPLTimestamp startTime = QPLGetTimestamp();
      if ([canvas toolCanBeginResizing:_tool]) {
        _measureNextResizeFrame = NO;
        timedAction = [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.DRAW_LAYER_FIRST_RESIZE_FRAME
                                                       startTime:startTime];
      }
    }

    // Compute the rect in the view based on the current position.
    CGRect viewRect = {{point.x - translation.x, point.y - translation.y}, (CGSize) {translation.x, translation.y}};

    // When shift is down, snap to have the same height and width.
    if ([self _isShiftKeyDown]) {
      // We want to use the longest dimension in absolute value.
      CGFloat length = MAX(ABS(viewRect.size.width), ABS(viewRect.size.height));
      // Update dimensions to use new length, keeping direction that it had.
      viewRect.size = {
        .width = viewRect.size.width >= 0 ? length : -length,
        .height = viewRect.size.height >= 0 ? length : -length,
      };
    }

    DEInsertionModel *mutation = canvas.currentContainerInsertionModelForCanvasTool;
    DEPatchInstance *const drawnLayerPatchInstance =
      [mutation.patch findPatchWithIdentifier:_canvasLayerModel.identifier];
    DEReportWarningIfNil(drawnLayerPatchInstance, @"Patch with id:%llu not found", _canvasLayerModel.identifier);
    // Make aspect ratio constraining in the model layer match
    // the state of the shift key at this frame, if the shift key
    // state has changed
    if ([drawnLayerPatchInstance supportsAspectRatioConstraining] &&
        [self _isShiftKeyDown] != _aspectRatioConstrained) {
      _aspectRatioConstrained = [self _isShiftKeyDown];
      DEPortModel *sizePort = [drawnLayerPatchInstance findInputPortWithTag:DELayerPortTag::Size];
      sizePort =
        [sizePort modelByApplyingEditorData:[sizePort.editorData withAspectRatioConstrained:_aspectRatioConstrained]];
      // Update port
      DEPatchContainer *newMutationPatch =
        [mutation.patch modelByReplacingPatch:drawnLayerPatchInstance
                                    withPatch:[drawnLayerPatchInstance modelByUpdatingPort:sizePort]];
      mutation = [mutation insertionModelWithPatch:newMutationPatch];
      [canvas tool:_tool insertInsertionModel:mutation priorityRenderer:renderer];
    }

    // Convert to screen rect and standardize to avoid creating with negative sizes.
    CGRect screenRect = [renderer.outputView convertRect:viewRect toView:nil];
    screenRect = CGRectStandardize(screenRect);

    BOOL resized = [canvas tool:_tool resizeLayerWithRect:screenRect translation:translation];

    if (timedAction) {
      [timedAction transitionToStateIfAppropriate:DRTimedActionStateSentToEngine];
      [renderer trackAction:timedAction];
    }
    if (resized) {
      [[DRDisplayLink sharedDisplayLink] stepImmediately:renderer];
    }
  }
}

- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseUpAtPoint:(CGPoint)point
         inState:(DEIdentifier)ident
        renderer:(DRRenderer *)renderer
{
  BOOL needToSendDidEndRecognizing = NO;
  if (!_recognizing) {
    // If we didn't move enough to recognize the tool, but it supports auto sizing,
    // we can consider this a click for insertion.
    if (_tool.supportsAutoSize) {
      [canvas tool:_tool didBeginRecognizing:self atPoint:point inState:ident renderer:renderer];
      [self _canvas:canvas insertPatchAtPoint:point autoSize:YES renderer:renderer];
      needToSendDidEndRecognizing = YES;
    } else if (canvas.layoutPlaceholderInstance.instance != nil) {
      [canvas tool:_tool didBeginRecognizing:self atPoint:point inState:ident renderer:renderer];
      [self _canvas:canvas insertPatchAtPoint:point autoSize:NO renderer:renderer];
      needToSendDidEndRecognizing = YES;
    }
  } else {
    // Tell canvas that we are done.
    needToSendDidEndRecognizing = YES;
  }

  // If the layer has a text property, then we will want to start editing the layer after we
  // are done drawing it, so store the identifiers if we need them.
  DEIdentifier textEditingLayerIdentifier = DEIdentifierInvalid;
  DEIdentifier textPortIdentifier = DEIdentifierInvalid;
  if (_canvasLayerModel.textProperty) {
    // Note that _canvasLayerModel isn't set until we call _canvas:insertPatchAtPoint:...
    textEditingLayerIdentifier = _canvasLayerModel.identifier;
    textPortIdentifier = _canvasLayerModel.textProperty.layerPort.identifier;
  }

  if (needToSendDidEndRecognizing) {
    [canvas tool:_tool didEndRecognizing:self];
  }
  /** --------------------------------------------------------------------------------------------
   DO NOT REFERENCE SELF AFTER THIS POINT AS tool:didEndRecognizing: FREED US!!!

   >:(

   --------------------------------------------------------------------------------------------- */

  // If identifiers set for text editing, then tell canvas to begin editing text.
  if ((textEditingLayerIdentifier != DEIdentifierInvalid) && (textPortIdentifier != DEIdentifierInvalid)) {
    // NOTE: tool argument is unused by receiver and we cannot reference self to get _tool,
    // so just pass nil for now and everything still works as expected.
    [canvas tool:nil beginTextEditingForLayer:textEditingLayerIdentifier textPort:textPortIdentifier];
  }
}

- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseCancelledAtPoint:(CGPoint)point
                inState:(DEIdentifier)ident
               renderer:(DRRenderer *)renderer
{
  _recognizing = NO;
  _measureNextResizeFrame = NO;

  DEPatchContainer *modelWithRemovedLayer = [canvas.currentContainerInsertionModelForCanvasTool.patch
    modelByDeletingPatchesWithIdentifiers:@[ @(_canvasLayerModel.identifier) ]];
  [canvas tool:_tool
    insertInsertionModel:[canvas.currentContainerInsertionModelForCanvasTool
                           insertionModelWithPatch:modelWithRemovedLayer]
        priorityRenderer:renderer];
  [canvas tool:_tool didEndRecognizing:self];
}

- (void)canvas:(id<DECanvasToolInterface>)canvas
  mouseDownAtPoint:(CGPoint)point
           inState:(DEIdentifier)ident
          renderer:(DRRenderer *)renderer
{
}

- (BOOL)_isShiftKeyDown
{
  return NSApp.currentEvent.shiftIsDown;
}

@end
