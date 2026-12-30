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

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#import <Model/DComponentReference+Prototype.h>
#import <Model/DEMutationSource.h>
#import <Model/DEPatchModel.h>
#import <Model/DEValueType.h>
#import <Model/DIdentifierMutableDictionary.h>

@class DEComponentUpgradeResult;
@class DEConnectionModel;
@class DELayer;
@class DEPatchGraph;
@class DEPortModel;
@protocol DEMainLookup;
@protocol DEStaticPortValueReader;

NS_ASSUME_NONNULL_BEGIN

@interface DEPatchContainer (Mutations)

// Find recursively a patch within this patch and replace it with update
- (instancetype)modelWithUpdate:(DEPatchInstance *)update;

// Like modelWithUpdate, but can find many patch models at once
- (instancetype)modelWithUpdates:(NSDictionary<NSNumber *, DEPatchInstance *> *)updates;

/**
 Adds the desired patch into this patch as a subpatch, positioning it in the layer hierarchy, if it is a layer.

 @param patch The patch model to add as a subpatch.
 @return The updated patch.
 */
- (nonnull instancetype)modelByAddingPatch:(nonnull DEPatchInstance *)patch;

/**
 Adds the desired patch into this patch as a subpatch, positioning it in the layer hierarchy, if it is a layer.

 @param patch The patch model to add as a subpatch.
 @param parent The parent layer hierarchy model to attach
 @param focus The current focus to use to know where to insert the layers, if any.
 @param mutationSource The source of this change, which may affect layer insertion positioning.
 @param mainLookup The means to find the mains of instances inside this hierarchy
 @return The updated patch model.
 */
- (nonnull instancetype)modelByAddingPatch:(nonnull DEPatchModel *)patch
                                  toParent:(nullable DELayer *)parent
                           selectedPatches:(NSArray<NSNumber *> *)selectedPatches
                            mutationSource:(const DEMutationSource)mutationSource
                                mainLookup:(_Nullable id<DEMainLookup>)mainLookup;

- (instancetype)modelByReplacingPatch:(DEPatchInstance *)patch withPatch:(DEPatchInstance *)newPatch;
- (instancetype)modelByReplacingPatch:(DEPatchInstance *)patch
                            withPatch:(DEPatchInstance *)newPatch
                  brokeAnyConnections:(nullable BOOL *)brokeAnyConnections;
- (instancetype)modelByDeletingPatchesWithIdentifiers:(NSArray<NSNumber *> *)patchIdentifiers;
- (instancetype)modelByDeletingPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiersArray
                                outDeletedIdentifiers:
                                  (NSSet<NSNumber *> *_Nonnull __autoreleasing *_Nullable)outDeletedIdentifiers;
- (instancetype)modelWithSubpatches:(NSArray<DEPatchInstance *> *)subpatches;
- (instancetype)modelByUpdatingLayerHierarchy:(DELayerHierarchy *)layerHierarchy;
- (instancetype)modelByUpdatingLayerHierarchyRoot:(DELayer *)layerHierarchyRoot;
- (instancetype)modelByAddingConnection:(DEConnectionModel *)connection;
- (instancetype)modelByDeletingConnection:(DEConnectionModel *)connection;
- (instancetype)modelWithPatchGraph:(DEPatchGraph *)patchGraph;
- (instancetype)modelWithConnections:(NSArray<DEConnectionModel *> *)connections;
- (instancetype)modelByChangingName:(NSString *)name;
- (instancetype)modelByChangingPrototype:(NSString *)prototype;
- (instancetype)modelByAddingPortTags;
- (instancetype)modelByUpdatingPort:(DEPortModel *)port;
- (instancetype)modelByApplyingEditorData:(nullable DEPatchEditorData *)editorData;
- (instancetype)modelWithPosition:(CGPoint)point;
- (instancetype)modelWithInputs:(NSArray<DEPortModel *> *)inputs;
- (instancetype)modelWithOutputs:(NSArray<DEPortModel *> *)outputs;
/// Adds the patchGraph and the layerHierarchy to the current patch.
/// Uses the selectedPatches and the mutationSource to determine where the new layer hierarchy should be added.
- (instancetype)modelByMergingGraph:(DEPatchGraph *)patchGraph
                     layerHierarchy:(nullable DELayerHierarchy *)layerHierarchy
                withSelectedPatches:(NSArray<NSNumber *> *)selectedPatches
                  andMutationSource:(DEMutationSource)mutationSource
             insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                         mainLookup:(nullable id<DEMainLookup>)mainLookup;
// Should be scoped to just DEComponent and DEComponentInstance but then could risk not copying
// inaccessible properties and have side effects, so left in the base class for now.
- (instancetype)modelWithComponentReference:(DComponentReference *)componentReference;
// Should be scoped to just DEComponent but needs to be called on DEPatchContainer, so left in base
// class for now. This should return the model with a new versionUUID.
- (instancetype)modelWithComponentReferenceVersionBumped;

/*
 This function is to find a component instance and "deconstruct" it so that it is no longer an instance.
 Instead, it will be a full copy of the main component inline. It is the opposite of taking a group
 of patches and making them into a component.

 It tries to keep everything working as before. One example is it rewires connections that used to go to the
 instance and instead are now connected to the newly inserted copy of the component's guts.

 @param patch The identifier of component instance to deconstruct
 @param mainLookup The lookup to get the main component for this instance.
 @param staticPortValues the static values for this container. If a value was set statically on an instance input then it will be copied forward to the inner patches.
 @return The new patch model and values to add/remove after ungrouping the component instance
 */
- (DEComponentUpgradeResult *)
  modelByDeconstructingInstanceWithIdentifier:(DEIdentifier)patch
                                   mainLookup:(id<DEMainLookup>)mainLookup
                            staticValueReader:(id<DEStaticPortValueReader>)staticValueReader
                             outAddedPatchIDs:(NSArray<NSNumber *> *_Nullable __autoreleasing *_Nullable)addedPatchIDs;

/*
 Same as modelByDeconstructingInstanceWithIdentifier but does it to all instances

 @param componentPrototype the prototype of the component instances to ungroup
 @param mainLookup The lookup to get the main component
 @param staticPortValues the static values for this container. If a value was set statically on an instance input then it will be copied forward to the inner patch.
 @return The new container (with the instance subpatch replaced by a full component copy), values to add, and values to remove after ungrouping the component instance or nil if no changes.
 */
- (nullable DEComponentUpgradeResult *)
  modelByDeconstructingAllInstancesOfComponent:(NSString *)componentPrototype
                                    mainLookup:(id<DEMainLookup>)mainLookup
                             staticValueReader:(id<DEStaticPortValueReader>)staticValueReader
                              outAddedPatchIDs:(NSArray<NSNumber *> *_Nullable __autoreleasing *_Nullable)addedPatchIDs;

/**
 Replaces the prototype of both self and all instances from the key in replaceblePrototypes to the corresponding value

 @param prototypeReplacements dictionary with a key of the current prototype to search and the value to be replaced with.
 @param componentReferenceReplacements dictionary with a key of the current component reference to search and the value to be replaced with.
 @return updated container.
 */
- (instancetype)containerByReplacingPrototypes:(DPrototypeReplacementDictionary *)prototypeReplacements
                           componentReferences:
                             (DComponentReferenceReplacementDictionary *)componentReferenceReplacements;

@end
@interface DEPatchInstance (Mutations)

- (instancetype)modelByChangingName:(NSString *)name;
- (instancetype)modelByChangingPrototype:(NSString *)prototype;
- (instancetype)modelByUpdatingPort:(DEPortModel *)port;
- (instancetype)modelByApplyingEditorData:(nullable DEPatchEditorData *)editorData;
- (instancetype)modelWithPosition:(CGPoint)point;
- (instancetype)modelByChangingInputPortCountTo:(NSUInteger)count;
- (instancetype)modelWithInputs:(NSArray<DEPortModel *> *)inputs;
- (instancetype)modelWithOutputs:(NSArray<DEPortModel *> *)outputs;
- (instancetype)modelByChangingOutputPortCountTo:(NSUInteger)count;
- (instancetype)modelByTransformingPorts:(id (^)(DEPortModel *pm, BOOL isInput))transform;
// Should be scoped to just DEComponent and DEComponentInstance but then could risk not copying
// inaccessible properties and have side effects, so left in the base class for now.
- (instancetype)modelWithComponentReference:(DComponentReference *)componentReference;

- (BOOL)isLayerOrRelatedPatch;
- (NSUInteger)variableOutputPortCount;
- (NSUInteger)variableInputPortCount;
@end

NS_ASSUME_NONNULL_END
