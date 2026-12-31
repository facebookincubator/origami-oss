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
  NSURL *_Nullable _userDeviceDirectory;
  // The user folder's path, as given and with links resolved, followed by a slash.
  NSArray<NSString *> *_Nullable _userDevicePathPrefixes;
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
  return [self initWithBuiltinDeviceDirectory:[self.class coreDeviceDirectory]
                          userDeviceDirectory:[NSURL origamiApplicationSupportSubdirectory:@"Devices"]];
}

- (instancetype)initWithBuiltinDeviceDirectory:(nullable NSURL *)builtinDeviceDirectory
                           userDeviceDirectory:(nullable NSURL *)userDeviceDirectory
{
  self = [super init];
  if (!self) {
    return nil;
  }

  // Look for the device bundles
  NSURL *deviceBundlesPath = builtinDeviceDirectory;

  _userDeviceDirectory = [userDeviceDirectory copy];
  NSError *error;
  NSURL *userBundlesPath = [self findOrCreateUserDeviceDirectoryWithError:&error];
  if (userDeviceDirectory) {
    // Bundles are loaded through the folder's real path, once it exists, and saved through the one given.
    char realPath[PATH_MAX];
    NSString *const path = userDeviceDirectory.path;
    NSString *const resolved = realpath(userDeviceDirectory.fileSystemRepresentation, realPath)
      ? [[NSFileManager defaultManager] stringWithFileSystemRepresentation:realPath length:strlen(realPath)]
      : path;
    _userDevicePathPrefixes = @[ [path stringByAppendingString:@"/"], [resolved stringByAppendingString:@"/"] ];
  }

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

- (DEDeviceInfo *)defaultDevice
{
  DEDeviceInfo *found = [self deviceWithKey:DEDefaultDeviceKey];
  if (found) {
    return found;
  } else {
    DEReportMustFix(@"Couldn't find default device with key: %@", DEDefaultDeviceKey);
    return [_devices firstObject];
  }
}

- (BOOL)hasDevice:(DEDeviceInfo *)device
{
  return [_devices indexOfObjectIdenticalTo:device] != NSNotFound;
}

/// Identifies what is at a URL now, whatever the path to it. Nil when nothing is.
static id<NSObject> _Nullable DEFileIdentifier(NSURL *_Nullable url)
{
  NSURL *const fresh = url ? [NSURL fileURLWithPath:url.path] : nil; // URLs cache their values.
  id<NSObject> identifier;
  [fresh getResourceValue:&identifier forKey:NSURLFileResourceIdentifierKey error:nil];
  return identifier;
}

/// The other devices, without earlier versions of this one: those with its key that aren't another bundle's.
- (NSArray<DEDeviceInfo *> *)_devicesExcept:(DEDeviceInfo *)device
{
  id<NSObject> const identifier = DEFileIdentifier(device.bundleURL);
  return [_devices filter:^BOOL(DEDeviceInfo *d) {
    if (d == device || ![d.key isEqualToString:device.key]) {
      return d != device;
    }
    id<NSObject> const other = DEFileIdentifier(d.bundleURL);
    return other && ![other isEqual:identifier];
  }];
}

- (void)registerDevice:(DEDeviceInfo *)device
{
  if (!device.key) {
    return;
  }

  // Keep the library in picker order.
  _devices = [[[self _devicesExcept:device] arrayByAddingObject:device] sortedArrayUsingSelector:@selector(compare:)];

  for (id<DEDeviceLibraryObserver> observer in _observers.allObjects) {
    [observer deviceLibrary:self addedDevice:device];
  }
}

- (void)unregisterDevice:(DEDeviceInfo *)device
{
  _devices = [self _devicesExcept:device];

  for (id<DEDeviceLibraryObserver> observer in _observers.allObjects) {
    if ([(id)observer respondsToSelector:@selector(deviceLibrary:removedDevice:)]) {
      [observer deviceLibrary:self removedDevice:device];
    }
  }
}

- (NSArray<DEDeviceInfo *> *)userDevices
{
  return [_devices filter:^BOOL(DEDeviceInfo *d) {
    return [self isUserDevice:d];
  }];
}

- (BOOL)isUserDevice:(DEDeviceInfo *)device
{
  NSString *const bundlePath = device.bundleURL.path;
  for (NSString *prefix in _userDevicePathPrefixes) {
    if ([bundlePath hasPrefix:prefix]) {
      return YES;
    }
  }
  return NO;
}

- (nullable NSURL *)findOrCreateUserDeviceDirectoryWithError:(NSError **_Nullable)errorPtr
{
  NSURL *userDeviceDirectory = _userDeviceDirectory;
  if (!userDeviceDirectory) {
    return nil;
  }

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
