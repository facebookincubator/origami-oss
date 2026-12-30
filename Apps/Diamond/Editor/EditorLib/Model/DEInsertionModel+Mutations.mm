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

#import "DEInsertionModel+Mutations.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEGraphComponentLayoutQueries.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchContainer+ValuesForMovingLayers.h>
#import <EditorLib/DEPatchEditorView.h>
#import <EditorLib/DEPatchLayoutInformation.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+MutationsWithLibrary.h>
#import <EditorLib/DEPatchView+Utils.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEModel.h>
#import <Log/DLog.h>
#import <Model/DComponentReference+Mutations.h>
#import <Model/DEBuiltinInstance+Creation.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentAndValues+Utils.h>
#import <Model/DEComponentUpgradeResult.h>
#import <Model/DEComponentUpgradeUtils.h>
#import <Model/DEComposition.h>
#import <Model/DEComposition+GlobalVariables.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DEGlobalBroadcasterToReceiversState.h>
#import <Model/DEGlobalVariableSyncer.h>
#import <Model/DEIdentifier.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchContainer+Selection.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchEditorData+Utils.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchInstance+JS.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DETypeInfo.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue+DefaultValue.h>
#import <Model/DEValueFormatter.h>
#import <Model/DEValueType.h>
#import <Model/DEWirelessBroadcastState.h>
#import <Model/DEWirelessReceiverOrigin+GlobalVariables.h>
#import <Model/DIdentifierMutableDictionary.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSError+DEAdditions.h>
#import <diamond/core/gated_defines.h>
#import <diamond/foundation/builtins.h>
#import <diamond/foundation/layer_ports.h>
#import <diamond/foundation/types.h>

#import "DEEditorControllerInterface.h"
#import "DEInsertionModel+BindingMutations.h"
#import "DEInsertionModel+ConnectionMutations.h"
#import "DEInsertionModel+LayerArrangementMutations.h"
#import "DEInsertionModel+LayerGroupingMutations.h"
#import "DEInsertionModel+LocalComponents.h"
#import "DEInsertionModel+UpgradePatches.h"
#import "DEPatchContainer+ComponentMutations.h"
#import "DEPatchLibrary.h"
#import "DEStyle.h"

static CGFloat const kDELongPressPatchWidth = 18;
static CGFloat const kDEDoubleTapPatchWidth = 20;

static CGPoint bindingLocationForInsertion(CGPoint insertionPoint)
{
  return {insertionPoint.x + 32, insertionPoint.y};
}

static NSString *_Nullable DEJavaScriptSourceForPatch(DEPatchInstance *patchInstance,
                                                      NSDictionary<NSNumber *, DEValue *> *_Nullable portValues,
                                                      DEResourceManager *_Nullable resourceManager)
{
  if (!patchInstance.isJavaScript || resourceManager == nil) {
    return nil;
  }

  DEValueSubtype subtype = {.raw = diamond::engine::SubtypeGeneric};
  DETypeInfo *scriptTypeInfo = [DETypeInfo typeInfoWithType:DEValueType::SCRIPT subtype:subtype];
  DEPortModel *scriptPort = [patchInstance firstInputPortWithTypeInfo:scriptTypeInfo];
  if (!scriptPort) {
    return nil;
  }

  DEValue *scriptValue = portValues[@(scriptPort.identifier)];
  if (!scriptValue || scriptValue.opaqueValue == DEOpaqueInvalid) {
    return nil;
  }

  DEResourceInfo *resourceInfo = [resourceManager resourceInfoForOpaque:scriptValue.opaqueValue];
  NSURL *fileURL = [resourceInfo URLForType:DEResourceInfoURLTypeFile];
  NSString *script = nil;
  if (fileURL) {
    NSError *readError = nil;
    script = [NSString stringWithContentsOfURL:fileURL encoding:NSUTF8StringEncoding error:&readError];
    if (!script) {
      DECReportWarning(@"Failed to read JavaScript resource %@. Error:%@", fileURL, readError.localizedDescription);
    }
  }

  if (!script) {
    NSString *extension = fileURL.pathExtension;
    if (extension.length == 0) {
      extension = resourceInfo.name.pathExtension;
    }
    if (extension.length == 0) {
      extension = @"js";
    }
    NSData *cachedData = [resourceManager readDataFromCacheForID:scriptValue.opaqueValue extension:extension];
    if (cachedData) {
      script = [[NSString alloc] initWithData:cachedData encoding:NSUTF8StringEncoding];
    }
  }

  return script;
}

@implementation DEInsertionModel (Mutations)

- (nullable DEInsertionModel *)publishPort:(DEIdentifier)publishPortId
                                   onPatch:(DEIdentifier)publishPortOwner
                          atInsertionPoint:(CGPoint)insertionPoint
                               changeTagTo:(DEIdentifier)publishedPortOverrideTag
                      changeDefaultValueTo:(nullable DEValue *)defaultValue
                                nameLookup:(DEPatchPrototypeNameLookup *)lookup
                             bindingsState:(DEPortBindingsState *)bindingsState
                              patchLibrary:(DEPatchLibrary *)patchLibrary
{
  __block DEInsertionModel *_Nullable resultModel = nil;
  [self.patch findPortIdentifier:publishPortId
                       withBlock:^(DEPortModel *foundPort, DEPatchInstance *foundPatch, BOOL isInput, NSUInteger idx) {
                         if (!foundPort) {
                           return;
                         }

                         DEConnectionModel *existingConnection =
                           [self.patch findConnectionToInputPort:foundPort.identifier];
                         if (existingConnection) {
                           return;
                         }

                         NSString *name = [lookup nameForPublishingPort:foundPort
                                                                onPatch:foundPatch
                                                              container:self.patch
                                                                isInput:isInput];

                         DEPatchContainer *newParent = self.patch;

                         DEPortModel *parentPort = nil;
                         DEBuiltinInstance *splitter = nil;

                         DEIdentifier tag = publishedPortOverrideTag;
                         if (tag == DEIdentifierInvalid) {
                           tag = DEIdentifierCreate();
                           if ([foundPatch isLayerBindingOrCombiner]) {
                             if (DEConnectionModel *connectionFromBinding =
                                   [newParent findConnectionsFromOutputPort:foundPatch.firstOutputPortID].firstObject) {
                               DEPortBindingModel *bindingModelForPort =
                                 [bindingsState bindingForLayerPort:connectionFromBinding.toPort
                                                            onPatch:connectionFromBinding.toPatch];
                               // If we are publishing a port from a binding to a layer we should use the same tag as the layer
                               tag = bindingModelForPort.layerPort.tag;
                             } else {
                               DECReportMustFix(@"Connection is nil and not handled, please fix this.");
                             }
                           }
                         }
                         while (![newParent isPortTagUnique:tag isInput:isInput]) {
                           tag = DEIdentifierCreate();
                         }

                         newParent = [newParent modelByPublishingPort:foundPort
                                                      publishingPatch:foundPatch
                                                     defaultPortValue:defaultValue ?: foundPort.defaultValue
                                                    publishedPortName:name
                                                     publishedPortTag:tag
                                                           atPosition:insertionPoint
                                                              isInput:isInput
                                               componentPublishedPort:&parentPort
                                               publishedSplitterPatch:&splitter];

                         // Begin building up result model.
                         resultModel = [self insertionModelWithFocus:[DEEditorFocus graphPatch:splitter.identifier]];

                         resultModel = [resultModel insertionModelWithPatch:newParent];
                       }];
  return resultModel;
}

- (DEInsertionModel *)addOutputBindingForLayerPort:(DEPortModel *)layerPort
                                      onLayerPatch:(DEPatchInstance *)layerPatch
                                  atInsertionPoint:(CGPoint)insertionPoint
                                         withFocus:(nullable DEEditorFocus *)focus
{
  DEIdentifier outputConnectionPatchId = DEIdentifierInvalid;
  DEIdentifier outputConnectionPortId = DEIdentifierInvalid;
  if (focus.target == DEEditorFocusTargetInputPortDot) {
    // Set output connection port and patch so that we automatically connect the focused input to the output on the
    // layer port.
    outputConnectionPortId = focus.selectedPort;
    outputConnectionPatchId = focus.selectedPatch;
  }

  DEBuiltinInstance *prototype = [DEBuiltinInstance layerOutputPatchForPort:layerPort
                                                               onLayerPatch:layerPatch
                                                                   position:insertionPoint];

  return [self _addOutputBindingForLayerPort:layerPort.identifier
                                onLayerPatch:layerPatch.identifier
                      andConnectOutputToPort:outputConnectionPortId
                                     ofPatch:outputConnectionPatchId
                                   prototype:prototype];
}

- (DEInsertionModel *)addOutputBindingForLayerPort:(DEPortModel *)layerPort
                                      onLayerPatch:(DEPatchInstance *)layerPatch
                                  atInsertionPoint:(CGPoint)insertionPoint
                                     connectToPort:(DEIdentifier)port
                                             patch:(DEIdentifier)patch
{
  DEBuiltinInstance *prototype = [DEBuiltinInstance layerOutputPatchForPort:layerPort
                                                               onLayerPatch:layerPatch
                                                                   position:insertionPoint];

  return [self _addOutputBindingForLayerPort:layerPort.identifier
                                onLayerPatch:layerPatch.identifier
                      andConnectOutputToPort:port
                                     ofPatch:patch
                                   prototype:prototype];
}

- (DEInsertionModel *)_addOutputBindingForLayerPort:(DEIdentifier)portId
                                       onLayerPatch:(DEIdentifier)patchId
                             andConnectOutputToPort:(DEIdentifier)connectToPortId
                                            ofPatch:(DEIdentifier)connectToPatchId
                                          prototype:(DEBuiltinInstance *)prototype
{
  DEPortModel *firstInputPort = prototype.inputs[0];
  DEPortModel *firstOutputPort = prototype.outputs[0];

  DEPatchContainer *newModel = [self.patch modelByAddingPatch:prototype];

  DEConnectionModel *conn = [DEConnectionModel modelWithFromPortIdentifier:portId
                                                         ofPatchIdentifier:patchId
                                                          toPortIdentifier:firstInputPort.identifier
                                                         ofPatchIdentifier:prototype.identifier];

  newModel = [newModel modelByAddingConnection:conn];

  // Add output connection if both port and patch are specified; otherwise, assume no output connection desired.
  if (connectToPortId != DEIdentifierInvalid && connectToPatchId != DEIdentifierInvalid) {
    DEConnectionModel *outputConnection = [DEConnectionModel modelWithFromPortIdentifier:firstOutputPort.identifier
                                                                       ofPatchIdentifier:prototype.identifier
                                                                        toPortIdentifier:connectToPortId
                                                                       ofPatchIdentifier:connectToPatchId];
    newModel = [newModel modelByAddingConnection:outputConnection];
  }

  DEInsertionModel *result = self;
  result = [result insertionModelWithPatch:newModel];
  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:prototype.identifier]];
  return result;
}

- (DEInsertionModel *)addTapForLayer:(DEPatchInstance *)layerPatch
                        patchLibrary:(DEPatchLibrary *)patchLibrary
                    atInsertionPoint:(CGPoint)insertionPoint
             outputConnectionPatchId:(DEIdentifier)outputConnectionPatchId
              outputConnectionPortId:(DEIdentifier)outputConnectionPortId
                          mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self _addInteractionPatchForLayer:layerPatch
                               patchLibrary:patchLibrary
                           atInsertionPoint:insertionPoint
                              outputPortTag:1003 /* Tap */
                    outputConnectionPatchId:outputConnectionPatchId
                     outputConnectionPortId:outputConnectionPortId];
}

- (DEInsertionModel *)_addInteractionPatchForLayer:(DEPatchInstance *)layerPatch
                                      patchLibrary:(DEPatchLibrary *)patchLibrary
                                  atInsertionPoint:(CGPoint)insertionPoint
                                     outputPortTag:(DEIdentifier)outputPortTag
                           outputConnectionPatchId:(DEIdentifier)outputConnectionPatchId
                            outputConnectionPortId:(DEIdentifier)outputConnectionPortId
{
  // Interaction =
  DELibraryInstance patchToInsert = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeInteraction];
  DEReportMustFixIfNil(patchToInsert.instance, @"Interaction prototype missing from library");

  patchToInsert.instance = [patchToInsert.instance modelWithPosition:insertionPoint];

  // Find the layer input port
  DEPortModel *layerIDPort = [patchToInsert.instance findInputPortWithTag:DEInteractionPortTagLayerId];
  DEPortModel *tapPort = [patchToInsert.instance findOutputPortWithTag:outputPortTag];

  DEPatchContainer *newRoot = [self.patch modelByAddingPatch:patchToInsert.instance];

  if (tapPort && outputConnectionPortId != DEIdentifierInvalid && outputConnectionPatchId != DEIdentifierInvalid) {
    DEConnectionModel *c = [DEConnectionModel modelWithFromPortIdentifier:tapPort.identifier
                                                        ofPatchIdentifier:patchToInsert.instance.identifier
                                                         toPortIdentifier:outputConnectionPortId
                                                        ofPatchIdentifier:outputConnectionPatchId];
    newRoot = [newRoot modelByAddingConnection:c];
  }

  // Set the Layer ID port on the Interaction patch to the input layerPatch
  DIdentifierMutableDictionary *values =
    [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:self.values];
  [values addEntriesFrom:patchToInsert.values];
  values[layerIDPort.identifier] = [DEValue valueWithUnstructured:@(layerPatch.identifier)];

  DEInsertionModel *result = self;
  result = [result insertionModelWithPatch:newRoot];
  result = [result insertionModelWithValues:values.immutableCopy];
  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:patchToInsert.instance.identifier]];
  return result;
}

- (DEInsertionModel *)addHoverForLayer:(DEPatchInstance *)layerPatch
                          patchLibrary:(DEPatchLibrary *)patchLibrary
                      atInsertionPoint:(CGPoint)insertionPoint
               outputConnectionPatchId:(DEIdentifier)outputConnectionPatchId
                outputConnectionPortId:(DEIdentifier)outputConnectionPortId
{
  DELibraryInstance hoverPatch = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeHover];
  DEReportMustFixIfNil(hoverPatch.instance, @"Hover prototype missing from library");

  hoverPatch.instance = [hoverPatch.instance modelWithPosition:insertionPoint];

  // Find the layer input port
  DEPortModel *layerIDPort = [hoverPatch.instance findInputPortWithTag:DEHoverPortTagLayerId];
  DEPortModel *hoverPort = [hoverPatch.instance findOutputPortWithTag:DEHoverPortTagHover];

  DEPatchContainer *newRoot = [self.patch modelByAddingPatch:hoverPatch.instance];

  if (hoverPort && outputConnectionPortId != DEIdentifierInvalid && outputConnectionPatchId != DEIdentifierInvalid) {
    DEConnectionModel *c = [DEConnectionModel modelWithFromPortIdentifier:hoverPort.identifier
                                                        ofPatchIdentifier:hoverPatch.instance.identifier
                                                         toPortIdentifier:outputConnectionPortId
                                                        ofPatchIdentifier:outputConnectionPatchId];
    newRoot = [newRoot modelByAddingConnection:c];
  }

  // Set the Layer ID port on the Interaction patch to the input layerPatch
  // Set the Layer ID port on the Interaction patch to the input layerPatch
  DIdentifierMutableDictionary *values =
    [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:self.values];
  [values addEntriesFrom:hoverPatch.values];
  values[layerIDPort.identifier] = [DEValue valueWithUnstructured:@(layerPatch.identifier)];

  DEInsertionModel *result = self;
  result = [result insertionModelWithPatch:newRoot];
  result = [result insertionModelWithValues:values.immutableCopy];
  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:hoverPatch.instance.identifier]];
  return result;
}

- (DEInsertionModel *)addValues:(nullable NSDictionary *)additionalValues
{
  NSDictionary *newValues = [(self.values ?: @{}) dictionaryByAddingDictionary:(additionalValues ?: @{})];
  return [self insertionModelWithValues:newValues];
}

- (DEInsertionModel *)addPortValuesToRemove:(nullable NSSet<NSNumber *> *)additionalPortValuesToRemove
{
  NSMutableArray<NSNumber *> *newPortValuesToRemove = [self.portValuesToRemove ?: @[] mutableCopy];
  for (NSNumber *portValueToRemove in additionalPortValuesToRemove) {
    [newPortValuesToRemove addObject:portValueToRemove];
  }
  return [self insertionModelWithPortValuesToRemove:newPortValuesToRemove];
}

- (DEInsertionModel *)setName:(NSString *)name forPatch:(DEIdentifier)patch
{
  DEPatchContainer *currentContainer = self.patch;

  // Find the patch model to rename
  DEPatchInstance *patchInstance = [currentContainer findPatchWithIdentifier:patch];
  if (!patchInstance) {
    DEReportMustFix(@"Failed to find patch for rename with identifier %llu", patch);
    return self;
  }

  // Confirm that this is not a no-op
  if ([patchInstance.name isEqualToString:name]) {
    return self;
  }

  // Rename the patch
  currentContainer = [currentContainer modelByReplacingPatch:patchInstance
                                                   withPatch:[patchInstance modelByChangingName:name]];

  // Is this patch a "publish port" patch?
  DEPortModel *portToRename = [currentContainer parentPortRepresentedByPublishedPortPatch:patchInstance];
  if (portToRename) {
    portToRename = [portToRename modelWithName:name];
    currentContainer = [currentContainer modelByUpdatingPort:portToRename];
  }

  return [self insertionModelWithPatch:currentContainer];
}

- (void)_moveValues:(nullable NSDictionary<NSNumber *, DEValue *> *)portValues
            fromPatch:(DEPatchInstance *)oldPatch
           toNewPatch:(DEPatchInstance *)newPatch
  outValuesToPreserve:(NSMutableDictionary<NSNumber *, DEValue *> **)outValuesToPreserve
{
  // This will copy values from the old ports to the new ports using the tags. Notes:
  // - Tagged ports should only have one port in the array, so it copies one to the other.
  // - Untagged ports can have multiple (such as math patches), so this will make sure to copy them over in order.
  NSMutableDictionary *valuesToPreserve = [NSMutableDictionary new];
  NSSet<NSNumber *> *connectedPorts = [DEConnectionModel connectedPortsToPatchWithId:oldPatch.identifier
                                                                         connections:self.patch.patchGraph.connections];

  [self _preserveValues:portValues
              fromPorts:oldPatch.inputsByTag
                toPorts:newPatch.inputsByTag
         connectedPorts:connectedPorts
              areInputs:YES
    outValuesToPreserve:valuesToPreserve];

  [self _preserveValues:portValues
              fromPorts:oldPatch.outputsByTag
                toPorts:newPatch.outputsByTag
         connectedPorts:nil
              areInputs:NO
    outValuesToPreserve:valuesToPreserve];

  *outValuesToPreserve = [valuesToPreserve copy];
}

- (void)_preserveValues:(nullable NSDictionary<NSNumber *, DEValue *> *)portValues
              fromPorts:(NSDictionary<NSNumber *, NSArray<DEPortModel *> *> *)oldPortsByTag
                toPorts:(NSDictionary<NSNumber *, NSArray<DEPortModel *> *> *)newPortsByTag
         connectedPorts:(nullable NSSet<NSNumber *> *)connectedPorts
              areInputs:(BOOL)areInputs
    outValuesToPreserve:(NSMutableDictionary<NSNumber *, DEValue *> *)valuesToPreserve
{
  // Loop through old patch port tags and look for ports with the same tag on the new patch.
  for (NSNumber *tag in oldPortsByTag.allKeys) {
    NSArray<DEPortModel *> *const newPorts = [newPortsByTag objectForKey:tag];
    NSArray<DEPortModel *> *const oldPorts = [oldPortsByTag objectForKey:tag];

    // If either new or old ports is for the tag is nil, our minimum port count will be 0
    // and we will skip trying to copy over any values.
    const NSUInteger minimumPortCount = MIN(newPorts.count, oldPorts.count);
    for (NSUInteger i = 0; i < minimumPortCount; ++i) {
      NSNumber *const oldPortID = @(oldPorts[i].identifier);
      NSNumber *const newPortID = @(newPorts[i].identifier);

      // Skip if port is a connected input, we don't need to preserve this value
      // as it will come from the binding.
      if (areInputs && [connectedPorts containsObject:oldPortID]) {
        continue;
      }

      // Copy value to new port if one set for old port.
      if (DEValue *const value = portValues[oldPortID]) {
        [valuesToPreserve setObject:value forKey:newPortID];
      }
    }
  }
}

- (BOOL)changingScopeDisconnectsReceiversOfPatch:(DEIdentifier)patch composition:(nullable DEComposition *)composition
{
  DEPatchContainer *const currentContainer = self.patch;
  DEPatchInstance *const patchInstance = [currentContainer findPatchWithIdentifier:patch];
  if (!patchInstance.isGlobalWirelessBroadcaster ||
      ![currentContainer globalBroadcasterHasOutgoingConnectionInContainer:patchInstance]) {
    return NO;
  }
  // See if there is a global broadcaster with the same name and type in an ancestor container that can be automatically connected
  DECascadingGlobalVariableState *const globalVariableState = [composition cascadingGlobalVariableState];
  NSString *const containerPrototype = currentContainer.isRoot ? @"root" : currentContainer.prototype;
  DEWirelessReceiverOrigin *const broadcasterAbove =
    [globalVariableState.containerGlobalVariableStates[containerPrototype].availableGlobalWirelessBroadcasters
      de_firstObjectPassingTest:^BOOL(DEWirelessReceiverOrigin *broadcaster, NSUInteger idx, BOOL *stop) {
        // We want to find a global broadcaster with the same name and type in a different container
        return [[broadcaster getNameOfWirelessReceiverOrigin] isEqualToString:patchInstance.name] &&
          [[broadcaster getTypeOfWirelessReceiverOrigin] isEqual:patchInstance.outputs[0].typeInfo] &&
          ![[broadcaster getContainerOfWirelessReceiverOrigin] isEqualToString:containerPrototype];
      }];
  return broadcasterAbove == nil;
}

- (DEInsertionModel *)changeVariableScope:(DEPatchEditorDataVariableScope)variableScope
                                 forPatch:(DEIdentifier)patch
                              composition:(nullable DEComposition *)composition
{
  DEPatchContainer *currentContainer = self.patch;
  DEPatchInstance *patchInstance = [currentContainer findPatchWithIdentifier:patch];
  if (!patchInstance) {
    DEReportMustFix(@"Failed to find patch for changeVariableScope with identifier %llu", patch);
    return self;
  }
  DEPatchEditorData *editorData = patchInstance.editorData;

  // Do nothing if the new scope is the same as the current scope
  if (editorData.variableScope == variableScope) {
    return self;
  }

  if ([self changingScopeDisconnectsReceiversOfPatch:patch composition:composition]) {
    DECascadingGlobalVariableState *globalVariableState = [composition cascadingGlobalVariableState];
    NSString *containerPrototype = self.patch.isRoot ? @"root" : self.patch.prototype;
    // For global wireless broadcasters with connections to global wireless receivers and no above broadcaster, we want to alert the user and warn them that all current associated global wireless receivers will be disconnected.  This warning should display two options for the user: Change or Cancel.
    NSAlert *alert = [NSAlert new];
    NSString *originalScope = @"Global";
    NSString *newScope = @"Local";
    DEWirelessReceiverOrigin *broadcaster =
      [DEWirelessReceiverOrigin globalBroadcasterWithBroadcasterPatchName:patchInstance.name
                                                 broadcasterPatchTypeInfo:patchInstance.outputs[0].typeInfo
                                                                container:containerPrototype];
    NSDictionary<DEWirelessReceiverOrigin *, NSArray<DEWirelessReceiver *> *> *broadcasterToReceivers =
      globalVariableState.globalBroadcasterToReceiversState.globalBroadcasterToAllReceivers;
    NSUInteger disconnectedReceivers = broadcasterToReceivers[broadcaster].count;

    alert.messageText = [NSString
      stringWithFormat:NSLocalizedString(@"Are you sure you want to change the scope of \"%1$@\" from %2$@ to %3$@?",
                                         nil),
                       patchInstance.name,
                       originalScope,
                       newScope];
    alert.informativeText = [NSString
      stringWithFormat:NSLocalizedString(@"%lu variable receivers will be disconnected.", nil), disconnectedReceivers];

    NSString *changeButtonTitle = NSLocalizedString(@"Change", nil);
    NSString *cancelButtonTitle = NSLocalizedString(@"Cancel", nil);

    [alert addButtonWithTitle:changeButtonTitle];
    [alert addButtonWithTitle:cancelButtonTitle];
    NSModalResponse response = [alert runModal];
    if (response == NSAlertSecondButtonReturn) {
      // Cancel the operation
      return self;
    }
    // If the user does not choose to cancel, they agree to disconnect all associated wireless receivers from the global broadcaster. This is what is already done by the existing code, so do nothing.
  }
  // A global broadcaster above with the same name and type takes the receivers over: syncGlobalVariables connects them to it.

  // change the scope in the editor data of the patch
  editorData = [editorData modelWithVariableScope:variableScope];
  patchInstance = [patchInstance modelByApplyingEditorData:editorData];

  return [self modelByUpdatingSubpatch:patchInstance];
}

- (DEInsertionModel *)changeTypeInfo:(DETypeInfo *)typeInfo
                            forPatch:(DEIdentifier)patch
                        patchLibrary:(DEPatchLibrary *)patchLibrary
                          portValues:(nullable NSDictionary<NSNumber *, DEValue *> *)portValues
{
  return [self changeTypeInfo:typeInfo
                     forPatch:patch
                 patchLibrary:patchLibrary
                   portValues:portValues
              resourceManager:nil];
}

- (DEInsertionModel *)changeTypeInfo:(DETypeInfo *)typeInfo
                            forPatch:(DEIdentifier)patch
                        patchLibrary:(DEPatchLibrary *)patchLibrary
                          portValues:(nullable NSDictionary<NSNumber *, DEValue *> *)portValues
                     resourceManager:(nullable DEResourceManager *)resourceManager
{
  DEPatchContainer *currentContainer = self.patch;
  DEPatchInstance *patchInstance = [currentContainer findPatchWithIdentifier:patch];
  if (!patchInstance) {
    DEReportMustFix(@"Failed to find patch for changeTypeInfo with identifier %llu", patch);
    return self;
  }

  DEPatchInstance *newPatchInstance = nil;
  if (patchInstance.isJavaScript) {
    NSString *script = DEJavaScriptSourceForPatch(patchInstance, portValues, resourceManager);
    if (script.length == 0) {
      DEReportWarning(@"Unable to resolve the JavaScript source while changing variant type for patch %llu", patch);
      return self;
    }

    NSString *error = nil;
    newPatchInstance = [patchInstance modelWithPortsFromScript:script preferredTypeInfo:typeInfo error:&error];
    if (!newPatchInstance) {
      DEReportWarning(@"Failed to rebuild JavaScript patch %llu for variant change. Error:%@", patch, error);
      return self;
    }
  } else {
    newPatchInstance = [patchInstance modelByChangingVariantType:typeInfo.type
                                                         subtype:typeInfo.subtype
                                               usingPatchLibrary:patchLibrary];
  }

  if (newPatchInstance) {
    currentContainer = [currentContainer modelByReplacingPatch:patchInstance withPatch:newPatchInstance];

    // Preserve previous input values
    NSDictionary<NSNumber *, DEValue *> *preservedValues = [NSDictionary new];
    [self _moveValues:portValues
                fromPatch:patchInstance
               toNewPatch:newPatchInstance
      outValuesToPreserve:&preservedValues];

    // For local wireless broadcasters, we also want to update the type/subtype of their receivers to keep
    // them in sync with the broadcaster.
    if ([patchInstance isLocalWirelessBroadcaster]) {
      DEPortModel *broadcasterPort = [DEWirelessBroadcastState broadcasterPort:newPatchInstance];
      NSArray<DEConnectionModel *> *connections =
        [currentContainer findConnectionsFromOutputPort:broadcasterPort.identifier];
      for (DEConnectionModel *connection in connections) {
        DEPatchInstance *oldReceiver = [currentContainer findPatchWithIdentifier:connection.toPatch];
        DEReportMustFixIfNil(oldReceiver, @"Patch with id:%llu not found", connection.toPatch);
        DEPatchInstance *newReceiver = [oldReceiver modelByChangingVariantType:typeInfo.type
                                                                       subtype:typeInfo.subtype
                                                             usingPatchLibrary:patchLibrary];
        if (newReceiver) {
          currentContainer = [currentContainer modelByReplacingPatch:oldReceiver withPatch:newReceiver];
        }
      }
    }

    // If this is a published port patch we also want to change the type on the represented port on the outside of the group
    DEPortModel *portToChangeType = [currentContainer parentPortRepresentedByPublishedPortPatch:newPatchInstance];
    if (portToChangeType) {
      portToChangeType = [portToChangeType modelWithTypeInfo:typeInfo];
      currentContainer = [currentContainer modelByUpdatingPort:portToChangeType];
    }

    return [[self insertionModelWithPatch:currentContainer] insertionModelWithValues:preservedValues];
  }
  return self;
}

- (DEInsertionModel *)changeMain:(DEPatchLibraryMain *)main
                      forPatches:(NSArray<NSNumber *> *)patches
                      nameLookup:(DEPatchPrototypeNameLookup *)lookup
                      portValues:(nullable NSDictionary<NSNumber *, DEValue *> *)portValues
                 replacedPatches:(NSArray<DEPatchInstance *> *_Nullable __autoreleasing *_Nullable)replacedPatches
            outNewPatchInstances:(NSArray<DEPatchInstance *> *_Nullable __autoreleasing *_Nullable)outNewPatchInstances
             brokeAnyConnections:(nullable BOOL *)brokeAnyConnections
{
  DEPatchContainer *currentContainer = self.patch;
  NSMutableDictionary *preservedValues = [NSMutableDictionary dictionary];
  DEInsertionModel *newInsertionModel = self;
  NSMutableArray<DEPatchInstance *> *replacedPatchInstances;
  NSMutableArray<DEPatchInstance *> *newPatchInstances;

  if (outNewPatchInstances) {
    newPatchInstances = [NSMutableArray new];
  }
  if (replacedPatches) {
    replacedPatchInstances = [NSMutableArray new];
  }

  for (NSNumber *patch in patches) {
    DEPatchInstance *patchInstance = [currentContainer findPatchWithIdentifier:[patch deIdentifierValue]];
    DEReportMustFixIfNil(patchInstance, @"Patch with id:%llu not found", [patch deIdentifierValue]);
    NSString *name = nil;
    if ([lookup patchHasCustomName:patchInstance]) {
      name = patchInstance.name;
    }

    DELibraryInstance libraryInstance = [patchInstance modelByReplacingWithMain:main name:name];
    if (libraryInstance.instance) {
      currentContainer = [currentContainer modelByReplacingPatch:patchInstance
                                                       withPatch:libraryInstance.instance
                                             brokeAnyConnections:brokeAnyConnections];

      // Preserve previous input values
      NSDictionary<NSNumber *, DEValue *> *preservedPatchValues = [NSDictionary new];
      [self _moveValues:portValues
                  fromPatch:patchInstance
                 toNewPatch:libraryInstance.instance
        outValuesToPreserve:&preservedPatchValues];
      [preservedValues addEntriesFromDictionary:preservedPatchValues];
      newInsertionModel = [newInsertionModel insertionModelWithPatch:currentContainer];

      // Add main to the model
      newInsertionModel = [self addMainForLibraryInstance:libraryInstance toInsertionModel:newInsertionModel];

      // Update ports that had the replaced layer id as a value.
      [portValues enumerateKeysAndObjectsUsingBlock:^(NSNumber *portID, DEValue *value, BOOL *stop) {
        if (value.type == DEValueType::UNSTRUCTURED && [value.unstructured isKindOfClass:NSNumber.class] &&
            [value.unstructured deIdentifierValue] == patch.deIdentifierValue) {
          DEValue *newValue = [DEValue valueWithUnstructured:@(libraryInstance.instance.identifier)];
          [preservedValues setObject:newValue forKey:portID];
        }
      }];

      if (replacedPatches) {
        [replacedPatchInstances addObject:patchInstance.copy];
      }
      if (outNewPatchInstances) {
        [newPatchInstances addObject:libraryInstance.instance.copy];
      }
    }
  }

  if (replacedPatches) {
    *replacedPatches = [*replacedPatches arrayByAddingObjectsFromArray:replacedPatchInstances];
  }
  if (outNewPatchInstances) {
    *outNewPatchInstances = [*outNewPatchInstances arrayByAddingObjectsFromArray:newPatchInstances];
  }

  // Delete any input and output binding patches associated to the old patch.
  DEPatchContainer *newCurrent = [currentContainer modelByDeletingPatchesWithIdentifiers:patches
                                                                   outDeletedIdentifiers:nil];
  newInsertionModel = [newInsertionModel insertionModelWithPatch:newCurrent];

  // Update the focus to the new patches
  NSArray<NSNumber *> *newSelection =
    [newPatchInstances mapObjects:^id _Nullable(DEPatchInstance *_Nonnull p, NSUInteger idx, BOOL *_Nonnull stop) {
      return @(p.identifier);
    }];
  DEEditorFocus *updatedFocus = [self.focus focusWithSelectedPatches:newSelection];
  newInsertionModel = [newInsertionModel insertionModelWithFocus:updatedFocus];

  return [newInsertionModel insertionModelWithValues:preservedValues];
}

- (DEInsertionModel *)relinkComponentInstance:(DEIdentifier)componentInstanceId
                              modelController:(DEModelController *)modelController
                              relinkedPatches:
                                (NSArray<DEPatchInstance *> *_Nullable __autoreleasing *_Nullable)outRelinkedPatches
{
  NSMutableArray<DEPatchInstance *> *relinkedPatches = [NSMutableArray array];
  DEInsertionModel *im = self;
  DEPatchInstance *p = [self.patch findPatchWithIdentifier:componentInstanceId];
  if (NSString *const unlinkedPrototype = p.editorData.unlinkedPrototype;
      unlinkedPrototype.length > 0 && [p isUnlinkedFromLibrary]) {
    // This looks up the main to relink back to. We'd prefer to use a main component
    // already in the document, but we fall back to the patch library if needed.
    // This is different from -[DEModelController componentForInstance:], which
    // serves the more common case of finding a main which is already definitely in
    // the document.
    DEComponentAndValues *documentComponent =
      [modelController documentComponentAndValuesForPrototype:unlinkedPrototype];

    DEExternalComponent *externalComponent = nil;
    if (!documentComponent) {
      externalComponent = [modelController.composition externalComponentWithPrototype:unlinkedPrototype]
        ?: [[modelController.patchLibrary defaultMainForPrototype:unlinkedPrototype] externalComponent];
    }

    DEComponentAndValues *main = documentComponent ?: externalComponent;

    if (!main) {
      return self;
    }

    DEPatchInstance *patch = p;
    patch = [patch modelByChangingPrototype:main.prototype];
    patch = [patch modelWithComponentReference:[main.component.componentReference componentReferenceForInstanceOfMain]];
    patch = [patch modelByApplyingEditorData:[patch.editorData withUnlinkedCleared]];

    // We pretend that this instance needs to be "upgraded" to the new main component in order
    // to make the instance match the new main component while still maintaining port values
    // and connections.
    DEComponentUpgradeResult *upgrade =
      upgradeInstancesOfComponentIn(im.patch,
                                    @[ patch ],
                                    nil,
                                    modelController.patchLibrary,
                                    self.values,
                                    modelController.portValuesManager.staticPortValues,
                                    main.component,
                                    main.staticValues,
                                    nil,
                                    nil // No changed virtual sublayer
      );
    patch = [upgrade.upgradedRootPatch findPatchWithIdentifier:patch.identifier];
    [relinkedPatches addObject:patch];

    im = [im insertionModelWithPatch:upgrade.upgradedRootPatch];
    im = [im addValues:upgrade.portValuesToAdd];
    im = [im addPortValuesToRemove:upgrade.portValuesToRemove];
    // if we are relinking to an external component from the library, we need to make sure
    // that its main gets cached in the composition because it wasn't
    if (externalComponent) {
      im = [im addExternalComponentMain:externalComponent];
    }
  }

  if (outRelinkedPatches) {
    *outRelinkedPatches = [relinkedPatches copy];
  }

  return im;
}

- (DEPatchEditorData *)editorDataForRoot
{
  DEPatchEditorData *ed = self.patch.editorData ?: [DEPatchEditorData editorDataWithPosition:CGPointZero];
  return ed;
}

- (DEInsertionModel *)insertInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                     mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self insertInstanceFromLibrary:libraryInstance
                                   focus:self.focus
                          mutationSource:DEMutationSourceCanvasDrawing
                              mainLookup:mainLookup];
}

- (DEInsertionModel *)insertInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                          focus:(nullable DEEditorFocus *)focus
                                     mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self insertInstanceFromLibrary:libraryInstance
                                   focus:focus
                          mutationSource:DEMutationSourceCanvasDrawing
                              mainLookup:mainLookup];
}

- (DEInsertionModel *)insertLayerInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                          mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self insertLayerInstanceFromLibrary:libraryInstance asChildOf:nil mainLookup:mainLookup];
}

- (DEInsertionModel *)insertLayerInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                           asChildOf:(nullable DELayer *)parent
                                          mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self insertPatchFromLibrary:libraryInstance
                                 patchLibrary:nil
                      connectedToExistingPort:nil
                   connectedToInsertedPortTag:nil
    preventInsertionBetweenExistingConnection:NO
                         baseStaticPortValues:self.values
                       wirelessBroadcastState:nil
                              parentHierarchy:parent
                                        focus:self.focus
                               mutationSource:DEMutationSourceCanvasDrawing
                                   mainLookup:mainLookup];
}

- (DEInsertionModel *)insertLayerInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                           asChildOf:(nonnull DELayer *)parent
                                             atIndex:(NSUInteger)index
                                          mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self insertLayerInstanceFromLibrary:libraryInstance
                                    asChildOf:parent
                                      atIndex:index
                               mutationSource:DEMutationSourceCanvasDrawing
                                   mainLookup:mainLookup];
}

- (DEInsertionModel *)insertLayerInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                           asChildOf:(nonnull DELayer *)parent
                                             atIndex:(NSUInteger)index
                                      mutationSource:(DEMutationSource)mutationSource
                                          mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  DEInsertionModel *result = [self insertPatchFromLibrary:libraryInstance
                                             patchLibrary:nil
                                  connectedToExistingPort:nil
                               connectedToInsertedPortTag:nil
                preventInsertionBetweenExistingConnection:NO
                                     baseStaticPortValues:self.values
                                   wirelessBroadcastState:nil
                                          parentHierarchy:parent
                                                    focus:nil
                                           mutationSource:mutationSource
                                               mainLookup:mainLookup];

  DEPatchContainer *newRoot = result.patch;
  DELayerHierarchy *layerHierarchy = newRoot.layerHierarchy;
  layerHierarchy = [layerHierarchy layerHierarchyByTransferringSublayer:libraryInstance.instance.identifier
                                                                     to:parent.identifier
                                                                atIndex:parent.sublayers.count - index];
  newRoot = [newRoot modelByUpdatingLayerHierarchy:layerHierarchy];
  result = [result insertionModelWithPatch:newRoot];
  return result;
}

- (DEInsertionModel *)insertInstanceFromLibrary:(DELibraryInstance)libraryInstance
                                          focus:(nullable DEEditorFocus *)focus
                                 mutationSource:(DEMutationSource)mutationSource
                                     mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self insertPatchFromLibrary:libraryInstance
                                 patchLibrary:nil
                      connectedToExistingPort:nil
                   connectedToInsertedPortTag:nil
    preventInsertionBetweenExistingConnection:NO
                         baseStaticPortValues:nil
                       wirelessBroadcastState:nil
                              parentHierarchy:nil
                                        focus:focus
                               mutationSource:mutationSource
                                   mainLookup:mainLookup];
}

- (DEInsertionModel *)insertPatchFromLibrary:(DELibraryInstance)libraryInstance
                                patchLibrary:(nullable DEPatchLibrary *)patchLibrary
                     connectedToExistingPort:(nullable DEPortModel *)portModel
                  connectedToInsertedPortTag:(nullable NSNumber *)insertedPortTag
   preventInsertionBetweenExistingConnection:(BOOL)preventInsertionBetweenExistingConnection
                        baseStaticPortValues:(nullable NSDictionary<NSNumber *, DEValue *> *)baseStaticPortValues
                      wirelessBroadcastState:(nullable DEWirelessBroadcastState *)wirelessState
                             parentHierarchy:(nullable DELayer *)parentHierarchy
                                       focus:(nullable DEEditorFocus *)focus
                              mutationSource:(const DEMutationSource)mutationSource
                                  mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  if (nil == libraryInstance.instance) {
    DEReportMustFix(@"Cannot insert patch from libraryInstance as it is nil.");
    return self;
  }

  DEEditorFocus *afterInsertionFocus = focus;

  DIdentifierMutableDictionary<DEValue *> *newValues =
    [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:self.values];
  [newValues addEntriesFrom:libraryInstance.values];

  // We will update this in the findPortIdentifier block below
  __block DEPatchContainer *newCurrent = self.patch;

  // We will optionally give the patch a custom name in some cases.
  __block NSString *customPatchName = nil;

  // Create a focus based on the type of patch being inserted
  if (libraryInstance.instance.type == DEPatchTypeLayer) {
    afterInsertionFocus = [DEEditorFocus layerPatch:libraryInstance.instance.identifier];
  } else { // DEPatchTypeNormal
    // If we are inserting a wireless receiver, we will automatically connect it to the most recent
    // broadcaster below, so we need to also update the type/subtype to match here before inserting.
    // We do this first as this will change the identifier of our libraryPatch when we change the types
    //
    DEWirelessReceiverOrigin *broadcaster;
    if (wirelessState && patchLibrary &&
        [libraryInstance.instance.prototype isEqualToString:DEPatchPrototypeWirelessReceiver]) {
      broadcaster = [wirelessState broadcasterForNewReceiver];
      if (broadcaster) {
        __block DEIdentifier broadcasterIdentifier = 0;
        [broadcaster
          matchLocalBroadcaster:^(NSString *broadcasterPatchName, DEIdentifier broadcasterPatchIdentifier) {
            broadcasterIdentifier = broadcasterPatchIdentifier;
          }
          globalBroadcaster:^(
            NSString *broadcasterPatchName, DETypeInfo *broadcasterPatchTypeInfo, NSString *container) {
            // If the receiver origin is global, there is no identifier to set.
          }
          exposedPort:^(NSString *portName, DETypeInfo *portTypeInfo, NSString *container) {
            // If the receiver origin is an exposed port, there is no identifier to set.
          }];

        // find the DEPatchInstance for the broadcaster using the identifier
        if (DEPatchInstance *wirelessBroadcaster = [self.patch findPatchWithIdentifier:broadcasterIdentifier]) {
          DEPatchInstance *receiver =
            [libraryInstance.instance modelByChangingVariantType:wirelessBroadcaster.typeVariant
                                                         subtype:wirelessBroadcaster.subtypeVariant
                                               usingPatchLibrary:patchLibrary];
          if (!receiver) {
            return self;
          }
          libraryInstance.instance = receiver;

          // Connect wireless receivers to the most recently added wireless broadcaster and set type to be consistent.
          DEPortModel *broadcasterPort = [DEWirelessBroadcastState broadcasterPort:wirelessBroadcaster];
          DEPortModel *receiverPort = [DEWirelessBroadcastState receiverPort:libraryInstance.instance];
          DEConnectionModel *connection =
            [DEConnectionModel modelWithFromPortIdentifier:broadcasterPort.identifier
                                         ofPatchIdentifier:wirelessBroadcaster.identifier
                                          toPortIdentifier:receiverPort.identifier
                                         ofPatchIdentifier:libraryInstance.instance.identifier];
          newCurrent = [newCurrent modelByAddingConnection:connection];
        }
      }
    }

    // If we have a port model we need to do some extra things
    __block BOOL isInputPort = NO;
    if (portModel) {
      NSMutableArray *addConnections = [NSMutableArray array];
      NSMutableArray *removeConnections = [NSMutableArray array];

      // Find out some more information about this port if we have one
      __block DEPortModel *bestInputOutputPort;
      __block DEPortModel *suggestedPassthroughPort;
      [self.patch
        findPortIdentifier:portModel.identifier
                 withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                   isInputPort = isInput;

                   // If we are inserting a default splitter, then attempt to grab a custom name from the source port.
                   if ([libraryInstance.instance.prototype isEqualToString:DEPatchPrototypeSplitter] &&
                       [libraryInstance.instance.name isEqualToString:@"Splitter"]) {
                     if (port.name.length) {
                       // Source port has name, so use that.
                       customPatchName = port.name;
                     } else if ([owner.prototype isEqualToString:DEPatchPrototypeSplitter] &&
                                ![owner.name isEqualToString:@"Splitter"]) {
                       // Source port is on splitter with custom name, so use that.
                       customPatchName = owner.name;
                     }
                   }

                   if (isInput) {
                     // Focus is an Input port
                     if (insertedPortTag != nil) {
                       bestInputOutputPort =
                         [libraryInstance.instance findOutputPortWithTag:[insertedPortTag unsignedLongLongValue]];
                     }
                     if (bestInputOutputPort == nil) {
                       bestInputOutputPort =
                         [libraryInstance.instance bestOutputPortForConnectionWithTypeInfo:port.typeInfo];
                     }

                     suggestedPassthroughPort =
                       [libraryInstance.instance bestInputPortToPassthroughToOutputPort:bestInputOutputPort];

                     if (bestInputOutputPort) {
                       // Add a connection from the selected port to the first output port on the inserted patch.
                       [addConnections
                         addObject:[DEConnectionModel modelWithFromPortIdentifier:bestInputOutputPort.identifier
                                                                ofPatchIdentifier:libraryInstance.instance.identifier
                                                                 toPortIdentifier:port.identifier
                                                                ofPatchIdentifier:owner.identifier]];
                       if (!preventInsertionBetweenExistingConnection && suggestedPassthroughPort) {
                         DEConnectionModel *existingConnection = [self.patch findConnectionToInputPort:port.identifier];
                         if (existingConnection) {
                           // If the inserted patch has an input port and there was an existing connection to the port we are focused
                           // on, then take that connections and have it go into the input port of the inserted patch instead.
                           [removeConnections addObject:existingConnection];
                           [addConnections
                             addObject:[DEConnectionModel
                                         modelWithFromPortIdentifier:existingConnection.fromPort
                                                   ofPatchIdentifier:existingConnection.fromPatch
                                                    toPortIdentifier:suggestedPassthroughPort.identifier
                                                   ofPatchIdentifier:libraryInstance.instance.identifier]];
                         }

                         // If the focused port had an input static value set on it, then we can move that static value
                         // to the new patch we just inserted, which has an output connected to the focused port.
                         if (DEValue *existingStaticValue = baseStaticPortValues[@(portModel.identifier)]) {
                           newValues[suggestedPassthroughPort.identifier] = existingStaticValue;
                         }
                       }
                     }
                   } else {
                     // Focus is an output port
                     if (insertedPortTag != nil) {
                       bestInputOutputPort =
                         [libraryInstance.instance findInputPortWithTag:[insertedPortTag unsignedLongLongValue]];
                     }
                     if (bestInputOutputPort == nil) {
                       bestInputOutputPort =
                         [libraryInstance.instance bestInputPortForConnectionWithTypeInfo:port.typeInfo];
                     }

                     suggestedPassthroughPort =
                       [libraryInstance.instance bestOutputPortToPassthroughToInputPort:bestInputOutputPort];

                     if (bestInputOutputPort) {
                       // Add a connection from the selected port to the first input port on the inserted patch.
                       [addConnections
                         addObject:[DEConnectionModel modelWithFromPortIdentifier:port.identifier
                                                                ofPatchIdentifier:owner.identifier
                                                                 toPortIdentifier:bestInputOutputPort.identifier
                                                                ofPatchIdentifier:libraryInstance.instance.identifier]];
                       if (!preventInsertionBetweenExistingConnection && suggestedPassthroughPort) {
                         NSArray<DEConnectionModel *> *existingConnections =
                           [self.patch findConnectionsFromOutputPort:port.identifier];
                         if (existingConnections) {
                           // If the inserted patch has an output port and there were existing connections from the port we are focused
                           // on, then take all those connections and have them come out of the output port of the inserted patch instead.
                           [existingConnections enumerateObjectsUsingBlock:^(
                                                  DEConnectionModel *existingConnection, NSUInteger idx2, BOOL *stop) {
                             [removeConnections addObject:existingConnection];
                             [addConnections addObject:[DEConnectionModel
                                                         modelWithFromPortIdentifier:suggestedPassthroughPort.identifier
                                                                   ofPatchIdentifier:libraryInstance.instance.identifier
                                                                    toPortIdentifier:existingConnection.toPort
                                                                   ofPatchIdentifier:existingConnection.toPatch]];
                           }];
                         }
                       }
                     }
                   }

                   // Mutate our connections with any changes we may have made
                   for (DEConnectionModel *removeConnection in removeConnections) {
                     newCurrent = [newCurrent modelByDeletingConnection:removeConnection];
                   }

                   for (DEConnectionModel *addConnection in addConnections) {
                     if (addConnection.fromPort != DEIdentifierInvalid &&
                         addConnection.fromPatch != DEIdentifierInvalid &&
                         addConnection.toPort != DEIdentifierInvalid && addConnection.toPatch != DEIdentifierInvalid) {
                       newCurrent = [newCurrent modelByAddingConnection:addConnection];
                     }
                   }
                 }];
    }

    // Update our focus
    // If the focused port was an input, then focus the input of the new patch. Otherwise,
    // focus the first output of the new patch and fall back to focusing the patch if there
    // is no output or input.
    DEPortModel *focusPort = isInputPort ? [libraryInstance.instance firstVisibleInputPort]
                                         : [libraryInstance.instance firstVisibleOutputPort];
    if (focusPort) {
      afterInsertionFocus = [DEEditorFocus graphPort:focusPort.identifier
                                             onPatch:libraryInstance.instance.identifier
                                             isInput:isInputPort];
    } else {
      // Just focus the patch
      afterInsertionFocus = [DEEditorFocus graphPatch:libraryInstance.instance.identifier];
    }
  }

  DEPatchInstance *instanceToAdd = libraryInstance.instance;
  if (customPatchName.length) {
    instanceToAdd = [instanceToAdd modelByChangingName:customPatchName];
  }

  DEInsertionModel *model = self;
  if (parentHierarchy && libraryInstance.instance.type == DEPatchTypeLayer) {
    // Insert as a layer into the parent hierarchy
    model = [model insertionModelWithPatch:[newCurrent modelByAddingPatch:instanceToAdd
                                                                 toParent:parentHierarchy
                                                          selectedPatches:focus.selectedPatches ?: @[]
                                                           mutationSource:mutationSource
                                                               mainLookup:mainLookup]];
  } else {
    model = [model insertionModelWithPatch:[newCurrent modelByAddingPatch:instanceToAdd
                                                                 toParent:nil
                                                          selectedPatches:focus.selectedPatches ?: @[]
                                                           mutationSource:mutationSource
                                                               mainLookup:mainLookup]];
  }
  model = [model insertionModelWithFocus:afterInsertionFocus];
  model = [model insertionModelWithValues:newValues.immutableCopy];
  model = [self addMainForLibraryInstance:libraryInstance toInsertionModel:model];

  return model;
}

- (DEInsertionModel *)insertionModelByAddingMainForLibraryMain:(nullable id<DEPatchMain>)main
{
  DEInsertionModel *result = self;
  if (auto *const externalComponentMain = DESafeCastToClass(main, DEExternalComponent)) {
    result = [result addExternalComponentMain:externalComponentMain];
  } else if (auto *const documentComponentMain = DESafeCastToClass(main, DEComponentAndValues)) {
    // Note that DEExternalComponent is also a subclass of DEComponentAndValues, so this must be checked second
    result = [result addDocumentComponentMain:documentComponentMain];
  }
  // Make sure that inserting things uses the version of the component already in the composition.
  return [result insertionModelWithComponentConflictBehavior:
                   DEComponentConflictBehaviorDiscardIncomingAndUpgradeInstancesToComponentAlreadyInComposition];
}

- (DEInsertionModel *)addMainForLibraryInstance:(const DELibraryInstance &)libraryInstance
                               toInsertionModel:(DEInsertionModel *)insertionModel
{
  return [insertionModel insertionModelByAddingMainForLibraryMain:libraryInstance.main];
}

- (DEInsertionModel *)addConnection:(DEConnectionModel *)connection
{
  return [self insertionModelWithPatch:[self.patch modelByAddingConnection:connection]];
}

- (DEInsertionModel *)addDocumentComponentMain:(DEComponentAndValues *)newDocumentComponent
{
  NSDictionary<NSString *, DEComponentAndValues *> *insertedComponents =
    [(self.insertedComponents
        ?: @{}) dictionaryByAddingDictionary:@{newDocumentComponent.component.prototype : newDocumentComponent}];
  return [self insertionModelWithInsertedComponents:insertedComponents];
}

- (DEInsertionModel *)addExternalComponentMain:(DEExternalComponent *)externalComponent
{
  NSDictionary<NSString *, DEExternalComponent *> *mergedComponents =
    [(self.changedExternalComponents
        ?: @{}) dictionaryByAddingDictionary:@{externalComponent.prototype : externalComponent}];
  return [self insertionModelWithChangedExternalComponents:mergedComponents];
}

- (nullable DEInsertionModel *)addScrollPatchForLayer:(DEPatchInstance *)layerPatch
                                         patchLibrary:(DEPatchLibrary *)patchLibrary
                                      layerPortValues:(nullable NSDictionary *)layerPortValues
                                        bindingsState:(DEPortBindingsState *)bindingsState
                                     atInsertionPoint:(CGPoint)insertionPoint
                                       componentIndex:(NSUInteger)componentIndex
                                          canvasState:(nullable DECanvasStateModel *)canvasState
                                    connectionManager:(DEEditorConnectionManager *)connectionManager
                                           mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  DELibraryInstance scrollPatch = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeNewScroll];
  DEReportMustFixIfNil(scrollPatch.instance, @"Scroll patch missing from library");

  // End goal is to add a scroll patch whose content size is determined by the targeted layer, and connect the x and y outputs of the scroll patch to the x and y components of the target layer Position

  DEPortModel *layerPositionPort = [layerPatch findInputPortWithTag:DELayerPortTag::Position];
  DEPortModel *scrollContentLayerPort = [scrollPatch.instance findInputPortWithTag:DENewScrollPortTagContentLayer];

  DEPortModel *scrollXTypePort = [scrollPatch.instance findInputPortWithTag:DENewScrollPortTagScrollX];
  DEPortModel *scrollYTypePort = [scrollPatch.instance findInputPortWithTag:DENewScrollPortTagScrollY];

  DEPortModel *scrollXPort = [scrollPatch.instance findOutputPortWithTag:DENewScrollPortTagOutputX];
  DEPortModel *scrollYPort = [scrollPatch.instance findOutputPortWithTag:DENewScrollPortTagOutputY];

  if (!layerPatch || !layerPositionPort || !scrollXTypePort || !scrollYTypePort || !scrollXPort || !scrollYPort) {
    DEReportMustFix(@"Can't find layer patch pieces to insert scroll on layer %llu", layerPatch.identifier);
    return nil;
  }

  // Add port values
  DIdentifierMutableDictionary *values =
    [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:self.values];
  [values addEntriesFrom:scrollPatch.values];

  // Set the target layer as the content size layer of the scrollView
  values[scrollContentLayerPort.identifier] = [DEValue valueWithUnstructured:@(layerPatch.identifier)];

  if (componentIndex == 0) {
    values[scrollXTypePort.identifier] = [DEValue valueWithInteger:1];
    values[scrollYTypePort.identifier] = [DEValue valueWithInteger:0];
  } else if (componentIndex == 1) {
    values[scrollXTypePort.identifier] = [DEValue valueWithInteger:0];
    values[scrollYTypePort.identifier] = [DEValue valueWithInteger:1];
  }

  scrollPatch.instance = [scrollPatch.instance modelWithPosition:insertionPoint];

  // Connect scroll value output X or Y to our layer, give it a reasonable position on screen
  CGPoint bindingLocation = bindingLocationForInsertion(insertionPoint);

  DEIdentifier scrollPatchIdentifier = scrollPatch.instance.identifier;
  DEIdentifier scrollOutputPort = componentIndex == 0 ? scrollXPort.identifier : scrollYPort.identifier;

  DEInsertionModel *result = [self insertInstanceFromLibrary:scrollPatch mainLookup:mainLookup];
  result = [result insertionModelWithValues:values.immutableCopy];

  // Set the focus temporarily to think we have the port on the scroll patch selected
  result = [result insertionModelWithFocus:[DEEditorFocus graphPort:scrollOutputPort
                                                            onPatch:scrollPatchIdentifier
                                                            isInput:NO]];

  DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:layerPositionPort
                                                                                   patch:layerPatch
                                                                               component:componentIndex
                                                                       portBindingsState:bindingsState
                                                                   currentInsertionModel:result
                                                                             canvasState:canvasState];

  if (!intent.bindingAlreadyExists) {
    result = [connectionManager createBindingWithIntent:intent position:bindingLocation patchLibrary:patchLibrary];
  }

  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:scrollPatchIdentifier]];
  return result;
}

- (nullable DEInsertionModel *)addPopSwitchPatchForLayer:(DEPatchInstance *)layerPatch
                                            patchLibrary:(DEPatchLibrary *)patchLibrary
                                         layerPortValues:(nullable NSDictionary *)layerPortValues
                                           bindingsState:(DEPortBindingsState *)bindingsState
                                        atInsertionPoint:(CGPoint)insertionPoint
                                          componentIndex:(NSUInteger)componentIndex
                                             canvasState:(nullable DECanvasStateModel *)canvasState
                                       connectionManager:(DEEditorConnectionManager *)connectionManager
                                              mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  DELibraryInstance popSwitch = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypePopSwitch];
  DEReportMustFixIfNil(popSwitch.instance, @"Scroll patch missing from library");

  DEPortModel *layerPositionPort = [layerPatch findInputPortWithTag:DELayerPortTag::Position];

  DEPortModel *layerIDPort = [popSwitch.instance findInputPortWithTag:DEInteractionPortTagLayerId];
  DEPortModel *popSwitchValue = [popSwitch.instance findOutputPortWithTag:DEPopSwitchPortTagValue];
  DEPortModel *popSwitchGesture = [popSwitch.instance findInputPortWithTag:DEPopSwitchPortTagGesture];

  if (!layerPatch || !layerPositionPort || !popSwitchValue || !popSwitchGesture) {
    DEReportMustFix(@"Can't find pieces to insert pop switch on layer %llu", layerPatch.identifier);
    return nil;
  }

  popSwitch.instance = [popSwitch.instance modelWithPosition:insertionPoint];

  DIdentifierMutableDictionary *values =
    [DIdentifierMutableDictionary identifierDictionaryFromNSDictionary:self.values];
  [values addEntriesFrom:popSwitch.values];

  values[layerIDPort.identifier] = [DEValue valueWithUnstructured:@(layerPatch.identifier)];

  int gesture = componentIndex == 0 ? /* Swipe X */ 1 : /* Swipe Y */ 2;
  values[popSwitchGesture.identifier] = [DEValue valueWithInteger:gesture];

  // Default startValue and endValue based on layers position and size.
  DEPortModel *layerSizePort = [layerPatch findInputPortWithTag:DELayerPortTag::Size];
  DEPortModel *popSwitchStartValue = [popSwitch.instance findInputPortWithTag:DEPopSwitchPortTagStartValue];
  DEPortModel *popSwitchEndValue = [popSwitch.instance findInputPortWithTag:DEPopSwitchPortTagEndValue];
  if (layerSizePort && popSwitchStartValue && popSwitchEndValue) {
    // TODO(5935650): We cannot assume that the layer port values will be available.
    DEValue *position = layerPortValues[@(layerPositionPort.identifier)] ?: layerPositionPort.defaultValue;
    DEValue *size = layerPortValues[@(layerSizePort.identifier)] ?: layerSizePort.defaultValue;

    DEFloat startValue;
    DEFloat endValue;
    if (componentIndex == 0) { // Swipe X
      startValue = [position floatVec3Value].x;
      endValue = startValue + [size floatVec2Value].x / 2;
    } else { // Swipe Y
      startValue = [position floatVec3Value].y;
      endValue = startValue + [size floatVec2Value].y / 2;
    }
    values[popSwitchStartValue.identifier] = [DEValue valueWithFloat:startValue];
    values[popSwitchEndValue.identifier] = [DEValue valueWithFloat:endValue];
  }

  // Connect pop switch Value output to our layer, give it a reasonable position on screen
  CGPoint bindingLocation = {insertionPoint.x + 33, insertionPoint.y};

  // Collect what we have and pass it on
  DEInsertionModel *newInsertionModel = self;
  newInsertionModel = [newInsertionModel insertInstanceFromLibrary:popSwitch mainLookup:mainLookup];
  newInsertionModel = [newInsertionModel insertionModelWithValues:values.immutableCopy];

  // Set the focus to think we have the port on the pop switch selected
  DEIdentifier valuePort = [popSwitch.instance findOutputPortWithTag:DEPopSwitchPortTagValue].identifier;
  newInsertionModel = [newInsertionModel insertionModelWithFocus:[DEEditorFocus graphPort:valuePort
                                                                                  onPatch:popSwitch.instance.identifier
                                                                                  isInput:NO]];

  DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:layerPositionPort
                                                                                   patch:layerPatch
                                                                               component:componentIndex
                                                                       portBindingsState:bindingsState
                                                                   currentInsertionModel:newInsertionModel
                                                                             canvasState:canvasState];

  if (!intent.bindingAlreadyExists) {
    newInsertionModel = [connectionManager createBindingWithIntent:intent
                                                          position:bindingLocation
                                                      patchLibrary:patchLibrary];
  }

  return newInsertionModel;
}

- (nullable DEInsertionModel *)addLongPressForLayer:(DEPatchInstance *)layerPatch
                                       patchLibrary:(DEPatchLibrary *)patchLibrary
                                   atInsertionPoint:(CGPoint)insertionPoint
                            outputConnectionPatchId:(DEIdentifier)outputConnectionPatchId
                             outputConnectionPortId:(DEIdentifier)outputConnectionPortId
                                         mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  // Add Long Press
  DELibraryInstance longPress = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeLongPress];
  if (!longPress.instance) {
    return nil;
  }

  BOOL connectingFromExistingPatch =
    outputConnectionPortId != DEIdentifierInvalid && outputConnectionPatchId != DEIdentifierInvalid;

  if (connectingFromExistingPatch) {
    // Move the insertion point back so we don't overlap the existing patch
    // This is not perfect but better than overlapping
    insertionPoint.x -= kDELongPressPatchWidth;
  }

  CGPoint longPressPosition = bindingLocationForInsertion(insertionPoint);
  longPress.instance = [longPress.instance modelWithPosition:longPressPosition];

  DEInsertionModel *result = [self insertInstanceFromLibrary:longPress mainLookup:mainLookup];

  // Add interaction, Down connected to longPress
  DEIdentifier longPressDownInput = [longPress.instance firstInputPortID];
  result = [result _addInteractionPatchForLayer:layerPatch
                                   patchLibrary:patchLibrary
                               atInsertionPoint:insertionPoint
                                  outputPortTag:DEInteractionPortTagDown
                        outputConnectionPatchId:longPress.instance.identifier
                         outputConnectionPortId:longPressDownInput];

  // Connect Long Pressed patch to our designated output patch
  DEIdentifier longPressedPort = [longPress.instance firstOutputPortID];
  if (longPressedPort && connectingFromExistingPatch) {
    result = [result addConnection:[DEConnectionModel modelWithFromPortIdentifier:longPressedPort
                                                                ofPatchIdentifier:longPress.instance.identifier
                                                                 toPortIdentifier:outputConnectionPortId
                                                                ofPatchIdentifier:outputConnectionPatchId]];
  }

  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:longPress.instance.identifier]];
  return result;
}

- (nullable DEInsertionModel *)addDoubleTapForLayer:(DEPatchInstance *)layerPatch
                                       patchLibrary:(DEPatchLibrary *)patchLibrary
                                   atInsertionPoint:(CGPoint)insertionPoint
                            outputConnectionPatchId:(DEIdentifier)outputConnectionPatchId
                             outputConnectionPortId:(DEIdentifier)outputConnectionPortId
                                         mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  // Add Double Tap
  DELibraryInstance doubleTap = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeDoubleTap];
  if (!doubleTap.instance) {
    return nil;
  }

  BOOL connectingFromExistingPatch =
    outputConnectionPortId != DEIdentifierInvalid && outputConnectionPatchId != DEIdentifierInvalid;

  if (connectingFromExistingPatch) {
    // Move the insertion point back so we don't overlap the existing patch
    // This is not perfect but better than overlapping
    insertionPoint.x -= kDEDoubleTapPatchWidth;
  }
  CGPoint longPressPosition = bindingLocationForInsertion(insertionPoint);
  doubleTap.instance = [doubleTap.instance modelWithPosition:longPressPosition];

  DEInsertionModel *result = [self insertInstanceFromLibrary:doubleTap mainLookup:mainLookup];

  // Add interaction, Down connected to longPress
  DEIdentifier doubleTapInput = [doubleTap.instance firstInputPortID];
  result = [result _addInteractionPatchForLayer:layerPatch
                                   patchLibrary:patchLibrary
                               atInsertionPoint:insertionPoint
                                  outputPortTag:DEInteractionPortTagDown
                        outputConnectionPatchId:doubleTap.instance.identifier
                         outputConnectionPortId:doubleTapInput];

  // Connect Double Tapped patch to our designated output patch
  DEIdentifier doubleTappedPort = [doubleTap.instance firstOutputPortID];
  if (doubleTappedPort && connectingFromExistingPatch) {
    result = [result addConnection:[DEConnectionModel modelWithFromPortIdentifier:doubleTappedPort
                                                                ofPatchIdentifier:doubleTap.instance.identifier
                                                                 toPortIdentifier:outputConnectionPortId
                                                                ofPatchIdentifier:outputConnectionPatchId]];
  }

  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:doubleTap.instance.identifier]];
  return result;
}

- (DEInsertionModel *)addDragForLayer:(DEPatchInstance *)layerPatch
                         patchLibrary:(DEPatchLibrary *)patchLibrary
                        bindingsState:(DEPortBindingsState *)bindingsState
                     atInsertionPoint:(CGPoint)insertionPoint
                          canvasState:(nullable DECanvasStateModel *)canvasState
                    connectionManager:(DEEditorConnectionManager *)connectionManager
                           mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  // Interaction =
  DELibraryInstance drag = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeDrag];
  drag.instance = [drag.instance modelWithPosition:insertionPoint];

  // Find the layer input port
  DEPortModel *layerIDPort = [drag.instance findInputPortWithTag:DEDragPortTagLayerId];
  DEPortModel *positionPort = [drag.instance findOutputPortWithTag:DEDragPortTagPosition];

  DEPortModel *layerPositionPort = [layerPatch findInputPortWithTag:DELayerPortTag::Position];

  DEInsertionModel *result = [self insertInstanceFromLibrary:drag mainLookup:mainLookup];

  // Set the Layer ID port on the drag patch to the input layerPatch
  result = [result addValues:@{@(layerIDPort.identifier) : [DEValue valueWithUnstructured:@(layerPatch.identifier)]}];

  // Connect drag position output to our layer, give it a reasonable position on screen
  CGPoint bindingLocation = bindingLocationForInsertion(insertionPoint);

  // Set the focus temporarily to think we have the position port on the drag patch selected
  result = [result insertionModelWithFocus:[DEEditorFocus graphPort:positionPort.identifier
                                                            onPatch:drag.instance.identifier
                                                            isInput:NO]];

  DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:layerPositionPort
                                                                                   patch:layerPatch
                                                                               component:NSNotFound
                                                                       portBindingsState:bindingsState
                                                                   currentInsertionModel:result
                                                                             canvasState:canvasState];

  if (!intent.bindingAlreadyExists) {
    result = [connectionManager createBindingWithIntent:intent position:bindingLocation patchLibrary:patchLibrary];
  }

  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:drag.instance.identifier]];
  return result;
}

- (DEInsertionModel *)addLayerInfoForLayer:(DEPatchInstance *)layerPatch
                              patchLibrary:(DEPatchLibrary *)patchLibrary
                          atInsertionPoint:(CGPoint)insertionPoint
                                mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  // Layer Info Patch creation
  DELibraryInstance layerInfoPatch = [patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeLayerInfo];
  layerInfoPatch.instance = [layerInfoPatch.instance modelWithPosition:insertionPoint];

  // Find the layer input port
  DEPortModel *layerIDPort = [layerInfoPatch.instance findInputPortWithTag:diamond::engine::LayerPorts::LayerID];

  DEInsertionModel *result = [self insertInstanceFromLibrary:layerInfoPatch mainLookup:mainLookup];

  // Set the Layer ID port on the layer info patch to the input layerPatch
  result = [result addValues:@{@(layerIDPort.identifier) : [DEValue valueWithUnstructured:@(layerPatch.identifier)]}];

  result = [result insertionModelWithFocus:[DEEditorFocus graphPatch:layerInfoPatch.instance.identifier]];

  return result;
}

- (DEInsertionModel *)focus:(nullable DEEditorFocus *)focus
{
  return [self insertionModelWithFocus:focus];
}

- (DEInsertionModel *)focusInsertedLayersSinceInsertionModel:(DEInsertionModel *)insertionModel
{
  NSArray *existingIdentifiers = [insertionModel.patch.patchGraph.patches map:^id(DEPatchInstance *obj) {
    return @(obj.identifier);
  }];

  NSArray *toFocus = [self.patch.patchGraph.patches map:^id(DEPatchInstance *obj) {
    return [existingIdentifiers containsObject:@(obj.identifier)] ? nil : @(obj.identifier);
  }];

  return [self insertionModelWithFocus:[DEEditorFocus graphPatches:toFocus]];
}

- (DEPatchInstance *)updatePatch:(DEPatchInstance *)patch WithPortModel:(DEPortModel *)model
{
  return [patch modelWithInputs:[patch.inputs map:^id(DEPortModel *obj) {
                  if (obj.identifier == model.identifier) {
                    return model;
                  }
                  return obj;
                }]];
}

- (DEInsertionModel *)modelBySettingDefaultsToSetValuesOnPatch:(DEPatchInstance *)patch
                                                        values:(nullable NSDictionary *)values
{
  DEPatchInstance *updatedPatch = patch;
  for (DEPortModel *port in patch.inputs) {
    DEValue *value = values[@(port.identifier)];
    if (value) {
      DEPortModel *updatedPort = [port modelWithDefaultValue:value];
      updatedPatch = [self updatePatch:updatedPatch WithPortModel:updatedPort];
    }
  }
  return [self insertionModelWithPatch:updatedPatch];
}

- (DEInsertionModel *)modelByMergingIntoParentInsertionModel:(DEInsertionModel *)parentInsertionModel
                                      insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                                                  mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  return [self modelByMergingIntoParentInsertionModel:parentInsertionModel
                                            withFocus:parentInsertionModel.focus
                               insertInsideIfPossible:insertInsideIfPossible
                                           mainLookup:mainLookup];
}

- (DEInsertionModel *)modelByMergingIntoParentInsertionModel:(DEInsertionModel *)parentInsertionModel
                                                   withFocus:(nullable DEEditorFocus *)focus
                                      insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                                                  mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  DEPatchContainer *newCurrent = [parentInsertionModel.patch modelByMergingGraph:self.patch.patchGraph
                                                                  layerHierarchy:self.patch.layerHierarchy
                                                             withSelectedPatches:focus.selectedPatches ?: @[]
                                                               andMutationSource:DEMutationSourceUnknown
                                                          insertInsideIfPossible:insertInsideIfPossible
                                                                      mainLookup:mainLookup];

  DEInsertionModel *result = parentInsertionModel;
  result = [result insertionModelWithPatch:newCurrent];
  result = [result insertionModelWithValues:self.values];
  result = [result
    insertionModelWithChangedExternalComponents:[(self.changedExternalComponents
                                                    ?: @{}) dictionaryByAddingDictionary:(parentInsertionModel
                                                                                              .changedExternalComponents
                                                                                            ?: @{})]];
  return result;
}

// Passes the current container editor data into the block and updates it to be whatever is passed back.
- (DEInsertionModel *)modelByUpdatingEditorDataWithBlock:
  (DEPatchEditorData *_Nullable (^_Nonnull)(DEPatchEditorData *_Nullable editorData))editorDataBlock
{
  // Grab the current insertion model/patch.
  DEPatchContainer *currentContainer = self.patch;

  // Grab old editor data, call block with it to get new, bail if unchanged.
  DEPatchEditorData *oldEditorData = currentContainer.editorData;
  DEPatchEditorData *newEditorData = editorDataBlock(oldEditorData);
  if (oldEditorData == newEditorData || [oldEditorData isEqual:newEditorData]) {
    return self;
  }

  // Update the insertion model and return.
  currentContainer = [currentContainer modelByApplyingEditorData:newEditorData];
  return [self insertionModelWithPatch:currentContainer];
}

- (DEInsertionModel *)
  modelByDeconstructingInstanceWithIdentifier:(DEIdentifier)identifier
                                   mainLookup:(id<DEMainLookup>)mainLookup
                            portValuesManager:(DEPortValuesManager *)portValuesManager
                             outAddedPatchIDs:(NSArray<NSNumber *> *_Nullable __autoreleasing *_Nullable)addedPatchIDs
                                 invalidError:(NSError *_Nullable __autoreleasing *_Nullable)error
{
  // For now, components that have child layers are not allowed to be ungrouped, since we lose the child layers
  // Validate this first to ensure that we can process this component instance
  DEPatchInstance *const instance = [self.patch.patchGraph findPatchWithIdentifier:identifier];
  if (instance) {
    // See if this is a layer with child layers
    if (DELayer *const foundLayer = [self.patch.layerHierarchy find:identifier]) {
      if (foundLayer.sublayers.count > 0) {
        // This is an invalid component to ungroup
        if (error) {
          *error =
            [NSError errorWithDomain:@"com.Origami.ungroupComponent"
                                code:0
                   descriptionFormat:
                     @"%@ contains sublayers that would be lost during ungrouping. Remove sublayers and try again.",
                     instance.name];
        }
        // no-op
        return self;
      }
    }
  }
  DEComponentUpgradeResult *upgrade = [self.patch modelByDeconstructingInstanceWithIdentifier:identifier
                                                                                   mainLookup:mainLookup
                                                                            staticValueReader:portValuesManager
                                                                             outAddedPatchIDs:addedPatchIDs];

  DEInsertionModel *result = self;
  result = [result insertionModelWithPatch:upgrade.upgradedRootPatch];
  result = [result addValues:upgrade.portValuesToAdd];
  result = [result addPortValuesToRemove:upgrade.portValuesToRemove];
  return result;
}

- (DEInsertionModel *)modelByUngroupingLayers:(NSArray<NSNumber *> *)groups
                                      inPatch:(DEPatchContainer *)currentContainer
                            rendererInspector:(nullable DERendererInspector *)rendererInspector
                            bindingDataSource:(id<DEModelControllerBindingDataSource> _Nullable const)bindingDataSource
                            portValuesManager:(DEPortValuesManager *)portValuesManager
                                   mainLookup:(id<DEMainLookup>)mainLookup
{
  DEInsertionModel *result = self;
  DEPatchContainer *newModel = self.patch;
  DELayer *newLayerHierarchy = [currentContainer.layerHierarchy.root rootHierarchyWithGroupsUngrouped:groups
                                                                                     currentContainer:currentContainer];

  NSNumber *layerToFocus = nil;

  NSMutableDictionary<NSNumber *, DEValue *> *updatedValues = [NSMutableDictionary dictionary];
  DELayerHierarchy *layerHierarchy = currentContainer.layerHierarchy;
  for (NSNumber *oldParentId in groups) {
    DELayer *oldParent = [layerHierarchy find:oldParentId.deIdentifierValue];
    NSArray<NSNumber *> *_Nonnull layersToMove = [oldParent.allLayers map:^id(DELayer *obj) {
      return @(obj.identifier);
    }];

    if (layersToMove.count == 0) {
      continue;
    }

    // If we haven't found a child layer to focus, then grab the highest child layer
    // (which requires enumerating in reverse since these are bottom up) that is not
    // also a group being ungrouped, so we will focus the first remaining child layer.
    if (layerToFocus == nil) {
      for (NSNumber *layerID in layersToMove.reverseObjectEnumerator) {
        if (![groups containsObject:layerID]) {
          layerToFocus = layerID;
          break;
        }
      }
    }

    const DEIdentifier newParentId =
      [layerHierarchy findParentOfLayerWithIdentifier:oldParentId.deIdentifierValue].identifier;

    [updatedValues addEntriesFromDictionary:[currentContainer updatedValuesForMoving:layersToMove
                                                                            toParent:newParentId
                                                                   rendererInspector:rendererInspector
                                                                   bindingDataSource:bindingDataSource
                                                                   portValuesManager:portValuesManager
                                                                          mainLookup:mainLookup]];
  }

  newModel = [newModel modelByUpdatingLayerHierarchyRoot:newLayerHierarchy];

  NSSet<NSNumber *> *allDeletedPatches;
  newModel = [newModel modelByDeletingPatchesWithIdentifiers:groups outDeletedIdentifiers:&allDeletedPatches];

  // Search the old layer hierarchy for the layer to select now that the group is gone
  DEEditorFocus *newFocus;
  if (layerToFocus != nil) {
    newFocus = [DEEditorFocus layerPatch:layerToFocus.deIdentifierValue];
  } else if (DELayer *newSelection =
               [currentContainer.layerHierarchy findNewSelectionAfterDeletingLayers:allDeletedPatches]) {
    newFocus = [DEEditorFocus layerPatch:newSelection.identifier];
  } else {
    newFocus = [DEEditorFocus layers];
  }

  result = [[[result insertionModelWithPatch:newModel] insertionModelWithValues:updatedValues]
    insertionModelWithFocus:newFocus];
  return result;
}

- (DEInsertionModel *)_modelByUpdatingArtboard:(DECanvasStateModel *)artboardStateModel
                                canvasMetadata:(DECanvasEditorData *)canvasEditorData
{
  // First find the screen or component responsible for the Artboard
  // This can be the currentContainer (for components) or can be found inside the currentContainer (if it's root) for Screens
  const DEIdentifier patchForStateId = artboardStateModel.patchID;
  const bool isComponentArtboard = patchForStateId == self.patch.identifier;

  DEInsertionModel *model;
  DEPatchContainer *updatedCurrent;
  if (isComponentArtboard) {
    DEComponent *const patchForState = self.patch;
    DEPatchContainer *updatedPatch;
    DEPatchEditorData *ed = patchForState.editorData ?: [DEPatchEditorData emptyRootEditorData];
    ed = [ed withCanvasEditorData:canvasEditorData];
    updatedPatch = [patchForState modelByApplyingEditorData:ed];
    updatedCurrent = updatedPatch;
  } else {
    DEPatchInstance *const patchForState = [self.patch findPatchWithIdentifier:patchForStateId];
    DEPatchInstance *updatedPatch;
    DEPatchEditorData *ed = patchForState.editorData ?: [DEPatchEditorData emptyRootEditorData];
    ed = [ed withCanvasEditorData:canvasEditorData];
    updatedPatch = [patchForState modelByApplyingEditorData:ed];
    updatedCurrent = [self.patch modelByReplacingPatch:patchForState withPatch:updatedPatch];
  }
  model = [self insertionModelWithPatch:updatedCurrent];
  model = [model insertionModelWithCanvasState:artboardStateModel.stateID];
  return model;
}

- (DEInsertionModel *)modelByMovingArtboard:(DEIdentifier)artboardState
                                   position:(CGPoint)position
                              inComposition:(nullable DEComposition *)composition
{
  DECanvasStateModel *csm = [composition findCanvasState:artboardState];

  if (csm) {
    return [self _modelByUpdatingArtboard:csm
                           canvasMetadata:[[DECanvasEditorData alloc] initWithIdentifier:csm.stateID
                                                                                position:position
                                                                           resizableSize:csm.resizableSize]];
  }
  return self;
}

- (DEInsertionModel *)modelByResizingArtboard:(DEIdentifier)artboardState
                                         size:(CGSize)size
                                inComposition:(nullable DEComposition *)composition
{
  DECanvasStateModel *csm = [composition findCanvasState:artboardState];

  if (csm) {
    return [self _modelByUpdatingArtboard:csm
                           canvasMetadata:[[DECanvasEditorData alloc] initWithIdentifier:csm.stateID
                                                                                position:csm.absolutePosition
                                                                           resizableSize:size]];
  }
  return self;
}

- (DEInsertionModel *)modelByUpdatingSubpatch:(DEPatchInstance *)subpatch
{
  DEPatchContainer *updatedContainer = [self.patch modelWithUpdate:subpatch];
  return [self insertionModelWithPatch:updatedContainer];
}

- (DEInsertionModel *)modelByPushingDownConnectionsAndNonDefaultValues:(DEIdentifier)patch
                                                                  port:(DEIdentifier)port
                                                     portValuesManager:(DEPortValuesManager *)portValuesManager
                                                     connectionManager:(DEEditorConnectionManager *)connectionManager
{
  // Get all ports for the patch
  DEPatchInstance *patchInstance = [self.patch findPatchWithIdentifier:patch];
  NSArray<DEPortModel *> *inputs = patchInstance.inputs;

  // loop backward through input ports to push each port down one
  DEInsertionModel *insertionModel = self;
  for (NSUInteger i = inputs.count - 1; i > 0; i--) {
    if (inputs[i].identifier == port) {
      break;
    }
    DEConnectionModel *preNthConnectionModel = [self.patch findConnectionToInputPort:inputs[i - 1].identifier];

    // if we're transferring a connection down
    if (preNthConnectionModel) {
      // insert the preNthConnection, which now will be at input n
      insertionModel = [insertionModel addConnectionToPort:inputs[i].identifier
                                                  fromPort:preNthConnectionModel.fromPort];
      // remove the preNthConnection
      insertionModel = [connectionManager removeConnections:@[ preNthConnectionModel ]
                                      currentInsertionModel:insertionModel];
    }
    // if we're transferring a value down
    else if (DEValue *value = portValuesManager.staticPortValues[@(inputs[i - 1].identifier)]) {
      // remove the nth connection if it exists
      if (DEConnectionModel *nthConnectionModel = [self.patch findConnectionToInputPort:inputs[i].identifier]) {
        insertionModel = [connectionManager removeConnections:@[ nthConnectionModel ]
                                        currentInsertionModel:insertionModel];
      }

      // push down the port value
      insertionModel = [insertionModel addValues:@{@(inputs[i].identifier) : value}];
    }
    // if there is no value, it should be default, so we just remove the port value
    else {
      // remove the nth connection if it exists
      if (DEConnectionModel *nthConnectionModel = [self.patch findConnectionToInputPort:inputs[i].identifier]) {
        insertionModel = [connectionManager removeConnections:@[ nthConnectionModel ]
                                        currentInsertionModel:insertionModel];
      }

      // remove the port value from this port
      insertionModel = [insertionModel addPortValuesToRemove:[NSSet setWithObjects:@(inputs[i].identifier), nil]];
    }
  }
  return insertionModel;
}

@end
