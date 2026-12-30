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

#import "DEInsertionModel+LayerArrangementMutations.h"

#import <Cocoa/Cocoa.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <Log/DLog.h>
#import <Model/DECommonPorts.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Utils/NSArray+DAdditions.h>

@implementation DEInsertionModel (LayerArrangementMutations)

- (DEInsertionModel *)arrangeLayers:(NSArray<NSNumber *> *)patchIDs operation:(DELayerArrangeOperation)operation
{
  DELayer *originalLayerModel = self.patch.layerHierarchy.root;

  DELayer *updatedLayerModel = [originalLayerModel modelByApplyingArrangeOperation:operation onLayerIDs:patchIDs];
  if (originalLayerModel == updatedLayerModel) {
    return self;
  }

  // TODO: Should we validate that we did not loose any rows here?

  DEPatchContainer *updateRoot = [self.patch modelByUpdatingLayerHierarchyRoot:updatedLayerModel];
  return [[self insertionModelWithPatch:updateRoot] insertionModelWithFocus:[DEEditorFocus layerPatches:patchIDs]];
}

DELayer *_Nullable findLayerOffsetFromLayer(DELayerHierarchy *_Nullable lh,
                                            DEIdentifier layerId,
                                            NSInteger offset,
                                            DELayer *_Nullable __autoreleasing *_Nullable outLayer)
{
  // Find the layer right above this one in the hierarchy, if there is one
  DELayer *parent = [lh findParentOfLayerWithIdentifier:layerId];
  if (!parent) {
    return nil;
  }
  DELayer *layerModel = [lh find:layerId];
  // Layer above = after it in the list
  NSInteger maskLayerIndex = [parent.sublayers indexOfObject:layerModel];
  NSInteger offsetIndex = maskLayerIndex + offset;

  if (maskLayerIndex != NSNotFound && offsetIndex >= 0 && offsetIndex < parent.sublayers.count) {
    if (outLayer) {
      *outLayer = layerModel;
    }
    return parent.sublayers[offsetIndex];
  } else {
    return nil;
  }
}

- (nullable DEInsertionModel *)createLayerMaskWithLayerId:(DEIdentifier)maskLayerID
{
  DEPatchContainer *currentContainer = self.patch;

  // This supports adding many layers initially to the masked layers, but we just add the one above
  NSArray *maskedLayerIds = nil;

  DELayer *maskLayerModel = nil;

  DEIdentifier layerAboveLayer =
    findLayerOffsetFromLayer(currentContainer.layerHierarchy, maskLayerID, +1, &maskLayerModel).identifier;
  if (layerAboveLayer != DEIdentifierInvalid) {
    maskedLayerIds = @[ @(layerAboveLayer) ];
  } else {
    return nil;
  }

  return [self _maskLayerID:maskLayerID withMaskedLayerIDs:maskedLayerIds maskLayerModel:maskLayerModel];
}

- (nullable DEInsertionModel *)maskLayerID:(DEIdentifier)maskLayerID withMaskedLayerIDs:(NSArray *)maskedLayerIds
{
  DELayer *maskLayerModel = [self.patch.layerHierarchy find:maskLayerID];
  return [self _maskLayerID:maskLayerID withMaskedLayerIDs:maskedLayerIds maskLayerModel:maskLayerModel];
}

- (nullable DEInsertionModel *)_maskLayerID:(DEIdentifier)maskLayerID
                         withMaskedLayerIDs:(NSArray *)maskedLayerIds
                             maskLayerModel:(DELayer *)maskLayerModel
{
  DEPatchContainer *currentContainer = self.patch;

  DELayerHierarchy *remainingHierarchy =
    [currentContainer.layerHierarchy layerHierarchyByRemovingLayersPassingTest:^BOOL(DELayer *l) {
      return [maskedLayerIds containsObject:@(l.identifier)];
    }];
  DELayer *maskedHierarchyRoot = [currentContainer.layerHierarchy.root filteredModelWithTest:^BOOL(DELayer *l) {
    return [maskedLayerIds containsObject:@(l.identifier)];
  }];
  DELayerHierarchy *maskedHierarchy = [DELayerHierarchy newWithRoot:maskedHierarchyRoot];

  if ([[maskedHierarchy identifierSet] containsObject:@(maskLayerID)]) {
    DEReportMustFix(@"Can't make clip because last identifier is in model.");
    return nil;
  }

  // If there's just one, then just insert that; otherwise insert the sublayers.
  NSArray<DELayer *> *maskedLayers =
    maskedHierarchy.root.identifier == DEIdentifierInvalid ? maskedHierarchy.root.sublayers : @[ maskedHierarchy.root ];

  // Set the maskedLayers
  DELayer *withMaskedLayers = [DELayer modelWithIdentifier:maskLayerID
                                                 sublayers:maskLayerModel.sublayers
                                              maskedLayers:maskedLayers];

  DELayerHierarchy *rootLayerModelWithUpdate =
    [remainingHierarchy layerHierarchyByReplacingLayerWithId:withMaskedLayers.identifier withLayer:withMaskedLayers];

  DEPatchContainer *newCurrent = [currentContainer modelByUpdatingLayerHierarchy:rootLayerModelWithUpdate];
  return [self insertionModelWithPatch:newCurrent];
}

- (nullable DEInsertionModel *)unsetAsMaskWithLayerId:(DEIdentifier)maskLayerID
{
  DEPatchContainer *currentContainer = self.patch;

  DELayerHierarchy *newLayerHierarchy = [currentContainer.layerHierarchy layerHierarchyByUnmaskingLayer:maskLayerID];
  if (!newLayerHierarchy) {
    // Parent for layer not found, not sure what to do, so do nothing.
    return nil;
  }
  DEPatchContainer *newCurrent = [currentContainer modelByUpdatingLayerHierarchy:newLayerHierarchy];
  return [self insertionModelWithPatch:newCurrent];
}

- (nullable DEInsertionModel *)addToAdjacentMaskWithLayerId:(DEIdentifier)newlyMaskedLayerId
{
  DEPatchContainer *currentContainer = self.patch;

  DELayer *newlyMaskedLayerModel;

  DELayer *layerBelowLayer =
    findLayerOffsetFromLayer(currentContainer.layerHierarchy, newlyMaskedLayerId, -1, &newlyMaskedLayerModel);
  if (!layerBelowLayer || layerBelowLayer.maskedLayers.count == 0) {
    return nil;
  }

  // Remove newlyMaskedLayer layer from its current parent
  DELayerHierarchy *remainingHierarchy =
    [currentContainer.layerHierarchy layerHierarchyByRemovingLayersPassingTest:^BOOL(DELayer *l) {
      return l.identifier == newlyMaskedLayerId;
    }];

  // Add to the mask (layerBelowLayer)
  NSArray *newMaskedLayers = [layerBelowLayer.maskedLayers arrayByAddingObject:newlyMaskedLayerModel];

  DELayer *updatedMask = [DELayer modelWithIdentifier:layerBelowLayer.identifier
                                            sublayers:layerBelowLayer.sublayers
                                         maskedLayers:newMaskedLayers];

  DELayerHierarchy *rootLayerModelWithUpdate =
    [remainingHierarchy layerHierarchyByReplacingLayerWithId:updatedMask.identifier withLayer:updatedMask];
  DEPatchContainer *newCurrent = [currentContainer modelByUpdatingLayerHierarchy:rootLayerModelWithUpdate];
  return [self insertionModelWithPatch:newCurrent];
}

- (nullable DEInsertionModel *)removeFromMaskedLayers:(DEIdentifier)currentlyMaskedLayer
{
  // Find our mask
  DEPatchContainer *currentContainer = self.patch;

  DELayer *layer = [currentContainer.layerHierarchy find:currentlyMaskedLayer];

  DELayer *mask = [currentContainer.layerHierarchy findMaskOfLayerWithIdentifier:currentlyMaskedLayer];
  if (!mask) {
    return nil;
  }

  // Remove from old location
  DELayerHierarchy *updated =
    [currentContainer.layerHierarchy layerHierarchyByRemovingLayersPassingTest:^BOOL(DELayer *l) {
      return l.identifier == currentlyMaskedLayer;
    }];

  DELayer *maskParent = [updated findParentOfLayerWithIdentifier:mask.identifier];
  DEReportMustFixIfNil(maskParent, @"Couldn't find a parent of layer with id:%llu", mask.identifier);

  NSInteger maskIndexInParent =
    [maskParent.sublayers indexOfObjectPassingTest:^BOOL(DELayer *_Nonnull obj, NSUInteger idx, BOOL *_Nonnull stop) {
      return obj.identifier == mask.identifier;
    }];
  if (maskIndexInParent == NSNotFound) {
    return nil;
  }

  NSMutableArray<DELayer *> *newParentSublayers = [maskParent.sublayers mutableCopy];
  // Inserting at that index will insert above
  [newParentSublayers insertObject:layer atIndex:maskIndexInParent + 1];
  DELayer *newParent = [DELayer modelWithIdentifier:maskParent.identifier
                                          sublayers:newParentSublayers
                                       maskedLayers:maskParent.maskedLayers];

  // Replace maskParent with updated version
  DELayerHierarchy *rootLayerModelWithUpdate = [updated layerHierarchyByReplacingLayerWithId:newParent.identifier
                                                                                   withLayer:newParent];

  DEPatchContainer *newCurrent = [currentContainer modelByUpdatingLayerHierarchy:rootLayerModelWithUpdate];
  return [self insertionModelWithPatch:newCurrent];
}

@end
