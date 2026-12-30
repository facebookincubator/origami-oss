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

#import "DELayerEditorSurfaceController.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSArray+DESelection.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEAnalyticsSources.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEInsertionControllerInterface.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEModelController+LayerMeasurement.h>
#import <EditorLib/DEPastePatchInfo.h>
#import <EditorLib/DEPatchEditorView.h>
#import <EditorLib/DEQPLTimedAction.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEScrubbing.h>
#import <Log/DLog.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPorts.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortModel.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <DiamondPreferences/DEPreferences.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRRenderer.h>
#import <RendererBase/DRImage.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/NSArray+DAdditions.h>
#import <ViewUtils/DEResolutionAccessoryView.h>
#import <diamond/foundation/types.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DECanvasController.h"
#import "DECanvasLayerModel.h"
#import "DECanvasProperty.h"
#import "DEEditor+Mutations.h"
#import "DEInsertionModel+LayerArrangementMutations.h"
#import "DEInsertionModel+LayerGroupingMutations.h"
#import "DEInsertionModel+LayerToggleMutations.h"
#import "DEInsertionModel+LayoutMutations.h"
#import "DEInsertionModel+Mutations.h"
#import "DELayerScrubbingDelegateProtocol.h"
#import "DEPatchLibrary.h"
#import "DEPatchPublishPortMenu.h"
#import "DEPortValuesManager.h"
#import "NSViewController+DEAnalytics.h"
#import "NSViewController+Sheets.h"

using namespace diamond;

@interface DELayerEditorSurfaceController ()
@end

@implementation DELayerEditorSurfaceController {
  NSArray<NSNumber *> *_selectedLayerModelsBasedOnSelectedPatches;
  NSArray<DECanvasLayerModel *> *_selectedLayerModels;
  NSTimer *_fireEndScrubbingTimer;
}

- (void)dealloc
{
  [_fireEndScrubbingTimer invalidate];
  _fireEndScrubbingTimer = nil;
}

- (NSArray<DECanvasLayerModel *> *)selectedLayerModelsForKeyEvents
{
  // To avoid recomputing this on repeated calls when the focus hasn't changed, we'll just also store the
  // array of patch identifiers that we used to compute it and check if that has changed. We cannot reliably
  // get a proper focus invalidation in here as this is a super class and would be prone to breakage.
  if (_selectedLayerModels == nil || _selectedLayerModelsBasedOnSelectedPatches != self.focus.selectedPatches) {
    _selectedLayerModelsBasedOnSelectedPatches = self.focus.selectedPatches;
    NSArray<DEPatchInstance *> *patches =
      [self.currentContainer findPatchesWithIdentifiers:_selectedLayerModelsBasedOnSelectedPatches];
    _selectedLayerModels = [patches map:^id(DEPatchInstance *patch) {
      return [DECanvasLayerModel modelWithLayerPatch:patch bindingsState:nil];
    }];
  }
  return _selectedLayerModels;
}

- (BOOL)_canCreateLayerMask:(DEPatchInstance *)layer
{
  DEIdentifier layerAboveLayer =
    findLayerOffsetFromLayer(self.currentContainer.layerHierarchy, layer.identifier, +1, nil).identifier;
  return self.currentSelectionType == DEPatchSelectionLayerPatches && self.focus.selectedPatches.count == 1 &&
    layerAboveLayer != DEIdentifierInvalid;
}

- (BOOL)_canAddToLayerMask:(DEPatchInstance *)layer
{
  DELayer *layerBelowLayer = findLayerOffsetFromLayer(self.currentContainer.layerHierarchy, layer.identifier, -1, nil);
  return !(!layerBelowLayer || layerBelowLayer.maskedLayers.count == 0);
}

#pragma mark - Duplication

- (void)duplicateSelection
{
  // Determine if we want to use our custom behavior for duplicating artboards by determining if an artboard
  // is selected.
  BOOL useCustomBehavior = NO;
  if (self.focus.responder == DEEditorResponderLayers) {
    if (self.focus.target == DEEditorFocusTargetCanvasState && self.canvasState != nil) {
      useCustomBehavior = YES; // Artboard selected in canvas, yup!
    } else if (self.focus.target == DEEditorFocusTargetPatch && self.focus.selectedPatches.count == 1) {
      DEIdentifier selectedPatch = self.focus.selectedPatch;
      DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:selectedPatch];
      DEReportMustFixIfNil(patchInstance,
                           @"Unable to find selected patch in currentContainer to determine if artboard.");
      if (patchInstance.isArtboard) {
        useCustomBehavior = YES; // Artboard selected in layer list, yup!
      }
    }
  }

  if (!useCustomBehavior) {
    // Default back to super implementation
    [super duplicateSelection];
    return;
  }

  if (self.canvasState != nil) {
    [self _duplicateSelectionAsArtboard];
    return;
  }
}

- (void)_duplicateSelectionAsArtboard
{
  // This already handles duplicating the artboard and all subpatches.
  [super duplicateSelection];
}

#pragma mark - Menu Items

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item
{
  SEL action = item.action;
  NSMenuItem *menuItem = [(id<NSObject>)item respondsToSelector:@selector(setState:)] ? (NSMenuItem *)item : nil;

  const BOOL layersOrComponentsSelected = self.currentSelectionType == DEPatchSelectionLayerPatches ||
    self.currentSelectionType == DEPatchSelectionComponents;
  DEEditorFocus *const focus = self.focus;

  // Patch Info
  if (action == @selector(showPatchInfo:)) {
    return layersOrComponentsSelected && focus.selectedPatch != DEIdentifierInvalid;
  }
  // Hierarchy Manipulation
  else if (action == @selector(bringForward:) || action == @selector(bringToFront:) ||
           action == @selector(sendToBack:) || action == @selector(sendBackward:)) {
    return [self canArrangePatchLayerHierarchy];
  }
  // Grouping
  else if (action == @selector(createLayerGroupFitSelection:) || action == @selector(createLayerGroupFitContainer:) ||
           action == @selector(createLayerGroupWithLayout:)) {
    DEPatchContainer *container = self.currentContainer;
    return container && [focus selectionCanGroupLayersInCurrentContainer:container];
  } else if (action == @selector(ungroupLayers:)) {
    return [self canUngroupLayers];
  }
  // Masking
  else if (action == @selector(createLayerMask:)) {
    // Allow creating a layer mask if selection is a single layer.
    BOOL isAlreadyMask = [self layerIsMask:focus.selectedPatch];
    DEPatchInstance *layer = [self.currentContainer findPatchWithIdentifier:focus.selectedPatch];
    BOOL canCreateLayerMask = [self _canCreateLayerMask:layer];
    if (canCreateLayerMask || isAlreadyMask) {
      [menuItem setState:isAlreadyMask];

      return !isAlreadyMask;
    } else {
      [menuItem setState:NSControlStateValueOff];
      return NO;
    }
  } else if (action == @selector(addToLayerMask:)) {
    BOOL isMasked = [self layerIsMasked:focus.selectedPatch];
    [menuItem setState:isMasked];
    DEPatchInstance *layer = [self.currentContainer findPatchWithIdentifier:focus.selectedPatch];

    return isMasked || [self _canAddToLayerMask:layer];
  }
  // Layer Mutations
  else if (action == @selector(toggleLayerEnabled:)) {
    if ([self toggleLayerExpectedResult]) {
      menuItem.title = NSLocalizedString(@"Show Layers", @"Title of menu item to enable layers.");
    } else {
      menuItem.title = NSLocalizedString(@"Hide Layers", @"Title of menu item to disable layers.");
    }
    return [self canToggleLayerEnabled];
  }

  return [super validateUserInterfaceItem:item];
}

#pragma mark - Patch Info

- (void)showPatchInfo:(id)sender
{
  [self.editorInterface showPatchInfo];
}

#pragma mark - Hierarchy Manipulation

- (BOOL)canArrangePatchLayerHierarchy
{
  DEPatchSelectionType selectionType = self.currentSelectionType;
  return (selectionType == DEPatchSelectionLayerPatches || selectionType == DEPatchSelectionMixed);
}

- (void)bringToFront:(id)sender
{
  DEInsertionModel *originalModel = [self.editorInterface currentContainerInsertionModel];
  DEInsertionModel *updatedModel = [originalModel arrangeLayers:self.focus.selectedPatches
                                                      operation:DELayerArrangeOperationBringToFront];
  if (updatedModel != originalModel) {
    [self.editor insertInsertionModel:updatedModel];
  }
}

- (void)bringForward:(id)sender
{
  DEInsertionModel *originalModel = [self.editorInterface currentContainerInsertionModel];
  DEInsertionModel *updatedModel = [originalModel arrangeLayers:self.focus.selectedPatches
                                                      operation:DELayerArrangeOperationBringForwards];
  if (updatedModel != originalModel) {
    [self.editor insertInsertionModel:updatedModel];
  }
}

- (void)sendBackward:(id)sender
{
  DEInsertionModel *originalModel = [self.editorInterface currentContainerInsertionModel];
  DEInsertionModel *updatedModel = [originalModel arrangeLayers:self.focus.selectedPatches
                                                      operation:DELayerArrangeOperationSendBackwards];
  if (updatedModel != originalModel) {
    [self.editor insertInsertionModel:updatedModel];
  }
}

- (void)sendToBack:(id)sender
{
  DEInsertionModel *originalModel = [self.editorInterface currentContainerInsertionModel];
  DEInsertionModel *updatedModel = [originalModel arrangeLayers:self.focus.selectedPatches
                                                      operation:DELayerArrangeOperationSendToBack];
  if (updatedModel != originalModel) {
    [self.editor insertInsertionModel:updatedModel];
  }
}

#pragma mark - Layer Grouping

- (IBAction)createLayerGroupFitContainer:(id)sender
{
  [self _createGroupFitToContainer:YES enableLayout:NO priorityRenderer:nil];
}

- (IBAction)createLayerGroupFitSelection:(id)sender
{
  [self _createGroupFitToContainer:NO enableLayout:NO priorityRenderer:nil];
}

- (IBAction)createLayerGroupWithLayout:(id)sender
{
  [self _createGroupFitToContainer:NO enableLayout:YES priorityRenderer:nil];
}

- (void)_createGroupFitToContainer:(BOOL)fitToContainer
                      enableLayout:(BOOL)enableLayout
                  priorityRenderer:(nullable DRRenderer *)renderer
{
  DEPatchContainer *container = self.currentContainer;
  DEPortBindingsState *bindingsState = self.bindingsState;
  NSArray<NSNumber *> *selectedPatches = self.focus.selectedPatches;
  DEModelController *modelController = self.modelController;
  if (!container || !bindingsState || selectedPatches.count == 0 || !modelController) {
    return;
  }
  DERendererInspector *rendererInspector = [modelController rendererInspector:self.editorInterface.rendererInspector
                                                              measuringLayers:selectedPatches
                                                                  inContainer:container];
  if (!rendererInspector) {
    return;
  }

  // If there is a renderer to track then we use a timedAction to measure latency until it gets to the renderer. Otherwise,
  // we just mark it as complete on the next runloop (which is after the layer list or inspector reflow)
  int32_t perfMarker = QPLOrigamiStudioModule.GROUP_LAYERS;
  DEQPLTimedAction *timedAction;
  if (renderer) {
    timedAction = [[DEQPLTimedAction alloc] initWithActionID:perfMarker];
  } else {
    QPLMarkerStart(perfMarker, kQPLDefaultInstanceKey);
  }

  DEInsertionModel *result = nil;
  result = [self.editorInterface.currentContainerInsertionModel groupLayers:selectedPatches
                                                                     device:self.device
                                                               patchLibrary:self.patchLibrary
                                                            graphPortValues:self.portValuesManager.portValues
                                                              bindingsState:bindingsState
                                                          rendererInspector:rendererInspector
                                                             fitToContainer:fitToContainer
                                                          skipRepositioning:NO
                                                               enableLayout:enableLayout
                                                                 mainLookup:self.modelController.mainLookup];

  if (result) {
    [renderer trackAction:timedAction];

    [self trackGroupingOfLayers:selectedPatches inPatchContainer:container];
    [self.editor insertInsertionModel:result priorityRenderer:renderer];

    if (!renderer) {
      [DRunLoopObserver performOnNextRunloop:^{
        QPLMarkerEnd(perfMarker, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);
      }];
    }
  } else {
    if (renderer) {
      [timedAction cancel];
    } else {
      QPLMarkerEnd(perfMarker, kQPLDefaultInstanceKey, PerfLoggerActions.CANCEL);
    }
  }
}

- (BOOL)canUngroupLayers
{
  DEPatchContainer *container = self.currentContainer;
  return container && [self.focus selectionCanUngroupLayersInCurrentContainer:container];
}

- (IBAction)ungroupLayers:(id)sender
{
  DEPatchContainer *container = self.currentContainer;
  NSArray<NSNumber *> *selectedPatches = self.focus.selectedPatches;
  if (!container || selectedPatches.count == 0) {
    return;
  }

  [self trackUngroupingOfPatches:selectedPatches inPatchContainer:container];
  DEInsertionModel *result = [self.editorInterface.currentContainerInsertionModel
    modelByUngroupingLayers:selectedPatches
                    inPatch:container
          rendererInspector:[self.modelController rendererInspector:self.editorInterface.rendererInspector
                                                    measuringLayers:selectedPatches
                                                        inContainer:container]
          bindingDataSource:self.modelController.bindingDataSource
          portValuesManager:self.modelController.portValuesManager
                 mainLookup:self.modelController.mainLookup];

  [self.editor insertInsertionModel:result];
}

#pragma mark - Patch graph searching

- (IBAction)findPatches:(id)sender
{
  DEPatchInstance *const layerPatchInstance = [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatch];

  if (layerPatchInstance) {
    if ([self contextMenuHasAssociatedPatchesWithLayer:layerPatchInstance]) {
      [self contextMenuOpenPatchGraphSearchWithLayer:layerPatchInstance];
    } else {
      [self contextMenuOpenPatchGraphSearchWithLayer:nil];
    }
  } else {
    // Nothing is focused, open the patch editor view and the search bar
    [self contextMenuOpenPatchGraphSearchWithLayer:nil];
  }
}

#pragma mark - Masking

- (BOOL)canToggleLayerEnabled
{
  NSArray<NSNumber *> *selectedPatches = self.focus.selectedPatches;
  return selectedPatches.count > 0 && [self.editor.currentContainer canToggleEnabledInLayers:selectedPatches];
}

- (BOOL)toggleLayerExpectedResult
{
  NSArray<NSNumber *> *selectedPatches = self.focus.selectedPatches;
  return selectedPatches.count > 0 &&
    [self.editor.currentContainer expectedResultForTogglingEnabledInLayers:selectedPatches
                                                           portValueReader:self.portValuesManager];
}

- (void)toggleLayerEnabled:(id)sender
{
  DEInsertionModel *result =
    [self.editorInterface.currentContainerInsertionModel toggleLayersEnabled:self.focus.selectedPatches
                                                             portValueReader:self.portValuesManager];
  [self.editor insertInsertionModel:result];
}

- (BOOL)layerIsMask:(DEIdentifier)layerId
{
  return [self.currentContainer.layerHierarchy isLayerMask:layerId];
}

- (BOOL)layerIsMasked:(DEIdentifier)layerId
{
  return [self.editor.currentContainer.layerHierarchy isLayerMasked:layerId];
}

- (void)createLayerMask:(id)sender
{
  BOOL isMask = [self layerIsMask:self.focus.selectedPatch];
  DEInsertionModel *im;
  if (isMask) {
    im = [self.editorInterface.currentContainerInsertionModel unsetAsMaskWithLayerId:self.focus.selectedPatch];
  } else {
    im = [self.editorInterface.currentContainerInsertionModel createLayerMaskWithLayerId:self.focus.selectedPatch];
    DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatch];
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.LayerUsedAsMask
                                             userInfo:patchInstance.analyticsInfo];
    [[DEFalcoAnalytics sharedAnalytics] logLayerUsedAsMask:patchInstance.analyticsPatchInstancePrototype
                                                      name:patchInstance.analyticsPatchInstanceName
                                                      type:patchInstance.analyticsPatchInstanceType
                                         unlinkedPrototype:patchInstance.analyticsPatchInstanceUnlinkedPrototype];
  }
  if (im) {
    [self.editor insertInsertionModel:im];
  } else {
    DEReportMustFix(@"Cannot create layer mask with selection: %@", self.focus.selectedPatches);
  }
}

- (void)addToLayerMask:(id)sender
{
  BOOL isMasked = [self layerIsMasked:self.focus.selectedPatch];
  DEInsertionModel *im;
  if (isMasked) {
    im = [self.editorInterface.currentContainerInsertionModel removeFromMaskedLayers:self.focus.selectedPatch];
  } else {
    im = [self.editorInterface.currentContainerInsertionModel addToAdjacentMaskWithLayerId:self.focus.selectedPatch];
    DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatch];
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.LayerAddedToMask
                                             userInfo:patchInstance.analyticsInfo];
    [[DEFalcoAnalytics sharedAnalytics] logLayerAddedToMask:patchInstance.analyticsPatchInstancePrototype
                                                       name:patchInstance.analyticsPatchInstanceName
                                                       type:patchInstance.analyticsPatchInstanceType
                                          unlinkedPrototype:patchInstance.analyticsPatchInstanceUnlinkedPrototype];
  }
  if (im) {
    [self.editor insertInsertionModel:im];
  } else {
    DEReportMustFix(@"Cannot add to layer mask with selection: %@", self.focus.selectedPatches);
  }
}

#pragma mark - DEEditorConnectionTarget

- (DEConnectionDragTargetResult)connectionManager:(DEEditorConnectionManager *)manager
                draggingTargetForLocationInWindow:(CGPoint)locationInWindow
                                 lastTargetResult:(nullable DEConnectionDraggingTarget *)lastTargetResult
{
  // Subclasses need to implement this.
  return {nil};
}

- (void)connectionManager:(DEEditorConnectionManager *)manager
  didCompleteConnectionDragGestureWithTarget:(DEConnectionDraggingTarget *)target
{
  DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:target.patch];
  DEReportMustFixIfNil(patchInstance, @"Patch with id:%llu not found", target.patch);
  DEPortBindingsState *bindingsState = self.bindingsState;
  NSMenu *menu = patchInstance && bindingsState
    ? [DEPatchPublishPortMenu portPublishingMenuForPatch:patchInstance
                                                  target:self
                                                  action:@selector(_handleConnectionDragSelectedPort:)
                                       filterPortsByType:manager.currentConnectionDraggingOriginType
                                           bindingsState:bindingsState]
    : nil;

  if (!menu) {
    // Invalid - maybe we filtered all the ports and no-op'd
    [self.editorInterface.connectionManager resolveConnectionDropWithTarget:nil];
    NSBeep();
    return;
  }

  // If this returns NO then the menu was closed without a selection
  if (![menu popUpMenuPositioningItem:nil atLocation:[NSEvent mouseLocation] inView:nil]) {
    [self.editorInterface.connectionManager resolveConnectionDropWithTarget:nil];
  }
}

- (void)_handleConnectionDragSelectedPort:(NSMenuItem *)menuItem
{
  DEConnectionDraggingTarget *current = self.editorInterface.connectionManager.currentConnectionDraggingTarget;
  DEPatchPublishPortMenuPortComponentPair *portComponentPair = menuItem.representedObject;
  current = [DEConnectionDraggingTarget targetWithResponder:current.responder
                                                      ports:@[ @(portComponentPair.portID) ]
                                                      patch:current.patch
                                                  component:portComponentPair.component];
  // Resolve our updated target
  [self.editorInterface.connectionManager resolveConnectionDropWithTarget:current];
}

- (BOOL)connectionManagerCanBegin:(DEEditorConnectionManager *)manager
{
  return [self.editorInterface canEditCurrentContainer];
}

// no-op
- (void)connectionManagerEndedConnectionDragging:(DEEditorConnectionManager *)manager
{
}

- (void)connectionManagerEndedDraggingWithoutTarget:(DEEditorConnectionManager *)manager
{
}

#pragma mark - Key Events

// This function returns delta change and corresponding component of the size
static std::pair<CGFloat, NSInteger> sizeComponentFromChangeAndDirection(DEFloatVec2 change, ScrubDirection direction)
{
  CGFloat value = 0;
  NSInteger component = -1;

  // [width, height]
  // up, down affect height
  // left, right affect width
  switch (direction) {
    case diamond::ScrubDirection::Down:
    case diamond::ScrubDirection::Up:
      value = change.y;
      component = 1;
      break;

    case diamond::ScrubDirection::Left:
    case diamond::ScrubDirection::Right:
      value = change.x;
      component = 0;
      break;

    case diamond::ScrubDirection::None:
      DECReportMustFix(@"Unexpected direction None");
      return {};
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(ScrubDirection, direction);
      break;
  }
  return {value, component};
}

- (void)keyDown:(NSEvent *)event
{
  ScrubCommand command = scrubCommandForEvent(event);

  // Is this scrub event valid?
  if (command.direction == ScrubDirection::None) {
    // Send up the responder chain
    [super keyDown:event];
    return;
  }

  // Handle the scrub event
  const auto change = scrubPoint((DEFloatVec2) {}, command.size, command.direction, nil);

  switch (command.property) {
    case ScrubProperty::Position: {
      [self _movePatchByAmount:(CGSize) {change.x, -change.y}];
      break;
    }
    case ScrubProperty::Size: {
      [self _resizePatchWithChange:sizeComponentFromChangeAndDirection(change, command.direction)];
      break;
    }
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(ScrubProperty, command.property);
      break;
  }
  [self _notifyDidScrubDelegate];
}

- (void)_notifyDidScrubDelegate
{
  [self.scrubbingDelegate layerEditorSurfaceControllerDidScrub:self];

  // we can not use keyUp: event to notify subscribers that scrubbing is over:
  // when command key and arrows are down, lifting arrow key doesn't fire keyUp: event
  // we also don't want to flash layer drag handles, so let's allow to rapidly press
  // arrows without showing and hiding the handles avoiding strobbing
  [_fireEndScrubbingTimer invalidate];
  _fireEndScrubbingTimer = [NSTimer scheduledTimerWithTimeInterval:0.33
                                                            target:self
                                                          selector:@selector(fireEndScrubbing:)
                                                          userInfo:nil
                                                           repeats:NO];
}

- (void)fireEndScrubbing:(id)sender
{
  [_fireEndScrubbingTimer invalidate];
  _fireEndScrubbingTimer = nil;

  [self.scrubbingDelegate layerEditorSurfaceControllerDidFinishScrubbing:self];
}

- (void)_movePatchByAmount:(CGSize)amount
{
  for (DECanvasLayerModel *model in self.selectedLayerModelsForKeyEvents) {
    DECanvasProperty *property = model.positionProperty;
    if (property) {
      DEValue *currentValue = [self valueForCanvasProperty:property];
      DEValue *newValue = nil;
      switch (property.axis) {
        case DECanvasAxisAuto: {
          // Set both X and Y
          const DEFloatVec3 currentPosition = currentValue.floatVec3Value;
          const DEFloatVec3 newPosition = {
            currentPosition.x + amount.width,
            currentPosition.y + amount.height,
            currentPosition.z,
          };
          newValue = [DEValue valueWithFloatVec3:newPosition];
          break;
        }

        case DECanvasAxisHorizontal: {
          // Set only X
          if (!math::FloatIsZero(amount.width)) {
            const DEFloat currentX = currentValue.floatValue;
            const DEFloat newX = currentX + amount.width;
            newValue = [DEValue valueWithFloat:newX];
          }
          break;
        }

        case DECanvasAxisVertical: {
          // Set only Y
          if (!math::FloatIsZero(amount.height)) {
            const DEFloat currentY = currentValue.floatValue;
            const DEFloat newY = currentY + amount.height;
            newValue = [DEValue valueWithFloat:newY];
          }
          break;
        }

        case DECanvasAxisDepth:
        case DECanvasAxisW:
        default:
          DEReportMustFix(@"Unable to set position of canvas layer property with axis: %lu.",
                          (unsigned long)property.axis);
          break;
      }
      if (newValue) {
        [self setValue:newValue forCanvasProperty:property];
      }
    }
  }
}

/**
 Command+u/d/l/r keys changes the size of a layer. The direction of the change is a function of layer anchor point.
 i.e. command+r increases the width if the anchor point is top-left, but command+l increases the width if the anchor
 is top-right.
 */
static DEValue *_resizeWithChange(DEValue *const initial,
                                  const CGSize computed,
                                  const DEFloatVec2 anchorPoint,
                                  std::pair<CGFloat, NSInteger> change)
{
  diamond::engine::Dimension resultingChange;
  const NSInteger changedComponent = change.second;
  const CGFloat changeAmount = change.first;
  if (changedComponent == 0) {
    resultingChange = diamond::engine::DimensionMake(computed.width + changeAmount * (anchorPoint.x <= 0.5 ? 1 : -1));
  } else if (changedComponent == 1) {
    resultingChange = diamond::engine::DimensionMake(computed.height + changeAmount * (anchorPoint.y <= 0.5 ? -1 : 1));
  } else {
    DECReportMustFix(@"Unexpected component");
    return nil;
  }

  return [DEValue valueWithDimension:resultingChange];
}

- (void)_resizePatchWithChange:(std::pair<CGFloat, NSInteger>)change
{
  const auto portValues = [NSMutableDictionary<NSNumber *, DEValue *> new];
  for (DECanvasLayerModel *model in self.selectedLayerModelsForKeyEvents) {
    DECanvasProperty *sizeProperty = model.sizeProperty;
    DECanvasProperty *anchorProperty = model.anchorProperty;
    if (sizeProperty && anchorProperty) {
      DEFloatVec2 anchor = [self valueForCanvasProperty:anchorProperty].floatVec2Value;
      CGSize size = [self computedSizeOfLayerID:model.identifier inState:self.canvasState.stateID];
      const auto initialValue = [self valueForCanvasProperty:sizeProperty];
      if (const auto newSize = _resizeWithChange(initialValue, size, anchor, change)) {
        portValues[@(sizeProperty.layerPort.identifier)] = newSize;
      }
    }
  }
  [self.editorInterface.editor setSizeValues:portValues component:change.second];
}

#pragma mark - Value Helpers

- (CGSize)computedSizeOfLayerID:(const DEIdentifier)layerID inState:(const DEIdentifier)stateID
{
  DEReportMustFix(@"Must be overridden by subclasses");
  return CGSizeZero;
}

- (DEValue *)valueForCanvasProperty:(DECanvasProperty *)property
{
  DEValue *value = [self.editorInterface valueForPort:property.layerPort ofPatch:property.bindingModel.layerPatch];
  return [property valueForPropertyFromValue:value];
}

- (void)setValue:(DEValue *)value forCanvasProperty:(DECanvasProperty *)property
{
  [self setValue:value forCanvasProperty:property range:DEMaxRange];
}

- (void)setValue:(DEValue *)value forCanvasProperty:(DECanvasProperty *)property range:(NSRange)range
{
  DEValue *toSet = [property valueForPropertyFromValue:value];
  [self.editorInterface setValue:toSet forPort:property.layerPort.identifier onRange:range];
}

#pragma mark - DELayerContextMenuDelegate

- (void)contextMenuExportAsImage:(DEPatchInstance *)patch deviceScreenScale:(CGFloat)deviceScreenScale
{
  const DEIdentifier layer = patch.identifier;

  NSSavePanel *savePanel = [NSSavePanel savePanel];
  savePanel.canCreateDirectories = YES;
  savePanel.allowedFileTypes = @[ @"png" ];
  savePanel.allowsOtherFileTypes = NO;
  savePanel.extensionHidden = YES;
  savePanel.nameFieldStringValue = NSLocalizedString(@"Export Layer", nil);

  __block CGFloat scale = deviceScreenScale;
  DEResolutionAccessoryView *resolutionDropdown = [[DEResolutionAccessoryView alloc]
    initWithChangeBlock:^(CGFloat resolution, NSUInteger index) {
      scale = resolution;
    }
      deviceScreenScale:deviceScreenScale];

  [savePanel setAccessoryView:resolutionDropdown];

  [savePanel setNameFieldStringValue:[NSString stringWithFormat:@"%@.png", patch.name]];

  // temporary while beginWithCompletionHandler is fixed for Big Sur
  [savePanel beginSheetModalForWindow:savePanel.parentWindow
                    completionHandler:^(NSInteger result) {
                      if (result == NSModalResponseOK) {
                        DRImage *image = [self.editorInterface imageFromLayer:layer
                                                                        scale:scale
                                                                canvasStateID:DEIdentifierInvalid];
                        [image saveToURL:savePanel.URL error:nil];
                      }
                    }];
}

- (void)contextMenuNavigateToPatch:(DEPatchInstance *)patch
{
  [self.editor popCurrentContainerToIdentifier:patch.identifier];
}

- (BOOL)contextMenuCanRasterize:(DEPatchInstance *)patch
{
  return [self.editorInterface canConvertLayerToImage:patch];
}

- (void)contextMenuRasterize:(DEPatchInstance *)patch
{
  [self.editorInterface convertLayerToImage:patch];
}

- (void)contextMenuUnrasterize:(DEPatchInstance *)patch
{
  [self.editorInterface revertRasterizedImageToLayers:patch];
}

- (void)contextMenuGroupLayer:(DEPatchInstance *)layer
               fitToContainer:(BOOL)fitToContainer
                 enableLayout:(BOOL)enableLayout
             priorityRenderer:(nullable DRRenderer *)renderer
{
  [self _createGroupFitToContainer:fitToContainer enableLayout:enableLayout priorityRenderer:renderer];
}

- (void)contextMenuUngroupLayer:(DEPatchInstance *)layer
{
  [self ungroupLayers:self];
}

- (BOOL)contextMenuUngroupAvailableForLayer:(DEPatchInstance *)layer
{
  return [self canUngroupLayers];
}

- (void)contextMenuEditMainComponentInstance:(DEPatchInstance *)layer
{
  [self.editorInterface editMainComponentInstanceAndCenterInCanvas:layer];
}

- (void)contextMenuInspectComponentInstance:(DEPatchInstance *)layer
{
  [self.editorInterface inspectComponentInstanceAndCenterInCanvas:layer];
}

- (void)contextMenuNewComponentInstance:(DEPatchInstance *)layer
{
  [self.editorInterface createComponent:nil];
}

- (void)contextMenuDetachComponentInstance:(DEPatchInstance *)layer
{
  [self.editorInterface detachComponent:nil];
}

- (BOOL)contextMenuCanAddComponentInstanceToLibrary:(DEPatchInstance *)layer
{
  return [self.editorInterface canAddComponentToLibrary:layer.prototype];
}

- (nullable NSString *)contextMenuTitleForAddComponentInstanceToLibrary:(DEPatchInstance *)layer
{
  return [self.editorInterface titleForAddComponentToLibrary:layer];
}

- (void)contextMenuAddComponentInstanceToLibrary:(DEPatchInstance *)layer
{
  [self.editorInterface addComponentToLibrary:layer.prototype];
}

- (void)contextMenuUnlinkComponentInstanceFromLibrary:(DEPatchInstance *)layer
{
  [self.editorInterface unlinkPatchInstance:layer];
}

- (void)contextMenuRelinkComponentInstanceFromLibrary:(DEPatchInstance *)layer
{
  [self.editorInterface relinkPatchWithModel:layer];
}

- (void)contextShowReplaceLayerPickerAndShowHidden:(BOOL)showHidden
{
  DEAnalyticsSource source = showHidden ? DEAnalyticsSourceRightClickMenuItemReplaceLayer
                                        : DEAnalyticsSourceRightClickMenuItemReplaceLayerAlternate;
  [self.editorInterface.layerPickerController showLayerPickerWithAction:DEPatchPickerActionReplace
                                                              andSource:SourceNameFromDEAnalyticsSource(source)];
}

- (BOOL)contextIsLayerMasked:(DEPatchInstance *)layer
{
  return [self layerIsMasked:layer.identifier];
}

- (BOOL)contextCanCreateLayerMask:(DEPatchInstance *)layer
{
  return [self _canCreateLayerMask:layer];
}

- (BOOL)contextIsLayerAlreadyMask:(DEPatchInstance *)layer
{
  return [self layerIsMask:layer.identifier];
}

- (BOOL)contextCanAddToLayerMask:(DEPatchInstance *)layer
{
  return [self _canAddToLayerMask:layer];
}

- (void)contextMenuUseLayerAsMask:(DEPatchInstance *)layer
{
  [self createLayerMask:self];
}

- (void)contextMenuAddLayerToMask:(DEPatchInstance *)layer
{
  [self addToLayerMask:self];
}

- (DEResourceManager *)contextMenuNeedsResourceManager
{
  return self.resourceManager;
}

- (void)contextMenuShowInfoForLayer:(DEPatchInstance *)layer
                           fromView:(nullable NSView *)fromView
               showHiddenProperties:(BOOL)showHiddenProperties
{
  DEReportMustFix(@"contextMenuShowInfoForLayer:fromView:showHiddenProperties: should be handled in subclass.");
}

- (nullable NSString *)contextMenuTitleForUnlinkComponentInstance:(DEPatchInstance *)layer
{
  return [self.editorInterface titleForUnlinkComponent:layer];
}

- (nullable NSString *)contextMenuTitleForRelinkComponentInstance:(DEPatchInstance *)layer
{
  return [self.editorInterface titleForRelinkComponent:layer];
}

- (BOOL)componentUpdatesAvailable:(nullable DEPatchInstance *)layerModel
{
  return NO;
}

- (void)enterComponentUpdateFlow
{
}

- (NSArray<DEPatchInstance *> *)selectedPatchesForContextMenu
{
  // To be implemented by subclass
  return @[];
}

- (BOOL)contextMenuHasAssociatedPatchesWithLayer:(DEPatchInstance *)layer
{
  return [self.editorInterface hasAssociatedPatchesWithLayer:layer];
}

- (void)contextMenuOpenPatchGraphSearchWithLayer:(nullable DEPatchInstance *)layer
{
  [self.editorInterface openPatchGraphSearchWithLayer:layer];
}

- (void)contextMenuResetToDefaults:(nonnull DEPatchInstance *)layer
{
  [self.editorInterface resetToDefaults:layer];
}

- (BOOL)contextMenuCanDetachComponentInstance
{
  DEPatchContainer *container = self.currentContainer;
  DEComposition *composition = self.modelController.composition;
  return container && composition &&
    [self.focus selectionCanDetachComponentsInCurrentContainer:container currentComposition:composition];
}

- (BOOL)contextMenuCanEnterComponentInstance:(DEPatchInstance *)layer
{
  return [self.editorInterface canEnterPatchGroupInstance:layer];
}

- (BOOL)contextMenuCanUnlinkComponentInstance:(DEPatchInstance *)layer
{
  return [self.editorInterface canUnlinkPatch:layer];
}

- (BOOL)contextMenuCanRelinkComponentInstance:(DEPatchInstance *)layer
{
  return [self.editorInterface canRelinkPatch:layer];
}

#pragma mark DEComponentContextMenuDelegate
- (void)contextMenuShowInfoForComponent:(DEComponent *)component
                               fromView:(NSView *)fromView
                   showHiddenProperties:(BOOL)showHiddenProperties
{
  DEReportMustFix(@"contextMenuShowInfoForComponent:fromView:showHiddenProperties: should be handled in subclass.");
}

- (void)contextMenuEditMainComponent:(DEComponent *)component
{
  [self.editorInterface editMainComponentAndCenterInCanvas:component];
}

- (void)contextMenuExitComponent
{
  [self.editorInterface exitComponent];
}

- (void)contextMenuAddComponentToLibrary:(DEComponent *)component
{
  [self.editorInterface addComponentToLibrary:component.prototype];
}

- (void)contextMenuAddComponentToOtherLibrary:(DEComponent *)component
{
  [self.editorInterface addComponentToOtherLibrary:component.prototype];
}

- (void)contextMenuDeleteComponent:(DEComponent *)component
{
  [self.editorInterface deleteSelection];
}

- (BOOL)contextMenuCanAddComponentToLibrary:(DEComponent *)component
{
  return [self.editorInterface canAddComponentToLibrary:component.prototype];
}

- (nullable NSString *)contextMenuTitleForAddComponentToLibrary:(DEComponent *)component
{
  return [self.editorInterface titleForAddComponentContainerToLibrary:component];
}

@end
