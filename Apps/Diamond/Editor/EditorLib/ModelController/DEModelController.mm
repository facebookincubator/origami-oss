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

#import "DEModelController.h"

#import <unordered_map>
#include <optional>
#include <vector>

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

#import <ComponentLibraryPublishingModel/DEComponentPublishingSystemInfoModel+Mutations.h>
#import <ComponentLibraryPublishingModel/DESystemInfoDetailsModel.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSImage+DecodedImage.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DECommentMembership.h>
#import <EditorLib/DECompositionChangeLog+Private.h>
#import <EditorLib/DEContainerPatchLayouts.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEInsertionModel+UpgradePatches.h>
#import <EditorLib/DEInsertionModel+WirelessMutations.h>
#import <EditorLib/DEJavaScriptSourceChange.h>
#import <EditorLib/DELogHistory.h>
#import <EditorLib/DEModelController+JavaScriptSource.h>
#import <EditorLib/DEModelController+Query.h>
#import <EditorLib/DEModelPatchViewLayoutDelegate.h>
#import <EditorLib/DEPatchLibrary+Private.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+MutationsWithLibrary.h>
#import <EditorLib/DEPatchTypeVarianceManager.h>
#import <EditorLib/DEPatchViewLayout.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorModel/DECompositionDiff+Validation.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEInsertionModelChangeProcessor.h>
#import <EditorModel/DEInsertionModelChangeProcessors.h>
#import <EditorModel/DEModel.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DECoalescedUndoInfo.h>
#import <EditorUtils/DEEditorDefines.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEUndoManager.h>
#import <EditorUtils/NSURL+ContentTypes.h>
#import <EngineBridge/DEBuiltinLibrary.h>
#import <EngineBridge/DEEngineBridge.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Log/DLog.h>
#import <Model/DComponentReference+Mutations.h>
#import <Model/DComponentReference+Prototype.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DComponentReferenceMigrator.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECanvasEditorData+Utils.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DECompactIdentifierRegistry.h>
#import <Model/DEComponentAndValues+Unlinking.h>
#import <Model/DEComponentAndValues+Utils.h>
#import <Model/DEComponentUpgradeResult.h>
#import <Model/DEComponentUpgradeUtils.h>
#import <Model/DEComposition.h>
#import <Model/DECompositionDiff.h>
#import <Model/DECompositionUpgradeResult.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEContainerDiff+GlobalVariables.h>
#import <Model/DEDeltaMainLookup.h>
#import <Model/DEDictionaryBasedStaticPortValueReader.h>
#import <Model/DEGlobalBroadcasterToReceiversState.h>
#import <Model/DEGlobalVariableSyncer.h>
#import <Model/DEInstanceDiff.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DELayerHierarchyDiff.h>
#import <Model/DELayerHierarchyEdit.h>
#import <Model/DELogMessage.h>
#import <Model/DEMainLookup.h>
#import <Model/DEModelControllerForcedMigrations.h>
#import <Model/DEModelUpgradeUtils.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchContainer+Upgrade.h>
#import <Model/DEPatchContainerValidator.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchInstance+JS.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+UnsafeMutations.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchNameLookupInfo.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEPatchUpgradeUtils.h>
#import <Model/DEPortModel+Classifications.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DESelectedDevice.h>
#import <Model/DETypeInfo.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue+Classifications.h>
#import <Model/DEValue+CopyUtils.h>
#import <Model/DEValue+ResourceUtils.h>
#import <Model/DEVirtualPortSyncer.h>
#import <Model/DEWirelessReceiver.h>
#import <Model/DEWirelessReceiverOrigin.h>
#import <Model/DEWirelessReceiverOrigin+GlobalVariables.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <DiamondPreferences/DEPreferences.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DRRenderer.h>
#import <Utils/DDefines.h>
#import <Utils/DEEditorData.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DPair.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSData+DEAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSError+DEAdditions.h>
#import <Utils/NSString+DAdditions.h>
#import <diamond/foundation/builtins.h>
#import <diamond/foundation/media_capture.h>
#import <diamond/foundation/wire_editor_generated.h>
#import <diamond/jscore/jsi_patch.h>
#import <diamond/jscore/jsi_runtime.h>
#import <folly/ScopeGuard.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DEPortValuesManager.h"
#import "DEStyleLibrary.h"

NSString *const DEModelControllerErrorDomain = @"com.facebook.origami.modelController.errors";

static const NSUInteger kChangeLogCapacity = 128;
// Log lines kept for the HUD's log tables and MCP `logs`.
static const NSUInteger kLogHistoryCapacity = 10000;

struct _DEComponentConflicts {
  NSDictionary<NSString *, DEComponentAndValues *> *conflictingDocumentComponents = nil;
  NSDictionary<NSString *, DEComponentAndValues *> *conflictingExternalComponents = nil;

  BOOL areThereAnyComponentConflicts()
  {
    return conflictingDocumentComponents.count > 0 || conflictingExternalComponents.count > 0;
  }
};

struct _DEComponentConflictResult {
  DEInsertionModel *insertionModelWithConflictsHandled = nil;
  NSSet<NSString *> *forcePropagationOfComponents = nil;

  // Stores a lookup from the incoming component prototype to the existing component prototype,
  // so that when we look to update all instances, we can find the old instances when the
  // prototype has changed. If all this code ever only looks at component references, then
  // this would not be necessary and we can just lookup by component reference (as they will
  // be the same minus the version) but that is not the case today.
  NSDictionary<NSString *, NSString *> *updatedPrototypesToCurrentPrototypes = nil;

  NSError *failedWithError = nil;

  BOOL didSucceed()
  {
    return failedWithError == nil;
  }
};

// Containers are immutable, so a cached registry is valid as long as it was built from the current container instance.
struct _DECompactIdentifierRegistryCacheEntry {
  __weak DEPatchContainer *container = nil;
  DECompactIdentifierRegistry *registry = nil;
};

// Comment membership also depends on values (comment sizes) and names, so it is valid for one revision of the document.
struct _DECommentMembershipCacheEntry {
  __weak DEPatchContainer *container = nil;
  uint64_t revision = 0;
  DECommentMembership *membership = nil;
};

@interface DEModelController () <DRDisplayLinkObserver,
                                 DEPortValuesManagerDataSource,
                                 DEPortValuesManagerDelegate,
                                 DEMainLookup,
                                 DEResourceManagerDelegate>

/*
 Instead of using the ivar directly we allow the property synthesis to make the getters / setters so that they are atomic.
 */
@property (atomic, readwrite, copy, nullable) NSArray<DEConnectionModel *> *backwardsEdges;
@property (atomic, readwrite, copy, nullable) NSArray<NSNumber *> *errorPatches;
@property (atomic, readwrite, copy) NSDictionary<NSNumber *, NSNumber *> *loopCounts;
@property (atomic, readwrite, copy, nullable) NSDictionary<NSNumber *, NSArray<DEValue *> *> *fullLoopValues;

@end

@implementation DEModelController {
  NSHashTable<id<DEModelObserver>> *_observers;

  DEInsertionModelChangeProcessors *_changeProcessors;

  std::mutex _batchedPortValuesMutex;
  NSMutableDictionary<NSNumber *, DEValue *> *_batchedPortValuesToChange;

  DEComposition *_Nullable _composition;

  NSMutableSet<NSNumber *> *_dynamicPortsInObservedContext;
  DEIdentifier _observedContainerID;

  // These are exposed as immutable, but internally is mutable.
  DIdentifierMutableDictionary<NSNumber *> *_patchLoopCounts;
  DIdentifierMutableDictionary<NSNumber *> *_layerLoopCounts;

  /// The insertionModel API is main thread only. It could happen tho that
  /// we try to insert a second InsertionModel from the callback of the first
  /// one. This is not supported. The purpose of this ivar is to detect, report
  /// and block InsertionModels from being processed while another one is in flight.
  /// That said, this is a clunky solution that should be replaced by proper
  /// Transation support.
  BOOL _currentlyProcessingAnInsertionModel;
  // Keeps a cache of JSIPatches to determine when it is needed to update inputs/outputs of a patch.
  std::map<std::string, std::shared_ptr<diamond::js::JSIPatch>> _cacheJSIPatches;

  DEPatchPrototypeNameLookup *_prototypeNameLookup;
  DEPatchPrototypeNameLookup *_patchLibraryNameLookup;

  std::unordered_map<DEIdentifier, _DECompactIdentifierRegistryCacheEntry> _compactIdentifierRegistries;
  std::unordered_map<DEIdentifier, _DECommentMembershipCacheEntry> _commentMemberships;

  // Every resource referenced by a static value since the document was loaded. Removals are not tracked: a resource that
  // is no longer referenced keeps its compact identifier, which also keeps it stable across undo.
  NSMutableSet<NSNumber *> *_resourceIdentifiers;
  // The first revision at which each resource was known, to rebuild the resource registry of an earlier revision.
  NSMutableDictionary<NSNumber *, NSNumber *> *_resourceFirstRevisions;
  DECompactIdentifierRegistry *_Nullable _resourceRegistry;

  // An edit can nest, e.g. committing a port value that breaks a connection inserts an insertion model. It is recorded as
  // one change when the outermost level ends. The composition is nil when nothing has changed yet.
  NSUInteger _changeDepth;
  DEComposition *_Nullable _pendingCompositionBefore;
  BOOL _pendingCompositionChanged;
  NSMutableDictionary<NSNumber *, DEValue *> *_pendingPortValuesBefore;
  NSMutableSet<NSNumber *> *_pendingPortsWithoutValueBefore;
}

- (instancetype)initWithEngineBridge:(DEEngineBridge *)engineBridge
                         undoManager:(DEUndoManager *)undoManager
                       initialDevice:(nullable DEDeviceInfo *)device
                     resourceManager:(DEResourceManager *)resourceManager
                        patchLibrary:(DEPatchLibrary *)patchLibrary
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _engineBridge = engineBridge;
  _styleLibrary = [[DEStyleLibrary alloc] initWithEngineBridge:engineBridge undoManager:undoManager];

  _patchLibrary = patchLibrary;

  _device = device;

  _resourceManager = resourceManager;
  _resourceManager.delegate = self;

  _undoManager = undoManager;

  _batchedPortValuesToChange = [NSMutableDictionary dictionary];

  _changeProcessors = [DEInsertionModelChangeProcessors new];

  _changeLog = [[DECompositionChangeLog alloc] initWithCapacity:kChangeLogCapacity];
  auto __weak weakSelf = self;
  _logHistory = [[DELogHistory alloc] initWithCapacity:kLogHistoryCapacity
    revisionProvider:^uint64_t {
      return weakSelf.revision;
    }
    sourceProvider:^DELogSource *(DELogMessage *message, DELogHistoryEntryKind kind) {
      return [weakSelf _logSourceOfMessage:message kind:kind];
    }];
  _pendingPortValuesBefore = [NSMutableDictionary dictionary];
  _pendingPortsWithoutValueBefore = [NSMutableSet set];
  _portValuesManager = [[DEPortValuesManager alloc] initWithDataSource:self mainLookup:self delegate:self];
  _typeVarianceManager = [[DEPatchTypeVarianceManager alloc] initWithPatchLibrary:patchLibrary
                                                                  resourceManager:resourceManager
                                                                portValuesManager:_portValuesManager];

  _patchLoopCounts = [DIdentifierMutableDictionary new];
  _layerLoopCounts = [DIdentifierMutableDictionary new];

  _observers = [NSHashTable weakObjectsHashTable];
  _resourceIdentifiers = [NSMutableSet set];
  _resourceFirstRevisions = [NSMutableDictionary dictionary];
  return self;
}

- (void)setDelegate:(nullable id<DEModelControllerDelegate>)delegate
{
  _delegate = delegate;
}

- (void)loadFromComposition:(DEComposition *)composition andValues:(NSDictionary<NSNumber *, DEValue *> *)values
{
  [_portValuesManager registerInitialValues:values];
  [self _resetResourceIdentifiersWithValues:values];
  [_changeProcessors registerInitialRoot:composition.root];
  [_changeProcessors registerDocumentComponents:composition.legacyDocumentComponents];

  _composition = composition;
  [self _invalidateNameLookup];
  _compactIdentifierRegistries.clear();
  _commentMemberships.clear();

  [_engineBridge updatePatch:composition.root completion:NULL];
  [_engineBridge addOrUpdateDocumentComponents:composition.legacyDocumentComponents
                   andRemoveDocumentComponents:nil
                                    completion:NULL];
  [_engineBridge addOrUpdateExternalComponents:composition.legacyExternalComponents
                   andRemoveExternalComponents:nil
                                    completion:NULL];
  [_engineBridge setValuesForPorts:values completion:NULL];

  [_delegate modelController:self didFinishLoadingInitialComposition:composition];
}

- (void)loadFromSerializedRepresentation:(nullable NSDictionary<NSString *, id> *)serialized
                            documentType:(nullable NSString *)documentType
                             instanceKey:(int32_t)instanceKey
                          withCompletion:(void (^)(DEFileMetadata *_Nullable fileMetadata,
                                                   NSArray<NSError *> *_Nullable warnings,
                                                   NSError *_Nullable error))completion
{
  DEForcedMigrationBlock additionalForcedUpgradeBlock =
    ^DEForcedMigrationResult(DEForcedMigrationResult compositionToUpgrade) {
      return [DEInsertionModel upgradeBuiltinsInComposition:compositionToUpgrade
                                               patchLibrary:self->_patchLibrary
                                           staticPortValues:self->_portValuesManager.staticPortValues];
    };

  auto __weak weakSelf = self;
  QPLMarkerPoint(QPLOrigamiStudioModule.OPEN_DOCUMENT, instanceKey, "START_DESERIALIZE", QPLLogLevelInfo);
  [_engineBridge
    loadFromSerializedRepresentation:serialized
                        documentType:documentType
                         resetOnLoad:YES
        additionalForcedUpgradeBlock:additionalForcedUpgradeBlock
                      withCompletion:^(DEFileMetadata *metadata,
                                       DEComposition *composition,
                                       DEDeviceInfo *device,
                                       DIdentifierDictionary<DEValue *> *rootValues,
                                       DIdentifierDictionary<DEResourceInfo *> *rootResources,
                                       NSDictionary<NSString *, DEComponentAndValues *> *documentComponentsAndValues,
                                       NSDictionary<NSString *, DEStyledSystemInfo *> *systemStyles,
                                       NSDictionary<id, id> *_Nullable oldEditorData,
                                       NSArray<NSError *> *_Nullable warnings,
                                       NSError *_Nullable error) {
                        QPLMarkerPoint(
                          QPLOrigamiStudioModule.OPEN_DOCUMENT, instanceKey, "FINISHED_DESERIALIZE", QPLLogLevelInfo);

                        // We gather up the values for all the containers into one map
                        DIdentifierMutableDictionary<DEValue *> *allValues =
                          [DIdentifierMutableDictionary mutableCopyOf:rootValues];
                        DIdentifierMutableDictionary<DEResourceInfo *> *allResources =
                          [DIdentifierMutableDictionary mutableCopyOf:rootResources];
                        DIdentifierMutableDictionary<DEResourceInfo *> *externalComponentResources =
                          [DIdentifierMutableDictionary new];
                        for (DEComponentAndValues *dc in documentComponentsAndValues.objectEnumerator) {
                          [allValues addEntriesFrom:dc.staticValues];
                          [allResources addEntriesFrom:dc.resources];
                        }
                        for (DEExternalComponent *const ec in composition.externalComponents) {
                          [allValues addEntriesFrom:ec.staticValues];
                          [allResources addEntriesFrom:ec.resources];
                          [externalComponentResources addEntriesFrom:ec.resources];
                          [ec enumerateAllDirectAndTransitiveDependencies:^DEExternalComponentDependencyTraversalNext(
                                DEExternalComponent *dep) {
                            [allValues addEntriesFrom:dep.staticValues];
                            [allResources addEntriesFrom:dep.resources];
                            [externalComponentResources addEntriesFrom:dep.resources];
                            return DEExternalComponentDependencyTraversalKeepTraversing;
                          }];
                        }

                        if (!error) {
                          if (auto strongSelf = weakSelf) {
                            if (![strongSelf->_changeProcessors registerInitialRoot:composition.root] ||
                                ![strongSelf->_changeProcessors
                                  registerDocumentComponents:composition.legacyDocumentComponents]) {
                              error = [NSError invalidCompositionError];
                            }
                          }
                        }

                        if (error) {
                          dispatch_async(dispatch_get_main_queue(), ^{
                            completion(nil, warnings, error);
                          });
                          return;
                        }

                        dispatch_async(dispatch_get_main_queue(), ^{
                          if (auto strongSelf = weakSelf) {
                            strongSelf->_composition = composition;
                            [strongSelf _invalidateNameLookup];
                            strongSelf->_compactIdentifierRegistries.clear();
                            strongSelf->_commentMemberships.clear();
                            [strongSelf->_resourceManager addResourcesAlreadyInEngine:allResources.immutableCopy];
                            [strongSelf->_resourceManager
                              registerPrivateResources:[externalComponentResources.immutableCopy allValues]];

                            if (device) {
                              [strongSelf _setDevice:device];
                              NSString *selectedDeviceColor = composition.root.editorData.selectedDeviceColor;
                              if (selectedDeviceColor && [device.colors containsObject:selectedDeviceColor]) {
                                strongSelf->_deviceColor = selectedDeviceColor;
                              }
                            }

                            DIdentifierDictionary<DEValue *> *const initialValues = allValues.immutableCopy;
                            [strongSelf->_portValuesManager registerInitialValues:initialValues];
                            [strongSelf _resetResourceIdentifiersWithValues:initialValues];

                            [strongSelf->_styleLibrary setStylesCachedInDocumentAlreadyInEngine:systemStyles];

                            [strongSelf->_delegate modelController:strongSelf
                                didFinishLoadingInitialComposition:composition];
                          }

                          completion(metadata, warnings, nil);
                          // This goes to ModelController startObservingExecuting in main thread
                          // (via EditorVC readyForInteraction).
                        });
                      }];
}

- (void)clearComponentSourceUUIDForDuplication
{
  _composition = [_composition compositionWithComponentSourceUUID:[DComponentReferenceSourceUUID empty]];
}

- (void)generateOrDetermineComponentSourceUUIDIfEmpty
{
  if (!_composition.componentSourceUUID.isEmpty) {
    return;
  }

  DComponentReferenceSourceUUID *componentSourceUUID;

  // First, attempt to reuse the systemID if this is a system maker file.
  if (NSString *const systemID = _systemInfoModel.detailsModel.systemID) {
    if ([DComponentReference appearsToBeUUID:systemID]) {
      componentSourceUUID = [DComponentReferenceSourceUUID newWithUUID:systemID];
    }
  }

  if (componentSourceUUID == nil) {
    componentSourceUUID = [DComponentReferenceSourceUUID generate];
  }

  [self _setComponentSourceUUID:componentSourceUUID];
}

- (void)overrideComponentSourceUUID:(DComponentReferenceSourceUUID *)componentSourceUUID
{
  [self _setComponentSourceUUID:componentSourceUUID];
}

- (void)_setComponentSourceUUID:(DComponentReferenceSourceUUID *)componentSourceUUID
{
  // Update our composition with new componentSourceUUID and send to the engine.
  _composition = [_composition compositionWithComponentSourceUUID:componentSourceUUID];
  [self.engineBridge updateComponentSourceUUID:componentSourceUUID completion:nil];
}

- (void)setSystemInfoModel:(nullable DEComponentPublishingSystemInfoModel *)systemInfoModel
{
  _systemInfoModel = systemInfoModel;
  for (id<DEModelObserver> obs in _observers) {
    [obs modelController:self didUpdateSystemInfo:_systemInfoModel];
  }
}

- (void)loadSystemInfoModel:(nullable DEComponentPublishingSystemInfoModel *)systemInfoModel
             withComponents:(nullable NSSet<NSNumber *> *)selectedComponentIdentifiers
{
  // Load components for systemInfoModel in modelController
  NSMutableArray<DEComponent *> *selectedComponents = [NSMutableArray new];
  for (NSNumber *identifier in selectedComponentIdentifiers) {
    if (DEComponent *component = [self.composition documentComponentWithID:identifier.deIdentifierValue]) {
      [selectedComponents addObject:component];
    } else {
      DEReportMustFix(@"Unable to find document component %@ in system model.", identifier);
    }
  }
  DEComponentPublishingSystemInfoModel *systemInfoModelWithComponents =
    [systemInfoModel withComponents:selectedComponents];
  _systemInfoModel = systemInfoModelWithComponents;

  for (id<DEModelObserver> obs in _observers) {
    [obs modelController:self didLoadSystemInfo:_systemInfoModel];
  }
}

- (void)_notifyGraphUpdatedWithDiff:(DECompositionDiff *)diff
{
  DEReportMustFixIfNotMainThread();

  // Update name lookup if components have changed.
  if (diff.updatedComponents.count > 0 || diff.insertedComponents.count > 0 || diff.deletedComponents.count > 0) {
    [self _invalidateNameLookup];
  }

  for (DEComponent *component in diff.deletedComponents.objectEnumerator) {
    _compactIdentifierRegistries.erase(component.identifier);
    _commentMemberships.erase(component.identifier);
  }
  for (DEExternalComponent *externalComponent in diff.deletedExternalComponents.objectEnumerator) {
    _compactIdentifierRegistries.erase(externalComponent.component.identifier);
    _commentMemberships.erase(externalComponent.component.identifier);
  }

  [_delegate modelController:self didUpdateComposition:diff.updatedComposition withDiff:diff];
  for (id<DEModelObserver> obs in _observers) {
    [obs modelController:self didUpdateComposition:diff.updatedComposition withDiff:diff];
  }
}

- (void)_notifyExecuted
{
  DEReportMustFixIfNotMainThread();
  [_delegate modelControllerDidUpdateExecutionContext:self];
  for (id<DEModelObserver> obs in _observers) {
    [obs modelControllerDidUpdateExecutionContext:self];
  }
}

- (void)_setResults:(DIdentifierDictionary<DEValue *> *)changedPortValues
      removedValues:(NSArray<NSNumber *> *)removedValues
        loopedPorts:(NSSet<NSNumber *> *)loopedPorts
     fullLoopValues:(NSDictionary<NSNumber *, NSArray<DEValue *> *> *)fullLoopValues
    patchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
    layerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
       forContainer:(DEIdentifier)observedContainer
     backwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
       errorPatches:(NSArray<NSNumber *> *)errorPatches
        logMessages:(NSArray<DELogMessage *> *)logMessages
    evaluationTimes:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
{
  DEReportMustFixIfNotMainThread();

  // Update anything that needs to reset based on the container changing.
  if (_observedContainerID != observedContainer) {
    [self _setDynamicPortsToObservedContainer:observedContainer];
    _patchLoopCounts = [DIdentifierMutableDictionary new];
    _layerLoopCounts = [DIdentifierMutableDictionary new];

    _observedContainerID = observedContainer;
  }

  [_portValuesManager updateWithEngineUpdatedPorts:changedPortValues
                            portsWithRemovedValues:removedValues
                                 knownDynamicPorts:_dynamicPortsInObservedContext];

  // Maintain pointer equality if not changed, so check equality here.
  if (![_loopedPorts isEqualTo:loopedPorts]) {
    NSSet<NSNumber *> *const snapshot = [loopedPorts copy];
    _loopedPorts = snapshot;
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didUpdateLoopedPorts:snapshot];
    }
  }

  _fullLoopValues = fullLoopValues;

  // Update and notify if we have new patch loop counts.
  if (patchLoopCounts.count > 0) {
    [_patchLoopCounts addEntriesFrom:patchLoopCounts];
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didUpdatePatchLoopCounts:patchLoopCounts];
    }
  }

  // Update and notify if we have new layer loop counts.
  if (layerLoopCounts.count > 0) {
    [_layerLoopCounts addEntriesFrom:layerLoopCounts];
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didUpdateLayerLoopCounts:layerLoopCounts];
    }
  }

  // Model observer maintains pointer equality for this unless it changes.
  if (_backwardsEdges != backwardsEdges) {
    _backwardsEdges = backwardsEdges;
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didUpdateBackwardsEdges:backwardsEdges];
    }
  }

  // Model observer maintains pointer equality for this unless it changes.
  if (_errorPatches != errorPatches) {
    _errorPatches = errorPatches;
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didUpdateErrorPatches:errorPatches];
    }
  }

  [self updateLogMessages:logMessages];

  // Update evaluation times if not measuring (so we make sure it is cleared out), or
  // the current result has measurements. We sample measurements only every N frames,
  // so this avoids clearing them out in between samples.
  if (!DEPreferences.showPatchPerformance || evaluationTimes.count) {
    _evaluationTimes = evaluationTimes;
  }
}

- (NSUInteger)patchLoopCount:(DEIdentifier)patchID
{
  NSNumber *patchLoopCount = [_patchLoopCounts objectForIdentifier:patchID];
  return patchLoopCount.unsignedLongValue;
}

- (NSUInteger)layerLoopCount:(DEIdentifier)patchID
{
  NSNumber *layerLoopCount = [_layerLoopCounts objectForIdentifier:patchID];
  return layerLoopCount.unsignedLongValue;
}

- (void)invalidate
{
  // TODO: stop observing execution
}

/**
 We're listening to the entry and exit of the run loop. So we can group all mutations into a transaction and
 send that to the engine as single batch instead of N separate calls.

 When we draw, the run loop exits and doesn't enter again until mouse up. (In the gesutre handling methods,
 CFRunLoopCopyCurrentMode() returns NULL). Therefore we open/close a transaction within the run loop and between
 exit/entry of the run loop.
 */
- (void)startCoalescingMutations
{
  [[DRDisplayLink sharedDisplayLink] addObserver:self];
}

- (void)displayLinkFiredPreStepFrame
{
  [self _sendBatchedPortValuesToEngine];
}

- (void)_sendBatchedPortValuesToEngine
{
  NSDictionary<NSNumber *, DEValue *> *values;

  {
    std::lock_guard<std::mutex> lock(_batchedPortValuesMutex);
    values = self->_batchedPortValuesToChange; // Not copied, transfering ownership
    self->_batchedPortValuesToChange = [NSMutableDictionary dictionary];
  }

  if (values.count > 0) {
    [self->_engineBridge setValuesForPorts:values completion:NULL];
  }
}

- (void)_updateCompositionWithDiff:(DECompositionDiff *)diff
{
  DEReportMustFixIfNotMainThread();

  [self _beginChange];
  const auto endChange = folly::makeGuard([&] { [self _endChange]; });
  [self _recordCompositionWillChange];

  // NOTE: Um, so registerUndo is totally ignored within DEModelController as only operations
  // within DEEditorViewController currently register undo for patch graph changes. Keeping
  // around so that we can fix this eventually.
  self.composition = diff.updatedComposition;

  [self _notifyGraphUpdatedWithDiff:diff];
}

- (nullable DEComposition *)composition
{
  DEReportMustFixIfNotMainThread();
  return _composition;
}

- (void)setComposition:(DEComposition *)composition
{
  // Important: Any time the composition changes, be sure to also call _notifyGraphUpdatedWithDiff: to inform the listeners. A convenience to do both is _updateCompositionWithDiff:
  DEReportMustFixIfNotMainThread();

  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_composition, composition);
  _composition = composition;
}

#pragma mark - Change Log

- (uint64_t)revision
{
  return _changeLog.revision;
}

- (void)_beginChange
{
  _changeDepth++;
}

- (void)_endChange
{
  _changeDepth--;
  DEComposition *const compositionBefore = _pendingCompositionBefore;
  if (_changeDepth > 0 || !compositionBefore) {
    return;
  }

  [_changeLog recordChangeWithCompositionBefore:compositionBefore
                             compositionChanged:_pendingCompositionChanged
                               portValuesBefore:_pendingPortValuesBefore
                        portsWithoutValueBefore:_pendingPortsWithoutValueBefore];
  _pendingCompositionBefore = nil;
  _pendingCompositionChanged = NO;
  [_pendingPortValuesBefore removeAllObjects];
  [_pendingPortsWithoutValueBefore removeAllObjects];
}

/// Returns NO before a composition is loaded, when there is nothing to record a change against.
- (BOOL)_startPendingChangeIfNeeded
{
  _pendingCompositionBefore = _pendingCompositionBefore ?: _composition;
  return _pendingCompositionBefore != nil;
}

- (void)_recordCompositionWillChange
{
  if ([self _startPendingChangeIfNeeded]) {
    _pendingCompositionChanged = YES;
  }
}

- (void)_recordValue:(nullable DEValue *)oldValue willChangeForPortID:(DEIdentifier)portID
{
  if (![self _startPendingChangeIfNeeded]) {
    return;
  }

  NSNumber *const key = @(portID);
  if (_pendingPortValuesBefore[key] || [_pendingPortsWithoutValueBefore containsObject:key]) {
    return; // Keep the value from before the first change in this edit.
  }
  if (oldValue) {
    _pendingPortValuesBefore[key] = oldValue;
  } else {
    [_pendingPortsWithoutValueBefore addObject:key];
  }
}

- (DEPatchContainer *)root
{
  DEReportMustFixIfNotMainThread();
  return _composition.root;
}

- (void)ensureCorrectDesignSystemsAreCached
{
  if (DEComposition *const composition = self.composition) {
    [_styleLibrary updateListOfUsedDesignSystemsWithComposition:composition
                                               staticPortValues:self.portValuesManager.staticPortValues];
  }
}

- (nonnull id<DEMainLookup>)mainLookup
{
  return self;
}

- (nullable DEComponentAndValues *)documentComponentAndValuesForPrototype:(NSString *)prototype
{
  return [_composition documentComponentAndValuesForPrototype:prototype
                                            changedPortValues:@{}
                                           portValuesToRemove:nil
                                  basePortValuesBeforeChanges:_portValuesManager.staticPortValues
                                              resourceHandler:^DEResourceInfo *_Nonnull(DEIdentifier resourceId) {
                                                return [self->_resourceManager resourceInfoForOpaque:resourceId];
                                              }];
}

#pragma mark - DEMainLookup

- (nullable DEComponentAndValues *)componentAndValuesForInstance:(DEComponentInstance *)componentInstance
{
  if ([self.composition documentComponentWithPrototype:componentInstance.prototype]) {
    return [self documentComponentAndValuesForPrototype:componentInstance.prototype];
  }
  if (auto *const externalComponent = [self.composition externalComponentWithPrototype:componentInstance.prototype]) {
    return externalComponent;
  }
  return [_editor findExternalComponentInCurrentPatchStackWithPrototype:componentInstance.prototype];
}

- (nullable DEComponent *)componentForInstance:(nonnull DEComponentInstance *)componentInstance
{
  return [self.composition documentComponentWithPrototype:componentInstance.prototype]
    ?: [self.composition externalComponentWithPrototype:componentInstance.prototype].component;
}

#pragma mark - Consistent properties

- (NSDictionary<NSNumber *, DEValue *> *)portValues
{
  return self->_portValuesManager.portValues;
}

/// The patch at the end of `path` and the container holding it, walking component instances from `base`.
- (nullable DELogPatchLocation *)_locationAtLogPath:(const diamond::engine::PatchIndexPath &)path
                                      fromContainer:(DEPatchContainer *)base
                                           fromRoot:(BOOL)fromRoot
{
  std::vector<DEIdentifier> ids;
  path.enumerate([&ids](const diamond::engine::PatchID patchID, const diamond::engine::LoopIndex, const size_t) {
    ids.push_back(patchID);
    return true;
  });
  DEPatchContainer *container = base;
  for (size_t i = 0; i < ids.size(); i++) {
    DEPatchInstance *const patch = [container findPatchWithIdentifier:ids[i]];
    if (!patch) {
      return nil;
    }
    if (i == ids.size() - 1) {
      return [[DELogPatchLocation alloc] initWithPatch:patch container:container fromRoot:fromRoot];
    }
    DEComponentInstance *const instance = DESafeCastToClass(patch, DEComponentInstance);
    container = instance ? [self componentForInstance:instance] : nil;
    if (!container) {
      return nil;
    }
  }
  return nil;
}

- (nullable DELogPatchLocation *)locationOfPatchAtLogPath:(DEPatchIndexPathModel *)patchPath
{
  const diamond::engine::PatchIndexPath &path = patchPath.enginePatchIndexPath;
  if (DELogPatchLocation *const location = [self _locationAtLogPath:path
                                                      fromContainer:self.composition.root
                                                           fromRoot:YES]) {
    return location;
  }
  // Main components on the canvas run in their own evaluators, whose paths start inside the main.
  for (DEComponent *component in self.composition.documentComponents) {
    if (DELogPatchLocation *const location = [self _locationAtLogPath:path fromContainer:component fromRoot:NO]) {
      return location;
    }
  }
  return nil;
}

/// The patch or layer that logged a message; for a pressed layer, also the patches whose layer input is that layer.
- (nullable DELogSource *)_logSourceOfMessage:(DELogMessage *)message kind:(DELogHistoryEntryKind)kind
{
  DELogPatchLocation *const location = [self locationOfPatchAtLogPath:message.patchPath];
  if (!location) {
    return nil;
  }
  NSArray<DELogHandler *> *handlers = @[];
  if (kind == DELogHistoryEntryKindViewerClick) {
    const diamond::engine::PatchIndexPath &layerPath = message.patchPath.enginePatchIndexPath;
    const std::optional<diamond::engine::PatchIndexPath> parent = layerPath.parent();
    const diamond::engine::PatchIndexPath base = parent ? *parent : diamond::engine::emptyPatchIndexPath();
    const DEIdentifier layerID = layerPath.lastPatchID();
    NSDictionary<NSNumber *, DEValue *> *const values = [self staticPortValuesForContainer:location.container];
    handlers = [location.container.patchGraph.patches map:^id _Nullable(DEPatchInstance *patch) {
      for (DEPortModel *port in patch.inputs) {
        if (port.isLayerID && values[@(port.identifier)].identifierValue == layerID) {
          return [[DELogHandler alloc]
            initWithPatchPath:[DEPatchIndexPathModel modelWithEnginePatchIndexPath:base.child(patch.identifier, 0)]
                         name:patch.name ?: @""];
        }
      }
      return nil;
    }];
  }
  return [[DELogSource alloc] initWithName:location.patch.name ?: @""
                                 prototype:location.patch.prototype
                                  handlers:handlers];
}

- (void)updateLogMessages:(NSArray<DELogMessage *> *)logMessages
{
  DEReportMustFixIfNotMainThread();

  [_logHistory recordMessages:[logMessages filter:^BOOL(DELogMessage *message) {
                 return message.logType != DELogType::WATCH;
               }]
                         kind:DELogHistoryEntryKindPatch];
  [_logHistory recordWatchMessages:[logMessages filter:^BOOL(DELogMessage *message) {
                 return message.logType == DELogType::WATCH;
               }]];
}

- (void)_updateEditorDataWithBlock:(DEPatchEditorData * (^_Nonnull)(DEPatchEditorData *))editorDataBlock
{
  DEPatchEditorData *oldEditorData = self->_composition.root.editorData;
  if (oldEditorData != nil) {
    DEPatchEditorData *newEditorData = editorDataBlock(oldEditorData);
    if (newEditorData != nil) {
      DERoot *oldRoot = _composition.root;
      DERoot *newRoot = [oldRoot modelByApplyingEditorData:newEditorData];
      DEComposition *newComposition = [_composition compositionWithRoot:newRoot];

      [_engineBridge updatePatch:newRoot completion:NULL];

      DERootDiff *rootDiff = [DERootDiff diffChangesFromRoot:oldRoot toRoot:newRoot];
      [self _updateCompositionWithDiff:[[DECompositionDiff alloc] initWithUpdatedComposition:newComposition
                                                                           changedContainers:@[ rootDiff ]
                                                                          insertedComponents:@{}
                                                                           deletedComponents:@{}
                                                                   updatedExternalComponents:@{}
                                                                  insertedExternalComponents:@{}
                                                                   deletedExternalComponents:@{}]];
    }
  }
}

- (void)setDeviceColor:(nullable NSString *)deviceColor
{
  DEReportMustFixIfNotMainThread();

  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_deviceColor, deviceColor);

  _deviceColor = deviceColor;

  [self _updateEditorDataWithBlock:^DEPatchEditorData *(DEPatchEditorData *oldEditorData) {
    NSString *const oldColor = oldEditorData.selectedDeviceColor;
    return deviceColor == oldColor || [deviceColor isEqual:oldColor]
      ? nil
      : [oldEditorData withSelectedDeviceColor:deviceColor];
  }];
}

#pragma mark -

- (void)setDevice:(nullable DEDeviceInfo *)device
{
  DEReportMustFixIfNotMainThread();

  NSString *const key = device.key;
  if (!device || !key || key.length == 0) {
    return;
  }

  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_device, device);

  [self _setDevice:device];

  [self _updateEditorDataWithBlock:^DEPatchEditorData *(DEPatchEditorData *oldEditorData) {
    if (![key isEqual:oldEditorData.selectedDevice.key]) {
      auto selectedDevice = [[DESelectedDevice alloc] initWithKey:key
                                                       screenSize:device.screenSize
                                                      screenScale:device.screenScale
                                                         platform:device.platform
                                                       deviceType:device.type
                                                 deviceIdentifier:device.deviceIdentifier];
      return [oldEditorData withSelectedDevice:selectedDevice];
    }
    return nil;
  }];
}

- (void)_setDevice:(DEDeviceInfo *)device
{
  _device = device;
  _resourceManager.device = device;

  // Makes this available for patches executing in the engine
  [_engineBridge setDeviceInfo:device completion:NULL];
}

- (void)beginTransaction
{
  [_engineBridge beginTransaction];
}

- (void)commitTransaction
{
  [self _sendBatchedPortValuesToEngine];
  [_engineBridge commitTransactionWithCompletion:NULL];
}

#pragma mark - Execution

- (void)observedEvaluatorDidExecuteWithPortValues:(DIdentifierDictionary<DEValue *> *)enginePortValues
                                    removedValues:(NSArray<NSNumber *> *)removedValues
                                    loopedPortIDs:(NSSet<NSNumber *> *)engineLoopedPortIDs
                                   fullLoopValues:(DIdentifierDictionary<NSArray<DEValue *> *> *)engineFullLoopValues
                                  patchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
                                  layerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
                                     forContainer:(DEIdentifier)observedContainer
                                   backwardsEdges:(NSArray<DEConnectionModel *> *)engineBackwardsEdges
                                     errorPatches:(NSArray<NSNumber *> *)engineErrorPatches
                                      logMessages:(NSArray<DELogMessage *> *)logMessages
                                  evaluationTimes:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
                                       completion:(void (^_Nullable)(void))completion
{
  // This gets call in the RendererBridge's engineCallback queue
  DEReportMustFixIfMainThread();

  // We get the current value for each variable and then do a comparison on the this background thread to see if it has changed at all. If it hasn't
  // changed then we use the old variable directly so that == comparison returns true.
  // It is safe to do on the background thread only because each property is an immutable data type and protected by a synthesized atomic property

  NSDictionary<NSNumber *, NSArray<DEValue *> *> *currentFullLoopValues = self.fullLoopValues;
  NSDictionary<NSNumber *, NSArray<DEValue *> *> *fullLoopValues =
    [currentFullLoopValues isEqualToDictionary:engineFullLoopValues] ? currentFullLoopValues
                                                                     : [engineFullLoopValues copy];

  NSSet<NSNumber *> *currentLoopedPortIDs = self.loopedPorts;
  NSSet<NSNumber *> *loopedPorts =
    [currentLoopedPortIDs isEqualToSet:engineLoopedPortIDs] ? currentLoopedPortIDs : engineLoopedPortIDs;

  NSArray<DEConnectionModel *> *currentBackwardsEdges = self.backwardsEdges;
  NSArray<DEConnectionModel *> *backwardsEdges =
    [currentBackwardsEdges isEqualToArray:engineBackwardsEdges] ? currentBackwardsEdges : [engineBackwardsEdges copy];

  NSArray<NSNumber *> *currentErrorPatches = self.errorPatches;
  NSArray<NSNumber *> *errorPatches =
    [currentErrorPatches isEqualToArray:engineErrorPatches] ? currentErrorPatches : [engineErrorPatches copy];

  auto __weak weakSelf = self;

  // We use CFRunLoop to perform on the main thread because it happens on every runloop,
  // where the dispatch_main_queue might get backed up during an interactive drag.
  [DRunLoopObserver performOnNextRunloop:^{
    auto strongSelf = weakSelf;
    if (!strongSelf) {
      return;
    }

    [strongSelf _setResults:enginePortValues
              removedValues:removedValues
                loopedPorts:loopedPorts
             fullLoopValues:fullLoopValues
            patchLoopCounts:patchLoopCounts
            layerLoopCounts:layerLoopCounts
               forContainer:observedContainer
             backwardsEdges:backwardsEdges
               errorPatches:errorPatches
                logMessages:logMessages
            evaluationTimes:evaluationTimes];
    [strongSelf _notifyExecuted];
    if (completion) {
      completion();
    }
  }];
}

#pragma mark -

- (void)addModelObserver:(id<DEModelObserver>)obs
{
  if ([_observers containsObject:obs]) {
    DEReportMustFix(@"Graph observer added multiple times.");
  } else {
    [_observers addObject:obs];
  }
}

- (void)removeModelObserver:(id<DEModelObserver>)obs
{
  [_observers removeObject:obs];
}

#pragma mark - Undo

- (BOOL)performUndoBackTo:(nullable DEComposition *)composition
          portValuesToAdd:(NSDictionary<NSNumber *, DEValue *> *)portValuesToAdd
       portValuesToRemove:(NSSet<NSNumber *> *)portValuesToRemove
{
  // Note that we get the current composition from target instead of having it passed in. This is on purpose.
  // There are cases when the composition changes without registering an undo, so we can't rely on the undo
  // stack to have the whole story.

  [self _beginChange];
  const auto endChange = folly::makeGuard([&] { [self _endChange]; });

  // Compute a diff to get back to the old DEComposition
  if (DEComposition *const targetComposition = composition) {
    DEComposition *const currentComposition = self.composition;
    if (!currentComposition) {
      return NO;
    }
    // This has a change in composition *and* port values
    DECompositionDiff *undoDiff = [DECompositionDiff diffChangesFromComposition:currentComposition
                                                                  toComposition:targetComposition];

    // Send to engine, which also registers the redo for the port values
    const BOOL success = [self _finishAndApplyValues:portValuesToAdd
                                    removePortValues:portValuesToRemove
                                     uploadResources:nil
                             sendCompositionToEngine:undoDiff
                               startPriorityRenderer:nil];

    if (!success) {
      [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.CompositionMadeInvalidByEdit];
      [[DEFalcoAnalytics sharedAnalytics] logCompositionMadeInvalidByEdit];
      NSBeep();
      return NO;
    }
  } else { // This undo just changes port values
    // Note that we still call "registerUndo:YES" so that the redo will be registered
    [_portValuesManager updateWithPortChangeValues:portValuesToAdd
                            portsWithRemovedValues:portValuesToRemove.allObjects
                                      registerUndo:YES
                                  breakConnections:NO];
  }
  return YES;
}

#pragma mark - Insertion Model

- (nullable DEInsertionModel *)insertionModelForRootWithCurrentFocus:(nullable DEEditorFocus *)currentFocus
{
  DERoot *const root = self.composition.root;
  return root ? [DEInsertionModel modelWithPatch:root values:nil focusAfterInsertion:currentFocus] : nil;
}

- (nullable DEInsertionModel *)insertionModelForContainer:(DEIdentifier)containerId
                                             currentFocus:(nullable DEEditorFocus *)currentFocus
{
  DEPatchContainer *const container = [self.editor findContainerInCurrentPatchStackWithID:containerId];
  return container ? [DEInsertionModel modelWithPatch:container values:nil focusAfterInsertion:currentFocus] : nil;
}

- (void)triedToEditCurrentContainerThatCannotBeEdited
{
  NSString *const prototype = _editor.currentContainer.prototype;
  if (prototype && [_editor findExternalComponentInCurrentPatchStackWithPrototype:prototype]) {
    [self triedToEditExternalComponent];
  }
}

- (void)triedToEditExternalComponent
{
  for (id<DEModelObserver> obs in _observers) {
    [obs modelControllerDidAttemptToEditExternalComponent:self];
  }
}

- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
            priorityRenderer:(nullable DRRenderer *)priorityRenderer
                       error:(NSError *_Nullable *_Nullable)outError
{
  DEReportMustFixIfNotMainThread();
  if (_currentlyProcessingAnInsertionModel) {
    DEReportMustFix(
      @"An insertion model is already being processed but we got a new one, this is not allowed and most likely a bug");
    return NO;
  }
  DEComposition *const composition = self.composition;
  DEPatchContainer *updatedContainer = insertionModel.patch;
  if (!composition || !updatedContainer) {
    if (outError) {
      *outError = [NSError errorWithDomain:DEModelControllerErrorDomain
                                      code:DEModelControllerErrorCodeNonExistentContainer
                                  userInfo:@{
                                    NSLocalizedFailureReasonErrorKey :
                                      NSLocalizedString(@"Insertion Model main container was not found.", nil)
                                  }];
    }
    return NO;
  }
  _currentlyProcessingAnInsertionModel = YES;

  // if current container is an external component, do not commit edit.
  if ([self.editor findExternalComponentInCurrentPatchStackWithPrototype:updatedContainer.prototype]) {
    _currentlyProcessingAnInsertionModel = NO;
    return NO;
  }

  const BOOL wrapInUndoGroup = insertionModel.undoBehavior == DEUndoBehaviorCreateUndoPoint;
  NSSet<NSString *> *forcePropagationOfComponents = [NSSet set];
  NSDictionary<NSString *, NSString *> *updatedPrototypesToCurrentPrototypes = nil;

  if (wrapInUndoGroup) {
    // By opening and closing an undo group we will ensure that the change is not coalesced with any
    // future changes. It will be add one undo command to the stack.
    [self->_undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierInsertInsertionModel];
  }

  const auto insertionModelCleanup = folly::makeGuard([&] {
    if (wrapInUndoGroup) {
      // End undo group
      [self->_undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierInsertInsertionModel];
    }
    self->_currentlyProcessingAnInsertionModel = NO;
  });

  BOOL changesComeFromComponent = (self.root.identifier != updatedContainer.identifier);

  DEPatchContainer *originalPatch;
  if (changesComeFromComponent) {
    originalPatch = [_composition documentComponentWithPrototype:updatedContainer.prototype];
    if (!originalPatch) {
      DEReportMustFix(@"Attempting add an Insertion Model with a root patch or component non-existent");
      if (outError) {
        *outError = [NSError errorWithDomain:DEModelControllerErrorDomain
                                        code:DEModelControllerErrorCodeNonExistentContainer
                                    userInfo:@{
                                      NSLocalizedFailureReasonErrorKey :
                                        NSLocalizedString(@"Insertion Model main container was not found.", nil)
                                    }];
      }
      return NO;
    }

    if (originalPatch.identifier != updatedContainer.identifier) {
      NSString *const message =
        @"Updating directly an instance of a main component is not allowed\n"
         "Consider replacing the code that used to call this:\n"
         "insertion = [insertion insertionModelWithPatch:newPatch];\n"
         "with this:\n"
         "DEPatchInstance *oldPatch = [currentContainer findPatchWithIdentifier:newPatch.identifier];\n"
         "insertion = [insertion insertionModelWithPatch:[currentContainer modelByReplacingPatch:oldPatch withPatch:newPatch]];\n";
      DEReportMustFix(message);
      if (outError) {
        *outError = [NSError
          errorWithDomain:DEModelControllerErrorDomain
                     code:DEModelControllerErrorCodeInvalidInstanceMutation
                 userInfo:@{
                   NSLocalizedFailureReasonErrorKey :
                     NSLocalizedString(@"Updating directly an instance of a main component is not allowed.", nil)
                 }];
      }
      return NO;
    }
  } else {
    originalPatch = self.root;
  }

  // If we had layers before and now have no layers, report a warning, so we can see if this
  // is potentially a cause of catastrophic data loss. Note that this could just be the user
  // selecting all the layers and deleting them, so we only warn instead of must fix.
  DEReportWarningIf(originalPatch.layerHierarchy.root.sublayers.count > 0 &&
                      updatedContainer.layerHierarchy.root.sublayers.count == 0,
                    @"Patch had %lu layers before insertion and will have none after. "
                    @"Either user deleted all for some reason or this is a bug.",
                    originalPatch.layerHierarchy.root.sublayers.count);

  // Let's see if this Insertion Model would cause conflicts in component versions
  // and if so, handle as specified in componentConflictBehavior.
  _DEComponentConflictResult resolvedConflicts = [self _resolveComponentConflictsIn:insertionModel];
  if (!resolvedConflicts.didSucceed()) {
    if (outError) {
      *outError = resolvedConflicts.failedWithError;
    }
    return NO;
  }

  insertionModel = resolvedConflicts.insertionModelWithConflictsHandled;
  forcePropagationOfComponents = resolvedConflicts.forcePropagationOfComponents;
  updatedPrototypesToCurrentPrototypes = resolvedConflicts.updatedPrototypesToCurrentPrototypes;

  updatedContainer = insertionModel.patch;
  NSDictionary<NSNumber *, DEValue *> *values = insertionModel.values;
  NSArray<DEResourceInfo *> *_Nullable resources = insertionModel.resources;
  NSArray<NSNumber *> *_Nullable portValuesToRemove = insertionModel.portValuesToRemove;
  NSDictionary<NSString *, DEComponentAndValues *> *_Nullable insertedComponents = insertionModel.insertedComponents;
  NSDictionary<NSString *, DEExternalComponent *> *_Nullable changedExternalComponents =
    insertionModel.changedExternalComponents;
  NSSet<NSString *> *_Nullable deletedComponents = insertionModel.deletedComponents;

  // If we are inserting any document components, then we need to make sure that it has a
  // valid component reference.
  if (insertedComponents.count) {
    // Make sure that all inserted components have component references.
    insertedComponents = [insertedComponents mapObjects:^id _Nullable(NSString *_Nonnull key,
                                                                      DEComponentAndValues *_Nonnull insertedComponent,
                                                                      BOOL *_Nonnull stop) {
      if (insertedComponent.component.componentReference.isEmpty) {
        insertedComponent = [[DEComponentAndValues alloc]
          initWithMain:[insertedComponent.component
                         modelWithComponentReference:[DComponentReference
                                                       componentReferenceForNewDocumentComponentMain]]
          staticValues:insertedComponent.staticValues
             resources:insertedComponent.resources];
      }
      return insertedComponent;
    }];
  }

  // If we are inserting any external components, then we need to make sure that it has a
  // valid component reference as the library may not be upgraded, yet.
  if (changedExternalComponents.count) {
    // If any external components need migration, then build and run the migrator.
    if ([DComponentReferenceMigrator
          anyExternalComponentsNeedMigrationRecursively:changedExternalComponents.allValues]) {
      // Grab all the existing component references in the document, so that we will properly reuse if inserting again.
      auto *const migrator = [DComponentReferenceMigrator newWithComposition:composition];

      // Remap all the changed external components, recursively.
      changedExternalComponents = [changedExternalComponents
        mapObjects:^id _Nullable(
          NSString *_Nonnull key, DEExternalComponent *_Nonnull changedExternalComponent, BOOL *_Nonnull stop) {
          return [migrator migrateExternalComponentRecursively:changedExternalComponent];
        }];
    }
  }

  // Let's give new layer components a position in canvas
  if (insertedComponents.count) {
    __block CGPoint offset = [self suggestedPositionOfNewArtboard];
    insertedComponents = [insertedComponents mapObjects:^id(NSString *key, DEComponentAndValues *obj, BOOL *stop) {
      DEComponent *component = obj.component;
      DEPatchEditorData *ed = [component.editorData withPosition:CGPointZero];
      DEComponent *existing = [self findExistingComponentMatchingIncoming:obj].component;

      if (component.isLayer) {
        if (existing) {
          auto existingMetadata = existing.editorData.canvasEditorData;
          component = [component modelByApplyingEditorData:[ed withCanvasEditorData:existingMetadata]];
        } else {
          CGSize estimatedComponentSize =
            [component estimatedComponentSizeWithStaticValues:self->_portValuesManager.staticPortValues];
          auto newMetadata = [[DECanvasEditorData alloc] initWithIdentifier:DEIdentifierCreate()
                                                                   position:offset
                                                              resizableSize:CGSizeZero];
          component = [component modelByApplyingEditorData:[ed withCanvasEditorData:newMetadata]];

          offset = CGPointMake(offset.x + estimatedComponentSize.width + 120, offset.y);
        }
      }
      return [obj withUpdatedMain:component];
    }];
  }

  // mainInsertionDiff is the diff for the insertion model, whether it be for a component or the root
  __kindof DEContainerDiff *mainInsertionDiff;

  if (changesComeFromComponent) {
    mainInsertionDiff = [DEComponentDiff diffChangesFromComponent:originalPatch toComponent:updatedContainer];
  } else {
    mainInsertionDiff = [DERootDiff diffChangesFromRoot:originalPatch toRoot:updatedContainer];
  }

  // Initialize the flag that checks if parent containers need a global variable sync
  BOOL needsGlobalVariableSync = NO;
  // Update the global variable state if needed
  if ([mainInsertionDiff changesRequireGlobalVariableSync]) {
    // Grab the old container before it changes
    DEPatchContainer *oldContainer = updatedContainer;
    // Update the container
    updatedContainer = [DEGlobalVariableSyncer syncGlobalVariables:mainInsertionDiff.updatedContainer];
    // Set flag to true if the global proxy ports on this container changed
    needsGlobalVariableSync = [DEGlobalVariableSyncer globalProxyPortsChanged:oldContainer.inputs
                                                                 updatedPorts:updatedContainer.inputs];
    // Recompute the diff
    if (changesComeFromComponent) {
      mainInsertionDiff = [DEComponentDiff diffChangesFromComponent:originalPatch toComponent:updatedContainer];
    } else {
      mainInsertionDiff = [DERootDiff diffChangesFromRoot:originalPatch toRoot:updatedContainer];
    }
  }

  if (originalPatch.identifier == updatedContainer.identifier && !mainInsertionDiff.didAnythingChange &&
      (values.count == 0) && (resources.count == 0) && (!portValuesToRemove || portValuesToRemove.count == 0) &&
      (insertedComponents.count == 0) && (insertionModel.changedComponents.count == 0) &&
      (insertionModel.changedExternalComponents.count == 0) && (deletedComponents.count == 0)) {
    DEReportWarning(@"Attempted to insert current insertion model. No-op.");
    if (outError) {
      *outError = [NSError errorWithDomain:DEModelControllerErrorDomain
                                      code:DEModelControllerErrorCodeNoOpInsertionModel
                                  userInfo:@{
                                    NSLocalizedFailureReasonErrorKey :
                                      NSLocalizedString(@"Attempted to insert current insertion model.", nil)
                                  }];
    }
    // Still a success, just nothing to do
    return YES;
  }

  NSMutableDictionary<NSNumber *, DEValue *> *mutableValuesToAdd = [(values ?: @{}) mutableCopy];
  NSMutableArray<DEResourceInfo *> *mutableResourcesToAdd = [(resources ?: @[]) mutableCopy];

  // Add the values from new components into our values store
  for (DEComponentAndValues *newComponent in insertedComponents.objectEnumerator) {
    [mutableValuesToAdd addEntriesFromDictionary:newComponent.staticValues];
    [mutableResourcesToAdd addObjectsFromArray:newComponent.resources.allValues];
  }
  for (DEExternalComponent *externalComponent in changedExternalComponents.objectEnumerator) {
    [mutableValuesToAdd addEntriesFromDictionary:externalComponent.staticValuesIncludingDependencies];
    [mutableResourcesToAdd addObjectsFromArray:externalComponent.resourcesIncludingDependencies];
  }

  // For any new connection to an input port we need to remove the static value that was on the input port.
  // We do this by adding the input port in the list of port values to remove. If we didn't do this then
  // the undo system wouldn't know about the previous value to restore when undoing a connection.
  NSMutableSet<NSNumber *> *mutableRemovedPortValues =
    [[mainInsertionDiff.patchGraphDiff newlyConnectedInputPorts] mutableCopy];
  [mutableRemovedPortValues addObjectsFromArray:portValuesToRemove];

  // Track analytics for connection events. This diff will contain changes at all levels of the prototype
  // and allows us to track the events here vs in individual mutation calls that exist all over the code

  // Notify observers of connection changes
  if (const auto insertedConnections = mainInsertionDiff.patchGraphDiff.insertedOrChangedConnections.allObjects;
      insertedConnections.count > 0) {
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didAddConnections:insertedConnections];
    }
  }
  if (const auto removedConnections = mainInsertionDiff.patchGraphDiff.deletedConnections.allObjects;
      removedConnections.count > 0) {
    for (id<DEModelObserver> obs in _observers) {
      [obs modelController:self didRemoveConnections:mainInsertionDiff.patchGraphDiff.deletedConnections.allObjects];
    }
  }

  // If a connection was deleted from an input port we want the value for that input port to stay the same.
  // We do that by looking up the value (which was dynamically computed in the engine) and add it to the
  // values to set.
  for (NSNumber *newlyDisconnectedInput in mainInsertionDiff.patchGraphDiff.newlyDisconnectedInputPorts) {
    __block DEValue *value = mutableValuesToAdd[newlyDisconnectedInput]
      ?: [_portValuesManager
           readValueForPortIgnoringDefaultsComponentsAndAttributes:newlyDisconnectedInput.deIdentifierValue];
    if (value) {
      // Find the port and use it to determine whether to write the value. Note that the value
      // could be changed by this method to some other value altogether.
      [updatedContainer
        findPortIdentifier:newlyDisconnectedInput.deIdentifierValue
                 withBlock:^(
                   DEPortModel *_Nonnull port, DEPatchInstance *_Nonnull owner, BOOL isInput, NSUInteger idx) {
                   value = [value valueToCopyAcrossRemovedConnectionToPort:port
                                                              inPatchGraph:updatedContainer.patchGraph];
                 }];

      if (value) {
        // If we have a value, then write it.
        mutableValuesToAdd[newlyDisconnectedInput] = value;
      } else {
        // If we do not, then we want to remove the value set on the port.
        [mutableRemovedPortValues addObject:newlyDisconnectedInput];
      }
    }
  }

  DECompositionDiff *compositionDiff = [self _updateComponentInstances:updatedContainer
                                                         inComposition:composition
                                                    insertedComponents:insertedComponents
                                                     changedComponents:insertionModel.changedComponents
                                             changedExternalComponents:changedExternalComponents
                                                     deletedComponents:deletedComponents
                                           insertionModelContainerDiff:mainInsertionDiff
                                                     mutablePortValues:mutableValuesToAdd
                                             mutablePortValuesToRemove:mutableRemovedPortValues
                                          forcePropagationOfComponents:forcePropagationOfComponents
                                               needsGlobalVariableSync:needsGlobalVariableSync
                                  updatedPrototypesToCurrentPrototypes:updatedPrototypesToCurrentPrototypes];

  const BOOL success = [self _finishAndApplyValues:mutableValuesToAdd
                                  removePortValues:mutableRemovedPortValues
                                   uploadResources:mutableResourcesToAdd
                           sendCompositionToEngine:compositionDiff
                             startPriorityRenderer:priorityRenderer];
  if (!success) {
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.CompositionMadeInvalidByEdit];
    [[DEFalcoAnalytics sharedAnalytics] logCompositionMadeInvalidByEdit];
    if (outError) {
      *outError = [NSError
        errorWithDomain:DEModelControllerErrorDomain
                   code:DEModelControllerErrorCodeNotValidInsertionModel
               userInfo:@{
                 NSLocalizedFailureReasonErrorKey : NSLocalizedString(@"Validation failed for an insertion model.", nil)
               }];
    }
  }
  return success;
}

- (DECompositionDiff *)
             _updateComponentInstances:(__kindof DEPatchContainer *)updatedContainer
                         inComposition:(DEComposition *)composition
                    insertedComponents:(nullable NSDictionary<NSString *, DEComponentAndValues *> *)insertedComponents
                     changedComponents:(nullable NSDictionary<NSString *, DEComponent *> *)changedComponents
             changedExternalComponents:
               (nullable NSDictionary<NSString *, DEExternalComponent *> *)changedExternalComponents
                     deletedComponents:(nullable NSSet<NSString *> *)deletedComponents
           insertionModelContainerDiff:(__kindof DEContainerDiff *)insertionContainerDiff
                     mutablePortValues:(NSMutableDictionary<NSNumber *, DEValue *> *)portValues
             mutablePortValuesToRemove:(NSMutableSet<NSNumber *> *)portValuesToRemove
          forcePropagationOfComponents:(NSSet<NSString *> *)forcePropagationOfComponents
               needsGlobalVariableSync:(BOOL)needsGlobalVariableSync
  updatedPrototypesToCurrentPrototypes:(NSDictionary<NSString *, NSString *> *)updatedPrototypesToCurrentPrototypes
{
  NSDictionary<NSString *, DEComponent *> *insertedMainComponentContainers =
    [insertedComponents mapObjects:^id(NSString *key, DEComponentAndValues *obj, BOOL *stop) {
      return obj.component;
    }];

  NSMutableDictionary<NSString *, DEComponent *> *deletedMainComponentContainers = [NSMutableDictionary dictionary];
  for (NSString *deletedComponentPrototype in deletedComponents) {
    deletedMainComponentContainers[deletedComponentPrototype] =
      [composition documentComponentWithPrototype:deletedComponentPrototype];
    if ([composition externalComponentWithPrototype:deletedComponentPrototype] != nil) {
      DEReportMustFix(
        @"Attempting to delete external component main for prototype %@. This is not allowed. Cached external components should be garbage collected when unreferenced, not explicitly deleted.",
        deletedComponentPrototype);
    }
  }

  NSMutableDictionary<NSString *, DEComponent *> *newCompositionComponents =
    [composition.legacyDocumentComponents mutableCopy];
  [newCompositionComponents addEntriesFromDictionary:insertedMainComponentContainers];
  [newCompositionComponents addEntriesFromDictionary:changedComponents];
  [newCompositionComponents removeObjectsForKeys:deletedComponents.allObjects];

  NSMutableDictionary<NSString *, DEExternalComponent *> *newCompositionExternalComponents =
    [composition.legacyExternalComponents mutableCopy];
  [newCompositionExternalComponents addEntriesFromDictionary:changedExternalComponents];

  // Compute the list of components that we need to propagate to instances
  // We start by marking the ones we got in the argument forcePropagationOfComponents
  NSMutableDictionary<NSString *, DEComponent *> *changedComponentsMutable = [NSMutableDictionary dictionary];
  for (NSString *forcePropagation in forcePropagationOfComponents) {
    DEComponent *_Nullable main =
      newCompositionComponents[forcePropagation] ?: newCompositionExternalComponents[forcePropagation].component;
    if (main) {
      changedComponentsMutable[main.prototype] = main;
    }
  }

  // The presence of a new main component could also signal that an instance needs updating. For example, when
  // a component from the library we have a new main component and an already-existing instance which
  // needs to be updated to match the new local main component
  [changedComponentsMutable addEntriesFromDictionary:insertedMainComponentContainers];

  [changedComponentsMutable addEntriesFromDictionary:changedComponents];

  // When an external component changes then we propogate the changes to all instances. This is effectively
  // upgrading them to the new main component. We filter out changedCompnents down below so that we
  // only propagate the onces that changed inputs/outputs
  for (DEExternalComponent *externalMain in changedExternalComponents.objectEnumerator) {
    changedComponentsMutable[externalMain.prototype] = externalMain.component;
  }

  // Update any instance ports in the updated container
  updatedContainer = [DEVirtualPortSyncer syncPatchContainer:updatedContainer
                                               inComposition:composition
                                          usingContainerDiff:insertionContainerDiff];

  const BOOL isChangeForRoot = (composition.root.identifier == updatedContainer.identifier);

  __kindof DEPatchContainer *newRoot = isChangeForRoot ? updatedContainer : composition.root;

  if (!isChangeForRoot) {
    // If insertionModel.patch is a component and it was not just deleted or just inserted
    // then it is an update so we process that.
    BOOL componentWasJustInserted = insertedComponents[updatedContainer.prototype] != nil;
    BOOL componentWasJustDeleted = [deletedComponents containsObject:updatedContainer.prototype];
    if (!componentWasJustInserted && !componentWasJustDeleted) {
      newCompositionComponents[updatedContainer.prototype] = updatedContainer;
      changedComponentsMutable[updatedContainer.prototype] = updatedContainer;
    }
  }

  // Handle deleting components
  NSMutableDictionary<NSString *, NSMutableSet<NSNumber *> *> *portValuesToRemovedByComponent =
    [NSMutableDictionary dictionary];
  if (deletedComponents.count > 0) {
    // If we are deleting components, deconstruct all their instances in root and other components. We need to do this so the biggest components
    // are deconstructed first. This reveals smaller component instances which will be deconstructed in the next loops.
    NSArray<NSString *> *orderedDeletedComponents =
      [deletedMainComponentContainers orderDictionaryKeysByDependencies:^NSArray<NSString *> *(DEComponent *component) {
        NSArray<NSString *> *dependendentDeletedComponents =
          [component.patchGraph.patches map:^NSString *(DEPatchInstance *subpatch) {
            // Find all subpatches which are instances of another deleted main component
            if ([deletedComponents containsObject:subpatch.prototype]) {
              return subpatch.prototype;
            }
            return nil;
          }];
        return dependendentDeletedComponents;
      }];
    // We reverse the order so that we deconstruct large main components first.
    // The idea is that first we'd deconstruct the Sandwich component instance, which would reveal the Bread and Cheese instances,
    // which we could then deconstruct.
    for (NSString *deletedComponentPrototype in orderedDeletedComponents.reverseObjectEnumerator) {
      if (DEComponentUpgradeResult *rootUngroup =
            [newRoot modelByDeconstructingAllInstancesOfComponent:deletedComponentPrototype
                                                       mainLookup:self.mainLookup
                                                staticValueReader:_portValuesManager
                                                 outAddedPatchIDs:nil]) {
        newRoot = rootUngroup.upgradedRootPatch;
        [portValues addEntriesFromDictionary:rootUngroup.portValuesToAdd];
        [portValuesToRemove unionSet:rootUngroup.portValuesToRemove];
      }

      NSMutableDictionary<NSString *, DEComponent *> *newComponentsToSet = [NSMutableDictionary dictionary];
      for (DEComponent *otherComponent in newCompositionComponents.objectEnumerator) {
        if (DEComponentUpgradeResult *otherMainComponentUngroup =
              [otherComponent modelByDeconstructingAllInstancesOfComponent:deletedComponentPrototype
                                                                mainLookup:self.mainLookup
                                                         staticValueReader:_portValuesManager
                                                          outAddedPatchIDs:nil]) {
          DEComponent *updatedComponent = otherMainComponentUngroup.upgradedRootPatch;
          newComponentsToSet[updatedComponent.prototype] = updatedComponent;
          changedComponentsMutable[updatedComponent.prototype] = updatedComponent;

          [portValues addEntriesFromDictionary:otherMainComponentUngroup.portValuesToAdd];
          [portValuesToRemove unionSet:otherMainComponentUngroup.portValuesToRemove];

          portValuesToRemovedByComponent[updatedComponent.prototype] =
            [otherMainComponentUngroup.portValuesToRemove mutableCopy];
        }
      }
      [newCompositionComponents addEntriesFromDictionary:newComponentsToSet];
    }
  }

  // Handle propagating component changes. Note that this only has to happen when inputs or outputs
  // change as the rest of the component is normalized and does not affect instances.

  NSMutableDictionary<NSString *, DEComponent *> *componentsToPropagateWithNormalization =
    [NSMutableDictionary dictionary];
  // Then, in the changed components dictionary we have only document components
  // so we can check if any inputs or outputs changed
  for (NSString *changedPrototype in changedComponentsMutable) {
    DEComponent *changed = changedComponentsMutable[changedPrototype];
    if ([forcePropagationOfComponents containsObject:changedPrototype]) {
      componentsToPropagateWithNormalization[changedPrototype] = changed;
      continue;
    }

    DEComponent *original = [composition documentComponentWithPrototype:changedPrototype];

    if ((![original.inputs isEqual:changed.inputs]) || (![original.outputs isEqual:changed.outputs])) {
      componentsToPropagateWithNormalization[changedPrototype] = changed;
    }
  }

  DEComposition *updatedComposition =
    [[[composition compositionWithRoot:newRoot] compositionWithLegacyDocumentComponents:newCompositionComponents]
      compositionWithLegacyExternalComponents:newCompositionExternalComponents];

  // If any components need to have changes propagated, adjust the composition now.
  if (componentsToPropagateWithNormalization.count) {
    updatedComposition = [self _propagateChangeToComponents:componentsToPropagateWithNormalization
                                              inComposition:updatedComposition
                                              containerDiff:insertionContainerDiff
                                           baseStaticValues:_portValuesManager.staticPortValues
                                     mutablePortValuesToAdd:portValues
                                  mutablePortValuesToRemove:portValuesToRemove
                             portValuesToRemovedByComponent:portValuesToRemovedByComponent
                                    needsGlobalVariableSync:needsGlobalVariableSync
                       updatedPrototypesToCurrentPrototypes:updatedPrototypesToCurrentPrototypes];
  }
  // If any components changed or deleted, fix the component ordering.
  if (changedComponentsMutable.count || deletedComponents.count) {
    updatedComposition = [updatedComposition compositionByFixingComponentOrderingInRoot];
  }

  // Make sure to sync any inserted components.
  if (insertedComponents.count) {
    updatedComposition = [DEVirtualPortSyncer syncComposition:updatedComposition
                             documentComponentsWithPrototypes:insertedComponents.allKeys];
  }

  return [DECompositionDiff diffChangesFromComposition:composition toComposition:updatedComposition];
}

- (void)updateGlobalReceiversType:(DEGlobalBroadcasterToReceiversState *)broadcasterToReceiverState
               toMatchBroadcaster:(__kindof DEPatchInstance *)patchModel
                         withType:(DETypeInfo *)newTypeInfo
                          andName:(NSString *)newName
                     patchLibrary:(DEPatchLibrary *)patchLibrary
{
  DEComposition *const originalComposition = self.composition;
  if (!originalComposition) {
    return;
  }
  DERoot *newRoot = originalComposition.root;
  NSMutableDictionary<NSString *, DEComponent *> *newCompositionComponents =
    [originalComposition.legacyDocumentComponents mutableCopy];
  NSMutableDictionary<NSString *, NSMutableArray<DEWirelessReceiver *> *> *containersNeedingUpdate =
    [NSMutableDictionary new];
  NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *broadcastersNeedingUpdate = [NSMutableDictionary new];

  NSArray<DEWirelessReceiver *> *receiversToUpdate = [NSArray new];
  NSArray<DEWirelessReceiver *> *portsToUpdate = [NSArray new];

  // Filter the map of broadcasters to associated receivers
  NSDictionary<DEWirelessReceiverOrigin *, NSArray<DEWirelessReceiver *> *> *filteredBroadcastersToReceivers =
    [broadcasterToReceiverState.globalBroadcasterToAllReceivers
      mapObjects:^NSArray<DEWirelessReceiver *> *(
        DEWirelessReceiverOrigin *key, NSArray<DEWirelessReceiver *> *value, __unused BOOL *stop) {
        NSString *name = [key getNameOfWirelessReceiverOrigin];
        DETypeInfo *typeInfo = [key getTypeOfWirelessReceiverOrigin];
        return [name isEqualToString:patchModel.name] && [typeInfo isEqualTo:patchModel.outputs[0].typeInfo] ? value
                                                                                                             : nil;
      }];

  // Filter the map of broadcasters to associated proxy ports
  NSDictionary<DEWirelessReceiverOrigin *, NSArray<DEWirelessReceiver *> *> *filteredBroadcastersToProxyPorts =
    [broadcasterToReceiverState.globalBroadcasterToProxyPorts
      mapObjects:^NSArray<DEWirelessReceiver *> *(
        DEWirelessReceiverOrigin *key, NSArray<DEWirelessReceiver *> *value, __unused BOOL *stop) {
        NSString *name = [key getNameOfWirelessReceiverOrigin];
        DETypeInfo *typeInfo = [key getTypeOfWirelessReceiverOrigin];
        return [name isEqualToString:patchModel.name] && [typeInfo isEqualTo:patchModel.outputs[0].typeInfo] ? value
                                                                                                             : nil;
      }];

  // Add all the broadcasters that need updating to our map
  for (DEWirelessReceiverOrigin *broadcaster in filteredBroadcastersToReceivers.allKeys) {
    // Add the broadcaster to the map of broadcasters needing to be updated
    NSNumber *broadcasterID = @([broadcaster getIdentifierOfGlobalWirelessReceiverOrigin:originalComposition]);
    NSString *broadcasterContainer = [broadcaster getContainerOfWirelessReceiverOrigin];
    if (![broadcastersNeedingUpdate objectForKey:broadcasterContainer]) {
      NSMutableArray<NSNumber *> *broadcasters = [NSMutableArray arrayWithObject:broadcasterID];
      broadcastersNeedingUpdate[broadcasterContainer] = broadcasters;
    } else if (![broadcastersNeedingUpdate[broadcasterContainer] containsObject:broadcasterID]) {
      [broadcastersNeedingUpdate[broadcasterContainer] addObject:broadcasterID];
    }

    // Add the list of receivers for this broadcaster to the list of receivers needing to be updated
    receiversToUpdate = [receiversToUpdate arrayByAddingObjectsFromArray:filteredBroadcastersToReceivers[broadcaster]];
  }

  // Add the other broadcasters that need updating to our map
  for (DEWirelessReceiverOrigin *broadcaster in filteredBroadcastersToProxyPorts.allKeys) {
    // Add the broadcaster to the map of broadcasters needing to be updated
    NSNumber *broadcasterID = @([broadcaster getIdentifierOfGlobalWirelessReceiverOrigin:originalComposition]);
    NSString *broadcasterContainer = [broadcaster getContainerOfWirelessReceiverOrigin];
    if (![broadcastersNeedingUpdate objectForKey:broadcasterContainer]) {
      NSMutableArray<NSNumber *> *broadcasters = [NSMutableArray arrayWithObject:broadcasterID];
      broadcastersNeedingUpdate[broadcasterContainer] = broadcasters;
    } else if (![broadcastersNeedingUpdate[broadcasterContainer] containsObject:broadcasterID]) {
      [broadcastersNeedingUpdate[broadcasterContainer] addObject:broadcasterID];
    }

    // Add the list of proxy ports for this broadcaster to the list of proxy ports needing to be updated
    portsToUpdate = [portsToUpdate arrayByAddingObjectsFromArray:filteredBroadcastersToProxyPorts[broadcaster]];
  }

  // Add the proxy ports that need updating to our map
  for (DEWirelessReceiver *port in portsToUpdate) {
    if (![containersNeedingUpdate objectForKey:port.container]) {
      // First time seeing this container
      NSMutableArray<DEWirelessReceiver *> *receiversAndPorts = [NSMutableArray arrayWithObject:port];
      containersNeedingUpdate[port.container] = receiversAndPorts;
    } else if (![containersNeedingUpdate[port.container] containsObject:port]) {
      [containersNeedingUpdate[port.container] addObject:port];
    }
  }

  // Add the global receivers that need updating to our map
  for (DEWirelessReceiver *receiver in receiversToUpdate) {
    if (![containersNeedingUpdate objectForKey:receiver.container]) {
      // First time seeing this container
      NSMutableArray<DEWirelessReceiver *> *receiversAndPorts = [NSMutableArray arrayWithObject:receiver];
      containersNeedingUpdate[receiver.container] = receiversAndPorts;
    } else if (![containersNeedingUpdate[receiver.container] containsObject:receiver]) {
      [containersNeedingUpdate[receiver.container] addObject:receiver];
    }
  }

  // Get the dependency order of components
  NSArray<NSString *> *orderedContainers = [self.composition componentPrototypesInDependencyOrder];
  orderedContainers = [orderedContainers arrayByAddingObject:@"root"];
  // Keep track of if the broadcaster is found in a container
  BOOL broadcasterFound = NO;
  for (NSString *prototype in orderedContainers) {
    __kindof DEPatchContainer *container =
      [prototype isEqualToString:@"root"] ? newRoot : newCompositionComponents[prototype];
    // Look to see if the container has any of the global broadcasters we are modifying
    if (NSMutableArray<NSNumber *> *broadcastersInCurrentContainer = broadcastersNeedingUpdate[prototype]) {
      for (NSNumber *identifier in broadcastersInCurrentContainer) {
        if (DEPatchInstance *currentGlobalBroadcaster =
              [container findPatchWithIdentifier:identifier.deIdentifierValue]) {
          // Grab the global broadcaster
          if (identifier.deIdentifierValue == patchModel.identifier) {
            // We have found the original broadcaster that changed type
            broadcasterFound = YES;
          }

          // See if the type needs to be changed
          if (![currentGlobalBroadcaster.outputs[0].typeInfo isEqualTo:newTypeInfo]) {
            // Change the global broadcaster's type
            DEPatchInstance *newBroadcaster = [currentGlobalBroadcaster modelByChangingVariantType:newTypeInfo.type
                                                                                           subtype:newTypeInfo.subtype
                                                                                 usingPatchLibrary:patchLibrary];
            if (newBroadcaster) {
              container = [container modelByReplacingPatch:currentGlobalBroadcaster withPatch:newBroadcaster];
            }
          }

          // See if the name needs to be changed
          if (![currentGlobalBroadcaster.name isEqualToString:newName]) {
            DEPatchInstance *newBroadcaster = [currentGlobalBroadcaster modelByChangingName:newName];
            container = [container modelWithUpdate:newBroadcaster];
          }
        }
      }
    }

    // See if there are entries in the map of receivers and ports for this container
    if (NSMutableArray<DEWirelessReceiver *> *receiversAndPorts = containersNeedingUpdate[prototype]) {
      for (DEWirelessReceiver *globalVariable in receiversAndPorts) {
        // Update the receivers and ports with the new type
        DEPatchInstance *receiverPatch = [container findPatchWithIdentifier:globalVariable.receiverPatchID];
        if (receiverPatch.isComponent) {
          // This receiver is a global proxy port
          // Search for the proxy port on the parent container
          __block DEPortModel *oldPort = nil;
          __block DEPatchInstance *portOwner = nil;
          [container.patchGraph
            findPortWithIdentifier:globalVariable.receiverPortID
                    withFoundBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                      oldPort = port;
                      portOwner = owner;
                    }];

          // Confirm that the port was found
          if (oldPort && portOwner) {
            BOOL nameChanged = NO;
            BOOL typeChanged = NO;
            // See if the type needs to be changed
            if (![oldPort.typeInfo isEqualTo:newTypeInfo]) {
              DEPortModel *newPort = [oldPort modelWithTypeInfo:newTypeInfo];
              if (newPort) {
                portOwner = [portOwner modelByUpdatingPort:newPort];
                typeChanged = YES;
              }
            }

            // See if the name needs to be changed
            if (![oldPort.name isEqualToString:newName]) {
              DEPortModel *newPort = [oldPort modelWithName:newName];
              if (newPort) {
                // Update the instance
                portOwner = [portOwner modelByUpdatingPort:newPort];
                nameChanged = YES;
              }
            }

            if (nameChanged || typeChanged) {
              container = [container modelWithUpdate:portOwner];
            }
          }
        } else if (receiverPatch.isGlobalWirelessReceiver) {
          // See if the type needs to be changed
          if (![receiverPatch.inputs[0].typeInfo isEqualTo:newTypeInfo]) {
            // Change the receiver's type
            DEPatchInstance *newPatch = [receiverPatch modelByChangingVariantType:newTypeInfo.type
                                                                          subtype:newTypeInfo.subtype
                                                                usingPatchLibrary:patchLibrary];
            if (newPatch) {
              container = [container modelByReplacingPatch:receiverPatch withPatch:newPatch];
            }
          }
          // See if the name needs to be changed
          if (![receiverPatch.name isEqualToString:newName]) {
            // Change the receiver's name
            DEPatchInstance *newPatch = [receiverPatch modelByChangingName:newName];
            if (newPatch) {
              container = [container modelWithUpdate:newPatch];
            }
          }
        }
      }

      // Run global variable sync on this component
      container = [DEGlobalVariableSyncer syncGlobalVariables:container];

      // Update the container in the list of components/new root
      if (container.isRoot) {
        newRoot = container;
      } else {
        newCompositionComponents[container.prototype] = container;
      }
    }
    // Skip any other component since there are no receivers or ports to update
  }

  if (!broadcasterFound) {
    // Original broadcaster was never found
    return;
  }

  // Create the new composition
  DEComposition *updatedComposition = [[originalComposition compositionWithRoot:newRoot]
    compositionWithLegacyDocumentComponents:newCompositionComponents];
  // Create the composition diff from the new composition
  DECompositionDiff *compositionDiff = [DECompositionDiff diffChangesFromComposition:originalComposition
                                                                       toComposition:updatedComposition];

  [self _finishAndApplyValues:@{}
             removePortValues:[NSSet new]
              uploadResources:nil
      sendCompositionToEngine:compositionDiff
        startPriorityRenderer:nil];
}

- (void)deleteMainComponentByReplacingInstancesWithNewComponent:(DEExternalComponent *)newMainComponentNormalized
                                          mainComponentToDelete:(NSString *)mainComponentToDelete
{
  DEComposition *const composition = self.composition;
  if (!composition) {
    return;
  }

  DEComponent *newMainComponent = newMainComponentNormalized.component;
  if (!newMainComponent || !DEPatchPrototypeLocalComponent(mainComponentToDelete)) {
    DEReportMustFix(@"You need to provide an external component (and no document components)");
    return;
  }

  if (DEPatchPrototypeLocalComponent(newMainComponent.prototype)) {
    DEReportMustFix(@"This is only tested to update document components to library components");
    return;
  }

  NSMutableDictionary<NSNumber *, DEValue *> *portValuesToAdd = [NSMutableDictionary new];
  NSMutableSet<NSNumber *> *portValuesToRemove = [NSMutableSet new];
  [portValuesToAdd addEntriesFromDictionary:newMainComponentNormalized.staticValuesIncludingDependencies];

  NSDictionary<NSString *, NSString *> *updatedPrototypesToCurrentPrototypes =
    [mainComponentToDelete isEqual:newMainComponent.prototype] ? nil
                                                               : @{newMainComponent.prototype : mainComponentToDelete};

  DEComposition *updatedComposition =
    [self _propagateChangeToComponents:[@{mainComponentToDelete : newMainComponent} mutableCopy]
                             inComposition:composition
                             containerDiff:nil
                          baseStaticValues:_portValuesManager.staticPortValues
                    mutablePortValuesToAdd:portValuesToAdd
                 mutablePortValuesToRemove:portValuesToRemove
            portValuesToRemovedByComponent:nil
                   needsGlobalVariableSync:NO
      updatedPrototypesToCurrentPrototypes:updatedPrototypesToCurrentPrototypes];

  // Remove the old main component
  auto documentComponents =
    [updatedComposition.legacyDocumentComponents dictionaryByRemovingObjectForKey:mainComponentToDelete];
  updatedComposition = [updatedComposition compositionWithLegacyDocumentComponents:documentComponents];
  updatedComposition = [updatedComposition compositionByFixingComponentOrderingInRoot];

  if (newMainComponentNormalized) { // TODO: This parameter should be always required
    // Add the new one
    auto externalComponents =
      [updatedComposition.legacyExternalComponents dictionaryBySettingObject:newMainComponentNormalized
                                                                      forKey:newMainComponent.prototype];
    updatedComposition = [updatedComposition compositionWithLegacyExternalComponents:externalComponents];
  }

  DECompositionDiff *compositionDiff = [DECompositionDiff diffChangesFromComposition:composition
                                                                       toComposition:updatedComposition];

  [self _finishAndApplyValues:portValuesToAdd
             removePortValues:portValuesToRemove
              uploadResources:nil
      sendCompositionToEngine:compositionDiff
        startPriorityRenderer:nil];
}

/**
 This builds a map for each component that has a virtual sublayer main mapping the prototype of that
 component to a pair with the virtual sublayer main and whether it has changed.

 This is passed down to keep virtual ports in sync when updating components.
 */
- (NSDictionary<NSString *, DPair<DEComponent *, NSNumber *> *> *)
  _virtualSublayerMainsInComposition:(DEComposition *)originalComposition
               withChangedComponents:(NSDictionary<NSString *, DEComponent *> *)changedComponents
{
  NSMutableDictionary<NSString *, DPair<DEComponent *, NSNumber *> *> *virtualSublayerMains = [NSMutableDictionary new];

  NSMutableDictionary<NSString *, NSString *> *virtualSublayerToComponent = [NSMutableDictionary new];

  // First, get a map from document components to their virtual sublayer mains and mark as unchanged.
  for (DEComponent *const component in originalComposition.documentComponents) {
    NSString *const prototype = component.prototype;
    if (DEComponent *virtualSublayerMain = [originalComposition virtualSublayerMainForComponentPrototype:prototype]) {
      virtualSublayerMains[prototype] = [DPair<DEComponent *, NSNumber *> newWithFirst:virtualSublayerMain second:@NO];
      // Track the mapping of this virtual sublayer to its component so we can update this below.
      virtualSublayerToComponent[virtualSublayerMain.prototype] = prototype;
    }
  }

  // Next, get a map from external components to their virtual sublayer mains and mark as unchanged.
  for (DEExternalComponent *const externalComponent in originalComposition.externalComponents) {
    NSString *const prototype = externalComponent.prototype;
    if (DEComponent *virtualSublayerMain = [originalComposition virtualSublayerMainForComponentPrototype:prototype]) {
      virtualSublayerMains[prototype] = [DPair<DEComponent *, NSNumber *> newWithFirst:virtualSublayerMain second:@NO];
    }
  }

  // Finally, check for changed components to mark virtual sublayer mains as changed.
  [changedComponents enumerateKeysAndObjectsUsingBlock:^(
                       NSString *_Nonnull prototype, DEComponent *_Nonnull component, BOOL *_Nonnull stop) {
    if (component.isVirtualLayer) {
      // If this is a virtual layer and we know the parent, then add the changed version into the map as updated.
      if (NSString *parentComponentPrototype = virtualSublayerToComponent[prototype]) {
        virtualSublayerMains[parentComponentPrototype] = [DPair<DEComponent *, NSNumber *> newWithFirst:component
                                                                                                 second:@YES];
      }
    } else if (DEExternalComponent *externalComponent =
                 [originalComposition externalComponentWithPrototype:prototype]) {
      // Whenever an external component changes, if it has a virtual sublayer, it will be inside its
      // direct dependencies and we will not see it updated outside, so this map will never get it.
      // So we just prepare this by adding all external components with virtual sublayers to this map,
      // so we will always check these for virtual port changes when upgraded.
      if (DEComponent *virtualSublayerMain = [originalComposition virtualSublayerMainForComponentPrototype:prototype]) {
        virtualSublayerMains[prototype] = [DPair<DEComponent *, NSNumber *> newWithFirst:virtualSublayerMain
                                                                                  second:@YES];
      }
    }
  }];

  return [virtualSublayerMains copy];
}

/*
 The dictionary of changed components is a little different than most places. The string is the prototype of the *instances*,
 which is usually the same as the main, but sometimes it is different!

 The usual case:
 - {documentComponentMain.prototype : documentComponentMain}

 When we are replacing document component instances to point to a library component:
 - {oldDocumentComponent.prototype : newSystemComponentMain}
 */
- (DEComposition *)_propagateChangeToComponents:(NSDictionary<NSString *, DEComponent *> *)changedComponents
                                  inComposition:(DEComposition *)originalComposition
                                  containerDiff:(__kindof DEContainerDiff *)diff
                               baseStaticValues:(DIdentifierDictionary<DEValue *> *)baseStaticValues
                         mutablePortValuesToAdd:(NSMutableDictionary<NSNumber *, DEValue *> *)portValuesToAdd
                      mutablePortValuesToRemove:(NSMutableSet<NSNumber *> *)portValuesToRemove
                 portValuesToRemovedByComponent:
                   (NSMutableDictionary<NSString *, NSMutableSet<NSNumber *> *> *)portValuesToRemovedByComponent
                        needsGlobalVariableSync:(BOOL)needsGlobalVariableSync
           updatedPrototypesToCurrentPrototypes:
             (NSDictionary<NSString *, NSString *> *)updatedPrototypesToCurrentPrototypes
{
  auto virtualSublayerMains = [self _virtualSublayerMainsInComposition:originalComposition
                                                 withChangedComponents:changedComponents];

  NSMutableDictionary<NSString *, DEComponent *> *pending = [changedComponents mutableCopy];
  DERoot *newRoot = originalComposition.root;
  NSMutableDictionary<NSString *, DEComponent *> *newCompositionComponents =
    [originalComposition.legacyDocumentComponents mutableCopy];
  while (pending.count > 0) {
    NSString *instancePrototypeToUpdate = pending.keyEnumerator.nextObject;
    DEComponent *changedComponent = pending[instancePrototypeToUpdate];
    [pending removeObjectForKey:instancePrototypeToUpdate];

    // If we are doing a replacement where the component prototypes do not match before and after the replacement,
    // we will have that mapping stored in this dictionary. This can happen if we are upgrading a component where
    // we matched based on the component reference but the prototype changed (probably because prototype is based
    // on the name of the component and changing the name would change the prototype but not the component reference).
    // So if this happens, we need to use the lookup to find the prototype that currently exists in the composition
    // so that we will actually find and replace instances of the component.
    if (auto *const currentPrototype = updatedPrototypesToCurrentPrototypes[instancePrototypeToUpdate]) {
      instancePrototypeToUpdate = currentPrototype;
    }

    if (DEPatchPrototypeLocalComponent(changedComponent.prototype)) {
      newCompositionComponents[changedComponent.prototype] = changedComponent;
    }

    NSMutableSet<NSNumber *> *portValuesToRemoveInThisComponent =
      portValuesToRemovedByComponent[changedComponent.prototype];
    if (!portValuesToRemoveInThisComponent) {
      portValuesToRemoveInThisComponent = [NSMutableSet new];
    }

    DIdentifierDictionary<DEValue *> *componentValues = findAllStaticValues(
      changedComponent, portValuesToAdd, portValuesToRemove, baseStaticValues, portValuesToRemoveInThisComponent, nil);

    // First, update the root to upgrade any instances of this component
    if (DEComponentUpgradeResult *rootUpgrade =
          upgradeAllInstancesOfComponentIfRequiredIn(newRoot,
                                                     instancePrototypeToUpdate,
                                                     diff,
                                                     self.patchLibrary,
                                                     portValuesToAdd,
                                                     baseStaticValues,
                                                     changedComponent,
                                                     componentValues,
                                                     portValuesToRemoveInThisComponent,
                                                     virtualSublayerMains,
                                                     needsGlobalVariableSync)) {
      newRoot = rootUpgrade.upgradedRootPatch;
      [portValuesToAdd addEntriesFromDictionary:rootUpgrade.portValuesToAdd];
      [portValuesToRemove unionSet:rootUpgrade.portValuesToRemove];
    }

    // Now see if any other components contain this component and they themselves need upgrade
    NSMutableDictionary<NSString *, DEComponent *> *updatedCompositionComponents = [NSMutableDictionary new];
    for (DEComponent *otherComponent in newCompositionComponents.objectEnumerator) {
      if ([otherComponent.prototype isEqualToString:changedComponent.prototype]) {
        continue;
      }
      if (DEComponentUpgradeResult *otherComponentUpgradeResult =
            upgradeAllInstancesOfComponentIfRequiredIn(otherComponent,
                                                       instancePrototypeToUpdate,
                                                       diff,
                                                       self.patchLibrary,
                                                       portValuesToAdd,
                                                       baseStaticValues,
                                                       changedComponent,
                                                       componentValues,
                                                       portValuesToRemoveInThisComponent,
                                                       virtualSublayerMains,
                                                       needsGlobalVariableSync)) {
        [portValuesToAdd addEntriesFromDictionary:otherComponentUpgradeResult.portValuesToAdd];
        [portValuesToRemove unionSet:otherComponentUpgradeResult.portValuesToRemove];

        DEComponent *otherComponentUpdated = otherComponentUpgradeResult.upgradedRootPatch;
        pending[otherComponentUpdated.prototype] = otherComponentUpdated;

        if (DEPatchPrototypeLocalComponent(otherComponentUpdated.prototype)) {
          updatedCompositionComponents[otherComponentUpdated.prototype] = otherComponentUpdated;
        }
      }
    }
    [newCompositionComponents addEntriesFromDictionary:updatedCompositionComponents];
  }
  return [[originalComposition compositionWithRoot:newRoot]
    compositionWithLegacyDocumentComponents:newCompositionComponents];
}

- (BOOL)_finishAndApplyValues:(NSDictionary<NSNumber *, DEValue *> *)values
             removePortValues:(NSSet<NSNumber *> *)portValuesToRemove
              uploadResources:(nullable NSArray<DEResourceInfo *> *)resources
      sendCompositionToEngine:(DECompositionDiff *)compositionDiff
        startPriorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  DEComposition *const composition = self.composition;
  if (!composition) {
    return NO;
  }

  [self _beginChange];
  const auto endChange = folly::makeGuard([&] { [self _endChange]; });

  {
    // Validation
    NSError *validationError = nil;
    const BOOL valid = [compositionDiff validateWithChangeProcessors:_changeProcessors error:&validationError];
    if (!valid) {
      if (validationError) {
        [[NSAlert alertWithError:validationError] runModal];
      }
      return NO;
    }
  }

  {
    // Component reference validation
    NSError *componentReferenceValidationError = nil;
    const BOOL valid = [compositionDiff validateComponentReferencesWithError:&componentReferenceValidationError];
    if (!valid) {
      DEReportMustFix(
        @"Composition does not have valid component references after insertion. Not blocking insertion. Error: %@",
        componentReferenceValidationError.localizedDescription);
    }
  }

  // This code sends things to the engine to be processed async. Please be careful to move any
  // expensive main-thread stuff until after the engine has started processing the frame so that
  // it can happen in parallel.
  [self beginTransaction];

  // Add/Update resources first and call any callbacks to transform values before applying the patch/values to the graph
  [self.resourceManager uploadResourcesToEngine:resources completion:nil];

  for (DEExternalComponent *ex in compositionDiff.insertedExternalComponents.objectEnumerator) {
    [self.resourceManager registerPrivateResources:ex.resourcesIncludingDependencies];
  }

  for (DEExternalComponent *ex in compositionDiff.updatedExternalComponents.objectEnumerator) {
    [self.resourceManager registerPrivateResources:ex.resourcesIncludingDependencies];
  }

  [self _sendCompositionDiffToEngine:compositionDiff];

  // Update values from the insertion models. This is important to register the undo/redo values as well
  [_portValuesManager updateWithPortChangeValues:values
                          portsWithRemovedValues:portValuesToRemove.allObjects
                                    registerUndo:YES
                                breakConnections:NO];

  [self commitTransaction];

  // Get the renderer started ASAP once everything has been sent to the engine, but before we do any other main
  // thread work like informing listeners of changes.
  if (priorityRenderer) {
    [priorityRenderer markTimedActionsAsSentToEngine];
    [[DRDisplayLink sharedDisplayLink] stepImmediately:priorityRenderer];
  }

  // It is important that we are done computing state derived from the insertionModel *before* we register an Undo.
  // For example, it would be bad if we did the component upgrade operation after registering an undo. The port IDs
  // that are calculated during the upgrade must be captured in the undo.
  // Any API that disables registering the composition with the undo manager is probably a bad idea.
  [_undoManager registerUndoComposition:composition];

  // Now that things are sent to the engine so it can process, we can now send the update to the other listeners on the
  // main thread. We do this after the engine so that the main thread and engine thread work in parallel.
  [self _updateCompositionWithDiff:compositionDiff];

  if (DEContainerDiff *observedContextChanges = [compositionDiff diffForChangedContainer:_observedContainerID]) {
    [self _updateDynamicPortsWithPatchGraphDiff:observedContextChanges.patchGraphDiff];
  }

  return YES;
}

- (void)_sendCompositionDiffToEngine:(DECompositionDiff *)compositionDiff
{
  if (DERootDiff *rootDiff = [compositionDiff diffForRoot]) {
    [self->_engineBridge updatePatch:rootDiff.patchGraphDiff.updatedPatch completion:NULL];
  }

  // Document component changes
  if (compositionDiff.insertedComponents.count > 0 || compositionDiff.updatedComponents.count > 0 ||
      compositionDiff.deletedComponents.count > 0) {
    if (compositionDiff.insertedComponents.count > 0) {
      [_changeProcessors registerDocumentComponents:compositionDiff.insertedComponents];
    }
    if (compositionDiff.deletedComponents.count > 0) {
      [_changeProcessors unregisterDocumentComponents:compositionDiff.deletedComponents.allKeys];
    }
    NSDictionary<NSString *, DEComponent *> *addOrUpdateDocumentComponents = nil;
    if (compositionDiff.insertedComponents.count == 0) {
      // Nothing in inserted, so just use updated.
      addOrUpdateDocumentComponents = compositionDiff.updatedComponents;
    } else if (compositionDiff.updatedComponents.count == 0) {
      // Nothing in updated, so just use inserted.
      addOrUpdateDocumentComponents = compositionDiff.insertedComponents;
    } else {
      // Both have something so combine.
      addOrUpdateDocumentComponents =
        [compositionDiff.insertedComponents dictionaryByAddingDictionary:compositionDiff.updatedComponents];
    }
    [_engineBridge addOrUpdateDocumentComponents:addOrUpdateDocumentComponents
                     andRemoveDocumentComponents:compositionDiff.deletedComponents.allKeys
                                      completion:NULL];
  }

  // External component changes
  if (compositionDiff.insertedExternalComponents.count > 0 || compositionDiff.updatedExternalComponents.count > 0 ||
      compositionDiff.deletedExternalComponents.count > 0) {
    NSDictionary<NSString *, DEExternalComponent *> *addOrUpdateExternalComponents = nil;
    if (compositionDiff.insertedExternalComponents.count == 0) {
      // Nothing in inserted, so just use updated.
      addOrUpdateExternalComponents = compositionDiff.updatedExternalComponents;
    } else if (compositionDiff.updatedExternalComponents.count == 0) {
      // Nothing in updated, so just use inserted.
      addOrUpdateExternalComponents = compositionDiff.insertedExternalComponents;
    } else {
      // Both have something so combine.
      addOrUpdateExternalComponents = [compositionDiff.insertedExternalComponents
        dictionaryByAddingDictionary:compositionDiff.updatedExternalComponents];
    }
    [_engineBridge addOrUpdateExternalComponents:addOrUpdateExternalComponents
                     andRemoveExternalComponents:compositionDiff.deletedExternalComponents.allKeys
                                      completion:NULL];
  }
}

- (_DEComponentConflicts)_detectConflictingComponentsInInsertionModel:(DEInsertionModel *)insertionModel
{
  NSSet<NSString *> *conflictDocumentComponentPrototypes = [insertionModel.insertedComponents
    keysOfEntriesPassingTest:^BOOL(NSString *prototype, DEComponentAndValues *incomingDocumentComponent, BOOL *stop) {
      return [self _doesComponentConflictWithExistingDocumentComponent:incomingDocumentComponent];
    }];

  NSDictionary<NSString *, DEComponentAndValues *> *conflictDocumentComponent = [insertionModel.insertedComponents
    mapObjects:^DEComponentAndValues *(NSString *key, DEComponentAndValues *value, __unused BOOL *stop) {
      return [conflictDocumentComponentPrototypes containsObject:key] ? value : nil;
    }];

  NSSet<NSString *> *conflictingExternalComponentPrototypes = [insertionModel.changedExternalComponents
    keysOfEntriesPassingTest:^BOOL(
      NSString *_Nonnull prototype, DEExternalComponent *_Nonnull incomingExternalComponent, BOOL *stop) {
      return [self _doesComponentConflictWithExistingCachedExternalComponent:incomingExternalComponent];
    }];

  NSDictionary<NSString *, DEComponentAndValues *> *conflictExternalComponent =
    [insertionModel.changedExternalComponents
      mapObjects:^DEComponentAndValues *(NSString *key, DEComponentAndValues *value, __unused BOOL *stop) {
        return [conflictingExternalComponentPrototypes containsObject:key] ? value : nil;
      }];

  return {
    .conflictingDocumentComponents = conflictDocumentComponent,
    .conflictingExternalComponents = conflictExternalComponent,
  };
}

/// This helper creates a canonical version of the given component removing all the information that
/// even if it was different between two components, wouldn't make them conflict.
static DEComponentAndValues *_DECanonicalRepresentation(DEComponentAndValues *component)
{
  static DECanvasEditorData *const empty = [[DECanvasEditorData alloc] initWithIdentifier:DEIdentifierInvalid
                                                                                 position:CGPointZero
                                                                            resizableSize:CGSizeZero];

  DEPatchEditorData *ed = component.component.editorData;
  ed = [ed withCanvasEditorData:empty];
  ed = [ed withExpandedLayerGroups:[NSSet set]];
  return [component withUpdatedMain:[component.component modelByApplyingEditorData:ed]];
}

- (BOOL)_incomingWasSystemComponent:(DEComponentAndValues *)incoming
{
  NSString *const unlinkedPrototype = incoming.editorData.unlinkedPrototype;
  if ([unlinkedPrototype hasPrefix:_systemInfoModel.detailsModel.systemID]) {
    return YES;
  }

  NSString *const legacySystemID = _systemInfoModel.detailsModel.legacySystemID;
  if (legacySystemID.length && [unlinkedPrototype hasPrefix:legacySystemID]) {
    return YES;
  }

  DComponentReference *const unlinkedComponentReference = incoming.editorData.unlinkedComponentReferences.firstObject;
  if (unlinkedComponentReference &&
      [unlinkedComponentReference.sourceUUID isEqual:_systemInfoModel.detailsModel.systemID]) {
    return YES;
  }

  return NO;
}

- (nullable DEComponentAndValues *)findExistingComponentMatchingIncoming:(DEComponentAndValues *)incoming
{
  if (DEComponent *existing = [self.composition documentComponentWithPrototype:incoming.prototype]) {
    return [self _componentAndValuesForComponent:existing];
  }

  if (!DEPreferences.enableConflictForSystemComponents) {
    return nil;
  }

  if (_systemInfoModel) {
    if (![self _incomingWasSystemComponent:incoming]) {
      // should only continue if the incoming component was part of the current system
      return nil;
    }
  }

  DEComponentAndValues *matchingComponent = nil;

  for (DEComponent *comp in _composition.documentComponents) {
    DEComponentAndValues *compValues = [self _componentAndValuesForComponent:comp];

    BOOL isPublished = [_systemInfoModel.components containsObject:comp];

    NSString *prototype =
      [compValues publishedPrototypeUsingSystemID:_systemInfoModel.detailsModel.systemID
                                      addPlatform:DEPreferences.addPlatformToSystemComponentPrototypes];
    NSString *legacyPrototype =
      [compValues publishedPrototypeUsingSystemID:_systemInfoModel.detailsModel.legacySystemID
                                      addPlatform:DEPreferences.addPlatformToSystemComponentPrototypes];

    if ([prototype isEqualToString:incoming.editorData.unlinkedPrototype] ||
        [legacyPrototype isEqualToString:incoming.editorData.unlinkedPrototype] ||
        [comp.componentReference isEqual:incoming.editorData.unlinkedComponentReferences.firstObject]) {
      if (isPublished) {
        return compValues;
      } else {
        matchingComponent = compValues;
      }
    }
  }
  return matchingComponent;
}

- (DEComponentAndValues *)_componentAndValuesForComponent:(DEComponent *)comp
{
  NSSet<NSNumber *> *resourceValues = nil;
  DIdentifierDictionary<DEValue *> *staticValues =
    findAllStaticValues(comp, @{}, nil, _portValuesManager.staticPortValues, nil, &resourceValues);

  DIdentifierDictionary<DEResourceInfo *> *resources = [DIdentifierDictionary
    newUsingTemporaryMutableDictionary:^(DIdentifierMutableDictionary *_Nonnull scopedMutableDict) {
      for (NSNumber *resourceValue in resourceValues) {
        DEIdentifier resourceOpaque = resourceValue.deIdentifierValue;
        if (resourceOpaque) {
          scopedMutableDict[resourceOpaque] = [_resourceManager resourceInfoForOpaque:resourceOpaque];
        }
      }
    }];
  return [[DEComponentAndValues alloc] initWithMain:comp staticValues:staticValues resources:resources];
}

- (BOOL)_doesComponentConflictWithExistingDocumentComponent:(DEComponentAndValues *)incomingDocumentComponent
{
  DEComponentAndValues *_Nullable existingDocumentComponent =
    _DECanonicalRepresentation([self documentComponentAndValuesForPrototype:incomingDocumentComponent.prototype]);

  // if this file is a system maker...the incomingDocumentComponent could be an unlinked version of our published components.
  if (!existingDocumentComponent && _systemInfoModel && DEPreferences.enableConflictForSystemComponents) {
    existingDocumentComponent = [self findExistingComponentMatchingIncoming:incomingDocumentComponent];
  }

  const BOOL isAConflict = existingDocumentComponent &&
    ![existingDocumentComponent isKindOfEqual:_DECanonicalRepresentation(incomingDocumentComponent)];
  return isAConflict;
}

- (BOOL)_doesComponentConflictWithExistingCachedExternalComponent:(DEExternalComponent *)incomingExternalComponent
{
  DEExternalComponent *_Nullable existingCachedExternalComponent =
    [self.composition externalComponentWithPrototype:incomingExternalComponent.prototype];
  if (!existingCachedExternalComponent) {
    // If we are unable to find the component using the incoming component prototype, it is possible that the
    // prototype has changed, but we are replacing it based on the component reference. So to make sure that
    // we do not have a copy of this component in the document, we need to fallback and try to lookup by
    // component reference as well, to see if we actually have it or not.
    existingCachedExternalComponent =
      [self.composition externalComponentWithSameMainComponentReference:incomingExternalComponent.componentReference];
  }
  const BOOL isAConflict =
    existingCachedExternalComponent && ![existingCachedExternalComponent isKindOfEqual:incomingExternalComponent];
  return isAConflict;
}

- (NSError *)_recoverableErrorFor:(_DEComponentConflicts)conflicts inInsertionModel:(DEInsertionModel *)insertionModel
{
  NSMutableArray<NSString *> *componentNames = [NSMutableArray array];
  for (NSString *prototype in conflicts.conflictingDocumentComponents) {
    DEComponentAndValues *documentComponent = insertionModel.insertedComponents[prototype];
    if (documentComponent.component.name) {
      [componentNames addObject:documentComponent.component.name];
    }
  }
  for (NSString *prototype in conflicts.conflictingExternalComponents) {
    DEExternalComponent *externalComponentMain = insertionModel.changedExternalComponents[prototype];
    if (externalComponentMain.component.name) {
      [componentNames addObject:externalComponentMain.component.name];
    }
  }

  NSString *localizedDescription = [NSString
    stringWithFormat:NSLocalizedString(
                       @"A different version of the following components already exists in this composition: %@", nil),
                     [componentNames componentsJoinedByString:@", "]];
  NSString *recoverySuggestion = NSLocalizedString(@"How would you like to resolve this conflict?", nil);
  NSError *recoverableError = [NSError errorWithDomain:DEModelControllerErrorDomain
                                                  code:DEModelControllerErrorCodeConflictingComponentsInInsertionModel
                                              userInfo:@{
                                                NSLocalizedDescriptionKey : localizedDescription,
                                                NSLocalizedRecoverySuggestionErrorKey : recoverySuggestion,
                                                NSLocalizedRecoveryOptionsErrorKey : @[
                                                  NSLocalizedString(@"Insert as a new component", nil),
                                                  NSLocalizedString(@"Use version in composition", nil),
                                                  NSLocalizedString(@"Upgrade to new version", nil),
                                                  NSLocalizedString(@"Cancel", nil)
                                                ],
                                              }];
  return recoverableError;
}

- (_DEComponentConflictResult)_resolveComponentConflictsIn:(DEInsertionModel *)conflictingInsertionModel
{
  _DEComponentConflicts conflicts = [self _detectConflictingComponentsInInsertionModel:conflictingInsertionModel];
  DEComponentConflictBehavior componentConflictBehavior = conflictingInsertionModel.componentConflictBehavior;
  BOOL unlinkConflictingExternalComponents = YES;
  NSDictionary<NSString *, DEComponentAndValues *> *conflictingDocumentComponents =
    conflicts.conflictingDocumentComponents;
  NSDictionary<NSString *, DEComponentAndValues *> *conflictingExternalComponents =
    conflicts.conflictingExternalComponents;

  if (!conflicts.areThereAnyComponentConflicts()) {
    return {.insertionModelWithConflictsHandled = conflictingInsertionModel, // turns out there are no conflicts
            .forcePropagationOfComponents = [NSSet set]};
  }

  // The first step, if we are supposed to fail, is to ask the user what they want to do about the conflict
  if (componentConflictBehavior == DEComponentConflictBehaviorFail) {
    if (DEPreferences.promptOnComponentConflict) {
      NSError *recoverableError = [self _recoverableErrorFor:conflicts inInsertionModel:conflictingInsertionModel];
      NSUInteger selectedOption = [self.delegate presentRecoverableErrorModally:recoverableError];
      switch (selectedOption) {
        case 0: {
          componentConflictBehavior = DEComponentConflictBehaviorUnlinkIncomingAndAddAsNewDocumentComponent;
          break;
        }
        case 1: {
          componentConflictBehavior =
            DEComponentConflictBehaviorDiscardIncomingAndUpgradeInstancesToComponentAlreadyInComposition;
          break;
        }
        case 2: {
          componentConflictBehavior = DEComponentConflictBehaviorDiscardExistingAndUpgradeInstancesToIncomingComponent;
          break;
        }
        default: {
          componentConflictBehavior = DEComponentConflictBehaviorFail;
          break;
        }
      }
    } else {
      componentConflictBehavior = DEComponentConflictBehaviorUnlinkIncomingAndAddAsNewDocumentComponent;
      unlinkConflictingExternalComponents = NO;
    }
  }

  // Now that we have asked the user, if they still want to fail, we abort the operation.
  if (componentConflictBehavior == DEComponentConflictBehaviorFail) {
    return
    {
      .failedWithError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:@ {}],
    };
  }

  // Alright, looks like we have to handle conflicts
  DEPatchContainer *updatedContainer = conflictingInsertionModel.patch;
  DEPatchContainer *originalContainer = [self.composition findContainer:updatedContainer.identifier];
  NSDictionary<NSNumber *, DEValue *> *values = conflictingInsertionModel.values;
  NSArray<NSNumber *> *_Nullable portValuesToRemove = conflictingInsertionModel.portValuesToRemove;
  NSDictionary<NSString *, DEComponentAndValues *> *_Nullable insertedComponents =
    conflictingInsertionModel.insertedComponents;
  NSDictionary<NSString *, DEExternalComponent *> *_Nullable changedExternalComponents =
    conflictingInsertionModel.changedExternalComponents;
  NSMutableSet<NSString *> *forcePropagationOfComponents = [NSMutableSet set];
  NSMutableDictionary<NSString *, NSString *> *updatedPrototypesToCurrentPrototypes = [NSMutableDictionary new];

  if (componentConflictBehavior == DEComponentConflictBehaviorUnlinkIncomingAndAddAsNewDocumentComponent) {
    // We are gonna unlink the conflicting components. For that reason,
    // the instances of the conflicting components that were inserted in this Insertion Model
    // need to be upgraded to the unlinked component.
    // We use a diff to detect added instances in the IM.patch so that we can upgrade them.
    DEPatchGraphDiff *diff = [DEPatchGraphDiff diffChangesFromPatch:originalContainer toPatch:updatedContainer];
    NSMutableDictionary<NSString *, NSMutableSet<DEPatchInstance *> *> *mutableAddedInstancesByPrototype =
      [NSMutableDictionary dictionary];
    for (DEPatchInstance *instance in diff.insertedPatchInstances) {
      if (NSString *prototype = instance.prototype) {
        NSMutableSet<DEPatchInstance *> *instances = mutableAddedInstancesByPrototype[prototype];
        if (!instances) {
          instances = [NSMutableSet set];
          mutableAddedInstancesByPrototype[prototype] = instances;
        }
        [instances addObject:instance];
      }
    }
    NSDictionary<NSString *, NSSet<DEPatchInstance *> *> *addedInstancesByPrototype =
      [mutableAddedInstancesByPrototype copy];

    // We are gonna mutate the values and document/external components added in this InsertionModel.
    DIdentifierMutableDictionary<DEValue *> *mutableValuesToAdd =
      [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:values];
    NSMutableSet<NSNumber *> *mutableValuesToRemove = [NSMutableSet setWithArray:portValuesToRemove];
    NSMutableDictionary<NSString *, DEComponentAndValues *> *mutableInsertedComponents =
      [insertedComponents mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, DEExternalComponent *> *mutableChangedExternalComponents =
      [changedExternalComponents mutableCopy] ?: [NSMutableDictionary dictionary];

    /*
     The algorithm goes as follows:
      1. Order all new components (document or external) by dependency order
      2. Process them in that order
        2.1 if it's a conflict unlink
        2.2 if we unlinked, visit all downstread document components and upgrade all instances of the unlinked component if any
     */

    NSDictionary<NSString *, DEComponentAndValues *> *allAddedComponents =
      [mutableInsertedComponents dictionaryByAddingDictionary:mutableChangedExternalComponents];

    // This is a cache of the direct dependencies of a given component
    // This is an optimization so we don't recompute the direct dependencies of a given component many times;
    __block NSMutableDictionary<NSString *, NSSet<NSString *> *> *directDependenciesByPrototype =
      [NSMutableDictionary dictionary];
    NSSet<NSString *> * (^directDependenciesOf)(DEComponentAndValues *) = ^(DEComponentAndValues *component) {
      const auto cached = directDependenciesByPrototype[component.prototype];
      if (cached) {
        return cached;
      }

      // We only care about dependencies that are in the insertion model.
      NSSet<NSString *> *computed = [component.prototypesOfDirectComponentDependencies
        objectsPassingTest:^BOOL(NSString *dependencyPrototype, BOOL *_Nonnull stop) {
          return allAddedComponents[dependencyPrototype] != nil;
        }];

      directDependenciesByPrototype[component.prototype] = computed;
      return computed;
    };
    NSArray<NSString *> *orderedAllAddedComponents =
      [allAddedComponents orderDictionaryKeysByDependencies:^NSArray<NSString *> *(DEComponentAndValues *component) {
        return [directDependenciesOf(component) allObjects];
      }];

    // We go over all added components in reverse dependency order (from inner (leaf) components to outer ones), which is what orderDictionaryKeysByDependencies returns
    for (NSInteger i = 0; i < orderedAllAddedComponents.count; i++) {
      NSString *addedComponentPrototype = orderedAllAddedComponents[i];
      DEComponentAndValues *conflictingComponent = nil;
      BOOL shouldUnlink = NO;

      if (DEComponentAndValues *conflictingDocumentComponent = mutableInsertedComponents[addedComponentPrototype]) {
        // If this document component is not conflicting we leave it alone
        // we check the current set of conflicts AND re-check again becase a component that was not initially conflicting
        // could become a conflict if one of it's dependencies conflicted.
        const BOOL doesItConflict = [conflictingDocumentComponents.allKeys containsObject:addedComponentPrototype] ||
          [self _doesComponentConflictWithExistingDocumentComponent:conflictingDocumentComponent];
        if (doesItConflict) {
          conflictingComponent = conflictingDocumentComponent;
          shouldUnlink = YES; // document components always get unlinked;
        }
      } else if (DEExternalComponent *conflictingExternalComponent =
                   mutableChangedExternalComponents[addedComponentPrototype]) {
        // If this external component is not conflicting we leave it alone
        const BOOL doesItConflict = [conflictingExternalComponents.allKeys containsObject:addedComponentPrototype];
        if (doesItConflict) {
          conflictingComponent = conflictingExternalComponent;

          shouldUnlink = unlinkConflictingExternalComponents;
        }
      }

      // if this added component is not a conflict we leave it alone.
      if (!conflictingComponent) {
        continue;
      }

      DEComponentAndValues *conflictResolvedComponent = nil;
      DEIdentifierMap portMapping = nil;
      id<DEMainLookup> mainLookup =
        [[DEDeltaMainLookup alloc] initWithBaseMainLookup:self.mainLookup
                                       insertedComponents:mutableInsertedComponents
                                        changedComponents:conflictingInsertionModel.changedComponents
                                changedExternalComponents:mutableChangedExternalComponents
                                        deletedComponents:conflictingInsertionModel.deletedComponents];
      if (shouldUnlink) {
        // we unlink the conflicting component
        DECopyForUnlinkingResult *unlinkingResult = [conflictingComponent copyForUnlinkingWithName:nil];
        // it becomes a document component
        conflictResolvedComponent = unlinkingResult.unlinkedComponent;
        portMapping = unlinkingResult.identifierMapFromPreviousMainToNewMain;
        mutableInsertedComponents[conflictResolvedComponent.prototype] = conflictResolvedComponent;
        // If it was an external component, its private dependencies become document components too
        [mutableInsertedComponents addEntriesFromDictionary:unlinkingResult.dependenciesThatBecomeDocumentComponents];

        // The public dependencies of the unlinked component become cached external components only if they don't conflict
        for (DEExternalComponent *dependencyThatBecomesExternalComponent in unlinkingResult
               .dependenciesThatBecomeExternalComponents.objectEnumerator) {
          const BOOL isNewDependencyAConflict =
            [self _doesComponentConflictWithExistingCachedExternalComponent:dependencyThatBecomesExternalComponent];
          if (isNewDependencyAConflict) {
            // if the new dependency is a conflict, we discard it and make sure that all instances are upgraded to the existing main
            // hopefully this is not common. If it is we can handle it by recursively unlink the conflicting dependencies.
            [forcePropagationOfComponents addObject:dependencyThatBecomesExternalComponent.prototype];
          } else {
            // if it's not a conflict we add it as a new cachedExternalComponent
            mutableChangedExternalComponents[dependencyThatBecomesExternalComponent.prototype] =
              dependencyThatBecomesExternalComponent;
          }
        }
      } else {
        // if this particular conflict should not be unlinked, it should be discarded and use the version in composition
        // for that we need to upgrade the instances of this component in other incoming components to the version in the composition
        // this only applies to legacyExternalComponents, so we grab it from there.
        // we want to do the upgrade here because this may modify document components that were originally not conflicting, making them
        // a conflict. So we'd need to unlink those.
        conflictResolvedComponent = [self.composition externalComponentWithPrototype:conflictingComponent.prototype];
        portMapping = DEBestGuessPortMappingBetween(conflictingComponent, conflictResolvedComponent);
      }

      // Update all instances of the unlinked component in other incoming *document* components that depended on the one that was unlinked
      for (NSInteger j = i + 1; j < orderedAllAddedComponents.count; j++) {
        NSString *downstreamComponentPrototype = orderedAllAddedComponents[j];

        // We only upgrade instances inside document components, not external components
        if (DEComponentAndValues *downstreamDocumentComponent =
              mutableInsertedComponents[downstreamComponentPrototype]) {
          BOOL downstreamComponentDependsOnUnlinkedComponent =
            [directDependenciesOf(downstreamDocumentComponent) containsObject:addedComponentPrototype];
          if (downstreamComponentDependsOnUnlinkedComponent) {
            downstreamDocumentComponent =
              [downstreamDocumentComponent upgradeAllComponentInstancesOfMain:conflictingComponent
                                                                       toMain:conflictResolvedComponent
                                              portMappingFromOldMainToNewMain:portMapping
                                                                   mainLookup:mainLookup];
            mutableInsertedComponents[downstreamComponentPrototype] = downstreamDocumentComponent;
          }
        }
      }

      DEDeltaStaticPortValueReader *deltaStaticPortValueReader =
        [[DEDeltaStaticPortValueReader alloc] initWithBaseStaticPortValueReader:self.portValuesManager
                                                                portValuesAdded:mutableValuesToAdd.immutableCopy
                                                              portValuesRemoved:mutableValuesToRemove
                                                                     mainLookup:mainLookup];

      // Upgrade the new instances of the conflicting component to point to the new unlinked document component
      DEComponentUpgradeResult *result =
        [updatedContainer upgradeComponentInstances:addedInstancesByPrototype[addedComponentPrototype].allObjects
                                           fromMain:conflictingComponent
                                             toMain:conflictResolvedComponent
                    portMappingFromOldMainToNewMain:portMapping
                                    portValueReader:deltaStaticPortValueReader];

      updatedContainer = result.upgradedRootPatch;
      [mutableValuesToAdd addEntriesFrom:result.portValuesToAdd];
      [mutableValuesToRemove unionSet:result.portValuesToRemove];

      [mutableInsertedComponents removeObjectForKey:addedComponentPrototype];
      [mutableChangedExternalComponents removeObjectForKey:addedComponentPrototype];
    }

    insertedComponents = mutableInsertedComponents;
    changedExternalComponents = mutableChangedExternalComponents;
    values = mutableValuesToAdd.immutableCopy;
    portValuesToRemove = mutableValuesToRemove.allObjects;
  } else if (componentConflictBehavior ==
             DEComponentConflictBehaviorDiscardIncomingAndUpgradeInstancesToComponentAlreadyInComposition) {
    // Make sure we propagate changes to the conflicting document component so that new instances of the incoming component
    // get upgraded to be instances of the original component but only if inputs/outputs changed as those are still denormalized

    auto *const prototypeReplacements = [DPrototypeReplacementMutableDictionary new];
    auto *const componentReferenceReplacements = [DComponentReferenceReplacementMutableDictionary new];
    for (DEComponentAndValues *incomingConflictingComponent in conflictingDocumentComponents.allValues) {
      DEComponent *const existing = [self findExistingComponentMatchingIncoming:incomingConflictingComponent].component;
      DEComponent *const incoming = insertedComponents[incomingConflictingComponent.prototype].component;

      prototypeReplacements[incoming.prototype] = existing.prototype;
      if (!incoming.componentReference.isEmpty && !existing.componentReference.isEmpty) {
        componentReferenceReplacements[[incoming.componentReference componentReferenceForInstanceOfMain]] =
          [existing.componentReference componentReferenceForInstanceOfMain];
      }
    }

    for (DEComponentAndValues *incomingConflictingComponent in conflictingDocumentComponents.allValues) {
      DEComponent *const existing = [self findExistingComponentMatchingIncoming:incomingConflictingComponent].component;
      DEComponent *const incoming = insertedComponents[incomingConflictingComponent.prototype].component;

      updatedContainer = [updatedContainer containerByReplacingPrototypes:prototypeReplacements
                                                      componentReferences:componentReferenceReplacements];

      if ((![existing.inputs isEqual:incoming.inputs]) || (![existing.outputs isEqual:incoming.outputs])) {
        [forcePropagationOfComponents addObject:incoming.prototype];
      }
    }

    // incoming component could be nested in other insertedComponents, so replace their patches with the incoming
    NSMutableDictionary<NSString *, DEComponentAndValues *> *_Nullable updatedInsertedComponents =
      [insertedComponents mutableCopy];
    for (DEComponentAndValues *cvToUpdate in insertedComponents.allValues) {
      DEComponent *updated = [cvToUpdate.component containerByReplacingPrototypes:prototypeReplacements
                                                              componentReferences:componentReferenceReplacements];
      DEComponentAndValues *updatedCVPrototype = [cvToUpdate withUpdatedMain:updated];
      [updatedInsertedComponents setObject:updatedCVPrototype forKey:cvToUpdate.prototype];
    }
    insertedComponents = updatedInsertedComponents;

    // Discard incoming document components that are conflicts
    insertedComponents = [insertedComponents
      mapObjects:^DEComponentAndValues *(NSString *key, DEComponentAndValues *value, __unused BOOL *stop) {
        return ![conflictingDocumentComponents.allKeys containsObject:key] ? value : nil;
      }];

    // Make sure we propagate changes to the conflicting external component so that new instances of the incoming component
    // get upgraded to be instances of the original component but only if inputs/outputs changed as those are still denormalized
    for (NSString *prototype in conflictingExternalComponents) {
      DEComponent *existing = [self.composition externalComponentWithPrototype:prototype].component;
      DEComponent *incoming = changedExternalComponents[prototype].component;
      if ((![existing.inputs isEqual:incoming.inputs]) || (![existing.outputs isEqual:incoming.outputs])) {
        [forcePropagationOfComponents addObject:prototype];
      }
    }

    // Discard incoming external components that are conflicts
    changedExternalComponents = [changedExternalComponents
      mapObjects:^DEExternalComponent *(NSString *key, DEExternalComponent *value, __unused BOOL *stop) {
        return ![conflictingExternalComponents.allKeys containsObject:key] ? value : nil;
      }];
  } else if (componentConflictBehavior ==
             DEComponentConflictBehaviorDiscardExistingAndUpgradeInstancesToIncomingComponent) {
    // We leave the conflicting components in insertedComponents and changedExternalComponents, so that those become the new mains

    // Make sure we propagate changes to the conflicting document component so that new instances of the incoming component
    // get upgraded to be instances of the original component but only if inputs/outputs changed as those are still denormalized

    auto *const prototypeReplacements = [DPrototypeReplacementMutableDictionary new];
    auto *const componentReferenceReplacements = [DComponentReferenceReplacementMutableDictionary new];
    for (DEComponentAndValues *incomingConflictingComponent in conflictingDocumentComponents.allValues) {
      DEComponent *const existing = [self findExistingComponentMatchingIncoming:incomingConflictingComponent].component;
      DEComponent *const incoming = insertedComponents[incomingConflictingComponent.prototype].component;

      prototypeReplacements[incoming.prototype] = existing.prototype;
      if (!incoming.componentReference.isEmpty && !existing.componentReference.isEmpty) {
        componentReferenceReplacements[[incoming.componentReference componentReferenceForInstanceOfMain]] =
          [existing.componentReference componentReferenceForInstanceOfMain];
      }
    }

    for (DEComponentAndValues *incomingConflictingComponent in conflictingDocumentComponents.allValues) {
      DEComponent *existing = [self findExistingComponentMatchingIncoming:incomingConflictingComponent].component;
      DEComponent *incoming = insertedComponents[incomingConflictingComponent.prototype].component;

      updatedContainer = [updatedContainer containerByReplacingPrototypes:prototypeReplacements
                                                      componentReferences:componentReferenceReplacements];
      incoming = [incoming containerByReplacingPrototypes:prototypeReplacements
                                      componentReferences:componentReferenceReplacements];

      DEPatchInstance *incomingSublayer = [incoming findVirtualSublayer];
      DEPatchInstance *existingSublayer = [existing findVirtualSublayer];

      NSMutableDictionary<NSString *, DEComponentAndValues *> *_Nullable updatedInsertedComponents =
        [insertedComponents mutableCopy];
      // incoming virtual sublayers have prototypes different than what we expect due to unlinking.
      if (incomingSublayer && existingSublayer) {
        auto incomingSublayerCV = [updatedInsertedComponents objectForKey:incomingSublayer.prototype];
        DEReportMustFixIfNil(incomingSublayerCV,
                             @"Expected the inserted components to include component with prototype %@",
                             incomingSublayer.prototype);
        // Update the incoming sublayer CV to mimic the existing sublayer's prototype so that replacement can happen.
        auto updatedSublayerCV = [[DEComponentAndValues alloc]
          initWithMain:[incomingSublayerCV.component modelByChangingPrototype:existingSublayer.prototype]
          staticValues:incomingSublayerCV.staticValues
             resources:incomingSublayerCV.resources];

        [updatedInsertedComponents removeObjectForKey:incomingSublayer.prototype];
        [updatedInsertedComponents setObject:updatedSublayerCV forKey:existingSublayer.prototype];

        NSMutableArray<DEPatchInstance *> *newPatches = [incoming.patchGraph.patches mutableCopy];

        auto idx = [newPatches indexOfObject:incomingSublayer];

        if (idx != NSNotFound) {
          // Update the incoming sublayer instances to mimic the existing sublayer's prototype so that replacement can happen.
          [newPatches replaceObjectAtIndex:idx
                                withObject:[incomingSublayer modelByChangingPrototype:existingSublayer.prototype]];
          incoming = [incoming modelWithSubpatches:[newPatches copy]];
        } else {
          DEReportMustFix(
            @"Expected for the incoming component with Prototype: %@ to have virtual sublayer with prototype:%@",
            incoming.prototype,
            incomingSublayer.prototype);
        }
      }

      // The incoming is slightly different than what we normally expect (since its an unlinked system component).
      // For example, it has editorData.unlinkedPrototype which needs to be wiped, and connections that need to reselect the existings connection identifiers.
      incoming = [incoming unsafe_componentByConformingToComponent:existing];
      [updatedInsertedComponents removeObjectForKey:incomingConflictingComponent.prototype];
      DEComponentAndValues *updatedCV =
        [insertedComponents[incomingConflictingComponent.prototype] withUpdatedMain:incoming];
      [updatedInsertedComponents setObject:updatedCV forKey:incoming.prototype];
      insertedComponents = updatedInsertedComponents;

      // incoming component could be nested in other insertedComponents, so replace their patches with the incoming
      for (DEComponentAndValues *cvToUpdate in insertedComponents.allValues) {
        DEComponent *updated = [cvToUpdate.component containerByReplacingPrototypes:prototypeReplacements
                                                                componentReferences:componentReferenceReplacements];
        DEComponentAndValues *updatedCVPrototype = [cvToUpdate withUpdatedMain:updated];
        [updatedInsertedComponents setObject:updatedCVPrototype forKey:cvToUpdate.prototype];
      }
      insertedComponents = updatedInsertedComponents;

      if ((![existing.inputs isEqual:incoming.inputs]) || (![existing.outputs isEqual:incoming.outputs])) {
        [forcePropagationOfComponents addObject:incoming.prototype];
      }
    }

    [conflictingExternalComponents enumerateKeysAndObjectsUsingBlock:^(NSString *_Nonnull prototype,
                                                                       DEComponentAndValues *_Nonnull externalComponent,
                                                                       BOOL *_Nonnull stop) {
      BOOL forcePropagationOfComponent = NO;

      DEComponent *incoming = changedExternalComponents[prototype].component;

      DEComponent *existing = [self.composition externalComponentWithPrototype:prototype].component;
      if (!existing) {
        // If we did not find the existing component using the prototype, then it is possible that we
        // matched it based on component reference and the prototype is different. In that case, search
        // for it using the component reference to see if we actually have it in the composition.
        existing =
          [self.composition externalComponentWithSameMainComponentReference:externalComponent.componentReference]
            .component;
        if (existing) {
          // If we found it this way, then we need to force propagation, so that we will update all instances
          // with the new component which has a different prototype than the current component.
          forcePropagationOfComponent = YES;
        }
      }

      // If we do not already know we need to force propagation, check if inputs or outputs have
      // changed and force propagation in that case.
      if (!forcePropagationOfComponent &&
          ((![existing.inputs isEqual:incoming.inputs]) || (![existing.outputs isEqual:incoming.outputs]))) {
        forcePropagationOfComponent = YES;
      }

      if (forcePropagationOfComponent) {
        [forcePropagationOfComponents addObject:incoming.prototype];
      }

      // If the prototype is different, then store it in the lookup so that we can know
      // what components to look for for upgrade later.
      if (existing.prototype != nil && incoming.prototype != nil && ![existing.prototype isEqual:incoming.prototype]) {
        updatedPrototypesToCurrentPrototypes[incoming.prototype] = existing.prototype;
      }
    }];
  }

  DEInsertionModel *insertionModelWithConflictsHandled =
    [conflictingInsertionModel insertionModelWithPatch:updatedContainer];
  insertionModelWithConflictsHandled =
    [insertionModelWithConflictsHandled insertionModelWithInsertedComponents:insertedComponents];
  insertionModelWithConflictsHandled =
    [insertionModelWithConflictsHandled insertionModelWithChangedExternalComponents:changedExternalComponents];
  insertionModelWithConflictsHandled = [insertionModelWithConflictsHandled insertionModelWithValues:values];
  insertionModelWithConflictsHandled =
    [insertionModelWithConflictsHandled insertionModelWithPortValuesToRemove:portValuesToRemove];

  return {
    .insertionModelWithConflictsHandled = insertionModelWithConflictsHandled,
    .forcePropagationOfComponents = [forcePropagationOfComponents copy],
    .updatedPrototypesToCurrentPrototypes = [updatedPrototypesToCurrentPrototypes copy],
  };
}

#pragma mark - Dynamic Ports

/// Sets the dynamic ports to reflect the observed container.
- (void)_setDynamicPortsToObservedContainer:(DEIdentifier)observedContainer
{
  _dynamicPortsInObservedContext = [NSMutableSet set];

  // Find all the dynamic ports
  if (DEPatchContainer *observedContext = [self.composition findContainer:observedContainer]) {
    // Look at all subpatches
    for (DEPatchInstance *subpatch in observedContext.patchGraph.patches) {
      [self _addDynamicPortsInPatch:subpatch];
    }

    // Add all input ports which have a connection
    for (DEConnectionModel *connection in observedContext.patchGraph.connections) {
      [_dynamicPortsInObservedContext addObject:@(connection.toPort)];
    }
  }
}

/// Updates dynamic ports with the changes to the observed container.
- (void)_updateDynamicPortsWithPatchGraphDiff:(DEPatchGraphDiff *)observedContextChanges
{
  // Add ports from newly added subpatches.
  for (DEPatchInstance *newSubpatch in observedContextChanges.insertedPatchInstances) {
    [self _addDynamicPortsInPatch:newSubpatch];
  }
  // Remove ports from removed subpatches.
  for (DEPatchInstance *removedSubpatch in observedContextChanges.deletedPatchInstances) {
    [self _removeDynamicPortsInPatch:removedSubpatch];
  }
  // Remove from old version of changes and add from new, so changes are reflected.
  for (DEInstanceDiff *changedSubpatch in observedContextChanges.changedPatches) {
    [self _removeDynamicPortsInPatch:changedSubpatch.oldInstance];
    [self _addDynamicPortsInPatch:changedSubpatch.updatedInstance];
  }
  // Remove ports from removed connections.
  for (NSNumber *newlyDisconnected in observedContextChanges.newlyDisconnectedInputPorts) {
    [_dynamicPortsInObservedContext removeObject:newlyDisconnected];
  }
  // Add ports from new connections, after removed, in case replaced.
  for (NSNumber *newlyConnected in observedContextChanges.newlyConnectedInputPorts) {
    [_dynamicPortsInObservedContext addObject:newlyConnected];
  }
}

// Adds all dynamic ports in a given patch.
- (void)_addDynamicPortsInPatch:(DEPatchInstance *)patch
{
  [self _findDynamicPortsInPatch:patch add:YES];
}

// Removes all dynamic ports in a given patch.
- (void)_removeDynamicPortsInPatch:(DEPatchInstance *)patch
{
  [self _findDynamicPortsInPatch:patch add:NO];
}

// Finds all dynamic ports a given patch and adds or removes.
- (void)_findDynamicPortsInPatch:(DEPatchInstance *)patch add:(BOOL)add
{
  // All output ports
  for (DEPortModel *output in patch.outputs) {
    if (add) {
      [_dynamicPortsInObservedContext addObject:@(output.identifier)];
    } else {
      [_dynamicPortsInObservedContext removeObject:@(output.identifier)];
    }
  }
  // All inputs that are pulses or driven by a virtual port
  for (DEPortModel *port in patch.inputs) {
    if (port.isPulse || port.virtualPortID != DEIdentifierInvalid) {
      if (add) {
        [_dynamicPortsInObservedContext addObject:@(port.identifier)];
      } else {
        [_dynamicPortsInObservedContext removeObject:@(port.identifier)];
      }
    }
  }
}

#pragma mark - DEPortValuesManagerDataSource

- (DEPortBindingModel *)portValuesManagerBindingModelForPort:(DEIdentifier)portId patch:(DEIdentifier)patchId
{
  return [_bindingDataSource portValuesManagerBindingModelForPort:portId patch:patchId];
}

#pragma mark - DEPortValuesManagerDelegate

- (void)portValuesManager:(DEPortValuesManager *)manager
              commitValue:(nullable DEValue *)value
                 toPortID:(DEIdentifier)portID
                 oldValue:(nullable DEValue *)oldValue
             registerUndo:(BOOL)registerUndo
         breakConnections:(BOOL)breakConnections
     editingPortComponent:(NSUInteger)editingPortComponent
{
  DEReportMustFixIfNotMainThread();

  if (portID == DEIdentifierInvalid) {
    DEReportMustFix(@"Attempted to set a value on an invalid port identifier.");
    return;
  }

  const BOOL setValueIsOfTypePulse = (value ?: oldValue).isPulse;

  [self _beginChange];
  const auto endChange = folly::makeGuard([&] { [self _endChange]; });
  if (!setValueIsOfTypePulse) {
    [self _recordValue:oldValue willChangeForPortID:portID];
  }

  // Register an undo, if desired (for this or original port)
  // except if the value is of type pulse.
  if (registerUndo && !setValueIsOfTypePulse) {
    [_undoManager registerUndoValue:oldValue forPortID:portID editingPortComponent:editingPortComponent];
  }

  {
    std::lock_guard<std::mutex> lock(_batchedPortValuesMutex);
    self->_batchedPortValuesToChange[@(portID)] = value ? value : (id)[NSNull null];
  }

  if (breakConnections && !setValueIsOfTypePulse) {
    DEInsertionModel *im = [self insertionModelForContainer:_editor.currentContainerID currentFocus:nil];
    DEPatchContainer *container = im.patch;
    DEConnectionModel *connection = [container findConnectionToInputPort:portID];
    if (connection) {
      [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ConnectionDestroyedDueToEditing];
      [[DEFalcoAnalytics sharedAnalytics] logConnectionDestroyedDueToEditingFromPatch:connection.fromPatch
                                                                              toPatch:connection.toPatch];

      container = [container modelByDeletingConnection:connection];
      im = [im insertionModelWithPatch:container];
      [self insertInsertionModel:im priorityRenderer:nil error:nil];
    }
  }

  [self _addResourceIdentifiersOfValue:value];

  // Notify observers.
  for (id<DEModelObserver> obs in _observers) {
    [obs modelController:self didCommitValueForPortId:portID commitValue:value oldValue:oldValue];
  }
}

- (BOOL)canInsertPatch:(DEPatchInstance *)patch
           inContainer:(nullable DEPatchContainer *)container
                pasted:(BOOL)pasted
                 error:(NSError *_Nullable *_Nullable)error
{
  if (!container) {
    if (error) {
      *error = [NSError
        errorWithDomain:DEModelControllerErrorDomain
                   code:DEModelControllerErrorCodeNonExistentContainer
               userInfo:@{NSLocalizedDescriptionKey : NSLocalizedString(@"The target container was not found.", nil)}];
    }
    return NO;
  }
  if (patch.isLocalComponent && ![_composition isRoot:container.identifier]) {
    // If it's a local component then we want to make sure that we are not inserting a local component inside of itself
    // We also need to make sure that we're not pasting any of the ancestors in order to prevent a component cycle.
    DEComponent *component = [_composition documentComponentWithPrototype:patch.prototype];

    if ([_composition component:component hasDependencyOnComponent:static_cast<DEComponent *>(container)]) {
      if (error) {
        *error = pasted ? [NSError pastingComponentInsideItselfError] : [NSError insertingComponentInsideItselfError];
      }
      return NO;
    }
  }

  return YES;
}

#pragma mark - DEResourceManagerDelegate

- (void)resourceManagerDidUpdatedResources
{
  for (id<DEModelObserver> obs in _observers) {
    [obs modelController:self didUpdateResources:_resourceManager];
  }
}

/// The change that points every JavaScript patch whose script is `oldOpaque` (and the patch `patchIdentifier`, if any) at
/// `newResource`, in the root and document components. With `updatingPorts`, each patch also takes the ports the script
/// defines, keeping its selected type.
- (DEInsertionModel *)_insertionModelPointingJavaScriptPatchesUsingScript:(DEIdentifier)oldOpaque
                                                                  orPatch:(DEIdentifier)patchIdentifier
                                                               toResource:(DEResourceInfo *)newResource
                                                                   script:(NSString *)script
                                                            updatingPorts:(BOOL)updatingPorts
{
  DETypeInfo *const typeInfo = [DETypeInfo typeInfoWithType:DEValueType::SCRIPT
                                                    subtype:{.raw = diamond::engine::SubtypeGeneric}];
  DEPortValuesManager *const portValuesManager = _portValuesManager;
  DEInsertionModel *im = [self insertionModelForRootWithCurrentFocus:_editor.focus];
  NSMutableArray<DEPatchInstance *> *const updatedRootPatches = [NSMutableArray array];
  NSMutableDictionary<NSString *, DEComponent *> *const updatedComponents = [NSMutableDictionary dictionary];
  NSMutableDictionary<NSNumber *, DEValue *> *const values =
    [im.values mutableCopy] ?: [NSMutableDictionary dictionary];

  [_composition
    traverseAllInstances:DETraverseContainerRoot | DETraverseContainerDocumentComponents
           traverseBlock:^(DEPatchContainer *container, DEPatchInstance *instance, DEContainerType containerType) {
             if (![instance.prototype isEqualToString:DEPatchPrototypeJavascript]) {
               return;
             }
             DEPortModel *const scriptPort = [instance firstInputPortWithTypeInfo:typeInfo];
             DEValue *const value = [portValuesManager valueGetterPortValueForPort:scriptPort];
             const BOOL usesScript = oldOpaque != DEOpaqueInvalid && value.opaqueValue == oldOpaque;
             if (!usesScript && instance.identifier != patchIdentifier) {
               return;
             }
             values[@(scriptPort.identifier)] = [DEValue valueWithScriptForOpaque:newResource.opaque];
             if (!updatingPorts) {
               return;
             }
             NSString *modelError = nil;
             DEPatchInstance *const updated =
               [instance modelWithPortsFromScript:script
                                preferredTypeInfo:[instance javaScriptSelectedVariantTypeInfo]
                                            error:&modelError];
             if (!updated) {
               DEReportWarning(@"Script was unable to be applied to an existing JavaScript patch. Error:%@",
                               modelError);
               return;
             }
             if (container.isRoot) {
               [updatedRootPatches addObject:updated];
             } else if (DEComponent *const component = DESafeCastToClass(
                          [updatedComponents[container.prototype] ?: container modelWithUpdate:updated], DEComponent)) {
               updatedComponents[container.prototype] = component;
             }
           }];

  DEPatchContainer *root = im.patch;
  for (DEPatchInstance *updated in updatedRootPatches) {
    root = [root modelWithUpdate:updated];
  }
  im = [[im insertionModelWithPatch:root] insertionModelWithValues:values];
  if (updatedComponents.count > 0) {
    im = [im insertionModelWithChangedComponents:updatedComponents];
  }
  return im;
}

- (void)scriptUpdatedByExternalEditor:(NSString *)script
                      fromOldResource:(DEResourceInfo *)oldResource
                        toNewResource:(DEResourceInfo *)newResource
                       internalUpdate:(BOOL)internalUpdate
{
  // We need to update all instances to use the new resource with the updated script
  // In case the script also changes the structure of the patch (its inputs/outputs)
  // we have to apply those mutations too.

  using namespace diamond::js;

  // Note. We deliberately don't record undo/redo events when this script update came from
  // an external editor (i.e. any update *not* triggered by Origami Studio product code)
  if (!internalUpdate) {
    [self.undoManager disableUndoRegistration];
  }

  NSURL *url = [oldResource URLForType:DEResourceInfoURLTypeFile];
  auto key = diamond::fromNSString(url.path);

  auto runtime = JSIRuntime(0);
  std::string err;
  auto patch = runtime.loadPatchFromScript(diamond::fromNSString(script), err);
  if (patch == nullptr || !err.empty()) {
    DEReportWarning(@"Script was unable to be loaded. Error:%s", err.c_str());
    _cacheJSIPatches.erase(key);
  } else {
    _cacheJSIPatches[key] = patch;
  }

  DEInsertionModel *const im =
    [self _insertionModelPointingJavaScriptPatchesUsingScript:oldResource.opaque
                                                      orPatch:DEIdentifierInvalid
                                                   toResource:newResource
                                                       script:script
                                                updatingPorts:(patch != nullptr && err.empty())];
  [self insertInsertionModel:im priorityRenderer:nil error:nil];
  // Make sure we re-enable undo/redo support if needed
  if (!internalUpdate) {
    [self.undoManager enableUndoRegistration];
  }
}

- (void)updateResource:(nullable DEProspectiveResource *)prospectiveResource
                 ports:(NSArray<NSNumber *> *)portIdentifiers
            completion:(void (^)(DEIdentifier, NSString *_Nullable))completion
{
  DEProspectiveResource *const resource = prospectiveResource;
  if (!resource) {
    completion(DEOpaqueInvalid, nil);
    return;
  }

  auto __weak weakSelf = self;
  [_resourceManager
    resolveProspectiveResources:@[ resource ]
                     completion:^(NSArray<DEResourceInfo *> *_Nonnull processedResources,
                                  NSDictionary<NSNumber *, DEValue *> *_Nonnull valuesByOpaque,
                                  NSArray<DEProspectiveResource *> *_Nonnull failures) {
                       auto strongSelf = weakSelf;
                       if (!strongSelf || processedResources.count == 0) {
                         completion(DEOpaqueInvalid, nil);
                         return;
                       }
                       [strongSelf->_resourceManager
                         uploadResourcesToEngine:processedResources
                                      completion:^(NSArray<DEResourceInfo *> *_Nullable completedResources) {
                                        dispatch_async(dispatch_get_main_queue(), ^{
                                          DEResourceInfo *const info = completedResources.firstObject
                                            ?: [strongSelf->_resourceManager resourceInfoForOpaque:resource.opaque];
                                          if (!info) {
                                            completion(DEOpaqueInvalid, nil);
                                            return;
                                          }
                                          completion(resource.opaque, info.name.stringByDeletingPathExtension ?: @"");
                                        });
                                      }];
                     }];
}

- (void)replaceResourceWithId:(DEIdentifier)resourceID
          withResourceFromURL:(NSURL *)resourceURL
                     forPorts:(NSArray<NSNumber *> *)ports
              patchesToRename:(std::unordered_set<DEIdentifier>)patchesToRename
                   completion:(void (^)(BOOL, DEIdentifier))completion
{
  if (!self.composition) {
    completion(NO, DEOpaqueInvalid);
    return;
  }
  auto __weak weakSelf = self;

  // Create prospective resource and upload to engine.
  DEProspectiveResource *prospectiveResource = [DEProspectiveResource resourceWithURL:resourceURL liveResource:NO];
  [self updateResource:prospectiveResource
                 ports:ports
            completion:^(DEIdentifier updatedResourceId, NSString *_Nullable updatedResourceName) {
              auto strongSelf = weakSelf;
              DEComposition *const composition = strongSelf.composition;
              NSString *const resourceName = updatedResourceName;
              if (!composition || !resourceName) {
                completion(NO, updatedResourceId);
                return;
              }

              // Collect port values changes.
              NSMutableDictionary<NSNumber *, DEValue *> *portsAndValues = [NSMutableDictionary new];
              for (NSNumber *port in ports) {
                [portsAndValues setObject:[DEValue valueWithDataFileForOpaque:updatedResourceId] forKey:port];
              }

              // Update patches in containers to reflect the new name.
              DEComposition *newComposition;
              if (!patchesToRename.empty()) {
                newComposition = [composition compositionUpdatedPatchesNames:patchesToRename newName:resourceName];
              } else {
                newComposition = composition;
              }
              DECompositionDiff *compositionDiff = [DECompositionDiff diffChangesFromComposition:composition
                                                                                   toComposition:newComposition];

              // Apply new values and updates.
              BOOL result = [strongSelf _finishAndApplyValues:portsAndValues
                                             removePortValues:nil
                                              uploadResources:nil
                                      sendCompositionToEngine:compositionDiff
                                        startPriorityRenderer:nil];

              completion(result, updatedResourceId);
            }];
}

- (void)_buildNameLookup
{
  __block NSMutableDictionary<NSString *, NSArray<DEPatchNameLookupInfo *> *> *dict = [NSMutableDictionary dictionary];
  [self.composition.documentComponents enumerateObjectsUsingBlock:^(DEComponent *_Nonnull obj, BOOL *_Nonnull stop) {
    // Document components don't have type (yet) so they are all defaulted to Float.
    DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::FLOAT];
    dict[obj.prototype] = @[ [[DEPatchNameLookupInfo alloc] initWithName:obj.name
                                                               prototype:obj.prototype
                                                                typeInfo:typeInfo] ];
  }];
  if (self.patchLibrary.prototypeNameLookup) {
    _prototypeNameLookup = [self.patchLibrary.prototypeNameLookup lookupByAddingDictionary:[dict copy]];
  } else {
    _prototypeNameLookup = [DEPatchPrototypeNameLookup lookupWithDictionary:[dict copy]];
  }
}

- (void)_invalidateNameLookup
{
  _prototypeNameLookup = nil;
}

- (DEPatchPrototypeNameLookup *)prototypeNameLookup
{
  // If pointers are not the same, then something has changed on the patch library side. and we need to rebuild the name lookup.
  if (_patchLibraryNameLookup != self.patchLibrary.prototypeNameLookup) {
    [self _invalidateNameLookup];
    _patchLibraryNameLookup = self.patchLibrary.prototypeNameLookup;
  }

  if (!_prototypeNameLookup) {
    [self _buildNameLookup];
  }
  return _prototypeNameLookup;
}

#pragma mark - Compact Identifiers

- (DECompactIdentifierRegistry *)compactIdentifierRegistryForContainer:(DEPatchContainer *)container
{
  DEReportMustFixIfNotMainThread();
  auto &cacheEntry = _compactIdentifierRegistries[container.identifier];
  if (cacheEntry.container != container) {
    cacheEntry.container = container;
    cacheEntry.registry = [DECompactIdentifierRegistry newWithContainer:container];
  }
  return cacheEntry.registry;
}

- (nullable DECompactIdentifierRegistry *)compactIdentifierRegistryForContainerID:(DEIdentifier)containerID
{
  DEPatchContainer *container =
    [self.composition findContainer:containerID] ?: [_editor findContainerInCurrentPatchStackWithID:containerID];
  return container ? [self compactIdentifierRegistryForContainer:container] : nil;
}

- (DECompactIdentifierRegistry *)compactIdentifierRegistryForResourcesAtRevision:(uint64_t)revision
{
  DEReportMustFixIfNotMainThread();
  NSDictionary<NSNumber *, NSNumber *> *const firstRevisions = _resourceFirstRevisions;
  NSArray<NSNumber *> *const identifiers = [firstRevisions.allKeys filter:^BOOL(NSNumber *identifier) {
    return firstRevisions[identifier].unsignedLongLongValue <= revision;
  }];
  return [DECompactIdentifierRegistry newWithResourceIdentifiers:identifiers];
}

- (DECompactIdentifierRegistry *)compactIdentifierRegistryForResources
{
  DEReportMustFixIfNotMainThread();
  if (DECompactIdentifierRegistry *const registry = _resourceRegistry) {
    return registry;
  }
  DECompactIdentifierRegistry *const registry =
    [DECompactIdentifierRegistry newWithResourceIdentifiers:_resourceIdentifiers.allObjects];
  _resourceRegistry = registry;
  return registry;
}

#pragma mark - Containers

/// Whether the external component is the component, or depends on it directly or transitively.
static BOOL _externalComponentContainsComponent(DEExternalComponent *external, DEIdentifier componentID)
{
  return external.component.identifier == componentID ||
    [external.directDependencies.allValues any:^BOOL(DEExternalComponent *dependency) {
           return _externalComponentContainsComponent(dependency, componentID);
         }];
}

- (NSDictionary<NSNumber *, DEValue *> *)staticPortValuesForContainer:(DEPatchContainer *)container
{
  DEReportMustFixIfNotMainThread();
  NSDictionary<NSNumber *, DEValue *> *const values = _portValuesManager.staticPortValues;
  DEComposition *const composition = _composition;
  return composition
    ? [[self class] staticPortValuesForContainer:container composition:composition documentValues:values]
    : values;
}

+ (NSDictionary<NSNumber *, DEValue *> *)staticPortValuesForContainer:(DEPatchContainer *)container
                                                          composition:(DEComposition *)composition
                                                       documentValues:
                                                         (NSDictionary<NSNumber *, DEValue *> *)documentValues
{
  const DEIdentifier containerID = container.identifier;
  DEExternalComponent *const owner = [composition.externalComponents.allObjects
    de_firstObjectPassingTest:^BOOL(DEExternalComponent *external, NSUInteger idx, BOOL *stop) {
      return _externalComponentContainsComponent(external, containerID);
    }];
  if (owner) {
    return owner.staticValuesIncludingDependencies;
  }
  return documentValues;
}

#pragma mark - Comments

- (nullable DECommentMembership *)commentMembershipForContainer:(DEPatchContainer *)container
{
  DEReportMustFixIfNotMainThread();
  DEComposition *const composition = _composition;
  if (!composition) {
    return nil;
  }
  auto &cacheEntry = _commentMemberships[container.identifier];
  if (cacheEntry.container != container || cacheEntry.revision != self.revision || !cacheEntry.membership) {
    cacheEntry.container = container;
    cacheEntry.revision = self.revision;
    cacheEntry.membership = [self commentMembershipForContainer:container
                                                    composition:composition
                                                     portValues:[self staticPortValuesForContainer:container]];
  }
  return cacheEntry.membership;
}

- (nullable DIdentifierDictionary<DEPatchViewLayout *> *)patchLayoutsForContainer:(DEPatchContainer *)container
{
  DEComposition *const composition = self.composition;
  return composition ? [self _patchLayoutsForContainer:container
                                           composition:composition
                                            portValues:[self staticPortValuesForContainer:container]]
                     : nil;
}

- (DIdentifierDictionary<DEPatchViewLayout *> *)_patchLayoutsForContainer:(DEPatchContainer *)container
                                                              composition:(DEComposition *)composition
                                                               portValues:
                                                                 (NSDictionary<NSNumber *, DEValue *> *)portValues
{
  DEReportMustFixIfNotMainThread();
  DEModelPatchViewLayoutDelegate *const layoutDelegate =
    [[DEModelPatchViewLayoutDelegate alloc] initWithContainer:container composition:composition];
  return [DEContainerPatchLayouts layoutsForContainer:container
                                           portValues:portValues
                                  prototypeNameLookup:[self prototypeNameLookup]
                                       layoutDelegate:layoutDelegate];
}

- (DECommentMembership *)commentMembershipForContainer:(DEPatchContainer *)container
                                           composition:(DEComposition *)composition
                                            portValues:(NSDictionary<NSNumber *, DEValue *> *)portValues
{
  DIdentifierDictionary<DEPatchViewLayout *> *const layoutsByPatch = [self _patchLayoutsForContainer:container
                                                                                         composition:composition
                                                                                          portValues:portValues];
  NSArray<DEPatchViewLayout *> *const layouts =
    [container.patchGraph.patches map:^id _Nullable(DEPatchInstance *patch) {
      return layoutsByPatch[patch.identifier];
    }];
  return [DECommentMembership membershipWithLayouts:layouts];
}

- (void)_resetResourceIdentifiersWithValues:(NSDictionary<NSNumber *, DEValue *> *)values
{
  [_resourceIdentifiers removeAllObjects];
  [_resourceFirstRevisions removeAllObjects];
  for (DEValue *value in values.objectEnumerator) {
    [_resourceIdentifiers unionSet:value.possibleResourceIDs];
  }
  NSNumber *const revision = @(self.revision);
  for (NSNumber *identifier in _resourceIdentifiers) {
    _resourceFirstRevisions[identifier] = revision;
  }
  _resourceRegistry = nil;
}

- (void)_addResourceIdentifiersOfValue:(nullable DEValue *)value
{
  NSSet<NSNumber *> *const identifiers = value.possibleResourceIDs;
  if (identifiers.count > 0 && ![identifiers isSubsetOfSet:_resourceIdentifiers]) {
    // Values are committed inside a change, so the first revision that knows them is the one the change records.
    NSNumber *const revision = @(self.revision + 1);
    for (NSNumber *identifier in identifiers) {
      if (!_resourceFirstRevisions[identifier]) {
        _resourceFirstRevisions[identifier] = revision;
      }
    }
    [_resourceIdentifiers unionSet:identifiers];
    _resourceRegistry = nil;
  }
}

@end

@implementation DEModelController (JavaScriptSource)

static DETypeInfo *_scriptTypeInfo(void)
{
  return [DETypeInfo typeInfoWithType:DEValueType::SCRIPT subtype: {.raw = diamond::engine::SubtypeGeneric}];
}

- (nullable DEResourceInfo *)_scriptResourceOfPatch:(DEPatchInstance *)patch
{
  DEPortModel *const scriptPort = [patch firstInputPortWithTypeInfo:_scriptTypeInfo()];
  DEValue *const value = scriptPort ? [_portValuesManager valueGetterPortValueForPort:scriptPort] : nil;
  return value ? [_resourceManager resourceInfoForOpaque:value.opaqueValue] : nil;
}

- (nullable NSString *)javaScriptSourceOfPatch:(DEPatchInstance *)patch
{
  NSURL *const url = [[self _scriptResourceOfPatch:patch] URLForType:DEResourceInfoURLTypeFile];
  return url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
}

- (void)enumerateJavaScriptPatchesSharingScriptOfPatch:(DEPatchInstance *)patch
                                                 block:(void(NS_NOESCAPE ^)(DEPatchContainer *container,
                                                                            DEPatchInstance *instance))block
{
  DEResourceInfo *const resource = [self _scriptResourceOfPatch:patch];
  const DEIdentifier opaque = resource ? resource.opaque : DEOpaqueInvalid;
  DETypeInfo *const typeInfo = _scriptTypeInfo();
  DEPortValuesManager *const portValuesManager = _portValuesManager;
  [_composition
    traverseAllInstances:DETraverseContainerRoot | DETraverseContainerDocumentComponents
           traverseBlock:^(DEPatchContainer *container, DEPatchInstance *instance, DEContainerType containerType) {
             if (![instance.prototype isEqualToString:DEPatchPrototypeJavascript]) {
               return;
             }
             DEPortModel *const scriptPort = [instance firstInputPortWithTypeInfo:typeInfo];
             const BOOL sharesScript = opaque != DEOpaqueInvalid &&
               [portValuesManager valueGetterPortValueForPort:scriptPort].opaqueValue == opaque;
             if (sharesScript || instance.identifier == patch.identifier) {
               block(container, instance);
             }
           }];
}

- (nullable DEResourceInfo *)scriptResourceWithSource:(NSString *)source
{
  // A new file, as the in-app script editor writes. Adding it to the engine copies it into the document's resources.
  NSURL *const directory =
    [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"OrigamiScripts"] isDirectory:YES];
  [NSFileManager.defaultManager createDirectoryAtURL:directory
                         withIntermediateDirectories:YES
                                          attributes:nil
                                               error:nil];
  NSURL *const url = [[directory URLByAppendingPathComponent:NSUUID.UUID.UUIDString] URLByAppendingPathExtension:@"js"];
  NSData *const data = [source dataUsingEncoding:NSUTF8StringEncoding];
  if (!data || ![data writeToURL:url atomically:YES]) {
    return nil;
  }
  return [[DEResourceInfo alloc] initWithOpaque:DEIdentifierCreate()
                                           type:DEResourceTypeScript
                                  containerType:0
                                           size:CGSizeZero
                                          scale:0
                                       duration:0
                                           name:url.lastPathComponent
                                            key:nil
                                   documentType:nil
                                    urlsForType:@{@(DEResourceInfoURLTypeFile) : url}
                                       fileSize:@(data.length)
                                     fileUTType:url.UTTypeIdentifier];
}

- (DEJavaScriptSourceChange *)changeSettingJavaScriptSource:(NSString *)source ofPatch:(DEPatchInstance *)patch
{
  NSString *scriptError = nil;
  if (![patch modelWithPortsFromScript:source
                     preferredTypeInfo:[patch javaScriptSelectedVariantTypeInfo]
                                 error:&scriptError]) {
    return
      [[DEJavaScriptSourceChange alloc] initWithInsertionModel:nil
                                                  errorMessage:scriptError ?: @"The script does not define a patch."];
  }

  DEResourceInfo *const oldResource = [self _scriptResourceOfPatch:patch];
  DEResourceInfo *const newResource = [self scriptResourceWithSource:source];
  if (!newResource) {
    return [[DEJavaScriptSourceChange alloc] initWithInsertionModel:nil
                                                       errorMessage:@"Could not write the script file."];
  }
  DEInsertionModel *const insertionModel =
    [[self _insertionModelPointingJavaScriptPatchesUsingScript:oldResource ? oldResource.opaque : DEOpaqueInvalid
                                                       orPatch:patch.identifier
                                                    toResource:newResource
                                                        script:source
                                                 updatingPorts:YES] insertionModelWithResources:@[ newResource ]];
  return [[DEJavaScriptSourceChange alloc] initWithInsertionModel:insertionModel errorMessage:nil];
}

@end

@implementation DELogPatchLocation

- (instancetype)initWithPatch:(DEPatchInstance *)patch container:(DEPatchContainer *)container fromRoot:(BOOL)fromRoot
{
  self = [super init];
  if (self) {
    _patch = patch;
    _container = container;
    _fromRoot = fromRoot;
  }
  return self;
}

@end
