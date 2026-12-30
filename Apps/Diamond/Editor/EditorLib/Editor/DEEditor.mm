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

#import "DEEditor.h"

#import <optional>
#import <utility>
#import <vector>

#import <ComponentLibraryPublishingModel/DEComponentPublishingSystemInfoModel.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DECanvasPropertyValues.h>
#import <EditorLib/DEEditorFocus+AfterDeletion.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEEditorState.h>
#import <EditorLib/DEInsertionModel+Deleting.h>
#import <EditorLib/DEInsertionModel+LayoutMutations.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInsertionModel+Unlinking.h>
#import <EditorLib/DEInsertionModelMainLookup.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPastePatchInfo.h>
#import <EditorLib/DEPasteboardComponentsFetcher.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPatchEditorView+AutoLayout.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+DEAnalytics.h>
#import <EditorLib/DEPatchPasteboard+Utils.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DEValueObservingRenderer.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorUtils/DECoalescedUndoInfo.h>
#import <EditorUtils/DEPatchLayoutCoordinator.h>
#import <EditorUtils/DEPatchToImage.h>
#import <EditorUtils/DEPatchToImagesPerContainer.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEUndoManager.h>
#import <EngineBridge/DEEngineBridge.h>
#import <EngineBridge/DEEngineValueObserverContext.h>
#import <Inspector/DEColorPickerController.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECascadingGlobalVariableState.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentUnlinkInfo.h>
#import <Model/DEComposition.h>
#import <Model/DEComposition+GlobalVariables.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEConnectionModel.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DEGlobalBroadcasterToReceiversState.h>
#import <Model/DELayer.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEModelUpgradeUtils.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchContainer+Selection.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchGraphSearchQuery.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Enumerate.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPasteboard+Serialization.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEPortModel.h>
#import <Model/DERasterizedInfo.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DEValue.h>
#import <Model/DEWirelessBroadcastState.h>
#import <Model/DEWirelessBroadcastState+Container.h>
#import <Model/DEWirelessReceiverOrigin+GlobalVariables.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <DiamondPreferences/DEPreferences.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DREditingLayerInfo.h>
#import <Utils/DDefines.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSError+DEAdditions.h>
#import <Utils/NSSet+DAdditions.h>
#import <Utils/NSString+DUniqueString.h>
#import <diamond/core/didentifier_component_mapping.h>
#import <diamond/foundation/PatchIndexPath.h>
#import <diamond/foundation/defs.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

NSString *const DEEditorErrorDomain = @"com.facebook.origami.deeditor.errors";

/// A path of component instances from the root: each instance and the loop index shown.
using DEPatchPathSegments = std::vector<std::pair<DEIdentifier, NSUInteger>>;

static DEPatchPathSegments _patchPathSegments(DEPatchIndexPathModel *_Nullable path)
{
  DEPatchPathSegments segments;
  if (path) {
    path.enginePatchIndexPath.enumerate([&segments](const diamond::engine::PatchID patchID,
                                                    const diamond::engine::LoopIndex loopIndex,
                                                    const size_t depth) {
      segments.emplace_back(patchID, loopIndex);
      return true;
    });
  }
  return segments;
}

/// This is just a type object that will let us capture the recovery option index
D_FINAL_CLASS
@interface DEErrorRecoveryOptionCapturer : NSObject

@property (nonatomic, readonly, assign) BOOL didAttemptRecovery;
@property (nonatomic, readonly, assign) NSUInteger recoveryOptionIndex;

- (BOOL)attemptRecoveryFromError:(NSError *)error optionIndex:(NSUInteger)recoveryOptionIndex;

@end

@implementation DEErrorRecoveryOptionCapturer

- (BOOL)attemptRecoveryFromError:(NSError *)error optionIndex:(NSUInteger)recoveryOptionIndex
{
  _didAttemptRecovery = YES;
  _recoveryOptionIndex = recoveryOptionIndex;
  return YES;
}

@end

typedef NS_ENUM(NSUInteger, DEEditorErrorCode) {
  DEEditorErrorCodeUnknown = 0,

  DEEditorErrorCodeNilInsertionModel,
};

@interface DEEditor () <DEUndoManagerCoalescedEditDelegate,
                        DEModelControllerDelegate,
                        DEPatchBackStackObserver,
                        DEPasteboardComponentsFetcher,
                        DEDocumentColorProvider>

@end

struct DEEditorGroupedObserverCallbackInfo {
  int openGroupCount = 0;
  DECompositionDiff *_Nullable compositionDiff;
  DEIdentifier currentContainerID;
  DEEditorFocus *_Nullable focus;
  DEIdentifier selectedRenderer;
};

@implementation DEEditor {
  __weak DEModelController *_modelController;

  DEIdentifier _currentContainerID;
  NSUInteger _currentContainerLoopIndex;
  NSUInteger _currentContainerLoopCount;

  DEEditorFocus *_focus;
  DEIdentifier _selectedRenderer;

  NSHashTable<id<DEEditorObserver>> *_observers;

  // Value observing
  NSSet<NSNumber *> *_visibleLoopPorts;
  NSUInteger _visibleLoopIndex;

  // Layer section state
  NSMutableDictionary<NSNumber *, NSSet<NSString *> *> *_expandedSectionIdentifiersByContainerId;

  std::optional<DEEditorGroupedObserverCallbackInfo> _groupedCallbackInfo;

  NSMutableDictionary<NSNumber *, DEExternalComponent *> *_externalComponentByContainerId;

  NSMutableArray<DEComponentUnlinkInfo *> *_componentUnlinkInfos;
}

- (instancetype)initWithModelController:(DEModelController *)modelController
{
  self = [super init];
  if (self) {
    _observers = [NSHashTable weakObjectsHashTable];
    _visibleLoopPorts = [NSSet set];

    _modelController = modelController;
    // It is unfortunate that ModelController has an explicit back-reference like this, but
    // it makes the transition a lot smoother. Eventually ModelController will have no need
    // to access view state such as focus, currentContainer, etc and then we can remove this.
    _modelController.editor = self;

    _displayLink = [DRDisplayLink sharedDisplayLink];

    // When a composition update happens, we might need to respond quickly by updating our
    // currentContainer, focus, selectedRenderer, before other ModelObservers receive the
    // notification and read our un-updated state. To make sure we update first the delegate
    // gets these notifications before observers.
    // We could migrate all modelObservers to be editorObservers instead, then the
    // modelController wouldn't require this special first notification behavior.
    _modelController.delegate = self;

    _undoManager = _modelController.undoManager;
    _undoManager.coalescedEditDelegate = self;

    _patchBackStack = [DEPatchBackStack new];
    [_patchBackStack addObserver:self];

    _expandedSectionIdentifiersByContainerId = [NSMutableDictionary new];

    _externalComponentByContainerId = [NSMutableDictionary new];

    _currentContainerLoopIndex = 0;
    _currentContainerLoopCount = 1;

    if (DEComposition *const composition = _modelController.composition) {
      [self modelController:_modelController didFinishLoadingInitialComposition:composition];
    }

    _componentUnlinkInfos = [NSMutableArray array];
  }
  return self;
}

- (DEModelController *)modelController
{
  return _modelController;
}

- (void)dealloc
{
  [_valueObservingRenderer stopRunning];

  [_patchBackStack removeObserver:self];
}

#pragma mark - Current Container

- (void)setCurrentContainerID:(DEIdentifier)currentContainerID
{
  // We default to observing the same patch as before, but if the old observed patch isn't
  // compatible with the new currentContainer then it will be taken care of in _updateValueObserverContext.
  [self setCurrentContainerID:currentContainerID observingInstance:nil focus:nil selectedRenderer:DEIdentifierInvalid];
}

/**
 The currentContainer is the context that most edits happen. It is either the root or a main component.
 It determines most of the editor UI, such as which patches the Patch Editor shows.
 The engine only sends back dynamic values for the current container. If you'd like to get values for a
 particular instance instead of the default main component renderer, then specify the instance ID here.

 observingInstance then must be either:

 1. If the currentContainer is composition.root then DEIdentifierInvalid is the acceptable parameter. If
 anything else is passed in it will default to DEIdentifierInvalid. The observed values will be from the Viewer.
 2. If currentContainer is a main component then you can use *either* DEIdentifierInvalid for the main
 component or any instance of the main component in the root prototype. If an instance is used then the values
 will come from that instance in the Viewer. If DEIdentifierInvalid / main component is used then the values
 will come from that main component in Canvas (which uses default values for input ports).
 3. DEIdentifierInvalid is always allowed for observing default, which is Viewer root or Main Component.
 */
- (void)setCurrentContainerID:(DEIdentifier)currentContainerID
            observingInstance:(nullable DEPatchIndexPathModel *)observingInstance
                        focus:(nullable DEEditorFocus *)focus
             selectedRenderer:(DEIdentifier)selectedRenderer
{
  DEReportMustFixIfNotMainThread();
  if (_currentContainerID == currentContainerID &&
      _instanceToObserveValuesOf.legacyPatchID == observingInstance.legacyPatchID &&
      _instanceToObserveValuesOf.lastLoopIndex == observingInstance.lastLoopIndex &&
      _selectedRenderer == selectedRenderer) {
    return;
  }

  const int32_t marker = QPLOrigamiStudioModule.CHANGE_CONTAINER;
  QPLMarkerStart(marker, kQPLDefaultInstanceKey);

  [DRunLoopObserver performOnNextRunloop:^{
    QPLMarkerEnd(marker, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);
  }];

  [self _updateObservableStateAndNotifyObservers:^{
    const BOOL settingRootForFirstTime = self->_currentContainerID == 0;

    self->_currentContainerID = currentContainerID;

    // update observer state when changing patches or observing patch
    self->_instanceToObserveValuesOf = observingInstance;
    [self _updateValueObserverContext];

    // If we switch to a new container we should validate our focus / canvasState so we aren't left
    // in a world where a canvas state that's no longer in context is the active state!
    [self restoreBackToPreviousIfValidFocus:focus selectedRenderer:selectedRenderer];

    if (!settingRootForFirstTime) {
      // manage component unlink banner
      [self popCurrentContainerToIdentifier:currentContainerID];
    }
  }];
}

- (DEIdentifier)currentContainerID
{
  return _currentContainerID;
}

- (nullable DEPatchContainer *)currentContainer
{
  return [self findContainerInCurrentPatchStackWithID:_currentContainerID];
}

- (BOOL)canEditModelInCurrentContainer
{
  return self.currentContainer.isLocalComponent || self.currentContainer.isRoot;
}

- (nullable DEPatchContainer *)findContainerInCurrentPatchStackWithID:(DEIdentifier)identifier
{
  DEPatchContainer *container = [_modelController.composition findContainer:identifier];
  if (container) {
    return container;
  }

  DEExternalComponent *externalComponent = [self _findExternalComponentInCurrentPatchStackWithID:identifier];
  if (externalComponent) {
    DEComponentAndValues *componentAndValues = externalComponent.container;
    if (componentAndValues) {
      container = componentAndValues.component;
    }
  }
  return container;
}

- (void)popCurrentContainerToIdentifier:(DEIdentifier)identifier
{
  // Make sure that the container to pop to exists in the composition.
  DEPatchContainer *container = [_modelController.editor findContainerInCurrentPatchStackWithID:identifier];
  if (!container) {
    DEReportMustFix(@"Unable to find container %llu to pop to in patch stack.", identifier);
    return;
  }

  // Pop to the identifier and update to the new top of the stack.
  [_patchBackStack storeCurrentFocusForTopContainer:self.focus];
  [_patchBackStack storeCurrentPatchGraphSearchQueryForTopContainer:[_delegate patchGraphSearchQuery]];
  [_patchBackStack popToContainerMainID:identifier];

  // notify view controller if we need to show unlink banner
  [self handleComponentUnlinkBannerForContainer:container];
}

// notify view controller if we need to show unlink banner
- (void)handleComponentUnlinkBannerForContainer:(DEPatchContainer *)container
{
  [self removeItemsFromUnlinkInfoCollectionAfterContainer:container];

  [self.delegate didPopBackToContainer:container];
}

- (void)removeItemsFromUnlinkInfoCollectionAfterContainer:(DEPatchContainer *)container
{
  if (container.isRoot) {
    [_componentUnlinkInfos removeAllObjects];
    return;
  }

  DEComponentUnlinkInfo *infoToRemove = [_componentUnlinkInfos
    de_firstObjectPassingTest:^BOOL(DEComponentUnlinkInfo *_Nonnull object, NSUInteger idx, BOOL *stop) {
      return object.containerToUnlinkIn.identifier == container.identifier;
    }];
  if (!infoToRemove) {
    // If the user used the navigation menu to navigate, then the passed container is a local component and we need to use the editorData.
    infoToRemove = [_componentUnlinkInfos
      de_firstObjectPassingTest:^BOOL(DEComponentUnlinkInfo *_Nonnull object, NSUInteger idx, BOOL *stop) {
        return [container.editorData.unlinkedPrototype isEqualToString:object.containerToUnlinkIn.prototype];
      }];
  }
  if (infoToRemove) {
    NSUInteger startIndex = [_componentUnlinkInfos indexOfObject:infoToRemove];
    [_componentUnlinkInfos removeObjectsInRange:NSMakeRange(startIndex, _componentUnlinkInfos.count - startIndex)];
  }
}

- (BOOL)canExitCurrentContainerGroup
{
  return _patchBackStack.canPop;
}

- (void)exitComponent
{
  if (!self.canExitCurrentContainerGroup) {
    return;
  }

  [_patchBackStack storeCurrentFocusForTopContainer:self.focus];
  [_patchBackStack storeCurrentPatchGraphSearchQueryForTopContainer:[_delegate patchGraphSearchQuery]];
  [_patchBackStack pop];

  // notify view controller if we need to show unlink banner
  [self handleComponentUnlinkBannerForContainer:self.currentContainer];
}

- (void)countPatchesAndLayersForIds:(NSArray<NSNumber *> *)patches
                     numberOfLayers:(NSUInteger *)numberOfLayers
                    numberOfPatches:(NSUInteger *)numberOfPatches
{
  NSMutableArray<DEPatchInstance *> *patchInstances = [NSMutableArray array];
  DEPatchGraph *patchGraph = self.currentContainer.patchGraph;
  for (NSNumber *patchID in patches) {
    if (DEPatchInstance *instance = [patchGraph findPatchWithIdentifier:patchID.deIdentifierValue]) {
      [patchInstances addObject:instance];
    }
  }
  [self countPatchesAndLayersForInstances:patchInstances.copy
                           numberOfLayers:numberOfLayers
                          numberOfPatches:numberOfPatches];
}

- (void)countPatchesAndLayersForInstances:(NSArray<DEPatchInstance *> *)patches
                           numberOfLayers:(NSUInteger *)numberOfLayers
                          numberOfPatches:(NSUInteger *)numberOfPatches
{
  *numberOfLayers = 0;
  *numberOfPatches = 0;
  for (DEPatchInstance *patch in patches) {
    if (patch.type == DEPatchTypeLayer) {
      *numberOfLayers += 1;
    } else {
      *numberOfPatches += 1;
    }
  }
}

- (NSInteger)allowedPortCountChangeOnPatch:(DEPatchInstance *)instance desiredPortChange:(NSInteger)desiredPorts
{
  BOOL (^hasConnection)(DEPortModel *, BOOL isInput) = ^BOOL(DEPortModel *port, BOOL isInput) {
    if (isInput) {
      // Inputs only have a single connection so we can just check for nil
      return [self.currentContainer findConnectionToInputPort:port.identifier] != nil;
    } else {
      // We can't check for nil here as this can return an empty array since outputs have multiple connections
      return [self.currentContainer findConnectionsFromOutputPort:port.identifier].count > 0;
    }
  };

  __block NSInteger minPortCount = defaultPortCountMin;
  NSInteger maxPortCount = defaultPortCountMax;
  BOOL isInput = NO;
  if (instance.hasInputCountVariance) {
    minPortCount = instance.editorData.inputCountMin ?: minPortCount;
    maxPortCount = instance.editorData.inputCountMax ?: maxPortCount;
    isInput = YES;
  } else if (instance.hasOutputCountVariance) {
    minPortCount = instance.editorData.outputCountMin ?: minPortCount;
    maxPortCount = instance.editorData.outputCountMax ?: maxPortCount;
    isInput = NO;
  } else {
    DEReportMustFix(
      @"%@ Does not support type variance. This is likely a developer error, please check why you want to change the ports on this patch",
      instance);
    return 0;
  }

  // Prevent breaking existing connections when changing port count by stopping at last connection, if any.
  [instance.variantPorts
    enumerateObjectsWithOptions:NSEnumerationReverse
                     usingBlock:^(DEPortModel *_Nonnull port, NSUInteger idx, BOOL *_Nonnull stop) {
                       const auto portCount = (idx + 1);
                       *stop = portCount <= minPortCount;
                       if (*stop) {
                         return;
                       }
                       if (hasConnection(port, isInput)) {
                         minPortCount = portCount;
                         *stop = YES;
                       }
                     }];

  return std::max(std::min(desiredPorts, maxPortCount), minPortCount);
}

- (void)selectAndEnterContainer:(DEPatchContainer *)container
                      withFocus:(DEEditorFocus *)focus
               selectedRenderer:(DEIdentifier)selectedRenderer
{
  // Store current focus on top container before switching.
  [_patchBackStack storeCurrentFocusForTopContainer:self.focus];
  [_patchBackStack storeCurrentPatchGraphSearchQueryForTopContainer:[_delegate patchGraphSearchQuery]];

  // Update the patch back state to this container.
  [_patchBackStack resetToContainerMainID:container.identifier selectedRendererID:selectedRenderer];

  if (container.identifier != self.modelController.composition.root.identifier) {
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchGroupEntered
                                             userInfo:container.analyticsInfo];
    [[DEFalcoAnalytics sharedAnalytics] logPatchGroupEntered:container.analyticsPatchContainerPrototype
                                                        name:container.analyticsPatchContainerName
                                                        type:container.analyticsPatchContainerType
                                               containerType:self.currentContainer.containerType
                                           unlinkedPrototype:container.analyticsPatchContainerUnlinkedPrototype];
  }
}

- (void)_editMainComponentAndPushOnStack:(DEPatchContainer *)mainComponent
                       observingInstance:(DEIdentifier)observingInstance
{
  DEExternalComponent *externalComponent =
    [self findExternalComponentInCurrentPatchStackWithPrototype:mainComponent.prototype];
  if (externalComponent) {
    [self didEnterPatch:observingInstance externalComponent:externalComponent];
  }

  // Store current focus on top container before switching.
  [_patchBackStack storeCurrentFocusForTopContainer:self.focus];
  [_patchBackStack storeCurrentPatchGraphSearchQueryForTopContainer:[_delegate patchGraphSearchQuery]];

  if (observingInstance == DEIdentifierInvalid) {
    // Not an instance, so switch to a main.
    [_patchBackStack resetToContainerMainID:mainComponent.identifier
                         selectedRendererID:mainComponent.editorData.canvasEditorData.identifier];
  } else {
    // An instance, so enter the instance in the current container.
    const NSUInteger loopCount = [self.modelController patchLoopCount:observingInstance];
    [_patchBackStack pushContainerMainID:mainComponent.identifier
                     containerInstanceID:observingInstance
                               loopCount:loopCount];
  }

  DEPatchContainer *container = [_modelController.editor findContainerInCurrentPatchStackWithID:observingInstance];
  [self.delegate didPopBackToContainer:container];
}

- (void)editMainComponentAndPushOnStack:(DEPatchContainer *)mainComponent
                      observingInstance:(DEIdentifier)observingInstance
{
  [self _editMainComponentAndPushOnStack:mainComponent observingInstance:observingInstance];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchGroupEntered
                                           userInfo:mainComponent.analyticsInfo];
  [[DEFalcoAnalytics sharedAnalytics] logPatchGroupEntered:mainComponent.analyticsPatchContainerPrototype
                                                      name:mainComponent.analyticsPatchContainerName
                                                      type:mainComponent.analyticsPatchContainerType
                                             containerType:self.currentContainer.containerType
                                         unlinkedPrototype:mainComponent.analyticsPatchContainerUnlinkedPrototype];
}

- (DEIdentifier)showPatches:(NSArray<NSNumber *> *)patches
                inContainer:(DEPatchContainer *)container
               instancePath:(nullable DEPatchIndexPathModel *)instancePath
{
  DEReportMustFixIfNotMainThread();
  const DEPatchPathSegments requested = _patchPathSegments(instancePath);
  if (requested.empty()) {
    [self _enterMainOfContainer:container];
  } else if (const DEIdentifier pendingInstance = [self _enterInstancePath:requested]) {
    return pendingInstance;
  }
  [self _selectAndRevealPatches:patches];
  return DEIdentifierInvalid;
}

- (void)_enterMainOfContainer:(DEPatchContainer *)container
{
  if (!container.isRoot) {
    [self editMainComponentAndPushOnStack:container observingInstance:DEIdentifierInvalid];
    return;
  }
  // Leaving a component, its renderer is not one of the root's, so the root falls back to a valid one.
  const DEIdentifier rootRenderer = self.currentContainer.isRoot ? self.selectedRenderer : DEIdentifierInvalid;
  [self selectAndEnterContainer:container withFocus:self.focus selectedRenderer:rootRenderer];
}

/// Enters `requested` from the root, keeping the part of the current stack that matches it. Returns the first instance
/// whose loop index cannot be applied yet, or DEIdentifierInvalid.
- (DEIdentifier)_enterInstancePath:(const DEPatchPathSegments &)requested
{
  DEPatchContainer *const root = _modelController.composition.root;
  const BOOL startsAtRoot = _patchBackStack.baseContainerID == root.identifier;
  const DEPatchPathSegments current =
    startsAtRoot ? _patchPathSegments(_patchBackStack.topObservedInstancePath) : DEPatchPathSegments {};
  size_t common = 0;
  while (common < current.size() && common < requested.size() && current[common] == requested[common]) {
    common++;
  }
  if (!startsAtRoot || (common == 0 && !current.empty())) {
    [self _enterMainOfContainer:root];
  } else {
    for (size_t level = current.size(); level > common; level--) {
      [self exitComponent];
    }
  }

  for (size_t level = common; level < requested.size(); level++) {
    const auto &[instanceID, loopIndex] = requested[level];
    DEPatchInstance *const instance = [self.currentContainer findPatchWithIdentifier:instanceID];
    DEPatchContainer *const mainComponent = instance ? [self _mainComponentOfInstance:instance] : nil;
    if (!mainComponent) {
      DEReportMustFix(@"Instance %llu of the path to show is not a component instance in container %llu.",
                      instanceID,
                      self.currentContainerID);
      return instanceID;
    }
    // Loop counts are known only for the instances of the container the engine last reported, the one shown.
    if (loopIndex > 0 && loopIndex >= [_modelController patchLoopCount:instanceID]) {
      return instanceID;
    }
    [self editMainComponentAndPushOnStack:mainComponent observingInstance:instanceID];
    if (loopIndex > 0) {
      [_patchBackStack changeToLoopIndex:loopIndex];
    }
  }
  return DEIdentifierInvalid;
}

- (nullable DEPatchContainer *)_mainComponentOfInstance:(DEPatchInstance *)instance
{
  if (instance.isLocalComponent) {
    return [_modelController.composition documentComponentWithPrototype:instance.prototype];
  }
  return [self findExternalComponentInCurrentPatchStackWithPrototype:instance.prototype].container.component;
}

- (void)_selectAndRevealPatches:(NSArray<NSNumber *> *)patches
{
  DEPatchContainer *const container = self.currentContainer;
  NSArray<DEPatchInstance *> *const instances = [patches map:^id _Nullable(NSNumber *patch) {
    return [container findPatchWithIdentifier:patch.deIdentifierValue];
  }];
  NSArray<NSNumber *> *const layers = [[instances filter:^BOOL(DEPatchInstance *instance) {
    return instance.isLayer;
  }] map:^id(DEPatchInstance *instance) {
    return @(instance.identifier);
  }];
  DEEditorFocus *focus = [self.focus emptySelectionWithSameResponder];
  if (patches.count > 0) {
    focus =
      layers.count == instances.count ? [DEEditorFocus layerPatches:patches] : [DEEditorFocus graphPatches:patches];
  }
  [self setFocus:focus andSelectedRenderer:[self _rendererForLayers:layers]];
  [_delegate editor:self revealPatches:patches];
}

/// The artboard (canvas state) holding the first of `layers` that is in one, else the current renderer.
- (DEIdentifier)_rendererForLayers:(NSArray<NSNumber *> *)layers
{
  NSDictionary<NSNumber *, DECanvasStateModel *> *const statesByPatch =
    [_modelController.composition.canvasStates indexBy:^id<NSCopying>(DECanvasStateModel *state) {
      return @(state.patchID);
    }];
  DELayerHierarchy *const hierarchy = self.currentContainer.layerHierarchy;
  for (NSNumber *layer in layers) {
    for (DEIdentifier ancestor = layer.deIdentifierValue; ancestor != DEIdentifierInvalid;
         ancestor = [hierarchy findParentOfLayerWithIdentifier:ancestor].identifier) {
      if (DECanvasStateModel *const state = statesByPatch[@(ancestor)]) {
        return state.stateID;
      }
    }
  }
  return self.selectedRenderer;
}

- (void)didEnterPatch:(DEIdentifier)patch externalComponent:(DEExternalComponent *)externalComponent
{
  _externalComponentByContainerId[@(externalComponent.container.component.identifier)] = externalComponent;

  // save instance and component if user unlinks
  DEComponentInstance *compInstance = [self.currentContainer findPatchWithIdentifier:patch];
  DEComponentUnlinkInfo *unlinkInfo = [[DEComponentUnlinkInfo alloc] initWithInstance:compInstance
                                                                  containerToUnlinkIn:self.currentContainer];
  [_componentUnlinkInfos addObject:unlinkInfo];
}

- (DEExternalComponent *)_externalComponentForIdentifier:(DEIdentifier)identifier
{
  return [_externalComponentByContainerId objectForKey:@(identifier)];
}

#pragma mark - DEPatchBackStackObserver

- (void)patchBackStackUpdated:(DEPatchBackStack *)stack
{
  const DEIdentifier topContainerID = stack.topContainerID;

  // Just confirm that we can find the container before switching to it.
  if ([self findContainerInCurrentPatchStackWithID:topContainerID] == nil) {
    DEReportMustFix(@"Unable to find container %llu for top of patch stack.", topContainerID);
    return;
  }

  [self _updateObservableStateAndNotifyObservers:^{
    if (_currentContainerID != topContainerID) {
      [self.delegate editorChangedPatchGraphSearchQuery:self];
    }

    [self setCurrentContainerID:topContainerID
              observingInstance:stack.topObservedInstancePath
                          focus:stack.topFocus
               selectedRenderer:stack.topRendererID];

    // We have to let the editor delegate know when the loop index or loop count changes
    // because the container may not change at the same time and it will not know.
    const NSUInteger containerLoopIndex = stack.topLoopIndex;
    const NSUInteger containerLoopCount = stack.topLoopCount;
    if (self->_currentContainerLoopIndex != containerLoopIndex ||
        self->_currentContainerLoopCount != containerLoopCount) {
      self->_currentContainerLoopIndex = containerLoopIndex;
      self->_currentContainerLoopCount = containerLoopCount;

      [self.delegate editorChangedContainerLoopIndexOrCount:self];
    }
  }];
}

#pragma mark - Value Observing

- (void)setVisibleLoopPorts:(NSSet *)ports
{
  _visibleLoopPorts = [ports copy];
  [self _updateValueObserverContext];
}

- (void)setVisibleLoopIndex:(NSUInteger)loopIndex
{
  _visibleLoopIndex = loopIndex;
  [self _updateValueObserverContext];
}

- (void)_updateValueObserverContext
{
  // Start with the previous evaluatorID so that we will continue to use the same
  // Evaluator for nested instances. This will start as DEViewerEvaluator.
  DEIdentifier evaluatorID = self.valueObserverContext ? self.valueObserverContext.evaluatorID : DEViewerEvaluator;

  // Validate our Evaluator and observed instance.
  DEPatchContainer *currentContainer = self.currentContainer;
  if (!currentContainer.isRoot) {
    if (_instanceToObserveValuesOf.legacyPatchID == DEIdentifierInvalid) {
      // We are inside a component but not inspecting an instance, so we are observing
      // the main and should set our Evaluator to this.
      evaluatorID = self.currentContainer.identifier;
    } else {
      // We are inside a component and inspecting an instance, so we must have come
      // here through the root or a main component, so we do not want to change our
      // evaluatorID. Nothing to do here!
    }
  } else {
    // We are not in a component, so we must be in the root. Use the viewer evaluator.
    evaluatorID = DEViewerEvaluator;
    // Root is always a main, so no instance to observe.
    _instanceToObserveValuesOf = nil;
  }

  if (!self.valueObserverContext || evaluatorID != self.valueObserverContext.evaluatorID) {
    // If we are changing which Evaluator we are observing then we need
    // to find the correct Evaluator to observe.
    [self.valueObservingRenderer stopRunning];

    _valueObservingRenderer = [[DEValueObservingRenderer alloc] initWithEvaluatorID:evaluatorID
                                                                    modelController:self.modelController];
    self.valueObservingRenderer.paused = self.valueObservingPaused;
    [self.valueObservingRenderer startRunning:self.displayLink];
  }

  self.valueObservingRenderer.valueObserverContext =
    [[DEEngineValueObserverContext alloc] initWithFullLoopPorts:_visibleLoopPorts
                                                      loopIndex:_visibleLoopIndex
                                                   instancePath:_instanceToObserveValuesOf
                                                    evaluatorID:evaluatorID
                                                    containerID:self.currentContainerID];
}

- (void)setValueObservingPaused:(BOOL)valueObservingPaused
{
  _valueObservingPaused = valueObservingPaused;
  self.valueObservingRenderer.paused = valueObservingPaused;
}

- (DEEngineValueObserverContext *)valueObserverContext
{
  return self.valueObservingRenderer.valueObserverContext;
}

#pragma mark - Insertion Models

- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
            priorityRenderer:(nullable DRRenderer *)priorityRenderer
                       error:(NSError **_Nullable)outError
{
  if (![_delegate editorCanEditCurrentContainer:self]) {
    NSBeep();
    return NO;
  }
  if (insertionModel == nil) {
    DEReportWarning(@"Attempted to insert nil insertion model. No-op.");
    if (outError) {
      *outError = [NSError
        errorWithDomain:DEEditorErrorDomain
                   code:DEEditorErrorCodeNilInsertionModel
               userInfo:@{
                 NSLocalizedFailureReasonErrorKey : NSLocalizedString(@"Attempted to insert nil insertion model.", nil)
               }];
    }
    return NO;
  }

  __block BOOL success = NO;
  // All changes from a single insertion model, including the composition diff and focus changes should all be in one observer notification
  [self _updateObservableStateAndNotifyObservers:^{
    success = [self.modelController insertInsertionModel:insertionModel
                                        priorityRenderer:priorityRenderer
                                                   error:outError];
    if (success) {
      if (insertionModel.focus) {
        if (!self.delegate || [self.delegate editor:self shouldChangeFocusAfterMutations:insertionModel.focus]) {
          [self setFocus:insertionModel.focus];
        }
      }
      if (insertionModel.canvasState != DEIdentifierInvalid) {
        [self setSelectedRenderer:insertionModel.canvasState];
      }
    }
  }];

  return success;
}

- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
{
  return [self insertInsertionModel:insertionModel priorityRenderer:nil error:nil];
}

- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
            priorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  return [self insertInsertionModel:insertionModel priorityRenderer:priorityRenderer error:nil];
}

- (nullable DEInsertionModel *)rootInsertionModel
{
  return [self.modelController insertionModelForRootWithCurrentFocus:self.focus];
}

- (nullable DEInsertionModel *)currentContainerInsertionModel
{
  return [self.modelController insertionModelForContainer:self.currentContainerID currentFocus:self.focus];
}

- (void)setSmartLayout:(BOOL)enabled
             onGroupLayer:(DEPatchInstance *)groupLayer
        portValuesManager:(DEPortValuesManager *_Nonnull __strong *_Nonnull)portValuesManager
  propertyValuesInterface:(id<DECanvasPropertyValuesInterface>)propertyValuesInterface
            bindingsState:(DEPortBindingsState *)bindingsState
{
  static NSArray *portTags = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    portTags = @[
      @(diamond::engine::LayerPorts::FlexDirection),
      @(diamond::engine::LayerPorts::FlexAlignItems),
      @(diamond::engine::LayerPorts::FlexPadding),
      @(diamond::engine::LayerPorts::FlexSpacing)
    ];
  });
  if (enabled &&
      ![self _portsValuesAreDefaultsInGroupLayer:groupLayer
                                forPortsWithTags:portTags
                               portValuesManager:portValuesManager]) {
    // We don't want to apply smart flex layout if values were modified
    DEValue *value = [DEValue valueWithBool:enabled];
    DEPortModel *port = [groupLayer findInputPortWithTag:diamond::engine::LayerPorts::FlexLayoutEnabled];
    [*portValuesManager writeValue:value forPort:port.identifier];
    return;
  }
  DEInsertionModel *insertionModel =
    [self.currentContainerInsertionModel smartLayout:enabled
                                             onGroup:groupLayer
                             propertyValuesInterface:(id<DECanvasPropertyValuesInterface>)propertyValuesInterface
                                       bindingsState:bindingsState
                                    allowSizeUpdates:NO];

  [self insertInsertionModel:insertionModel];
}

// Checks in the set of patches if they contain bindings or if they are being used by another patch like interaction
// If so, it will ask users if they want to continue, as this operation is now destructive and those bindings will be lost and interactions would go to 'invalid' layer.
- (BOOL)_shouldContinueWithLayerReplacement:(NSSet<NSNumber *> *)patches
                              bindingsState:(DEPortBindingsState *)bindingsState
                                     values:(DIdentifierDictionary<DEValue *> *)values
{
  const BOOL containsBindings = [patches any:^BOOL(NSNumber *object) {
    auto bindings = [bindingsState bindingsForLayerPatch:object.deIdentifierValue];
    return (bindings.count > 0);
  }];

  __block BOOL containsInteractions = NO;
  [values enumerateObjects:^(DEIdentifier identifier, DEValue *_Nonnull value, BOOL *_Nonnull stop) {
    const auto portID = value.identifierValue;
    if (portID != DEIdentifierInvalid) {
      if ([patches containsObject:@(portID)]) {
        containsInteractions = YES;
        *stop = YES;
      }
    }
  }];

  if (containsBindings || containsInteractions) {
    NSString *warningDescription = NSLocalizedString(
      @"The selected layer hierarchy contains bindings or interactions associated. If you continue with the rasterization those patches would be lost.",
      nil);
    NSError *recoverableError =
      [NSError errorWithDomain:DEModelControllerErrorDomain
                          code:0
                      userInfo:@{
                        NSLocalizedDescriptionKey : warningDescription,
                        NSLocalizedRecoverySuggestionErrorKey : NSLocalizedString(@"Do you want to continue?", nil),
                        NSLocalizedRecoveryOptionsErrorKey :
                          @[ NSLocalizedString(@"Continue", nil), NSLocalizedString(@"Cancel", nil) ],
                      }];

    NSUInteger selectedOption = [self presentRecoverableErrorModally:recoverableError];

    // If the user doesn't select continue as an option, we just stop the process.
    if (selectedOption != 0) {
      return NO;
    }
  }

  return YES;
}

- (DPair<DEPatchContainer *, DEPatchInstance *> *)_updateContainer:(DEPatchContainer *)container
                                                  byReplacingLayer:(DEPatchInstance *)patch
                                              withProspectiveImage:(DEProspectiveResource *)imageResource
                                     avoidCheckingIfReplaceIsValid:(BOOL)avoidCheck
                                                     bindingsState:(DEPortBindingsState *)bindingsState
{
  const DEIdentifier layerID = patch.identifier;

  // First we get a PasteInfo that we're going to serialize.
  DEPatchPasteboard *info =
    [DEPatchPasteboard patchPasteboardFromSelection:[NSSet setWithArray:@[ @(layerID) ]]
                                  componentsFetcher:self
                                    resourceManager:self.modelController.resourceManager
                                    portValueReader:self.modelController.portValuesManager
                                       staticValues:self.modelController.portValuesManager.staticPortValues];

  // We strip resources from the pasteboard, as we would keep them with the same id inside the bundle
  // For that we just need to keep a hold of the opaques.
  // This list will be used by the resources cleanup method to determine these are still being used.
  NSSet *resourceSet = [info.resources mapToSet:^id(DEResourceInfo *object) {
    return @(object.opaque);
  }];

  info = [[DEPatchPasteboard alloc] initWithGraph:info.graph
                                        hierarchy:info.hierarchy
                                           values:info.values
                                        resources:nil
                               resourcesCachePath:info.resourcesCachePath
                               externalComponents:info.externalComponents
                               documentComponents:info.documentComponents];

  NSData *data = [info serializedData];

  // We need to get additional children from this layer, since those patches have to be deleted too along with the current patch.
  auto layerHierarchy = container.layerHierarchy;
  DELayer *layer = [layerHierarchy find:layerID];
  DELayerHierarchy *selectedLayerHierarchy = [DELayerHierarchy newWithRoot:layer];
  auto otherPatches = [selectedLayerHierarchy identifierSet];

  // If the caller is sure this is a safe operation it can be skipped.
  if (avoidCheck) {
    // Check if any of the layers in the hierarchy has any bindings or interactions.
    const BOOL shouldContinue =
      [self _shouldContinueWithLayerReplacement:otherPatches
                                  bindingsState:bindingsState
                                         values:self.modelController.portValuesManager.staticPortValues];

    if (!shouldContinue) {
      return nil;
    }
  }

  // Create an image layer to replace the current selected layer.
  auto mainImage = [self.modelController.patchLibrary defaultMainForPrototype:DEPatchPrototypeImageLayer];
  DELibraryInstance imageInstance = [mainImage newUniqueInstance];

  DEPatchInstance *instance = imageInstance.instance;
  // Store the old information in editor data so this operation can be reversed
  // and also set the name to the old patch to make it easier to recognize.
  imageInstance.instance = [[instance
    modelByApplyingEditorData:[instance.editorData
                                withRasterizedHierarchy:[[DERasterizedInfo alloc]
                                                                  initWithData:data
                                                          resourcesIdentifiers:resourceSet
                                                                       version:diamond::engine::rasterizerVersion]]]
    modelByChangingName:patch.name];

  // Swap the patches.
  auto updatedContainer = [container modelByReplacingPatch:patch
                                                 withPatch:imageInstance.instance
                                       brokeAnyConnections:nil];

  // Remove children hierarchy.
  NSSet<NSNumber *> *deletedPatchIDsSet = nil;
  updatedContainer = [updatedContainer modelByDeletingPatchesWithIdentifiers:otherPatches.allObjects
                                                       outDeletedIdentifiers:&deletedPatchIDsSet];

  return [DPair newWithFirst:updatedContainer second:imageInstance.instance];
}

static DEPatchContainer *findProperContainer(DEInsertionModel *insertionModel, DEPatchContainer *container)
{
  if (container.isRoot) {
    return insertionModel.patch;
  }

  auto components = insertionModel.changedComponents;
  if (!components) {
    return container;
  }

  auto component = [components objectForKey:container.prototype];
  return component ?: container;
}

// Note: This is a private method that should never be made public, as its name states, this only returns a partial insertion model
// we still need to upload the image to the engine, and this method is not meant to do that.
- (nullable DEInsertionModel *)_incompleteInsertionModel:(DEInsertionModel *)insertionModel
                                        byReplacingLayer:(DEPatchInstance *)patch
                                    withProspectiveImage:(DEProspectiveResource *)imageResource
                                             onContainer:(DEPatchContainer *)container
                           avoidCheckingIfReplaceIsValid:(BOOL)wantsToAvoidCheck
                                 propertyValuesInterface:(id<DECanvasPropertyValuesInterface>)propertyValuesInterface
                                           bindingsState:(DEPortBindingsState *)bindingsState
{
  BOOL avoidCheck = wantsToAvoidCheck;
  // We can't do the safety checks if the container is not the current container
  // because for that case we don't have the correct bindings state.
  if (!wantsToAvoidCheck && container.identifier != self.currentContainer.identifier) {
    avoidCheck = YES;
    DEReportMustFix(
      @"The operation you're trying to do might not be safe, this method currently cannot do safety checks outside the current container.\nYou'll need to refactor this method to accept multiple bindings states or compute them on the fly. Sorry pal.");
  }

  // This process can be an accumulaton of edits (replacements)
  // therefore we need to use the container in which we already applied any previous changes.
  // this usually comes from the insertion model.
  auto properContainer = findProperContainer(insertionModel, container);

  auto pairContainerInstance = [self _updateContainer:properContainer
                                     byReplacingLayer:patch
                                 withProspectiveImage:imageResource
                        avoidCheckingIfReplaceIsValid:avoidCheck
                                        bindingsState:bindingsState];

  DEPatchContainer *newContainer = pairContainerInstance.first;
  DEPatchInstance *imageInstance = pairContainerInstance.second;
  DEInsertionModel *resultInsertionModel;

  if (container.isRoot) {
    resultInsertionModel = [insertionModel insertionModelWithPatch:newContainer];
  } else {
    NSMutableDictionary<NSString *, DEComponent *> *changedComponents;
    if (insertionModel.changedComponents) {
      changedComponents = [insertionModel.changedComponents mutableCopy];
    } else {
      changedComponents = [NSMutableDictionary dictionary];
    }

    [changedComponents setObject:static_cast<DEComponent *>(newContainer) forKey:newContainer.prototype];
    resultInsertionModel = [insertionModel insertionModelWithChangedComponents:changedComponents];
  }

  // Values are all "lumped" for the root and document components so we can process them exactly the same.
  const DEIdentifier layerID = patch.identifier;

  // Now get the size and position affecting properties from the old layer and set those same values onto the new layer.
  NSDictionary *_Nullable (^valueEntryFrom)(DEPatchInstance *, DEPatchInstance *, DEIdentifier tag) =
    ^NSDictionary *_Nullable(DEPatchInstance *oldInstance, DEPatchInstance *newInstance, DEIdentifier tag)
  {
    DEValue *val = [self.modelController.portValuesManager readValueForPort:[oldInstance findInputPortWithTag:tag]
                                                                    ofPatch:oldInstance];
    if (val) {
      if (val.type == DEValueType::DIMENSION_VEC2) {
        auto size = val.dimensionVec2Value;
        // AUTO size is no bueno
        if (size.x.isAuto() || size.y.isAuto()) {
          return nil;
        }
      }
      const DEIdentifier portID = [newInstance findInputPortWithTag:tag].identifier;
      if (portID == DEIdentifierInvalid) {
        DECReportWarning(@"This port must exist in the image layer, please fix this problem ASAP");
      } else {
        return @{@(portID) : val};
      }
    }
    return nil;
  };

  // If any of these ports exist in the origin patch, we set in in the new one (anchor, position type and margin)
  if (auto entry = valueEntryFrom(patch, imageInstance, DELayerPortTag::Anchor)) {
    resultInsertionModel = [resultInsertionModel addValues:entry];
  }

  if (auto entry = valueEntryFrom(patch, imageInstance, DELayerPortTag::PositionType)) {
    resultInsertionModel = [resultInsertionModel addValues:entry];
  }

  if (auto entry = valueEntryFrom(patch, imageInstance, DELayerPortTag::FlexMargin)) {
    resultInsertionModel = [resultInsertionModel addValues:entry];
  }

  // Position and size are more important, so for those, we really need to set some values for the Image layer,
  // if the component doesn't expose those, we need to use a fallback and get them from the renderer.

  __block DREditingLayerInfo *_lazyRenderInfo = nil; // This is expensive to get, so we compute it lazily
  const auto getLazyRenderInfo = ^DREditingLayerInfo *() {
    if (_lazyRenderInfo) {
      return _lazyRenderInfo;
    } else {
      _lazyRenderInfo = [propertyValuesInterface layerInfoForEditingForLayerPatch:layerID loopIndex:0];
    }
    return _lazyRenderInfo;
  };

  if (auto entry = valueEntryFrom(patch, imageInstance, DELayerPortTag::Size)) {
    resultInsertionModel = [resultInsertionModel addValues:entry];
  } else {
    const auto renderInfo = getLazyRenderInfo();
    auto sizeValue = [DEValue
      valueWithDimensionVec2:diamond::engine::DimensionVec2Make({.x = renderInfo.boundingRectInRoot.size.width,
                                                                 .y = renderInfo.boundingRectInRoot.size.height})];
    const DEIdentifier portID = [imageInstance findInputPortWithTag:DELayerPortTag::Size].identifier;
    resultInsertionModel = [resultInsertionModel addValues:@{@(portID) : sizeValue}];
  }

  if (auto entry = valueEntryFrom(patch, imageInstance, DELayerPortTag::Position)) {
    resultInsertionModel = [resultInsertionModel addValues:entry];
  } else {
    const auto renderInfo = getLazyRenderInfo();
    auto posValue =
      [DEValue valueWithFloatVec2:{renderInfo.boundingRectInRoot.origin.x, renderInfo.boundingRectInRoot.origin.y}];
    const DEIdentifier portID = [imageInstance findInputPortWithTag:DELayerPortTag::Position].identifier;
    resultInsertionModel = [resultInsertionModel addValues:@{@(portID) : posValue}];
  }

  // Set the image opaque to the new instance we created.
  auto imagePort = [imageInstance findInputPortWithTag:DELayerPortTag::Image];
  return [resultInsertionModel addValues:@{@(imagePort.identifier) : [DEValue valueWithImage:imageResource.opaque]}];
}

- (void)replaceLayersWithProspectiveImages:(NSArray<DEPatchToImagesPerContainer *> *)patchToImagesPerContainer
             avoidCheckingIfReplaceIsValid:(BOOL)avoidCheck
                   propertyValuesInterface:(id<DECanvasPropertyValuesInterface>)propertyValuesInterface
                             bindingsState:(DEPortBindingsState *)bindingsState
{
  DEInsertionModel *insertionModel = self.currentContainerInsertionModel;
  NSMutableArray<DEProspectiveResource *> *prospectiveResources = [NSMutableArray array];

  for (DEPatchToImagesPerContainer *layerImages in patchToImagesPerContainer) {
    DEPatchContainer *container = layerImages.container;
    for (DEPatchToImage *layerImage in layerImages.layerToImages) {
      insertionModel = [self _incompleteInsertionModel:insertionModel
                                      byReplacingLayer:layerImage.layer
                                  withProspectiveImage:layerImage.resource
                                           onContainer:container
                         avoidCheckingIfReplaceIsValid:avoidCheck
                               propertyValuesInterface:propertyValuesInterface
                                         bindingsState:bindingsState];

      if (insertionModel) {
        [prospectiveResources addObject:layerImage.resource];
      } else {
        return;
      }
    }
  }

  // At the end we need to convert the images into resources and upload to the engine.
  auto __weak weakSelf = self;
  [self.modelController.resourceManager
    resolveProspectiveResources:prospectiveResources
                     completion:^(NSArray<DEResourceInfo *> *processedResources,
                                  NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                  NSArray<DEProspectiveResource *> *failures) {
                       if (auto stongSelf = weakSelf) {
                         [stongSelf insertInsertionModel:insertionModel];
                         auto resourceManager = stongSelf.modelController.resourceManager;
                         if (resourceManager) {
                           [resourceManager uploadResourcesToEngine:processedResources completion:NULL];
                         }
                       }
                     }];
}

- (void)revertRasterizedImageToLayers:(DEPatchInstance *)patch bindingsState:(DEPortBindingsState *)bindingsState
{
  NSData *data = patch.editorData.rasterizedHierarchy.data;

  if (!data) {
    return;
  }

  const auto patchID = patch.identifier;

  // Check if any of the layers in the hierarchy has any bindings or interactions.
  const BOOL shouldContinue =
    [self _shouldContinueWithLayerReplacement:[NSSet setWithObject:@(patchID)]
                                bindingsState:bindingsState
                                       values:self.modelController.portValuesManager.staticPortValues];

  if (!shouldContinue) {
    return;
  }

  // This is a required parameter, but it's not really being used, so we just need to initialize with something.
  auto resourceDestination = [NSURL URLWithString:@"/"];

  // We need to recreate the patch pasteboard from the serialized data.
  DEPatchPasteboard *patchPB = [DEPatchPasteboard patchPasteboardWithData:data resourceDestination:resourceDestination];

  // In case the layer image has changed its original position we need to update it back
  // We don't do this with size, as that might have an undesired behavior, but we could evaluate in the future if we need to update any other values too.
  auto oldPosition =
    [self.modelController.portValuesManager readValueForPort:[patch findInputPortWithTag:DELayerPortTag::Position]
                                                     ofPatch:patch];

  // The first top layer in the paste hierarchy is the one we need to use to change the values.
  const auto layerID = patchPB.hierarchy.topLayers.firstObject.identifier;

  DIdentifierMutableDictionary *newValues = [DIdentifierMutableDictionary mutableCopyOf:patchPB.values];
  auto layerInstance = [patchPB.graph findPatchWithIdentifier:layerID];

  const auto newPositionPortID = [layerInstance findInputPortWithTag:DELayerPortTag::Position].identifier;
  newValues[newPositionPortID] = oldPosition;

  auto newPB = [[DEPatchPasteboard alloc] initWithGraph:patchPB.graph
                                              hierarchy:patchPB.hierarchy
                                                 values:newValues.immutableCopy
                                              resources:nil
                                     resourcesCachePath:patchPB.resourcesCachePath
                                     externalComponents:patchPB.externalComponents
                                     documentComponents:patchPB.documentComponents];

  DEPastePatchInfo *pasteInfo = [DEPastePatchInfo pasteInfoWithPatchPasteboard:newPB];

  // Finally send the pasteInfo to be inserted, with a block that performs the removal of the old image layer.
  DEInsertionModel * (^removeRasterLayer)(DEInsertionModel *_Nonnull, NSArray<DEPatchInstance *> *_Nonnull) =
    ^DEInsertionModel *(DEInsertionModel *_Nonnull im, NSArray<DEPatchInstance *> *_Nonnul) {
      DEPatchContainer *newCurrent = [im.patch modelByDeletingPatchesWithIdentifiers:@[ @(patchID) ]
                                                               outDeletedIdentifiers:NULL];
      return [im insertionModelWithPatch:newCurrent];
    };

  [self paste:pasteInfo
                isDuplicating:NO
       insertInsideIfPossible:YES
    patchEditorDataApplicator:NULL
     editorMutationApplicator:removeRasterLayer
                        error:NULL];
}

/**
 Determines if the current ports values are the default values for a group layer or not.

 @param groupLayer The group layer where to find the default values.
 @param portTags an array of port tags to look for defaults.
 @return `YES` if all the current port values are the same as the default layer values, `NO` otherwise.
 */
- (BOOL)_portsValuesAreDefaultsInGroupLayer:(DEPatchInstance *)groupLayer
                           forPortsWithTags:(NSArray<NSNumber *> *)portTags
                          portValuesManager:(DEPortValuesManager *__strong *)portValuesManager
{
  for (NSNumber *portTagNumber in portTags) {
    DEIdentifier portTag = [portTagNumber deIdentifierValue];
    DEPortModel *inputPort = [groupLayer findInputPortWithTag:portTag];
    if (inputPort == nil) {
      continue;
    }
    DEValue *portValue = [*portValuesManager readValueForPort:inputPort ofPatch:groupLayer];
    if (![portValue isEqualToDEValue:inputPort.defaultValue]) {
      return NO;
    }
  }
  return YES;
}

#pragma mark - Focus and SelectedRenderer

- (DEEditorFocus *)focus
{
  DEReportMustFixIfNotMainThread();
  return _focus;
}

- (void)setFocus:(DEEditorFocus *)focus
{
  DEReportMustFixIfNotMainThread();
  DSetterReturnIfSameValue(_focus, focus);

  [self _updateObservableStateAndNotifyObservers:^{
    self->_focus = [focus copy];
  }];
}

- (DEIdentifier)selectedRenderer
{
  DEReportMustFixIfNotMainThread();
  return _selectedRenderer;
}

- (void)setSelectedRenderer:(DEIdentifier)selectedRenderer
{
  DEReportMustFixIfNotMainThread();
  DSetterReturnIfSameValue(_selectedRenderer, selectedRenderer);

  [self _updateObservableStateAndNotifyObservers:^{
    self->_selectedRenderer = selectedRenderer;
    self->_modelController.portValuesManager.currentCanvasState = selectedRenderer;
  }];
}

- (BOOL)_selectedRendererIsValid:(DEIdentifier)selectedRenderer
{
  // This checks that the canvasState is in the currentContainer
  DECanvasStateModel *canvasStateModel = [self.modelController.composition findCanvasState:selectedRenderer];
  if (!canvasStateModel) {
    return NO;
  }

  const DEIdentifier canvasStateModelPatchID = canvasStateModel.patchID;
  if (_currentContainerID != canvasStateModelPatchID &&
      [self.currentContainer findPatchWithIdentifier:canvasStateModelPatchID] == nil) {
    // The patch that represents this canvas state wasn't found
    return NO;
  }

  return YES;
}

- (BOOL)_focusIsValid:(DEEditorFocus *)focus
{
  // This only checks that the patches all exist in currentContainer
  BOOL patchesStillExist = YES;
  for (NSNumber *patchID in focus.selectedPatches) {
    if (_currentContainerID != patchID.deIdentifierValue &&
        [self.currentContainer findPatchWithIdentifier:patchID.deIdentifierValue] == nil) {
      patchesStillExist = NO;
      break;
    }
  }

  return patchesStillExist;
}

- (void)setFocus:(DEEditorFocus *)focus andSelectedRenderer:(DEIdentifier)selectedRenderer
{
  // TODO: Validation would be nice here, but we can't because many callers set the focus
  // first and then later set the currentContainer. If we validated in step 1, we'd revert
  // the first call. Callers should update all of this in one call so we aren't temporarily
  // in an invalid state.
  // Once we have that, we could combine this with  restoreBackToPreviousIfValidFocus:selectedRenderer:
  [self _updateObservableStateAndNotifyObservers:^{
    self.focus = focus;
    self.selectedRenderer = selectedRenderer;
  }];
}

/**
 This is used in undo/redo and when popping something from the DEPatchBackStack (navigating backwards after
 entering a component). It will try to restore the same focus / previousSelectedRenderer that was selected in that previous
 state. If those are invalid, it will try to keep the current focus. If that is also invalid, it will revert to
 a good default.
 It can also be used to just validate the current focus / previousSelectedRenderer and revert to a good default if it is
 invalid. (Pass in empty values for previousFocus and previousSelectedRenderer to do this).
 Some reasons that a focus/previousSelectedRenderer might not be invalid:
 - The focus/selectedRenderer were in a different containerPatch / currentContainer.
 - The focused layer was deleted.
 @param focus The editorFocus from that previous state, or nil if there were none.
 @param previousSelectedRenderer The previousSelectedRenderer from that previous state, or DEIdentifierInvalid.
 */
- (void)restoreBackToPreviousIfValidFocus:(nullable DEEditorFocus *)previousFocus
                         selectedRenderer:(DEIdentifier)previousSelectedRenderer
{
  DEIdentifier validatedSelectedRenderer = DEIdentifierInvalid;
  DEEditorFocus *defaultCanvasStateFocus;
  if (previousSelectedRenderer != DEIdentifierInvalid && [self _selectedRendererIsValid:previousSelectedRenderer]) {
    validatedSelectedRenderer = previousSelectedRenderer;
  } else if ([self _selectedRendererIsValid:self.selectedRenderer]) {
    validatedSelectedRenderer = self.selectedRenderer;
  } else {
    // We need to focus on an arbitrary Canvas State
    DECanvasStateModel *defaultCanvasStateModel;

    if ([self.modelController.composition isRoot:_currentContainerID]) {
      defaultCanvasStateModel = _modelController.composition.canvasStates.firstObject;
    } else {
      // Get the canvas state for the component main
      defaultCanvasStateModel =
        [_modelController.composition findCanvasState:self.currentContainer.editorData.canvasEditorData.identifier];
    }
    if (defaultCanvasStateModel) {
      validatedSelectedRenderer = defaultCanvasStateModel.stateID;
      defaultCanvasStateFocus = [DEEditorFocus canvasState:defaultCanvasStateModel.stateID
                                                   patchID:defaultCanvasStateModel.patchID];
    }
  }

  // validate that the canvasState is part of currentContainer
  DEEditorFocus *validatedFocus;
  if (previousFocus && [self _focusIsValid:previousFocus]) {
    validatedFocus = previousFocus;
  } else {
    // Validate the current focus
    if ([self _focusIsValid:self.focus]) {
      validatedFocus = self.focus;
    } else {
      // Neither the current nor previous focus is valid. Try to get a nice empty focus
      validatedFocus = defaultCanvasStateFocus ?: [previousFocus emptySelectionWithSameResponder] ?: [self.focus emptySelectionWithSameResponder];
    }
  }

  // Set the validated state in a notification group
  [self _updateObservableStateAndNotifyObservers:^{
    if (validatedFocus) {
      self.focus = validatedFocus;
    }
    self.selectedRenderer = validatedSelectedRenderer;
  }];
}

- (BOOL)isReferenceLayerInsideASublayerContainer
{
  if (!self.focus.selectedPatches.count) {
    return NO;
  }
  NSSet<NSNumber *> *selectedPatchIDSet =
    [NSSet setWithArray:[self.focus.selectedPatches filter:^BOOL(NSNumber *patchID) {
             DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:patchID.deIdentifierValue];
             DECReportMustFixIfNil(patchInstance, @"Cannot find patch to determine if it is a layer patch.");
             return patchInstance.isLayer;
           }]];
  return [self.currentContainer isReferenceLayerInsideASublayerContainer:selectedPatchIDSet];
}

#pragma mark - Editor Observer

- (void)addEditorObserver:(id<DEEditorObserver>)obs
{
  if ([_observers containsObject:obs]) {
    DEReportMustFix(@"Editor observer added multiple times.");
  } else {
    [_observers addObject:obs];
  }
}

- (void)removeEditorObserver:(id<DEEditorObserver>)obs
{
  [_observers removeObject:obs];
}

/**
 Only change _currentContainerID, _focus, _selectedRenderer, or a composition diff without
 wrapping it in one of these blocks. Otherwise, observers will not be notified.
 This is nestable, so that many updates in the same callstack will be grouped into one
 observer callback.
 This is done in a block because it should *NOT* be used for long-lived transactions.
 */
- (void)_updateObservableStateAndNotifyObservers:(void(NS_NOESCAPE ^ _Nonnull)())updateBlock
{
  DEReportMustFixIfNotMainThread();

  if (_groupedCallbackInfo.has_value()) {
    _groupedCallbackInfo->openGroupCount += 1;
  } else {
    _groupedCallbackInfo = {
      .openGroupCount = 1,
      .currentContainerID = self.currentContainerID,
      .selectedRenderer = self.selectedRenderer,
      .focus = self.focus,
    };
  }

  updateBlock();

  if (_groupedCallbackInfo.has_value()) {
    _groupedCallbackInfo->openGroupCount -= 1;

    if (_groupedCallbackInfo->openGroupCount == 0) {
      // Send out the notification
      DEEditorState *oldState =
        [[DEEditorState alloc] initWithCurrentContainerID:_groupedCallbackInfo->currentContainerID
                                                    focus:_groupedCallbackInfo->focus
                                         selectedRenderer:_groupedCallbackInfo->selectedRenderer];
      DEEditorState *newState = [[DEEditorState alloc] initWithCurrentContainerID:self.currentContainerID
                                                                            focus:self.focus
                                                                 selectedRenderer:self.selectedRenderer];
      DECompositionDiff *_Nullable diff = _groupedCallbackInfo->compositionDiff;
      _groupedCallbackInfo = std::nullopt;

      if (![oldState isEqual:newState] || diff) { // Only call observers if something actually changed
        if (oldState.currentContainerID != newState.currentContainerID ||
            [diff diffForChangedContainer:newState.currentContainerID] != nil) {
          // The currentContainer changed, so updated the portValuesManager
          [self.modelController.portValuesManager updateWithCurrentContainer:self.currentContainer];
        }

        // Notify observers
        [_delegate editor:self didUpdateState:newState from:oldState compositionDiff:diff];
        for (id<DEEditorObserver> obs in _observers) {
          [obs editor:self didUpdateState:newState from:oldState compositionDiff:diff];
        }
      }
    }
  } else {
    DEReportMustFix(@"How was _groupedCallbackInfo empty? Did we fire the observer too early?");
  }
}

#pragma mark - DEModelObserver

- (void)modelController:(DEModelController *)modelController
   didUpdateComposition:(DEComposition *)updatedComposition
               withDiff:(DECompositionDiff *)diff
{
  [self _updateObservableStateAndNotifyObservers:^{
    if (self->_groupedCallbackInfo.has_value() && !self->_groupedCallbackInfo->compositionDiff) {
      self->_groupedCallbackInfo->compositionDiff = diff;
    } else {
      DECReportMustFix(
        @"This likely means that there were two composition diffs in the same group. We don't support combining diffs, so this is illegal.");
    }

    // Validate that currentContainer still exists
    if ([updatedComposition findContainer:self.currentContainerID] == nil) {
      // CurrentContainer has been deleted. Select a new one!
      [_patchBackStack removeContainerMainID:self.currentContainerID];
      self.currentContainerID = updatedComposition.root.identifier;
    }
  }];
}

- (NSUInteger)presentRecoverableErrorModally:(NSError *)error
{
  DEErrorRecoveryOptionCapturer *capturer = [DEErrorRecoveryOptionCapturer new];
  NSError *errorWithCapturer = [NSError
    errorWithDomain:error.domain
               code:error.code
           userInfo:[(error.userInfo ?: @{}) dictionaryByAddingDictionary:@{NSRecoveryAttempterErrorKey : capturer}]];
  [self.delegate presentRecoverableErrorModally:errorWithCapturer];
  return capturer.recoveryOptionIndex;
}

- (void)modelController:(DEModelController *)modelController
  didFinishLoadingInitialComposition:(DEComposition *)composition
{
  // Set the container to the root.
  [self setCurrentContainerID:composition.root.identifier];
  // Initialize the patch back stack with the root.
  [_patchBackStack setRootContainerID:self.currentContainerID];
  [_patchBackStack resetToContainerMainID:self.currentContainerID selectedRendererID:self.selectedRenderer];
}

- (void)modelControllerDidUpdateExecutionContext:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didLoadSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
}

- (void)modelController:(DEModelController *)modelController
    didUpdateSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
}

- (void)modelController:(DEModelController *)modelController didUpdateResources:(DEResourceManager *)resourceManager
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
{
}

- (void)modelController:(DEModelController *)modelController didUpdateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
}

- (void)modelController:(DEModelController *)modelController didUpdateErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
}

- (void)modelController:(DEModelController *)modelController
  didCommitValueForPortId:(DEIdentifier)portID
              commitValue:(nullable DEValue *)value
                 oldValue:(nullable DEValue *)oldValue
{
}

- (void)modelControllerDidAttemptToEditExternalComponent:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didAddConnections:(NSArray<DEConnectionModel *> *)connections
{
}

- (void)modelController:(DEModelController *)modelController
   didRemoveConnections:(NSArray<DEConnectionModel *> *)connections
{
}

#pragma mark - DEUndoManagerCoalescedEditDelegate

- (void)undoManager:(nonnull DEUndoManager *)undoManager performCoalescedUndo:(nonnull DECoalescedUndoInfo *)undoInfo
{
  [self _updateObservableStateAndNotifyObservers:^{
    BOOL modelUndoSuccess = [self.modelController performUndoBackTo:undoInfo.composition
                                                    portValuesToAdd:undoInfo.portValuesToAdd
                                                 portValuesToRemove:undoInfo.portValuesToRemove];
    if (modelUndoSuccess) {
      [self restoreBackToPreviousIfValidFocus:undoInfo.focus selectedRenderer:undoInfo.selectedRenderer];
    }

    // Restore document colors if they were captured
    if (undoInfo.documentColors) {
      [self.delegate editor:self restoreDocumentColors:undoInfo.documentColors];
    }
  }];
}

#pragma mark Copy & Paste

- (BOOL)canBePasted:(DEPastePatchInfo *)pasteInfo
{
  // Viewer does not accept paste.
  if (self.focus.responder == DEEditorResponderViewer) {
    return NO;
  }

  // Get the patches from either the normalized pasteboard or the old one if it's not available.
  NSArray<DEPatchInstance *> *subpatches;
  if (pasteInfo.patchPasteboard) {
    subpatches = pasteInfo.patchPasteboard.graph.patches;
  }

  // if pasteboard contains layers, we need the responder to be Canvas or the Layer list.
  bool hasLayers = [subpatches any:^BOOL(DEPatchInstance *object) {
    return object.isLayer;
  }];

  if (hasLayers && self.focus.responder != DEEditorResponderLayers) {
    return NO;
  }

  // If pasteboard has no layers, then Patch graph should be the main responder.
  if ((subpatches.count > 0 && !hasLayers) && self.focus.responder != DEEditorResponderPatchEditor) {
    return NO;
  }

  // Verify that the patches can be inserted in the current container. (We don't allow a patch to be inserted onto itself or any similar circular dependency)
  for (DEPatchInstance *patch in subpatches) {
    if (![self.modelController canInsertPatch:patch inContainer:self.currentContainer pasted:YES error:nil]) {
      return NO;
    }
  }

  const auto instancesAndComponentsCount = pasteInfo.patchPasteboard.externalComponents.count +
    pasteInfo.patchPasteboard.documentComponents.count + subpatches.count;

  // completely empty pasteboard, return false.
  if (instancesAndComponentsCount == 0) {
    return NO;
  }

  return YES;
}

- (nullable DEPastePatchInfo *)copy:(NSArray<NSNumber *> *)identifiers
{
  NSSet<NSNumber *> *identifierSet = [NSSet setWithArray:identifiers];

  DEPatchPasteboard *patchPasteboard =
    [DEPatchPasteboard patchPasteboardFromSelection:identifierSet
                                  componentsFetcher:self
                                    resourceManager:self.modelController.resourceManager
                                    portValueReader:self.modelController.portValuesManager
                                       staticValues:self.modelController.portValuesManager.staticPortValues];

  return [DEPastePatchInfo pasteInfoWithPatchPasteboard:patchPasteboard];
}

- (DEPatchPasteboard *)_patchPasteboardWithDeepCopiedScriptsAtRootLevel:(DEPatchPasteboard *)current
{
  // For scripts, we want to deep copy them if they're on the root level. E.g. if you copy a JS patch
  // each patch will have it's own script. If you copy a JS patch but it's inside a component, then we don't
  // want that patch to have its own version of the script. Every component can reference the same resource.
  // First, we need to know what patches in the root of our paste need to be re-mapped.
  NSMutableSet<NSNumber *> *const resourceOpaquesToDeepCopy = [NSMutableSet set];
  for (DEPatchInstance *const patch in current.graph.patches) {
    for (DEPortModel *const input in patch.inputs) {
      // See if there's a value referencing a script here
      DEValue *const maybeValue = current.values[@(input.identifier)];
      if (maybeValue && maybeValue.type == DEValueType::SCRIPT) {
        // Ok, we want to deep copy this script
        [resourceOpaquesToDeepCopy addObject:@(maybeValue.opaqueValue)];
      }
    }
  }
  // No-op if we don't need to re-map any resources
  if (resourceOpaquesToDeepCopy.count == 0) {
    return current;
  }
  NSMutableSet<NSNumber *> *const actuallyMappedOpaques = [NSMutableSet new];
  // Ok, now we can re-map our resources that need it and re-map any values referencing these resources
  DEIdentifierMap resourceOpaqueMapper = DEIdentifierMapForReshufflingNotForLocalComponents();
  // First map resources themselves
  NSArray<DEResourceInfo *> *const resources = [current.resources map:^id _Nullable(DEResourceInfo *info) {
    // Make sure we *need* to re-map this resource
    if (![resourceOpaquesToDeepCopy containsObject:@(info.opaque)]) {
      return info;
    }
    if (info.type == DEResourceTypeScript) {
      // Ok, make a copy of this script on disk
      NSURL *const oldURL = info.urlsForType[@(DEResourceInfoURLTypeFile)];
      if (!oldURL) {
        DECReportWarning(@"Failed to find script on disk to copy");
        return info;
      }
      // Map our opaque now since we use this as the filename
      DEIdentifier mapped = resourceOpaqueMapper(info.opaque);
      // We can copy the file verbatim since we don't check for duplicate script resources
      NSString *const newScriptID = [@(mapped) stringValue];
      NSURL *const newURL = [[[oldURL URLByDeletingLastPathComponent] URLByAppendingPathComponent:newScriptID]
        URLByAppendingPathExtension:@"js"];
      NSString *const newName = newURL.lastPathComponent ?: newScriptID;
      NSError *copyError = nil;
      if (![[NSFileManager defaultManager] copyItemAtURL:oldURL toURL:newURL error:&copyError]) {
        DECReportMustFix(@"Failed to deep copy script with error: %@", copyError.localizedDescription);
        // Failed to deep copy
        return info;
      }
      [actuallyMappedOpaques addObject:@(mapped)];
      // Map the resource info properties
      NSDictionary<NSNumber *, NSURL *> *const newURLs = @{@(DEResourceInfoURLTypeFile) : newURL};
      return [[[info infoWithUrls:newURLs] infoWithName:newName] infoWithOpaque:mapped];
    }
    return info;
  }];
  // Validate that we mapped what we expected to map
  DEReportMustFixIf(actuallyMappedOpaques.count != resourceOpaquesToDeepCopy.count,
                    @"Expected to deep copy %lu resources but ended up mapping %lu",
                    (unsigned long)resourceOpaquesToDeepCopy.count,
                    (unsigned long)actuallyMappedOpaques.count);
  // If we mapped 0 then we can short circuit here
  if (actuallyMappedOpaques.count == 0) {
    return current;
  }
  // Ok now we want to map our values to ensure we reference the new resource opaque
  NSDictionary<NSNumber *, DEValue *> *const mappedValues =
    [current.values mapObjects:^id _Nullable(NSNumber *key, DEValue *obj, BOOL *stop) {
      // See if we need to re-map this value referencing a resource
      if (![resourceOpaquesToDeepCopy containsObject:@(obj.opaqueValue)]) {
        return obj;
      }
      return [DEValue valueWithScriptForOpaque:resourceOpaqueMapper(obj.opaqueValue)];
    }];
  return [[DEPatchPasteboard alloc] initWithGraph:current.graph
                                        hierarchy:current.hierarchy
                                           values:[DIdentifierDictionary newFromNSDictionary:mappedValues]
                                        resources:resources
                               resourcesCachePath:current.resourcesCachePath
                               externalComponents:current.externalComponents
                               documentComponents:current.documentComponents];
}

- (BOOL)paste:(DEPastePatchInfo *)pasteInfo
              isDuplicating:(const BOOL)isDuplicating
     insertInsideIfPossible:(const BOOL)insertInsideIfPossible
  patchEditorDataApplicator:(DEPatchGraph *(NS_NOESCAPE ^ _Nullable)(DEPatchGraph *))patchEditorDataApplicator
   editorMutationApplicator:
     (DEInsertionModel *(NS_NOESCAPE ^ _Nullable)(DEInsertionModel *, NSArray<DEPatchInstance *> *))
       editorMutationApplicator
                      error:(NSError **_Nullable)error
{
  DEReportMustFixIf(
    isDuplicating && insertInsideIfPossible,
    @"Should not allow inserting inside if possible when duplicating or duplicate could be inserted into original.");
  if (!pasteInfo) {
    DEReportMustFix(@"pasteInfo should not be nil");
    // TODO: we should return an error here.
    return NO;
  }

  // Prevent paste inside a sublayer container
  if (self.isReferenceLayerInsideASublayerContainer) {
    NSBeep();
    return NO;
  }

  DEPatchPasteboard *patchPasteboard =
    [DEPatchPasteboard patchPasteboardFromPasteInfo:pasteInfo
                                resourceDestination:self.modelController.resourceManager.cacheDirectoryURL];

  // Make sure we deep copy scripts as needed
  patchPasteboard = [self _patchPasteboardWithDeepCopiedScriptsAtRootLevel:patchPasteboard];

  NSMutableDictionary<NSString *, NSDictionary *> *identifierToInfo = [NSMutableDictionary new];
  for (DEPatchInstance *instance in patchPasteboard.graph.patches) {
    if (![self.modelController canInsertPatch:instance inContainer:self.currentContainer pasted:YES error:error]) {
      return NO;
    }

    NSDictionary *info = @{
      @"prototype" : instance.prototype,
      @"name" : instance.name,
      @"unlinkedPrototype" : instance.editorData.unlinkedPrototype ?: @""
    };

    identifierToInfo[@(instance.identifier)] = info;
  }
  [[DEFalcoAnalytics sharedAnalytics] logPasteWithEventData:identifierToInfo.copy withEventSource:@"origami"];

  // Upload resources from paste.
  if (patchPasteboard.resources.count) {
    if (![self.modelController.resourceManager blockMainThreadUploadResourcesToEngine:patchPasteboard.resources]) {
      if (error) {
        *error = [NSError pastePatchesMissingResourcesError];
      }
      return NO;
    }
  }

  DEPatchPasteboard *readyToPaste = [patchPasteboard prepareForPasteInContainer:self.currentContainer];

  DEPatchGraph *newPatchGraph = readyToPaste.graph;
  if (patchEditorDataApplicator) {
    newPatchGraph = patchEditorDataApplicator(newPatchGraph);
  }

  DEPatchContainer *newCurrent = [self.currentContainer
       modelByMergingGraph:newPatchGraph
            layerHierarchy:readyToPaste.hierarchy
       withSelectedPatches:self.focus.selectedPatches ?: @[]
         andMutationSource:DEMutationSourcePastingPatchesAndLayers
    insertInsideIfPossible:(!isDuplicating && insertInsideIfPossible) // Avoid inserting inside when duplicating
                mainLookup:self.modelController.mainLookup];

  // Select only top most level inserted layers, and all graph patches
  NSArray<NSNumber *> *patchSelection = [newPatchGraph.patches map:^id _Nullable(DEPatchInstance *_Nonnull obj) {
    if (obj.type == DEPatchTypeNormal) {
      return @(obj.identifier);
    }
    return nil;
  }];

  NSArray<NSNumber *> *layerSelection = readyToPaste.hierarchy.legacy_topLayerIDs;

  // Merge our layer + patch selection
  NSArray<NSNumber *> *newSelection = [patchSelection arrayByAddingObjectsFromArray:layerSelection];

  DEInsertionModel *insertion = self.currentContainerInsertionModel;
  insertion = [insertion insertionModelWithPatch:newCurrent];
  insertion = [insertion addValues:readyToPaste.values];

  insertion = [insertion insertionModelWithInsertedComponents:readyToPaste.documentComponents];
  insertion = [insertion insertionModelWithChangedExternalComponents:readyToPaste.externalComponents];
  insertion = [insertion insertionModelWithFocus:[self.focus focusWithSelectedPatches:newSelection]];

  if (isDuplicating) {
    DEIdentifier destinationIdentifier = [self.focus.selectedPatches.firstObject deIdentifierValue];
    DELayer *parent = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:destinationIdentifier];
    NSArray<NSString *> *existingNames = [parent.sublayers map:^id(DELayer *sublayer) {
      return [self.currentContainer findPatchWithIdentifier:sublayer.identifier].name;
    }];

    NSMutableArray<DEPatchInstance *> *renamedPatches = [newPatchGraph.patches mutableCopy];
    NSArray<DEPatchInstance *> *layersToRename = [newPatchGraph.patches filter:^BOOL(DEPatchInstance *model) {
      return [layerSelection containsObject:@(model.identifier)];
    }];

    for (DEPatchInstance *instance in layersToRename) {
      NSString *newName = [NSString uniqueNameForPrefix:instance.name currentNames:existingNames allowCopies:YES];
      DEPatchInstance *renamedInstance = [instance modelByChangingName:newName];
      insertion = [insertion setName:renamedInstance.name forPatch:instance.identifier];
      [renamedPatches removeObject:instance];
      [renamedPatches addObject:renamedInstance];
    }
    newPatchGraph = [newPatchGraph modelWithPatches:renamedPatches];
  }
  DEInsertionModel *afterMutations = editorMutationApplicator(insertion, newPatchGraph.patches);
  return [self insertInsertionModel:afterMutations priorityRenderer:nil error:error];
}

#pragma mark - Layer visibility and lock

- (void)layer:(DEIdentifier)layerIdentifier setEnabled:(BOOL)enabled
{
  DEPatchInstance *layer = [self.currentContainer findPatchWithIdentifier:layerIdentifier];
  if (!layer) {
    return;
  }

  DEPortModel *enabledPort = [layer findInputPortWithTag:DELayerPortTag::Enable];
  if (!enabledPort) {
    return;
  }

  [self.modelController.portValuesManager writeValue:[DEValue valueWithBool:enabled] forPort:enabledPort.identifier];

  [self.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)layer:(DEIdentifier)layerIdentifier setLocked:(BOOL)locked
{
  DEInsertionModel *im = [self.currentContainerInsertionModel
    modelByUpdatingEditorDataWithBlock:^DEPatchEditorData *(DEPatchEditorData *ed) {
      NSMutableSet<NSNumber *> *lockedLayers = [(ed.lockedLayers ?: [NSSet set]) mutableCopy];
      NSNumber *boxed = @(layerIdentifier);
      if (locked) {
        [lockedLayers addObject:boxed];
      } else {
        [lockedLayers removeObject:boxed];
      }
      return [ed withLockedLayers:lockedLayers];
    }];
  [self insertInsertionModel:im];
}

#pragma mark - Layer Sections State

- (void)setExpandedSectionIdentifiers:(nullable NSSet<NSString *> *const)expandedSectionIdentifiers
                         forContainer:(const DEPatchContainer *const)container
{
  _expandedSectionIdentifiersByContainerId[@(container.identifier)] = expandedSectionIdentifiers;
}

- (nullable NSSet<NSString *> *)expandedSectionIdentifiersForContainer:(const DEPatchContainer *const)currentContainer
{
  return _expandedSectionIdentifiersByContainerId[@(currentContainer.identifier)];
}

#pragma mark - Wireless Broadcast State

- (nullable DEWirelessBroadcastState *)wirelessBroadcastStateForCurrentContainer:
  (const DEPatchContainer *const)currentContainer
{
  DEComposition *const composition = _modelController.composition;
  return composition ? [DEWirelessBroadcastState stateForContainer:currentContainer composition:composition] : nil;
}

#pragma mark - Misc Actions

- (nullable NSSet<NSNumber *> *)deleteSelectionWithPriorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  // First see if we are deleting main components
  NSArray<DEComponent *> *selectedMainComponents = [self.focus.selectedPatches map:^id(NSNumber *obj) {
    return [self.modelController.composition documentComponentWithID:obj.deIdentifierValue];
  }];

  if (selectedMainComponents.count > 0) {
    // This deletes the main components. Any instances of those components remaining will be deconstructed so they aren't a single patch anymore
    return [self _deleteMainComponents:selectedMainComponents withPriorityRenderer:priorityRenderer];
  } else {
    // We must be deleting regular 'ol patches in the current container
    return [self _deleteSelectedPatchesWithPriorityRenderer:priorityRenderer];
  }
}

- (nullable NSSet<NSNumber *> *)_deleteMainComponents:(NSArray<DEComponent *> *)selectedMainComponents
                                 withPriorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  NSMutableSet<NSString *> *patchPrototypesToDelete =
    [NSMutableSet setWithSet:[selectedMainComponents mapToSet:^NSString *(DEComponent *componentMain) {
                    return componentMain.prototype;
                  }]];

  // Look inside the component to see if there are any virtual sublayer instances so we can delete the main for those too.
  for (DEComponent *componentMain in selectedMainComponents) {
    for (DEPatchInstance *patch in componentMain.patchGraph.patches) {
      if ([patch isVirtualLayer]) {
        [patchPrototypesToDelete addObject:patch.prototype];
      }
    }
  }

  DEInsertionModel *insertionModel =
    [self.currentContainerInsertionModel insertionModelWithDeletedComponents:patchPrototypesToDelete
                                                                       focus:[DEEditorFocus layers]];
  [self insertInsertionModel:insertionModel priorityRenderer:priorityRenderer];

  // When deleting main components we report the internals of each component as deleted
  NSMutableSet<NSNumber *> *deletedPatchIDs = [NSMutableSet set];
  for (DEComponent *componentMain in selectedMainComponents) {
    for (DEPatchInstance *patch in componentMain.patchGraph.patches) {
      [deletedPatchIDs addObject:@(patch.identifier)];
    }
  }
  return deletedPatchIDs;
}

- (nullable NSSet<NSNumber *> *)_deleteSelectedPatchesWithPriorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  NSSet<NSNumber *> *deletedPatchIDsSet = nil;

  // Deleting a Virtual Sublayer without the layer that holds it is not allowed.
  DEInsertionModel *im = [self.currentContainerInsertionModel modelByDeletingPatches:self.focus.selectedPatches];
  if (!im) {
    return nil;
  }
  NSArray<DEPatchInstance *> *patchesToDelete =
    [self.currentContainer.patchGraph findPatchesWithIdentifiers:self.focus.selectedPatches];

  NSArray<DEPatchInstance *> *globalBroadcastersToDelete = [patchesToDelete filter:^BOOL(DEPatchInstance *patch) {
    return patch.isGlobalWirelessBroadcaster;
  }];
  for (DEPatchInstance *patch in globalBroadcastersToDelete) {
    NSString *containerPrototype = self.currentContainer.isRoot ? @"root" : self.currentContainer.prototype;
    // See if the global broadcaster has any outgoing connections to global receivers
    DECascadingGlobalVariableState *globalVariableState = [_modelController.composition cascadingGlobalVariableState];
    DEWirelessReceiverOrigin *broadcasterAsReceiverOrigin =
      [DEWirelessReceiverOrigin globalBroadcasterWithBroadcasterPatchName:patch.name
                                                 broadcasterPatchTypeInfo:patch.outputs[0].typeInfo
                                                                container:containerPrototype];
    if ([globalVariableState.globalBroadcasterToReceiversState.globalBroadcasterToAllReceivers
          objectForKey:broadcasterAsReceiverOrigin]) {
      // If it does, then check if there is a broadcaster with the same name and type above it
      auto broadcasterExistsAbove =
        [globalVariableState.containerGlobalVariableStates[containerPrototype].availableGlobalWirelessBroadcasters
          de_firstObjectPassingTest:^BOOL(DEWirelessReceiverOrigin *broadcaster, NSUInteger idx, BOOL *stop) {
            NSString *broadcasterName = [broadcaster getNameOfWirelessReceiverOrigin];
            DETypeInfo *broadcasterTypeInfo = [broadcaster getTypeOfWirelessReceiverOrigin];
            NSString *container = [broadcaster getContainerOfWirelessReceiverOrigin];

            // We want to find a global broadcaster with the same name and type in a different container
            return [broadcasterName isEqualToString:patch.name] &&
              [broadcasterTypeInfo isEqual:patch.outputs[0].typeInfo] &&
              ![container isEqualToString:containerPrototype];
          }];
      if (broadcasterExistsAbove) {
        // Do not display a warning message, just disconnect from the current broadcaster and syncGlobalVariables will connect the receiver to the broadcaster above
        continue;
      } else {
        // For global wireless broadcasters with connections to global wireless receivers, we want to alert the user and warn them that all current associated global wireless receivers will be disconnected.  This warning should display two options for the user: Change or Cancel.
        NSAlert *alert = [NSAlert new];

        NSUInteger disconnectedReceivers = globalVariableState.globalBroadcasterToReceiversState
                                             .globalBroadcasterToAllReceivers[broadcasterAsReceiverOrigin]
                                             .count;

        alert.messageText = [NSString
          stringWithFormat:NSLocalizedString(@"Are you sure you want to delete the global broadcaster \"%@\"?", nil),
                           patch.name];
        alert.informativeText =
          [NSString stringWithFormat:NSLocalizedString(@"%lu variable receivers will be disconnected.", nil),
                                     disconnectedReceivers];

        NSString *changeButtonTitle = NSLocalizedString(@"Change", nil);
        NSString *cancelButtonTitle = NSLocalizedString(@"Cancel", nil);

        [alert addButtonWithTitle:changeButtonTitle];
        [alert addButtonWithTitle:cancelButtonTitle];
        NSModalResponse response = [alert runModal];
        if (response == NSAlertSecondButtonReturn) {
          // Cancel the operation
          return deletedPatchIDsSet;
        }
        // If the user does not choose to cancel, they agree to disconnect all associated wireless receivers from the global broadcaster. This is what is already done by the existing code, so do nothing.
      }
    }
  }

  DEPatchGraph *const remainingGraph = im.patch.patchGraph;
  deletedPatchIDsSet = [self.currentContainer.patchGraph.patches mapToSet:^id _Nullable(DEPatchInstance *patch) {
    return [remainingGraph findPatchWithIdentifier:patch.identifier] ? nil : @(patch.identifier);
  }];

  // Update focus.
  DEEditorFocus *focusAfterDelete = [self.focus findFocusAfterDeletingPatches:deletedPatchIDsSet.allObjects
                                                           inCurrentContainer:self.currentContainer];
  im = [im insertionModelWithFocus:focusAfterDelete];

  // Apply changes.
  [self insertInsertionModel:im priorityRenderer:priorityRenderer];

  return deletedPatchIDsSet;
}

- (nullable NSSet<NSNumber *> *)deleteMainComponentsWithIdentifiers:(NSSet<NSNumber *> *)componentIdentifiers
                                                   priorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  self.focus = [DEEditorFocus graphPatches:componentIdentifiers.allObjects];
  return [self deleteSelectionWithPriorityRenderer:priorityRenderer];
}

- (BOOL)updateExpandedLayerGroups:(NSSet<NSNumber *> *)expandedLayerGroups
{
  DEInsertionModel *im = [self.currentContainerInsertionModel
    modelByUpdatingEditorDataWithBlock:^DEPatchEditorData *(DEPatchEditorData *editorData) {
      return [editorData withExpandedLayerGroups:expandedLayerGroups];
    }];
  im = [im insertionModelWithUndoBehavior:DEUndoBehaviorCoalesceWithNextAction];
  return [self insertInsertionModel:im];
}

- (BOOL)collapseAllLayersInCurrentContainerPreservingPathOfLayers:(NSArray<NSNumber *> *)patches
{
  NSMutableSet *expandedGroups = [NSMutableSet set];

  // First get all the selected layers.
  DEPatchContainer *container = self.currentContainer;
  NSArray<NSNumber *> *selectedLayers = [patches filter:^BOOL(NSNumber *_Nonnull obj) {
    DEPatchInstance *patch = [container findPatchWithIdentifier:obj.deIdentifierValue];
    return (patch.type == DEPatchTypeLayer);
  }];

  // Find all the parents of the selected layers
  // And leave those expanded.
  for (NSNumber *layerIdentifier in selectedLayers) {
    NSArray<NSNumber *> *parents = [container.layerHierarchy allParentsIdsOfLayer:layerIdentifier.deIdentifierValue];
    [expandedGroups addObjectsFromArray:parents];
  }

  return [self updateExpandedLayerGroups:expandedGroups];
}

- (void)resetPatchInstancesToDefaultValues:(NSArray<DEPatchInstance *> *)instances
                         portValuesManager:(DEPortValuesManager *)portValuesManager
{
  NSMutableArray<NSNumber *> *portsToRemove = [NSMutableArray array];

  // Reset values basically just means remove all the values from the port manager
  // so the system will go to their defaults instead.
  for (DEPatchInstance *instance in instances) {
    for (DEPortModel *input in instance.inputs) {
      [portsToRemove addObject:@(input.identifier)];
    }
  }

  [portValuesManager updateWithPortChangeValues:@{}
                         portsWithRemovedValues:portsToRemove
                                   registerUndo:YES
                               breakConnections:NO];
}

#pragma mark - External Component Container

- (nullable DEExternalComponent *)findExternalComponentInCurrentPatchStackWithPrototype:(NSString *)prototype
{
  DEExternalComponent *component = [self.modelController.composition externalComponentWithPrototype:prototype];
  if (component) {
    return component;
  }

  DEExternalComponent *closestParent = [self _externalComponentForIdentifier:self.currentContainerID];
  if (closestParent) {
    if ([closestParent.prototype isEqualToString:prototype]) {
      component = closestParent;
    } else {
      component = [self _container:closestParent hasExternalComponentPrototype:prototype];
    }
    return component;
  }
  return nil;
}

- (nullable DEExternalComponent *)_findExternalComponentInCurrentPatchStackWithID:(DEIdentifier)identifier
{
  DEExternalComponent *component = [self.modelController.composition externalComponentWithID:identifier];
  if (component) {
    return component;
  }

  DEExternalComponent *closestParent = [self _externalComponentForIdentifier:identifier];
  if (closestParent) {
    if (closestParent.identifier == identifier) {
      component = closestParent;
    } else {
      component = [self _container:closestParent hasExternalComponentID:identifier];
    }
    return component;
  }
  return nil;
}

- (nullable DEExternalComponent *)_container:(DEExternalComponent *)container
               hasExternalComponentPrototype:(NSString *)prototype
{
  __block DEExternalComponent *foundExternalComponent;
  [container.directDependencies enumerateKeysAndObjectsUsingBlock:^(
                                  NSString *_Nonnull key, DEExternalComponent *_Nonnull obj, BOOL *_Nonnull stop) {
    if ([obj.prototype isEqualToString:prototype]) {
      foundExternalComponent = obj;
    }
  }];
  return foundExternalComponent;
}

- (nullable DEExternalComponent *)_container:(DEExternalComponent *)container
                      hasExternalComponentID:(DEIdentifier)externalComponentId
{
  __block DEExternalComponent *foundExternalComponent;
  [container.directDependencies enumerateKeysAndObjectsUsingBlock:^(
                                  NSString *_Nonnull key, DEExternalComponent *_Nonnull obj, BOOL *_Nonnull stop) {
    if (obj.identifier == externalComponentId) {
      foundExternalComponent = obj;
    }
  }];
  return foundExternalComponent;
}

- (void)unlinkPatch:(DEIdentifier)patch withPatchName:(NSString *)patchName
{
  NSArray<DEPatchInstance *> *unlinkedPatches = nil;
  // find the patch instance
  DEComponentInstance *instanceToUnlink = [self findInstanceToUnlinkWithIdentifier:patch];

  // find closest insertionModel we could edit
  DEInsertionModel *im = self.rootInsertionModel;
  BOOL currentContainerIsDocumentComponent =
    [self.modelController.composition hasDocumentComponentWithPrototype:self.currentContainer.prototype];
  if (currentContainerIsDocumentComponent) {
    im = self.currentContainerInsertionModel;
  }
  // Sometimes we might be missing the patch in our componentUnlinkInfo. This is because the is unlinking through a context menu, and has not entered the component.
  const BOOL needsToAddIncomingPatchToUnlinkInfo = ![_componentUnlinkInfos any:^BOOL(DEComponentUnlinkInfo *object) {
    return object.instance.identifier == patch;
  }] &&
    !instanceToUnlink.isLocalComponent;

  // when unlinking from either the root or a document component, just initialize with the currentContainer
  if (_componentUnlinkInfos.count == 0 || needsToAddIncomingPatchToUnlinkInfo) {
    [_componentUnlinkInfos
      addObject:[[DEComponentUnlinkInfo alloc] initWithInstance:instanceToUnlink
                                            containerToUnlinkIn:self.currentContainerInsertionModel.patch]];
  }

  DEInsertionModelMainLookup *mainLookup =
    [[DEInsertionModelMainLookup alloc] initWithModelController:self.modelController];
  mainLookup.insertionModel = im;

  im = [im unlinkComponents:_componentUnlinkInfos
                  usingName:patchName
                 mainLookup:mainLookup
          staticValueReader:self.modelController.portValuesManager
            modelController:self.modelController
            unlinkedPatches:&unlinkedPatches];

  DEPatchContainer *containerBeforeUnlinking = self.currentContainer;

  [self insertInsertionModel:im];

  [self _navigateToUnlinkedContainerOf:containerBeforeUnlinking usingUnlinkedPatches:unlinkedPatches];

  for (DEPatchInstance *patchInstance in unlinkedPatches) {
    [self.delegate trackComponentUnlinkAnalytic:patchInstance];
  }
}

- (void)_navigateToUnlinkedContainerOf:(DEPatchContainer *)containerBeforeUnlinking
                  usingUnlinkedPatches:(NSArray<DEPatchInstance *> *)unlinkedPatches
{
  BOOL needsToChangeToLocalContainersAfterUnlinking = ![self canEditModelInCurrentContainer];
  NSArray<NSNumber /* DEIdentifier */ *> *backStack =
    [[[self.patchBackStack identifiers] reverseObjectEnumerator] allObjects];
  BOOL backstackItemContainsDocumentComponent = NO;
  DEPatchContainer *lastDocumentComponent = nil;
  for (NSNumber *identifier in backStack) {
    DEPatchContainer *container = [self.modelController.composition findContainer:identifier.deIdentifierValue];
    if (container && container.isLocalComponent) {
      backstackItemContainsDocumentComponent = YES;
      lastDocumentComponent = container;
      break;
    }
  }

  // navigate to current unlinked container
  if (needsToChangeToLocalContainersAfterUnlinking && unlinkedPatches && unlinkedPatches.count > 0) {
    if (backstackItemContainsDocumentComponent) {
      // In the backstack there are document components. Pop to the deepest/closest one.
      if (lastDocumentComponent) {
        [self popCurrentContainerToIdentifier:lastDocumentComponent.identifier];
      }
    } else {
      [self popCurrentContainerToIdentifier:_modelController.composition.root
                                              .identifier]; // No document components in back stack. Pop to root.
    }

    for (DEPatchInstance *unlinkedPatch in unlinkedPatches) { // Navigate into latest unlinked components
      // navigate through recently unlinked components
      DEComponent *mainComponent;
      if (unlinkedPatch.isLocalComponent) {
        // Since you can't edit single components instances anymore we need to get the main component from the library
        // And edit that.
        mainComponent = [self.modelController.composition documentComponentWithPrototype:unlinkedPatch.prototype];
      } else {
        DEExternalComponent *externalComponent =
          [self findExternalComponentInCurrentPatchStackWithPrototype:unlinkedPatch.prototype];
        if (!externalComponent) {
          return;
        }

        mainComponent = externalComponent.container.component;
      }
      if (!mainComponent) {
        return;
      }

      [self _editMainComponentAndPushOnStack:mainComponent observingInstance:unlinkedPatch.identifier];

      if ([unlinkedPatch.editorData.unlinkedPrototype isEqualToString:containerBeforeUnlinking.prototype]) {
        break;
      }
    }
  } else {
    // In some cases, we till have clean up the editor's unlinkInfo, even though we are not changing containrs.
    [self removeItemsFromUnlinkInfoCollectionAfterContainer:_modelController.editor.currentContainer];
  }
}

- (DEComponentInstance *)findInstanceToUnlinkWithIdentifier:(DEIdentifier)identifier
{
  DEComponentInstance *instanceToUnlink =
    [self.currentContainerInsertionModel.patch findPatchWithIdentifier:identifier];
  if (!instanceToUnlink) {
    // patch is not IN the currentContainer, it IS the currentContainer. So we have the instance in the stack of unlink info.
    instanceToUnlink = [[_componentUnlinkInfos
      de_firstObjectPassingTest:^BOOL(DEComponentUnlinkInfo *_Nonnull object, NSUInteger idx, BOOL *stop) {
        return object.instance.identifier == identifier;
      }] instance];
  }
  return instanceToUnlink;
}

- (NSArray<DEComponentUnlinkInfo *> *)getItemsToUnlink
{
  return _componentUnlinkInfos;
}

#pragma mark - DEPasteboardComponentsFetcher

- (nullable DEPatchContainer *)container
{
  if (self.currentContainer.isLocalComponent) {
    // Document component
    return [_modelController.composition documentComponentWithID:self.currentContainer.identifier];
  } else if (![self canEditModelInCurrentContainer]) {
    // External Component
    return [[[self findExternalComponentInCurrentPatchStackWithPrototype:self.currentContainer.prototype] container]
      component];
  } else if (self.currentContainer.isRoot) {
    // root
    return self.currentContainer;
  }
  return nil;
}

- (nullable DEComponent *)documentComponentWithID:(DEIdentifier)documentComponentId
{
  return [self.modelController.composition documentComponentWithID:documentComponentId];
}

- (NSDictionary<NSString *, DEComponent *> *)documentComponents
{
  if ([self canEditModelInCurrentContainer]) {
    return self.modelController.composition.legacyDocumentComponents;
  }
  return nil;
}

- (NSDictionary<NSString *, DEExternalComponent *> *)externalComponents
{
  if ([self canEditModelInCurrentContainer]) {
    return self.modelController.composition.legacyExternalComponents;
  } else {
    DEExternalComponent *currentExternalContainer =
      [self findExternalComponentInCurrentPatchStackWithPrototype:self.currentContainer.prototype];
    return currentExternalContainer.directDependencies;
  }
}

#pragma mark - Document Gradients

- (NSArray<DEValue *> *)documentGradients
{
  return [self.delegate documentGradientsForEditor:self] ?: @[];
}

- (void)saveDocumentGradient:(DEValue *)gradientValue
{
  [self.delegate editor:self didSaveDocumentGradient:gradientValue];
}

- (void)deleteDocumentGradientAtIndex:(NSUInteger)index
{
  [self.delegate editor:self didDeleteDocumentGradientAtIndex:index];
}

#pragma mark - Document Colors

- (NSArray<DEValue *> *)documentColors
{
  return [self.delegate documentColorsForEditor:self] ?: @[];
}

- (void)saveDocumentColor:(DEValue *)colorValue
{
  [self.delegate editor:self didSaveDocumentColor:colorValue];
}

- (void)deleteDocumentColorAtIndex:(NSUInteger)index
{
  [self.delegate editor:self didDeleteDocumentColorAtIndex:index];
}

@end
