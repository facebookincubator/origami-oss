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

NS_ASSUME_NONNULL_BEGIN

@class PTData;
@class DVCompositionReceiver;

@protocol DVCompositionReceiverDelegate <NSObject>
- (void)compositionReceiver:(DVCompositionReceiver *)receiver didFailWithError:(nullable NSError *)error;
- (void)compositionReceiver:(DVCompositionReceiver *)receiver didWritePrototypeToURL:(NSURL *)url;
@end

/// Writes a prototype that Origami Studio sends with "Save to iPhone": the graph first,
/// then the resources in chunks. The bundle is moved into place once every resource arrived.
@interface DVCompositionReceiver : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

- (instancetype)initWithManifest:(PTData *)manifest directory:(NSURL *)directory NS_DESIGNATED_INITIALIZER;

@property (nonatomic, weak, nullable) id<DVCompositionReceiverDelegate> delegate;

- (void)openForWriting;

- (void)writeResourceChunk:(PTData *)chunk;

/// Discards an unfinished transfer without notifying the delegate.
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
