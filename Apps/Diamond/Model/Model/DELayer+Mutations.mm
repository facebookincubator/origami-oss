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

#import "DELayer+Mutations.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Model/DECommonPatches.h>
#import <Model/DELayer+Utils.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSMutableArray+DAdditions.h>

#pragma mark - Helpers

/// Helper function to determine if insertion should be treated as inserting an artboard.
NS_INLINE BOOL
deLayerHierarchyInsertionIsArtboard(NSArray<DELayer *> *const _Nonnull insertLayerHierarchies,
                                    NSDictionary<NSNumber *, DEPatchInstance *> *const _Nonnull patchInstanceMap)
{
  // For the insertion to be an artboard, it must be inserting one layer hierarchy.
  if (insertLayerHierarchies.count != 1) {
    return NO;
  }

  // The one inserted layer hierarchy must be an artboard.
  DELayer *const layerHierarchy = insertLayerHierarchies.firstObject;
  DEPatchInstance *layer = patchInstanceMap[@(layerHierarchy.identifier)];
  DECReportMustFixIfNil(layer, @"Unable to find patch model for layer to determine if it is an artboard.");
  return [layer isArtboard];
}

/// Helper to determine whether to insert above or inside.
DELayerHierarchyInsertRelative deLayerHierarchyDetermineInsertRelative(const DEIdentifier referenceLayerID,
                                                                       const DEMutationSource mutationSource,
                                                                       const BOOL insertionIsArtboard,
                                                                       const BOOL referenceLayerIsRoot,
                                                                       const BOOL referenceLayerCanContainChildLayers,
                                                                       const BOOL insertInsideIfPossible)
{
  if (referenceLayerIsRoot || referenceLayerID == DEIdentifierInvalid) {
    // If the root identifier, then we must always insert inside, since you cannot go above it.
    return DELayerHierarchyInsertRelativeInside;
  } else if (insertionIsArtboard) {
    // If we are inserting an artboard directly, we will always insert above and never inside.
    return DELayerHierarchyInsertRelativeAbove;
  } else if (referenceLayerCanContainChildLayers) {
    if (mutationSource == DEMutationSourceCanvasDrawing || mutationSource == DEMutationSourceDragAndDrop) {
      // If drawing in canvas or drag and drop, then we will insert inside if the referenced layer can contain children.
      return DELayerHierarchyInsertRelativeInside;
    } else {
      // In other cases, use the boolean to know what to prefer, since we can insert inside.
      return insertInsideIfPossible ? DELayerHierarchyInsertRelativeInside : DELayerHierarchyInsertRelativeAbove;
    }
  } else {
    // For all other cases, we will insert above.
    return DELayerHierarchyInsertRelativeAbove;
  }
}

/// Returns an array of layer hierarchy models to insert for the given layer hierarchy model.
NS_INLINE NSArray<DELayer *> *deLayerHierarchyLayersToInsert(DELayer *_Nullable const layerHierarchy)
{
  // If this is somehow nil, then we have nothing to insert.
  if (layerHierarchy == nil) {
    return @[];
  }

  // If this is not a top level hierarchy placeholder, then we will want to insert itself.
  if (!layerHierarchy.isTopLevelHierarchy) {
    return @[ layerHierarchy ];
  }

  // If this is a top level hierarchy placeholder, then insert its sublayers and maskedLayers directly.
  NSArray<DELayer *> *layersToInsert = ({
    NSMutableArray<DELayer *> *layers = [NSMutableArray new];
    [layers addObjectsFromArray:layerHierarchy.sublayers];
    [layers addObjectsFromArray:layerHierarchy.maskedLayers];
    layers;
  });
  return layersToInsert;
}

#pragma mark - DELayer Mutations

@implementation DELayer (Mutations)

- (nonnull instancetype)modelByInsertingLayerHierarchy:(nullable DELayer *)insertingLayerHierarchy
                                  withSelectedPatchIDs:(nonnull NSArray<NSNumber *> *)selectedPatchIDs
                                     allPatchInstances:(nonnull NSArray<DEPatchInstance *> *)allPatchInstances
                                        mutationSource:(const DEMutationSource)mutationSource
                                insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                                            mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  // Determine the layer(s) to insert.
  NSArray<DELayer *> *insertLayerHierarchies = deLayerHierarchyLayersToInsert(insertingLayerHierarchy);
  if (insertLayerHierarchies.count == 0) {
    return self; // Nothing to insert.
  }

  // Build a simple map to easily lookup the patch models for layers.
  NSDictionary<NSNumber *, DEPatchInstance *> *patchInstanceMap = ({
    NSMutableDictionary<NSNumber *, DEPatchInstance *> *map = [NSMutableDictionary new];
    [allPatchInstances
      enumerateObjectsUsingBlock:^(DEPatchInstance *_Nonnull patchInstance, NSUInteger idx, BOOL *_Nonnull stop) {
        map[@(patchInstance.identifier)] = patchInstance;
      }];
    map;
  });

  // Build a set of the selected patch identifiers that correspond to layers.
  NSSet<NSNumber *> *selectedPatchIDSet =
    [NSSet setWithArray:[selectedPatchIDs filter:^BOOL(NSNumber *patchID) {
             DEPatchInstance *patch = patchInstanceMap[patchID];
             DECReportMustFixIfNil(patch, @"Cannot find patch to determine if it is a layer patch.");
             return patch.isLayer;
           }]];

  // Determine the reference layer for insertion.
  DEIdentifier referenceLayerID = [self insertionReferenceLayerID:selectedPatchIDSet];
  const BOOL referenceLayerIsRoot = referenceLayerID == self.identifier;

  // Determine characteristics about the reference layer.
  BOOL referenceLayerCanContainChildLayers = NO;
  if (referenceLayerID == DEIdentifierInvalid || referenceLayerIsRoot) {
    // If the reference layer is the root, then it can contain children.
    referenceLayerCanContainChildLayers = YES;
  } else {
    // The reference layer is not the root, so look it up.
    DEPatchInstance *layer = patchInstanceMap[@(referenceLayerID)];
    DECReportMustFixIfNil(layer, @"Cannot find reference patch to determine characteristics of layer for insertion.");
    referenceLayerCanContainChildLayers = [layer canContainChildLayers:mainLookup];
  }

  // Determine characteristics about the insertion.
  const BOOL insertionIsArtboard = deLayerHierarchyInsertionIsArtboard(insertLayerHierarchies, patchInstanceMap);

  // Determine where to insert relative to the reference layer based on source and layer characteristics.
  DELayerHierarchyInsertRelative insertRelative =
    deLayerHierarchyDetermineInsertRelative(referenceLayerID,
                                            mutationSource,
                                            insertionIsArtboard,
                                            referenceLayerIsRoot,
                                            referenceLayerCanContainChildLayers,
                                            insertInsideIfPossible);

  // Return updated model with insertion applied.
  switch (insertRelative) {
    case DELayerHierarchyInsertRelativeAbove: {
      return [self _modelWithInsertedLayerHierarchies:insertLayerHierarchies aboveReferenceLayerID:referenceLayerID];
    }

    case DELayerHierarchyInsertRelativeInside: {
      return [self _modelWithInsertedLayerHierarchies:insertLayerHierarchies insideReferenceLayerID:referenceLayerID];
    }

    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DELayerHierarchyInsertRelative, insertRelative);
  }
}

/// Updates the layer hierarchy model by inserting the layers from the layer hierarchy model into
/// it above the specified reference layer id.
- (nonnull instancetype)_modelWithInsertedLayerHierarchies:(nonnull NSArray<DELayer *> *)insertLayerHierarchies
                                     aboveReferenceLayerID:(const DEIdentifier)referenceLayerID
{
  DEReportMustFixIf(self.identifier == referenceLayerID,
                    @"Should not recurse onto the reference layer when inserting above.");

  // Checks our sublayers or maskedLayers for the referenced layer and inserts our layers above
  // that layer if found, returning the updated hierarchy and allowing us to stop.
  __block NSArray<DELayer *> *layers = @[];
  void (^sublayerBlock)(DELayer *_Nonnull, NSUInteger idx, BOOL *_Nonnull) =
    ^(DELayer *_Nonnull sublayerHierarchy, NSUInteger idx, BOOL *_Nonnull stop) {
      // If this sublayer is the reference layer, then insert above it.
      if (sublayerHierarchy.identifier == referenceLayerID) {
        // Insert layers such that they are inserted in order above the reference layer.
        NSMutableArray<DELayer *> *mutableLayers = [layers mutableCopy];
        [insertLayerHierarchies enumerateObjectsUsingBlock:^(DELayer *_Nonnull innerSublayerHierarchy,
                                                             NSUInteger innerIdx,
                                                             BOOL *_Nonnull innerStop) {
          [mutableLayers insertObject:innerSublayerHierarchy atIndex:(idx + innerIdx + 1)];
        }];
        layers = [mutableLayers copy];

        *stop = YES;
      } else {
        // If this is not the reference layer, then recurse on it to keep looking.
        DELayer *updatedSublayerHierarchy = [sublayerHierarchy _modelWithInsertedLayerHierarchies:insertLayerHierarchies
                                                                            aboveReferenceLayerID:referenceLayerID];

        // The pointer shouldn't change here but to be safe let's compare fully - we will short circuit if pointer equality passes
        if (![updatedSublayerHierarchy isEqual:sublayerHierarchy]) {
          // If sublayer hierarchy came back updated, then we found the reference layer and inserted.
          // So update in our layers and stop.
          NSMutableArray<DELayer *> *mutableLayers = [layers mutableCopy];
          mutableLayers[idx] = updatedSublayerHierarchy;
          layers = [mutableLayers copy];

          *stop = YES;
        }
      }
    };

  // First, check for updates in sublayers, stopping if any happen.
  if (self.sublayers.count) {
    layers = self.sublayers ?: @[];
    [self.sublayers enumerateObjectsUsingBlock:sublayerBlock];
    if (![layers isEqualToArray:self.sublayers]) {
      return [self modelWithSublayers:layers];
    }
  }

  // Second, check for updates in maskedLayers, stopping if any happen.
  if (self.maskedLayers.count) {
    layers = self.maskedLayers ?: @[];
    [self.maskedLayers enumerateObjectsUsingBlock:sublayerBlock];
    if (![layers isEqualToArray:self.maskedLayers]) {
      return [self modelWithMaskedLayers:layers];
    }
  }

  // No change in sublayers or maskedLayers, so return self unchanged.
  return self;
}

- (nonnull instancetype)_modelWithInsertedLayerHierarchies:(nonnull NSArray<DELayer *> *)insertLayerHierarchies
                                    insideReferenceLayerID:(const DEIdentifier)referenceLayerID
{
  // Find the reference layer and insert the layers top-most (at the end) of its sublayers.
  return [self _modelWithRecursiveMutationBlock:^DELayer *(DELayer *model) {
    if (model.identifier != referenceLayerID) {
      return model;
    }

    NSArray<DELayer *> *sublayers = model.sublayers ?: @[];
    sublayers = [sublayers arrayByAddingObjectsFromArray:insertLayerHierarchies];
    return [model modelWithSublayers:sublayers];
  }];
}

/// Helper to recursively walk through the layer hierarchy and mutate it. This will walk the tree depth-first
/// and will stop after mutating one layer hierarchy.
- (DELayer *)_modelWithRecursiveMutationBlock:(nonnull DELayer * (^)(DELayer *))mutationBlock
{
  // Call the mutation block, we're done if it changed anything!
  DELayer *updatedSelf = mutationBlock(self);
  if (updatedSelf != self) {
    return updatedSelf;
  }

  // Block to call on sublayers/maskedLayers which will recursively call this on their hierarchies
  // and update our set of layers if a change happens.
  __block NSArray<DELayer *> *layers = @[];
  void (^sublayerBlock)(DELayer *_Nonnull, NSUInteger idx, BOOL *_Nonnull) =
    ^(DELayer *_Nonnull sublayerHierarchy, NSUInteger idx, BOOL *_Nonnull stop) {
      // Call recursively on sublayer hierarchy.
      DELayer *updatedSublayerHierarchy = [sublayerHierarchy _modelWithRecursiveMutationBlock:mutationBlock];
      // If sublayerHierarchy updated, then replace in parent layers and stop mutating.
      if (![updatedSublayerHierarchy isEqual:sublayerHierarchy]) {
        NSMutableArray<DELayer *> *mutableLayers = [layers mutableCopy];
        mutableLayers[idx] = updatedSublayerHierarchy;
        layers = [mutableLayers copy];
        *stop = YES;
      }
    };

  // First, check for updates in sublayers, stopping if any happen.
  if (self.sublayers.count) {
    layers = self.sublayers;
    [self.sublayers enumerateObjectsUsingBlock:sublayerBlock];
    if (![layers isEqualToArray:self.sublayers]) {
      return [self modelWithSublayers:layers];
    }
  }

  // Second, check for updates in maskedLayers, stopping if any happen.
  if (self.maskedLayers.count) {
    layers = self.maskedLayers;
    [self.maskedLayers enumerateObjectsUsingBlock:sublayerBlock];
    if (![layers isEqualToArray:self.maskedLayers]) {
      return [self modelWithMaskedLayers:layers];
    }
  }

  // No change in sublayers or maskedLayers, so return self unchanged.
  return self;
}

#pragma mark - Model Updates

- (instancetype)modelWithIdentifier:(DEIdentifier)identifier
{
  return [[self class] modelWithIdentifier:identifier sublayers:self.sublayers maskedLayers:self.maskedLayers];
}

- (instancetype)modelWithSublayers:(nonnull NSArray<DELayer *> *)sublayers
{
  return [[self class] modelWithIdentifier:self.identifier sublayers:sublayers maskedLayers:self.maskedLayers];
}

- (instancetype)modelWithMaskedLayers:(nonnull NSArray<DELayer *> *)maskedLayers
{
  return [[self class] modelWithIdentifier:self.identifier sublayers:self.sublayers maskedLayers:maskedLayers];
}

static NSUInteger _indexOfLayerHierarchy(NSArray<DELayer *> *sublayers, DEIdentifier sublayerID)
{
  return [sublayers indexOfObjectPassingTest:^BOOL(DELayer *_Nonnull obj, NSUInteger idx, BOOL *_Nonnull stop) {
    if (obj.identifier == sublayerID) {
      *stop = YES;
      return YES;
    }
    return NO;
  }];
}

- (instancetype)modelByMovingSublayer:(DEIdentifier)sublayerID toIndex:(NSUInteger)index
{
  DELayer *newLayerHierarchy = self;
  NSMutableArray<DELayer *> *sublayers = [newLayerHierarchy.sublayers mutableCopy];

  NSUInteger oldIndex = _indexOfLayerHierarchy(sublayers, sublayerID);

  if (oldIndex == NSNotFound) {
    return self;
  }

  [sublayers moveObjectFromIndex:oldIndex toIndex:index];
  return [newLayerHierarchy modelWithSublayers:sublayers];
}

- (nullable instancetype)modelByFilteringLayerHierarchy:(BOOL (^)(DELayer *l))filter
{
  DEReportMustFixIfNil(filter, @"Need to provide a closure to filter the layer hierarchy");
  if (filter(self)) {
    auto newSublayers = [self.sublayers map:^id(DELayer *obj) {
      return [obj modelByFilteringLayerHierarchy:filter];
    }];

    auto newMasks = [self.maskedLayers map:^id(DELayer *obj) {
      return [obj modelByFilteringLayerHierarchy:filter];
    }];

    auto newLayerHierarchy = [self modelWithSublayers:newSublayers];
    newLayerHierarchy = [newLayerHierarchy modelWithMaskedLayers:newMasks];
    return newLayerHierarchy;
  }
  return nil;
}

static NSArray<DELayer *> *updateSublayers(NSArray<DELayer *> *_Nonnull sublayers,
                                           NSArray<NSNumber *> *layerIDs,
                                           DELayerArrangeOperation operation)
{
  // Get an enumerator to use to walk over the sublayers to determine what to change. If bringing
  // something forwards, then we are moving it towards the back of the array and thus must start
  // operation from the back of the array to make sure that we keep the items moved in relative order.
  NSEnumerator<DELayer *> *enumerator = nil;
  if (operation == DELayerArrangeOperationBringToFront || operation == DELayerArrangeOperationBringForwards) {
    enumerator = sublayers.reverseObjectEnumerator;
  } else {
    enumerator = sublayers.objectEnumerator;
  }

  // When we are moving sublayers to the front or back, we need to not move it past sublayers we
  // have already moved, so we keep a count and insert at that offset from the edge.
  NSUInteger countMoved = 0;

  // Enumerate and build up an updated sublayers array only if anything changes.
  NSMutableArray<DELayer *> *updatedSublayers = nil;
  for (DELayer *sublayer in enumerator) {
    // Recursively update layers within the sublayer.
    DELayer *updatedSublayer = [sublayer modelByApplyingArrangeOperation:operation onLayerIDs:layerIDs];

    // If we changed anything in this sublayer, we need to copy it over.
    BOOL shouldUpdate = updatedSublayer != sublayer;

    // Determine if this is one of the layers we want to move.
    BOOL shouldMove = [layerIDs containsObject:@(updatedSublayer.identifier)];

    // If we neither need to move nor update the sublayer, we can continue to the next one.
    if (!shouldMove && !shouldUpdate) {
      continue;
    }

    // Find the location of the sublayer as the idx may be different in the updated array.
    // Fall back to sublayers in case updatedSublayers has not been made yet.
    NSUInteger currentSublayerIdx = [updatedSublayers ?: sublayers indexOfObject:sublayer];

    // Now we need to find the desired index to update or move the sublayer into. If we end
    // up with none, which can be the case when the move would be a no-op, this will stay
    // as NSNotFound.
    NSUInteger desiredSublayerIdx = NSNotFound;

    // If we need to move it, figure out the correct desired position.
    if (shouldMove) {
      switch (operation) {
        case DELayerArrangeOperationSendToBack:
          // Front of array is "back" of layers, so move to front, skipping already moved.
          desiredSublayerIdx = countMoved++;
          break;
        case DELayerArrangeOperationSendBackwards:
          // Front of array is "back" of layers, so send to next lower index.
          desiredSublayerIdx = currentSublayerIdx > 0 ? currentSublayerIdx - 1 : NSNotFound;
          break;
        case DELayerArrangeOperationBringToFront:
          // Back of array is "front" of layers, so move to back, skipping already moved.
          desiredSublayerIdx = sublayers.count - 1 - countMoved++;
          break;
        case DELayerArrangeOperationBringForwards:
          // Back of array is "front" of layers, so send to next higher index.
          desiredSublayerIdx = currentSublayerIdx < sublayers.count - 1 ? currentSublayerIdx + 1 : NSNotFound;
          break;
        default:
          DE_SWITCH_UNEXPECTED_VALUE_REPORT(DELayerArrangeOperation, operation);
          break;
      }
    }

    // If we know we need to update it, but did not find a place to move it, then use the current index.
    if (desiredSublayerIdx == NSNotFound && shouldUpdate) {
      desiredSublayerIdx = currentSublayerIdx;
    }

    // If we did not find a place to put it, then we do not need to move or copy and should continue.
    if (desiredSublayerIdx == NSNotFound) {
      continue;
    }

    // Only make a mutable copy of the sublayers when we know we will need it.
    if (updatedSublayers == nil) {
      updatedSublayers = [sublayers mutableCopy];
    }

    // Update in array in correct location
    if (currentSublayerIdx == desiredSublayerIdx) {
      [updatedSublayers replaceObjectAtIndex:desiredSublayerIdx withObject:updatedSublayer];
    } else {
      [updatedSublayers removeObjectAtIndex:currentSublayerIdx];
      [updatedSublayers insertObject:updatedSublayer atIndex:desiredSublayerIdx];
    }
  }

  // updatesSublayers will only be non-nil if we mutated anything, so return unchanged sublayers
  // otherwise.
  return updatedSublayers ?: sublayers;
}

- (instancetype)modelByApplyingArrangeOperation:(DELayerArrangeOperation)operation
                                     onLayerIDs:(NSArray<NSNumber *> *)layerIDs
{
  DELayer *updatedModel = self;

  NSArray<DELayer *> *updatedSublayers = updateSublayers(self.sublayers, layerIDs, operation);
  if (updatedSublayers != updatedModel.sublayers) {
    updatedModel = [updatedModel modelWithSublayers:updatedSublayers];
  }

  NSArray<DELayer *> *updatedMaskedLayers = updateSublayers(self.maskedLayers, layerIDs, operation);
  if (updatedMaskedLayers != updatedModel.maskedLayers) {
    updatedModel = [updatedModel modelWithMaskedLayers:updatedMaskedLayers];
  }

  return updatedModel;
}

@end
