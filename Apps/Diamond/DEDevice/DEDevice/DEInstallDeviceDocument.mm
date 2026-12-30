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

#if TARGET_OS_OSX

#import "DEInstallDeviceDocument.h"

#import <DEDevice/DEDeviceInfo.h>

#import "DEDeviceLibrary.h"

NS_ASSUME_NONNULL_BEGIN

@implementation DEInstallDeviceDocument

- (BOOL)readFromFileWrapper:(NSFileWrapper *)fileWrapper
                     ofType:(NSString *)typeName
                      error:(NSError *_Nullable __autoreleasing *)outError
{
  // Ok, well we just want to save this right out again

  NSString *filename = fileWrapper.filename;
  if (!filename) {
    if (outError) {
      *outError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteInvalidFileNameError userInfo:nil];
    }
    return NO;
  }

  // Make sure we can create the user device directory
  NSError *saveError;
  NSURL *deviceDirectory = [[DEDeviceLibrary sharedLibrary] findOrCreateUserDeviceDirectoryWithError:&saveError];
  if (!deviceDirectory) {
    if (outError) {
      *outError = saveError;
    }
    return NO;
  }

  NSURL *destination = [deviceDirectory URLByAppendingPathComponent:filename];
  if (![fileWrapper writeToURL:destination
                       options:NSFileWrapperWritingAtomic
           originalContentsURL:self.fileURL
                         error:&saveError]) {
    if (outError) {
      *outError = saveError;
    }
    return NO;
  }

  NSError *error;
  DEDeviceInfo *info = [[DEDeviceInfo alloc] initWithFileURL:destination error:&error];
  if (!info) {
    if (outError) {
      *outError = saveError;
    }
    return NO;
  }

  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = NSLocalizedString(
    @"Device Added", @"Shown when opening an origamidevice document directly and it's able to be copied");

  a.informativeText =
    [NSString stringWithFormat:NSLocalizedString(
                                 @"Saved %@ to your devices",
                                 @"Shown when opening an origamidevice document directly and it's able to be copied"),
                               filename];

  [a runModal];

  [[DEDeviceLibrary sharedLibrary] registerDevice:info];

  dispatch_async(dispatch_get_main_queue(), ^{
    [self close];
  });

  return YES;
}

@end

NS_ASSUME_NONNULL_END

#endif
