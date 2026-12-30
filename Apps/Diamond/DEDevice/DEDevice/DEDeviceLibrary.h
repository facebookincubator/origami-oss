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

#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@class DEDeviceInfo;
@protocol DEDeviceLibraryObserver;

D_EXTERN NSString *const DEDefaultDeviceKey;
D_EXTERN NSString *const DEDefaultAndroidDeviceKey;
D_EXTERN NSString *const DEDefaultiOSDeviceKey;
D_EXTERN NSString *const DEDefaultWebDeviceKey;
D_EXTERN NSString *const DEDefaultMacOSDeviceKey;

@interface DEDeviceLibrary : NSObject

+ (DEDeviceLibrary *)sharedLibrary;

/// Returns the preferred device, the first available device, or nil if the library is empty.
- (nullable DEDeviceInfo *)defaultDevice;

/// Returns the device with the deviceKey, if it exists.
- (nullable DEDeviceInfo *)deviceWithKey:(NSString *)deviceKey;

@property (nonatomic, readonly, copy) NSArray<DEDeviceInfo *> *devices;

- (nullable NSURL *)findOrCreateUserDeviceDirectoryWithError:(NSError **_Nullable)errorPtr;

- (void)registerDevice:(DEDeviceInfo *)device;

- (void)addObserver:(id<DEDeviceLibraryObserver>)observer;
- (void)removeObserver:(id<DEDeviceLibraryObserver>)observer;

@end

@protocol DEDeviceLibraryObserver

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary addedDevice:(DEDeviceInfo *)device;

@end

NS_ASSUME_NONNULL_END
