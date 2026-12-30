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

#import "DEInsertionModel+WirelessMutations.h"

#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEInsertionModel+ConnectionMutations.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchContainer+ComponentMutations.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+MutationsWithLibrary.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DEConnectionModel.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DEEngineTypes.h>
#import <Model/DEGlobalVariableSyncer.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEWirelessBroadcastState.h>

@implementation DEInsertionModel (WirelessMutations)

- (nullable instancetype)modelWithWirelessReceiver:(DEIdentifier)receiverId
                       connectedToLocalBroadcaster:(DEIdentifier)broadcasterId
                                      patchLibrary:(DEPatchLibrary *)patchLibrary
                                       composition:(nullable DEComposition *)composition
{
  DEPatchInstance *receiver = [self.patch findPatchWithIdentifier:receiverId];
  DEPatchInstance *const broadcaster = [self.patch findPatchWithIdentifier:broadcasterId];
  if (!receiver || !broadcaster) {
    return nil;
  }
  DEPatchContainer *newCurrent = self.patch;

  // Delete connection to previous broadcaster, if one exists.
  DEPortModel *const receiverPort = [DEWirelessBroadcastState receiverPort:receiver];
  if (DEConnectionModel *const existingConnection = [newCurrent findConnectionToInputPort:receiverPort.identifier]) {
    newCurrent = [newCurrent modelByDeletingConnection:existingConnection];
  }

  // If this was bound to a variable, it'll probably have some associated patches to delete with in its editor data, so remove those.
  receiver = [receiver modelByApplyingEditorData:[receiver.editorData withDeleteWith:nil]];
  newCurrent = [newCurrent modelWithUpdate:receiver];

  DEPortModel *const broadcasterPort = [DEWirelessBroadcastState broadcasterPort:broadcaster];
  newCurrent =
    [newCurrent modelByAddingConnection:[DEConnectionModel modelWithFromPortIdentifier:broadcasterPort.identifier
                                                                     ofPatchIdentifier:broadcaster.identifier
                                                                      toPortIdentifier:receiverPort.identifier
                                                                     ofPatchIdentifier:receiver.identifier]];

  // Make sure that the receiver has the same type/subtype as the new broadcaster.
  if (receiver.typeVariant != broadcaster.typeVariant ||
      !DEValueSubtypesAreEqual(receiver.subtypeVariant, broadcaster.subtypeVariant)) {
    DEPatchInstance *const newReceiver = [receiver modelByChangingVariantType:broadcaster.typeVariant
                                                                      subtype:broadcaster.subtypeVariant
                                                            usingPatchLibrary:patchLibrary];
    if (!newReceiver) {
      return nil;
    }
    newCurrent = [newCurrent modelByReplacingPatch:receiver withPatch:newReceiver];
  }

  DEInsertionModel *insertionModel = [self insertionModelWithPatch:newCurrent];
  if (![receiver isLocalWirelessReceiver]) {
    insertionModel = [insertionModel changeVariableScope:DEPatchEditorDataVariableScope::Local
                                                forPatch:receiverId
                                             composition:composition];
  }
  return insertionModel;
}

- (instancetype)replaceOutputPortWithBroadcaster:(DEIdentifier)portID
                                    patchLibrary:(DEPatchLibrary *)patchLibrary
                                      nameLookup:(DEPatchPrototypeNameLookup *)nameLookup
                             broadcasterPosition:(CGPoint)broadcasterPosition
                                receiverPosition:(CGPoint(NS_NOESCAPE ^)(DEPatchInstance *_Nonnull receiver,
                                                                         DEIdentifier inputPortID))receiverPosition
                                      mainLookup:(nullable id<DEMainLookup>)mainLookup
{
  DEPatchInstance *source = [self.patch findPatchForPortIdentifier:portID];
  DEPortModel *output = [source findOutputPort:portID];
  if (!output) {
    return self;
  }

  DEPatchLibraryMain *broadcasterMain = [patchLibrary variantPatchForPrototype:DEPatchPrototypeWirelessBroadcaster
                                                                  withPortType:output.typeInfo.type
                                                             preferPortSubtype:output.typeInfo.subtype];
  DEPatchLibraryMain *receiverMain = [patchLibrary variantPatchForPrototype:DEPatchPrototypeWirelessReceiver
                                                               withPortType:output.typeInfo.type
                                                          preferPortSubtype:output.typeInfo.subtype];
  NSArray<DEConnectionModel *> *connections = [self.patch findConnectionsFromOutputPort:portID];
  const NSUInteger connectionCount = connections.count;
  if (!broadcasterMain || (connectionCount > 0 && !receiverMain)) {
    return self;
  }

  DELibraryInstance broadcaster = [broadcasterMain newUniqueInstance];
  broadcaster.instance = [broadcaster.instance modelWithPosition:broadcasterPosition];
  DEPortModel *broadcasterInput = broadcaster.instance.inputs.firstObject;
  DEPortModel *broadcasterOutput = [DEWirelessBroadcastState broadcasterPort:broadcaster.instance];
  if (!broadcasterInput || !broadcasterOutput || broadcasterInput.typeInfo.type != output.typeInfo.type ||
      !DEValueSubtypesAreEqual(broadcasterInput.typeInfo.subtype, output.typeInfo.subtype)) {
    return self;
  }

  DELibraryInstance firstReceiver = {};
  if (connectionCount > 0) {
    firstReceiver = [receiverMain newUniqueInstance];
    DEPortModel *receiverInput = [DEWirelessBroadcastState receiverPort:firstReceiver.instance];
    DEPortModel *receiverOutput = firstReceiver.instance.outputs.firstObject;
    if (!receiverInput || !receiverOutput || receiverOutput.typeInfo.type != output.typeInfo.type ||
        !DEValueSubtypesAreEqual(receiverOutput.typeInfo.subtype, output.typeInfo.subtype)) {
      return self;
    }
  }

  DEInsertionModel *model = [self insertInstanceFromLibrary:broadcaster
                                                      focus:self.focus
                                             mutationSource:DEMutationSourceUnknown
                                                 mainLookup:mainLookup];
  model = [model customNamedBroadcasterForPatch:broadcaster.instance nameLookup:nameLookup port:output];
  model = [model addConnectionToPort:broadcasterInput.identifier fromPort:portID];

  for (NSUInteger i = 0; i < connectionCount; i++) {
    DEConnectionModel *connection = connections[i];
    DELibraryInstance receiver = i == 0 ? firstReceiver : [receiverMain newUniqueInstance];
    DEPortModel *receiverInput = [DEWirelessBroadcastState receiverPort:receiver.instance];
    DEPortModel *receiverOutput = receiver.instance.outputs.firstObject;
    receiver.instance = [receiver.instance modelWithPosition:receiverPosition(receiver.instance, connection.toPort)];
    model = [model insertInstanceFromLibrary:receiver
                                       focus:self.focus
                              mutationSource:DEMutationSourceUnknown
                                  mainLookup:mainLookup];
    model = [model insertionModelWithPatch:[model.patch modelByDeletingConnection:connection]];
    model = [model addConnectionToPort:receiverInput.identifier fromPort:broadcasterOutput.identifier];
    model = [model addConnectionToPort:connection.toPort fromPort:receiverOutput.identifier];
  }

  return [model insertionModelWithFocus:[DEEditorFocus graphPatchTitle:broadcaster.instance.identifier]];
}

- (instancetype)customNamedBroadcasterForPatch:(DEPatchInstance *)patch
                                    nameLookup:(DEPatchPrototypeNameLookup *)lookup
                                          port:(nullable DEPortModel *)port
{
  // Default wireless broadcasters have an empty name, which indicates that they have not been configured.
  __block NSString *name = @"";
  // If connected to a patch with a custom name, use that instead.
  if (port) {
    [self.patch
      findPortIdentifier:port.identifier
               withBlock:^(DEPortModel *foundPort, DEPatchInstance *connectedPatch, BOOL isInput, NSUInteger idx) {
                 if ([lookup patchHasCustomName:connectedPatch]) {
                   name = connectedPatch.name;
                 }
               }];
  }

  // Update the wireless broadcaster patch in our model
  DEPatchContainer *updated = [self.patch modelWithUpdate:[patch modelByChangingName:name]];
  return [self insertionModelWithPatch:updated];
}

- (instancetype)modelWithWirelessReceiver:(DEIdentifier)receiverId
     connectedToGlobalBroadcasterWithType:(DETypeInfo *)broadcasterTypeInfo
                                  andName:(NSString *)broadcasterName
                         withPatchLibrary:(DEPatchLibrary *)patchLibrary
                     andPortValuesManager:(DEPortValuesManager *)portValuesManager
                              composition:(nullable DEComposition *)composition
{
  DEInsertionModel *insertion = self;
  insertion = [insertion setName:broadcasterName forPatch:receiverId];

  // Change the type
  insertion = [insertion changeTypeInfo:broadcasterTypeInfo
                               forPatch:receiverId
                           patchLibrary:patchLibrary
                             portValues:portValuesManager.portValues];

  // Change the scope if not already global
  DEPatchInstance *receiver = [insertion.patch findPatchWithIdentifier:receiverId];
  if (![receiver isGlobalWirelessReceiver]) {
    insertion = [insertion changeVariableScope:DEPatchEditorDataVariableScope::Global
                                      forPatch:receiverId
                                   composition:composition];
  }

  return insertion;
}

- (instancetype)modelByUnlinkingGlobalWirelessReceiver:(DEIdentifier)receiverId
                                           composition:(nullable DEComposition *)composition
{
  DEPatchInstance *const receiver = [self.patch findPatchWithIdentifier:receiverId];
  if (!receiver) {
    return self;
  }
  DEPatchContainer *newCurrent = self.patch;

  // Delete previous connection, if one exists.
  DEPortModel *const receiverPort = [DEWirelessBroadcastState receiverPort:receiver];
  if (DEConnectionModel *const existingConnection = [newCurrent findConnectionToInputPort:receiverPort.identifier]) {
    newCurrent = [newCurrent modelByDeletingConnection:existingConnection];
  }
  DEInsertionModel *insertionModel = [self insertionModelWithPatch:newCurrent];

  // Set the name to "None".  The global variable sync will be triggered in DEModelController to remove all unused exposed global proxy ports.
  insertionModel = [insertionModel setName:@"None" forPatch:receiverId];
  // Change the scope back to local
  return [insertionModel changeVariableScope:DEPatchEditorDataVariableScope::Local
                                    forPatch:receiverId
                                 composition:composition];
}

- (instancetype)syncGlobalVariableState
{
  DEPatchContainer *newCurrent = self.patch;
  newCurrent = [DEGlobalVariableSyncer syncGlobalVariables:newCurrent];

  // Return the modified insertion model
  return [self insertionModelWithPatch:newCurrent];
}

@end
