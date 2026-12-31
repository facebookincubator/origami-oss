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

#import "DECustomDeviceStore.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <Utils/NSArray+DAdditions.h>

#import "DECustomDeviceDraft.h"

NS_ASSUME_NONNULL_BEGIN

static NSError *DEStoreError(NSString *description, NSError *_Nullable underlying)
{
  NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
  userInfo[NSLocalizedDescriptionKey] = description;
  userInfo[NSLocalizedRecoverySuggestionErrorKey] =
    underlying.localizedRecoverySuggestion ?: underlying.localizedDescription;
  userInfo[NSUnderlyingErrorKey] = underlying;
  return [NSError errorWithDomain:@"DECustomDeviceStore" code:1 userInfo:userInfo];
}

static NSString *DEResolvedPath(NSURL *_Nullable url)
{
  return url.URLByResolvingSymlinksInPath.URLByStandardizingPath.path ?: @"";
}

@implementation DECustomDeviceStore

- (instancetype)initWithLibrary:(DEDeviceLibrary *)library
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _library = library;
  _removesToTrash = YES;
  return self;
}

- (BOOL)_removeItemAtURL:(NSURL *)url error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (_removesToTrash) {
    return [fm trashItemAtURL:url resultingItemURL:nil error:error];
  }
  return [fm removeItemAtURL:url error:error];
}

- (NSArray<DEDeviceInfo *> *)customDevices
{
  return [_library.userDevices sortedArrayUsingComparator:^NSComparisonResult(DEDeviceInfo *a, DEDeviceInfo *b) {
    return [a.displayName ?: @"" localizedStandardCompare:b.displayName ?: @""];
  }];
}

- (NSArray<DEDeviceInfo *> *)templateDevices
{
  return [_library.devices filter:^BOOL(DEDeviceInfo *device) {
    return device.bundleURL != nil && !device.viewerWindowNative && device.colors.count > 0 &&
      ![self->_library isUserDevice:device];
  }];
}

- (BOOL)_isInUserDirectory:(nullable NSURL *)url userDirectory:(NSURL *)userDirectory
{
  NSString *const path = DEResolvedPath(url);
  NSString *const directory = DEResolvedPath(userDirectory);
  return path.length > 0 && directory.length > 0 && [path hasPrefix:[directory stringByAppendingString:@"/"]];
}

- (nullable DEDeviceInfo *)saveDraft:(DECustomDeviceDraft *)draft error:(NSError **)error
{
  NSString *const failure = [NSString stringWithFormat:NSLocalizedString(@"“%@” could not be saved.", nil),
                                                       draft.displayName.length ? draft.displayName : @"?"];

  NSError *stepError;
  NSURL *userDirectory = [_library findOrCreateUserDeviceDirectoryWithError:&stepError];
  if (!userDirectory) {
    if (error) {
      *error = DEStoreError(failure, stepError);
    }
    return nil;
  }

  NSFileManager *fm = [NSFileManager defaultManager];
  NSURL *const source = draft.sourceBundleURL;
  const BOOL replacesSource = [self _isInUserDirectory:source userDirectory:userDirectory];
  NSString *const fileName = [DECustomDeviceDraft bundleFileNameForDisplayName:draft.displayName];

  NSURL *destination;
  // A same-name import can have a numeric suffix. Keep that path until the name actually changes.
  DEDeviceInfo *current = [_library.userDevices de_firstObjectPassingTest:^BOOL(DEDeviceInfo *d, NSUInteger, BOOL *) {
    return [DEResolvedPath(d.bundleURL) isEqualToString:DEResolvedPath(source)];
  }];
  if (replacesSource &&
      ([source.lastPathComponent caseInsensitiveCompare:fileName] == NSOrderedSame ||
       [current.displayName isEqualToString:draft.displayName])) {
    destination = source;
  } else {
    // A name no other bundle has.
    NSString *const base = fileName.stringByDeletingPathExtension;
    NSString *candidate = fileName;
    for (NSInteger n = 2; [fm fileExistsAtPath:[userDirectory URLByAppendingPathComponent:candidate].path]; n++) {
      candidate =
        [[NSString stringWithFormat:@"%@ %ld", base, (long)n] stringByAppendingPathExtension:@"origamidevice"];
    }
    destination = [userDirectory URLByAppendingPathComponent:candidate isDirectory:YES];
  }

  if (![draft writeBundleToURL:destination error:&stepError]) {
    if (error) {
      *error = stepError;
    }
    return nil;
  }

  // The device was renamed: its old bundle goes, now that the new one is safely written.
  if (replacesSource && ![DEResolvedPath(source) isEqualToString:DEResolvedPath(destination)]) {
    if (![self _removeItemAtURL:source error:nil]) {
      [fm removeItemAtURL:source error:nil];
    }
  }

  DEDeviceInfo *device = [[DEDeviceInfo alloc] initWithFileURL:destination error:&stepError];
  if (!device) {
    if (error) {
      *error = DEStoreError(failure, stepError);
    }
    return nil;
  }
  draft.sourceBundleURL = device.bundleURL;
  [_library registerDevice:device];
  return device;
}

- (BOOL)deleteDevice:(DEDeviceInfo *)device error:(NSError **)error
{
  NSURL *const bundleURL = device.bundleURL;
  if (!bundleURL || ![_library isUserDevice:device]) {
    if (error) {
      *error = DEStoreError(NSLocalizedString(@"Only devices you added can be deleted.", nil), nil);
    }
    return NO;
  }

  NSError *trashError;
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([fm fileExistsAtPath:bundleURL.path] && ![self _removeItemAtURL:bundleURL error:&trashError]) {
    if (error) {
      *error = DEStoreError([NSString stringWithFormat:NSLocalizedString(@"“%@” could not be moved to the Trash.", nil),
                                                       device.displayName],
                            trashError);
    }
    return NO;
  }
  [_library unregisterDevice:device];
  return YES;
}

- (void)prepareImportedDraft:(DECustomDeviceDraft *)draft
{
  draft.sourceBundleURL = nil;
  if (!draft.key.length || [_library deviceWithKey:draft.key]) {
    draft.key = [@"custom." stringByAppendingString:[NSUUID UUID].UUIDString.lowercaseString];
  }
}

@end

NS_ASSUME_NONNULL_END
