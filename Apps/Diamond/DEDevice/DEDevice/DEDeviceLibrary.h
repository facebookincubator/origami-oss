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

/// For tests: loads devices from these folders instead of the app's.
- (instancetype)initWithBuiltinDeviceDirectory:(nullable NSURL *)builtinDeviceDirectory
                           userDeviceDirectory:(nullable NSURL *)userDeviceDirectory;

- (DEDeviceInfo *)defaultDevice;

/// Returns the device with the deviceKey, if it exists.
- (nullable DEDeviceInfo *)deviceWithKey:(NSString *)deviceKey;

@property (nonatomic, readonly, copy) NSArray<DEDeviceInfo *> *devices;

/// Devices in the user's device folder, which can be edited and removed.
@property (nonatomic, readonly, copy) NSArray<DEDeviceInfo *> *userDevices;

/// Whether the device was loaded from the user's device folder.
- (BOOL)isUserDevice:(DEDeviceInfo *)device;

- (nullable NSURL *)findOrCreateUserDeviceDirectoryWithError:(NSError **_Nullable)errorPtr;

/// Whether this very device is in the library, not only one with its key.
- (BOOL)hasDevice:(DEDeviceInfo *)device;

/// Adds the device, replacing the one from the same bundle, and tells observers. Another bundle can have the same key,
/// such as a copy made in the Finder: it stays.
- (void)registerDevice:(DEDeviceInfo *)device;

/// Removes the device and tells observers. Leaves the disk alone.
- (void)unregisterDevice:(DEDeviceInfo *)device;

- (void)addObserver:(id<DEDeviceLibraryObserver>)observer;
- (void)removeObserver:(id<DEDeviceLibraryObserver>)observer;

@end

@protocol DEDeviceLibraryObserver

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary addedDevice:(DEDeviceInfo *)device;

@optional

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary removedDevice:(DEDeviceInfo *)device;

@end

NS_ASSUME_NONNULL_END
