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

#import <Foundation/Foundation.h>

#import "DEViewerOwner.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct {
  NSString *_Nonnull fileType;
} DERemoteCompositionInfo;

@class DEDeviceInfo;
@class FBAHDevice;
@protocol FBAHDiscovery;
@protocol DERemoteViewersObserver;

@interface DERemoteViewersManager : NSObject

+ (instancetype)sharedInstance;

@property (nonatomic, readonly, strong) NSArray<FBAHDevice *> *allDevices;

@property (nonatomic, readonly, strong) NSArray<id<FBAHDiscovery>> *discoveryServices;

/// Returns nil if there is no owner or the owner has no desired device.
- (nullable FBAHDevice *)desiredDeviceForViewerOwner:(nullable id<DEViewerOwner>)owner;

/// Setting a device transfers it from any previous owner. A nil device clears the owner's selection, and a nil
/// document ID omits the ID from the connection request. A nil owner leaves the selection unchanged.
- (void)setDesiredDevice:(nullable FBAHDevice *)device
          forViewerOwner:(nullable id<DEViewerOwner>)owner
              documentID:(nullable NSString *)documentID;

/// If the send completes, completion receives nil on success or an error on failure.
/// A nil device is ignored without calling completion.
- (void)sendCompositionFileWrapper:(NSFileWrapper *)wrapper
               withCompositionInfo:(DERemoteCompositionInfo)compositionInfo
                          toDevice:(nullable FBAHDevice *)device
                        completion:(void (^_Nullable)(NSError *_Nullable error))completion;

// Sends the given embedded font files to a device that is being mirrored, so the
// Viewer can register them with CoreText. Live mirroring streams render state
// rather than the bundle, so embedded fonts must be pushed explicitly.
- (void)sendFonts:(nullable NSArray<NSURL *> *)fontFileURLs toDevice:(nullable FBAHDevice *)device;

- (void)addObserver:(id<DERemoteViewersObserver>)observer;
- (void)removeObserver:(id<DERemoteViewersObserver>)observer;

- (void)updateDeviceInfo:(DEDeviceInfo *)deviceInfo;

- (void)disconnectDeviceChannel:(FBAHDevice *)device fromCurrentOwner:(id<DEViewerOwner>)currentOwner;

@end

@protocol DERemoteViewersObserver <NSObject>

// Devices or their statuses changed
- (void)remoteViewersManager:(DERemoteViewersManager *)manager remoteDevicesChanged:(NSArray<FBAHDevice *> *)allDevices;

- (void)remoteViewersManagerOwnersChanged:(DERemoteViewersManager *)manager;

- (void)remoteViewersManager:(DERemoteViewersManager *)manager didConnectToDevice:(FBAHDevice *)device;

- (void)remoteViewersManager:(DERemoteViewersManager *)manager remoteDeviceAvailable:(FBAHDevice *)device;

- (void)remoteViewersManagerDiscoveryServicesChanged:(DERemoteViewersManager *)manager;

@end

NS_ASSUME_NONNULL_END
