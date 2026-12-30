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

#import "DEDeviceLibrary.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSURL+ApplicationSupport.h>

#import "DEDeviceInfo.h"

NSString *const DEDefaultAndroidDeviceKey = @"Nexus5-3x";
NSString *const DEDefaultiOSDeviceKey = @"iPhone17Pro";
NSString *const DEDefaultWebDeviceKey = @"MacWindow";
NSString *const DEDefaultMacOSDeviceKey = @"MacBookPro-15";
NSString *const DEDefaultDeviceKey = DEDefaultiOSDeviceKey;

NS_ASSUME_NONNULL_BEGIN

@implementation DEDeviceLibrary {
  NSHashTable<id<DEDeviceLibraryObserver>> *_observers;
}

+ (DEDeviceLibrary *)sharedLibrary
{
  static DEDeviceLibrary *sl;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    sl = [[self alloc] init];
  });
  return sl;
}

+ (NSArray *)loadDevicesAtPath:(NSURL *)deviceBundlesPath
{
  NSMutableArray<NSURL *> *urlsToAttemptToLoad = [NSMutableArray array];
  if (deviceBundlesPath) {
    NSDirectoryEnumerator<NSURL *> *enumerator = [[NSFileManager defaultManager]
                 enumeratorAtURL:deviceBundlesPath
      includingPropertiesForKeys:nil
                         options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
                    errorHandler:^BOOL(NSURL *_Nonnull url, NSError *_Nonnull error) {
                      DECReportMustFix(@"Error reading device bundles: %@", error);
                      return NO;
                    }];

    for (NSURL *u in enumerator) {
      if ([u.pathExtension isEqualToString:@"origamidevice"]) {
        [urlsToAttemptToLoad addObject:u];
      }
    }
  }

  return [[urlsToAttemptToLoad map:^DEDeviceInfo *(NSURL *obj) {
    NSError *error;
    DEDeviceInfo *inifo = [[DEDeviceInfo alloc] initWithFileURL:obj error:&error];
    return inifo;
  }] sortedArrayUsingSelector:@selector(compare:)];
}

- (id)init
{
  self = [super init];
  if (!self) {
    return nil;
  }

  // Look for the device bundles
  NSURL *deviceBundlesPath = [self.class coreDeviceDirectory];

  NSError *error;
  NSURL *userBundlesPath = [self findOrCreateUserDeviceDirectoryWithError:&error];

  NSArray *builtinDevices = deviceBundlesPath ? [self.class loadDevicesAtPath:deviceBundlesPath] : @[];

  NSArray *userDevices = userBundlesPath ? [self.class loadDevicesAtPath:userBundlesPath] : @[];

  _devices = [builtinDevices arrayByAddingObjectsFromArray:userDevices];

  // Sort globally so library order matches picker order, and user devices mix by platform
  _devices = [_devices sortedArrayUsingSelector:@selector(compare:)];

  _observers = [NSHashTable weakObjectsHashTable];

  return self;
}

+ (nullable NSURL *)urlForQuicklookBundleForResource:(NSString *)resource
{
  NSBundle *alternateBundle =
    [NSBundle bundleWithPath:[NSString stringWithFormat:@"%@/../../../../", [NSBundle bundleForClass:self].bundlePath]];
  return [alternateBundle URLForResource:resource withExtension:nil];
}

- (nullable DEDeviceInfo *)deviceWithKey:(NSString *)deviceKey
{
  return [_devices de_firstObjectPassingTest:^BOOL(DEDeviceInfo *d, NSUInteger idx, BOOL *stop) {
    return [d.key isEqualToString:deviceKey];
  }];
}

- (nullable DEDeviceInfo *)defaultDevice
{
  DEDeviceInfo *found = [self deviceWithKey:DEDefaultDeviceKey];
  if (found) {
    return found;
  } else {
    DEReportMustFix(@"Couldn't find default device with key: %@", DEDefaultDeviceKey);
    return [_devices firstObject];
  }
}

- (void)registerDevice:(DEDeviceInfo *)device
{
  NSString *deviceKey = device.key;
  if (!deviceKey) {
    return;
  }

  NSArray<DEDeviceInfo *> *devices = [_devices filter:^BOOL(DEDeviceInfo *d) {
    return ![d.key isEqualToString:deviceKey];
  }];
  _devices = [devices arrayByAddingObject:device];

  for (id<DEDeviceLibraryObserver> observer in _observers) {
    [observer deviceLibrary:self addedDevice:device];
  }
}

- (nullable NSURL *)findOrCreateUserDeviceDirectoryWithError:(NSError **_Nullable)errorPtr
{
  NSURL *userDeviceDirectory = [NSURL origamiApplicationSupportSubdirectory:@"Devices"];

  NSError *error;
  BOOL ok = [[NSFileManager defaultManager] createDirectoryAtURL:userDeviceDirectory
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:&error];
  if (!ok) {
    if (errorPtr) {
      *errorPtr = error;
    }
    return nil;
  }

  return userDeviceDirectory;
}

+ (nullable NSURL *)coreDeviceDirectory
{
  NSURL *deviceBundlesPath = [[NSBundle bundleForClass:self] URLForResource:@"Devices" withExtension:nil];

  // If deviceBundlesPath is nil, this could mean that we're calling this library from the QuickLook generator, in that case
  // We need to look for the correct Devices resource based on the QuickLook path.
  if (!deviceBundlesPath) {
    deviceBundlesPath = [self urlForQuicklookBundleForResource:@"Devices"];
  }

  return deviceBundlesPath;
}

+ (nullable NSURL *)internalDeviceDirectory
{
  NSURL *internalDevicesBundlesPath = [[NSBundle bundleForClass:self] URLForResource:@"DevicesInternal"
                                                                       withExtension:nil];
  if (!internalDevicesBundlesPath) {
    internalDevicesBundlesPath = [self urlForQuicklookBundleForResource:@"DevicesInternal"];
  }

  return internalDevicesBundlesPath;
}

#pragma mark - Observers

- (void)addObserver:(id<DEDeviceLibraryObserver>)observer
{
  [_observers addObject:observer];
}

- (void)removeObserver:(id<DEDeviceLibraryObserver>)observer
{
  [_observers removeObject:observer];
}

@end

NS_ASSUME_NONNULL_END
