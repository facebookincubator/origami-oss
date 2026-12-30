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

#import "DVMirroringListener.h"

#import <memory>

#import <sys/utsname.h>

#import <UIKit/UIKit.h>

#import <Devices/FBAHDeviceInfo+JSON.h>
#import <Devices/FBAHDeviceInfo.h>
#import <Devices/FBAHDeviceType.h>
#import <Devices/FBAHPeertalkPeripheral.h>
#import <EngineAPI/CompositionAPI.h>
#import <EngineAPI/wire_version.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Log/DLog.h>
#import <Networking/peertalk_channel.h>
#import <Renderer/DRRendererEngineBridge.h>
#import <diamond/LiveSocket/FBAHConstant.h>
#import <diamond/dispatch/QueueApple.h>
#import <diamond/foundation/device_info_generated.h>
#import <diamond/foundation/resource_file.h>
#import <peertalk/PTChannel.h>

#import "DVCompositionReceiver.h"
#import "DVRendererViewController+Mirroring.h"
#import "DVRendererViewController.h"

NS_ASSUME_NONNULL_BEGIN

using namespace diamond;

@interface DVMirroringListener () <FBAHPeertalkPeripheralDelegate, DVCompositionReceiverDelegate>
@end

@implementation DVMirroringListener {
  NSURL *_directory;
  FBAHPeertalkPeripheral *_Nullable _peripheral;
  RemoteRendererClientChannel::Ptr _remoteChannel;
  DRRendererEngineBridge *_Nullable _remoteBridge;
  DVRendererViewController *_Nullable _player;
  DVCompositionReceiver *_Nullable _receiver;
}

- (instancetype)initWithPrototypesDirectory:(NSURL *)directory
{
  self = [super init];
  if (!self) {
    return self;
  }
  _directory = [directory copy];
  return self;
}

- (BOOL)isMirroring
{
  return _player != nil;
}

- (void)startListening
{
  if (_peripheral != nil) {
    return;
  }
  _peripheral = [[FBAHPeertalkPeripheral alloc] initWithPortNumber:FBAHRemotePortNumber];
  _peripheral.delegate = self;
  [_peripheral startListening];
}

+ (NSString *)_deviceModel
{
  struct utsname systemInfo;
  uname(&systemInfo);
  return [NSString stringWithCString:systemInfo.machine encoding:NSUTF8StringEncoding] ?: @"";
}

- (FBAHDeviceInfo *)_deviceInfo
{
  UIDevice *const device = [UIDevice currentDevice];
  UIScreen *const screen = UIScreen.mainScreen;
  const FBAHDeviceType type =
    device.userInterfaceIdiom == UIUserInterfaceIdiomPad ? FBAHDeviceTypeTablet : FBAHDeviceTypePhone;
  return [[FBAHDeviceInfo alloc] initWithName:device.name
                                   screenSize:@[ @(screen.bounds.size.width), @(screen.bounds.size.height) ]
                                  screenScale:@(screen.scale)
                                systemVersion:device.systemVersion
                                        model:[self.class _deviceModel]
                                    modelName:device.localizedModel
                                   apiVersion:@(diamond::WireAPIVersion)
                                         type:@(type)];
}

- (void)_setPlayer:(nullable DVRendererViewController *)player
{
  if (_player != nil) {
    [_player closePrototype];
    _player = nil;
    [self.delegate mirroringListenerDidStopMirroring:self];
  }
  _player = player;
  if (DVRendererViewController *activePlayer = player) {
    [self.delegate mirroringListener:self didStartMirroringWithViewController:activePlayer];
  }
}

- (void)_becomeViewerWithChannel:(id<FBAHChannel>)channel
{
  [_remoteBridge disconnect];
  auto callbackQueue = diamond::dispatch::QueueApple::create(
    "com.origami.viewer.mirroring.callback", diamond::dispatch::IQueue::Type::Serial, {.marked = true});
  auto engineQueue =
    diamond::dispatch::QueueApple::create("com.origami.viewer.mirroring.engine",
                                          diamond::dispatch::IQueue::Type::Serial,
                                          {.qos = diamond::dispatch::IQueue::QoS::UserInteraction, .marked = true});
  _remoteChannel = std::make_shared<RemoteRendererClientChannel>(channel, callbackQueue);
  DRRendererEngineBridge *const bridge = [[DRRendererEngineBridge alloc] initWithChannel:_remoteChannel
                                                                             engineQueue:std::move(engineQueue)
                                                                     engineCallbackQueue:std::move(callbackQueue)];
  _remoteBridge = bridge;
  [self _setPlayer:[[DVRendererViewController alloc] initWithRemoteEngineBridge:bridge]];
}

- (void)_resignViewer
{
  [self _setPlayer:nil];
  [_remoteBridge disconnect];
  _remoteBridge = nil;
}

#pragma mark - FBAHPeertalkPeripheralDelegate

- (void)peripheral:(FBAHPeertalkPeripheral *)peripheral didConnect:(id<FBAHChannel>)channel
{
  DLogDebug(@"Origami Studio connected");
}

- (void)peripheral:(FBAHPeertalkPeripheral *)peripheral didDisconnect:(id<FBAHChannel>)channel
{
  [self _resignViewer];
}

- (void)peripheral:(FBAHPeertalkPeripheral *)peripheral
                channel:(id<FBAHChannel>)channel
  didRecieveFrameOfType:(uint32_t)type
                    tag:(uint32_t)tag
                payload:(nullable PTData *)payload
{
  // The control frames are allowed to be empty; the wire decoders below need a buffer.
  PTData *const frameData = payload;
  switch (type) {
    case FBAHFrameTypeInfoRequestMessage:
      [self _replyWithDeviceInfoOnChannel:channel tag:tag];
      break;
    case FBAHFrameTypeBecomeViewer:
      [self _becomeViewerWithChannel:channel];
      break;
    case FBAHFrameTypePrototypeInformationDidChange:
      if (frameData != nil) {
        [_player updateMirroredDeviceInfo:diamond::engine::GetDeviceInfo(frameData.data)];
      }
      break;
    case FBAHFrameTypeResignViewer:
      [self _resignViewer];
      break;
    case FBAHFrameTypeReceiveCompositionData:
      if (_receiver == nil && frameData != nil) {
        _receiver = [[DVCompositionReceiver alloc] initWithManifest:frameData directory:_directory];
        _receiver.delegate = self;
        [_receiver openForWriting];
      }
      break;
    case FBAHFrameTypeReceiveCompositionResource:
      if (frameData != nil) {
        [_receiver writeResourceChunk:frameData];
      }
      break;
    case FBAHFrameTypeReceiveFont:
      if (frameData != nil) {
        [self _receiveFontChunk:frameData];
      }
      break;
    default:
      // Everything else is an engine message.
      if (_remoteChannel && frameData != nil) {
        _remoteChannel->processMessageResponse(channel, type, tag, frameData);
      }
      break;
  }
}

- (void)_replyWithDeviceInfoOnChannel:(id<FBAHChannel>)channel tag:(uint32_t)tag
{
  NSError *error = nil;
  NSData *const data = [NSJSONSerialization dataWithJSONObject:[[self _deviceInfo] dictionary] options:0 error:&error];
  if (data == nil) {
    DLogDebug(@"Could not reply with device info: %@", error);
    return;
  }
  dispatch_data_t const payload =
    dispatch_data_create(data.bytes, data.length, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
      [data self];
    });
  [channel sendFrameOfType:FBAHFrameTypeInfoRequestMessage tag:tag withPayload:payload callback:nil];
}

- (void)_receiveFontChunk:(PTData *)payload
{
  diamond::engine::WireReceiveCompositionResourceRequest request = {};
  diamond::deserialize(request, payload.length, static_cast<const unsigned char *>(payload.data));
  NSString *const fileName = diamond::toNSString(request.resourceName);
  if (fileName == nil) {
    return;
  }
  const diamond::engine::ResourceFile file = request.resourceFile;
  [_player receiveMirroredFontChunkForFileName:fileName
                                     totalSize:static_cast<NSUInteger>(request.resourceSize)
                                          data:[NSData dataWithBytes:file.data.data() length:file.dataSize]];
}

#pragma mark - DVCompositionReceiverDelegate

- (void)_finishReceiving
{
  _receiver = nil;
  [_peripheral.connectedChannel sendFrameOfType:FBAHFrameTypeReceivedCompositionResponse
                                            tag:0
                                    withPayload:nil
                                       callback:nil];
}

- (void)compositionReceiver:(DVCompositionReceiver *)receiver didFailWithError:(NSError *)error
{
  [self _finishReceiving];
}

- (void)compositionReceiver:(DVCompositionReceiver *)receiver didWritePrototypeToURL:(NSURL *)url
{
  [self _finishReceiving];
  [self.delegate mirroringListener:self didReceivePrototypeAtURL:url];
}

@end

NS_ASSUME_NONNULL_END
