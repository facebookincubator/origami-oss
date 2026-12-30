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

#import "DEMCPContainerReader.h"

#import <EditorLib/DECommentMembership.h>
#import <EditorMCP/DEMCPValueEncoder.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Model/DECommonPorts.h>
#import <Model/DECompactIdentifierRegistry.h>
#import <Model/DEConnectionModel.h>
#import <Model/DELayer.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchEditorDataLibraryInfo.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchTypeVarianceResolver.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DETypeInfo.h>
#import <Model/DEValue.h>
#import <Model/DEValueType.h>
#import <Model/DEWirelessBroadcastState.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <diamond/foundation/layer_ports.h>

NS_ASSUME_NONNULL_BEGIN

NSArray<NSString *> *DEMCPPortKeys(NSArray<DEPortModel *> *ports, NSString *unnamedPrefix)
{
  NSMutableArray<NSString *> *const keys = [NSMutableArray arrayWithCapacity:ports.count];
  NSCountedSet<NSString *> *const seenNames = [NSCountedSet set];
  [ports enumerateObjectsUsingBlock:^(DEPortModel *port, NSUInteger index, BOOL *stop) {
    NSString *const name = port.name;
    if (name.length == 0) {
      [keys addObject:[NSString stringWithFormat:@"%@[%lu]", unnamedPrefix, static_cast<unsigned long>(index)]];
      return;
    }
    const NSUInteger repeats = [seenNames countForObject:name];
    [seenNames addObject:name];
    [keys
      addObject:repeats == 0 ? name : [NSString stringWithFormat:@"%@#%lu", name, static_cast<unsigned long>(repeats)]];
  }];
  return keys;
}

/// The component port editor's words. Only Loop the Component changes how instances run; every other value behaves as
/// Pass into Component (DEComponentPopoverPortDetailsViewController).

@implementation DEMCPContainerReader {
  DEPatchContainer *_container;
  NSDictionary<NSNumber *, DEValue *> *_staticPortValues;
  id<DEMCPIdentifierNames> _identifierRegistry;
  DEMCPValueEncoder *_valueEncoder;
  DECommentMembership *_Nullable _commentMembership;
  id<DEPatchTypeVarianceResolver> _Nullable _typeVarianceResolver;
  /// The vector patches that bind components of layer ports; folded into those ports instead of listed.
  NSSet<NSNumber *> *_hiddenVectorPatchIDs;
}

- (instancetype)initWithContainer:(DEPatchContainer *)container
                 staticPortValues:(NSDictionary<NSNumber *, DEValue *> *)staticPortValues
               identifierRegistry:(id<DEMCPIdentifierNames>)identifierRegistry
                     valueEncoder:(DEMCPValueEncoder *)valueEncoder
                commentMembership:(nullable DECommentMembership *)commentMembership
             typeVarianceResolver:(nullable id<DEPatchTypeVarianceResolver>)typeVarianceResolver
{
  self = [super init];
  if (self) {
    _container = container;
    _staticPortValues = staticPortValues;
    _identifierRegistry = identifierRegistry;
    _valueEncoder = valueEncoder;
    _commentMembership = commentMembership;
    _typeVarianceResolver = typeVarianceResolver;
    _hiddenVectorPatchIDs = [self _findHiddenVectorPatchIDs];
  }
  return self;
}

- (NSDictionary<NSString *, id> *)interface
{
  DEComponent *const component = DESafeCastToClass(_container, DEComponent);
  if (!component) {
    return @{};
  }
  NSMutableDictionary<NSString *, id> *const interface = [NSMutableDictionary dictionary];
  interface[@"kind"] = component.isLayer ? @"layer" : @"patch";
  NSString *const documentation = component.editorData.libraryInfo.details;
  if (documentation.length > 0) {
    interface[@"documentation"] = documentation;
  }
  interface[@"inputs"] = [self _interfaceEntriesForPorts:component.inputs
                                           unnamedPrefix:@"In"
                                        isLayerComponent:component.isLayer];
  interface[@"outputs"] = [self _interfaceEntriesForPorts:component.outputs unnamedPrefix:@"Out" isLayerComponent:NO];
  return interface;
}

- (NSArray<NSDictionary<NSString *, id> *> *)patches
{
  return [_container.patchGraph.patches map:^id _Nullable(DEPatchInstance *patch) {
    const BOOL shown =
      !patch.isLayer && !patch.isComment && ![_hiddenVectorPatchIDs containsObject:@(patch.identifier)];
    return shown ? [self _entryForPatch:patch controllingInstance:DEIdentifierInvalid] : nil;
  }];
}

- (NSArray<NSDictionary<NSString *, id> *> *)layers
{
  NSArray<DELayer *> *const topLayers = _container.layerHierarchy.topLayers ?: @[];
  return [self _entriesForLayers:topLayers controllingInstance:DEIdentifierInvalid];
}

- (NSArray<NSDictionary<NSString *, id> *> *)comments
{
  return [_container.patchGraph.patches map:^id _Nullable(DEPatchInstance *comment) {
    return comment.isComment ? [self _entryForComment:comment] : nil;
  }];
}

- (NSDictionary<NSString *, id> *)_entryForComment:(DEPatchInstance *)comment
{
  NSMutableDictionary<NSString *, id> *const entry = [NSMutableDictionary dictionary];
  entry[@"id"] = [self _compactStringForIdentifier:comment.identifier];
  entry[@"title"] = comment.name;
  if (DEPortModel *const colorPort = [comment findInputPortWithTag:DECommentPortTagColor]) {
    entry[@"color"] = [_valueEncoder JSONForValue:_staticPortValues[@(colorPort.identifier)] ?: colorPort.defaultValue
                                             port:colorPort];
  }
  entry[@"contains"] = [[_commentMembership patchesInComment:comment.identifier] map:^id(NSNumber *patch) {
    return [self _compactStringForIdentifier:patch.unsignedLongLongValue];
  }];
  return entry;
}

#pragma mark - Private

- (NSSet<NSNumber *> *)_findHiddenVectorPatchIDs
{
  NSMutableSet<NSNumber *> *const identifiers = [NSMutableSet set];
  DEPatchGraph *const graph = _container.patchGraph;
  for (DEPatchInstance *patch in graph.patches) {
    if (!patch.isLayer) {
      continue;
    }
    for (DEPortModel *port in patch.inputs) {
      DEConnectionModel *const connection = [graph findConnectionToInputPort:port.identifier];
      DEPatchInstance *const source = connection ? [graph findPatchWithIdentifier:connection.fromPatch] : nil;
      if (source.isHiddenVecBindingPatch) {
        [identifiers addObject:@(source.identifier)];
      }
    }
  }
  return identifiers;
}

/// Front to back, the reverse of the stored order. `controllingInstance` is the component instance whose children these
/// are, which drives the ports they get from its Virtual Sublayer.
- (NSArray<NSDictionary<NSString *, id> *> *)_entriesForLayers:(NSArray<DELayer *> *)layers
                                           controllingInstance:(DEIdentifier)controllingInstance
{
  return [layers reverseMap:^id _Nullable(DELayer *layer) {
    return [self _entryForLayer:layer controllingInstance:controllingInstance];
  }];
}

- (nullable NSDictionary<NSString *, id> *)_entryForLayer:(DELayer *)layer
                                      controllingInstance:(DEIdentifier)controllingInstance
{
  DEPatchInstance *const patch = [_container.patchGraph findPatchWithIdentifier:layer.identifier];
  if (!patch) {
    return nil;
  }
  NSMutableDictionary<NSString *, id> *const entry = [self _entryForPatch:patch
                                                      controllingInstance:controllingInstance];
  const DEIdentifier childrenControllingInstance =
    DESafeCastToClass(patch, DEComponentInstance) ? patch.identifier : DEIdentifierInvalid;
  NSArray<NSDictionary<NSString *, id> *> *const children = [self _entriesForLayers:layer.sublayers
                                                                controllingInstance:childrenControllingInstance];
  if (children.count > 0) {
    entry[@"children"] = children;
  }
  // Masked layers lay out in the mask's parent, so its controlling instance is theirs too.
  NSArray<NSDictionary<NSString *, id> *> *const masked = [self _entriesForLayers:layer.maskedLayers
                                                              controllingInstance:controllingInstance];
  if (masked.count > 0) {
    entry[@"masked"] = masked;
  }
  return entry;
}

- (NSMutableDictionary<NSString *, id> *)_entryForPatch:(DEPatchInstance *)patch
                                    controllingInstance:(DEIdentifier)controllingInstance
{
  NSMutableDictionary<NSString *, id> *const entry = [NSMutableDictionary dictionary];
  entry[@"id"] = [self _compactStringForIdentifier:patch.identifier];
  entry[@"name"] = [self _canvasNameOfLocalReceiver:patch] ?: patch.name;
  if (patch.isVirtualLayer) {
    // A component has at most one Virtual Sublayer, so its generated prototype carries no information.
    entry[@"prototype"] = @"virtualSublayer";
    entry[@"protocol"] = @{
      @"inputs" : [self _protocolEntriesForPorts:patch.inputs],
      @"outputs" : [self _protocolEntriesForPorts:patch.outputs]
    };
  } else {
    entry[@"prototype"] = patch.prototype;
  }
  // A receiver's type cannot be changed directly (it follows its broadcaster), but it tells same-named variables apart.
  DETypeInfo *const typeInfo = patch.isWirelessReceiver
    ? patch.outputs.firstObject.typeInfo
    : ([_typeVarianceResolver canChangeTypeOfPatch:patch] ? patch.modelVariantPort.typeInfo : nil);
  if (typeInfo) {
    entry[@"type"] = DEMCPTypeName(typeInfo);
  }
  // How many repeating ports a patch has (setPortCount), which its deviating inputs alone do not tell.
  if (patch.hasInputCountVariance) {
    entry[@"inputCount"] = @(patch.variableInputPortCount);
  } else if (patch.hasOutputCountVariance) {
    entry[@"outputCount"] = @(patch.variableOutputPortCount);
  }
  if (NSString *const published = [self _publishedPortKeyForPatch:patch]) {
    entry[@"publishes"] = published;
  }
  if (patch.isWirelessBroadcaster || patch.isWirelessReceiver) {
    entry[@"scope"] = patch.isGlobalWirelessBroadcaster || patch.isGlobalWirelessReceiver ? @"Global" : @"Local";
  }
  NSDictionary<NSString *, id> *const inputs = [self _inputsOfPatch:patch controllingInstance:controllingInstance];
  if (inputs.count > 0) {
    entry[@"inputs"] = inputs;
  }
  return entry;
}

- (NSArray<NSDictionary<NSString *, id> *> *)_interfaceEntriesForPorts:(NSArray<DEPortModel *> *)ports
                                                         unnamedPrefix:(NSString *)unnamedPrefix
                                                      isLayerComponent:(BOOL)isLayerComponent
{
  const BOOL isInput = [unnamedPrefix isEqualToString:@"In"];
  NSArray<NSString *> *const keys = DEMCPPortKeys(ports, unnamedPrefix);
  return [ports mapObjects:^id _Nullable(DEPortModel *port, NSUInteger index, BOOL *stop) {
    // Hidden inputs are implementation details, such as the proxies that carry global variables.
    if (port.editorData.hidden) {
      return nil;
    }
    DETypeInfo *const typeInfo = port.typeInfo;
    NSMutableDictionary<NSString *, id> *const entry = [NSMutableDictionary dictionary];
    entry[@"name"] = keys[index];
    entry[@"type"] = DEMCPTypeName(typeInfo) ?: @"Unknown";
    if (id const defaultValue = [_valueEncoder JSONForValue:port.defaultValue port:port]) {
      entry[@"default"] = defaultValue;
    }
    if (DEValue *const minimum = typeInfo.minimumValue) {
      entry[@"min"] = [_valueEncoder JSONForValue:minimum port:port];
    }
    if (DEValue *const maximum = typeInfo.maximumValue) {
      entry[@"max"] = [_valueEncoder JSONForValue:maximum port:port];
    }
    if (port.editorData.enumOptions.count > 0) {
      entry[@"options"] = port.editorData.enumOptions;
    }
    if (isInput) {
      entry[@"loopBehavior"] = DEMCPLoopBehaviorLabel(port.loopBehavior);
    }
    if (port.editorData.about.length > 0) {
      entry[@"documentation"] = port.editorData.about;
    }
    if (port.editorData.category.length > 0) {
      entry[@"category"] = port.editorData.category;
    }
    // The Enable tag ties a layer component's Enable input to its layer's; every other component tag is internal.
    if (isLayerComponent && port.tag == static_cast<DEIdentifier>(diamond::engine::LayerPorts::LayerPortTag::Enable)) {
      entry[@"tag"] = @"Enable";
    }
    return entry;
  }];
}

/// The component port a `builtin.group.input` / `builtin.group.output` patch publishes, through the hidden connection
/// between the two.
- (nullable NSString *)_publishedPortKeyForPatch:(DEPatchInstance *)patch
{
  DEComponent *const component = DESafeCastToClass(_container, DEComponent);
  if (!component || !(patch.isGroupInput || patch.isGroupOutput)) {
    return nil;
  }
  DEPatchGraph *const graph = component.patchGraph;
  const DEIdentifier componentID = component.identifier;
  if (patch.isGroupInput) {
    for (DEPortModel *input in patch.inputs) {
      DEConnectionModel *const connection = [graph findConnectionToInputPort:input.identifier];
      if (connection && connection.fromPatch == componentID) {
        return [self _keyOfPort:connection.fromPort inPorts:component.inputs unnamedPrefix:@"In"];
      }
    }
    return nil;
  }
  for (DEPortModel *output in patch.outputs) {
    for (DEConnectionModel *connection in [graph findConnectionsFromOutputPort:output.identifier]) {
      if (connection.toPatch == componentID) {
        return [self _keyOfPort:connection.toPort inPorts:component.outputs unnamedPrefix:@"Out"];
      }
    }
  }
  return nil;
}

- (nullable NSString *)_keyOfPort:(DEIdentifier)portID
                          inPorts:(NSArray<DEPortModel *> *)ports
                    unnamedPrefix:(NSString *)unnamedPrefix
{
  const NSUInteger index = [ports indexOfObjectPassingTest:^BOOL(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return port.identifier == portID;
  }];
  return index == NSNotFound ? nil : DEMCPPortKeys(ports, unnamedPrefix)[index];
}

/// The ports a Virtual Sublayer declares, each matched to the children's ports by the tag's unique name.
- (NSArray<NSDictionary<NSString *, id> *> *)_protocolEntriesForPorts:(NSArray<DEPortModel *> *)ports
{
  return [ports map:^id _Nullable(DEPortModel *port) {
    if (port.editorData.hidden) {
      return nil;
    }
    NSMutableDictionary<NSString *, id> *const entry = [NSMutableDictionary dictionary];
    entry[@"name"] = port.name ?: @"";
    entry[@"type"] = DEMCPTypeName(port.typeInfo) ?: @"Unknown";
    const auto &uniqueNames = diamond::engine::layerPortUniqueNamesMap().left;
    const auto uniqueName = uniqueNames.find(static_cast<diamond::engine::LayerPorts::LayerPortTag>(port.tag));
    if (uniqueName != uniqueNames.end()) {
      entry[@"tag"] = diamond::toNSString(uniqueName->second);
    }
    return entry;
  }];
}

- (NSDictionary<NSString *, id> *)_inputsOfPatch:(DEPatchInstance *)patch
                             controllingInstance:(DEIdentifier)controllingInstance
{
  NSArray<DEPortModel *> *const ports = patch.inputs;
  NSArray<NSString *> *const keys = DEMCPPortKeys(ports, @"In");
  NSMutableDictionary<NSString *, id> *const inputs = [NSMutableDictionary dictionary];
  // A media patch keeps its resource in a hidden input; the patch shows it, so the read does too.
  const BOOL showsHiddenPorts = patch.isMediaPatch;
  // The global variable syncer makes a global receiver's connection; only connections users make are shown.
  const BOOL showsConnections = !patch.isGlobalWirelessReceiver;
  [ports enumerateObjectsUsingBlock:^(DEPortModel *port, NSUInteger index, BOOL *stop) {
    if (port.editorData.hidden && !showsHiddenPorts) {
      // A local receiver's link to its broadcaster is a hidden input, which the canvas shows as the receiver's name.
      // A global receiver receives by name (and type), which is what it shows.
      DEConnectionModel *const link =
        patch.isLocalWirelessReceiver ? [_container.patchGraph findConnectionToInputPort:port.identifier] : nil;
      if (link) {
        inputs[keys[index]] = [self _connectionSourceOf:link];
      } else if (patch.isGlobalWirelessReceiver && index == 0) {
        inputs[keys[index]] = @ {@"global" : patch.name ?: @""};
      }
      return;
    }
    if (controllingInstance != DEIdentifierInvalid && port.virtualPortID != DEIdentifierInvalid) {
      inputs[keys[index]] = @ {@"controlledBy" : [self _compactStringForIdentifier:controllingInstance]};
    } else if (id const input = [self _inputForPort:port showsConnections:showsConnections]) {
      inputs[keys[index]] = input;
    }
  }];
  return inputs;
}

/// The name a local receiver shows on the canvas: its broadcaster's, or "None" when it is not linked; nil for other patches.
- (nullable NSString *)_canvasNameOfLocalReceiver:(DEPatchInstance *)patch
{
  if (!patch.isLocalWirelessReceiver) {
    return nil;
  }
  DEConnectionModel *const link =
    [_container.patchGraph findConnectionToInputPort:[DEWirelessBroadcastState receiverPort:patch].identifier];
  return link ? [_container.patchGraph findPatchWithIdentifier:link.fromPatch].name : @"None";
}

/// `{ "from": … }` for a connected port, the encoded static value when it differs from the default, nil otherwise.
- (nullable id)_inputForPort:(DEPortModel *)port showsConnections:(BOOL)showsConnections
{
  DEConnectionModel *const connection =
    showsConnections ? [_container.patchGraph findConnectionToInputPort:port.identifier] : nil;
  if (connection) {
    DEPatchInstance *const vectorPatch = [_hiddenVectorPatchIDs containsObject:@(connection.fromPatch)]
      ? [_container.patchGraph findPatchWithIdentifier:connection.fromPatch]
      : nil;
    if (vectorPatch) {
      return [self _foldedInputForPort:port hiddenVectorPatch:vectorPatch];
    }
    return [self _connectionSourceOf:connection];
  }
  return [self _staticInputForPort:port];
}

- (nullable id)_staticInputForPort:(DEPortModel *)port
{
  DEValue *const value = _staticPortValues[@(port.identifier)];
  if (!value || [value isEqual:port.defaultValue]) {
    return nil;
  }
  return [_valueEncoder JSONForValue:value port:port];
}

/// A layer port with some components bound reads as one object: `{ "X": 310, "Y": { "from": … } }`. The vector patch
/// holds the unbound components' values.
- (NSDictionary<NSString *, id> *)_foldedInputForPort:(DEPortModel *)port
                                    hiddenVectorPatch:(DEPatchInstance *)vectorPatch
{
  NSArray<DEPortModel *> *const components = vectorPatch.inputs;
  NSArray<NSString *> *const labels = DEMCPComponentLabels(port.typeInfo, components.count);
  DEPatchGraph *const graph = _container.patchGraph;
  NSMutableDictionary<NSString *, id> *const result = [NSMutableDictionary dictionary];
  [components enumerateObjectsUsingBlock:^(DEPortModel *component, NSUInteger index, BOOL *stop) {
    if (index >= labels.count) {
      return;
    }
    DEConnectionModel *const connection = [graph findConnectionToInputPort:component.identifier];
    if (id const value = connection ? [self _connectionSourceOf:connection] : [self _staticInputForPort:component]) {
      result[labels[index]] = value;
    }
  }];
  return result;
}

/// Connections from outside the listed patches (such as a component's own ports) are implementation details: nil.
- (nullable NSDictionary<NSString *, NSString *> *)_connectionSourceOf:(DEConnectionModel *)connection
{
  DEPatchInstance *const source = [_container.patchGraph findPatchWithIdentifier:connection.fromPatch];
  if (!source) {
    return nil;
  }
  NSArray<DEPortModel *> *const outputs = source.outputs;
  const NSUInteger index = [outputs indexOfObjectPassingTest:^BOOL(DEPortModel *port, NSUInteger idx, BOOL *stop) {
    return port.identifier == connection.fromPort;
  }];
  if (index == NSNotFound) {
    return nil;
  }
  NSString *const portKey = DEMCPPortKeys(outputs, @"Out")[index];
  return
    @{@"from" : [NSString stringWithFormat:@"%@.%@", [self _compactStringForIdentifier:source.identifier], portKey]};
}

- (NSString *)_compactStringForIdentifier:(DEIdentifier)identifier
{
  return [_identifierRegistry compactStringForIdentifier:identifier] ?: [NSString stringWithFormat:@"%llx", identifier];
}

@end

NSString *DEMCPLoopBehaviorLabel(DEPortLoopBehavior loopBehavior)
{
  return loopBehavior == DEPortLoopBehavior::InputLoop ? @"Loop the Component" : @"Pass into Component";
}

NS_ASSUME_NONNULL_END
