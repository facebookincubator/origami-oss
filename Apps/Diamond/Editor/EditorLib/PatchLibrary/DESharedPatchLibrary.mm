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

#import "DESharedPatchLibrary.h"

#import <Common/DDocument.h>
#import <ComponentLibraryModel/DESystemInfoModel.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DESharedPatchLoader.h>
#import <EditorLib/DESystemLookup.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Log/DLog.h>
#import <Model/DEPatchModel.h>
#import <PatchLibraryCore/DEPatchLibrarySource.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSURL+ApplicationSupport.h>
#import <Utils/NSURL+TempDirectory.h>

@implementation DESharedPatchLibrary {
  dispatch_queue_t _workQueue;

  // Only touch these on _workQueue
  DEPatchLibrarySource *_builtinSource;
  DEPatchLibrarySource *_userSource;
  NSArray<DEPatchLibrarySource *> *_currentSources;
  NSSet<NSURL *> *_excludedDirectories;

  NSMutableSet<NSString *> *_componentStoreSourcePaths;
}

+ (instancetype)sharedLibrary
{
  static DESharedPatchLibrary *sharedLibrary;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    sharedLibrary = [[self alloc] init];
  });
  return sharedLibrary;
}

- (DEPatchLibrarySource *)builtinSource
{
  if (!_builtinSource) {
    _builtinSource =
      [DEPatchLibrarySource sourceWithName:NSLocalizedString(@"Origami", @"Name for source of origami patches")
                                   baseURL:self.corePatchDirectory
                                sourceType:DEPatchLibrarySourceTypeCore];
  }
  return _builtinSource;
}

- (DEPatchLibrarySource *)userSource
{
  if (!_userSource) {
    NSError *e;
    NSURL *userPatchDirectory = [self findOrCreateUserPatchDirectoryWithError:&e];
    if (userPatchDirectory) {
      _userSource = [DEPatchLibrarySource sourceWithName:DEPatchLibraryUserComponentSourceName
                                                 baseURL:userPatchDirectory
                                              sourceType:DEPatchLibrarySourceTypeUser];
    }
  }
  return _userSource;
}

- (void)invalidateCurrentSources
{
  dispatch_async(_workQueue, ^{
    self->_currentSources = nil;
  });
}

- (nonnull NSArray<DEPatchLibrarySource *> *)currentSources
{
  __block NSArray<DEPatchLibrarySource *> *currentSources;
  dispatch_sync(_workQueue, ^{
    currentSources = [self _currentSources];
  });

  return currentSources;
}

- (NSArray<DEPatchLibrarySource *> *)_currentSources
{
  if (!_currentSources) {
    DEPatchLibrarySource *builtinSource = self.builtinSource;

    DEPatchLibrarySource *iOSSource =
      [DEPatchLibrarySource sourceWithName:NSLocalizedString(@"iOS", @"iOS patch library name")
                                   baseURL:self.iosPatchDirectory
                                sourceType:DEPatchLibrarySourceTypeCore];

    DEPatchLibrarySource *materialSource =
      [DEPatchLibrarySource sourceWithName:NSLocalizedString(@"Material", @"Material patch library name")
                                   baseURL:self.materialPatchDirectory
                                sourceType:DEPatchLibrarySourceTypeCore];

    DEPatchLibrarySource *desktopSource =
      [DEPatchLibrarySource sourceWithName:NSLocalizedString(@"Desktop", @"Desktop patch library name")
                                   baseURL:self.desktopPatchDirectory
                                sourceType:DEPatchLibrarySourceTypeCore];

    DEPatchLibrarySource *localSource = [DEPatchLibrarySource sourceWithName:DEPatchLibraryLocalComponentSourceName
                                                                     baseURL:nil
                                                                  sourceType:DEPatchLibrarySourceTypeLocal];

    NSMutableArray<DEPatchLibrarySource *> *sources = [@[
      builtinSource,
      iOSSource,
      materialSource,
      desktopSource,
      localSource,
    ] mutableCopy];

    DEPatchLibrarySource *userSource = [self userSource];
    if (userSource) {
      [sources addObject:_userSource];
    }

    auto loadSources = ^void(NSArray<NSString *> *paths, DEPatchLibrarySourceType type) {
      for (NSString *path in paths) {
        NSURL *url = [NSURL fileURLWithPath:path];

        if (type == DEPatchLibrarySourceTypeShared) {
          NSError *urlReachableError = nil;
          // The library at the URL was not reachable. It may have been deleted.
          if (![url checkResourceIsReachableAndReturnError:&urlReachableError]) {
            continue;
          }

          // in cases where the library was already loaded as part of the component store, we can skip reloading the source
          if ([self->_componentStoreSourcePaths containsObject:path]) {
            continue;
          }
        }

        BOOL isExcluded = NO;
        for (NSURL *directory in self->_excludedDirectories) {
          if ([path containsString:directory.path]) {
            isExcluded = YES;
            break;
          }
        }

        if (isExcluded) {
          continue;
        }

        NSString *const sourceName = [DESystemInfoModel nameFromSystemInfoModelForSystemAtURL:url]
          ?: url.path.lastPathComponent.stringByDeletingPathExtension;

        DEPatchLibrarySource *source = [DEPatchLibrarySource sourceWithName:sourceName baseURL:url sourceType:type];
        if (source) {
          [sources addObject:source];
        }
      }
    };

    loadSources(_componentStoreSourcePaths.allObjects, DEPatchLibrarySourceTypeNpm);
    loadSources(DEPreferences.patchSources, DEPatchLibrarySourceTypeShared);

    [sources sortUsingComparator:^NSComparisonResult(DEPatchLibrarySource *obj1, DEPatchLibrarySource *obj2) {
      bool isBuiltin1 = obj1.type == DEPatchLibrarySourceTypeCore;
      bool isBuiltin2 = obj2.type == DEPatchLibrarySourceTypeCore;
      if (isBuiltin1 == isBuiltin2) {
        return [obj1.localizedName compare:obj2.localizedName];
      } else if (isBuiltin1) {
        return NSOrderedAscending;
      } else {
        return NSOrderedDescending;
      }
    }];

    _currentSources = [sources copy];
  }
  return _currentSources;
}

- (instancetype)init
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _excludedDirectories = [NSSet set];
  _workQueue = dispatch_queue_create("com.facebook.Diamond.SharedPatches", DISPATCH_QUEUE_SERIAL);
  _componentStoreSourcePaths = [NSMutableSet set];

  return self;
}

- (NSURL *)findOrCreateUserPatchDirectoryWithError:(NSError **)errorPtr
{
  NSURL *userPatchDirectory = [NSURL origamiApplicationSupportSubdirectory:@"Patches"];

  NSError *error;
  BOOL ok = [[NSFileManager defaultManager] createDirectoryAtURL:userPatchDirectory
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:&error];
  if (!ok) {
    if (errorPtr) {
      *errorPtr = error;
    }
    return nil;
  }

  return userPatchDirectory;
}

- (NSURL *)corePatchDirectory
{
  return [[NSBundle bundleForClass:self.class] URLForResource:@"origami"
                                                withExtension:DSystemDocumentFileExtension
                                                 subdirectory:@"Patches"];
}

- (NSURL *)internalPatchDirectory
{
  return [[NSBundle bundleForClass:self.class] URLForResource:@"Origami"
                                                withExtension:nil
                                                 subdirectory:@"PatchesInternal"];
}

- (NSURL *)iosPatchDirectory
{
  return [[NSBundle bundleForClass:self.class] URLForResource:@"iOS"
                                                withExtension:DSystemDocumentFileExtension
                                                 subdirectory:@"Patches"];
}

- (NSURL *)desktopPatchDirectory
{
  return [[NSBundle bundleForClass:self.class] URLForResource:@"Desktop"
                                                withExtension:DSystemDocumentFileExtension
                                                 subdirectory:@"Patches"];
}

- (NSURL *)materialPatchDirectory
{
  return [[NSBundle bundleForClass:self.class] URLForResource:@"Android"
                                                withExtension:DSystemDocumentFileExtension
                                                 subdirectory:@"Patches"];
}

#pragma mark - Sources

- (BOOL)addLocalSourceWithBaseURL:(nullable NSURL *)URL
{
  NSMutableArray<NSString *> *mutableSources = [DEPreferences.patchSources mutableCopy];

  // Track whether we made a change to the npm or patch sources.
  bool changed = false;

  // Avoid multiple copies of the same system
  if (![mutableSources containsObject:URL.path]) {
    [mutableSources addObject:URL.path];
    changed = true;
  }

  if (changed) {
    // Update patch sources if changed.
    DEPreferences.patchSources = [mutableSources copy];
  }

  // Invalidate if anything changed.
  if (changed) {
    [self invalidateCurrentSources];
  }
  return changed;
}

- (void)removeLocalSourceWithBaseURL:(nullable NSURL *)url
{
  auto notEqToUrl = ^BOOL(NSString *obj) {
    return ![obj isEqualToString:url.path];
  };
  DEPreferences.patchSources = [DEPreferences.patchSources filter:notEqToUrl];
  [self invalidateCurrentSources];
}

- (void)setComponentStoreSourcesWithBaseURLs:(NSArray<NSURL *> *)URLs
{
  _componentStoreSourcePaths = [NSMutableSet setWithArray:[URLs map:^NSString *_Nullable(NSURL *_Nonnull url) {
                                               return url.path;
                                             }]];
  [self invalidateCurrentSources];
}

- (BOOL)addComponentStoreSourceWithBaseURL:(nullable NSURL *)URL
{
  NSString *const path = URL.path;
  if (path != nil && ![_componentStoreSourcePaths containsObject:path]) {
    [_componentStoreSourcePaths addObject:path];
    [self invalidateCurrentSources];
    return YES;
  }
  return NO;
}

- (void)removeComponentStoreSourceWithBaseURL:(nullable NSURL *)url
{
  NSString *const path = url.path;
  if (path != nil && [_componentStoreSourcePaths containsObject:path]) {
    [_componentStoreSourcePaths removeObject:path];
    [self invalidateCurrentSources];
  }
}

- (void)ignoreSourceFromDirectoryURL:(NSURL *)url
{
  if ([_excludedDirectories containsObject:url]) {
    return;
  }

  NSMutableSet *set = [_excludedDirectories mutableCopy];
  [set addObject:url];
  _excludedDirectories = [set copy];
  [self invalidateCurrentSources];
}

- (void)checkForUserSourcesUpdatesOfType:(DEPatchLibrarySourceType)type
                            systemLookup:(DESystemLookup *)systemLookup
                              completion:(void (^)(NSUInteger newVersionsAvailable,
                                                   NSArray<NSError *> *_Nullable errors))completion
{
  __block NSUInteger newVersionsAvailable = 0;
  __block NSMutableArray<NSError *> *errors = nil;
  dispatch_group_t group = dispatch_group_create();

  for (DEPatchLibrarySource *source in self.currentSources) {
    if (source.type != type || source.baseURL == nil) {
      continue;
    }
    DESystemInfoModel *newSystemModel = [DESystemInfoModel systemInfoModelForSystemAtURL:source.baseURL];
    DESystemInfoModel *currentSystemModel = [systemLookup systemInfoForSystemID:newSystemModel.systemID];

    if (!newSystemModel || !currentSystemModel) {
      continue;
    }
    if ([currentSystemModel compareSystemInfoVersion:newSystemModel] == NSOrderedAscending) {
      // Remove existing components for this system.
      [[DESharedPatchLibrary sharedLibrary] removeLocalSourceWithBaseURL:source.baseURL];
      [[DEPatchLibrary sharedLibrary] unregisterExternalLibraryMainWithSystemIdentifier:currentSystemModel.systemID];

      // Add the updated ones.
      [[DESharedPatchLibrary sharedLibrary] addLocalSourceWithBaseURL:source.baseURL];

      dispatch_group_enter(group);
      [[DESharedPatchLoader sharedLoader]
        loadSystemDocumentAtURL:source.baseURL
                     completion:^(NSArray<NSError *> *_Nonnull errs) {
                       if (errs.count) {
                         if (!errors) {
                           errors = [NSMutableArray array];
                         }
                         [errors addObjectsFromArray:errs];

                         // Remove the faulty added source.
                         [[DESharedPatchLibrary sharedLibrary] removeLocalSourceWithBaseURL:source.baseURL];

                         // Note: As the original source was replaced we can't reload the old source.
                         DECReportMustFix(@"Failed to load updated local system source %lu times with errors: %@",
                                          (unsigned long)errs.count,
                                          [errs componentsJoinedByString:@" | "]);
                       }
                       newVersionsAvailable++;
                       dispatch_group_leave(group);
                     }];
    }
  }

  // When all component sources have loaded we can call the completion block.
  dispatch_group_notify(group, dispatch_get_main_queue(), ^{
    completion(newVersionsAvailable, errors);
  });
}

@end
