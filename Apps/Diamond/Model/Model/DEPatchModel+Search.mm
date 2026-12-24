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

#import "DEPatchModel+Search.h"

#import <unordered_set>

#import <DEReportObjC/DEReportObjC.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPorts.h>
#import <Model/DEConnectionModel.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DEPortModel+Classifications.h>
#import <Model/DEPortModelArraySearch.h>
#import <Model/DEPortValueReader.h>
#import <Model/DETypeInfo.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue.h>
#import <Model/DEValueType.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <folly/container/F14Set.h>

#import "DECommonPatches.h"
#import "DEPatchContainer+Traversal.h"
#import "DEPatchGraph.h"
#import "DEPatchModel+Classifications.h"
#import "DEPatchPrototypeNameLookup.h"
#import "DEWirelessBroadcastState.h"

@implementation DEPatchInstance (Search)

- (NSDictionary<NSNumber *, DEPortModel *> *)findPortsWithTags:(NSSet<NSNumber *> *)tags
                                                    portSource:(DEPatchModelConnectionType)portSource
{
  NSMutableDictionary<NSNumber *, DEPortModel *> *maps = [NSMutableDictionary dictionary];
  if (portSource == DEPatchModelConnectionTypeBoth || portSource == DEPatchModelConnectionTypeInbound) {
    for (DEPortModel *input in self.inputs) {
      if ([tags containsObject:@(input.tag)]) {
        maps[@(input.tag)] = input;
      }
    }
  }

  if (portSource == DEPatchModelConnectionTypeBoth || portSource == DEPatchModelConnectionTypeOutbound) {
    for (DEPortModel *output in self.outputs) {
      if ([tags containsObject:@(output.tag)]) {
        maps[@(output.tag)] = output;
      }
    }
  }

  return maps;
}

// Non-recursively find a port
- (nullable DEPortModel *)findInputPort:(DEIdentifier)port
{
  return [DEPortModelArraySearch findPortByIdentifier:port inPorts:self.inputs];
}

- (nullable DEPortModel *)findOutputPort:(DEIdentifier)port
{
  return [DEPortModelArraySearch findPortByIdentifier:port inPorts:self.outputs];
}

- (nullable DEPortModel *)findInputPortWithName:(NSString *)name
{
  return [DEPortModelArraySearch findPortByName:name inPorts:self.inputs];
}

- (nullable DEPortModel *)findInputPortWithName:(NSString *)name category:(NSString *)category
{
  return [DEPortModelArraySearch findPortByName:name category:category inPorts:self.inputs];
}

- (nullable DEPortModel *)findOutputPortwithName:(NSString *)name
{
  return [DEPortModelArraySearch findPortByName:name inPorts:self.outputs];
}

- (nullable DEPortModel *)findInputPortWithTag:(DEIdentifier)tag
{
  return [DEPortModelArraySearch findPortByTag:tag inPorts:self.inputs];
}

- (nullable DEPortModel *)findOutputPortWithTag:(DEIdentifier)tag
{
  return [DEPortModelArraySearch findPortByTag:tag inPorts:self.outputs];
}

- (nullable DEPortModel *)findEnabledPort
{
  return [DEPortModelArraySearch findEnabledPortInPorts:self.inputs forPatchType:self.type];
}

- (nullable DEPortModel *)firstVisibleInputPort
{
  return [DEPortModelArraySearch firstVisiblePort:self.inputs];
}

- (nullable DEPortModel *)firstVisibleOutputPort
{
  return [DEPortModelArraySearch firstVisiblePort:self.outputs];
}

- (DEPortModel *)firstInputPortOfTypeLayer
{
  return [DEPortModelArraySearch firstLayerTypePort:self.inputs];
}

- (DEPortModel *)firstInputPortWithTypeInfo:(DETypeInfo *)typeInfo
{
  return [DEPortModelArraySearch firstPortWithTypeInfo:typeInfo inPorts:self.inputs];
}

- (NSArray<DEPortModel *> *)allInputPortsOfTypeLayer
{
  return [DEPortModelArraySearch findPortsOfLayerType:self.inputs];
}

- (nullable DEPortModel *)valuePortForBindingPatchOrCombiner
{
  return [DEPortModelArraySearch valueInputPortForBindingPatchOrCombinerInPorts:self.inputs prototype:self.prototype];
}

- (nullable DEPortModel *)startValuePortForBindingPatchOrCombiner
{
  return [DEPortModelArraySearch startValueInputPortForBindingPatchOrCombiner:self.inputs prototype:self.prototype];
}

- (DEIdentifier)firstInputPortID
{
  return [DEPortModelArraySearch firstPortID:self.inputs];
}

- (DEIdentifier)firstOutputPortID
{
  return [DEPortModelArraySearch firstPortID:self.outputs];
}

- (DEPortModel *)bestInputPortForConnectionWithTypeInfo:(DETypeInfo *)typeInfo
{
  return [DEPortModelArraySearch bestPortForConnectionWithTypeInfo:typeInfo ports:self.inputs];
}

- (DEPortModel *)bestOutputPortForConnectionWithTypeInfo:(DETypeInfo *)typeInfo
{
  return [DEPortModelArraySearch bestPortForConnectionWithTypeInfo:typeInfo ports:self.outputs];
}

- (DEPortModel *)bestInputPortToPassthroughToOutputPort:(DEPortModel *)outputPort
{
  return [DEPortModelArraySearch bestPortToPassthroughToOtherPort:outputPort ports:self.inputs];
}

- (DEPortModel *)bestOutputPortToPassthroughToInputPort:(DEPortModel *)inputPort
{
  return [DEPortModelArraySearch bestPortToPassthroughToOtherPort:inputPort ports:self.outputs];
}

- (DEIdentifier)inputPortIDForTag:(DEIdentifier)tag
{
  return [self findInputPortWithTag:tag].identifier;
}

- (DEIdentifier)outputPortIDForTag:(DEIdentifier)tag
{
  return [self findOutputPortWithTag:tag].identifier;
}

@end

@implementation DEPatchContainer (Search)

// Non-recursively find a port
- (nullable DEPortModel *)findInputPort:(DEIdentifier)port
{
  return [DEPortModelArraySearch findPortByIdentifier:port inPorts:self.inputs];
}

- (nullable DEPortModel *)findOutputPort:(DEIdentifier)port
{
  return [DEPortModelArraySearch findPortByIdentifier:port inPorts:self.outputs];
}

- (nullable DEPortModel *)findInputPortWithName:(NSString *)name
{
  return [DEPortModelArraySearch findPortByName:name inPorts:self.inputs];
}

- (nullable DEPortModel *)findInputPortWithName:(NSString *)name category:(NSString *)category
{
  return [DEPortModelArraySearch findPortByName:name category:category inPorts:self.inputs];
}

- (nullable DEPortModel *)findOutputPortwithName:(NSString *)name
{
  return [DEPortModelArraySearch findPortByName:name inPorts:self.outputs];
}

- (nullable DEPortModel *)findInputPortWithTag:(DEIdentifier)tag
{
  return [DEPortModelArraySearch findPortByTag:tag inPorts:self.inputs];
}

- (nullable DEPortModel *)findOutputPortWithTag:(DEIdentifier)tag
{
  return [DEPortModelArraySearch findPortByTag:tag inPorts:self.outputs];
}

- (nullable DEPortModel *)findEnabledPort
{
  return [DEPortModelArraySearch findEnabledPortInPorts:self.inputs forPatchType:self.type];
}

- (nullable DEPortModel *)firstVisibleInputPort
{
  return [DEPortModelArraySearch firstVisiblePort:self.inputs];
}

- (nullable DEPortModel *)firstVisibleOutputPort
{
  return [DEPortModelArraySearch firstVisiblePort:self.outputs];
}

- (DEIdentifier)firstInputPortID
{
  return [DEPortModelArraySearch firstPortID:self.inputs];
}

- (DEIdentifier)firstOutputPortID
{
  return [DEPortModelArraySearch firstPortID:self.outputs];
}

- (DEPortModel *)firstInputPortWithTypeInfo:(DETypeInfo *)typeInfo
{
  return [DEPortModelArraySearch firstPortWithTypeInfo:typeInfo inPorts:self.inputs];
}

- (DEPortModel *)firstInputPortOfTypeLayer
{
  return [DEPortModelArraySearch firstLayerTypePort:self.inputs];
}

- (nullable DEPortModel *)valuePortForBindingPatchOrCombiner
{
  return [DEPortModelArraySearch valueInputPortForBindingPatchOrCombinerInPorts:self.inputs prototype:self.prototype];
}

- (nullable DEPortModel *)startValuePortForBindingPatchOrCombiner
{
  return [DEPortModelArraySearch startValueInputPortForBindingPatchOrCombiner:self.inputs prototype:self.prototype];
}

- (BOOL)isInputPortBound:(DEIdentifier)portId
{
  // The port of a DESCENDANT patch is bounded when there is connection for the input port in the ANCESTOR patch
  DEConnectionModel *connection = [self findConnectionToInputPort:portId];
  return (connection != nil);
}

- (nullable DEConnectionModel *)findConnectionToInputPort:(DEIdentifier)portIdentifier
{
  return [self.patchGraph findConnectionToInputPort:portIdentifier];
}

- (NSArray<DEConnectionModel *> *)findConnectionsFromOutputPort:(DEIdentifier)portIdentifier
{
  return [self.patchGraph findConnectionsFromOutputPort:portIdentifier];
}

- (DEConnectionModel *)inboundConnectionToSubpatchPort:(DEIdentifier)subpatchPort
{
  for (DEConnectionModel *connection in self.patchGraph.connections) {
    if (connection.toPort == subpatchPort && connection.fromPatch == self.identifier) {
      return connection;
    } else if (connection.toPort == subpatchPort) {
      // If there is another connection going to this port, we know we can't meet the condition here
      return nil;
    }
  }
  return nil;
}

- (nullable DEConnectionModel *)outboundConnectionFromSubpatchPort:(DEIdentifier)subpatchPort
{
  for (DEConnectionModel *connection in self.patchGraph.connections) {
    if (connection.fromPort == subpatchPort && connection.toPatch == self.identifier) {
      return connection;
    } else if (connection.fromPort == subpatchPort) {
      // If there is another connection going from this port, we know by convention that we can't meet the condition here since the outbound ports on these splitters are hidden
      return nil;
    }
  }
  return nil;
}

- (BOOL)childIsGroupInput:(DEPatchInstance *)child
{
  if ([child.prototype isEqualToString:DEPatchPrototypeGroupInput]) {
    return YES;
  } else if ([child.prototype isEqualToString:DEPatchPrototypeSplitter]) {
    DEConnectionModel *connection = [self inboundConnectionToSubpatchPort:child.firstInputPortID];
    if (connection) {
      return YES;
    }
  }
  return NO;
}

- (BOOL)childIsGroupOutput:(DEPatchInstance *)child
{
  if ([child.prototype isEqualToString:DEPatchPrototypeGroupOutput]) {
    return YES;
  } else if ([child.prototype isEqualToString:DEPatchPrototypeSplitter]) {
    DEConnectionModel *connection = [self outboundConnectionFromSubpatchPort:child.firstOutputPortID];
    if (connection) {
      return YES;
    }
  }
  return NO;
}

- (nullable __kindof DEPatchInstance *)findPatchWithIdentifier:(DEIdentifier)patch
{
  return [self.patchGraph findPatchWithIdentifier:patch];
}

- (nullable DEPatchInstance *)findFirstInstancePassingTest:(BOOL (^)(DEPatchInstance *instance))filter
{
  return [self.patchGraph.patches de_firstObjectPassingTest:^BOOL(DEPatchInstance *m, NSUInteger idx, BOOL *stop) {
    return filter(m);
  }];
}

- (nullable DEPatchInstance *)findSublayerContainer
{
  return [self.patchGraph.patches de_firstObjectPassingTest:^BOOL(DEPatchInstance *obj, NSUInteger idx, BOOL *stop) {
    return [obj isSublayerContainer];
  }];
}

- (nullable DEPatchInstance *)findVirtualSublayer
{
  return [self.patchGraph.patches de_firstObjectPassingTest:^BOOL(DEPatchInstance *obj, NSUInteger idx, BOOL *stop) {
    return [obj isVirtualLayer];
  }];
}

- (void)findPortIdentifier:(DEIdentifier)portIdentifier
                 withBlock:(void (^)(DEPortModel *port, DEPatchInstance *parent, BOOL isInput, NSUInteger idx))block
{
  [self.patchGraph findPortWithIdentifier:portIdentifier withFoundBlock:block];
}

- (void)findPortIdentifiers:(NSArray<NSNumber *> *)portIdentifiers
                  withBlock:(void (^)(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx))block
{
  [self.patchGraph findPortsWithIdentifiers:portIdentifiers withFoundBlock:block];
}

- (DEPatchInstance *)findPatchForPortIdentifier:(DEIdentifier)portIdentifier
{
  __block DEPatchInstance *sourcePortPatch;
  [self findPortIdentifier:portIdentifier
                 withBlock:^(DEPortModel *foundPort, DEPatchInstance *foundPatch, BOOL isInput, NSUInteger idx) {
                   sourcePortPatch = foundPatch;
                 }];
  return sourcePortPatch;
}

- (nullable DEPatchInstance *)publishedPortPatchForPortModel:(DEPortModel *)model
{
  for (DEPatchInstance *subpatch in self.patchGraph.patches) {
    if ([subpatch.prototype isEqualToString:DEPatchPrototypeGroupInput]) {
      DEConnectionModel *inConnection = [self findConnectionToInputPort:subpatch.firstInputPortID];
      DEReportMustFixIfNil(inConnection, @"Connection missing from %@", subpatch);
      if (inConnection.fromPort == model.identifier) {
        return subpatch;
      }
    } else if ([subpatch.prototype isEqualToString:DEPatchPrototypeGroupOutput]) {
      NSArray<DEConnectionModel *> *outConnections = [self findConnectionsFromOutputPort:subpatch.firstOutputPortID];
      for (DEConnectionModel *outConnection in outConnections) {
        if (outConnection.toPort == model.identifier) {
          return subpatch;
        }
      }
    }
  }
  return nil;
}

- (BOOL)globalBroadcasterHasOutgoingConnectionInContainer:(DEPatchInstance *)broadcaster
{
  DEPortModel *broadcasterPort = [DEWirelessBroadcastState broadcasterPort:broadcaster];
  NSArray<DEConnectionModel *> *connections = [self findConnectionsFromOutputPort:broadcasterPort.identifier];
  for (DEConnectionModel *connection in connections) {
    DEPatchInstance *toPatch = [self findPatchWithIdentifier:connection.toPatch];
    // Find the input port
    __block DEPortModel *toPort = nil;
    if ([toPatch isComponent]) {
      // Find the port on this component
      [self.patchGraph
        findPortWithIdentifier:connection.toPort
                withFoundBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                  toPort = port;
                }];
      if (!toPort) {
        // The connection from the broadcaster does not connect to an input port, so continue to the next connection
        continue;
      }
    }
    // Confirm that the connection is either to a global receiver or global proxy port
    if ([toPatch isGlobalWirelessReceiver] || toPort.editorData.globalVariableProxy) {
      return YES;
    }
  }
  return NO;
}

- (void)enumerateLayerPorts:(void (^NS_NOESCAPE)(const DEIdentifier layerID, DEPortModel *port))enumerateBlock
               fromInstance:(DEPatchInstance *)instance
   withStaticValueReference:(DIdentifierDictionary<DEValue *> *)portValues
{
  for (DEPortModel *port in instance.inputs) {
    // We're only interested in ports that are LayerID type.
    if (!port.isLayerID) {
      continue;
    }

    // If there's a connection to the port we're also not interested.
    if ([self.patchGraph findConnectionToInputPort:port.identifier]) {
      continue;
    }

    if (auto val = portValues[port.identifier]) {
      const auto layerID = val.identifierValue;
      if (layerID != DEIdentifierInvalid) {
        enumerateBlock(layerID, port);
      }
    }
  }
}

- (nullable DEPortModel *)parentPortRepresentedByPublishedPortPatch:(DEPatchInstance *)patchInstance
{
  if ([patchInstance.prototype isEqualToString:DEPatchPrototypeGroupInput] ||
      [patchInstance.prototype isEqualToString:DEPatchPrototypeGroupOutput]) {
    // Connection from
    DEConnectionModel *inConnection = [self findConnectionToInputPort:patchInstance.firstInputPortID];
    DEReportMustFixIfNil(inConnection, @"Connection missing from %@", patchInstance);
    NSArray<DEConnectionModel *> *outConnections = [self findConnectionsFromOutputPort:patchInstance.firstOutputPortID];

    // There is an input connection from a parent input to the splitter input
    if (inConnection.fromPatch == self.identifier) {
      return [self findInputPort:inConnection.fromPort];
    }

    // There is one output connection and it's to the parent
    if (outConnections.count == 1) {
      DEConnectionModel *outConnection = outConnections[0];
      if (outConnection.toPatch == self.identifier) {
        return [self findOutputPort:outConnection.toPort];
      }
    }
  }

  return nil;
}

- (BOOL)instance:(DEPatchInstance *)instance
  hasStaticValueReference:(DIdentifierDictionary<DEValue *> *)portValues
    toAnyLayerInSelection:(NSSet<NSNumber *> *)selection
{
  __block BOOL referencesALayer = NO;
  [self
         enumerateLayerPorts:^(DEIdentifier layerID, DEPortModel *_Nonnull port) {
           if ([selection containsObject:@(layerID)]) {
             referencesALayer = YES;
           }
         }
                fromInstance:instance
    withStaticValueReference:portValues];

  return referencesALayer;
}

- (NSArray<DEPatchInstance *> *)findLayersWithLocalComponentPrefixAndQuery:(NSString *)query
{
  NSString *lowercaseSearchQuery = query.lowercaseString;

  return [self.patchGraph.patches filter:^BOOL(DEPatchInstance *p) {
    // Don't include patches in the layer search
    if (p.type == DEPatchTypeNormal) {
      return NO;
    }

    if ([query isEqualToString:@""]) {
      return [p.prototype containsString:DEPatchPrototypeLocalComponentPrefix];
    } else {
      return ([p.prototype containsString:DEPatchPrototypeLocalComponentPrefix] &&
              [p.name.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound);
    }
  }];
}

- (NSArray<DEPatchInstance *> *)findLayersMatchingPrototypes:(NSArray<NSString *> *)prototypes
                                                    andQuery:(NSString *)query
{
  NSString *lowercaseSearchQuery = query.lowercaseString;

  return [self.patchGraph.patches filter:^BOOL(DEPatchInstance *p) {
    // Don't include patches in the layer search
    if (p.type == DEPatchTypeNormal) {
      return NO;
    }
    if ([query isEqualToString:@""]) {
      return [prototypes containsObject:p.prototype];
    } else {
      return ([prototypes containsObject:p.prototype] &&
              [p.name.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound);
    }
  }];
}

- (NSArray<DEPatchInstance *> *)findLayersMatchingPrototype:(NSString *)prototype andQuery:(NSString *)query
{
  return [self findLayersMatchingPrototypes:@[ prototype ] andQuery:query];
}

- (NSArray<DEPatchInstance *> *)findLayersMatchingSearchQuery:(NSString *)searchQuery
{
  NSString *lowercaseSearchQuery = searchQuery.lowercaseString;

  return [self.patchGraph.patches filter:^BOOL(DEPatchInstance *p) {
    // Don't include patches in the layer search
    if (p.type == DEPatchTypeNormal) {
      return NO;
    }
    return ([p.name.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound);
  }];
}

- (NSArray<DEPatchInstance *> *)findSubpatchesMatchingSearchQuery:(NSString *)searchQuery
                                              prototypeNameLookup:(DEPatchPrototypeNameLookup *)nameLookup
                                           wirelessBroadcastState:(DEWirelessBroadcastState *)wirelessBroadcastState
{
  NSString *lowercaseSearchQuery = searchQuery.lowercaseString;

  return [self.patchGraph.patches filter:^BOOL(DEPatchInstance *p) {
    // Don't include layers in the patch search
    if (p.type == DEPatchTypeLayer) {
      return NO;
    }

    // Search the patch name and also the prototypes default name
    NSString *patchNameLookup = [nameLookup nameForPatch:p];
    BOOL isWirelessReceiver = [p.prototype isEqualToString:DEPatchPrototypeWirelessReceiver];
    DEWirelessReceiverOrigin *broadcaster = nil;
    __block NSString *broadcasterName = @"";
    if (isWirelessReceiver) {
      broadcaster = [wirelessBroadcastState broadcasterForReceiver:p.identifier];
      [broadcaster
        matchLocalBroadcaster:^(NSString *broadcasterPatchName, DEIdentifier broadcasterPatchIdentifier) {
          broadcasterName = broadcasterPatchName;
        }
        globalBroadcaster:^(NSString *broadcasterPatchName, DETypeInfo *broadcasterPatchTypeInfo, NSString *container) {
          broadcasterName = broadcasterPatchName;
        }
        exposedPort:^(NSString *portName, DETypeInfo *portTypeInfo, NSString *container) {
          broadcasterName = portName;
        }];
    }

    NSString *patchName = p.name;
    NSString *layerName = nil;
    if (p.isLayerOutput) {
      // Output bindings store the layer name at creation, but their title follows layer renames.
      patchName = [self findPatchWithIdentifier:p.editorData.layerId].name ?: patchName;
    } else if (p.isLayerBindingOrCombiner) {
      layerName = [self findPatchWithIdentifier:p.editorData.layerId].name;
    }

    return ([patchName.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound ||
            (patchNameLookup &&
             [patchNameLookup.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound) ||
            ((isWirelessReceiver && broadcaster) &&
             [broadcasterName.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound) ||
            (layerName && [layerName.lowercaseString rangeOfString:lowercaseSearchQuery].location != NSNotFound));
  }];
}

- (NSArray<DEPatchInstance *> *)findPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiers
{
  // This must return the patches in the order that they are specified in the input array
  return [self.patchGraph findPatchesWithIdentifiers:identifiers];
}

- (BOOL)canToggleEnabledInLayers:(NSArray<NSNumber *> *)layers
{
  return [[self findLayerPatchesWithIdentifiers:layers] any:^BOOL(DEPatchInstance *obj) {
    return [obj findEnabledPort] != nil;
  }];
}

- (BOOL)expectedResultForTogglingEnabledInLayers:(NSArray<NSNumber *> *)layers
                                 portValueReader:(id<DEPortValueReader>)portValueReader
{
  // Follows Sketch model for toggleing multiple layers: If any layers are disabled,
  // then enable all layers. If all layers are enabled, then disable all layers.
  NSArray<DEPatchInstance *> *layerPatches = [self findLayerPatchesWithIdentifiers:layers];

  for (DEPatchInstance *layerPatch in layerPatches) {
    DEPortModel *port = [layerPatch findEnabledPort];
    if (!port) {
      continue;
    }

    BOOL enabled = [[portValueReader readValueForPort:port ofPatch:layerPatch] boolValue];
    if (!enabled) {
      return YES;
    }
  }

  return NO;
}

- (nullable DEPatchInstance *)findLayerPatchWithIdentifier:(DEIdentifier)layerId
{
  DEPatchInstance *layerPatch = [self findPatchWithIdentifier:layerId];
  return layerPatch.isLayer ? layerPatch : nil;
}

- (NSArray<DEPatchInstance *> *)findLayerPatchesWithIdentifiers:(NSArray<NSNumber *> *)layerIds
{
  return [[self findPatchesWithIdentifiers:layerIds] filter:^BOOL(DEPatchInstance *obj) {
    return obj.isLayer;
  }];
}

- (NSArray<DEPatchInstance *> *)findAllInstancesOfPrototypeInGraph:(NSString *)prototype
{
  return [self.patchGraph.patches filter:^BOOL(DEPatchInstance *instance) {
    return [instance.prototype isEqualToString:prototype];
  }];
}

@end

@implementation DEComponent (Search)

- (DEPatchInstance *)findBoundedLayerForComponentInputPort:(DEIdentifier)inputPortID
{
  // Only supported on component layers.
  if (!self.isLayer) {
    DEReportMustFix(@"This method should not be called on a non-layer component main.");
    return nil;
  }

  // NOTE: This is looking for connections from an output port, using the input port,
  // since this is looking at the internal connections on the component which go from the
  // input port on the outside to the published input on the inside, like an output port.
  DEConnectionModel *connection = [self findConnectionsFromOutputPort:inputPortID].lastObject;
  if (connection) {
    // Get published patch
    DEPatchInstance *publishedInputPatch = [self.patchGraph findPatchWithIdentifier:connection.toPatch];
    if (publishedInputPatch.isGroupInput) {
      // Get the patch that is connected to the published patch output, which can be a layer combiner/binder
      DEConnectionModel *outputPatchConnection =
        [self findConnectionsFromOutputPort:publishedInputPatch.outputs.lastObject.identifier].firstObject;

      if (outputPatchConnection) {
        DEPatchInstance *outputPatch = [self.patchGraph findPatchWithIdentifier:outputPatchConnection.toPatch];
        if (outputPatch.isLayerBindingOrCombiner) {
          // Ensure that this is layer binding

          NSArray<DEConnectionModel *> *outputConnections =
            [self findConnectionsFromOutputPort:outputPatch.outputs.lastObject.identifier];
          if (outputConnections.count != 1) {
            return nil;
          }

          DEConnectionModel *layerConnection = outputConnections.lastObject;
          DEPatchInstance *layerPatch = [self.patchGraph findPatchWithIdentifier:layerConnection.toPatch];

          // Travel down the patch graph via the output connection, it will stop travelling a patch if there are more outputs
          // or the output has multiple connections going out to another patch
          NSMutableSet<NSNumber *> *visited = [NSMutableSet set];

          while (layerPatch && !layerPatch.isLayer && [visited containsObject:@(layerPatch.identifier)] &&
                 layerPatch.outputs.count == 1) {
            [visited addObject:@(layerPatch.identifier)];
            outputConnections = [self findConnectionsFromOutputPort:layerPatch.outputs.lastObject.identifier];
            if (outputConnections.count != 1) {
              return nil;
            }
            layerConnection = outputConnections.lastObject;
            layerPatch = [self.patchGraph findPatchWithIdentifier:layerConnection.toPatch];
          }

          if (layerPatch.isLayer) {
            return layerPatch;
          }
        }
      }
    }
  }

  return nil;
}

@end
