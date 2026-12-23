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

#import "DVCompositionReceiver.h"

#import <map>

#import <Common/DDocument.h>
#import <EngineAPI/CompositionAPI.h>
#import <Log/DLog.h>
#import <diamond/foundation/resource_file.h>
#import <folly/container/F14Map.h>
#import <peertalk/PTChannel.h>

NS_ASSUME_NONNULL_BEGIN

using namespace diamond::engine;

static NSString *const DVCompositionReceiverErrorDomain = @"DVCompositionReceiverErrorDomain";

/// A relative path from the wire, or nil if it is empty, absolute or leaves its directory.
static NSString *_Nullable DVSafeRelativePath(const std::string &name)
{
  NSString *const string = [NSString stringWithUTF8String:name.c_str()];
  if (string.length == 0 || [string hasPrefix:@"/"]) {
    return nil;
  }
  for (NSString *component in string.pathComponents) {
    if ([component isEqualToString:@".."] || [component isEqualToString:@"."]) {
      return nil;
    }
  }
  return string;
}

@implementation DVCompositionReceiver {
  NSURL *_directory;
  NSURL *_Nullable _writeURL;
  NSString *_Nullable _fileName;
  NSData *_graphData;
  folly::F14FastMap<String, ResourceFile> _expectedResources;
  std::map<String, NSFileHandle *> _handles;
  NSUInteger _resourcesLeft;
}

- (instancetype)initWithManifest:(PTData *)manifest directory:(NSURL *)directory
{
  self = [super init];
  if (!self) {
    return self;
  }
  _directory = [directory copy];
  WireReceiveCompositionRequest request = {};
  diamond::deserialize(request, manifest.length, static_cast<const unsigned char *>(manifest.data));
  NSString *const name = DVSafeRelativePath(request.compositionName);
  if (name != nil && name.pathComponents.count == 1) {
    NSString *const base = [name.pathExtension isEqualToString:DDocumentBundleExtension] ||
        [name.pathExtension isEqualToString:DDocumentOrigamiExtension]
      ? name.stringByDeletingPathExtension
      : name;
    _fileName = [base stringByAppendingPathExtension:DDocumentBundleExtension];
  }
  _graphData = [NSData dataWithBytes:request.graphData.data() length:request.graphData.size()];
  _expectedResources = request.resources;
  return self;
}

- (void)_failWithMessage:(NSString *)message error:(nullable NSError *)error
{
  DLogDebug(@"Save to device failed: %@ %@", message, error);
  [self.delegate compositionReceiver:self
                    didFailWithError:error
                      ?: [NSError errorWithDomain:DVCompositionReceiverErrorDomain
                                             code:0
                                         userInfo:@{NSLocalizedDescriptionKey : message}]];
}

- (void)openForWriting
{
  if (_fileName == nil) {
    [self _failWithMessage:@"Invalid prototype name" error:nil];
    return;
  }
  _resourcesLeft = _expectedResources.size();
  _writeURL = [_directory URLByAppendingPathComponent:[@"." stringByAppendingString:_fileName]];
  NSFileManager *const fileManager = [NSFileManager defaultManager];
  NSError *error = nil;
  [fileManager removeItemAtURL:_writeURL error:nil];
  if (![fileManager createDirectoryAtURL:_writeURL withIntermediateDirectories:YES attributes:nil error:&error]) {
    [self _failWithMessage:@"Could not create the bundle" error:error];
    return;
  }
  if (![_graphData writeToURL:[_writeURL URLByAppendingPathComponent:DDocumentGraphPath]
                      options:NSDataWritingAtomic
                        error:&error]) {
    [self _failWithMessage:@"Could not write the graph" error:error];
    return;
  }
  if (_resourcesLeft == 0) {
    [self _finish];
  }
}

- (void)writeResourceChunk:(PTData *)chunk
{
  if (_writeURL == nil) {
    return;
  }
  WireReceiveCompositionResourceRequest request = {};
  diamond::deserialize(request, chunk.length, static_cast<const unsigned char *>(chunk.data));
  const String resourceName = request.resourceName;
  NSFileHandle *handle = _handles[resourceName];
  if (handle == nil) {
    NSString *const relativePath = DVSafeRelativePath(resourceName);
    if (relativePath == nil || _expectedResources.find(resourceName) == _expectedResources.end()) {
      [self _failWithMessage:@"Unexpected resource" error:nil];
      return;
    }
    NSURL *const fileURL = [_writeURL URLByAppendingPathComponent:relativePath];
    NSString *const path = fileURL.path;
    [[NSFileManager defaultManager] createDirectoryAtURL:fileURL.URLByDeletingLastPathComponent
                             withIntermediateDirectories:YES
                                              attributes:nil
                                                   error:nil];
    [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
    handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (handle == nil) {
      [self _failWithMessage:@"Could not create a resource file" error:nil];
      return;
    }
    _handles[resourceName] = handle;
  }

  ResourceFile file = request.resourceFile;
  [handle writeData:[NSData dataWithBytes:file.data.data() length:file.dataSize]];
  if (handle.offsetInFile >= request.resourceSize) {
    [handle closeFile];
    _handles.erase(resourceName);
    _resourcesLeft--;
    if (_resourcesLeft == 0) {
      [self _finish];
    }
  }
}

- (void)cancel
{
  for (const auto &[name, handle] : _handles) {
    [handle closeAndReturnError:nil];
  }
  _handles.clear();
  if (_writeURL != nil) {
    [[NSFileManager defaultManager] removeItemAtURL:_writeURL error:nil];
    _writeURL = nil;
  }
}

- (void)_finish
{
  NSURL *const writeURL = _writeURL;
  NSString *const fileName = _fileName;
  if (writeURL == nil || fileName == nil) {
    return;
  }
  NSURL *const finalURL = [_directory URLByAppendingPathComponent:fileName];
  NSFileManager *const fileManager = [NSFileManager defaultManager];
  [fileManager removeItemAtURL:finalURL error:nil];
  NSError *error = nil;
  if (![fileManager moveItemAtURL:writeURL toURL:finalURL error:&error]) {
    [self _failWithMessage:@"Could not move the bundle into place" error:error];
    return;
  }
  _writeURL = nil;
  [self.delegate compositionReceiver:self didWritePrototypeToURL:finalURL];
}

@end

NS_ASSUME_NONNULL_END
