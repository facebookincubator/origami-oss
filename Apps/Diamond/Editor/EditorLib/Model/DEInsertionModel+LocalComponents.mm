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

#import "DEInsertionModel+LocalComponents.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEEditorConnectionManager.h>
#import <EditorLib/DEEditorCreateBindingIntent.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEInsertionModel+LayerGroupingMutations.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEPatchEditorView.h>
#import <EditorLib/DEPatchInstance+Layout.h>
#import <EditorLib/DEPatchLayoutInformation.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchViewLayout.h>
#import <EditorLib/DERendererInspector+Utils.h>
#import <EngineTypeAdapter/objc_collections_interop.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentAndValues+Utils.h>
#import <Model/DEComposition.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DEGlobalVariableSyncer.h>
#import <Model/DELayer.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchContainer+Selection.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPortPair.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel+Classifications.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEPortRankModel.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValueFormatter.h>
#import <Model/DEValueType.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSString+DAdditions.h>
#import <diamond/utils/map_queue.h>

static CGFloat const kDEInputPatchOffset = -10;
static CGFloat const kDEPatchDefaultMaxWidth = 34;
static CGFloat const kDEPatchSpacing = 2;
static CGFloat const kDEPatchWidthPlaceholder = 20;
static CGFloat const kDEPatchHeightPlaceholder = 3;

@implementation DEInsertionModel (LocalComponents)

- (DEInsertionModel *)createComponentWithName:(NSString *)name
                          withSelectedPatches:(NSArray<NSNumber *> *)selectedPatches
                                   portValues:(DIdentifierDictionary<DEValue *> *)portValues
                                       device:(DEDeviceInfo *const)device
                                 patchLibrary:(DEPatchLibrary *)patchLibrary
                            connectionManager:(DEEditorConnectionManager *)connectionManager
                                 bindingState:(DEPortBindingsState *)bindingsState
                            rendererInspector:(nullable DERendererInspector *)inspector
                                   mainLookup:(id<DEMainLookup>)mainLookup
                                 patchLayouts:(nullable DIdentifierDictionary<DEPatchViewLayout *> *)patchLayouts
                     patchPrototypeNameLookup:(DEPatchPrototypeNameLookup *)patchPrototypeNameLookup
{
  NSString *documentPrototype = [DEComponent generateComponentPrototypeWithIdentifier:DEIdentifierCreate()];
  DEDocumentComponentCreationResult result = [self createDocumentComponentWithPatches:selectedPatches
                                                                                 name:name
                                                                      uniquePrototype:documentPrototype
                                                                           portValues:portValues
                                                                         patchLibrary:patchLibrary
                                                                        bindingsState:bindingsState
                                                                    connectionManager:connectionManager
                                                                               device:device
                                                                    rendererInspector:inspector
                                                                           mainLookup:mainLookup
                                                                         patchLayouts:patchLayouts
                                                             patchPrototypeNameLookup:patchPrototypeNameLookup];
  return result.insertionModel;
}

- (DEDocumentComponentCreationResult)
  createDocumentComponentWithPatches:(NSArray<NSNumber *> *)inputLayerAndPatchIdentifiers
                                name:(NSString *)name
                     uniquePrototype:(NSString *)prototype
                          portValues:(DIdentifierDictionary<DEValue *> *)graphPortValues
                        patchLibrary:(DEPatchLibrary *)patchLibrary
                       bindingsState:(DEPortBindingsState *)bindingsState
                   connectionManager:(DEEditorConnectionManager *)connectionManager
                              device:(nullable DEDeviceInfo *)device
                   rendererInspector:(nullable DERendererInspector *)inspector
                          mainLookup:(id<DEMainLookup>)mainLookup
                        patchLayouts:(nullable DIdentifierDictionary<DEPatchViewLayout *> *)patchLayouts
            patchPrototypeNameLookup:(DEPatchPrototypeNameLookup *)patchPrototypeNameLookup
{
  NSSet<NSNumber *> *layerIdentifiers =
    [NSSet setWithArray:[inputLayerAndPatchIdentifiers filter:^BOOL(NSNumber *patchID) {
             DEPatchInstance *patch = [self.patch.patchGraph findPatchWithIdentifier:patchID.deIdentifierValue];
             return patch.isLayer;
           }]];

  // A single Group (or other reusable container) becomes the component's top layer as it is, as grouping it first and
  // discarding the new group below would, so nothing is grouped or measured.
  DEPatchInstance *const onlyLayer = layerIdentifiers.count == 1
    ? [self.patch findPatchWithIdentifier:layerIdentifiers.anyObject.deIdentifierValue]
    : nil;
  const BOOL keepsTheOnlyContainer = onlyLayer.isReusableComponentContainer;

  if ((device == nil || inspector == nil) && layerIdentifiers.count > 0 && !keepsTheOnlyContainer) {
    DEReportMustFix(@"When creating a component that has layers, you need to pass a device and a DERendererInspector");
  }

  DEInsertionModel *withGroupedComponentLayers = self;
  DELayer *componentLayerGroupLayerHierarchy = nil;

  if (keepsTheOnlyContainer) {
    componentLayerGroupLayerHierarchy = [self.patch.layerHierarchy find:onlyLayer.identifier];
    layerIdentifiers =
      [layerIdentifiers setByAddingObjectsFromSet:[componentLayerGroupLayerHierarchy identifiersInModel]];
  } else if (layerIdentifiers.count > 0) {
    // If there are layers, we want to group them all into one layer
    withGroupedComponentLayers = [self groupLayers:layerIdentifiers.allObjects
                                            device:device
                                      patchLibrary:patchLibrary
                                   graphPortValues:graphPortValues
                                     bindingsState:bindingsState
                                 rendererInspector:inspector
                                    fitToContainer:NO
                                 skipRepositioning:NO
                                      enableLayout:NO
                                        mainLookup:mainLookup];

    // After grouping layers, the newly created group would be focused, so this is how we get the new group
    DEPatchInstance *componentLayerGroup =
      [withGroupedComponentLayers.patch findPatchWithIdentifier:withGroupedComponentLayers.focus.selectedPatch];
    DEReportMustFixIfNil(
      componentLayerGroup, @"Patch with id:%llu not found", withGroupedComponentLayers.focus.selectedPatch);

    componentLayerGroupLayerHierarchy =
      [withGroupedComponentLayers.patch.layerHierarchy find:componentLayerGroup.identifier];

    // We check if after grouping, if there is only one sub layer.
    if (componentLayerGroupLayerHierarchy.sublayers.count == 1) {
      DELayer *const topLayerHierarchy = componentLayerGroupLayerHierarchy.sublayers.firstObject;
      DEPatchInstance *const topLayer =
        [withGroupedComponentLayers.patch findPatchWithIdentifier:topLayerHierarchy.identifier];
      if (topLayer.isReusableComponentContainer) {
        // If the only sublayer is a reusable container (Group, Perspective Group, Reflective Container...),
        // then we don't want to use the newly created group for the component, we just use the existing one.
        // This happens when you create a layer component from a single grouped layer.
        withGroupedComponentLayers = self;
        componentLayerGroupLayerHierarchy = topLayerHierarchy;
      }
    }

    // Add all the new/existing layers that we want to include in the component
    layerIdentifiers =
      [layerIdentifiers setByAddingObjectsFromSet:[componentLayerGroupLayerHierarchy identifiersInModel]];
  }

  // Add non-layer patches
  NSSet<NSNumber *> *allPatchesToGroup = [layerIdentifiers setByAddingObjectsFromArray:inputLayerAndPatchIdentifiers];

  // This patch group will be turned into the Symbol Layer
  NSString *componentName = name ?: NSLocalizedString(@"New Component", @"Default name of a new component");
  auto result = [withGroupedComponentLayers _createComponentFromPatches:allPatchesToGroup
                                                             groupLayer:componentLayerGroupLayerHierarchy
                                                        uniquePrototype:prototype
                                                                   name:componentName
                                                           patchLibrary:patchLibrary
                                                   baseStaticPortValues:graphPortValues
                                                          bindingsState:bindingsState
                                                      connectionManager:connectionManager
                                                           patchLayouts:patchLayouts
                                               patchPrototypeNameLookup:patchPrototypeNameLookup];

  if (result.main) {
    result.insertionModel = [result.insertionModel addDocumentComponentMain:result.main];
  }

  return result;
}

- (DEDocumentComponentCreationResult)createEmptyDocumentComponentWithName:(NSString *)name
                                                          uniquePrototype:(NSString *)prototype
                                                                  isLayer:(BOOL)isLayer
                                                             patchLibrary:(DEPatchLibrary *)patchLibrary
                                                        connectionManager:(DEEditorConnectionManager *)connectionManager
                                                            bindingsState:(DEPortBindingsState *)bindingsState
                                                 patchPrototypeNameLookup:
                                                   (DEPatchPrototypeNameLookup *)patchPrototypeNameLookup
{
  const DEIdentifier mainIdentifier = DEIdentifierCreate();
  const DELibraryInstance group =
    isLayer ? [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeLayerGroup] : DELibraryInstance {};
  if (isLayer && !group.instance) {
    DEReportMustFix(@"The patch library has no Group layer");
    return {.insertionModel = self};
  }
  DEComponent *mainComponent = [DEComponent
    modelWithIdentifier:mainIdentifier
                builtin:static_cast<DEIdentifier>(isLayer ? diamond::engine::Builtin::LAYER
                                                          : diamond::engine::Builtin::DO_NOTHING)
              prototype:prototype
     componentReference:[DComponentReference componentReferenceForNewDocumentComponentMain]
                   type:isLayer ? DEPatchTypeLayer : DEPatchTypeNormal
                   name:name
                 inputs:@[]
                outputs:@[]
             patchGraph:[DEPatchGraph patchGraphWithPatches:isLayer ? @[ group.instance ] : @[] connections:@[]]
         layerHierarchy:isLayer
           ? [DELayerHierarchy
               newWithRoot:[DELayer modelWithIdentifier:mainIdentifier
                                              sublayers:@[ [DELayer modelWithIdentifier:group.instance.identifier
                                                                              sublayers:@[]
                                                                           maskedLayers:@[]] ]
                                           maskedLayers:@[]]]
           : nil
             editorData:isLayer ? [[DEPatchEditorData editorDataWithPosition:CGPointZero]
                                    byExpandingLayerPatch:group.instance.identifier]
                                : [DEPatchEditorData editorDataWithPosition:CGPointZero]
    replaceableBuiltins:nil
       isPatchEphemeral:NO];
  mainComponent = [DEGlobalVariableSyncer syncGlobalVariables:mainComponent];

  DIdentifierDictionary<DEValue *> *const groupValues = group.values ?: [DIdentifierDictionary new];
  if (isLayer) {
    mainComponent = [DEInsertionModel _publishBasicComponentPortsOnComponent:mainComponent
                                                               changedValues:groupValues
                                                            baseStaticValues:@{}
                                                                patchLibrary:patchLibrary
                                                           connectionManager:connectionManager
                                                               bindingsState:bindingsState
                                                    patchPrototypeNameLookup:patchPrototypeNameLookup]
                      .updatedComponent;
  }
  DEComponentAndValues *const main =
    [DEComponentAndValues mainComponentModelWithFilteredStaticValuesFromPatch:mainComponent
                                                            changedPortValues:groupValues
                                                         baseStaticPortValues:nil
                                                       generateNewIdentifiers:NO];
  return {
    .insertionModel = [self addDocumentComponentMain:main],
    .main = main,
  };
}

- (DEDocumentComponentCreationResult)
  _createComponentFromPatches:(NSSet<NSNumber *> *)patchIdentifiers
                   groupLayer:(nullable DELayer *)groupLayer
              uniquePrototype:(NSString *)prototype
                         name:(NSString *)componentName
                 patchLibrary:(DEPatchLibrary *)patchLibrary
         baseStaticPortValues:(DIdentifierDictionary<DEValue *> *)baseStaticPortValues
                bindingsState:(DEPortBindingsState *)bindingsState
            connectionManager:(DEEditorConnectionManager *)connectionManager
                 patchLayouts:(nullable DIdentifierDictionary<DEPatchViewLayout *> *)patchLayouts
     patchPrototypeNameLookup:(DEPatchPrototypeNameLookup *)patchPrototypeNameLookup
{
  DEPatchContainer *root = self.patch;

  NSArray<DEPatchInstance *> *const patches = [root getAllPatchesToGroupFromSelectedIdentifiers:patchIdentifiers
                                                                                     groupLayer:groupLayer
                                                                                     portValues:baseStaticPortValues];
  if (patches.count == 0) {
    return {.insertionModel = self};
  }
  // There are additional patches to group, so re-create the set of all IDs
  patchIdentifiers = [patches mapToSet:^id(DEPatchInstance *obj) {
    return @(obj.identifier);
  }];

  // Find a good place to put the patch instance
  CGRect patchRect = [DEPatchInstance boundsOfPatches:patches];
  // Ensure we have a valid patch rect
  if (CGRectIsNull(patchRect)) {
    patchRect = CGRectZero;
  }
  CGPoint editorPosition = {CGRectGetMidX(patchRect), CGRectGetMidY(patchRect)};

  const DEIdentifier instanceIdentifier = DEIdentifierCreate();
  const DEIdentifier mainIdentifier = DEIdentifierCreate();
  const auto mainToInstanceIdentifierMap =
    DEIdentifierMapForCopyingMainComponentToInstance(instanceIdentifier, mainIdentifier);

  // Edges that go from a patch in the component to another
  NSMutableArray<DEConnectionModel *> *internalConnections = [NSMutableArray array];
  // Outbound edges to patches not in the component (they'll be connected to the instance's outputs)
  NSMutableArray<DEConnectionModel *> *outboundConnectionsMutable = [NSMutableArray array];
  // Inbound edges from patches not in the component (they'll be connected to the instance's inputs)
  NSMutableArray<DEConnectionModel *> *inboundConnectionsMutable = [NSMutableArray array];

  for (DEConnectionModel *connection in root.patchGraph.connections) {
    BOOL fromInGroup = [patchIdentifiers containsObject:@(connection.fromPatch)];
    BOOL toInGroup = [patchIdentifiers containsObject:@(connection.toPatch)];

    if (fromInGroup && toInGroup) {
      [internalConnections addObject:connection];
    } else if (fromInGroup && !toInGroup) {
      [outboundConnectionsMutable addObject:connection];
    } else if (!fromInGroup && toInGroup) {
      [inboundConnectionsMutable addObject:connection];
    }
  }

  // We create the input and output ports based on the order of the inbound and outbound connections, which
  // by default are ordered based on how they were created, which doesn't really help. So instead we will
  // sort them based on their position, using patch graph positions and port indices.
  NSArray<DEConnectionModel *> *inboundConnections = sortConnections(inboundConnectionsMutable, self.patch, YES);
  NSArray<DEConnectionModel *> *outboundConnections = sortConnections(outboundConnectionsMutable, self.patch, NO);

  NSMutableArray<DEPatchInstance *> *updatedSubpatches =
    [[patches mapObjects:^id(DEPatchInstance *obj, NSUInteger idx, BOOL *stop) {
      // Update the position to stay roughly in the same place
      if (obj.type == DEPatchTypeNormal) {
        CGPoint position = convertPointToPatchGroup(obj.editorData.position, patchRect);
        obj = [obj modelWithPosition:position];
      }
      return obj;
    }] mutableCopy];

  NSMutableArray<DEConnectionModel *> *newConnectionsOutside = [NSMutableArray array];
  DIdentifierMutableDictionary<DEValue *> *insertionModelValues =
    [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:self.values];

  // For each inbound connection, make an input port
  auto inboundResults = createInboundPortsAndConnectionsForLocalComponent(root,
                                                                          instanceIdentifier,
                                                                          mainIdentifier,
                                                                          mainToInstanceIdentifierMap,
                                                                          inboundConnections,
                                                                          patchLibrary,
                                                                          bindingsState,
                                                                          patchRect,
                                                                          patchPrototypeNameLookup);

  // Merge the inbound results.
  [updatedSubpatches addObjectsFromArray:inboundResults.updatedSubpatches];
  [newConnectionsOutside addObjectsFromArray:inboundResults.outsideConnections];
  [internalConnections addObjectsFromArray:inboundResults.insideConnections];

  // For each outbound connection, make an output port
  auto outboundResults = createOutboundPortsAndConnectionsForLocalComponent(root,
                                                                            instanceIdentifier,
                                                                            mainIdentifier,
                                                                            mainToInstanceIdentifierMap,
                                                                            outboundConnections,
                                                                            patchLibrary,
                                                                            patchLayouts,
                                                                            patchRect,
                                                                            patchPrototypeNameLookup);

  // Merge the outbound results.
  [updatedSubpatches addObjectsFromArray:outboundResults.updatedSubpatches];
  [newConnectionsOutside addObjectsFromArray:outboundResults.outsideConnections];
  [internalConnections addObjectsFromArray:outboundResults.insideConnections];

  DELocalComponentConnectionsResult layerInputResults;
  // For Layers that are outside the component but referenced inside, we create input ports to pass them inside.
  layerInputResults = createInboundPortsForUsedLayersOutsideTheComponent(
    root, patches, mainIdentifier, mainToInstanceIdentifierMap, baseStaticPortValues, patchLibrary, patchRect);

  // Merge the layer input results.
  [updatedSubpatches addObjectsFromArray:layerInputResults.updatedSubpatches];
  [internalConnections addObjectsFromArray:layerInputResults.insideConnections];
  [insertionModelValues addEntriesFrom:layerInputResults.valuesToAdd];

  // If this is a layer component then we need to change the builtin, patchType, etc
  DEIdentifier builtin = static_cast<DEIdentifier>(diamond::engine::Builtin::DO_NOTHING);
  DEPatchType patchType = DEPatchTypeNormal;
  DELayerHierarchy *componentHierarchy = nil;
  DEPatchEditorData *editorData = [DEPatchEditorData editorDataWithPosition:editorPosition];

  if (groupLayer) {
    if (groupLayer.maskedLayers.count > 0) {
      DEReportMustFix(
        @"Removed masked layers before creating a component. Those should be siblings, not be inside a component");
    }
    builtin = (DEIdentifier)diamond::engine::Builtin::LAYER;
    patchType = DEPatchTypeLayer;
    componentHierarchy = [DELayerHierarchy newWithRoot:[DELayer modelWithIdentifier:mainIdentifier
                                                                          sublayers:@[ groupLayer ]
                                                                       maskedLayers:@[]]];
    editorData = [editorData byExpandingLayerPatch:groupLayer.identifier];
  }

  DEComponent *mainComponent = [DEComponent
    modelWithIdentifier:mainIdentifier
                builtin:builtin
              prototype:prototype
     componentReference:[DComponentReference componentReferenceForNewDocumentComponentMain]
                   type:patchType
                   name:componentName
                 inputs:[inboundResults.newPorts arrayByAddingObjectsFromArray:layerInputResults.newPorts]
                outputs:outboundResults.newPorts
             patchGraph:[DEPatchGraph patchGraphWithPatches:updatedSubpatches connections:internalConnections]
         layerHierarchy:componentHierarchy
             editorData:editorData
    replaceableBuiltins:nil
       isPatchEphemeral:NO];

  // Make sure to sync global variables for the component so that it can expose any global
  // variable ports now before it is inserted in the current container.
  mainComponent = [DEGlobalVariableSyncer syncGlobalVariables:mainComponent];

  DEPatchContainer *newRoot = root;

  if (patchType == DEPatchTypeLayer) {
    // After we create a component, we want a few properties to be published by default for ease of use. This publishes those ports automatically.
    auto publishBasicPortsResult = [DEInsertionModel _publishBasicComponentPortsOnComponent:mainComponent
                                                                              changedValues:self.values
                                                                           baseStaticValues:baseStaticPortValues
                                                                               patchLibrary:patchLibrary
                                                                          connectionManager:connectionManager
                                                                              bindingsState:bindingsState
                                                                   patchPrototypeNameLookup:patchPrototypeNameLookup];

    mainComponent = publishBasicPortsResult.updatedComponent;

    // Take these values which used to be statically set inside the main component and statically set them on the newly exposed ports
    // for the instance instead
    [publishBasicPortsResult.previousStaticValuesForPublishedPorts
      enumerateObjects:^(DEIdentifier portIDInMain, DEValue *_Nonnull valueForInstanceInput, BOOL *_Nonnull stop) {
        insertionModelValues[mainToInstanceIdentifierMap(portIDInMain)] = valueForInstanceInput;
      }];

    // Replace the layer group in the root layer hierarchy with the instance identifier and no sublayers (moved inside)
    DELayerHierarchy *updatedRootHierarchy =
      [newRoot.layerHierarchy layerHierarchyByReplacingLayerWithId:groupLayer.identifier
                                                         withLayer:[DELayer modelWithIdentifier:instanceIdentifier
                                                                                      sublayers:@[]
                                                                                   maskedLayers:@[]]];
    newRoot = [newRoot modelByUpdatingLayerHierarchy:updatedRootHierarchy];
  }

  DEComponentAndValues *mainComponentAndValues =
    [DEComponentAndValues mainComponentModelWithFilteredStaticValuesFromPatch:mainComponent
                                                            changedPortValues:self.values
                                                         baseStaticPortValues:baseStaticPortValues
                                                       generateNewIdentifiers:NO];

  DEPatchInstance *instance = [mainComponentAndValues newInstanceWithIdentifier:instanceIdentifier];

  // Delete old patches
  newRoot = [newRoot modelByDeletingPatchesWithIdentifiers:patchIdentifiers.allObjects];

  // Add the instance which will be in the place of the original patches
  newRoot = [newRoot modelByAddingPatch:instance];

  // Reconnect component instance to other patches
  for (DEConnectionModel *c in newConnectionsOutside) {
    // Make sure this connection is still valid (i.e. both patches still exist)
    if ([newRoot findPatchesWithIdentifiers:@[ @(c.toPatch), @(c.fromPatch) ]].count == 2) {
      newRoot = [newRoot modelByAddingConnection:c];
    }
  }

  DEInsertionModel *insertionModel =
    [[self insertionModelWithPatch:newRoot] insertionModelWithValues:insertionModelValues.immutableCopy];

  // If this is a layer, then all input connections need to be replaced with layer bindings. This one last cleanup should
  // only touch the container the instance is in
  insertionModel =
    _replaceConnectionsWithLayerBindings(insertionModel, instance, bindingsState, connectionManager, patchLibrary);

  DEEditorFocus *focus = (patchType == DEPatchTypeLayer ? [DEEditorFocus layerPatch:instanceIdentifier]
                                                        : [DEEditorFocus graphPatch:instanceIdentifier]);

  return DEDocumentComponentCreationResult {
    .insertionModel = [insertionModel insertionModelWithFocus:focus],
    .main = mainComponentAndValues,
    .insertedInstance = instance,
  };
}

#pragma mark - Utilities

struct DELocalComponentConnectionsResult {
  NSArray<DEPatchInstance *> *updatedSubpatches = @[];
  NSArray<DEPortModel *> *newPorts = @[];
  NSArray<DEConnectionModel *> *outsideConnections = @[];
  NSArray<DEConnectionModel *> *insideConnections = @[];
  DIdentifierDictionary<DEValue *> *valuesToAdd = [DIdentifierDictionary new];
};

static DELocalComponentConnectionsResult
createInboundPortsAndConnectionsForLocalComponent(DEPatchContainer *root,
                                                  const DEIdentifier instanceIdentifier,
                                                  const DEIdentifier mainIdentifier,
                                                  const DEIdentifierMap mainToInstanceIdentifierMap,
                                                  NSArray<DEConnectionModel *> *inboundConnections,
                                                  DEPatchLibrary *patchLibrary,
                                                  DEPortBindingsState *bindingsState,
                                                  const CGRect &patchRect,
                                                  DEPatchPrototypeNameLookup *nameLookup)
{
  NSMutableDictionary<NSNumber *, DEPortModel *> *inputSourcePortIdentifierToSourcePort = [NSMutableDictionary new];
  NSMutableDictionary<NSNumber *, DEPatchInstance *> *inputSourcePortIdentifierToInstance = [NSMutableDictionary new];
  NSMutableArray<DEPortModel *> *newInputPorts = [NSMutableArray array];
  NSMutableArray<DEPatchInstance *> *updatedSubpatches = [NSMutableArray array];
  NSMutableArray<DEConnectionModel *> *newConnectionsOutside = [NSMutableArray array];
  NSMutableArray<DEConnectionModel *> *internalConnections = [NSMutableArray array];

  for (DEConnectionModel *connection in inboundConnections) {
    NSMutableArray<DEPortModel *> *portModelsToCreateInputsFrom = [NSMutableArray array];
    DEPatchInstance *toPatch = [root findPatchWithIdentifier:connection.toPatch];

    // Do not consider inbound connections to global wireless receivers as these are created
    // automatically for us based on the availability of global wireless broadcasters.
    if (toPatch.isGlobalWirelessReceiver) {
      continue;
    }

    // Check if we have a binding model for this port and if so we should create
    // separate component inputs unless we are bound to the entire port
    DEPortBindingModel *bindingModelForPort = nil;
    BOOL isCreatingComponentBasedInputs = NO;
    if (toPatch.type == DEPatchTypeLayer) {
      bindingModelForPort = [bindingsState bindingForLayerPort:connection.toPort onPatch:toPatch.identifier];
      if (!bindingModelForPort.isBoundToEntirePort) {
        isCreatingComponentBasedInputs = YES;
      }
    }

    // Find the patch where this connection is coming from
    DEPatchInstance *inputPortOwner = [root findPatchWithIdentifier:connection.fromPatch];

    // Find the port it goes to and make a copy of it without the tag
    [root findPortIdentifier:connection.toPort
                   withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                     // If the port is a global variable proxy port, ignore it
                     if (port.editorData.globalVariableProxy) {
                       return;
                     }
                     // If we have a valid binding model we should create inputs for each bound component
                     if (isCreatingComponentBasedInputs) {
                       NSArray *labels = [DEValueFormatter labelTextsForTypeInfo:port.typeInfo];
                       for (NSUInteger i = 0; i < DEMaxComponentCount; i++) {
                         if ([bindingModelForPort componentBound:i]) {
                           NSString *name = [port.name stringByAppendingFormat:@" %@", labels[i]];
                           [portModelsToCreateInputsFrom
                             addObject:duplicatePort(
                                         port, [DETypeInfo typeInfoWithType:DEValueType::FLOAT], name, port.tag)];
                         }
                       }
                     } else {
                       NSString *portName = [nameLookup nameForPublishingPort:port
                                                                      onPatch:inputPortOwner
                                                                    container:root
                                                                      isInput:isInput];
                       [portModelsToCreateInputsFrom
                         addObject:duplicatePort(port, port.typeInfo, portName, DEIdentifierCreate())];
                     }
                   }];

    for (NSUInteger idx = 0; idx < portModelsToCreateInputsFrom.count; idx++) {
      DEPortModel *inputPort;
      DELibraryInstance inputPatch;

      if (DEPortModel *sourcePort = inputSourcePortIdentifierToSourcePort[@(connection.fromPort)]) {
        inputPort = sourcePort;
      } else {
        inputPort = portModelsToCreateInputsFrom[idx];

        // Ensure port has a valid name
        inputPort = [inputPort modelWithDefaultInputNameIfBlank];

        NSArray<NSNumber *> *inputPortToPatchIds =
          [inboundConnections map:^id _Nullable(DEConnectionModel *_Nonnull inboundConnection) {
            if (connection.fromPatch == inboundConnection.fromPatch) {
              return @(inboundConnection.toPatch);
            }
            return nil;
          }];

        auto patchesConnected = [root.patchGraph findPatchesWithIdentifiers:inputPortToPatchIds];
        inputPatch = _createInputPatchFromPort(inputPort, patchesConnected, patchLibrary, patchRect);

        [updatedSubpatches addObject:inputPatch.instance];
      }

      // If we are creating component based inputs we don't want to connect to the same port
      DEIdentifier fromPatch = connection.fromPatch;
      DEIdentifier fromPort = connection.fromPort;

      if (isCreatingComponentBasedInputs && bindingModelForPort.hiddenVectorPatch) {
        fromPatch = bindingModelForPort.hiddenVectorPatch.identifier;
        fromPort = [(DEPortModel *)bindingModelForPort.hiddenVectorPatch.inputs[idx] identifier];
      }

      // Connect the component input port to its original source port outside the component
      [newConnectionsOutside
        addObject:[DEConnectionModel modelWithFromPortIdentifier:fromPort
                                               ofPatchIdentifier:fromPatch
                                                toPortIdentifier:mainToInstanceIdentifierMap(inputPort.identifier)
                                               ofPatchIdentifier:instanceIdentifier]];

      if (DEPatchInstance *sourceInstance = inputSourcePortIdentifierToInstance[@(connection.fromPort)]) {
        // Connect the input port patch to what it was supposed to connect to originally
        [internalConnections
          addObject:[DEConnectionModel
                      modelWithFromPortIdentifier:[sourceInstance outputPortIDForTag:DESplitterPortTagResult]
                                ofPatchIdentifier:sourceInstance.identifier
                                 toPortIdentifier:connection.toPort
                                ofPatchIdentifier:connection.toPatch]];
      } else {
        // Connect the component input port to the input port patch
        [internalConnections
          addObject:[DEConnectionModel
                      modelWithFromPortIdentifier:inputPort.identifier
                                ofPatchIdentifier:mainIdentifier
                                 toPortIdentifier:[inputPatch.instance inputPortIDForTag:DESplitterPortTagInput]
                                ofPatchIdentifier:inputPatch.instance.identifier]];

        // Connect the input port patch to what it was supposed to connect to originally
        [internalConnections
          addObject:[DEConnectionModel
                      modelWithFromPortIdentifier:[inputPatch.instance outputPortIDForTag:DESplitterPortTagResult]
                                ofPatchIdentifier:inputPatch.instance.identifier
                                 toPortIdentifier:connection.toPort
                                ofPatchIdentifier:connection.toPatch]];

        [newInputPorts addObject:inputPort];
        inputSourcePortIdentifierToSourcePort[@(connection.fromPort)] = inputPort;
        inputSourcePortIdentifierToInstance[@(connection.fromPort)] = inputPatch.instance;
      }
    }
  }

  return {
    .updatedSubpatches = [updatedSubpatches copy],
    .newPorts = [newInputPorts copy],
    .outsideConnections = [newConnectionsOutside copy],
    .insideConnections = [internalConnections copy],
  };
}

static DELocalComponentConnectionsResult
createOutboundPortsAndConnectionsForLocalComponent(DEPatchContainer *root,
                                                   const DEIdentifier instanceIdentifier,
                                                   const DEIdentifier mainIdentifier,
                                                   const DEIdentifierMap mainToInstanceIdentifierMap,
                                                   NSArray<DEConnectionModel *> *outboundConnections,
                                                   DEPatchLibrary *patchLibrary,
                                                   DIdentifierDictionary<DEPatchViewLayout *> *patchLayouts,
                                                   const CGRect &patchRect,
                                                   DEPatchPrototypeNameLookup *nameLookup)
{
  NSMutableDictionary<NSNumber *, DEPortModel *> *outputSourcePortIdentifierToSourcePort = [NSMutableDictionary new];
  NSMutableArray<DEPatchInstance *> *updatedSubpatches = [NSMutableArray array];
  NSMutableArray<DEConnectionModel *> *newConnectionsOutside = [NSMutableArray array];
  NSMutableArray<DEConnectionModel *> *internalConnections = [NSMutableArray array];
  NSMutableArray<DEPortModel *> *newOutputPorts = [NSMutableArray array];

  for (DEConnectionModel *connection in outboundConnections) {
    __block DEPortModel *outputPort = nil;
    __block DEPatchInstance *outputPortOwner = nil;
    __block DEIdentifier sourcePortIdentifier = DEIdentifierInvalid;

    // Find the port it goes to and make a copy of it
    [root findPortIdentifier:connection.fromPort
                   withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger iidx) {
                     // If the port is a global variable proxy port, ignore it
                     if (port.editorData.globalVariableProxy) {
                       return;
                     }

                     // To find out the real source port when the connection comes from a binding
                     // we need to follow the connection 1 more level.
                     if (owner.isLayerOutput) {
                       auto bindingConnection = [root findConnectionToInputPort:owner.inputs.firstObject.identifier];
                       sourcePortIdentifier = bindingConnection.fromPort;
                     } else {
                       sourcePortIdentifier = connection.fromPort;
                     }

                     NSString *portName = [nameLookup nameForPublishingPort:port
                                                                    onPatch:owner
                                                                  container:root
                                                                    isInput:isInput];
                     outputPort = [[DEPortModel alloc]
                        initWithName:portName
                          identifier:DEIdentifierCreate()
                                 tag:0
                            typeInfo:port.typeInfo
                        defaultValue:port.defaultValue
                          editorData:[port.editorData
                                       withHiddenValue:NO] // Always show values for output ports on components.
                        loopBehavior:port.loopBehavior
                       virtualPortID:DEIdentifierInvalid];
                     outputPortOwner = owner;
                   }];

    if (!outputPort) {
      continue;
    }

    DELibraryInstance outputPatch;
    if (DEPortModel *sourcePort = outputSourcePortIdentifierToSourcePort[@(sourcePortIdentifier)]) {
      // if this output port was already created, reuse it
      outputPort = sourcePort;
    } else {
      // Ensure port has a valid name
      outputPort = [outputPort modelWithDefaultOutputNameIfBlank];

      // Make a group output matching the port on the inside of the patch
      outputPatch = [[patchLibrary variantPatchForPrototype:DEPatchPrototypeGroupOutput
                                               withPortType:outputPort.typeInfo.type
                                          preferPortSubtype:outputPort.typeInfo.subtype] newUniqueInstance];
      if (!outputPatch.instance) {
        DECReportMustFix(@"Unable to find appropriate %@ patch for port: %@", DEPatchPrototypeGroupOutput, outputPort);
        return {};
      }
      // Name the output patch to match the port name
      if (outputPort.name.length > 0) {
        outputPatch.instance = [outputPatch.instance modelByChangingName:outputPort.name];
      }
      CGFloat outputPortOwnerWidth = kDEPatchDefaultMaxWidth;
      if (patchLayouts) {
        if (auto patchLayout = patchLayouts[outputPortOwner.identifier]) {
          outputPortOwnerWidth = patchLayout.patchLayoutInformation.size.width + kDEPatchSpacing;
        }
      }
      {
        CGPoint position = outputPortOwner.editorData.position;
        position.x += outputPortOwnerWidth;
        outputPatch.instance = [outputPatch.instance modelWithPosition:convertPointToPatchGroup(position, patchRect)];
      }
      [updatedSubpatches addObject:outputPatch.instance];
    }

    // Connect the instance's output port to the original connection in the root
    [newConnectionsOutside
      addObject:[DEConnectionModel modelWithFromPortIdentifier:mainToInstanceIdentifierMap(outputPort.identifier)
                                             ofPatchIdentifier:instanceIdentifier
                                              toPortIdentifier:connection.toPort
                                             ofPatchIdentifier:connection.toPatch]];

    // If the output port was already created, then nothing to do for this
    if (outputSourcePortIdentifierToSourcePort[@(sourcePortIdentifier)]) {
      continue;
    }

    // Connect the output port of the internal patch to the input of the output port patch
    [internalConnections
      addObject:[DEConnectionModel
                  modelWithFromPortIdentifier:connection.fromPort
                            ofPatchIdentifier:connection.fromPatch
                             toPortIdentifier:[outputPatch.instance inputPortIDForTag:DESplitterPortTagInput]
                            ofPatchIdentifier:outputPatch.instance.identifier]];
    [internalConnections
      addObject:[DEConnectionModel
                  modelWithFromPortIdentifier:[outputPatch.instance outputPortIDForTag:DESplitterPortTagResult]
                            ofPatchIdentifier:outputPatch.instance.identifier
                             toPortIdentifier:outputPort.identifier
                            ofPatchIdentifier:mainIdentifier]];
    outputSourcePortIdentifierToSourcePort[@(sourcePortIdentifier)] = outputPort;
    [newOutputPorts addObject:outputPort];
  }

  return {
    .updatedSubpatches = [updatedSubpatches copy],
    .newPorts = [newOutputPorts copy],
    .outsideConnections = [newConnectionsOutside copy],
    .insideConnections = [internalConnections copy],
  };
}

/// This method gets all the layers that are being used as a port value but are not part of the component itself.
/// We collect all of them and their Origin (Patch & Port) to later create the proper inputs to wire.
static diamond::map_queue<DEIdentifier, DEPatchPortPair> _layersUsedButNotInComponent(
  NSArray<DEPatchInstance *> *patches, DEPatchContainer *container, DIdentifierDictionary<DEValue *> *portValues)
{
  NSSet<NSNumber *> *layerIdentifiers = [NSSet setWithArray:[[patches filter:^BOOL(DEPatchInstance *_Nonnull obj) {
                                                 return obj.isLayer;
                                               }] map:^id _Nullable(DEPatchInstance *_Nonnull obj) {
                                                 return @(obj.identifier);
                                               }]];

  __block diamond::map_queue<DEIdentifier, DEPatchPortPair> layersMap;

  // Iterate through all ports that have a layer, that is not part of the component.
  for (DEPatchInstance *instance in patches) {
    [container
           enumerateLayerPorts:^(const DEIdentifier layerID, DEPortModel *_Nonnull port) {
             if (![layerIdentifiers containsObject:@(layerID)]) {
               layersMap.push(layerID, {.patch = instance, .port = port});
             }
           }
                  fromInstance:instance
      withStaticValueReference:portValues];
  } // end patches loop.

  return layersMap;
}

static DEPortModel *_layerPortModelFromInstance(DEPatchInstance *layerInstance)
{
  DEValueSubtype subtype = {.unstructuredSubtype = DEValueSubtypeUnstructured::LayerID};
  DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::UNSTRUCTURED subtype:subtype];
  return [[DEPortModel alloc] initWithName:layerInstance.name
                                identifier:DEIdentifierCreate()
                                       tag:DEIdentifierCreate()
                                  typeInfo:typeInfo
                              defaultValue:[DEValue valueWithUnstructured:@0] // Make the default value "None" layer.
                                editorData:[[DEPortEditorData defaultEditorData] withCategory:@"Outside Layers"]
                              loopBehavior:DEPortLoopBehavior::InputLoop
                             virtualPortID:DEIdentifierInvalid];
}

static DELibraryInstance _createInputPatchFromPort(DEPortModel *inputPort,
                                                   NSArray<DEPatchInstance *> *patchesConnected,
                                                   DEPatchLibrary *patchLibrary,
                                                   const CGRect &patchRect)
{
  DELibraryInstance inputPatch;

  // Make a group input matching the port on the inside of the patch
  inputPatch = [[patchLibrary variantPatchForPrototype:DEPatchPrototypeGroupInput
                                          withPortType:inputPort.typeInfo.type
                                     preferPortSubtype:inputPort.typeInfo.subtype] newUniqueInstance];
  if (!inputPatch.instance) {
    DECReportMustFix(@"Unable to find appropriate %@ patch for port: %@", DEPatchPrototypeGroupInput, inputPort);
    return {};
  }
  // Name the input patch to match the port name
  if (inputPort.name.length > 0) {
    inputPatch.instance = [inputPatch.instance modelByChangingName:inputPort.name];
  }

  // determine positioning for this input patch
  CGFloat minX = CGFLOAT_MAX;
  CGFloat minY = CGFLOAT_MAX;
  for (DEPatchInstance *inputPortToPatch in patchesConnected) {
    if (inputPortToPatch.editorData.position.x < minX) {
      minX = inputPortToPatch.editorData.position.x;
    }
    if (inputPortToPatch.editorData.position.y < minY) {
      minY = inputPortToPatch.editorData.position.y;
    }
  }

  const CGPoint position = convertPointToPatchGroup(CGPointMake(minX + kDEInputPatchOffset, minY), patchRect);
  inputPatch.instance = [inputPatch.instance modelWithPosition:position];
  return inputPatch;
}

static DELocalComponentConnectionsResult
createInboundPortsForUsedLayersOutsideTheComponent(DEPatchContainer *root,
                                                   NSArray<DEPatchInstance *> *patches,
                                                   const DEIdentifier mainIdentifier,
                                                   const DEIdentifierMap mainToInstanceIdentifierMap,
                                                   DIdentifierDictionary<DEValue *> *portValues,
                                                   DEPatchLibrary *patchLibrary,
                                                   const CGRect &patchRect)
{
  NSMutableArray<DEPortModel *> *newInputPorts = [NSMutableArray array];
  NSMutableArray<DEPatchInstance *> *updatedSubpatches = [NSMutableArray array];
  NSMutableArray<DEConnectionModel *> *internalConnections = [NSMutableArray array];
  DIdentifierDictionary<DEValue *> *valuesToAdd = [DIdentifierDictionary new];

  auto layersPatchPortMap = _layersUsedButNotInComponent(patches, root, portValues);

  // The overall algorithm is:
  // - Create a Layer Port with the Layer Instance Name.
  // - Create its Input (purple) Patch.
  // - Connect everything:
  // -- Wire the purple patch to the Component.
  // -- Wire the purple patch to all its corresponding layer inputs.
  for (auto const &[layerID, patchPortPairs] : layersPatchPortMap) {
    auto layerInstance = [root.patchGraph findPatchWithIdentifier:layerID];
    auto inputPort = _layerPortModelFromInstance(layerInstance);

    valuesToAdd = [DIdentifierDictionary newWithSingleValue:[DEValue valueWithUnstructured:@(layerID)]
                                              forIdentifier:mainToInstanceIdentifierMap(inputPort.identifier)];

    // Ensure port has a valid name
    inputPort = [inputPort modelWithDefaultInputNameIfBlank];

    NSArray<DEPatchInstance *> *patchesConnected =
      diamond::NSArrayWriter(patchPortPairs, [](const DEPatchPortPair patchPortPair) { return patchPortPair.patch; });

    auto inputPatch = _createInputPatchFromPort(inputPort, patchesConnected, patchLibrary, patchRect);

    // Connect the component input port to the input port patch
    [internalConnections
      addObject:[DEConnectionModel
                  modelWithFromPortIdentifier:inputPort.identifier
                            ofPatchIdentifier:mainIdentifier
                             toPortIdentifier:[inputPatch.instance inputPortIDForTag:DESplitterPortTagInput]
                            ofPatchIdentifier:inputPatch.instance.identifier]];

    // Connect the input port patch to all its layer inputs.
    for (const DEPatchPortPair &patchPortPair : patchPortPairs) {
      [internalConnections
        addObject:[DEConnectionModel
                    modelWithFromPortIdentifier:[inputPatch.instance outputPortIDForTag:DESplitterPortTagResult]
                              ofPatchIdentifier:inputPatch.instance.identifier
                               toPortIdentifier:patchPortPair.port.identifier
                              ofPatchIdentifier:patchPortPair.patch.identifier]];
    }

    [newInputPorts addObject:inputPort];
    [updatedSubpatches addObject:inputPatch.instance];
  }

  return {
    .updatedSubpatches = [updatedSubpatches copy],
    .newPorts = [newInputPorts copy],
    .insideConnections = [internalConnections copy],
    .valuesToAdd = valuesToAdd,
  };
}

struct DEBasicPortsPublishingResult {
  DEComponent *updatedComponent = nil;
  DIdentifierDictionary<DEValue *> *previousStaticValuesForPublishedPorts = nil;
};

+ (DEBasicPortsPublishingResult)
  _publishBasicComponentPortsOnComponent:(DEComponent *)newComponent
                           changedValues:(NSDictionary<NSNumber *, DEValue *> *)changedValues
                        baseStaticValues:(NSDictionary<NSNumber *, DEValue *> *)baseStaticValues
                            patchLibrary:(DEPatchLibrary *)patchLibrary
                       connectionManager:(DEEditorConnectionManager *)connectionManager
                           bindingsState:(DEPortBindingsState *)bindingsState
                patchPrototypeNameLookup:(DEPatchPrototypeNameLookup *)patchPrototypeNameLookup
{
  // There should only be one outermost group after creating the new component. No more no less.
  if (newComponent.layerHierarchy.root.sublayers.count != 1) {
    DEReportMustFix(@"Trying to publish basic component ports on a component that has %@ layers and should only have 1",
                    @(newComponent.layerHierarchy.root.sublayers.count));
    return {
      .updatedComponent = newComponent,
    };
  }

  if (connectionManager == nil) {
    DEReportMustFix(@"A connection manager is unfortunately required");
    return {
      .updatedComponent = newComponent,
    };
  }

  const DEIdentifier outerGroupID = [newComponent.layerHierarchy.root.sublayers objectAtIndex:0].identifier;
  DEPatchInstance *outerGroup = [newComponent findPatchWithIdentifier:outerGroupID];
  DEReportMustFixIfNil(outerGroup, @"Patch with id:%llu not found", outerGroupID);

  // Ports to auto-publish, if not already bound.
  // Note: not all reusable containers have all 4 ports (e.g. ReflectiveContainer/Element lack PositionType),
  // so we filter to only those that actually exist on the outer container.
  NSArray<NSNumber *> *toPublish = @[
    @(DELayerPortTag::Enable),
    @(DELayerPortTag::Position),
    @(DELayerPortTag::PositionType),
    @(DELayerPortTag::Anchor)
  ];

  // Filter out any ports that have existing bindings for that tag that we will persist.
  const auto existingBindings = [bindingsState bindingsForLayerPatch:outerGroupID];
  toPublish = [toPublish filter:^BOOL(NSNumber *obj) {
    DEIdentifier portTagToPublish = obj.deIdentifierValue;
    // Must exist on the outer container.
    if ([outerGroup findInputPortWithTag:portTagToPublish] == nil) {
      return NO;
    }
    return [existingBindings de_firstObjectPassingTest:^BOOL(DEPortBindingModel *binding, NSUInteger idx, BOOL *stop) {
             return binding.layerPort.tag == portTagToPublish;
           }] == nil;
  }];

  NSArray<NSNumber *> *excludePublishPortDefaultValueOverride = @[ @(DELayerPortTag::Position) ];

  DEInsertionModel *newComponentInsertionModel = [DEInsertionModel modelWithPatch:newComponent
                                                                           values:changedValues
                                                              focusAfterInsertion:[DEEditorFocus graph]];

  // This along with a counter gives the index of the port that has just been published
  NSUInteger numInputsBeforePublishing = newComponent.inputs.count;
  NSUInteger counter = 0;
  // Publishes the specified ports for the component to start out with (right now the anchor point, position and whether it is enabled

  DIdentifierMutableDictionary<DEValue *> *previousStaticValuesForPublishedPorts = [DIdentifierMutableDictionary new];

  // Insert bindings at top-left of the existing patches.
  const CGRect patchRect = [DEPatchInstance boundsOfPatches:newComponent.patchGraph.patches];
  CGPoint inputInsertionPoint = CGPointMake(patchRect.origin.x - kDEPatchWidthPlaceholder, patchRect.origin.y);

  for (NSNumber *port in toPublish) {
    DEPortModel *desiredPort = [outerGroup findInputPortWithTag:port.deIdentifierValue];
    if (desiredPort == nil) {
      continue;
    }

    DEValue *_Nullable currentStaticValue =
      changedValues[@(desiredPort.identifier)] ?: baseStaticValues[@(desiredPort.identifier)];

    // Here we decide if the default value of the new port should be set to the current value or not. Either way,
    // we make sure to take the current value and set it on the instance's input
    DEValue *moreSpecificDefaultValue = nil;
    if (![excludePublishPortDefaultValueOverride containsObject:port]) {
      moreSpecificDefaultValue = currentStaticValue;
    }

    DEInsertionModel *const publishedModel = [newComponentInsertionModel bindAndPublishPort:desiredPort
                                                                               bindingLayer:outerGroup
                                                                       changeDefaultValueTo:moreSpecificDefaultValue
                                                                           atInsertionPoint:inputInsertionPoint
                                                                              bindingsState:bindingsState
                                                                          connectionManager:connectionManager
                                                                               patchLibrary:patchLibrary
                                                                   patchPrototypeNameLookup:patchPrototypeNameLookup];
    if (!publishedModel) {
      continue;
    }
    newComponentInsertionModel = publishedModel;

    DEPortModel *tagPort = [[newComponentInsertionModel.patch.inputs
      objectAtIndex:(counter + numInputsBeforePublishing)] modelWithTag:[port intValue]];

    if (currentStaticValue) {
      previousStaticValuesForPublishedPorts[tagPort.identifier] = currentStaticValue;
    }

    NSMutableArray<DEPortModel *> *currentInputs = [[newComponentInsertionModel.patch.inputs
      subarrayWithRange:NSMakeRange(0, newComponentInsertionModel.patch.inputs.count - 1)] mutableCopy];
    [currentInputs insertObject:tagPort atIndex:counter];
    newComponentInsertionModel = [newComponentInsertionModel
      insertionModelWithPatch:[newComponentInsertionModel.patch modelWithInputs:currentInputs]];

    inputInsertionPoint.y += kDEPatchHeightPlaceholder;
    counter++;
  }

  // Get the new instance from the component creation insertion model
  return {.updatedComponent = newComponentInsertionModel.patch,
          .previousStaticValuesForPublishedPorts = previousStaticValuesForPublishedPorts.immutableCopy};
}

// Builds a dictionary mapping ports to their rankings which can be used later to order connections that use those ports.
static NSDictionary<NSNumber *, DEPortRankModel *> *
rankPorts(DEPatchContainer *root, NSArray<DEConnectionModel *> *connections, BOOL useToPort)
{
  NSMutableDictionary<NSNumber *, DEPortRankModel *> *portRankings = [NSMutableDictionary new];

  [connections enumerateObjectsUsingBlock:^(DEConnectionModel *connection, NSUInteger idx, BOOL *stop) {
    DEPatchInstance *patch = [root findPatchWithIdentifier:useToPort ? connection.toPatch : connection.fromPatch];

    NSArray<DEPortModel *> *ports = useToPort ? patch.inputs : patch.outputs;
    DEIdentifier portIdentifier = useToPort ? connection.toPort : connection.fromPort;

    // NOTE: NSNotFound shouldn't happen, but it is okay, since we just use this value for ranking, so not found would
    // be ranked last.
    NSUInteger portIndex =
      [ports indexOfObjectPassingTest:^BOOL(DEPortModel *port, NSUInteger portIdx, BOOL *portStop) {
        return port.identifier == portIdentifier;
      }];

    portRankings[@(portIdentifier)] = [[DEPortRankModel alloc] initWithPatchIdentifier:patch.identifier
                                                                         patchPosition:patch.editorData.position
                                                                             portIndex:portIndex];
  }];

  return portRankings;
}

// Sorts the connections based on the order of their target ports. See inside for ranking.
static NSArray<DEConnectionModel *> *
sortConnections(NSArray<DEConnectionModel *> *connections, DEPatchContainer *root, BOOL useToPort)
{
  NSDictionary<NSNumber *, DEPortRankModel *> *portRankings = rankPorts(root, connections, useToPort);

  return [connections
    sortedArrayUsingComparator:^NSComparisonResult(DEConnectionModel *connectionA, DEConnectionModel *connectionB) {
      DEPortRankModel *rankingA = portRankings[@(useToPort ? connectionA.toPort : connectionA.fromPort)];
      DEPortRankModel *rankingB = portRankings[@(useToPort ? connectionB.toPort : connectionB.fromPort)];

      CGPoint patchPositionA = rankingA.patchPosition;
      CGPoint patchPositionB = rankingB.patchPosition;

      // Patch Y position, higher (visually) in the graph should be preferred.
      if (patchPositionA.y > patchPositionB.y) {
        return NSOrderedDescending;
      } else if (patchPositionA.y < patchPositionB.y) {
        return NSOrderedAscending;
      }

      // Patch X position, closer to the component patches should be preferred.
      if (patchPositionA.x > patchPositionB.x) {
        return useToPort ? NSOrderedDescending : NSOrderedAscending;
      } else if (patchPositionA.x < patchPositionB.x) {
        return useToPort ? NSOrderedAscending : NSOrderedDescending;
      }

      // If the same position, we want ports from the same patch together, so just sort arbitrarily on
      // patch identifier.
      DEIdentifier patchIdentifierA = rankingA.patchIdentifier;
      DEIdentifier patchIdentifierB = rankingB.patchIdentifier;
      if (patchIdentifierA < patchIdentifierB) {
        return NSOrderedDescending;
      } else {
        return NSOrderedAscending;
      }

      // Same patch, so order by port index, higher up in the patch should be preferred.
      NSUInteger portIndexA = rankingA.portIndex;
      NSUInteger portIndexB = rankingB.portIndex;
      if (portIndexA > portIndexB) {
        return NSOrderedDescending;
      } else if (portIndexA < portIndexB) {
        return NSOrderedAscending;
      } else {
        return NSOrderedSame;
      }
    }];
}

- (nullable DEInsertionModel *)bindAndPublishPort:(DEPortModel *)bindingPort
                                     bindingLayer:(DEPatchInstance *)bindingLayer
                             changeDefaultValueTo:(nullable DEValue *)defaultValue
                                 atInsertionPoint:(CGPoint)insertionPoint
                                    bindingsState:(DEPortBindingsState *)bindingsState
                                connectionManager:(DEEditorConnectionManager *)connectionManager
                                     patchLibrary:(DEPatchLibrary *)patchLibrary
                         patchPrototypeNameLookup:(DEPatchPrototypeNameLookup *)patchPrototypeNameLookup
{
  DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:bindingPort
                                                                                   patch:bindingLayer
                                                                               component:NSNotFound
                                                                       portBindingsState:bindingsState
                                                                   currentInsertionModel:self
                                                                             canvasState:nil];

  DEInsertionModel *result = [connectionManager createBindingWithIntent:intent
                                                               position:insertionPoint
                                                           patchLibrary:patchLibrary];

  NSNumber *lastAddedPatch = result.focus.selectedPatches.lastObject;
  DEPatchInstance *addedCombinerBinding = [result.patch findPatchWithIdentifier:lastAddedPatch.deIdentifierValue];
  DEPortModel *addedCombinerBindingInput = [addedCombinerBinding valuePortForBindingPatchOrCombiner];

  if (!lastAddedPatch || !addedCombinerBinding || !addedCombinerBindingInput) {
    DEReportMustFixIfNil(lastAddedPatch, @"Last added patch cannot be determined.");
    DEReportMustFixIfNil(addedCombinerBinding, @"Binding patch can't be found.");
    DEReportMustFixIfNil(addedCombinerBindingInput, @"Binding port can't be found.");
    return nil;
  }

  // Publish the port on this combiner binding

  // Insert published port to left of binding
  CGPoint publishInsertionPoint = insertionPoint;
  publishInsertionPoint.x -= kDEPatchWidthPlaceholder;

  return [result publishPort:addedCombinerBindingInput.identifier
                     onPatch:addedCombinerBinding.identifier
            atInsertionPoint:publishInsertionPoint
                 changeTagTo:DEIdentifierInvalid
        changeDefaultValueTo:defaultValue
                  nameLookup:patchPrototypeNameLookup
               bindingsState:bindingsState
                patchLibrary:patchLibrary];
}

static DEInsertionModel *_replaceInputConnectionsWithLayerBindings(DEInsertionModel *im,
                                                                   DEPatchInstance *instance,
                                                                   DEPortBindingsState *bindingsState,
                                                                   DEEditorConnectionManager *connectionManager,
                                                                   DEPatchLibrary *patchLibrary)
{
  DEInsertionModel *insertionModel = im;
  // Add bindings to component layer
  for (DEPortModel *input in instance.inputs) {
    // Find any connection into this port
    DEConnectionModel *inConnection = [insertionModel.patch findConnectionToInputPort:input.identifier];
    if (!inConnection) {
      continue;
    }

    DEPatchInstance *fromPatch = [insertionModel.patch findPatchWithIdentifier:inConnection.fromPatch];
    if (!fromPatch || ![fromPatch isLayerBindingOrCombiner] || ![fromPatch isHiddenVecBindingPatch]) {
      const CGPoint absolute = scaleContentPointToGraph(fromPatch.editorData.position);
      const CGPoint absoluteOffset = CGPointMake(absolute.x + sizeForPatchModel(fromPatch).width + 5, absolute.y + 1);
      const CGPoint fromPosition = scaleGraphPointToContent(absoluteOffset);

      DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:input
                                                                                       patch:instance
                                                                                   component:NSNotFound
                                                                           portBindingsState:bindingsState
                                                                       currentInsertionModel:insertionModel
                                                                                 canvasState:nil];

      // Specify what to connect to rather than using focus
      intent.connectToPort = inConnection.fromPort;
      intent.connectToPatch = inConnection.fromPatch;

      insertionModel =
        [connectionManager createBindingWithIntent:intent
                                          position:CGPointMake(floor(fromPosition.x), floor(fromPosition.y))
                                      patchLibrary:patchLibrary];
    }
  }

  return insertionModel;
}

static DEInsertionModel *_replaceOutputConnectionsWithLayerBindings(DEInsertionModel *im, DEPatchInstance *instance)
{
  DEInsertionModel *insertionModel = im;
  // Add output bindings to component layer
  for (DEPortModel *output in instance.outputs) {
    NSArray<DEConnectionModel *> *outConnections =
      [insertionModel.patch findConnectionsFromOutputPort:output.identifier];
    if (outConnections.count == 0) {
      continue;
    }

    for (DEConnectionModel *conn in outConnections) {
      DEPatchInstance *toPatch = [insertionModel.patch findPatchWithIdentifier:conn.toPatch];
      DEPatchInstance *fromPatch = [insertionModel.patch findPatchWithIdentifier:conn.fromPatch];
      if (!fromPatch) {
        DECReportMustFix(@"Could not find the source patch %llu for an output binding.", conn.fromPatch);
        continue;
      }

      const CGPoint absolute = scaleContentPointToGraph(toPatch.editorData.position);
      const CGPoint absoluteOffset = CGPointMake(absolute.x - sizeForPatchModel(fromPatch).width + 5, absolute.y);
      const CGPoint fromPosition = scaleGraphPointToContent(absoluteOffset);

      insertionModel = [insertionModel addOutputBindingForLayerPort:output
                                                       onLayerPatch:fromPatch
                                                   atInsertionPoint:fromPosition
                                                      connectToPort:conn.toPort
                                                              patch:conn.toPatch];
    }
  }
  return insertionModel;
}

static DEInsertionModel *_replaceConnectionsWithLayerBindings(DEInsertionModel *im,
                                                              DEPatchInstance *instance,
                                                              DEPortBindingsState *bindingsState,
                                                              DEEditorConnectionManager *connectionManager,
                                                              DEPatchLibrary *patchLibrary)
{
  // This is only needed for layer components.
  if (!instance.isLayer) {
    return im;
  }
  DEInsertionModel *insertionModel = im;
  insertionModel =
    _replaceInputConnectionsWithLayerBindings(insertionModel, instance, bindingsState, connectionManager, patchLibrary);
  insertionModel = _replaceOutputConnectionsWithLayerBindings(insertionModel, instance);
  return insertionModel;
}

// Helper function to duplicate a port
NS_INLINE DEPortModel *duplicatePort(DEPortModel *port, DETypeInfo *typeInfo, NSString *name, DEIdentifier tag)
{
  return [[DEPortModel alloc] initWithName:name
                                identifier:DEIdentifierCreate()
                                       tag:tag
                                  typeInfo:typeInfo
                              defaultValue:port.defaultValue
                                editorData:port.editorData
                              loopBehavior:DEPortLoopBehavior::InputLoop
                             virtualPortID:DEIdentifierInvalid];
}

NS_INLINE CGPoint convertPointToPatchGroup(CGPoint point, CGRect patchGroupRect)
{
  point.x -= patchGroupRect.origin.x + patchGroupRect.size.width / 2;
  point.y -= patchGroupRect.origin.y + patchGroupRect.size.height / 2;
  return point;
}

static BOOL isNameADup(NSString *const baseName, NSString *const nameToCheck)
{
  auto range = [nameToCheck rangeOfString:@" Copy"];
  // means it doesn't contain Copy
  if (range.location == NSNotFound || (range.location + range.length) > nameToCheck.length) {
    return NO;
  }

  // This means that we should check if there's a number after the word "Copy"
  if ((range.location + range.length) < nameToCheck.length) {
    NSString *numericPart = [nameToCheck substringFromIndex:range.location + range.length];

    NSScanner *sc = [NSScanner scannerWithString:numericPart];
    NSInteger copyNum = 0;
    // If it's not a valid integer value return NO
    if (![sc scanInteger:&copyNum]) {
      return NO;
    }

    // If scanner is not at end, means there was a valid number but also trailing non-numeric characters which means this was manually renamed.
    if (![sc isAtEnd]) {
      return NO;
    }
  }

  // If we reach this point, it means we have something like:
  // 1) #NAME Copy
  // 2) #NAME Copy #NUM
  // And now we just need to check that #NAME is the same as the base name

  NSString *name = [nameToCheck substringToIndex:range.location];
  return [name isEqualToString:baseName];
}

// Returns an updated instance with the new name if possible, otherwise just returns nil.
static DEPatchInstance *_Nullable _updateInstanceNameFromMain(DEPatchInstance *instance,
                                                              NSString *prevName,
                                                              NSString *newName)
{
  // If the instance name is not exactly as the previous name or with the "Copy #NUM" suffix we don't change its name.
  if (!([instance.name isEqualToString:prevName] || isNameADup(prevName, instance.name))) {
    return nil;
  }

  auto instanceName = [instance.name stringByReplacingOccurrencesOfString:prevName withString:newName];

  return [instance modelByChangingName:instanceName];
}

+ (nullable instancetype)renameLocalComponent:(DEComponent *)component
                                inComposition:(DEComposition *)composition
                                     withName:(NSString *)name
{
  // Renaming a component renames all its instances too as long as the instances keep in their name the original name as a substring.
  // In order to do that we need to find all instances of the component in both the root and local components
  // And then proceed to rename them and send everything into one (transaction) Insertion Model.

  // Don't allow renaming a component to an empty name (or just spaces)
  if (!name.hasContentOtherThanWhitespaces) {
    return nil;
  }

  // no-op if it's the same name.
  if ([component.name isEqualToString:name]) {
    return nil;
  }

  NSString *prevName = component.name;
  // Create an insertion model for the root
  DEInsertionModel *rootIM = [DEInsertionModel modelWithPatch:composition.root];

  // Find all instances of the component (inside root) and rename them accordingly.
  auto *rootInstances =
    [composition.root.patchGraph findAllInstancesOfMainComponentReference:component.componentReference];
  for (DEPatchInstance *instance in rootInstances) {
    if (auto updatedInstance = _updateInstanceNameFromMain(instance, prevName, name)) {
      rootIM = [rootIM modelByUpdatingSubpatch:updatedInstance];
    }
  }

  NSMutableDictionary<NSString *, DEComponent *> *changedComponents = [NSMutableDictionary dictionary];
  // Find all instances of the component (inside other components) and rename them accordingly.
  for (DEComponent *localComp in composition.documentComponents) {
    auto *instances = [localComp.patchGraph findAllInstancesOfMainComponentReference:component.componentReference];
    if (instances.count) {
      DEInsertionModel *im = [DEInsertionModel modelWithPatch:localComp];
      for (DEPatchInstance *instance in instances) {
        if (auto updatedInstance = _updateInstanceNameFromMain(instance, prevName, name)) {
          im = [im modelByUpdatingSubpatch:updatedInstance];
        }
      }
      changedComponents[im.patch.prototype] = im.patch;
    }
  }

  // Update the name of the main component
  auto updatedMainComponent = [component modelByChangingName:name];
  changedComponents[component.prototype] = updatedMainComponent;

  // At the end collect everything into one insertion model
  rootIM = [rootIM insertionModelWithChangedComponents:[changedComponents copy]];

  return rootIM;
}

@end
