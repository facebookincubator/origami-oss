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

#import <Model/DEGlobalBroadcasterToReceiversState.h>
#import <Model/DEIdentifier.h>
#import <Model/DEMainLookup.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPatchModel.h>
#import <Model/DEWirelessReceiver.h>
#import <Model/DIdentifierMutableDictionary.h>

@class DEComponentPublishingSystemInfoModel;
@class DEComposition;
@class DECompositionDiff;
@class DEConnectionModel;
@class DEModelController;
@class DEResourceManager;
@class DEValue;

NS_ASSUME_NONNULL_BEGIN

@protocol DEModelObserver <NSObject>

/// Callback fired after the root was updated via an Insertion Model
- (void)modelController:(DEModelController *)modelController
   didUpdateComposition:(DEComposition *)updatedComposition
               withDiff:(DECompositionDiff *)diff;

/// Callback fired after the Engine steps
- (void)modelControllerDidUpdateExecutionContext:(DEModelController *)modelController;

/// Called after loading system info from the document, or with nil if none was loaded.
- (void)modelController:(DEModelController *)modelController
      didLoadSystemInfo:(nullable DEComponentPublishingSystemInfoModel *)systemInfoModel;

/// Called after system info has been updated or cleared.
- (void)modelController:(DEModelController *)modelController
    didUpdateSystemInfo:(nullable DEComponentPublishingSystemInfoModel *)systemInfoModel;

/// Callback fired after one or more resource were added or deleted
- (void)modelController:(DEModelController *)modelController didUpdateResources:(DEResourceManager *)resourceManager;

/// Callback fired whenever the model controller gets updated patch loop counts with the updated patch loop counts.
- (void)modelController:(DEModelController *)modelController
  didUpdatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts;

/// Callback fired whenever the model controller gets updated layer loop counts with the updated layer loop counts.
- (void)modelController:(DEModelController *)modelController
  didUpdateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts;

/// Callback fired whenever the model controller gets updated looped ports.
- (void)modelController:(DEModelController *)modelController didUpdateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts;

/// Callback fired whenever the model controller gets updated backwards edges.
- (void)modelController:(DEModelController *)modelController
  didUpdateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges;

/// Callback fired whenever the model controller gets updated error patches.
- (void)modelController:(DEModelController *)modelController didUpdateErrorPatches:(NSArray<NSNumber *> *)errorPatches;

/// Callback fired when a new port value is committed. This will only be called if the value is different from oldValue.
- (void)modelController:(DEModelController *)modelController
  didCommitValueForPortId:(DEIdentifier)portID
              commitValue:(nullable DEValue *)value
                 oldValue:(nullable DEValue *)oldValue;

/// Callback fired when new connections are added.
- (void)modelController:(DEModelController *)modelController
      didAddConnections:(NSArray<DEConnectionModel *> *)connections;

/// Callback fired when new connections are removed.
- (void)modelController:(DEModelController *)modelController
   didRemoveConnections:(NSArray<DEConnectionModel *> *)connections;

/// Callback fired when user tried to edit an external component
- (void)modelControllerDidAttemptToEditExternalComponent:(DEModelController *)modelController;

@end

NS_ASSUME_NONNULL_END
