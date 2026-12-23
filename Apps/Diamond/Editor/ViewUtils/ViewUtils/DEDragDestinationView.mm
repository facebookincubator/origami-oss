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

#import "DEDragDestinationView.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import <Common/DPlatformFileTypes.h>
#import <Log/DLog.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/NSArray+DAdditions.h>

#define DEDragDestinationTypeAccepts(type, arr)                                                                        \
  static NSArray *types = nil;                                                                                         \
  static dispatch_once_t onceToken;                                                                                    \
  dispatch_once(&onceToken, ^{                                                                                         \
    types = [arr copy];                                                                                                \
  });                                                                                                                  \
  return [self.class acceptsDragged##type] ? types : @[];

@implementation DEDragDestinationView {
  NSArray<NSString *> *_filesToImport;
  NSPasteboard *_pasteboard;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (!self) {
    return nil;
  }

  if ([self.class acceptsDraggedItems]) {
    [self registerForDraggedTypes:@[
      NSFilenamesPboardType,
      NSPasteboardTypeFileURL,
      UTTypeImage.identifier,
      (id)kPasteboardTypeFileURLPromise
    ]];
  }

  return self;
}

#pragma mark - Images

+ (BOOL)acceptsDraggedImages
{
  return NO;
}

- (void)acceptDraggedImages:(NSArray *)filesToImport atPoint:(NSPoint)point
{
}

+ (NSArray *)acceptedImageTypes
{
  DEDragDestinationTypeAccepts(Images, [DPlatformFileTypes imageTypes]);
}

#pragma mark - Videos

+ (BOOL)acceptsDraggedVideos
{
  return NO;
}

- (void)acceptDraggedVideos:(NSArray *)filesToImport atPoint:(NSPoint)point
{
}

+ (NSArray *)acceptedVideoTypes
{
  DEDragDestinationTypeAccepts(Videos, [DPlatformFileTypes videoTypes]);
}

#pragma mark - Sound

+ (BOOL)acceptsDraggedSounds
{
  return NO;
}

- (void)acceptDraggedSounds:(NSArray *)filesToImport atPoint:(NSPoint)point
{
}

+ (NSArray *)acceptedSoundTypes
{
  DEDragDestinationTypeAccepts(Sounds, [DPlatformFileTypes audioTypes]);
}

#pragma mark - Data

+ (NSArray *)acceptedDataTypes
{
  // DEDragDestinationTypeAccepts(DataFiles, @"json", @"csv", @"txt");
  DEDragDestinationTypeAccepts(DataFiles, [DPlatformFileTypes dataTypes]);
}

// Subclasses should return YES to accept drag and dropped JSON / CSV / Text files
+ (BOOL)acceptsDraggedDataFiles
{
  return NO;
}

// Subclasses that accept dragged data should implement this to import the files on a successful drag and drop.
- (void)acceptDraggedDataFile:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
}

#pragma mark - Scripts

+ (NSArray *)acceptedScriptTypes
{
  DEDragDestinationTypeAccepts(Scripts, [DPlatformFileTypes scriptTypes]);
}

// Subclasses should return YES to accept drag and dropped JavaScript files
+ (BOOL)acceptsDraggedScripts
{
  return NO;
}

// Subclasses that accept dragged scripts should implement this to import the scripts on a successful drag and drop.
- (void)acceptDraggedScript:(NSArray *)filesToImport atPoint:(NSPoint)point
{
}

#pragma mark - Folders

+ (BOOL)acceptsDraggedFolders
{
  return NO;
}

- (void)acceptDraggedFilesInFolders:(NSArray *)folderPaths atPoint:(NSPoint)point
{
}

#pragma mark - Pasteboard

+ (NSArray *)acceptedPasteboardDataTypes
{
  if (![self.class acceptsDraggedPasteboardData]) {
    return @[];
  }

  // TODO(14099509): These are copied from -[DEPasteImageInfo validContentTypes] and could be centralized.
  NSMutableArray *types = [NSMutableArray
    arrayWithObjects:UTTypePNG.identifier, UTTypeJPEG.identifier, UTTypeTIFF.identifier, UTTypePDF.identifier, nil];

  return types;
}

+ (BOOL)acceptsDraggedPasteboardData
{
  return NO;
}

- (void)acceptDraggedPasteboardData:(NSPasteboard *)pasteboard atPoint:(NSPoint)point
{
}

#pragma mark - Keyframes

+ (NSArray *)acceptedKeyframesTypes
{
  DEDragDestinationTypeAccepts(Keyframes, [DPlatformFileTypes keyframesTypes]);
}

+ (BOOL)acceptsDraggedKeyframes
{
  return NO;
}

- (void)acceptDraggedKeyframes:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
}

#pragma mark - Lottie Animations

+ (NSArray *)acceptedLottieAnimations
{
  DEDragDestinationTypeAccepts(LottieAnimations, [DPlatformFileTypes lottieTypes]);
}

+ (BOOL)acceptsDraggedLottieAnimations
{
  return NO;
}

- (void)acceptDraggedLottieAnimations:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
}

#pragma mark - 3D Models

+ (NSArray *)accepted3DModelTypes
{
  DEDragDestinationTypeAccepts(3DModels, [DPlatformFileTypes modelTypes]);
}

+ (BOOL)acceptsDragged3DModels
{
  return NO;
}

- (void)acceptDragged3DModels:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
}

#pragma mark - Drag/Drop Logic

+ (BOOL)acceptsDraggedItems
{
  return [self.class acceptsDraggedSounds] || [self.class acceptsDraggedImages] || [self.class acceptsDraggedVideos] ||
    [self.class acceptsDraggedDataFiles] || [self.class acceptsDraggedScripts] ||
    [self.class acceptsDraggedPasteboardData] || [self.class acceptsDraggedKeyframes] ||
    [self.class acceptsDraggedLottieAnimations] || [self.class acceptsDragged3DModels];
}

- (NSArray *)_allowedFileTypes
{
  NSMutableArray *fileTypes = [NSMutableArray new];
  [fileTypes addObjectsFromArray:[self.class acceptedSoundTypes]];
  [fileTypes addObjectsFromArray:[self.class acceptedImageTypes]];
  [fileTypes addObjectsFromArray:[self.class acceptedVideoTypes]];
  [fileTypes addObjectsFromArray:[self.class acceptedDataTypes]];
  [fileTypes addObjectsFromArray:[self.class acceptedScriptTypes]];
  [fileTypes addObjectsFromArray:[self.class acceptedKeyframesTypes]];
  [fileTypes addObjectsFromArray:[self.class acceptedLottieAnimations]];
  [fileTypes addObjectsFromArray:[self.class accepted3DModelTypes]];
  return [fileTypes copy];
}

- (NSArray *)allowedFilesFromDraggingInfo:(id<NSDraggingInfo>)sender
{
  NSArray<NSString *> *results = nil;

  NSFileManager *manager = [NSFileManager defaultManager];
  NSArray *allowedTypes = [self _allowedFileTypes];
  NSArray *files = [sender.draggingPasteboard propertyListForType:NSFilenamesPboardType];
  if (files.count == 0) {
    NSArray<NSURL *> *fileURLs =
      [sender.draggingPasteboard readObjectsForClasses:@[ [NSURL class] ]
                                               options:@{NSPasteboardURLReadingFileURLsOnlyKey : @YES}];
    if (fileURLs.count > 0) {
      files = [fileURLs map:^NSString *(NSURL *fileURL) {
        return fileURL.path;
      }];
    }
  }
  // If there are files
  if (files.count > 0) {
    results = [files objectsPassingTest:^(NSString *path, NSUInteger idx, BOOL *stop) {
      BOOL validFile = [allowedTypes containsObject:[path.pathExtension lowercaseString]];
      if (!validFile && [self.class acceptsDraggedFolders]) {
        // Check if this is a folder. If so recurse on the contents of the folder
        BOOL isDir = NO;
        return (BOOL)([manager fileExistsAtPath:path isDirectory:&isDir] && isDir);
      }
      return validFile;
    }];
  } else {
    NSURL *temporaryDirectory = [NSURL fileURLWithPath:NSTemporaryDirectory()];
    NSArray *promised = [sender namesOfPromisedFilesDroppedAtDestination:temporaryDirectory];
    if (promised) {
      results = [promised mapObjects:^(NSString *name, NSUInteger idx, BOOL *stop) {
        if ([allowedTypes containsObject:[name.pathExtension lowercaseString]]) {
          // If the promised file was not written when we asked for the file name, then we do not know
          // when it will be available. We need to add logic to track this path instead, but for now,
          // we will just ignore the drop to avoid crashing elsewhere.
          NSString *result = [[temporaryDirectory URLByAppendingPathComponent:name] path];
          if ([[NSFileManager defaultManager] fileExistsAtPath:result]) {
            return result;
          }
        }
        return (NSString *)nil;
      }];
    }
  }
  if (results) {
    results = [results sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
  }
  return results;
}

- (NSPasteboard *)allowedPasteboardFromDraggingInfo:(id<NSDraggingInfo>)sender
{
  NSPasteboard *allowedPasteboard = nil;

  NSArray *allowedTypes = [self.class acceptedPasteboardDataTypes];
  if ([sender.draggingPasteboard availableTypeFromArray:allowedTypes] != nil) {
    allowedPasteboard = sender.draggingPasteboard;
  }

  return allowedPasteboard;
}

- (NSDragOperation)_validDragOperation
{
  bool optionDown = ([NSApp currentEvent].modifierFlags & NSEventModifierFlagOption) != 0;
  if (_filesToImport.count > 0) {
    return optionDown ? NSDragOperationLink : NSDragOperationCopy;
  } else if (_pasteboard != nil) {
    return NSDragOperationCopy;
  } else {
    return NSDragOperationNone;
  }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
  DLogDebug(@"draggingEntered : %@. types %@", sender, [sender.draggingPasteboard types]);

  _filesToImport = [self allowedFilesFromDraggingInfo:sender];
  _pasteboard = [self allowedPasteboardFromDraggingInfo:sender];

  DLogDebug(@"Allowed files: %@, pasteboard: %@", _filesToImport, _pasteboard);

  return [self _validDragOperation];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender
{
  return [self _validDragOperation];
}

- (void)concludeDragOperation:(nullable id<NSDraggingInfo>)sender
{
  _filesToImport = nil;
  _pasteboard = nil;
}

// Returns a function that will return whether a file has one of the specified extensions.
typedef BOOL (^FileExtensionTestBlock)(NSString *);
FileExtensionTestBlock (^extensionIsIn)(NSArray *) = ^(NSArray *types) {
  return ^BOOL(NSString *filePath) {
    NSString *fileExtension = [[filePath pathExtension] lowercaseString];
    return [types containsObject:fileExtension];
  };
};

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
  CGPoint point = [self convertPoint:[sender draggingLocation] fromView:nil];

  NSArray *filesToImport = _filesToImport;
  if (filesToImport.count > 0) {
    NSArray *imagesToImport = [filesToImport filter:extensionIsIn([self.class acceptedImageTypes])];
    if (imagesToImport.count > 0) {
      [self acceptDraggedImages:imagesToImport atPoint:point];
    }

    NSArray *videosToImport = [filesToImport filter:extensionIsIn([self.class acceptedVideoTypes])];
    if (videosToImport.count > 0) {
      [self acceptDraggedVideos:videosToImport atPoint:point];
    }

    NSArray *soundFilesToImport = [filesToImport filter:extensionIsIn([self.class acceptedSoundTypes])];
    if (soundFilesToImport.count > 0) {
      [self acceptDraggedSounds:soundFilesToImport atPoint:point];
    }

    NSArray *dataToImport = [filesToImport filter:extensionIsIn([self.class acceptedDataTypes])];
    if (dataToImport.count > 0) {
      [self acceptDraggedDataFile:dataToImport atPoint:point];
    }

    NSArray *scriptsToImport = [filesToImport filter:extensionIsIn([self.class acceptedScriptTypes])];
    if (scriptsToImport.count > 0) {
      [self acceptDraggedScript:scriptsToImport atPoint:point];
    }

    NSArray<NSString *> *keyframesToImport = [filesToImport filter:extensionIsIn([self.class acceptedKeyframesTypes])];
    if (keyframesToImport.count > 0) {
      [self acceptDraggedKeyframes:keyframesToImport atPoint:point];
    }

    NSArray<NSString *> *lottieAnimationsToImport =
      [filesToImport filter:extensionIsIn([self.class acceptedLottieAnimations])];
    if (lottieAnimationsToImport.count > 0) {
      [self acceptDraggedLottieAnimations:lottieAnimationsToImport atPoint:point];
    }

    NSArray<NSString *> *modelsToImport = [filesToImport filter:extensionIsIn([self.class accepted3DModelTypes])];
    if (modelsToImport.count > 0) {
      [self acceptDragged3DModels:modelsToImport atPoint:point];
    }

    NSArray *foldersToImport = [filesToImport filter:^BOOL(NSString *path) {
      BOOL isDir = NO;
      return (BOOL)([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir] && isDir);
    }];
    if (foldersToImport.count > 0) {
      [self acceptDraggedFilesInFolders:foldersToImport atPoint:point];
    }

    return YES;
  }

  NSPasteboard *pasteboard = _pasteboard;
  if (pasteboard != nil) {
    [self acceptDraggedPasteboardData:pasteboard atPoint:point];

    return YES;
  }

  return NO;
}

@end
