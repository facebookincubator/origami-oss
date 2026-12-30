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

#import <Foundation/Foundation.h>

#import <Model/DELayer+Utils.h>
#import <Model/DELayerArrangeOperation.h>
#import <Model/DEMutationSource.h>

@protocol DEMainLookup;
@class DEPatchInstance;

@interface DELayer (Mutations)

/**
 * Inserts the insertedLayerHierarchy into this insertion model relative to the selected layers based
 * on the layers being inserted, selected layers, and the source of the mutation. Generally, new layers
 * will be inserted either above or inside the top-most selected layer.
 *
 * @param insertingLayerHierarchy The DELayer to insert into this one.
 * @param selectedPatchIDs The currently selected patch identifiers to insert relative to.
 * @param allPatchInstances All the patch instances, so we can know the types of layers inserted and selected.
 * @param mutationSource The source of the mutation, if known.
 * @param insertInsideIfPossible Whether to insert inside the selected layer, if it supports children.
 * @param mainLookup the means to find the mains of the instances contained in this hierarchy
 * @return Updated DELayer with insertedLayerHierarchy inserted.
 */
- (nonnull instancetype)modelByInsertingLayerHierarchy:(nullable DELayer *)insertingLayerHierarchy
                                  withSelectedPatchIDs:(nonnull NSArray<NSNumber *> *)selectedPatchIDs
                                     allPatchInstances:(nonnull NSArray<DEPatchInstance *> *)allPatchInstances
                                        mutationSource:(const DEMutationSource)mutationSource
                                insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                                            mainLookup:(nullable id<DEMainLookup>)mainLookup;

- (instancetype)modelWithIdentifier:(DEIdentifier)identifier;

- (instancetype)modelWithSublayers:(nonnull NSArray<DELayer *> *)sublayers;

- (instancetype)modelWithMaskedLayers:(nonnull NSArray<DELayer *> *)maskedLayers;

- (instancetype)modelByMovingSublayer:(DEIdentifier)sublayerID toIndex:(NSUInteger)index;

/**
 Iterates recursively through all sublayers and masked layers and filters out any layer hierarchy model where filter returns NO

 @param filter A closure to decide if a layer hierarchy model should be added or removed.
 @return a new layer hierarchy model excluding the members based on the filter.
 */
- (nullable instancetype)modelByFilteringLayerHierarchy:(BOOL (^)(DELayer *l))filter;

- (instancetype)modelByApplyingArrangeOperation:(DELayerArrangeOperation)operation
                                     onLayerIDs:(NSArray<NSNumber *> *)layerIDs;

@end

#pragma mark - DELayerHierarchyInsertRelative

/// How to insert relative to the reference layer. Exposed for testing.
typedef NS_ENUM(NSUInteger, DELayerHierarchyInsertRelative) {
  // The layers should be inserted above the referenced layer.
  DELayerHierarchyInsertRelativeAbove,

  // The layers should be inserted inside the referenced layer.
  DELayerHierarchyInsertRelativeInside,
};

/// Helper function to return how to insert based on other characteristics. Exposed for testing.
DELayerHierarchyInsertRelative deLayerHierarchyDetermineInsertRelative(const DEIdentifier referenceLayerID,
                                                                       const DEMutationSource mutationSource,
                                                                       const BOOL insertionIsArtboard,
                                                                       const BOOL referenceLayerIsRoot,
                                                                       const BOOL referenceLayerCanContainChildLayers,
                                                                       const BOOL insertInsideIfPossible);
