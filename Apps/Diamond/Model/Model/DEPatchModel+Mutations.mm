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

#import "DEPatchModel+Mutations.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Log/DLog.h>
#import <Model/DComponentReference+Mutations.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentUpgradeResult.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEMainLookup.h>
#import <Model/DEModelUpgradeUtils.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchEditorDataBuilder.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEPortValueReader.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue+DefaultValue.h>
#import <Model/DEValue+WireDefs.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DPair.h>
#import <Utils/NSArray+DAdditions.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Map.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DEPatchContainer (Mutations)

// This cleans up the connections by removing any connections that start/end at ports that no longer exist on the given subpatch.
- (NSArray *)_cleanupConnections:(NSArray *)connections
              afterUpdatingPatch:(DEPatchInstance *)oldPatch
                         toPatch:(DEPatchInstance *)newPatch
                         isInput:(BOOL)isInput
{
  NSArray *oldPorts = isInput ? oldPatch.inputs : oldPatch.outputs;
  NSArray *newPorts = isInput ? newPatch.inputs : newPatch.outputs;

  // If the ports are unchanged, then there are no connections to cleanup.
  if ([oldPorts isEqualToArray:newPorts]) {
    return connections;
  }

  NSSet *newPortIDs = [NSSet setWithArray:[newPorts map:^id(DEPortModel *port) {
                               return @(port.identifier);
                             }]];

  // Remove any connections to the patch that are to ports that have been removed.
  return [connections filter:^BOOL(DEConnectionModel *connection) {
    if (isInput) {
      return connection.toPatch != oldPatch.identifier || [newPortIDs containsObject:@(connection.toPort)];
    } else { // !portsAreInputs
      return connection.fromPatch != oldPatch.identifier || [newPortIDs containsObject:@(connection.fromPort)];
    }
  }];
}

- (NSArray<DEConnectionModel *> *)_updateConnectionsForOldPatch:(DEPatchInstance *)oldPatch
                                                    andNewPatch:(DEPatchInstance *)newPatch
                                            existingConnections:(NSArray<DEConnectionModel *> *)existingConnections
                                                      areInputs:(BOOL)updatingInputPorts
                                            brokeAnyConnections:(nullable BOOL *)brokeAnyConnections
{
  // This will update the connections from the old patch to the new one using the tags. Notes:
  // - Tagged ports should only have one port in the array, so it copies one to the other.
  // - Untagged ports can have multiple (such as math patches), so this will make sure to copy them over in order.
  NSArray *newConnections = existingConnections.copy;
  BOOL checkBrokenConnections = brokeAnyConnections != nil &&
    !*brokeAnyConnections; // We don't want to check if there is no flag or it is already on.
  NSSet<NSNumber *> *connectedPorts;
  if (checkBrokenConnections) {
    connectedPorts = [DEConnectionModel connectedPortsToPatchWithId:oldPatch.identifier
                                                        connections:existingConnections];
    checkBrokenConnections = (connectedPorts.count != 0);
  }

  const auto oldPortsByTag = updatingInputPorts ? oldPatch.inputsByTag : oldPatch.outputsByTag;
  const auto newPortsByTag = updatingInputPorts ? newPatch.inputsByTag : newPatch.outputsByTag;
  for (NSNumber *tag in oldPortsByTag.allKeys) {
    NSArray<DEPortModel *> *oldPorts = [oldPortsByTag objectForKey:tag];
    NSArray<DEPortModel *> *newPorts = [newPortsByTag objectForKey:tag];
    // First, attempt to match by tag.
    NSUInteger minimumPortCount = MIN(newPorts.count, oldPorts.count); // MIN returns 0 if one of the params is nil.
    for (NSUInteger i = 0; i < minimumPortCount; i++) {
      newConnections = [self _updateConnectionFromOldPort:oldPorts[i]
                                                toNewPort:newPorts[i]
                                      existingConnections:newConnections
                                       newPatchIdentifier:newPatch.identifier
                                                  isInput:updatingInputPorts];
    }
    if (oldPorts.count == 1 && newPorts == nil) {
      // If there was no matches by this tag, attempt to connect to other port of the same type. We will only connect
      // to this port if it is the only port of that type for both the old patch and the new patch.
      NSArray<DEPortModel *> *newPortsOfSameType = updatingInputPorts
        ? [newPatch inputsByType:oldPorts.firstObject.typeInfo.type]
        : [newPatch inputsByType:oldPorts.firstObject.typeInfo.type];
      if (newPortsOfSameType.count == 1) {
        newConnections = [self _updateConnectionFromOldPort:oldPorts.firstObject
                                                  toNewPort:newPortsOfSameType.firstObject
                                        existingConnections:newConnections
                                         newPatchIdentifier:newPatch.identifier
                                                    isInput:updatingInputPorts];
      } else if (checkBrokenConnections && [connectedPorts containsObject:@(oldPorts.firstObject.identifier)]) {
        // Not a match, that means we broke a connection.
        *brokeAnyConnections = YES;
        checkBrokenConnections = NO;
      }
    } else if (checkBrokenConnections && newPorts == nil &&
               [connectedPorts containsObject:@(oldPorts.firstObject.identifier)]) {
      // This means there are no ports with this tag in the new patch so there must be a broken connection.
      *brokeAnyConnections = YES;
      checkBrokenConnections = NO;
    } else if (checkBrokenConnections && oldPorts.count > newPorts.count) {
      // In the rare case there were more untagged ports in the old patch than in the new one,
      // we need to check for broken connections to/from those extra ports.
      NSUInteger i = minimumPortCount;
      while (checkBrokenConnections && i < oldPorts.count) {
        DEPortModel *oldPort = oldPorts[i];
        if ([connectedPorts containsObject:@(oldPort.identifier)]) {
          *brokeAnyConnections = YES;
          checkBrokenConnections = NO;
        }
        i++;
      }
    }
  }

  // Ensure all our connections are still valid and remove any that are no longer valid
  NSArray *connections = [self _cleanupConnections:newConnections
                                afterUpdatingPatch:oldPatch
                                           toPatch:newPatch
                                           isInput:updatingInputPorts];

  return connections;
}

// When you are deleting patches, try to preserve the graph by making new connections that go from the source of
// all inbound connections on the deleted patches to all destinations of outbound connections on the first port
// of the deleted patches.
- (NSArray<DEConnectionModel *> *)_connectionsToPreserveGraphWhenDeletingPatches:(NSSet<NSNumber *> *)identifiers
{
  NSMutableArray<DEConnectionModel *> *newConnections = [NSMutableArray array];

  NSArray<DEPatchInstance *> *deletedPatches =
    [self.patchGraph.patches objectsPassingTest:^BOOL(DEPatchInstance *obj, NSUInteger idx, BOOL *stop) {
      return [identifiers containsObject:@(obj.identifier)];
    }];

  // Only consider connecting to a patch that we can find, is not a layer, and is not hidden.
  bool (^shouldConsiderConnectingPatch)(DEPatchInstance *) = ^(DEPatchInstance *patch) {
    return patch != nil && patch.type != DEPatchTypeLayer && !patch.editorData.hidden;
  };

  // Only consider connecting to a port that we can find and is not hidden.
  bool (^shouldConsiderConnectingPort)(DEPortModel *) = ^(DEPortModel *port) {
    return port != nil && !port.editorData.hidden;
  };

  // Find original ports to connect outputs' destinations to
  for (DEPatchInstance *model in deletedPatches) {
    // Patches must have an input and an output for us to possibly be able to bridge them.
    DEIdentifier deletedInPortID = [model firstVisibleInputPort].identifier;
    DEIdentifier deletedOutPortID = [model firstVisibleOutputPort].identifier;
    if (deletedInPortID == DEIdentifierInvalid || deletedOutPortID == DEIdentifierInvalid) {
      continue;
    }

    // Patches must have incoming and outgoing connections from those ports for there to be
    // something to bridge.
    DEConnectionModel *inConnection = [self findConnectionToInputPort:deletedInPortID];
    if (!inConnection) {
      continue;
    }

    NSArray<DEConnectionModel *> *outConnections = [self findConnectionsFromOutputPort:deletedOutPortID];
    if (outConnections.count == 0) {
      continue;
    }

    // Filter outgoing connections to only include outgoing connections that we would want to bridge.
    outConnections = [outConnections filter:^BOOL(DEConnectionModel *conn) {
      // We only want to consider bridging outgoing connections that go to non-deleted patches. This
      // way we do not have to follow multiple outgoing connections to find the next non-deleted patch
      // and avoids suggesting new connections to patches that will be deleted.
      if ([identifiers containsObject:@(conn.toPatch)]) {
        return NO;
      }

      // Don't preserve connections to layer patches or hidden patches.
      DEPatchInstance *destPatch = [self findPatchWithIdentifier:conn.toPatch];
      if (!shouldConsiderConnectingPatch(destPatch)) {
        return NO;
      }

      DEPortModel *destPort = [destPatch findInputPort:conn.toPort];
      if (!shouldConsiderConnectingPort(destPort)) {
        return NO;
      }

      return YES;
    }];
    // Stop if we filtered out all outgoing connections.
    if (outConnections.count == 0) {
      continue;
    }

    // Since we have at least one outgoing connection to a non-deleted patch, we now just need to
    // walk back along our incoming connection to find the first non-deleted patch in that direction,
    // if any. Since we can only have one incoming connection, walking backwards is easier than
    // walking forwards.

    // Need to keep track of visited connections in case we have backwards edges as this will cause an infinite loop
    NSMutableSet<DEConnectionModel *> *visited = [NSMutableSet set];

    while (inConnection && ![visited containsObject:inConnection]) {
      [visited addObject:inConnection];
      DEPatchInstance *sourcePatch = [self findPatchWithIdentifier:inConnection.fromPatch];

      // Stop if we hit a patch that we do not want to consider.
      if (!shouldConsiderConnectingPatch(sourcePatch)) {
        inConnection = nil;
        break;
      }

      // If this is not a deleted patch, then this connection is valid and can be used to bridge.
      if (![identifiers containsObject:@(sourcePatch.identifier)]) {
        // Make sure that the port is valid for connecting and nil (but still stop) if it isn't.
        DEPortModel *sourcePort = [sourcePatch findOutputPort:inConnection.fromPort];
        if (!shouldConsiderConnectingPort(sourcePort)) {
          inConnection = nil;
        }
        break;
      }

      // If this is a deleted patch, then we will only bridge through connections to the first output
      // to avoid any ambiguity of which input/output logically flows to where.
      DEIdentifier sourceOutPortID = [sourcePatch firstVisibleOutputPort].identifier;
      if (inConnection.fromPort != sourceOutPortID) {
        inConnection = nil;
        break;
      }

      // Otherwise, we need to look for a valid connection coming into this patch to check next, so
      // first confirm that it has a visible input port.
      DEIdentifier sourceInPortID = [sourcePatch firstVisibleInputPort].identifier;
      if (sourceInPortID == DEIdentifierInvalid) {
        inConnection = nil;
        break;
      }

      // We have an input, so try to grab a connection from it and the loop will repeat to check its viability.
      inConnection = [self findConnectionToInputPort:sourceInPortID];
    }
    // Stop if we did not find a valid incoming connection from a non-deleted patch.
    if (!inConnection) {
      continue;
    }

    // If we got here, then we have at least one valid connection coming into this deleted patch (or
    // chain of deleted patches) and one valid connection going out of this deleted patch, so we can
    // make new connections from the original source to the original destination.
    for (DEConnectionModel *outConnection in outConnections) {
      DEConnectionModel *newConnection = [DEConnectionModel modelWithFromPortIdentifier:inConnection.fromPort
                                                                      ofPatchIdentifier:inConnection.fromPatch
                                                                       toPortIdentifier:outConnection.toPort
                                                                      ofPatchIdentifier:outConnection.toPatch];
      [newConnections addObject:newConnection];
    }
  }

  return newConnections;
}

- (NSArray<DEConnectionModel *> *)_updateConnectionFromOldPort:(DEPortModel *)oldPort
                                                     toNewPort:(DEPortModel *)newPort
                                           existingConnections:(NSArray<DEConnectionModel *> *)existingConnections
                                            newPatchIdentifier:(DEIdentifier)newPatchIdentifier
                                                       isInput:(BOOL)isInput
{
  DEPatchContainer *resultingContainer = self;
  NSMutableArray *newConnections = [existingConnections mutableCopy];
  NSArray<DEConnectionModel *> *oldConnections = @[];

  if (isInput) {
    // Inputs.
    if (DEConnectionModel *const oldConnection = [resultingContainer findConnectionToInputPort:oldPort.identifier]) {
      oldConnections = @[ oldConnection ];
    }
  } else {
    // Outputs.
    oldConnections = [resultingContainer findConnectionsFromOutputPort:oldPort.identifier];
  }

  // Remove old connections and create new connections.
  [newConnections removeObjectsInArray:oldConnections];
  [oldConnections enumerateObjectsUsingBlock:^(DEConnectionModel *oldConnection, NSUInteger idx, BOOL *stop) {
    if (isInput) {
      [newConnections addObject:[DEConnectionModel modelWithFromPortIdentifier:oldConnection.fromPort
                                                             ofPatchIdentifier:oldConnection.fromPatch
                                                              toPortIdentifier:newPort.identifier
                                                             ofPatchIdentifier:newPatchIdentifier]];
    } else {
      [newConnections addObject:[DEConnectionModel modelWithFromPortIdentifier:newPort.identifier
                                                             ofPatchIdentifier:newPatchIdentifier
                                                              toPortIdentifier:oldConnection.toPort
                                                             ofPatchIdentifier:oldConnection.toPatch]];
    }
  }];

  return newConnections.copy;
}

- (instancetype)modelWithUpdate:(DEPatchInstance *)update
{
  if (!update) {
    DEReportMustFix(@"Cannot update DEPatchContainer with nil model update.");
    return self;
  }
  return [self modelWithUpdates:@{@(update.identifier) : update}];
}

- (instancetype)modelWithUpdates:(NSDictionary<NSNumber *, DEPatchInstance *> *)updates
{
  __block NSArray<DEConnectionModel *> *connections = self.patchGraph.connections;
  __block BOOL foundUpdate = NO;

  NSArray<DEPatchInstance *> *newSubpatches =
    [self.patchGraph.patches mapObjects:^id(DEPatchInstance *patch, NSUInteger idx, BOOL *stop) {
      if (auto newPatch = updates[@(patch.identifier)]) {
        foundUpdate = YES;
        connections = [self _cleanupConnections:connections afterUpdatingPatch:patch toPatch:newPatch isInput:YES];
        connections = [self _cleanupConnections:connections afterUpdatingPatch:patch toPatch:newPatch isInput:NO];
        return newPatch;
      }
      return patch;
    }];

  if (foundUpdate) {
    DEPatchContainer *updatedModel = [[self class] modelWithIdentifier:self.identifier
                                                               builtin:self.builtin
                                                             prototype:self.prototype
                                                    componentReference:self.componentReference
                                                                  type:self.type
                                                                  name:self.name
                                                                inputs:self.inputs
                                                               outputs:self.outputs
                                                            patchGraph:[DEPatchGraph patchGraphWithPatches:newSubpatches
                                                                                               connections:connections]
                                                        layerHierarchy:self.layerHierarchy
                                                            editorData:self.editorData
                                                   replaceableBuiltins:self.replaceableBuiltins
                                                      isPatchEphemeral:self.isPatchEphemeral];

    // We remove a connection when the port no longer exist.
    // This port could've been binded, in which case we need to remove the binding patch too.
    //
    // After cleaning up the connections we find the ones we removed
    // and search if the origin of the connection was a binding, if it was, we removed it.
    NSMutableArray<DEConnectionModel *> *deletedConnections = [self.patchGraph.connections mutableCopy];
    [deletedConnections removeObjectsInArray:connections];
    NSMutableArray<NSNumber *> *bindingsToDelete = [NSMutableArray new];
    for (DEConnectionModel *connection in deletedConnections) {
      DEPatchInstance *fromPatch = [updatedModel findPatchWithIdentifier:connection.fromPatch];
      if (fromPatch.isLayerBindingOrCombiner) {
        [bindingsToDelete addObject:@(fromPatch.identifier)];
      }
    }
    if (bindingsToDelete.count) {
      updatedModel = [updatedModel modelByDeletingPatchesWithIdentifiers:bindingsToDelete];
    }
    return updatedModel;
  } else {
    return self;
  }
}

- (nonnull instancetype)modelByAddingPatch:(DEPatchInstance *)patch
{
  return [self modelByAddingPatch:patch
                         toParent:nil
                  selectedPatches:@[]
                   mutationSource:DEMutationSourceUnknown
                       // when inserting into the root we don't ever need a mainLookup because
                       // the layer goes straight to the top level and there we don't need to check
                       // if the parent canContainChildLayers
                       mainLookup:nil];
}

- (nonnull instancetype)modelByAddingPatch:(nonnull DEPatchInstance *)patch
                                  toParent:(nullable DELayer *)parent
                           selectedPatches:(NSArray<NSNumber *> *)selectedPatches
                            mutationSource:(const DEMutationSource)mutationSource
                                mainLookup:(_Nullable id<DEMainLookup>)mainLookup
{
  DELayerHierarchy *layerHierarchy = self.layerHierarchy;
  if (patch.type == DEPatchTypeLayer) {
    if ([layerHierarchy find:patch.identifier] ==
        nil) { // Only add it to a parent if it isn't already added to layerHierarchy
      // If parent is not specified we default to adding the patch to our root hierarchy
      parent = parent ?: self.layerHierarchy.root;

      NSArray<DEPatchInstance *> *allPatches = ({
        NSMutableArray<DEPatchInstance *> *patches = [NSMutableArray new];
        [patches addObjectsFromArray:self.patchGraph.patches];
        [patches addObject:patch];
        [patches copy];
      });

      DELayer *insert = [DELayer modelWithIdentifier:patch.identifier sublayers:@[] maskedLayers:@[]];

      if (parent) {
        // Parent, so insert this under that parent and update the hierarchy to contain it.
        DELayer *updatedLayerHierarchy = [parent modelByInsertingLayerHierarchy:insert
                                                           withSelectedPatchIDs:selectedPatches
                                                              allPatchInstances:allPatches
                                                                 mutationSource:mutationSource
                                                         insertInsideIfPossible:YES
                                                                     mainLookup:mainLookup];
        layerHierarchy = [layerHierarchy layerHierarchyByReplacingLayerWithId:updatedLayerHierarchy.identifier
                                                                    withLayer:updatedLayerHierarchy];
      } else {
        // No parent (which would default to root so no root), so insert this inside a new root.
        layerHierarchy = [[DELayerHierarchy alloc] initWithTopLayers:@[ insert ]];
        DEReportMustFix(@"Had to create a root layer hierarchy to insert layer. Should not be required.");
      }
    }
  }

  return [[self class]
    modelWithIdentifier:self.identifier
                builtin:self.builtin
              prototype:self.prototype
     componentReference:self.componentReference
                   type:self.type
                   name:self.name
                 inputs:self.inputs
                outputs:self.outputs
             patchGraph:[self.patchGraph modelWithPatches:[self.patchGraph.patches arrayByAddingObject:patch]]
         layerHierarchy:layerHierarchy
             editorData:self.editorData
    replaceableBuiltins:self.replaceableBuiltins
       isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByReplacingPatch:(DEPatchInstance *)existing withPatch:(DEPatchInstance *)newPatch
{
  return [self modelByReplacingPatch:existing withPatch:newPatch brokeAnyConnections:nil];
}

- (instancetype)modelByReplacingPatch:(DEPatchInstance *)existing
                            withPatch:(DEPatchInstance *)newPatch
                  brokeAnyConnections:(nullable BOOL *)brokeAnyConnections
{
  DEPatchContainer *model = self;

  NSArray<DEPatchInstance *> *newSubpatches = [self.patchGraph.patches map:^id(DEPatchInstance *obj) {
    if (obj.identifier == existing.identifier) {
      return newPatch;
    }
    return obj;
  }];

  // If the identifier changed and this is a layer, then we need to update the layer hierarchy as well.
  BOOL layerUpdated = existing.identifier != newPatch.identifier && newPatch.type == DEPatchTypeLayer;
  if (layerUpdated) {
    DELayerHierarchy *layerHierarchy = model.layerHierarchy;
    layerHierarchy = [layerHierarchy copyByApplyingIdentifierMap:^DEIdentifier(DEIdentifier identifier) {
      if (identifier == existing.identifier) {
        return newPatch.identifier;
      } else {
        return identifier;
      }
    }];
    model = [model modelByUpdatingLayerHierarchy:layerHierarchy];
  }

  // Update connections for inputs and outputs matching ports by tag or in order for untagged ports.
  NSArray<DEConnectionModel *> *connections = model.patchGraph.connections;
  connections = [self _updateConnectionsForOldPatch:existing
                                        andNewPatch:newPatch
                                existingConnections:connections
                                          areInputs:YES
                                brokeAnyConnections:brokeAnyConnections];
  connections = [self _updateConnectionsForOldPatch:existing
                                        andNewPatch:newPatch
                                existingConnections:connections
                                          areInputs:NO
                                brokeAnyConnections:brokeAnyConnections];

  if (layerUpdated) {
    // For a replaced layer, now that we know which connections remain, we also want
    // to update any bindings or outputs referencing the existing layer as deleteWith
    // or layerID in the patches editorData. We will not update bindings with a broken
    // connection so they can be deleted later.
    NSMutableArray *patchesToReplace = [NSMutableArray new];
    NSMutableIndexSet *indexSet = [NSMutableIndexSet new];
    for (NSUInteger i = 0; i < newSubpatches.count; i++) {
      DEPatchInstance *patch = newSubpatches[i];

      // Ignore bindings not connected to the new patch.
      if (patch.isLayerBinding || patch.isLayerOutput) {
        BOOL isConnectedToTheNewPatch = NO;
        for (const DEConnectionModel *c in connections) {
          if (c.fromPatch == patch.identifier && c.toPatch == newPatch.identifier) {
            isConnectedToTheNewPatch = YES;
            break;
          }
          if (c.toPatch == patch.identifier && c.fromPatch == newPatch.identifier) {
            isConnectedToTheNewPatch = YES;
            break;
          }
        }
        if (!isConnectedToTheNewPatch) {
          continue;
        }
      }

      DEPatchEditorData *newEditorData = nil;
      if ([patch.editorData.deleteWith containsObject:@(existing.identifier)]) {
        NSMutableSet *newDeleteWith = [patch.editorData.deleteWith mutableCopy];
        [newDeleteWith removeObject:@(existing.identifier)];
        [newDeleteWith addObject:@(newPatch.identifier)];
        newEditorData = [patch.editorData withDeleteWith:newDeleteWith.copy];
      }
      if (patch.editorData.layerId == existing.identifier) {
        if (!newEditorData) {
          newEditorData = [patch.editorData copy];
        }
        newEditorData = [newEditorData withLayerId:newPatch.identifier];
      }
      if (newEditorData) {
        [patchesToReplace addObject:[patch modelByApplyingEditorData:newEditorData]];
        [indexSet addIndex:i];
      }
    }
    if (indexSet.count) {
      NSMutableArray *updatedSubPatches = [NSMutableArray arrayWithArray:newSubpatches];
      [updatedSubPatches replaceObjectsAtIndexes:indexSet withObjects:patchesToReplace];
      newSubpatches = updatedSubPatches.copy;
    }
  }

  return [[model modelWithSubpatches:newSubpatches] modelWithConnections:connections];
}

- (instancetype)modelByDeletingPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiersArray
{
  return [self modelByDeletingPatchesWithIdentifiers:identifiersArray outDeletedIdentifiers:nil];
}

- (instancetype)modelWithSubpatches:(NSArray<DEPatchInstance *> *)subpatches
{
  return [self modelWithPatchGraph:[self.patchGraph modelWithPatches:subpatches]];
}

- (instancetype)modelByDeletingPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiersArray
                                outDeletedIdentifiers:
                                  (NSSet<NSNumber *> *_Nonnull __autoreleasing *_Nullable)outDeletedIdentifiers
{
  NSSet<NSNumber *> *deletedIdentifiers = nil;
  NSArray<DEPatchInstance *> *filteredSubpatches =
    [self _patchesAfterDeletingPatchesWithIdentifiers:identifiersArray
                                              patches:self.patchGraph.patches
                                outDeletedIdentifiers:&deletedIdentifiers];
  if (outDeletedIdentifiers) {
    *outDeletedIdentifiers = deletedIdentifiers;
  }

  // Find port identifiers to delete because they were connected to a patch we just deleted
  NSMutableSet<NSNumber *> *portIdentifiersToDelete = [NSMutableSet set];
  for (DEPatchInstance *obj in self.patchGraph.patches) {
    if ([deletedIdentifiers containsObject:@(obj.identifier)]) {
      if ([self childIsGroupInput:obj]) {
        DEConnectionModel *cm = [self inboundConnectionToSubpatchPort:obj.firstInputPortID];

        // Only delete if we have 1 connection from this port. There are cases during upgrade where we can get into
        // a state where a port into a component can be pointing to multiple internal port patches and when we delete one of these patches
        // it also deletes the port meaning that the OTHER connection can't find the port, causing a crash
        if (cm && [self.patchGraph countConnectionsFromOutputPort:cm.fromPort] <= 1) {
          [portIdentifiersToDelete addObject:@(cm.fromPort)];
        } else {
          DEReportMustFix(@"We thought this was a subpatch input, but no connection found: %@", obj);
        }
      }

      if ([self childIsGroupOutput:obj]) {
        DEConnectionModel *cm = [self outboundConnectionFromSubpatchPort:obj.firstOutputPortID];
        if (cm) {
          [portIdentifiersToDelete addObject:@(cm.toPort)];
        } else {
          DEReportMustFix(@"We thought this was a subpatch output, but no connection found: %@", obj);
        }
      }
    }
  }

  NSArray<DEConnectionModel *> *connections = self.patchGraph.connections;
  auto additionalConnections = [self _connectionsToPreserveGraphWhenDeletingPatches:deletedIdentifiers];
  if (additionalConnections.count) {
    connections = [connections arrayByAddingObjectsFromArray:additionalConnections];
  }

  // Remove ports that were connected to deleted macro input/output splitters
  NSArray *inputs = [self.inputs filter:^BOOL(DEPortModel *port) {
    return ![portIdentifiersToDelete containsObject:@(port.identifier)];
  }];
  NSArray *outputs = [self.outputs filter:^BOOL(DEPortModel *port) {
    return ![portIdentifiersToDelete containsObject:@(port.identifier)];
  }];

  // Remove anything connected to patches with the given identifiers
  NSArray *filteredConnections =
    [connections objectsPassingTest:^BOOL(DEConnectionModel *connection, NSUInteger idx, BOOL *stop) {
      return !([deletedIdentifiers containsObject:@(connection.fromPatch)] ||
               [deletedIdentifiers containsObject:@(connection.toPatch)]);
    }];

  // Before deleting the selected layers, we need to unmask the ones that are mask, so we can put back the masked children back in the Layer Hierarchy.
  DELayerHierarchy *newLayerHierarchy =
    [self.layerHierarchy layerHierarchyByUnmaskingLayers:deletedIdentifiers.allObjects];

  if (self.layerHierarchy && !newLayerHierarchy) {
    DEReportMustFix(@"We couldn't unmask some of the layers on: %@", deletedIdentifiers.allObjects);
    // If there's an error on the unmasking, then return the same patch model.
    return self;
  }

  DELayerHierarchy *filteredLayerHierarchy =
    [newLayerHierarchy layerHierarchyByRemovingLayersPassingTest:^BOOL(DELayer *l) {
      return [deletedIdentifiers containsObject:@(l.identifier)];
    }];

  // Update our immutable object graph
  DEPatchContainer *newParent = [[self class]
    modelWithIdentifier:self.identifier
                builtin:self.builtin
              prototype:self.prototype
     componentReference:self.componentReference
                   type:self.type
                   name:self.name
                 inputs:inputs
                outputs:outputs
             patchGraph:[DEPatchGraph patchGraphWithPatches:(id)filteredSubpatches connections:filteredConnections]
         layerHierarchy:filteredLayerHierarchy
             editorData:self.editorData
    replaceableBuiltins:self.replaceableBuiltins
       isPatchEphemeral:self.isPatchEphemeral];
  return newParent;
}

// Patches have a deleteWith set in their editor data, which indicates that the patch should be deleted when all
// patches listed in the set have been removed. This repeatedly removes patches that should be deleted due to
// deleteWith until the set settles. We have to do this repeatedly, since something you delete because of deleteWith
// may have other patches that need to be removed because it was removed. Modifies identifiers to be the complete
// set of deleted patches.
- (NSArray<DEPatchInstance *> *)_patchesAfterDeletingPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiers
                                                                    patches:(NSArray<DEPatchInstance *> *)patches
                                                      outDeletedIdentifiers:
                                                        (NSSet<NSNumber *> *_Nonnull __autoreleasing *_Nullable)
                                                          outDeletedIdentifiers
{
  NSMutableSet<NSNumber *> *identifiersToDelete = [NSMutableSet set];
  __block BOOL deletedAdditionalPatches = NO;

  // Skip virtual sublayers if they are being deleted without its sublayer container
  identifiers = [identifiers map:^id _Nullable(NSNumber *identifierObject) {
    const DEIdentifier patchID = identifierObject.deIdentifierValue;
    DEPatchInstance *patch =
      [patches de_firstObjectPassingTest:^BOOL(DEPatchInstance *_Nonnull candidatePatch, NSUInteger idx, BOOL *stop) {
        return candidatePatch.identifier == patchID;
      }];
    if (patch.isVirtualLayer) {
      if (DELayer *const parentLayer = [self.layerHierarchy findParentOfLayerWithIdentifier:patchID]) {
        const DEIdentifier sublayerContainerID = parentLayer.identifier;
        if (![identifiers containsObject:@(sublayerContainerID)]) {
          return nil;
        }
      }
    }
    return identifierObject;
  }];

  auto addIdentifierAndPossiblyLayerChildrenForDeletion = ^void(NSNumber *identifier) {
    [identifiersToDelete addObject:identifier];

    // Any time we add a new layer for deletion we need to do an additional pass through the patches to check for cascading deletes
    deletedAdditionalPatches = YES;

    // If this is a layer we want to also delete all children from the layer hierarchy
    // Speed note: If we could look up the patch prototype quickly we could skip doing this for non-layer patches
    DELayer *patchHierarchy = [self.layerHierarchy find:identifier.deIdentifierValue];
    // Note, we don't just do patchHierarchy.identifiersInModel because that includes patches which are masked
    // by this patch. Patches which are masked are more like siblings, not children, so we go through children directly
    for (DELayer *child in patchHierarchy.sublayers) {
      [identifiersToDelete unionSet:child.identifiersInModel];
    }
  };

  for (NSNumber *identifier in identifiers) {
    addIdentifierAndPossiblyLayerChildrenForDeletion(identifier);
  }

  // Repeatedly check for additional patches to delete if there were any patches deleted in the last run. We
  // do this because when you delete a patch, there may be patches that should be deleted as a result of it.
  while (deletedAdditionalPatches) {
    // Reset this so that it will only be YES at the end of this loop if we find another patch to remove.
    deletedAdditionalPatches = NO;

    patches = [patches mapObjects:^id(DEPatchInstance *patch, NSUInteger idx, BOOL *stop) {
      // If this is already marked to delete, then just remove it and don't worry about deleteWith.
      if ([identifiersToDelete containsObject:@(patch.identifier)]) {
        return nil;
      }

      // Get the set of patches that this patch should be deleted with. If the patch refers to a layerID,
      // then it should also delete if that layer patch is removed, so add it to the set.
      NSSet *deleteWith = patch.editorData.deleteWith ?: [NSSet set];
      if (patch.editorData.layerId) {
        deleteWith = [deleteWith setByAddingObject:@(patch.editorData.layerId)];
      }

      // If nothing to delete with, then we will keep this patch.
      if (deleteWith.count != 0) {
        // Compute what deleteWith would be like after removing any patches that we are deleting.
        NSSet<NSNumber *> *dwAfterDelete = ({
          NSMutableSet<NSNumber *> *s = [deleteWith mutableCopy];
          [s minusSet:identifiersToDelete];
          [s copy];
        });

        if (dwAfterDelete.count == 0) {
          // All deleteWith identifiers are being removed, so we'll remove this patch, too.
          addIdentifierAndPossiblyLayerChildrenForDeletion(@(patch.identifier));

          // Return nil to remove this patch from the patches; this avoids us getting stuck in this
          // loop forever.
          return nil;
        } else if (dwAfterDelete.count != deleteWith.count) {
          // Some deleteWith identifiers are being removed, but not all, so just adjust deleteWith.
          DEPatchEditorData *ed = [patch.editorData withDeleteWith:dwAfterDelete];
          return [patch modelByApplyingEditorData:ed];
        }
      }

      return patch;
    }];
  }

  if (outDeletedIdentifiers) {
    *outDeletedIdentifiers = [identifiersToDelete copy];
  }

  return patches;
}

- (nullable DEComponentUpgradeResult *)
  modelByDeconstructingAllInstancesOfComponent:(NSString *)componentPrototype
                                    mainLookup:(id<DEMainLookup>)mainLookup
                             staticValueReader:(id<DEStaticPortValueReader>)staticValueReader
                              outAddedPatchIDs:(NSArray<NSNumber *> *_Nullable __autoreleasing *_Nullable)addedPatchIDs
{
  NSArray<DEPatchInstance *> *instances = [self findAllInstancesOfPrototypeInGraph:componentPrototype];

  DEPatchContainer *upgradedSelf = self;
  DIdentifierMutableDictionary<DEValue *> *portValuesToAdd = [DIdentifierMutableDictionary new];
  NSMutableSet<NSNumber *> *portValuesToRemove = [NSMutableSet set];

  for (DEPatchInstance *instance in instances) {
    DEComponentUpgradeResult *upgraded = [upgradedSelf modelByDeconstructingInstanceWithIdentifier:instance.identifier
                                                                                        mainLookup:mainLookup
                                                                                 staticValueReader:staticValueReader
                                                                                  outAddedPatchIDs:addedPatchIDs];
    upgradedSelf = upgraded.upgradedRootPatch;

    [portValuesToAdd addEntriesFrom:upgraded.portValuesToAdd];
    [portValuesToRemove unionSet:upgraded.portValuesToRemove];
  }

  if (upgradedSelf == self && portValuesToAdd.count == 0 && portValuesToRemove.count == 0) {
    return nil;
  }

  return [[DEComponentUpgradeResult alloc] initWithUpgradedRootPatch:upgradedSelf
                                                     portValuesToAdd:portValuesToAdd.immutableCopy
                                                  portValuesToRemove:portValuesToRemove];
}

- (DEComponentUpgradeResult *)
  modelByDeconstructingInstanceWithIdentifier:(DEIdentifier)patch
                                   mainLookup:(id<DEMainLookup>)mainLookup
                            staticValueReader:(id<DEStaticPortValueReader>)staticValueReader
                             outAddedPatchIDs:(NSArray<NSNumber *> *_Nullable __autoreleasing *_Nullable)addedPatchIDs
{
  // Get the component that we are about to detach (ungroup)
  DEComponentInstance *oldInstance =
    DESafeCastToClass([self.patchGraph findPatchWithIdentifier:patch], DEComponentInstance);
  DEComponentAndValues *componentAndValues = [mainLookup componentAndValuesForInstance:oldInstance];

  DIdentifierMutableDictionary<DEValue *> *portValuesToAdd = [DIdentifierMutableDictionary new];
  NSMutableSet<NSNumber *> *portValuesToRemove = [NSMutableSet set];

  if (!oldInstance || !componentAndValues) {
    DEReportMustFix(@"Tried to deconstruct an instance, but we couldn't find the instance + main");
    return [[DEComponentUpgradeResult alloc] initWithUpgradedRootPatch:self
                                                       portValuesToAdd:portValuesToAdd.immutableCopy
                                                    portValuesToRemove:portValuesToRemove];
  }

  // We copy the guts of the main using this map, then replace the old instance with the copied guts. The copy
  // uses the instance's ID, so that if we run this on multiple instances (such as when deleting the main component)
  // each copy of the guts will have unique IDs.
  // Note that the code below depends on instance.inputs[0].identifier == identifierMap(main.inputs[0].identifier). We can't
  // use just any 'ol map function here.
  DEIdentifierMap identifierMap =
    DEIdentifierMapForCopyingMainComponentToInstance(oldInstance.identifier, componentAndValues.component.identifier);

  // Copy all values from the main, remapping them for the new ports
  [portValuesToAdd
    addEntriesFrom:
      remapPortValuesWithPreviousPatchGraph(
        componentAndValues.staticValues,
        componentAndValues.component.patchGraph,
        identifierMap,
        DEIdentifierInvalid, // If anything mapped to the old main we are decontructing it there is nothing this can point to, so...
        DEIdentifierInvalid // allow it to be remapped to a broken layer, so it will just show invalid layer and need to be fixed.
        )];

  DELayerHierarchy *newLayerHierarchy = self.layerHierarchy;
  if (oldInstance.isLayer) {
    // If it's a layer component, we want to update the layer hierarchy because we want to 'explode' component
    // into groups and layers
    DELayerHierarchy *copiedLayerHierarchy =
      [componentAndValues.component.layerHierarchy copyByApplyingIdentifierMap:identifierMap];
    newLayerHierarchy = [self.layerHierarchy layerHierarchyByReplacingLayerWithId:oldInstance.identifier
                                                                       withLayers:copiedLayerHierarchy.topLayers];
  }

  // Get the subpatches and remove the patch/component that we are ungrouping/detaching
  NSMutableArray<DEPatchInstance *> *newSubpatches = [self.patchGraph.patches mutableCopy];
  [newSubpatches removeObject:oldInstance];

  // This is to store extra patches that need to be removed when ungroup patches. For example, removing combiner patches that have no input connections
  NSMutableSet<NSNumber *> *patchesToRemove = [NSMutableSet set];

  DEPatchGraph *copiedPatchGraph = [componentAndValues.component.patchGraph copyByApplyingIdentifierMap:identifierMap];

  if (addedPatchIDs) {
    NSMutableArray<NSNumber *> *copiedPatches = [NSMutableArray new];
    for (DEPatchInstance *patchInstance in copiedPatchGraph.patches) {
      [copiedPatches addObject:@(patchInstance.identifier)];
    }
    *addedPatchIDs = copiedPatches.copy;
  }

  CGPoint groupPosition = oldInstance.editorData.position;
  for (DEPatchInstance *sub in copiedPatchGraph.patches) {
    if ([sub isGroupInputOrOutput]) {
      // This one is deleted. It technically never existed, but we need to keep track of changes
      // we made while copying over patches so that we can reconnect ports ignoring these
      // patches that didn't make the cut.
      [patchesToRemove addObject:@(sub.identifier)];
    } else {
      // This patch is copied into ourselves. We update the position too
      CGPoint currentPos = sub.editorData.position;
      [newSubpatches
        addObject:[sub modelWithPosition:(CGPoint) {currentPos.x + groupPosition.x, currentPos.y + groupPosition.y}]];
    }
  }

  struct DEPatchAndPortIdentifier {
    DEIdentifier patchID;
    DEIdentifier portID;
  };

  // We want to reconnect any external patch connections from the patch group to the underlying patches
  NSMutableArray *newConnections = [NSMutableArray array];
  for (DEConnectionModel *c in copiedPatchGraph.connections) {
    if (c.toPatch == patch) {
      // When connection is connected to the the output of the component
      // Layer/Patch Component Container -> External Patches
      DEIdentifier instanceOutputBeingDeleted = c.toPort;
      DEPatchAndPortIdentifier internalPortPoweringDeletedOutput = {.patchID = c.fromPatch, .portID = c.fromPort};

      // Reroute: Internal Component Subpatches -> Layer/Patch Component Container -> External Patch
      // To: Internal Component Subpatches -> External Patch
      DEPatchInstance *internalPatch =
        [copiedPatchGraph findPatchWithIdentifier:internalPortPoweringDeletedOutput.patchID];
      if (internalPatch && [patchesToRemove containsObject:@(internalPatch.identifier)]) {
        // If the internal patch is being deleted (usually because it is a group output patch) then we go one
        // level back for the real internal patch which was powering the now-deleted group output patch
        if (DEConnectionModel *connectionToDeletedPatch =
              [copiedPatchGraph findConnectionToInputPort:internalPatch.firstInputPortID]) {
          internalPortPoweringDeletedOutput = {.patchID = connectionToDeletedPatch.fromPatch,
                                               .portID = connectionToDeletedPatch.fromPort};
        }
      }

      // Get all the connections that are connected to the output port of the component
      NSArray<DEConnectionModel *> *outbound = [self findConnectionsFromOutputPort:instanceOutputBeingDeleted];

      NSArray<DEConnectionModel *> *replacements =
        [outbound mapObjects:^DEConnectionModel *(DEConnectionModel *outsideConnection, NSUInteger idx, BOOL *stop) {
          return [DEConnectionModel modelWithFromPortIdentifier:internalPortPoweringDeletedOutput.portID
                                              ofPatchIdentifier:internalPortPoweringDeletedOutput.patchID
                                               toPortIdentifier:outsideConnection.toPort
                                              ofPatchIdentifier:outsideConnection.toPatch];
        }];

      // Add the rerouted connections
      [newConnections addObjectsFromArray:replacements];
    } else if (c.fromPatch == patch) {
      // When connection is connected to the the input port of the component
      // External Patch -> Layer/Patch Component -> Internal component subpatches
      DEIdentifier instanceInputBeingDeleted = c.fromPort;

      NSArray<DEConnectionModel *> *internalConnectionsPoweredByDeletedInput = @[ c ];

      DEPatchInstance *internalPatchPoweredByDeletedInput = [copiedPatchGraph findPatchWithIdentifier:c.toPatch];
      if (internalPatchPoweredByDeletedInput &&
          [patchesToRemove containsObject:@(internalPatchPoweredByDeletedInput.identifier)]) {
        // If the internal patch being powered by this connection is being deleted, it is probably a group input patch.
        // We should instead re-route any connections coming *from* that internal group input patch
        internalConnectionsPoweredByDeletedInput =
          [copiedPatchGraph findConnectionsFromOutputPort:internalPatchPoweredByDeletedInput.firstOutputPortID];
      }

      DEConnectionModel *connectionPoweringDeletedInput = [self findConnectionToInputPort:instanceInputBeingDeleted];
      if (connectionPoweringDeletedInput) {
        DEPatchInstance *patchPoweringDeletedInput =
          [self findPatchWithIdentifier:connectionPoweringDeletedInput.fromPatch];
        if (patchPoweringDeletedInput.isLayerBindingOrCombiner) {
          // This is a layer binding to this component which should be deleted
          [patchesToRemove addObject:@(patchPoweringDeletedInput.identifier)];

          // Go one level back to find the real port powering this deleted input
          connectionPoweringDeletedInput = [self findConnectionToInputPort:patchPoweringDeletedInput.firstInputPortID];
        }
      }

      if (connectionPoweringDeletedInput) {
        NSArray<DEConnectionModel *> *replacements = [internalConnectionsPoweredByDeletedInput
          mapObjects:^DEConnectionModel *(DEConnectionModel *poweredByDeletedInput, NSUInteger idx, BOOL *stop) {
            return [DEConnectionModel modelWithFromPortIdentifier:connectionPoweringDeletedInput.fromPort
                                                ofPatchIdentifier:connectionPoweringDeletedInput.fromPatch
                                                 toPortIdentifier:poweredByDeletedInput.toPort
                                                ofPatchIdentifier:poweredByDeletedInput.toPatch];
          }];
        [newConnections addObjectsFromArray:replacements];
      } else {
        // Nothing was powering this now-deleted input. It is very common for the input ports to be connected directly to a layer binding internally.
        // It is okay to leave these internal layer bindings around, but we can do better by tidying them up and deleting them.
        for (DEConnectionModel *noLongerPoweredConnection in internalConnectionsPoweredByDeletedInput) {
          DEPatchInstance *internalPatchNoLongerConnectedToAnything =
            [copiedPatchGraph findPatchWithIdentifier:noLongerPoweredConnection.toPatch];
          if (internalPatchNoLongerConnectedToAnything.isLayerBindingOrCombiner) {
            [patchesToRemove addObject:@(internalPatchNoLongerConnectedToAnything.identifier)];
          }
        }
      }
    } else {
      // Preserve any internal connections. If it is to an internal deleted patch (such as groupInput or groupOutput), then
      // it will get cleaned up in modelByDeletingPatchesWithIdentifiers
      [newConnections addObject:c];
    }
  }

  // Remove all layer bindings that were representing this newly ungrouped connection
  for (DEConnectionModel *connection in self.patchGraph.connections) {
    if (connection.toPatch == patch) {
      DEPatchInstance *fromPatch = [self findPatchWithIdentifier:connection.fromPatch];
      if (fromPatch.isLayerBindingOrCombiner) {
        // This is a layer binding patch which is connected to the now-ungrouped instance. Delete this
        [patchesToRemove addObject:@(fromPatch.identifier)];
      }
    }
  }

  NSArray<DEConnectionModel *> *updatedConnections =
    [self.patchGraph.connections arrayByAddingObjectsFromArray:newConnections];

  // Remove all the connections that are connected to the patch group
  updatedConnections = [updatedConnections objectsPassingTest:^BOOL(
                                             DEConnectionModel *connection, NSUInteger idx, BOOL *stop) {
    if (connection.fromPatch == patch || connection.toPatch == patch) {
      return NO;
    }
    return YES; // Doesn't involve the deleted instance. Keep it. The modelByDeletingPatchesWithIdentifiers will clean up all other connections involving a deleted patch
  }];

  DEPatchContainer *newContainerSelf =
    [[self modelWithPatchGraph:[DEPatchGraph patchGraphWithPatches:newSubpatches connections:updatedConnections]]
      modelByUpdatingLayerHierarchy:newLayerHierarchy];

  NSSet<NSNumber *> *allDeletedPatches = nil;
  newContainerSelf = [newContainerSelf modelByDeletingPatchesWithIdentifiers:patchesToRemove.allObjects
                                                       outDeletedIdentifiers:&allDeletedPatches];

  // Now, starting at the inputs take any static values and copy them forward on the connections for each deleted patch. This will
  // handle passing those values through deleted groupInput and layerBinding patches.
  for (DEPortModel *input in componentAndValues.component.inputs) {
    DEIdentifier instanceInputID = identifierMap(input.identifier);

    DEValue *staticValueSetOnInstanceInput = [staticValueReader readStaticValueForMainInputPort:input
                                                                            ofComponentInstance:oldInstance
                                                                                        inScope:self];
    staticValueSetOnInstanceInput = staticValueSetOnInstanceInput ?: input.defaultValue;

    if (staticValueSetOnInstanceInput) {
      // This input port is going away, so we clean up by removing this value from the port value map. This
      // value will be set directly on an inner port instead.
      [portValuesToRemove addObject:@(instanceInputID)];

      for (DEConnectionModel *connection in copiedPatchGraph.connections) {
        if (connection.fromPort == instanceInputID) {
          [DEPatchContainer _copyStaticValue:staticValueSetOnInstanceInput
                  fromDeletedInputConnection:connection
                           entireCopiedGraph:copiedPatchGraph
                           allDeletedPatches:allDeletedPatches
                       tempCombinedVecValues:[DIdentifierMutableDictionary new]
                                   outValues:portValuesToAdd];
        }
      }
    }
  }

  for (NSNumber *valueToRemove in portValuesToRemove) {
    // Make sure we don't accidentally add values we meant to remove
    portValuesToAdd[valueToRemove.deIdentifierValue] = nil;
  }

  return [[DEComponentUpgradeResult alloc] initWithUpgradedRootPatch:newContainerSelf
                                                     portValuesToAdd:portValuesToAdd.immutableCopy
                                                  portValuesToRemove:portValuesToRemove];
}

+ (void)_copyStaticValue:(DEValue *)staticValue
  fromDeletedInputConnection:(DEConnectionModel *)deletedInputConnection
           entireCopiedGraph:(DEPatchGraph *)graph
           allDeletedPatches:(NSSet<NSNumber *> *)allDeletedPatches
       tempCombinedVecValues:(DIdentifierMutableDictionary<DEValue *> *)combinedVecValues
                   outValues:(DIdentifierMutableDictionary<DEValue *> *)outValues
{
  // deletedConnection used to go from an instance input to inside the component. Once the component has been de-componentized we need to see which patch this static
  // value should be set on.
  // This method is called on the deleted instance patch, so we can look at the connections and subpatches from before the de-componentization

  if ([allDeletedPatches containsObject:@(deletedInputConnection.toPatch)]) {
    // This was a connection from an input to a now-deleted patch. We can't set the static value on this deleted patch,
    // so we follow the connections forward to try and find the first undeleted patch.
    DEPatchInstance *deletedPatch = [graph findPatchWithIdentifier:deletedInputConnection.toPatch];
    DEValue *valueToCopyForward = nil;

    if (deletedPatch.isGroupInput || deletedPatch.isLayerBindingOrCombiner) {
      valueToCopyForward = staticValue;
    } else if (deletedPatch.isHiddenVecBindingPatch) {
      // When we encounter a hiddenVecBindingPatch we need to take all static values going into the
      // now-deleted patch and combine them into one vec DEValue. We store those in combinedVecValues
      // so that if there are multiple components they all get combined into the same DEValue
      NSUInteger vecComponent = [deletedPatch.inputs
        indexOfObjectPassingTest:^BOOL(DEPortModel *_Nonnull vecInputPort, NSUInteger idx, BOOL *_Nonnull stop) {
          return vecInputPort.identifier == deletedInputConnection.toPort;
        }];
      DEPortModel *vecOutput = deletedPatch.outputs.firstObject;
      if (vecComponent != NSNotFound && vecOutput) {
        DEValue *vecValue = combinedVecValues[vecOutput.identifier] ?: vecOutput.defaultValue;

        vecValue = [vecValue valueBySettingComponent:vecComponent toValue:staticValue];
        combinedVecValues[vecOutput.identifier] = vecValue;

        valueToCopyForward = vecValue;
      }
    } // We can't handle other types of patches, but those are rare because we only intentionally delete group inputs/outputs, layer bindings, and hiddenVecBindings when ungrouping

    if (valueToCopyForward) {
      for (DEConnectionModel *nextDeletedConnection in
           [graph findConnectionsFromOutputPort:deletedPatch.firstOutputPortID]) {
        [self _copyStaticValue:valueToCopyForward
          fromDeletedInputConnection:nextDeletedConnection
                   entireCopiedGraph:graph
                   allDeletedPatches:allDeletedPatches
               tempCombinedVecValues:combinedVecValues
                           outValues:outValues];
      }
    }
  } else {
    // This patch wasn't deleted! We take the static value and set it on the port
    outValues[deletedInputConnection.toPort] = staticValue;
  }
}

// Static method to avoid calling self and throwing away mutations inside update.
static DEPatchContainer *containerReplacement(DEPatchContainer *p,
                                              DPrototypeReplacementDictionary *prototypeReplacements,
                                              DComponentReferenceReplacementDictionary *componentReferenceReplacements)
{
  // Handle prototype replacements
  if (prototypeReplacements.count) {
    if (auto *const newPrototype = prototypeReplacements[p.prototype]) {
      p = [p modelByChangingPrototype:newPrototype];
    }

    for (DEPatchInstance *const instance in p.patchGraph.patches) {
      DEPatchInstance *updated = instance;

      if (auto *const newPrototype = prototypeReplacements[updated.prototype]) {
        updated = [updated modelByChangingPrototype:newPrototype];
      }

      // If this instance was unlinked from a prototype in the mapping, replace that too
      if (auto *const newPrototype = prototypeReplacements[updated.editorData.unlinkedPrototype]) {
        DEPatchEditorData *const ed = [updated.editorData withUnlinkedPrototype:newPrototype];
        updated = [updated modelByApplyingEditorData:ed];
      }

      if (instance != updated) {
        p = [p modelByReplacingPatch:instance withPatch:updated];
      }
    }
  }

  // Handle component reference replacements
  if (componentReferenceReplacements.count) {
    // TODO: I think I want to ignore legacy prototype, but confirm later.
    if (auto *const newComponentReference =
          componentReferenceReplacements[[p.componentReference withLegacyPrototype:nil]]) {
      p = [p modelWithComponentReference:newComponentReference];
    }

    for (DEPatchInstance *const instance in p.patchGraph.patches) {
      DEPatchInstance *updated = instance;

      if (auto *const newComponentReference =
            componentReferenceReplacements[[updated.componentReference withLegacyPrototype:nil]]) {
        updated = [updated modelWithComponentReference:newComponentReference];
      }

      // If this instance was unlinked from a component reference in the mapping, replace that too
      __block BOOL anyUnlinkedComponentReferenceReplaced = NO;
      auto *const unlinkedComponentReferences = [updated.editorData.unlinkedComponentReferences
        map:^id _Nullable(DComponentReference *_Nonnull unlinkedComponentReference) {
          if (auto *const newComponentReference =
                componentReferenceReplacements[[unlinkedComponentReference withLegacyPrototype:nil]]) {
            anyUnlinkedComponentReferenceReplaced = YES;
            return newComponentReference;
          }
          return unlinkedComponentReference;
        }];
      if (anyUnlinkedComponentReferenceReplaced) {
        DEPatchEditorData *const ed =
          [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:updated.editorData]
            withUnlinkedComponentReferences:unlinkedComponentReferences] build];
        updated = [updated modelByApplyingEditorData:ed];
      }

      if (instance != updated) {
        p = [p modelByReplacingPatch:instance withPatch:updated];
      }
    }
  }

  return p;
}

- (instancetype)containerByReplacingPrototypes:(DPrototypeReplacementDictionary *)prototypeReplacements
                           componentReferences:
                             (DComponentReferenceReplacementDictionary *)componentReferenceReplacements
{
  return containerReplacement(self, prototypeReplacements, componentReferenceReplacements);
}

- (instancetype)modelByUpdatingLayerHierarchy:(DELayerHierarchy *)layerHierarchy
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByUpdatingLayerHierarchyRoot:(DELayer *)layerHierarchyRoot
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:layerHierarchyRoot ? [DELayerHierarchy newWithRoot:layerHierarchyRoot] : nil
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByApplyingEditorData:(nullable DEPatchEditorData *)editorData
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByAddingConnection:(DEConnectionModel *)connection
{
  NSArray<DEConnectionModel *> *connectionsRemovingIncompatible =
    [self.patchGraph.connections objectsPassingTest:^BOOL(DEConnectionModel *c, NSUInteger idx, BOOL *stop) {
      return c.toPort != connection.toPort;
    }];
  NSArray<DEConnectionModel *> *withNewConnection = [connectionsRemovingIncompatible arrayByAddingObject:connection];

  DEReportMustFixIfNot(connection.toPatch != DEIdentifierInvalid && connection.toPort != DEIdentifierInvalid &&
                         connection.fromPatch != DEIdentifierInvalid && connection.fromPort != DEIdentifierInvalid,
                       @"Connection is invalid. Can't add it.");
  DEReportMustFixIfNot(connection.toPatch != connection.fromPatch, @"Shouldn't connect a patch to itself!");

  return [self modelWithConnections:withNewConnection];
}

- (instancetype)modelByDeletingConnection:(DEConnectionModel *)connection
{
  NSArray<DEConnectionModel *> *withoutConnection =
    [self.patchGraph.connections objectsPassingTest:^BOOL(DEConnectionModel *c, NSUInteger idx, BOOL *stop) {
      return c.toPort != connection.toPort;
    }];

  return [self modelWithConnections:withoutConnection];
}

- (instancetype)modelWithPatchGraph:(DEPatchGraph *)patchGraph
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithConnections:(NSArray<DEConnectionModel *> *)connections
{
  return [self modelWithPatchGraph:[self.patchGraph modelWithConnections:connections]];
}

- (instancetype)modelByChangingName:(NSString *)name
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByChangingPrototype:(NSString *)prototype
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByAddingPortTags
{
  NSMutableSet<NSNumber *> *usedTags = [NSMutableSet set];
  for (DEPortModel *existing in [self.inputs arrayByAddingObjectsFromArray:self.outputs]) {
    if (existing.tag != DEIdentifierInvalid) {
      [usedTags addObject:@(existing.tag)];
    }
  }

  // Helper for creating a tag that isn't already in use
  NSInteger (^createTag)() = ^NSInteger() {
    DEIdentifier tryTag;
    do {
      tryTag = DEIdentifierCreate();
    } while ([usedTags containsObject:@(tryTag)]);

    [usedTags addObject:@(tryTag)];
    return tryTag;
  };

  NSArray *inputs = [self.inputs mapObjects:^id(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return port.tag != DEIdentifierInvalid ? port : [port modelWithTag:createTag()];
  }];

  NSArray *outputs = [self.outputs mapObjects:^id(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return port.tag != DEIdentifierInvalid ? port : [port modelWithTag:createTag()];
  }];

  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:inputs
                                   outputs:outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByUpdatingPort:(DEPortModel *)updatePort
{
  if (updatePort.identifier == DEIdentifierInvalid) {
    DEReportMustFix(@"Can't update an invalid port");
    return self;
  }

  NSArray *inputs = [self.inputs mapObjects:^id(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return (updatePort.identifier == port.identifier) ? updatePort : port;
  }];

  NSArray *outputs = [self.outputs mapObjects:^id(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return (updatePort.identifier == port.identifier) ? updatePort : port;
  }];

  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:inputs
                                   outputs:outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithPosition:(CGPoint)point
{
  return [self modelByApplyingEditorData:[self.editorData withPosition:point]];
}

- (instancetype)modelWithInputs:(NSArray<DEPortModel *> *)inputs
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithOutputs:(NSArray<DEPortModel *> *)outputs
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByMergingGraph:(DEPatchGraph *)patchGraph
                     layerHierarchy:(nullable DELayerHierarchy *)layerHierarchy
                withSelectedPatches:(NSArray<NSNumber *> *)selectedPatches
                  andMutationSource:(DEMutationSource)mutationSource
             insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                         mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  DEPatchGraph *updatedPatchGraph = [self.patchGraph modelByMergingPatchGraph:patchGraph];

  // Prevent insertion inside a sublayer container.
  NSSet<NSNumber *> *selectedPatchIDSet =
    [NSSet setWithArray:[selectedPatches filter:^BOOL(NSNumber *patchID) {
             DEPatchInstance *patch = [self findPatchWithIdentifier:patchID.deIdentifierValue];
             DECReportMustFixIfNil(patch, @"Cannot find patch to determine if it is a layer patch.");
             return patch.isLayer;
           }]];
  if ([self isReferenceLayerInsideASublayerContainer:selectedPatchIDSet]) {
    // Nothing changes.
    return self;
  }

  DELayer *updatedLayerHierarchy = [self.layerHierarchy.root modelByInsertingLayerHierarchy:layerHierarchy.root
                                                                       withSelectedPatchIDs:selectedPatches
                                                                          allPatchInstances:updatedPatchGraph.patches
                                                                             mutationSource:mutationSource
                                                                     insertInsideIfPossible:insertInsideIfPossible
                                                                                 mainLookup:mainLookup];

  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:updatedPatchGraph
                            layerHierarchy:[DELayerHierarchy newWithRoot:updatedLayerHierarchy]
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithComponentReference:(DComponentReference *)componentReference
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:self.replaceableBuiltins
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithComponentReferenceVersionBumped
{
  if (DESafeCastToClass(self, DEComponent) == nil) {
    DEReportMustFix(@"Do not call this on anything other than a DEComponent.");
    return self;
  }
  return [self
    modelWithComponentReference:[self.componentReference withVersionUUID:[DComponentReferenceVersionUUID generate]]];
}

@end

@implementation DEPatchInstance (Mutations)

- (NSArray<DEPortModel *> *)_newPortCount:(NSInteger)newPortCount
                                 oldPorts:(NSArray<DEPortModel *> *)oldPorts
                                modelPort:(nullable DEPortModel *)modelPort
                          staticPortCount:(NSUInteger)staticPortCount
                           nameWithFormat:(nonnull NSString *)nameWithFormat
{
  NSUInteger oldPortCount = oldPorts.count;
  if (modelPort == nil) {
    modelPort = oldPorts.lastObject;
  }

  DETypeInfo *typeInfo = modelPort.typeInfo;
  DEValue *defaultValue = modelPort.defaultValue ?: [DEValue defaultValueWithType:typeInfo.type hint:typeInfo.subtype];

  NSMutableArray *newPorts = [NSMutableArray array];
  for (NSUInteger i = 0; i < staticPortCount + newPortCount; i++) {
    DEPortModel *portModel;
    if (i < oldPortCount) {
      // Reuse existing port if it's in range.
      portModel = oldPorts[i];

      // Update name of existing port in case our naming has changed.
      if (i >= staticPortCount && nameWithFormat) {
        portModel = [portModel modelWithName:[NSString stringWithFormat:nameWithFormat, i]];
      }
    } else {
      // Create a new port with the parameters we've inferred
      portModel = [[DEPortModel alloc] initWithName:nameWithFormat ? [NSString stringWithFormat:nameWithFormat, i] : @""
                                         identifier:DEIdentifierCreate()
                                                tag:modelPort.tag
                                           typeInfo:typeInfo
                                       defaultValue:defaultValue
                                         editorData:[DEPortEditorData defaultEditorData]
                                       loopBehavior:modelPort.loopBehavior
                                      virtualPortID:modelPort.virtualPortID];
    }

    [newPorts addObject:portModel];
  }

  return [newPorts copy];
}

- (instancetype)modelByChangingName:(NSString *)name
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByChangingPrototype:(NSString *)prototype
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:nil
                            layerHierarchy:nil
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByUpdatingPort:(DEPortModel *)updatePort
{
  if (updatePort.identifier == DEIdentifierInvalid) {
    DEReportMustFix(@"Can't update an invalid port");
    return self;
  }

  NSArray *inputs = [self.inputs mapObjects:^id(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return (updatePort.identifier == port.identifier) ? updatePort : port;
  }];

  NSArray *outputs = [self.outputs mapObjects:^id(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return (updatePort.identifier == port.identifier) ? updatePort : port;
  }];

  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:inputs
                                   outputs:outputs
                                patchGraph:nil
                            layerHierarchy:nil
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByApplyingEditorData:(nullable DEPatchEditorData *)editorData
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithPosition:(CGPoint)point
{
  return [self modelByApplyingEditorData:[self.editorData withPosition:point]];
}

- (instancetype)modelByChangingInputPortCountTo:(NSUInteger)numberOfInputs
{
  BOOL namePortsWithIndex = NO;

  if ([self.prototype isEqualToString:DEPatchPrototypeOptionSwitch]) {
    namePortsWithIndex = YES;
  }

  NSArray *newInputs = [self _newPortCount:numberOfInputs
                                  oldPorts:self.inputs
                                 modelPort:self.modelVariantPort
                           staticPortCount:self.inputs.count - self.inputCountVariant
                            nameWithFormat:namePortsWithIndex ? @"Set to %lu" : @""];
  return [self modelWithInputs:newInputs];
}

- (instancetype)modelWithInputs:(NSArray<DEPortModel *> *)inputs
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:inputs
                                   outputs:self.outputs
                                patchGraph:nil
                            layerHierarchy:nil
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelWithOutputs:(NSArray<DEPortModel *> *)outputs
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:self.componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:outputs
                                patchGraph:self.patchGraph
                            layerHierarchy:self.layerHierarchy
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (instancetype)modelByChangingOutputPortCountTo:(NSUInteger)numberOfOutputs
{
  NSArray *newOutputs = [self _newPortCount:numberOfOutputs
                                   oldPorts:self.outputs
                                  modelPort:self.modelVariantPort
                            staticPortCount:self.outputs.count - self.outputCountVariant
                             nameWithFormat:@""];
  return [self modelWithOutputs:newOutputs];
}

- (instancetype)modelByTransformingPorts:(id (^)(DEPortModel *pm, BOOL isInput))transform
{
  DEPatchInstance *update = self;

  // Inputs
  update = [update modelWithInputs:[update.inputs map:^id(DEPortModel *pm) {
                     return transform(pm, YES);
                   }]];
  // Outputs
  update = [update modelWithOutputs:[update.outputs map:^id(DEPortModel *pm) {
                     return transform(pm, NO);
                   }]];

  return update;
}

- (instancetype)modelWithComponentReference:(DComponentReference *)componentReference
{
  return [[self class] modelWithIdentifier:self.identifier
                                   builtin:self.builtin
                                 prototype:self.prototype
                        componentReference:componentReference
                                      type:self.type
                                      name:self.name
                                    inputs:self.inputs
                                   outputs:self.outputs
                                patchGraph:nil
                            layerHierarchy:nil
                                editorData:self.editorData
                       replaceableBuiltins:nil
                          isPatchEphemeral:self.isPatchEphemeral];
}

- (BOOL)isLayerOrRelatedPatch
{
  return self.type == DEPatchTypeLayer || self.editorData.hidden || [self isLayerBindingOrCombiner];
}

- (NSUInteger)_variablePortCount:(NSArray *)ports
{
  NSUInteger count = 0;
  for (DEPortModel *p in ports) {
    if (p.tag == 0) {
      count++;
    }
  }
  return count;
}

- (NSUInteger)variableOutputPortCount
{
  return [self _variablePortCount:self.outputs];
}

- (NSUInteger)variableInputPortCount
{
  return [self _variablePortCount:self.inputs];
}

@end

NS_ASSUME_NONNULL_END
