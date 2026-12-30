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

#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorModel/DEInsertionModel.h>
#import <Model/DEComposition.h>
#import <Model/DEIdentifier.h>
#import <Model/DETypeInfo.h>

@class DEPatchPrototypeNameLookup;
@class DEPortModel;
@protocol DEMainLookup;

NS_ASSUME_NONNULL_BEGIN

@interface DEInsertionModel (WirelessMutations)

/// Replaces every cable from an output with one local broadcaster and a receiver at each destination.
- (instancetype)replaceOutputPortWithBroadcaster:(DEIdentifier)portID
                                    patchLibrary:(DEPatchLibrary *)patchLibrary
                                      nameLookup:(DEPatchPrototypeNameLookup *)nameLookup
                             broadcasterPosition:(CGPoint)broadcasterPosition
                                receiverPosition:(CGPoint(NS_NOESCAPE ^)(DEPatchInstance *_Nonnull receiver,
                                                                         DEIdentifier inputPortID))receiverPosition
                                      mainLookup:(nullable id<DEMainLookup>)mainLookup;

- (instancetype)customNamedBroadcasterForPatch:(DEPatchInstance *)patch
                                    nameLookup:(DEPatchPrototypeNameLookup *)lookup
                                          port:(nullable DEPortModel *)port;

/// Picking a local broadcaster in a wireless receiver's menu: the receiver's link (its hidden input) connects to the
/// broadcaster, the receiver takes the broadcaster's type, and it becomes local. Returns nil if either patch or the
/// required receiver variant is missing.
- (nullable instancetype)modelWithWirelessReceiver:(DEIdentifier)receiverId
                       connectedToLocalBroadcaster:(DEIdentifier)broadcasterId
                                      patchLibrary:(DEPatchLibrary *)patchLibrary
                                       composition:(nullable DEComposition *)composition;

/// Picking None in a global wireless receiver's menu: its connection goes, it is named "None" and it becomes local.
- (instancetype)modelByUnlinkingGlobalWirelessReceiver:(DEIdentifier)receiverId
                                           composition:(nullable DEComposition *)composition;

/// Method that is called when the selected broadcaster on a wireless receiver's menu changes
- (instancetype)modelWithWirelessReceiver:(DEIdentifier)receiverId
     connectedToGlobalBroadcasterWithType:(DETypeInfo *)broadcasterTypeInfo
                                  andName:(NSString *)broadcasterName
                         withPatchLibrary:(DEPatchLibrary *)patchLibrary
                     andPortValuesManager:(DEPortValuesManager *)portValuesmanager
                              composition:(nullable DEComposition *)composition;

/// Method that updates the global variable state with the appropriate connections between global receivers and broadcasters after the appropriate insertions and mutations are made
- (instancetype)syncGlobalVariableState;

@end

NS_ASSUME_NONNULL_END
