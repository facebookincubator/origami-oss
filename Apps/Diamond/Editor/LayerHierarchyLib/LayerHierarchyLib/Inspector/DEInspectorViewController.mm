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

#import "DEInspectorViewController.h"

#import <map>
#import <stack>

#import <Common/DDocumentColors.h>
#import <Common/DEGradientColor.h>
#import <Common/DEGradientColor+JSON.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DECanvasAlignmentsView.h>
#import <EditorLib/DECanvasController.h>
#import <EditorLib/DEDimensionAutocompletePortController.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEGenericAutocompleteVectorPortController.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInspectorFilterUtils.h>
#import <EditorLib/DEInspectorPortModelMatching.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEModelController+Query.h>
#import <EditorLib/DEPatchModel+PortCategories.h>
#import <EditorLib/DEPortModel+Layout.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DEShaderPatchRequestManager.h>
#import <EditorLib/DESpacingAutocompletePortController.h>
#import <EditorLib/DEStyleLibrary.h>
#import <EditorLib/NSImage+LayerIcons.h>
#import <EditorUtils/DEComponentIndexPath.h>
#import <EditorUtils/DEConnectionDraggingTarget.h>
#import <EditorUtils/DEUndoManager.h>
#import <Inspector/DECheckbox.h>
#import <Inspector/DEInspectorAnchorView.h>
#import <Inspector/DEInspectorColorPalette.h>
#import <Inspector/DEInspectorFlexiblePlaceholder.h>
#import <Inspector/DEInspectorLineDecoratorRow.h>
#import <Inspector/DEInspectorMediaView.h>
#import <Inspector/DEInspectorPopupButton.h>
#import <Inspector/DEInspectorRow.h>
#import <Inspector/DEInspectorRowContent2x2GridLayout.h>
#import <Inspector/DEInspectorTextField.h>
#import <Inspector/DEPulse.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComposition.h>
#import <Model/DEInspectorLayerPortLayoutInfo.h>
#import <Model/DEInspectorSelection.h>
#import <Model/DEInstanceDiff.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DELayerLayoutContextUtils.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortBindingReadWriteInfo.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEPortModel.h>
#import <Model/DETextAttributesModel.h>
#import <Model/DETextStyleConfigModel.h>
#import <Model/DEValueFormatter.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <Utils/DDefines.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DPair.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSMutableDictionary+DAdditions.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Map.h>

#import "DEInspectorActionHandler.h"
#import "DEInspectorAutocompleteRowController.h"
#import "DEInspectorAutocompleteVectorRowController.h"
#import "DEInspectorBindingInfoModel.h"
#import "DEInspectorCanvasEditorDataRowController.h"
#import "DEInspectorColorStyleRowController.h"
#import "DEInspectorDesignSystemRowController.h"
#import "DEInspectorJSONRowController.h"
#import "DEInspectorPositionTypeRowController.h"
#import "DEInspectorRowControllerFactories.h"
#import "DEInspectorRowControllers.h"
#import "DEInspectorRowModel.h"
#import "DEInspectorShaderRowController.h"
#import "DEInspectorSizeRowController.h"
#import "DEInspectorTextRowControllers.h"
#import "DEInspectorTextStyleRowController.h"
#import "DEInspectorView.h"
#import "DELayerSearchManager.h"

using namespace diamond;
using namespace diamond::inspector;

typedef NS_ENUM(NSUInteger, DEInspectorType) {
  DEInspectorTypeNone,
  DEInspectorTypeLayer,
  DEInspectorDisabled, // shows layer but all items disabled (usage: when peaking at external components)
};

using LayerPatchPortPair = DPair<DEPatchInstance *, DEPortModel *>;
using PortGroupingKey = NSDictionary<NSString *, id>;

@interface DEInspectorViewController () <DEInspectorViewDataSource,
                                         DEPortValueObserver,
                                         DEInspectorRowControllerSubportValueDataSource,
                                         DEInspectorRowControllerPatchInformationDelegate,
                                         DEPreferencesObserver,
                                         DECurrentContainerProvider,
                                         DEEditorConnectionTarget,
                                         DECanvasAlignmentProtocol,
                                         DEInspectorShaderRowControllerDelegate,
                                         DEShaderPatchRequestManagerDelegate>
@property (nonatomic, readwrite, strong) DEInspectorView *view;
@property (nullable, nonatomic, copy) DEInspectorSelection *selection;
@end

@implementation DEInspectorViewController {
  __weak id<DEEditorControllerInterface> _editorInterface;
  DEPortValuesManager *_portValuesManager;
  DEInspectorView *_inspectorView;

  DECanvasAlignmentsView *_alignmentsView;

  __weak NSWindow *_observedWindowForFirstResponder; // nil if we aren't observing

  DEInspectorType _currentInspector;
  NSArray<NSString *> *_sortedCategories;
  NSUInteger _numberOfSections;
  NSArray<NSArray<DEInspectorRowModel *> *> *_visibleInputPorts;
  std::set<DEIdentifier> _observedPorts;
  std::map<inspector::Predicate, RowControllerFactory> _rowFactories;
  folly::F14FastMap<DEIdentifier, NSResponder<DEInspectorPortRowController> *> _rowControllersByPortID;
  std::stack<std::pair<NSResponder<DEInspectorPortRowController> *, RowControllerReusePool>> _rowControllerReusePools;
  // This can be used up to look up the row controller ID for multiple selection
  folly::F14FastMap<DEIdentifier, DEIdentifier> _multiselectionRowIdsByPortId;
  folly::F14FastMap<DEIdentifier, DEPortBindingModel *> _bindingsByPortID;

  // This maps all the ports we are editing back to thier patch, so that row controllers can query for the patch corresponding to a port.
  // I wish we didn't have to do this but there are some questions that rely on having a patch (i.e. if the patch can support auto sizing)
  folly::F14FastMap<DEIdentifier, DEPatchInstance *> _patchesByPortIdentifier;

  /**
   Canvas states can show ports derived from the top of combiner stacks instead of the "base/target" layer port.
   If there is *not* an override port, this map still contains an entry for targetPortID: targetPort.
   In doing so this contains all the port IDs we want to observe.
   */
  folly::F14FastMap<DEIdentifier, DEPortModel *> _targetPortsByOverrides;

  DEInspectorActionHandler *_actionHandler;

  // This determines whether layout related properties should show during multiple selection
  BOOL _selectedLayersAreAllPartOfLayout;

  NSDictionary<NSNumber *, DEValue *> *_designSystemValues;
  NSDictionary<NSNumber *, DEValue *> *_textStyleValues;

  DEStyleLibrary *_styleLibrary;

  // Shader row controller - needs to be retained while visible
  DEInspectorShaderRowController *_shaderRowController;
}

- (instancetype)initWithEditorInterface:(id<DEEditorControllerInterface>)editorInterface
                                 editor:(DEEditor *)editor
                               document:(DEDocument *)document
                           patchLibrary:(DEPatchLibrary *)patchLibrary
                           styleLibrary:(DEStyleLibrary *)styleLibrary
                        resourceManager:(DEResourceManager *)resourceManager
                         valueFormatter:(DEValueFormatter *)valueFormatter
                         patchBackStack:(DEPatchBackStack *)patchBackStack
                         shortcutRouter:(DEEditorShortcutRouter *)shortcutRouter
                      portValuesManager:(DEPortValuesManager *)portValuesManager
                        modelController:(DEModelController *)modelController
                     layerSearchManager:(DELayerSearchManager *)layerSearchManager
          bannerContainerViewController:(DEEditorBannerContainerViewController *)bannerContainerViewController
{
  self = [super initWithEditorInterface:editorInterface
                                 editor:editor
                               document:document
                           patchLibrary:patchLibrary
                           styleLibrary:styleLibrary
                        resourceManager:resourceManager
                         valueFormatter:valueFormatter
                         patchBackStack:patchBackStack
                         shortcutRouter:shortcutRouter
                      portValuesManager:portValuesManager
                        modelController:modelController
                     layerSearchManager:layerSearchManager
          bannerContainerViewController:bannerContainerViewController];
  if (!self) {
    return nil;
  }

  _designSystemValues = @{};
  _textStyleValues = @{};
  _editorInterface = editorInterface;
  _portValuesManager = portValuesManager;
  _styleLibrary = styleLibrary;
  _currentInspector = DEInspectorTypeNone;
  _alignmentsView = [[DECanvasAlignmentsView alloc] initWithHandler:self];

  [_editorInterface.connectionManager registerConnectionTarget:self];

  _rowFactories =
    diamond::inspector::rowControllerFactories(self, self.valueFormatter, self.resourceManager, self.styleLibrary);

  return self;
}

- (void)dealloc
{
  [self cleanupObservations];
}

- (void)cleanupObservations
{
  if (_observedWindowForFirstResponder) {
    [_observedWindowForFirstResponder removeObserver:self
                                          forKeyPath:D_CLASS_KEYPATH(NSWindow, firstResponder)
                                             context:&kDEFirstResponderKVOContext];
    _observedWindowForFirstResponder = nil;
  }
  [_portValuesManager removeObserver:self];
  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];
  // Stop receiving shader request lifecycle callbacks.
  if (_editorInterface.shaderPatchRequestManager.delegate == self) {
    _editorInterface.shaderPatchRequestManager.delegate = nil;
  }
}

- (DEEditorSurfaceType)surfaceType
{
  return DEEditorSurfaceTypeInspector;
}

static void *kDEFirstResponderKVOContext = (void *)@"kDEFirstResponderKVOContext";

- (void)documentIsReadyForInteraction
{
  [[DEPreferencesObservationManager sharedInstance] addObserver:self];
}

- (void)documentWillClose
{
  [self cleanupObservations];
}

@dynamic view;

- (void)loadView
{
  _inspectorView = [[DEInspectorView alloc] initWithPortValuesManager:_portValuesManager];
  _inspectorView.dataSource = self;
  self.view = _inspectorView;
}

- (void)setDisabledState:(BOOL)disabled
{
  [_alignmentsView setDisabledState:disabled];
}

#pragma mark - DESplitViewContainedController

+ (NSString *)splitViewItemIdentifier
{
  return @"layers";
}

#pragma mark - Properties

- (void)focusDidChange:(DEEditorFocus *)focus from:(DEEditorFocus *)oldValue
{
  // Possibly update our selected layer when the focus will change
  [self _invalidateSelectedLayerPatchForFixedInspectorInCurrentContainer:self.currentContainer withFocus:focus];

  // Determine if this change will require a reload before setting.
  BOOL needsReload = NO;

  const BOOL textRangeHasChanged = !NSEqualRanges(focus.selectedTextRange, oldValue.selectedTextRange);

  // Needs reload if the focus changes the type.
  if (!needsReload) {
    DEInspectorType desiredType = [self _inspectorTypeWithFocus:focus];
    needsReload = desiredType != _currentInspector;
  }

  // Propagate reload if needed.
  if (needsReload) {
    [_inspectorView setNeedsReload];
  } else if (textRangeHasChanged) {
    // If text range has changed, and we have a text layer selected. We need to query the values for the selected range and update the inspector.
    [_selection
      matchInstances:^(NSArray<DEPatchInstance *> *layers) {
        if (layers.count <= 1) {
          DEPatchInstance *layer = layers.firstObject;
          if ([layer.prototype isEqualToString:DEPatchPrototypeTextLayer]) {
            [self _reloadValuesForAttributedTextLayer:layer];
          }
        }
      }
           container:nil];
  }

  // Update our alignments view
  NSUInteger selectedLayers = 0;
  if (self.currentSelectionType == DEPatchSelectionLayerPatches) {
    selectedLayers = focus.selectedPatches.count;
  }
  _alignmentsView.numberOfSelectedLayers = selectedLayers;
}

- (void)canvasStateDidChange:(DECanvasStateModel *)canvasState from:(DECanvasStateModel *)oldValue
{
  [_inspectorView setNeedsReconfiguration];
}

- (void)bindingsStateDidChange:(DEPortBindingsState *)bindingsState from:(DEPortBindingsState *)oldValue
{
  [_inspectorView setNeedsReconfiguration];
}

- (void)setMustHideInspector:(BOOL)mustHideInspector
{
  if (_mustHideInspector == mustHideInspector) {
    return;
  }
  _mustHideInspector = mustHideInspector;
  [_inspectorView setNeedsReload];
}

- (void)currentContainerDidChange:(DEPatchContainer *)currentContainer from:(DEPatchContainer *)oldValue
{
  DEPatchContainer *container = currentContainer;
  DEPatchContainer *previousContainer = oldValue;
  if (container && previousContainer && container.identifier == previousContainer.identifier) {
    if ([container isEqualExceptForEditorData:previousContainer]) {
      // If editor data of the patch has changed we don't need to reload the inspector.
      return;
    } else {
      // If the current container has changes we need to compute the diff
      // to see if the changes are only on the selected patch editor data
      // in that case we also don't need to reload the inspector.
      DEPatchGraphDiff *currentDiff = [DEPatchGraphDiff diffChangesFromPatch:container toPatch:previousContainer];

      if (currentDiff.insertedPatchInstances.count == 0 && currentDiff.deletedPatchInstances.count == 0 &&
          currentDiff.insertedOrChangedConnections.count == 0 && currentDiff.deletedConnections.count == 0 &&
          (currentDiff.changedPatches.count == 0 ||
           (currentDiff.changedPatches.count == 1 &&
            [currentDiff.changedPatches.firstObject.updatedInstance
              isEqualExceptForEditorData:currentDiff.changedPatches.firstObject.oldInstance]))) {
        return;
      }
    }
  }

  self.canvasStates = self.modelController.composition.canvasStates;
  self.mustHideInspector = !container || ![self.editorInterface canInsertLayersInPatch:container];

  // Our selected layer may have been deleted so invalidate our selection here
  [self _invalidateSelectedLayerPatchForFixedInspectorInCurrentContainer:currentContainer withFocus:self.focus];
}

#pragma mark - Layer Selection

// Updates the selection based on the potential changes in the currentContainer or focus. As this is
// called when either will update, it will either be called with currentContainer == self.currentContainer
// or focus == self.focus and the other being the one that is updating.
- (void)_invalidateSelectedLayerPatchForFixedInspectorInCurrentContainer:(DEPatchContainer *)currentContainer
                                                               withFocus:(DEEditorFocus *)focus
{
  // If the currentContainer has changed, then we may have entered or exited a component, so we can
  // just clear the selection altogether.
  if (!currentContainer || currentContainer.identifier != self.currentContainer.identifier) {
    [self _updateLayerSelection:nil];
    return;
  }

  if ((focus == nil) || ((focus.responder == DEEditorResponderLayers) && (focus.selectedPatches.count == 0))) {
    [self _updateLayerSelection:nil];
    return;
  }

  DEInspectorSelection *selection;

  // Reduce the layer selection down to patches that we can find in the currentContainer.
  __block NSArray<DEPatchInstance *> *selectedLayerPatches = [[currentContainer.patchGraph
    findPatchesWithIdentifiers:focus.selectedPatches] filter:^BOOL(DEPatchInstance *patchInstance) {
    return patchInstance.isLayer;
  }];

  if (selectedLayerPatches.count == 0 && currentContainer && self.focus.selectedPatch == currentContainer.identifier) {
    // NOTE: This is the one place where we can get a DEPatchContainer in the selection.
    selection = [DEInspectorSelection containerWithComponent:currentContainer];
  }

  // If we cannot find any of the current selection in the currentContainer, then we should see if any
  // of the previously selected patches are in what will be the currentContainer and use those.
  if (selectedLayerPatches.count == 0) {
    [_selection
      matchInstances:^(NSArray<DEPatchInstance *> *layers) {
        NSArray<NSNumber *> *previouslySelectedLayerPatchIDs = [layers map:^(DEPatchInstance *patch) {
          return @(patch.identifier);
        }];

        selectedLayerPatches = [currentContainer.patchGraph findPatchesWithIdentifiers:previouslySelectedLayerPatchIDs];
      }
           container:nil];
  }

  if (selectedLayerPatches.count > 0 && selection == nil) {
    selection = [DEInspectorSelection instancesWithLayers:selectedLayerPatches];
  }

  // Update selection based on what we ended up with.
  [self _updateLayerSelection:selection];
}

- (void)_updateLayerSelection:(nullable DEInspectorSelection *)selection
{
  // Bail if unchanged. Do object equality since we regenerated this array when computing it.
  if (_selection == selection || [_selection isEqual:selection]) {
    return;
  }

  // Selection has changed, so store and propagate to other controllers.
  _selection = selection;

  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      [self updateDesignSystemForSelection:layers];
      [self updateTextStyleForSelection:layers];
    }
    container:^(DEPatchContainer *component) {
      [self updateDesignSystemForSelection:nil];
      [self updateTextStyleForSelection:nil];
    }];

  if (!selection) {
    [self updateDesignSystemForSelection:nil];
    [self updateTextStyleForSelection:nil];
  }

  [_inspectorView setNeedsReload];
}

- (nullable DEPatchInstance *)firstSelectedLayerPatch
{
  __block DEPatchInstance *layer = nil;
  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      layer = layers.firstObject;
    }
         container:nil];
  return layer;
}

- (void)updateTextStyleForSelection:(nullable NSArray<DEPatchInstance *> *)selectedLayerPatches
{
}

- (void)updateDesignSystemForSelection:(nullable NSArray<DEPatchInstance *> *)selectedLayerPatches
{
}

- (nullable DEInspectorActionHandler *)actionHandler
{
  if (!_actionHandler) {
    id<DEEditorControllerInterface> editorInterface = _editorInterface;
    DEPatchContainer *container = self.currentContainer;
    DEInspectorSelection *selection = _selection;
    if (!editorInterface || !container || !selection) {
      return nil;
    }
    _actionHandler = [[DEInspectorActionHandler alloc] initWithEditor:editorInterface
                                                            inspector:self
                                                         styleLibrary:_styleLibrary
                                                     currentContainer:container
                                                   inspectorSelection:selection
                                              patchesByPortIdentifier:_patchesByPortIdentifier
                                                          canvasState:self.canvasState
                                                    selectedTextRange:self.focus.selectedTextRange
                                                     bindingsByPortID:_bindingsByPortID];
  }
  return _actionHandler;
}

- (NSScrollView *)inspectorScrollView
{
  return self.view.inspectorScrollView;
}

#pragma mark - DEEditorConnectionDropTarget

- (BOOL)connectionManagerCanBegin:(DEEditorConnectionManager *)manager
{
  return [self canEditCurrentContainer];
}

- (void)connectionManagerEndedConnectionDragging:(DEEditorConnectionManager *)manager
{
}

- (void)connectionManagerEndedDraggingWithoutTarget:(DEEditorConnectionManager *)manager
{
}

- (void)connectionManager:(DEEditorConnectionManager *)manager
  didCompleteConnectionDragGestureWithTarget:(DEConnectionDraggingTarget *)target
{
  // Nothing extra to do so just resolve
  [manager resolveConnectionDropWithTarget:target];
}

- (DEConnectionDragTargetResult)connectionManager:(DEEditorConnectionManager *)manager
                draggingTargetForLocationInWindow:(CGPoint)pointInWindow
                                 lastTargetResult:(nullable DEConnectionDraggingTarget *)lastTargetResult
{
  // If we're hidden (could be we're in a collapsed split view panel) then no-op
  if (_inspectorView.hidden) {
    return {nil};
  }
  const std::pair<DEIdentifier, NSUInteger> &result = [_inspectorView updateDraggingConnectionWithPoint:pointInWindow];
  if (result.first != DEIdentifierInvalid) {
    const auto &controller = [self _rowControllerForIdentifier:result.first];
    const auto ports = [controller.ports map:^id(DEPortModel *obj) {
      return @(obj.identifier);
    }];

    if ([controller rowSupportsPortPublishing:controller.row]) {
      return {[DEConnectionDraggingTarget targetWithResponder:DEEditorResponderLayers
                                                        ports:ports
                                                        patch:self.firstSelectedLayerPatch.identifier
                                                    component:result.second]};
    }
  }
  return {nil};
}

#pragma mark - Helpers

/**
 Returns all the possible values stored in a TextAttributes corresponding to the port within the range

 @param port this checks if the port has a reference first, if not, it will just return 1 value in the array, either the one stored in port values or the fallback
 @param component the port's component, pass NSNotFound if no subport should be picked
 @param range if there's a reference on the port, the range to look for text attributes.
 @param fallback this function will always return a value, in case there's none on the reference port nor the portValuesManager it will use the fallback, if the fallback is also nil, will return the defaultValue on the port.
 @return an array with at least one element containing the 'unique' associated values of a port.
 */
- (nonnull NSArray<DEValue *> *)_valuesIfPortHasReference:(nonnull DEPortModel *)port
                                                component:(NSUInteger)component
                                                  onRange:(NSRange)range
                                            fallbackValue:(nullable DEValue *)fallback
{
  DEPatchInstance *layerInstance = [self patchInstanceForPort:port];
  if (port.editorData.hasReference && port.tag != DELayerPortTag::Text) {
    DEPortModel *attributePort = [layerInstance findInputPortWithTag:port.editorData.referencePortTag];
    if (attributePort) {
      DEValue *attributeValue = [_portValuesManager readValueForPort:attributePort
                                                             ofPatch:layerInstance
                                                           component:component];
      if (attributeValue) {
        // We clip the range here, to always at least get the last attribute
        NSArray<DEValue *> *values = [attributeValue.textAttributesValue attributesValueForTag:port.tag
                                                                                       onRange:range
                                                                               shouldClipRange:YES];
        if (values && values.count) {
          return values;
        }
      }
    }
  }
  if (nil == fallback) {
    fallback = port.defaultValue;
  }
  return @[ [_portValuesManager readValueForPort:port ofPatch:layerInstance component:component] ?: fallback ];
}

#pragma mark - DEInspectorDataSource

- (DEInspectorType)_inspectorTypeForFocus:(DEEditorFocus *)focus
                               patchModel:(DEPatchInstance *)selectedLayerPatch
                         canvasStateModel:(DECanvasStateModel *)canvasState
{
  if (DEEditorFocusIsPatchesOrLayers(focus) || DEEditorFocusIsCanvasState(focus)) {
    // if we are peeking an external component
    if (![self canEditCurrentContainer]) {
      return DEInspectorDisabled;
    }
    // If we are editing our cause patch and we are NOT an artboard then we also want to show this inspector
    if (canvasState != nil) {
      return DEInspectorTypeLayer;
    }
    return ((selectedLayerPatch == nil) ? DEInspectorTypeNone : DEInspectorTypeLayer);
  }
  if (![self canEditCurrentContainer]) {
    return DEInspectorDisabled;
  }
  return ((selectedLayerPatch == nil) ? DEInspectorTypeNone : DEInspectorTypeLayer);
}

- (DEInspectorType)_inspectorTypeWithFocus:(DEEditorFocus *)focus
{
  if (_mustHideInspector) {
    return DEInspectorTypeNone;
  } else {
    return [self _inspectorTypeForFocus:focus
                             patchModel:self.firstSelectedLayerPatch
                       canvasStateModel:self.canvasState];
  }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context
{
  if (context == &kDEFirstResponderKVOContext) {
    NSView *responder = (NSView *)((NSWindow *)object).firstResponder;
    if (responder && [responder isKindOfClass:[NSView class]]) {
      NSView *row = responder;
      BOOL found = NO;
      while ((row = row.superview) != nil) {
        if ([row isKindOfClass:[DEInspectorRow class]]) {
          found = YES;
          break;
        }
      }
      if (found) {
        for (auto &p :
             _rowControllersByPortID) { // Yes this is O(N). We can be more efficient if we store the portID on the row.
          if (p.second.row == row) {
            [_inspectorView scrollRowToVisible:{p.first, p.second.row}];
          }
        }
      }
    }
  } else {
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
  }
}

static NSArray<DEPortModel *> *
_topOfStackPorts(DEPortModel *port, DEPortBindingModel *binding, DEIdentifier canvasState)
{
  if (binding) {
    return [binding readWriteInfoModel].allPortsRepresentingLayerPort;
  }
  return @[ port ];
}

using MutableCategorizedPorts =
  NSMutableDictionary<NSString *, NSMutableDictionary<PortGroupingKey *, NSMutableArray<LayerPatchPortPair *> *> *>;
using CategorizedPorts =
  NSMutableDictionary<NSString *, NSMutableDictionary<PortGroupingKey *, NSMutableArray<LayerPatchPortPair *> *> *>;

static BOOL _portIsVisible(DEPortModel *port,
                           const DELayerLayoutContextQueryResult &layoutContext,
                           BOOL mixedDesignSystem,
                           BOOL customDesignSystem,
                           DEPortBindingModel *binding)
{
  if (port.editorData.hidden) {
    return NO;
  }

  // Do not show the z-index port if the preference is disabled as we are rolling this out.
  if (port.tag == diamond::engine::LayerPorts::ZIndex && !DEPreferences.enableZIndexPort) {
    return NO;
  }

  return [port isVisibleWithLayoutSystem:layoutContext.layoutEnabledOnParent
                  onRootLayerInComponent:layoutContext.onRootLayerInComponent
                    absolutelyPositioned:layoutContext.isAbsolutelyPositionedInLayoutSystem
                                   bound:binding != nil];
}

+ (PortGroupingKey *)groupingKeyForPort:(DEPortModel *)port usingUniqueIdentifier:(BOOL)needsUniqueId
{
  // Return all of the things which identify a port. This is used to match up ports when multiple things are selected. This is just
  // used for equality and hashing, so the names of the keys don't matter.
  return @{
    @"name" : port.name ?: @"",
    @"tag" : @(port.tag),
    @"uniqueId" : needsUniqueId ? @(port.identifier) : @0,
    @"typeInfo" : port.typeInfo ?: [NSNull null]
  };
}

/**
 We invalidate all the cached data we use to build the inspector.
 Then rebuild it all (group the inputs, sort things, map identifiers to ports, etc).
 This is the only place we should be deciding which ports to show.
 */
- (void)inspectorWillReloadData:(DEInspectorView *)inspector
{
  if (!_observedWindowForFirstResponder) {
    _observedWindowForFirstResponder = inspector.window;
    [_observedWindowForFirstResponder addObserver:self
                                       forKeyPath:D_CLASS_KEYPATH(NSWindow, firstResponder)
                                          options:NSKeyValueObservingOptionNew
                                          context:&kDEFirstResponderKVOContext];
  }

  while (!_rowControllerReusePools.empty()) {
    const auto rowAndPool = _rowControllerReusePools.top();
    [rowAndPool.second addObject:rowAndPool.first];
    _rowControllerReusePools
      .pop(); // We don't use reference for rowAndPool because it gets destroyed at this line and might cause bugs
  }

  _rowControllersByPortID.clear();
  _multiselectionRowIdsByPortId.clear();
  _bindingsByPortID.clear();
  _sortedCategories = @[];
  _visibleInputPorts = @[];
  _numberOfSections = 0;
  _shaderRowController = nil;
  _targetPortsByOverrides.clear();
  _patchesByPortIdentifier.clear();
  [self _resetActionHandler];

  std::set<DEIdentifier> oldObserved;
  _observedPorts.swap(oldObserved);
  for (DEIdentifier identifier : oldObserved) {
    [_portValuesManager removeObserver:self forPort:identifier];
  }

  // Query for layout context on each selected layer
  __block BOOL allInLayout = YES;

  _currentInspector = [self _inspectorTypeWithFocus:self.focus];
  if (_currentInspector == DEInspectorTypeLayer || _currentInspector == DEInspectorDisabled) {
    [_selection
      matchInstances:^(NSArray<DEPatchInstance *> *layers) {
        MutableCategorizedPorts *mutableCategorizedPorts = [NSMutableDictionary new];
        NSMutableDictionary<NSString *, NSMutableOrderedSet<PortGroupingKey *> *> *portOrderByCategory =
          [NSMutableDictionary new];
        NSMutableOrderedSet<NSString *> *orderedCategoriesSet = [NSMutableOrderedSet new];

        const BOOL customDesignSystem = [self isCustomDesignSystem];
        const BOOL mixedDesignSystem = [self selectedDesignSystemValues].count > 1;

        const BOOL isSingleSelection = (layers.count <= 1);

        DEPatchContainer *container = self.currentContainer;
        id<DEMainLookup> mainLookup = self.mainLookup;
        for (DEPatchInstance *layerPatch in layers) {
          DELayerLayoutContextQueryResult layoutContext;
          if (container && mainLookup) {
            layoutContext = layoutInfoForLayer(layerPatch, container, self.portValuesManager, mainLookup);
            if (layoutContext.parentHierarchy) {
              allInLayout = allInLayout && layoutContext.layoutEnabledOnParent;
            }
          }

          NSDictionary<NSString *, NSArray<DEPortModel *> *> *categorizedPorts =
            [layerPatch categorizedInputPortsPassingTest:^BOOL(DEPortModel *port) {
              const DEIdentifier portID = port.identifier;
              DEPortBindingModel *binding = [self.bindingsState bindingForLayerPort:portID
                                                                            onPatch:layerPatch.identifier];
              if (binding) {
                self->_bindingsByPortID.emplace(portID, binding);
              }

              /**
                       The row/controller all reference the underlying layer port. However we show values from either the layer port, or
                       a port dervied from a combiner stack.
                       */
              if (NSArray<DEPortModel *> *topOfStackPorts = _topOfStackPorts(port, binding, self.canvasState.stateID)) {
                for (DEPortModel *overridePort in topOfStackPorts) {
                  self->_targetPortsByOverrides.emplace(overridePort.identifier, port);
                }
              }
              if (_portIsVisible(port, layoutContext, mixedDesignSystem, customDesignSystem, binding)) {
                // Sets the correct order of categories as it is expressed in the layer creation.
                if (port.editorData.category) {
                  [orderedCategoriesSet addObject:port.editorData.category];
                } else {
                  // If we don't have a category always put that at the top.
                  [orderedCategoriesSet insertObject:@"" atIndex:0];
                }
                return YES;
              }
              return NO;
            }];

          [categorizedPorts
            enumerateKeysAndObjectsUsingBlock:^(NSString *category, NSArray<DEPortModel *> *ports, BOOL *) {
              NSMutableOrderedSet<PortGroupingKey *> *orderedPortKeys =
                [portOrderByCategory objectForKey:category
                                 insertingDefault:^{
                                   return [NSMutableOrderedSet new];
                                 }];

              NSMutableSet<PortGroupingKey *> *samePatchSet = [NSMutableSet set];
              for (DEPortModel *port in ports) {
                NSMutableDictionary<PortGroupingKey *, NSMutableArray<LayerPatchPortPair *> *> *groupedBySamePort =
                  [mutableCategorizedPorts objectForKey:category
                                       insertingDefault:^{
                                         return [NSMutableDictionary new];
                                       }];

                PortGroupingKey *key = [DEInspectorViewController groupingKeyForPort:port usingUniqueIdentifier:NO];
                // If we have the same key in the context of the same patch (same port name and tag) we need to use a unique identifier to tell them appart.
                if ([samePatchSet containsObject:key]) {
                  key = [DEInspectorViewController groupingKeyForPort:port usingUniqueIdentifier:YES];
                }

                [samePatchSet addObject:key];
                [orderedPortKeys addObject:key];
                NSMutableArray<LayerPatchPortPair *> *layerPortPairs = [groupedBySamePort objectForKey:key
                                                                                      insertingDefault:^{
                                                                                        return [NSMutableArray new];
                                                                                      }];
                [layerPortPairs addObject:[DPair newWithFirst:layerPatch second:port]];
              }
            }];
        }

        CategorizedPorts *categorizedPorts;
        if (!isSingleSelection) {
          // Cast b/c clang is really having trouble with typechecking this.
          NSUInteger layerCount = layers.count;
          categorizedPorts = (CategorizedPorts *)[mutableCategorizedPorts
            mapObjects:^id(
              NSString *, NSDictionary<PortGroupingKey *, NSArray<LayerPatchPortPair *> *> *pairs, BOOL *) {
              // Only keep pairs that have ports in all selected layers.
              return
                [pairs mapObjects:^id(
                         __unused PortGroupingKey *key, NSArray<LayerPatchPortPair *> *pairs_, __unused BOOL *stop) {
                  return pairs_.count == layerCount ? pairs_ : nil;
                }];
            }];

          [self setDisabledState:_currentInspector == DEInspectorDisabled];
        } else {
          categorizedPorts = mutableCategorizedPorts;
        }

        // Build up a LUT of ports -> associated patches so we can query this from row controllers
        [categorizedPorts.allValues
          enumerateObjectsUsingBlock:^(
            NSMutableDictionary<PortGroupingKey *, NSMutableArray<LayerPatchPortPair *> *> *obj,
            NSUInteger idx,
            BOOL *stop) {
            [obj.allValues
              enumerateObjectsUsingBlock:^(NSMutableArray<LayerPatchPortPair *> *pairs, NSUInteger idx2, BOOL *stop2) {
                for (LayerPatchPortPair *p in pairs) {
                  self->_patchesByPortIdentifier[p.second.identifier] = p.first;
                }
              }];
          }];

        // We may have some categories where all the ports have been filtered out, remove these keys so our number of sections is correct.
        categorizedPorts = (CategorizedPorts *)[categorizedPorts
          mapObjects:^id(
            NSString *key, NSDictionary<PortGroupingKey *, NSArray<LayerPatchPortPair *> *> *pairs, BOOL *) {
            if (pairs.count > 0) {
              return pairs;
            }
            // Make sure we also remove empty categories from our ordered set
            [orderedCategoriesSet removeObject:key];
            return nil;
          }];

        NSArray<NSString *> *sortedCategories = [orderedCategoriesSet array];

        NSMutableArray<NSArray<DEInspectorRowModel *> *> *visibleRows = [NSMutableArray array];

        // For shader layers, add the shader code row as the first row in the first section
        // This must happen BEFORE the category loop to ensure it appears at the top
        BOOL isShaderLayer =
          isSingleSelection && [layers.firstObject.prototype isEqualToString:DEPatchPrototypeShaderLayer];
        NSMutableArray<DEInspectorRowModel *> *firstSectionRows = nil;
        if (isShaderLayer) {
          firstSectionRows = [NSMutableArray array];
          [firstSectionRows addObject:[DEInspectorRowModel shaderCodeWithPatchInstance:layers.firstObject]];
        }

        for (NSString *category in sortedCategories) {
          NSDictionary<PortGroupingKey *, NSArray<LayerPatchPortPair *> *> *rows = categorizedPorts[category];
          if (rows.count > 0) { // Multiple selection will filter out categories, so this can be nil/empty
            NSOrderedSet<PortGroupingKey *> *portOrder = portOrderByCategory[category];
            NSMutableArray<DEInspectorRowModel *> *rowModels;

            // For the first section of a shader layer, use the pre-created array with shader row
            if (visibleRows.count == 0 && firstSectionRows) {
              rowModels = firstSectionRows;
              firstSectionRows = nil; // Only use once
            } else {
              rowModels = [NSMutableArray new];
            }

            for (PortGroupingKey *key in portOrder) {
              NSArray<LayerPatchPortPair *> *layerPortPairs = rows[key];
              if (layerPortPairs.count >
                  0) { // Multiple selection will filter out a lot of ports/rows, so this can be nil/empty.
                if (!isSingleSelection) {
                  // TODO: Can we hand the LayerPatchPortPair to the row model instead of just the port?
                  // In doing so we can make action handling easier b/c we don't have to look up layers.
                  NSArray<DEPortModel *> *ports = [layerPortPairs map:^id(LayerPatchPortPair *pair) {
                    return pair.second;
                  }];
                  [rowModels addObject:[DEInspectorRowModel multipleSelectionWithPorts:ports]];
                } else { // Single layer selected.
                  const auto portPair = layerPortPairs.firstObject;
                  [rowModels addObject:[DEInspectorRowModel portWithPort:portPair.second]];
                }
              }
            }
            [visibleRows addObject:rowModels];
          }
        }

        // If shader layer has no ports, we still need to add the shader row as its own section
        if (firstSectionRows && firstSectionRows.count > 0) {
          // Insert at the beginning with an empty category name (no header)
          [visibleRows insertObject:firstSectionRows atIndex:0];
          sortedCategories = [@[ @"" ] arrayByAddingObjectsFromArray:sortedCategories];
        }

        if (isSingleSelection && [layers.firstObject isArtboard]) {
          const DEIdentifier artboardIdentifier = layers.firstObject.editorData.canvasEditorData.identifier;
          if (DEIdentifierInvalid != artboardIdentifier) {
            NSMutableArray<DEInspectorRowModel *> *canvasEditorDataRows = [NSMutableArray array];

            [canvasEditorDataRows
              addObject:[DEInspectorRowModel canvasEditorDataWithArtboardIdentifier:artboardIdentifier
                                                               canvasEditorProperty:DECanvasEditorPropertyPosition]];
            [canvasEditorDataRows
              addObject:[DEInspectorRowModel canvasEditorDataWithArtboardIdentifier:artboardIdentifier
                                                               canvasEditorProperty:DECanvasEditorPropertySize]];

            sortedCategories = [sortedCategories arrayByAddingObject:NSLocalizedString(@"Canvas", @"")];

            [visibleRows addObject:canvasEditorDataRows];
          }
        }

        _sortedCategories = [sortedCategories copy];
        _visibleInputPorts = [visibleRows copy];
        _numberOfSections = _sortedCategories.count;

        [self setDisabledState:_currentInspector == DEInspectorDisabled];
      }
      container:^(DEPatchContainer *component) {
        const DEIdentifier artboardIdentifier = component.editorData.canvasEditorData.identifier;
        if (DEIdentifierInvalid != artboardIdentifier) {
          NSMutableArray<NSString *> *categories = [NSMutableArray array];
          NSMutableArray<NSArray<DEInspectorRowModel *> *> *visibleRows = [NSMutableArray array];
          NSMutableArray<DEInspectorRowModel *> *canvasEditorDataRows = [NSMutableArray array];

          [canvasEditorDataRows
            addObject:[DEInspectorRowModel canvasEditorDataWithArtboardIdentifier:artboardIdentifier
                                                             canvasEditorProperty:DECanvasEditorPropertyPosition]];
          [canvasEditorDataRows
            addObject:[DEInspectorRowModel canvasEditorDataWithArtboardIdentifier:artboardIdentifier
                                                             canvasEditorProperty:DECanvasEditorPropertySize]];

          [categories addObject:NSLocalizedString(@"Canvas", @"")];
          [visibleRows addObject:canvasEditorDataRows];
          _sortedCategories = [categories copy];
          _visibleInputPorts = [visibleRows copy];
          _numberOfSections = _visibleInputPorts.count;
        }
      }];
  } else {
    // No Inspector
    [self setDisabledState:_currentInspector == DEInspectorDisabled];
  }

  _selectedLayersAreAllPartOfLayout = allInLayout;
  // If the selected layer is part of a layout, disable all alignment options
  if (_selectedLayersAreAllPartOfLayout) {
    _alignmentsView.numberOfSelectedLayers = 0;
  }
}

- (NSUInteger)numberOfSectionsInInspector:(DEInspectorView *)inspector
{
  return _numberOfSections;
}

- (NSUInteger)inspector:(DEInspectorView *)inspector numberOfRowsInSection:(NSUInteger)sectionIndex
{
  return _visibleInputPorts[sectionIndex].count;
}

static DEPortBindingModel *_portBinding(const folly::F14FastMap<DEIdentifier, DEPortBindingModel *> &boundPorts,
                                        DEIdentifier portID)
{
  auto it = boundPorts.find(portID);
  if (it != boundPorts.end()) {
    return it->second;
  }
  return nil;
}

- (const IdentifierRowPair)inspector:(DEInspectorView *)inspector rowAtIndexPath:(NSIndexPath *)indexPath
{
  DEInspectorRowModel *inspectorRow = _visibleInputPorts[indexPath.section][indexPath.item];
  __block IdentifierRowPair pair;
  [inspectorRow
    matchPort:^(DEPortModel *port) {
      pair = [self _inspectorPortRow:port atIndexPath:indexPath];
    }
    multipleSelection:^(NSArray<DEPortModel *> *ports) {
      pair = [self _inspectorPortsRow:ports atIndexPath:indexPath];
    }
    canvasEditorData:^(DEIdentifier artboardIdentifier, DECanvasEditorPropertyType canvasEditorProperty) {
      pair = [self _canvasAtIndexPath:indexPath artboardIdentifier:artboardIdentifier property:canvasEditorProperty];
    }
    decorator:^(DEDecoratorRowType decoratorType) {
      pair = [self _decoratorRowAtIndexPath:indexPath];
    }
    shaderCode:^(DEPatchInstance *patchInstance) {
      pair = [self _shaderCodeRowAtIndexPath:indexPath patchInstance:patchInstance];
    }];
  return pair;
}

- (const IdentifierRowPair)_canvasAtIndexPath:(NSIndexPath *)indexPath
                           artboardIdentifier:(DEIdentifier)artboardIdentifier
                                     property:(DECanvasEditorPropertyType)property
{
  if (property == DECanvasEditorPropertyNone || artboardIdentifier == DEIdentifierInvalid) {
    DEReportMustFix(
      @"Property %ld cannot be None, and artboard identifier %llu should not be invalid", property, artboardIdentifier);
    return {DEIdentifierInvalid, nil};
  }

  DECanvasStateModel *canvasArtboard =
    [_editorInterface.modelController.composition findCanvasState:artboardIdentifier];
  // We don't have a port, but we generate an artificial identifier to comply with the method signature.
  DEIdentifier derivedIdentifier = (canvasArtboard.stateID ^ property);

  DEInspectorCanvasEditorDataRowController *rowController =
    [[DEInspectorCanvasEditorDataRowController alloc] initWithValueFormatter:self.valueFormatter
                                                          canvasPropertyType:property];
  rowController.subportValueDataSource = self;
  rowController.patchInfoDelegate = self;

  if (property == DECanvasEditorPropertyPosition) {
    const CGPoint position = canvasArtboard.absolutePosition;
    DEInspectorRow *row = rowController.row;

    row.label = @"Position";
    [rowController onValueChange:[DEValue valueWithFloatVec2:{position.x, position.y}]];

    _rowControllersByPortID.emplace(derivedIdentifier, rowController);
    return {derivedIdentifier, row};
  } else {
    const CGSize size = canvasArtboard.resizableSize;
    DEInspectorRow *row = rowController.row;

    row.label = @"Size";

    DEValue *currVal = [DEValue
      valueWithDimensionVec2:diamond::engine::DimensionVec2 {
                               diamond::math::FloatIsZero(size.width) ? diamond::engine::DimensionMakeAuto()
                                                                      : diamond::engine::DimensionMake(size.width),
                               diamond::math::FloatIsZero(size.height) ? diamond::engine::DimensionMakeAuto()
                                                                       : diamond::engine::DimensionMake(size.height),
                             }];

    [rowController onValueChange:currVal];

    _rowControllersByPortID.emplace(derivedIdentifier, rowController);
    return {derivedIdentifier, row};
  }
}

- (const IdentifierRowPair)_decoratorRowAtIndexPath:(NSIndexPath *)indexPath
{
  DEInspectorLineDecoratorRow *row = [DEInspectorLineDecoratorRow new];
  return {DEIdentifierInvalid, row};
}

- (const IdentifierRowPair)_shaderCodeRowAtIndexPath:(NSIndexPath *)indexPath
                                       patchInstance:(DEPatchInstance *)patchInstance
{
  _shaderRowController = [[DEInspectorShaderRowController alloc] initWithPatchInstance:patchInstance];
  _shaderRowController.delegate = self;
  // Become the request manager's delegate and seed the busy state, so a row that
  // is rebuilt while a generation is still in flight shows the indicator.
  DEShaderPatchRequestManager *const shaderManager = _editorInterface.shaderPatchRequestManager;
  shaderManager.delegate = self;
  _shaderRowController.loading = [shaderManager hasActiveRequestForPatchInstance:patchInstance];
  DEIdentifier derivedIdentifier = patchInstance.identifier;
  return {derivedIdentifier, _shaderRowController.row};
}

- (DEValue *)_valueForPort:(DEPortModel *)port bindings:(DEPortBindingModel *)bindings
{
  return [self _valueForPort:port bindings:bindings component:NSNotFound];
}

/**
 Canvas states: we show values for ports from the top of combiner stacks when bound. This allows us to show, e.g., the
 opacity of the same layer with different values in different canvas states.

 Vectors show a synthesized value, combining the base vector value with override values for the given states. Vectors
 can have a subset of ports bounds when animating between different canvas states.
 */
- (DEValue *)_valueForPort:(DEPortModel *)port bindings:(DEPortBindingModel *)bindings component:(NSUInteger)component
{
  NSArray<DEPortModel *> *overridePorts = _topOfStackPorts(port, bindings, self.canvasState.stateID);

  if (overridePorts.count == 0) {
    NSArray<DEValue *> *values = [self _valuesIfPortHasReference:port
                                                       component:component
                                                         onRange:self.focus.selectedTextRange
                                                   fallbackValue:nil];
    if (values.count > 1) {
      // TODO: If you have multiple values for a port...
    }
    return values.firstObject;
  } else if (overridePorts.count == 1) {
    NSArray<DEValue *> *values = [self _valuesIfPortHasReference:overridePorts.firstObject
                                                       component:component
                                                         onRange:self.focus.selectedTextRange
                                                   fallbackValue:port.defaultValue];

    if (values.count > 1) {
      // TODO: If you have multiple values for a port...
    }

    return values.firstObject;
  } else {
    NSArray<DEValue *> *values = [self _valuesIfPortHasReference:port
                                                       component:component
                                                         onRange:self.focus.selectedTextRange
                                                   fallbackValue:nil];
    if (values.count > 1) {
      // TODO: If you have multiple values for a port...
    }
    DEValue *value = values.firstObject;
    NSUInteger i = 0;
    for (DEPortModel *overridePort in overridePorts) {
      value =
        [value valueBySettingComponent:i++
                               toValue:[_portValuesManager slowerReadValueForPortIdentifier:overridePort.identifier]];
    }
    return value;
  }
}

/**
 Given an array of values this method will check if they are all equal or not and call the appropriate block
 */
- (void)_processValues:(NSDictionary<NSNumber *, DEValue *> *)valuesDict
  forceMultipleSelection:(BOOL)rowControllerHandlesMultipleSelection
        onValuesAreEqual:(void (^)(DEValue *value))equalBlock
              onMultiple:(void (^)(NSDictionary<NSNumber *, DEValue *> *))multipleBlock
                  onNull:(void (^)())nullBlock
{
  NSParameterAssert(equalBlock);
  NSParameterAssert(multipleBlock);

  // Short circuit if the controller handles multiple selection for us AND we have multiple values to process
  // otherwise we need to work out if these values are actually multiple or if they all resolve to be equal
  if (valuesDict.count > 1 && rowControllerHandlesMultipleSelection) {
    multipleBlock(valuesDict);
    return;
  }

  // Work out if all the values are in fact equal and call the corresponding block
  BOOL allValuesEqual = YES;
  BOOL valuesAreNull = NO;
  NSArray<DEValue *> *values = valuesDict.allValues;
  DEValue *firstValue = values.firstObject;
  valuesAreNull = [firstValue isNull];
  for (NSUInteger i = 1; i < values.count; i++) { // Compare all with first.
    if (![firstValue isEqualToDEValue:values[i]]) {
      allValuesEqual = NO;
      break;
    }
  }

  if (allValuesEqual) {
    if (valuesAreNull) {
      nullBlock();
    } else {
      equalBlock(firstValue);
    }
  } else {
    multipleBlock(valuesDict);
  }
}

/**
 GIANT HORRIBLE DETAIL: The ports passed in here are the ports that the row controller knows about.
 These are the base ports of combiner stacks, NOT the ports at the top of the combiner stacks.

 We map the base port ID to the value we get from the top of the combiner stack. So we're handing the row controller
 the correct port values, but mapping them to IDs that aren't always quite right.

 If row controllers knew about the top of stack ports then this wouldn't matter.
 */
- (NSDictionary<NSNumber *, DEValue *> *)_valuesForPorts:(NSArray<DEPortModel *> *)ports
{
  return [[ports indexBy:^(DEPortModel *port) {
    return @(port.identifier);
  }] mapObjects:^(NSNumber *portID, DEPortModel *port, BOOL *stop) {
    DEPortBindingModel *bindings = _portBinding(self->_bindingsByPortID, port.identifier);
    return [self _valueForPort:port bindings:bindings];
  }];
}

- (NSDictionary<NSNumber *, DEPortBindingModel *> *)_bindingsForPorts:(NSArray<DEPortModel *> *)ports
{
  return [[ports indexBy:^(DEPortModel *port) {
    return @(port.identifier);
  }] mapObjects:^(NSNumber *portID, DEPortModel *port, BOOL *stop) {
    return _portBinding(self->_bindingsByPortID, port.identifier);
  }];
}

- (void)_reloadValuesForAttributedTextLayer:(DEPatchInstance *)textLayerPatch
{
  // Reconfigure any value that can change on attributed text based on the selected text range.
  // but don't reflow entirely the inspector

  [self _resetActionHandler];
  [self _insertActionHandlerInResponderChain];

  const auto &attributedPortTags = textAttributedPortTags();

  NSArray<DEPortModel *> *ports = [textLayerPatch.inputs filter:^BOOL(DEPortModel *obj) {
    return attributedPortTags.contains(obj.tag);
  }];

  for (DEPortModel *port in ports) {
    NSResponder<DEInspectorPortRowController> *rowController = [self _rowControllerForIdentifier:port.identifier];
    NSDictionary<NSNumber *, DEValue *> *values = [self _valuesForPorts:rowController.ports];
    [self _processValues:values
      forceMultipleSelection:rowController.rowControllerHandlesMultipleSelection
      onValuesAreEqual:^(DEValue *single) {
        [rowController onValueChange:single];
      }
      onMultiple:^(NSDictionary<NSNumber *, DEValue *> *multiple) {
        // Can't have multiple selection when editing a text field on canvas.
      }
      onNull:^ {
        // Can't have a null value here
      }];
  }
}

- (const IdentifierRowPair)_inspectorPortRow:(DEPortModel *)port atIndexPath:(NSIndexPath *)indexPath
{
  for (auto &kv : _rowFactories) {
    const Predicate &predicate = kv.first;
    if (predicate(port)) {
      const RowControllerFactory &rowControllerFactory = kv.second;
      NSResponder<DEInspectorPortRowController> *rowController = rowControllerFactory();

      // Keep track of which reuse pool this rowController should go back into when it is finished
      _rowControllerReusePools.emplace(rowController, rowControllerFactory._reusePool);

      const DEIdentifier rowID = port.identifier;

      NSArray<DEPortModel *> *ports = @[ port ];
      NSDictionary<NSNumber *, DEPortBindingModel *> *bindings = [self _bindingsForPorts:ports];
      DEInspectorBindingInfoModel *bindingInfo = [[DEInspectorBindingInfoModel alloc]
        initWithBindingsByPortId:bindings
                   bindingsState:self.bindingsState
                     canvasState:self.canvasState
                     isDelegated:ports.firstObject.virtualPortID != DEIdentifierInvalid];

      DEInspectorRow *row = rowController.row;
      if (!port.editorData.hiddenName) {
        row.label = port.name;
      }

      row.labelColor = palette::text(bindingInfo.isBoundToEntirePort, bindingInfo.isDelegated);

      rowController.subportValueDataSource = self;
      rowController.patchInfoDelegate = self;
      rowController.canPublishPortBindings = (_currentInspector != DEInspectorTypeNone);

      DEInspectorColorRowController *colorRowController =
        DESafeCastToClass(rowController, DEInspectorColorRowController);
      if (colorRowController) {
        colorRowController.editor = self.editor;
      }

      rowController.ports = ports;
      [rowController onPortsChange];

      [rowController onValueChange:[self _valueForPort:port bindings:bindings[@(port.identifier)]]];

      rowController.bindingInfo = bindingInfo;

      // Call this after we've set up all the other properties
      rowController.parentLayoutEnabled = _selectedLayersAreAllPartOfLayout;
      [rowController onParentLayoutEnabledChange];

      _rowControllersByPortID.emplace(rowID, rowController);

      return std::make_pair(rowID, row);
    }
  }
  return {DEIdentifierInvalid, nil};
}

- (const IdentifierRowPair)_inspectorPortsRow:(NSArray<DEPortModel *> *)ports atIndexPath:(NSIndexPath *)indexPath
{
  for (auto &kv : _rowFactories) {
    const Predicate &predicate = kv.first;
    DEPortModel *port = ports.firstObject;
    if (predicate(port)) { // All typeInfos for these ports are the same
      const RowControllerFactory &rowControllerFactory = kv.second;
      NSResponder<DEInspectorPortRowController> *rowController = rowControllerFactory();

      // Keep track of which reuse pool this rowController should go back into when it is finished
      _rowControllerReusePools.emplace(rowController, rowControllerFactory._reusePool);

      const DEIdentifier rowID = DEIdentifierCreate();

      NSDictionary<NSNumber *, DEPortBindingModel *> *bindings = [self _bindingsForPorts:ports];
      DEInspectorBindingInfoModel *bindingInfo = [[DEInspectorBindingInfoModel alloc]
        initWithBindingsByPortId:bindings
                   bindingsState:self.bindingsState
                     canvasState:self.canvasState
                     isDelegated:ports.firstObject.virtualPortID != DEIdentifierInvalid];

      DEInspectorRow *row = rowController.row;
      if (!port.editorData.hiddenName) {
        row.label = port.name;
      }

      row.labelColor = palette::text(bindingInfo.isBoundToEntirePort, bindingInfo.isDelegated);

      rowController.subportValueDataSource = self;
      rowController.canPublishPortBindings = (_currentInspector != DEInspectorTypeNone);

      rowController.patchInfoDelegate = self;

      DEInspectorColorRowController *colorRowController =
        DESafeCastToClass(rowController, DEInspectorColorRowController);
      if (colorRowController) {
        colorRowController.editor = self.editor;
      }

      rowController.ports = ports;
      [rowController onPortsChange];

      NSDictionary<NSNumber *, DEValue *> *values = [self _valuesForPorts:ports];
      [self _processValues:values
        forceMultipleSelection:rowController.rowControllerHandlesMultipleSelection
        onValuesAreEqual:^(DEValue *single) {
          [rowController onValueChange:single];
        }
        onMultiple:^(NSDictionary<NSNumber *, DEValue *> *multiple) {
          [rowController onValuesChange:multiple];
        }
        onNull:^{
          [rowController onNullValueChange];
        }];

      rowController.bindingInfo = bindingInfo;

      // Call this after we've set up all the other properties
      rowController.parentLayoutEnabled = _selectedLayersAreAllPartOfLayout;
      [rowController onParentLayoutEnabledChange];

      // Create a map back from each of our ports to this row controller
      for (DEPortModel *p in ports) {
        _multiselectionRowIdsByPortId.emplace(p.identifier, rowID);
      }

      _rowControllersByPortID.emplace(rowID, rowController);

      return std::make_pair(rowID, row);
    }
  }
  return {DEIdentifierInvalid, nil};
}

- (NSString *)inspector:(DEInspectorView *)inspector titleForSectionAtIndex:(NSUInteger)sectionIndex
{
  NSString *title = _sortedCategories[sectionIndex];
  if (title && ![title isEqualToString:@""]) {
    return title;
  }
  return @"";
}

- (NSString *)titleForInspector:(DEInspectorView *)inspector
{
  switch (_currentInspector) {
    case DEInspectorTypeNone:
      return @"";
    case DEInspectorTypeLayer:
      return self.firstSelectedLayerPatch.name ?: @"";
    case DEInspectorDisabled:
      return @"";
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEInspectorType, _currentInspector);
  }
}

- (NSView<DESizable> *)customViewForInspector:(DEInspectorView *)inspector
{
  return _alignmentsView;
}

- (BOOL)inspector:(DEInspectorView *)inspector isExpandedForSectionAtIndex:(NSUInteger)sectionIndex
{
  if (_currentInspector == DEInspectorDisabled) {
    return YES;
  }
  NSString *title = _sortedCategories[sectionIndex];
  if (title.length) {
    return ![DEPreferences.collapsedLayerPortCategories containsObject:title];
  }
  return NO;
}

#pragma mark - DEPreferencesObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[
    kDEPreferenceCollapsedLayerPortCategories,
  ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  if ([preference isEqualToString:kDEPreferenceCollapsedLayerPortCategories]) {
    [_inspectorView setNeedsReconfiguration];
  }
}

- (DEIdentifier)_rowIdForPortId:(DEIdentifier)identifier
{
  __block DEIdentifier retId = identifier;
  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      if (layers.count > 1) {
        // We need to first map the port ID to the row ID and then look the row up by that ID
        auto it = _multiselectionRowIdsByPortId.find(identifier);
        if (it != _multiselectionRowIdsByPortId.end()) {
          retId = it->second;
        }
      }
    }
         container:nil];

  return retId;
}

- (NSResponder<DEInspectorPortRowController> *)_rowControllerForIdentifier:(DEIdentifier)identifier
{
  identifier = [self _rowIdForPortId:identifier];

  auto it = _rowControllersByPortID.find(identifier);
  if (it != _rowControllersByPortID.end()) {
    return it->second;
  }
  return nil;
}

/**
 The inspector has been rebuilt, re-observe the ports so we can update
 values when they change.
 */
- (void)inspectorDidReloadData:(DEInspectorView *)inspector
{
  for (auto &pair : _targetPortsByOverrides) {
    _observedPorts.insert(pair.first);
  }
  for (DEIdentifier identifier : _observedPorts) {
    [_portValuesManager addObserver:self forPort:identifier];
  }

  // Helper Fn to configure the responder chain for a row controller
  const auto configureResponder = [&](NSResponder<DEInspectorRowController> *rowController) {
    DEInspectorRow *row = rowController.row;
    if (row.nextResponder != rowController) {
      rowController.nextResponder = row.nextResponder;
      row.nextResponder = rowController;
    }
  };

  // Make sure we configure our interaction and port row controllers
  for (const auto &pair : _rowControllersByPortID) {
    configureResponder(pair.second);
  }

  [self _insertActionHandlerInResponderChain];

  // Set up the key view loop
  NSMutableArray<NSView *> *keyViews = [NSMutableArray new];
  for (NSArray<DEInspectorRowModel *> *section in _visibleInputPorts) {
    for (DEInspectorRowModel *row in section) {
      [row
        matchPort:^(DEPortModel *port) {
          DEIdentifier identifier = port.identifier;
          if (id<DEInspectorRowController> rowController = [self _rowControllerForIdentifier:identifier]) {
            [keyViews addObjectsFromArray:rowController.keyViews];
          }
        }
        multipleSelection:^(NSArray<DEPortModel *> *ports) {
          DEIdentifier identifier = ports.firstObject.identifier;
          if (id<DEInspectorRowController> rowController = [self _rowControllerForIdentifier:identifier]) {
            [keyViews addObjectsFromArray:rowController.keyViews];
          }
        }
        canvasEditorData:^(DEIdentifier artboardIdentifier, DECanvasEditorPropertyType canvasEditorProperty) {
          DECanvasStateModel *canvasArtboard =
            [self->_editorInterface.modelController.composition findCanvasState:artboardIdentifier];
          DEIdentifier identifier = (canvasArtboard.stateID ^ canvasEditorProperty);
          if (id<DEInspectorRowController> rowController = [self _rowControllerForIdentifier:identifier]) {
            [keyViews addObjectsFromArray:rowController.keyViews];
          }
        }
        decorator:^(DEDecoratorRowType decoratorType) {
          // These cannot become key
        }
        shaderCode:^(DEPatchInstance *patchInstance) {
          // Shader code button doesn't need to be in key view loop
        }];
    }
  }

  NSUInteger i = 0;
  const NSUInteger lastIndex = (keyViews.count - 1);
  for (NSView *keyView in keyViews) {
    if (i < lastIndex) {
      keyView.nextKeyView = keyViews[i + 1];
    }
    i++;
  }
}

/**
 Here we need to recompute stuff that affects how the row looks (bindings, etc).
 */
- (void)inspectorWillReconfigure:(DEInspectorView *)inspector
{
  const auto previousBindingsByPortId = _bindingsByPortID;

  _bindingsByPortID.clear();

  [self _resetActionHandler];

  const DEIdentifier patchID = self.firstSelectedLayerPatch.identifier;
  for (auto &pair : _rowControllersByPortID) {
    const DEIdentifier portID = pair.first;
    DEPortBindingModel *const binding = [self.bindingsState bindingForLayerPort:portID onPatch:patchID];
    if (binding) {
      _bindingsByPortID.emplace(portID, binding);
      if (_observedPorts.count(portID)) {
        // stop observing this port
        _observedPorts.erase(portID);
        [_portValuesManager removeObserver:self forPort:portID];
        auto topPorts = [binding readWriteInfoModel].allPortsRepresentingLayerPort;
        for (DEPortModel *tp in topPorts) {
          _targetPortsByOverrides.emplace(tp.identifier, binding.layerPort);
          [_portValuesManager addObserver:self forPort:tp.identifier];
        }
      }
    } else {
      // No binding
      const auto &it = previousBindingsByPortId.find(portID);
      if (it != previousBindingsByPortId.end()) {
        // Was previously bounded
        auto previousBinding = it->second;
        auto topPorts = [previousBinding readWriteInfoModel].allPortsRepresentingLayerPort;
        for (DEPortModel *tp in topPorts) {
          // Clean up any observers to the removed binding
          _targetPortsByOverrides.erase(tp.identifier);
          [_portValuesManager removeObserver:self forPort:tp.identifier];
        }

        if (!_observedPorts.count(portID)) {
          // Go back to observing the layer port that used to be bounded
          _observedPorts.emplace(portID);
          [_portValuesManager addObserver:self forPort:portID];
        }
      }
    }
  }
}

- (void)inspector:(DEInspectorView *)inspector reconfigureRowWithIdentifier:(DEIdentifier)identifier
{
  // Configure any props here that affect appearance but don't need the inspector to entirely reflow
  NSResponder<DEInspectorPortRowController> *rowController = [self _rowControllerForIdentifier:identifier];
  if (!rowController) {
    return;
  }
  DEInspectorRow *row = rowController.row;
  NSDictionary<NSNumber *, DEPortBindingModel *> *bindings = [self _bindingsForPorts:rowController.ports];
  const BOOL isDelegated = [rowController.ports any:^BOOL(DEPortModel *_Nonnull port) {
    return port.virtualPortID != DEIdentifierInvalid;
  }];
  DEInspectorBindingInfoModel *bindingInfo =
    [[DEInspectorBindingInfoModel alloc] initWithBindingsByPortId:bindings
                                                    bindingsState:self.bindingsState
                                                      canvasState:self.canvasState
                                                      isDelegated:isDelegated];

  NSDictionary<NSNumber *, DEValue *> *values = [self _valuesForPorts:rowController.ports];
  [self _processValues:values
    forceMultipleSelection:rowController.rowControllerHandlesMultipleSelection
    onValuesAreEqual:^(DEValue *single) {
      [rowController onValueChange:single];
    }
    onMultiple:^(NSDictionary<NSNumber *, DEValue *> *multiple) {
      [rowController onValuesChange:multiple];
    }
    onNull:^{
      [rowController onNullValueChange];
    }];

  row.labelColor = palette::text(bindingInfo.isBoundToEntirePort, bindingInfo.isDelegated);
  rowController.bindingInfo = bindingInfo;
}

- (void)inspectorDidReconfigure:(DEInspectorView *)inspector
{
  [self _insertActionHandlerInResponderChain];
}

#pragma mark - DEPortValueObserver

/**
 Terminology:
 override: the "top" port in the combiner stack, the one we should take values from
 target: the "base" port in the combiner stack (or only port if there is no combiner stack). The port that the row
 controller knows about. The port the row controller is mapped to.

 If there is no combiner stack _targetPortsByOverrides contains an entry for the portID as both key and value.
 */
- (void)portValuesManager:(DEPortValuesManager *)manager
       didChangePortValue:(DEValue *)value
        forPortIdentifier:(DEIdentifier)portId
{
  auto overrideIt = _targetPortsByOverrides.find(portId);
  DEIdentifier targetPort = DEIdentifierInvalid;
  if (overrideIt != _targetPortsByOverrides.end()) {
    targetPort = (overrideIt->second).identifier;
  }

  // Check if we have a row for this port and do custom handling if desired.
  id<DEInspectorPortRowController> rowController = [self _rowControllerForIdentifier:targetPort];
  if (rowController) {
    DEPortModel *port = rowController.ports.firstObject;
    __block NSArray<DEPatchInstance *> *selectedLayers;
    [_selection
      matchInstances:^(NSArray<DEPatchInstance *> *layers) {
        selectedLayers = [layers copy];
      }
           container:nil];

    // Check if the port has specific handling.
    BOOL shouldReloadAllData = NO;
    switch (port.tag) {
      case DELayerPortTag::DesignSystem:
        // Update design system selection values
        [self updateDesignSystemForSelection:selectedLayers];

        // Force a reload cause the inspector layout may have changed and need to hide specific ports
        shouldReloadAllData = YES;
        break;

      case DELayerPortTag::FlexLayoutEnabled:
      case DELayerPortTag::PositionType:
        // Other rows depend on these, such as whether X and Y show Auto or a real value, so easiest is just to reload everything.
        shouldReloadAllData = YES;
        break;

      case DELayerPortTag::DesignSystemTextStyle:
        // Update text style system selection values
        [self updateTextStyleForSelection:selectedLayers];
        break;

      default:
        // No-op
        break;
    }

    if (shouldReloadAllData) {
      [self reloadData];
    } else {
      // If we aren't reloading all the data, we should do single/multiple value checks.
      NSDictionary<NSNumber *, DEValue *> *values = [self _valuesForPorts:rowController.ports];
      [self _processValues:values
        forceMultipleSelection:rowController.rowControllerHandlesMultipleSelection
        onValuesAreEqual:^(DEValue *single) {
          [rowController onValueChange:single];
        }
        onMultiple:^(NSDictionary<NSNumber *, DEValue *> *multiple) {
          // For multiple selection we need to update all values to ensure a correct "mixed" state if needed
          [rowController onValuesChange:multiple];
        }
        onNull:^{
          [rowController onNullValueChange];
        }];
    }
  }

  if (self.layerSearchManager.isSearching) {
    [[DEFalcoAnalytics sharedAnalytics] logActionTakenFromLayerSearch:kDELayerSearchUpdatedInspectorPorts];
  }
}

#pragma mark - DEInspectorRowControllerSubportValueDataSource

- (DEValue *)valueToDisplayForPort:(DEPortModel *)port
                             value:(DEValue *)value
                         component:(NSUInteger)component
                    componentCount:(NSUInteger)componentCount
                 multipleSelection:(BOOL)multipleSelection
                   valueIsEditable:(BOOL *)outValueIsEditable
{
  using namespace diamond::engine;

  if (port.tag == LayerPorts::Position) {
    // X and Y aren't editable if our parent has layout and we are relatively positioned.
    // Z (and W if shown) are always editable
    BOOL isEditable = YES;
    if (component < 2) { // If this is X or Y
      DEPatchInstance *layerPatch = [self patchInstanceForPort:port];
      DEPatchContainer *container = self.currentContainer;
      id<DEMainLookup> mainLookup = self.mainLookup;
      if (layerPatch && container && mainLookup) {
        const auto layoutContext = layoutInfoForLayer(layerPatch, container, self.portValuesManager, mainLookup);
        isEditable = [port isEditableWithLayoutSystem:layoutContext.layoutEnabledOnParent
                                 absolutelyPositioned:layoutContext.isAbsolutelyPositionedInLayoutSystem];
      } else {
        isEditable = NO;
      }
    }

    if (outValueIsEditable) {
      *outValueIsEditable = isEditable;
    }

    if (!isEditable) {
      if (multipleSelection) {
        return [DEValue mixedSelectionValueWithComponentCount:componentCount];
      } else {
        return [DEValue origamiControlledValue];
      }
    }
  }

  // Just pass through the value we got if nothing else changed
  return value;
}

#pragma mark - DEInspectorRowControllerPatchInformationDelegate

- (DEPatchInstance *)patchInstanceForPort:(DEPortModel *)portModel
{
  return [self patchInstanceForPortIdentifier:portModel.identifier];
}

- (DEPatchInstance *)patchInstanceForPortIdentifier:(DEIdentifier)portIdentifier
{
  return folly::get_default(_patchesByPortIdentifier, portIdentifier);
}

- (DEValue *)valueForPort:(DEPortModel *)portModel
{
  return [self valueForPort:portModel component:NSNotFound];
}

- (DEValue *)valueForPort:(DEPortModel *)portModel component:(NSUInteger)component
{
  return [self _valueForPort:portModel bindings:nil component:component];
}

- (nullable id<DEMainLookup>)mainLookup
{
  return self.modelController.mainLookup;
}

- (BOOL)isCustomDesignSystem
{
  for (NSNumber *portId in _designSystemValues) {
    DEValue *value = _designSystemValues[portId];
    if (value.stringValue.length > 0) {
      return NO;
    }
  }
  return YES;
}

- (NSArray<DEValue *> *)selectedDesignSystemValues
{
  NSMutableOrderedSet<DEValue *> *values = [NSMutableOrderedSet orderedSet];
  for (NSNumber *portId in _designSystemValues) {
    DEValue *value = _designSystemValues[portId];
    [values addObject:value];
  }

  return [values array];
}

- (NSArray<DEValue *> *)selectedTextStyleValues
{
  if (_textStyleValues.count > 1) {
    NSMutableOrderedSet<DEValue *> *values = [NSMutableOrderedSet orderedSet];

    for (NSNumber *portId in _textStyleValues) {
      DEValue *value = _textStyleValues[portId];
      [values addObject:value];
    }

    return [values array];
  } else if (_textStyleValues.count == 1) {
    NSNumber *portId = [_textStyleValues.allKeys firstObject];
    DEPatchInstance *selectedPatch = [self firstSelectedLayerPatch];
    DEPortModel *portModel = [selectedPatch findInputPort:[portId deIdentifierValue]];
    return [[self _valuesForPorts:@[ portModel ]] allValues];
  } else {
    return @[];
  }
}

- (BOOL)selectedPatchesSupportAspectRatioConstraining
{
  __block BOOL supportsAspectRatio = NO;

  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      supportsAspectRatio = [layers all:^BOOL(DEPatchInstance *_Nonnull obj) {
        return [obj supportsAspectRatioConstraining];
      }];
    }
    container:^(DEPatchContainer *component) {
      supportsAspectRatio = NO;
    }];

  return supportsAspectRatio;
}

- (BOOL)canEditCurrentContainer
{
  return [self.editorInterface canEditCurrentContainer];
}

#pragma mark - Actions

- (void)_resetActionHandler
{
  if (self.nextResponder == _actionHandler) {
    self.nextResponder = _actionHandler.nextResponder;
    _actionHandler = nil;
  }
}

/**
 Ideally we would insert the action handler between self.view and self. However, in 10.10 AppKit changed to have
 -setNextResponder: of self.view forwarded dynamagically to self. So we can't stick something between the view and
 the view controller.

 Instead, we insert the action handler between self and our next responder (which is some view). An alternative
 would be to add a subview to self.view for which we can change the next responder.
 */
- (void)_insertActionHandlerInResponderChain
{
  DEInspectorActionHandler *actionHandler = self.actionHandler;
  if (actionHandler && self.nextResponder != actionHandler) {
    actionHandler.nextResponder = self.nextResponder;
    self.nextResponder = actionHandler;
  }
}

- (void)reloadData
{
  [_inspectorView setNeedsReload];
}

- (void)titlebarStyleChanged:(BOOL)expanded
{
  _inspectorView.titlebarExpanded = expanded;
  [_inspectorView setNeedsReload];
}

- (NSArray<NSNumber *> *)selectedLayerPatchIdentifiers
{
  __block NSMutableArray<NSNumber *> *patchIDs = [NSMutableArray new];
  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      for (DEPatchInstance *layer in layers) {
        [patchIDs addObject:@(layer.identifier)];
      }
    }
         container:nil];
  return patchIDs;
}

#pragma mark - DECanvasAlignmentProtocol

- (void)alignLayersWithAlignmentOperation:(DECanvasAlignmentOperation)operation
{
  [_actionHandler alignLayersWithAlignmentOperation:operation];
}

- (void)didClickDisabledInspector
{
  [_editorInterface.modelController triedToEditCurrentContainerThatCannotBeEdited];
}

#pragma mark - DECurrentContainerProvider

- (DEComposition *)composition
{
  return _editorInterface.modelController.composition;
}

#pragma mark - DEInspectorShaderRowControllerDelegate

- (void)shaderRowControllerDidRequestOpenEditor:(DEPatchInstance *)patchInstance
{
  // Anchor to the Inspector view (stable container) but position at the shader row's location.
  // This prevents the popover from closing when the Inspector rebuilds rows during port updates,
  // while keeping the arrow pointing at the correct position.
  NSView *rowView = _shaderRowController.row;

  // Convert the row's frame to window coordinates, then to inspector view coordinates
  // This ensures we get the correct visible position regardless of scroll state
  CGRect rowFrameInWindow = [rowView convertRect:rowView.bounds toView:nil];
  CGRect rowFrameInInspector = [_inspectorView convertRect:rowFrameInWindow fromView:nil];

  [_editorInterface showPatchEditorPopoverForPatchInstance:patchInstance
                                                  fromView:_inspectorView
                                      showHiddenProperties:NO
                                                      rect:rowFrameInInspector
                                             preferredEdge:NSRectEdgeMaxX];
}

#pragma mark - DEShaderPatchRequestManagerDelegate

- (void)shaderPatchRequestManager:(DEShaderPatchRequestManager *)manager
  didBeginRequestForPatchIdentifier:(DEIdentifier)patchIdentifier
{
  if (_shaderRowController.patchIdentifier == patchIdentifier) {
    _shaderRowController.loading = YES;
  }
}

- (void)shaderPatchRequestManager:(DEShaderPatchRequestManager *)manager
  didEndRequestForPatchIdentifier:(DEIdentifier)patchIdentifier
{
  if (_shaderRowController.patchIdentifier == patchIdentifier) {
    _shaderRowController.loading = NO;
  }
}

@end
