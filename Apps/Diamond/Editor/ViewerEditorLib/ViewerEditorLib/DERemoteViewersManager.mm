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

#import "DERemoteViewersManager.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DELightweightDeviceInfo.h>
#import <Devices/FBAHChannel.h>
#import <Devices/FBAHDeviceManager.h>
#import <Devices/FBAHiOSSimulatorDiscovery.h>
#import <Devices/FBAHiOSUSBDiscovery.h>
#import <Devices/NSObject+CollectionProxy.h>
#import <EngineAPI/CompositionAPI.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Log/DLog.h>
#import <Networking/DNRemoteCompositionWriter.h>
#import <DiamondPreferences/DEPreferences.h>
#import <diamond/LiveSocket/FBAHConstant.h>
#import <diamond/foundation/defs.h>
#import <diamond/foundation/device_info_generated.h>
#import <diamond/foundation/resource_file.h>

NS_ASSUME_NONNULL_BEGIN

@interface DERemoteViewersManager () <FBAHDeviceManagerObserver>

@end

@implementation DERemoteViewersManager {
  FBAHDeviceManager *_deviceManager;

  NSMapTable<id<DEViewerOwner>, FBAHDevice *> *_desiredDevices;
  // id<AHChannel> -> Connection
  NSMapTable<FBAHDevice *, id<FBAHChannel>> *_channelsForDevices;

  NSHashTable<id<DERemoteViewersObserver>> *_observers;

  DNRemoteCompositionWriter *_Nullable _remoteCompositionWriter;
}

+ (instancetype)sharedInstance
{
  static DERemoteViewersManager *instance;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    instance = [[self alloc] init];
  });
  return instance;
}

- (instancetype)init
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _observers = [NSHashTable weakObjectsHashTable];

  _deviceManager = [FBAHDeviceManager new];

  _desiredDevices =
    [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPersonality
                              valueOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPersonality
                                  capacity:3];

  _channelsForDevices =
    [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPersonality
                              valueOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPersonality
                                  capacity:3];

  FBAHiOSUSBDiscovery *const usbmuxd =
    [[FBAHiOSUSBDiscovery alloc] initWithRemotePortNumber:diamond::FBAHRemotePortNumber];
  [_deviceManager addDiscoveryService:usbmuxd];

#if DEBUG
  FBAHiOSSimulatorDiscovery *const simulator =
    [[FBAHiOSSimulatorDiscovery alloc] initWithLocalPortNumber:diamond::FBAHRemotePortNumber];
  [_deviceManager addDiscoveryService:simulator];
#endif

  [_deviceManager addDeviceObserver:self];

  return self;
}

- (NSArray<FBAHDevice *> *)allDevices
{
  return [_deviceManager allDiscoveredDevices];
}

- (NSArray<id<FBAHDiscovery>> *)discoveryServices
{
  return _deviceManager.discoveryServices;
}

- (nullable FBAHDevice *)firstAvailableDevice
{
  for (FBAHDevice *device in self.allDevices) {
    if (device.status == FBAHDeviceStatusAvailable && [self ownerForDevice:device] == nil) {
      return device;
    }
  }

  return nil;
}

- (nullable FBAHDevice *)desiredDeviceForViewerOwner:(nullable id<DEViewerOwner>)owner
{
  return owner ? [_desiredDevices objectForKey:owner] : nil;
}

- (nullable id<DEViewerOwner>)ownerForDevice:(FBAHDevice *)device
{
  for (id<DEViewerOwner> owner in _desiredDevices.keyEnumerator) {
    FBAHDevice *ownerDevice = [_desiredDevices objectForKey:owner];

    if ([ownerDevice.deviceIdentifier isEqual:device.deviceIdentifier]) {
      return owner;
    }
  }
  return nil;
}

- (void)updateDeviceInfo:(DEDeviceInfo *)deviceInfo
{
  for (FBAHDevice *const device in _desiredDevices.objectEnumerator) {
    const id<FBAHChannel> channel = [_channelsForDevices objectForKey:device];
    [channel sendFrameOfType:diamond::FBAHFrameTypePrototypeInformationDidChange
                         tag:0
                 withPayload:diamond::engine::dataFromDeviceInfo(deviceInfo)
                    callback:nil];
  }
}

// Remove associated from the device's channel and the owner
- (void)disconnectDeviceChannel:(FBAHDevice *)device fromCurrentOwner:(id<DEViewerOwner>)currentOwner
{
  DLogDebug(@"Should disconnect document %@ using device: %@", currentOwner, device);

  [currentOwner didDisconnectFromRemoteDeviceViewer:device];
}

- (void)_successConnectingToDevice:(FBAHDevice *)device channel:(id<FBAHChannel>)channel
{
  [_channelsForDevices setObject:channel forKey:device];

  [[self ownerForDevice:device] didConnectToRemoteDeviceViewer:device channel:channel];
}

- (void)_channelDidDisconnectFromDevice:(FBAHDevice *)device withOwner:(nullable id<DEViewerOwner>)ownerOrNil
{
  [_channelsForDevices removeObjectForKey:device];
  if (id<DEViewerOwner> owner = ownerOrNil) {
    [self disconnectDeviceChannel:device fromCurrentOwner:owner];
    [_desiredDevices removeObjectForKey:owner];
  }
}

// We have to cull these because the owner will have already gone to nil in our lookup table when it's deallocating
- (void)_cullUnownedConnections
{
  NSMutableSet *unownedDevices = [NSMutableSet set];
  for (FBAHDevice *device in _channelsForDevices) {
    if ([self ownerForDevice:device] == nil) {
      [unownedDevices addObject:device];
    }
  }
  for (FBAHDevice *device in unownedDevices) {
    if ([self ownerForDevice:device] == nil) {
      id<FBAHChannel> channel = [_channelsForDevices objectForKey:device];
      DLogDebug(@"Culling unowned channel: %@", channel);
      [channel sendFrameOfType:diamond::FBAHFrameTypeResignViewer tag:0 withPayload:nil callback:nil];
    }
  }
}

- (void)setDesiredDevice:(nullable FBAHDevice *)deviceOrNil
          forViewerOwner:(nullable id<DEViewerOwner>)ownerOrNil
              documentID:(nullable NSString *)documentID
{
  id<DEViewerOwner> owner = ownerOrNil;
  if (!owner) {
    return;
  }

  FBAHDevice *device = deviceOrNil;
  FBAHDevice *currentDeviceForNewOwner = [_desiredDevices objectForKey:owner];
  id<DEViewerOwner> existingOwnerForDevice = device ? [self ownerForDevice:device] : nil;

  // No change.
  if (owner == existingOwnerForDevice) {
    return;
  }

  if (device && existingOwnerForDevice) {
    [self disconnectDeviceChannel:device fromCurrentOwner:existingOwnerForDevice];
    [_desiredDevices removeObjectForKey:existingOwnerForDevice];
  }

  if (currentDeviceForNewOwner) {
    [self disconnectDeviceChannel:currentDeviceForNewOwner fromCurrentOwner:owner];
  }

  if (device) {
    [_desiredDevices setObject:device forKey:owner];
  } else {
    [_desiredDevices removeObjectForKey:owner];
  }

  [self _cullUnownedConnections];

  if (device) {
    auto __weak weakSelf = self;
    __weak id<DEViewerOwner> _Nullable weakOwner = owner;
    [_deviceManager connectDevice:device
      onConnect:^(id<FBAHChannel> channel) {
        __strong auto strongSelf = weakSelf;
        if (!strongSelf) {
          return;
        }
        DCLogDebug(@"Connected to remote device!");

        [strongSelf _becomeViewerWithDocumentID:documentID
                                        channel:channel
                                     completion:^(NSError *error) {
                                       DLogError(@"Failed to become viewer with error: %@", error.description);
                                     }];

        [strongSelf _successConnectingToDevice:device channel:channel];
        [[strongSelf notify] remoteViewersManager:strongSelf didConnectToDevice:device];
      }
      onDisconnect:^(id<FBAHChannel> channel, NSError *_Nullable error) {
        DCLogDebug(@"Disconnected from remote device!");
        [weakSelf _channelDidDisconnectFromDevice:device withOwner:weakOwner];
      }];
  }

  [[self notify] remoteViewersManagerOwnersChanged:self];
}

- (void)discovery:(id<FBAHDiscovery>)discovery lostDevice:(FBAHDevice *)device
{
  DLogDebug(@"Remote viewers manager - lost: %@", device);

  // Any document that had this device loses it

  [self _disconnectDeviceIfOwned:device];

  [self.notify remoteViewersManager:self remoteDevicesChanged:self.allDevices];
}

- (void)discovery:(id<FBAHDiscovery>)discovery discoveredDevice:(FBAHDevice *)device
{
  DLogDebug(@"Remote viewers manager - found: %@", device);

  [self.notify remoteViewersManager:self remoteDevicesChanged:self.allDevices];
}

- (void)discovery:(id<FBAHDiscovery>)discovery updatedDevice:(FBAHDevice *)device staleDevice:(FBAHDevice *)staleDevice
{
  // If device updated to no longer be available, make sure we disown it if it is owned.
  if (device.status != FBAHDeviceStatusAvailable) {
    [self _disconnectDeviceIfOwned:device];
  }

  [self.notify remoteViewersManager:self remoteDevicesChanged:self.allDevices];

  // If this device has become active and is not already owned, then also notify that the device is available.
  if (device.status != staleDevice.status && device.status == FBAHDeviceStatusAvailable &&
      [self ownerForDevice:device] == nil) {
    [self.notify remoteViewersManager:self remoteDeviceAvailable:device];
  }

  id<FBAHChannel> channel = [_channelsForDevices objectForKey:staleDevice];
  if (channel) {
    [_channelsForDevices removeObjectForKey:staleDevice];
    [_channelsForDevices setObject:channel forKey:device];
  }
}

- (void)discovery:(id<FBAHDiscovery>)discovery
  viewerAppForegroundedForDevice:(nullable FBAHDevice *)deviceOrNil
                         channel:(nullable id<FBAHChannel>)channelOrNil
{
  FBAHDevice *device = deviceOrNil;
  id<FBAHChannel> channel = channelOrNil;
  if (!device || !channel) {
    return;
  }

  const id<DEViewerOwner> existingOwnerForDevice = [self ownerForDevice:device];
  if (!existingOwnerForDevice) {
    // If no opened document at the moment, return early
    return;
  }

  [self _becomeViewerWithDocumentID:@""
                            channel:channel
                         completion:^(NSError *error) {
                           DLogError(@"Failed to become viewer with error: %@", error.description);
                         }];
}

- (void)_disconnectDeviceIfOwned:(FBAHDevice *)device
{
  id<DEViewerOwner> owner = nil;

  // If we find an owner, we'll mutate _desiredDevices, so handle after the loop.
  for (id<DEViewerOwner> candidateOwner in [_desiredDevices keyEnumerator]) {
    FBAHDevice *ownerDevice = [_desiredDevices objectForKey:candidateOwner];
    if ([ownerDevice.deviceIdentifier isEqual:device.deviceIdentifier]) {
      owner = candidateOwner;
      break;
    }
  }

  if (owner) {
    [self setDesiredDevice:nil forViewerOwner:owner documentID:nil];
    [owner didDisconnectFromRemoteDeviceViewer:device];
  }
}

- (void)discovery:(id<FBAHDiscovery>)discovery updatedStatus:(FBAHDiscoveryStatus)status
{
  [self.notify remoteViewersManagerDiscoveryServicesChanged:self];
}

#pragma mark - Sending Composition

- (void)sendCompositionFileWrapper:(NSFileWrapper *)wrapper
               withCompositionInfo:(DERemoteCompositionInfo)compositionInfo
                          toDevice:(nullable FBAHDevice *)deviceOrNil
                        completion:(void (^_Nullable)(NSError *_Nullable error))completion
{
  FBAHDevice *device = deviceOrNil;
  if (!device) {
    return;
  }

  id<FBAHChannel> existingChannelForDevice = [_channelsForDevices objectForKey:device];
  if (!existingChannelForDevice) {
    auto __weak weakSelf = self;
    [_deviceManager connectDevice:device
      onConnect:^(id<FBAHChannel> channel) {
        DCLogDebug(@"Connected to remote device!");
        auto strongSelf = weakSelf;
        [strongSelf _successConnectingToDevice:device channel:channel];
        [strongSelf sendCompositionFileWrapper:wrapper
                           withCompositionInfo:compositionInfo
                                      toDevice:device
                                    completion:completion];
      }
      onDisconnect:^(id<FBAHChannel> channel, NSError *_Nullable disconnectError) {
        DCLogDebug(@"Disconnected from remote device!");
        [weakSelf _channelDidDisconnectFromDevice:device withOwner:nil];
      }];
    return;
  }

  [self sendCompositionFileWrapper:wrapper
               withCompositionInfo:compositionInfo
                          toDevice:device
                           channel:existingChannelForDevice
                        completion:completion];
}

- (void)sendCompositionFileWrapper:(NSFileWrapper *)wrapper
               withCompositionInfo:(DERemoteCompositionInfo)compositionInfo
                          toDevice:(FBAHDevice *)device
                           channel:(id<FBAHChannel>)channel
                        completion:(void (^_Nullable)(NSError *_Nullable error))completion
{
  _remoteCompositionWriter =
    [[DNRemoteCompositionWriter alloc] initWithCompositionFileWrapper:wrapper forFileType:compositionInfo.fileType];

  auto __weak weakSelf = self;
  [_remoteCompositionWriter sendCompositionOverChannel:channel
                                            completion:^(NSError *_Nullable error) {
                                              if (completion) {
                                                completion(error);
                                              }
                                              DERemoteViewersManager *strongSelf = weakSelf;
                                              if (strongSelf == nil) {
                                                return;
                                              }
                                              strongSelf->_remoteCompositionWriter = nil;
                                            }];
}

- (void)_becomeViewerWithDocumentID:(nullable NSString *)documentID
                            channel:(id<FBAHChannel>)channel
                         completion:(void (^_Nullable)(NSError *error))completion
{
  dispatch_data_t rawData = nil;
  if (documentID.length) {
    NSData *data = [documentID dataUsingEncoding:NSUTF8StringEncoding];
    rawData = dispatch_data_create(data.bytes, data.length, nil, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
  }

  [channel sendFrameOfType:diamond::FBAHFrameTypeBecomeViewer
                       tag:0
               withPayload:rawData
                  callback:^(NSError *_Nullable error) {
                    if (NSError *sendError = error) {
                      dispatch_async(dispatch_get_main_queue(), ^{
                        if (completion) {
                          completion(sendError);
                        }
                      });
                    }
                  }];
}

#pragma mark - Sending Fonts

- (void)sendFonts:(nullable NSArray<NSURL *> *)fontFileURLs toDevice:(nullable FBAHDevice *)deviceOrNil
{
  FBAHDevice *device = deviceOrNil;
  if (fontFileURLs.count == 0 || !device) {
    return;
  }

  id<FBAHChannel> channel = [_channelsForDevices objectForKey:device];
  if (!channel) {
    return;
  }

  for (NSURL *fontURL in fontFileURLs) {
    NSData *fontData = [NSData dataWithContentsOfURL:fontURL];
    if (fontData.length == 0) {
      continue;
    }

    // fromNSString is nil-safe (a nil lastPathComponent yields ""); skip fonts
    // we can't name rather than sending an empty resource name.
    std::string resourceName = diamond::fromNSString(fontURL.lastPathComponent);
    if (resourceName.empty()) {
      continue;
    }
    const uint8_t *bytes = static_cast<const uint8_t *>(fontData.bytes);
    diamond::engine::ResourceFile resourceFile = {
      .type = diamond::engine::ResourceFileType::MAIN,
      .data = std::vector<uint8_t>(bytes, bytes + fontData.length),
      .cacheFileName = resourceName,
    };

    const diamond::engine::SizeType totalSize = resourceFile.data.size();
    for (diamond::engine::SizeType byteOffset = 0; byteOffset < totalSize;
         byteOffset += diamond::engine::ResourceChunkSize) {
      diamond::engine::WireReceiveCompositionResourceRequest request = {
        .compositionName = "",
        .resourceName = resourceName,
        .resourceSize = totalSize,
        .resourceFile = resourceFile.withDataInRange(byteOffset, diamond::engine::ResourceChunkSize),
      };

      unsigned char *tempBuffer = NULL;
      size_t bufferSize = 0;
      diamond::serialize(request, bufferSize, tempBuffer);

      dispatch_data_t data = dispatch_data_create(tempBuffer, bufferSize, nil, DISPATCH_DATA_DESTRUCTOR_FREE);
      [channel sendFrameOfType:diamond::FBAHFrameTypeReceiveFont tag:0 withPayload:data callback:nil];
    }
  }
}

#pragma mark -

- (id<DERemoteViewersObserver>)notify
{
  return [_observers proxyForProtocol:@protocol(DERemoteViewersObserver)];
}

- (void)addObserver:(id<DERemoteViewersObserver>)observer
{
  [_observers addObject:observer];

  // Broadcast the current available devices to the observer
  [observer remoteViewersManager:self remoteDevicesChanged:self.allDevices];

  // Notify the observer if we have an available device
  // allowing it to connect if it wants to
  FBAHDevice *available = [self firstAvailableDevice];
  if (available) {
    [observer remoteViewersManager:self remoteDeviceAvailable:available];
  }
}

- (void)removeObserver:(id<DERemoteViewersObserver>)observer
{
  [_observers removeObject:observer];
}

@end

NS_ASSUME_NONNULL_END
