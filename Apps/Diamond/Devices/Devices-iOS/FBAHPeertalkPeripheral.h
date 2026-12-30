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

#import <Devices/FBAHChannel.h>
#import <Utils/DDefines.h>
#import <peertalk/PTChannel.h>

/*
 This is the interface on the iOS side to start listening for the Mac to connect over Peertalk USB.

 TODO: protocolize this too
 */

NS_ASSUME_NONNULL_BEGIN

@protocol FBAHPeertalkPeripheralDelegate;

@interface FBAHPeertalkPeripheral : NSObject

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithPortNumber:(uint32_t)portNumber;

- (void)startListening;
- (void)stopListening;

/// The active Studio connection, if any.
@property (nonatomic, readonly, strong, nullable) id<FBAHChannel> connectedChannel;

@property (atomic, weak, nullable) id<FBAHPeertalkPeripheralDelegate> delegate;

@end

@protocol FBAHPeertalkPeripheralDelegate <NSObject>

- (void)peripheral:(FBAHPeertalkPeripheral *)peripheral didConnect:(id<FBAHChannel>)channel;
- (void)peripheral:(FBAHPeertalkPeripheral *)peripheral didDisconnect:(id<FBAHChannel>)channel;
/// Empty Peertalk frames have no payload.
- (void)peripheral:(FBAHPeertalkPeripheral *)peripheral
                channel:(id<FBAHChannel>)channel
  didRecieveFrameOfType:(uint32_t)type
                    tag:(uint32_t)tag
                payload:(nullable PTData *)payload;

@end

NS_ASSUME_NONNULL_END
