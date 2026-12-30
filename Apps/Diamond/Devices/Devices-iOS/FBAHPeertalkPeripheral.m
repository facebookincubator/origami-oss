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

#import "FBAHPeertalkPeripheral.h"

#import <Devices/FBAHPeertalkChannel.h>
#import <Log/DLog.h>

NS_ASSUME_NONNULL_BEGIN

@interface FBAHPeertalkPeripheral () <PTChannelDelegate>

@end

@implementation FBAHPeertalkPeripheral {
  PTChannel *_Nullable _listenChannel;

  // Only allow one channel to connect
  FBAHPeertalkChannel *_Nullable _connectedChannel;

  uint32_t _portNumber;
}

- (instancetype)initWithPortNumber:(uint32_t)portNumber
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _portNumber = portNumber;

  return self;
}

- (void)startListening
{
  if (_listenChannel) {
    DLogDebug(@"Already listening");
    return;
  }

  PTChannel *channel = [PTChannel channelWithDelegate:self];

  channel.userInfo = [NSString stringWithFormat:@"127.0.0.1:%d", _portNumber];

  [channel listenOnPort:_portNumber
            IPv4Address:INADDR_LOOPBACK
               callback:^(NSError *_Nullable error) {
                 if (error) {
                   DLogDebug(@"peertalk error: %@", error);
                 } else {
                   DLogDebug(@"peertalk listening on 127.0.0.1:%d", self->_portNumber);
                   self->_listenChannel = channel;
                 }
               }];
}

- (nullable id<FBAHChannel>)connectedChannel
{
  return _connectedChannel;
}

- (void)stopListening
{
  [_listenChannel cancel];
  _listenChannel = nil;
}

- (void)ioFrameChannel:(PTChannel *)channel
  didReceiveFrameOfType:(uint32_t)type
                    tag:(uint32_t)tag
                payload:(nullable PTData *)payload
{
  FBAHPeertalkChannel *const connectedChannel = _connectedChannel;
  if (connectedChannel && channel == connectedChannel.channel) {
    [_delegate peripheral:self channel:connectedChannel didRecieveFrameOfType:type tag:tag payload:payload];
  }
}

- (void)ioFrameChannel:(PTChannel *)channel didEndWithError:(nullable NSError *)error
{
  FBAHPeertalkChannel *const connectedChannel = _connectedChannel;
  PTChannel *const listenChannel = _listenChannel;
  if (connectedChannel && channel == connectedChannel.channel) {
    [self.delegate peripheral:self didDisconnect:connectedChannel];
    _connectedChannel = nil;
  } else if (channel == listenChannel) {
    DLogDebug(@"lost our listening channel");
    _listenChannel = nil;
  }
}

- (void)ioFrameChannel:(PTChannel *)channel
   didAcceptConnection:(PTChannel *)otherChannel
           fromAddress:(PTAddress *)address
{
  // For now, allow all connections unless we already have a connected channel.
  if (_connectedChannel) {
    DLogDebug(@"Refusing connection; %@ because we're already connected to %@", channel, _connectedChannel.channel);
    return;
  }

  FBAHPeertalkChannel *const connectedChannel = [[FBAHPeertalkChannel alloc] initWithPeertalkChannel:otherChannel
                                                                                              device:nil];
  _connectedChannel = connectedChannel;
  [self.delegate peripheral:self didConnect:connectedChannel];
}

@end

NS_ASSUME_NONNULL_END
