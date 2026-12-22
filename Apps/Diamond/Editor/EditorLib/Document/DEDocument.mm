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

#import "DEDocument.h"
#import "DEDocument+DEAnalytics.h"

#import <atomic>

#import <Common/DBundleDocument.h>
#import <Common/DDocument.h>
#import <Common/DDocumentColors.h>
#import <Common/DDocumentInfoModel.h>
#import <Common/DDocumentSystemInfoModel.h>
#import <Common/DFontManager.h>
#import <Common/DZipDocument.h>
#import <Common/ZZArchive+DAdditions.h>
#import <ComponentLibraryModel/DESystemInfoModel.h>
#import <ComponentLibraryModel/DESystemSemanticVersionModel+Mutations.h>
#import <ComponentLibraryPublishingModel/DEComponentPublishingSystemInfoModel+Mutations.h>
#import <ComponentLibraryPublishingModel/DESystemInfoDetailsModel.h>
#import <ComponentLibraryPublishingModel/DESystemPublishingDestinationModel.h>
#import <ComponentLibraryPublishingModel/DESystemPublishingStoreDestinationDetailsModel.h>
#import <ComponentStoreModel/DEComponentStoreCategoryModel.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSWindow+DEAdditions.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DEStyle.h>
#import <EditorUtils/DEUndoManager.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Log/DLog.h>
#import <Model/DEComposition.h>
#import <Model/DEFileMetadata+Utils.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchModel.h>
#import <PixelcloudPreferences/DEPixelcloudPreferences.h>
#import <DiamondPreferences/DEPreferences.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DRRendererInfo.h>
#import <Utils/DBuildInfo.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DLeakDetector.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSError+DEAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <Utils/NSFileWrapper+PathDictionary.h>
#import <Utils/NSURL+TempDirectory.h>
#import <diamond/foundation/defs.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DEAnalyticsWithPatchStatistics.h"
#import "DEComposition+NewDocumentCreator.h"
#import "DEDocumentController.h"
#import "DEDocumentEditorState.h"
#import "DEDocumentStateLogger.h"
#import "DEModelController.h"

static const NSTimeInterval timeEqualityInterval = 2; // 2 secs
NSString *const DEDocumentDidFinishLoadingNotification = @"DEDocumentDidFinishLoadingNotification";
NSString *const DEDocumentIsClosed = @"DEDocumentIsClosed";
NSString *const DEDocumentIsSaved = @"DEDocumentIsSaved";
NSString *const DEDocumentIsSavedAs = @"DEDocumentIsSavedAs";

static std::atomic<int32_t> globalInstanceKeyCounter(1);

@interface DEDocument ()
@property (nullable, nonatomic, copy) DEFileMetadata *metadata;
- (instancetype)initWithType:(NSString *)typeName error:(NSError **)outError NS_DESIGNATED_INITIALIZER;

@end

@implementation DEDocument {
  // Our main window controller
  NSWindowController *_editorWindowController;

  NSURL *_readBundleFileURL;

  BOOL _waitingForDeserialization;
  NSError *_Nullable _loadingError;
  BOOL _processingDuplicate;
  BOOL _isRestoring;
  NSUInteger _graphFileSize;

  int32_t _quickPerformanceLoggerInstanceKey;
  QPLTimestamp _debugDocumentOpenStartTime;

  // system information loading
  DDocumentSystemInfoModel *_documentSystemInfoModel;

  // Document colors for gradient/color persistence
  DDocumentColors *_documentColors;

  BOOL _isLoading;
  BOOL _wasDraft;
  NSCountedSet<NSURL *> *_saveDestinations; // Guarded by @synchronized(self).

  // Record previous prototype active time spent before the document branching by "save as"
  NSTimeInterval _previousPrototypeTotalActiveTimeSpent;

  DFontManager *_fontManager;
}

// Designated initializer. Creates anything shared between empty and existing documents (that doesn't wait until -makeWindowControllers)
// WARNING: This can happen on a background thread or main, depending on the whims of NSDocument
- (instancetype)init
{
  self = [super init]; // docs: can't return nil
  _isRestoring = NO;
  _wasDraft = NO;

  // Create the temporary cache directory for this document.
  _cacheDirectory = [NSURL randomTempDirWithError:nil];
  if (_cacheDirectory == nil) {
    return nil;
  }
  DLogDebug(@"Document Cache Directory: %@", [_cacheDirectory path]);

  _quickPerformanceLoggerInstanceKey = globalInstanceKeyCounter.fetch_add(1);
  QPLMarkerStart(QPLOrigamiStudioModule.OPEN_DOCUMENT, _quickPerformanceLoggerInstanceKey);
  _debugDocumentOpenStartTime = QPLGetTimestamp();

  // Use our custom undo manager class
  DEUndoManager *undoManager = [DEUndoManager new];
  self.undoManager = undoManager;

  const auto deviceLibrary = [DEDeviceLibrary sharedLibrary];
  const auto dc = [DEDocumentController sharedDocumentController];
  _initialDevice = [deviceLibrary deviceWithKey:dc.lastUsedDeviceKey];

  // Use the current selected device, but if there's none set, use the defaultDevice.
  if (!_initialDevice) {
    _initialDevice = [deviceLibrary defaultDevice];
  }

  // Create our engine bridge and our model controller
  _engineBridge = [DEEngineBridge newForExecution];
  [_engineBridge setResourceCachePath:_cacheDirectory completion:nullptr];
  [_engineBridge setDeviceInfo:_initialDevice completion:nullptr];

  // Sync the frame rate of our display link to the engine.
  {
    const NSUInteger frameRate = [DRDisplayLink sharedDisplayLink].frameRate;
    [_engineBridge setFrameRate:frameRate completion:nullptr];
  }

  _resourceManager = [[DEResourceManager alloc] initWithInitialDevice:_initialDevice document:self];
  _resourceManager.engineBridge = _engineBridge;
  _resourceManager.cacheDirectoryURL = _cacheDirectory;

  _modelController = [[DEModelController alloc] initWithEngineBridge:_engineBridge
                                                         undoManager:undoManager
                                                       initialDevice:_initialDevice
                                                     resourceManager:_resourceManager
                                                        patchLibrary:[DEPatchLibrary sharedLibrary]];

  _analyticsWithPatchStatistics = [[DEAnalyticsWithPatchStatistics alloc] initWithModelController:_modelController];

  self.metadata = [DEFileMetadata defaultFileMetadata];

  _isLoading = YES;

  _fontManager = [[DFontManager alloc] initWithFontsDirectoryURL:self.fontsDirectoryURL];

  return self;
}

- (NSURL *)fontsDirectoryURL
{
  return [_cacheDirectory URLByAppendingPathComponent:DDocumentFontsPath isDirectory:YES];
}

- (void)dealloc
{
  [self tearDown];
}

- (void)setMetadata:(DEFileMetadata *)metadata
{
  _metadata = [metadata copy];

  DEReportMustFixIfNil(_analyticsWithPatchStatistics, @"Analytics Patch statistics should be intialised first");
  [_analyticsWithPatchStatistics updateCompositionMetadata:metadata];
}

// Initializer for empty documents
- (instancetype)initWithType:(NSString *)typeName error:(NSError **)outError
{
  DEReportMustFixIfNotMainThread();
  self = [super initWithType:typeName error:outError];
  if (!self) {
    return nil;
  }
  return self;
}

- (NSString *)identifier
{
  return [_metadata identifier];
}

- (NSString *)previousIdentifier
{
  return [_metadata previousIdentifier];
}

- (NSString *)prefilledPixelcloudCode
{
  return [self pixelcloudCode] ?: [DEPixelcloudPreferences shortCodeForFileIdentifier:_metadata.previousIdentifier];
}

- (NSString *)pixelcloudCode
{
  return [DEPixelcloudPreferences shortCodeForFileIdentifier:self.identifier];
}

- (NSDate *)fileCreationDate
{
  return [_metadata fileCreateDate];
}

- (void)setInitialDevice:(DEDeviceInfo *)initialDevice
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_initialDevice, initialDevice);
  _initialDevice = initialDevice;

  // Update our model controller too
  [_modelController setDevice:initialDevice];
}

- (void)setInitialDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_initialDeviceColor,
                                                                                        deviceColor);
  _initialDeviceColor = deviceColor;
  [_modelController setDeviceColor:deviceColor];
}

#pragma mark - Document Info

- (void)setInfoModel:(DDocumentInfoModel *)infoModel
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_infoModel, infoModel);
  _infoModel = [infoModel copy];
  [self updateChangeCount:NSChangeDone];
}

- (void)updateGeneratedPreviewImage:(DImage *)previewImage autosave:(BOOL)autosave
{
  if (!previewImage) {
    return;
  }

  DDocumentInfoModel *infoModel = _infoModel ?: [DDocumentInfoModel defaultInfoModel];
  if (infoModel.previewVideoPath || infoModel.previewVideoURL ||
      infoModel.previewImageSource == DDocumentInfoPreviewImageSourceUser) {
    return;
  }

  _infoModel = [[infoModel modelWithGeneratedPreviewImage:previewImage] copy];

  if (!autosave || !self.fileURL || !self.fileType) {
    return;
  }

  [self saveToURL:self.fileURL ofType:self.fileType forSaveOperation:NSAutosaveInPlaceOperation completionHandler:nil];
}

- (BOOL)updatePreviewVideoURL:(NSURL *)previewVideoURL error:(NSError **)error
{
  if (!previewVideoURL) {
    return NO;
  }

  DDocumentInfoModel *infoModel = _infoModel ?: [DDocumentInfoModel defaultInfoModel];
  DDocumentInfoModel *previewInfoModel = [infoModel modelWithPreviewVideoURL:previewVideoURL];
  NSString *previewVideoPath = previewInfoModel.previewVideoPath;
  if (!previewVideoPath) {
    return NO;
  }

  NSURL *destinationURL = [_cacheDirectory URLByAppendingPathComponent:previewVideoPath];
  NSFileManager *fileManager = [NSFileManager defaultManager];
  if ([previewVideoURL.path isEqualToString:destinationURL.path]) {
    self.infoModel = previewInfoModel;
    return YES;
  }

  if (infoModel.previewVideoPath) {
    NSURL *existingPreviewURL = [_cacheDirectory URLByAppendingPathComponent:infoModel.previewVideoPath];
    [fileManager removeItemAtURL:existingPreviewURL error:nil];
  }
  [fileManager removeItemAtURL:destinationURL error:nil];

  if (![fileManager copyItemAtURL:previewVideoURL toURL:destinationURL error:error]) {
    return NO;
  }

  self.infoModel = [infoModel modelWithPreviewVideoURL:destinationURL];
  return YES;
}

- (DDocumentColors *)documentColors
{
  return _documentColors;
}

- (void)setDocumentColors:(DDocumentColors *)model
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_documentColors, model);
  _documentColors = [model copy];
  [self updateChangeCount:NSChangeDone];
}

- (NSUInteger)graphFileSize
{
  return _graphFileSize;
}

- (void)_updateGraphFileSize:(id)graphData
{
  if (NSData *graph = DESafeCastToClass(graphData, NSData)) {
    _graphFileSize = graph.length;
  } else {
    DECReportWarning(@"graph not found in serialized data.");
    return;
  }
}

#pragma mark - Window Controllers

- (void)makeWindowControllers
{
  Class windowContollerClass = DEDocumentController.sharedDocumentController.windowControllerClass;
  _editorWindowController = [windowContollerClass new];
  [self addWindowController:_editorWindowController];
  [self showWindows];

  [self _checkDocumentHasFinishedLoadingWithWarnings:nil];
}

- (void)close
{
  [super close];

  // Make sure we perform any teardown when we close.
  [self tearDown];

  // If the file is saved to disk, then also save the editor state to disk.
  if (self.fileURL != nil) {
    [_editorState persist];
  }

  [self removeWindowController:_editorWindowController];
  [_editorWindowController close];
  _editorWindowController = nil;

  [DLeakDetector monitor:_modelController];
  _modelController = nil;

  [_fontManager unregisterEmbeddedFonts];

  // Ensure we clean up after ourselves #shiplove
  [[NSFileManager defaultManager] removeItemAtURL:_cacheDirectory error:nil];
}

- (void)tearDown
{
  // The engine bridge needs to teardown the engine.
  if (_engineBridge) {
    [_engineBridge tearDown];
    _engineBridge = nil;
  }
}

#pragma mark - File Saving / Loading

+ (BOOL)preservesVersions
{
  return NO;
}

+ (BOOL)autosavesInPlace
{
  return YES;
}

+ (BOOL)canConcurrentlyReadDocumentsOfType:(NSString *)typeName
{
  return YES;
}

- (BOOL)canAsynchronouslyWriteToURL:(NSURL *)url
                             ofType:(NSString *)typeName
                   forSaveOperation:(NSSaveOperationType)saveOperation
{
  return YES;
}

- (NSArray<NSString *> *)writableTypesForSaveOperation:(NSSaveOperationType)saveOperation
{
  if (NSApp.currentEvent.optionIsDown) {
    // If option is down, then expose saving as .diamond. Note that we cannot just check
    // saveOperation == NSSaveAsOperation since that is the case on first save.
    return @[ DOrigamiDocumentType, DDiamondBundleDocumentType ];
  } else {
    return @[ DOrigamiDocumentType ];
  }
}

- (void)setFileURL:(NSURL *)fileURL
{
  [super setFileURL:fileURL];
}

- (void)forceAutosaveAndResetChangeCount
{
  [self.undoManager removeAllActions];
  auto __weak weakSelf = self;
  [self autosaveWithImplicitCancellability:YES
                         completionHandler:^(NSError *_Nullable errorOrNil) {
                           if (!errorOrNil) {
                             // Finally, flag we have no changes. This will remove things like the "edited" subtitle
                             [weakSelf updateChangeCount:NSChangeCleared];
                           }
                         }];
}

- (BOOL)isSaving
{
  @synchronized(self) {
    return _saveDestinations.count != 0;
  }
}

- (BOOL)isSavingToURL:(NSURL *)url
{
  NSURL *const saveURL = url.URLByStandardizingPath.URLByResolvingSymlinksInPath;
  @synchronized(self) {
    return [_saveDestinations containsObject:saveURL];
  }
}

- (void)saveToURL:(NSURL *)url
             ofType:(NSString *)typeName
   forSaveOperation:(NSSaveOperationType)saveOperation
  completionHandler:(void (^)(NSError *_Nullable))completionHandler
{
  NSURL *const saveURL = url.URLByStandardizingPath.URLByResolvingSymlinksInPath ?: url;
  @synchronized(self) {
    if (!_saveDestinations) {
      _saveDestinations = [NSCountedSet new];
    }
    [_saveDestinations addObject:saveURL];
  }
  auto __weak weakSelf = self;
  [super saveToURL:url
               ofType:typeName
     forSaveOperation:saveOperation
    completionHandler:^(NSError *error) {
      auto strongSelf = weakSelf;
      if (!strongSelf) {
        return;
      }

      DEAnalyticsWithPatchStatistics *logger = strongSelf->_analyticsWithPatchStatistics;

      if (!error) {
        // Log analytics based on save operation type
        if (saveOperation == NSSaveAsOperation && !strongSelf->_wasDraft) {
          [logger trackSavedAsComposition:strongSelf.analyticsVirtualDeviceName
            previousPrototypeTotalActiveTimeSpent:strongSelf->_previousPrototypeTotalActiveTimeSpent];
          // Send a notification to mark the new branched document as active
          [[NSNotificationCenter defaultCenter] postNotificationName:DEDocumentIsSavedAs object:strongSelf];
        } else if (saveOperation == NSSaveOperation) {
          [logger trackSavedComposition:strongSelf.analyticsVirtualDeviceName];
        }
      }

      strongSelf->_wasDraft = NO;
      @synchronized(strongSelf) {
        [strongSelf->_saveDestinations removeObject:saveURL];
      }
      // Call the original completion block
      if (completionHandler) {
        completionHandler(error);
      }
    }];
}

- (BOOL)writeToURL:(NSURL *)url
               ofType:(NSString *)typeName
     forSaveOperation:(NSSaveOperationType)saveOperation
  originalContentsURL:(nullable NSURL *)absoluteOriginalContentsURL
                error:(NSError **)outError
{
  DEFileMetadata *metadata;

  if (self.isDraft) {
    // If this is a draft then it is a new file in this version and we should also set
    // the createdWithAppVersion to the currentAppVersion.
    // We also need to get the current time and write to the metadata, since date added
    // is based on when it writes to disk
    _wasDraft = YES;
    metadata = [_metadata metadataForCreatedFile];
  } else if (saveOperation == NSSaveAsOperation) {
    // If this is a save as operation, then this is considered branching
    // mark the document before branching as inactive and record the previous prototype total active time spent
    _previousPrototypeTotalActiveTimeSpent =
      [[DEDocumentStateLogger sharedInstance] getTotalActiveTimeSpentUntilNowWithDocumentID:_metadata.identifier];
    [[NSNotificationCenter defaultCenter] postNotificationName:DEDocumentIsSavedAs object:nil];
    metadata = [_metadata metadataForDuplicatedFile];
  } else {
    metadata = [_metadata metadataForUpdatedFile];
  }

  self.metadata = metadata;

  DDocumentInfoModel *infoModel = _infoModel;
  NSURL *const cacheDirectoryURL = _cacheDirectory;
  NSURL *const existingDiamondURL = _readBundleFileURL;
  NSURL *const existingOrigamiURL = [typeName isEqualToString:DOrigamiDocumentType] ? self.fileURL : nil;

  // Now that we are done accessing shared ivars which are usually main-thread-only, we can unblock the
  // main thread. The rest of saving is done just in the background.
  [self unblockUserInteraction];

  dispatch_semaphore_t sema = dispatch_semaphore_create(0);
  __block NSDictionary *ser = nil;

  [_engineBridge
    requestSerializedRepresentationWithFileMetadata:metadata
                                         completion:^void(NSDictionary<NSString *, id> *serialized, NSError *error) {
                                           DECReportMustFixIfMainThread(); // This must not be main thread since NSDocument has blocked main.
                                           ser = serialized;
                                           *outError = error;
                                           dispatch_semaphore_signal(sema);
                                         }];

  // Block this background save operation until the engine has finished gathering up the data to be serialized
  dispatch_semaphore_wait(sema, DISPATCH_TIME_FOREVER);

  // I don't think this actually happens, make assumptions
  DEReportMustFixIf([url isEqualTo:absoluteOriginalContentsURL],
                    @"This doesn't happen because nsdocument atomic writes happen to the side.");

  [self _updateGraphFileSize:ser[@"graph"]];

  DDocument *docForWriting = [[DDocument alloc] initWithSerialized:ser
                                                          fileType:typeName
                                                 preferredFilename:url.lastPathComponent
                                                      documentInfo:infoModel
                                                 cacheDirectoryURL:cacheDirectoryURL
                                                existingDiamondURL:existingDiamondURL
                                                existingOrigamiURL:existingOrigamiURL];

  if (_modelController.systemInfoModel != nil) {
    DDocumentSystemInfoModel *documentSystemInfoModel =
      [self _getDocumentSystemInfoModel:_modelController.systemInfoModel];
    docForWriting.systemInfoModel = documentSystemInfoModel;
  }

  docForWriting.documentColors = _documentColors;
  docForWriting.fontFileNamesToEmbed = self.fontFileNamesToEmbed;

  BOOL result = [docForWriting writeToURL:url error:outError];
  if (result && saveOperation < NSAutosaveInPlaceOperation) {
    // We dispatch this because it can cause a deadlock during save otherwise
    dispatch_async(dispatch_get_main_queue(), ^{
      // Notify the document was saved, only on intentional user-driven save actions
      [[NSNotificationCenter defaultCenter] postNotificationName:DEDocumentIsSaved object:self];
    });
  }
  return result;
}

- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError *__autoreleasing *)outError
{
  // When this method is called self.fileURL does not have the URL for the file, so we need to store this,
  // so that we can grab resources out of the original file.
  _readBundleFileURL = url;

  if ([typeName isEqualToString:DOrigamiDocumentType]) {
    DDocument *zipDoc = [[DDocument alloc] initWithContentsOfURL:url fileType:DOrigamiDocumentType error:outError];

    if (!zipDoc) {
      return NO;
    }

    // Decompress zip file to temp, call it diamond, be tricky haha. Or dumb. :((
    NSURL *tempURL = [DDocument randomTempURLForWriting];
    if (![zipDoc writeDiamondBundleToURL:tempURL error:outError]) {
      return NO;
    }

    // TODO(13751592): this is bad because it commits us to leaving this diamond file here in the temporary directory
    // If the viewer doesn't request resources from the bundle, they don't end up in the cache, so we're stuck :(
    // [[NSFileManager defaultManager] removeItemAtURL:tempURL error:outError];
    _readBundleFileURL = tempURL;

    NSFileWrapper *w = [[NSFileWrapper alloc] initWithURL:tempURL
                                                  options:NSFileWrapperReadingWithoutMapping
                                                    error:outError];
    if (!w) {
      return NO;
    }

    BOOL ok = [self readFromURL:tempURL ofType:DDiamondBundleDocumentType error:outError];

    // While we could load this data from the bundle, it's better to be actually testing our code
    _infoModel = zipDoc.info;

    return ok;
  } else {
    DBundleDocument *bundleDoc = (DBundleDocument *)[[DDocument alloc] initWithContentsOfURL:url
                                                                                    fileType:typeName
                                                                                       error:outError];
    if (!bundleDoc) {
      return NO;
    }

    if (DEPreferences.makeBackups) {
      DEBackupOrigamiFileOlderThan(self.fileURL, diamond::OrigamiFileVersionCurrent);
    }

    _infoModel = bundleDoc.info;
    _documentSystemInfoModel = bundleDoc.systemInfoModel;
    _documentColors = bundleDoc.documentColors;

    // Copy any embedded fonts into the cache so they have stable local file URLs and get written
    // back into the bundle on save, then register them so they render and appear in the font picker.
    [bundleDoc copyEmbeddedFontsToCacheDirectory:_cacheDirectory error:nil];
    [_fontManager registerEmbeddedFonts];

    NSDictionary *serialized = [bundleDoc.fileWrapper recursiveTransformToSerializedWithBaseURL:url];
    [self _updateGraphFileSize:serialized[@"graph"]];
    return [self readFromSerialized:serialized type:typeName];
  }
  return NO;
}

- (BOOL)readFromSerialized:(NSDictionary<NSString *, id /* (NSString | NSData) */> *)serialized type:(NSString *)type
{
  // Note that we are waiting for deserialization and clear in callback.
  _waitingForDeserialization = YES;
  // Will be called from a main thread
  auto __weak weakSelf = self;
  [_modelController loadFromSerializedRepresentation:serialized
                                        documentType:type
                                         instanceKey:_quickPerformanceLoggerInstanceKey
                                      withCompletion:^(DEFileMetadata *fileMetadata,
                                                       NSArray<NSError *> *_Nullable warnings,
                                                       NSError *_Nullable error) {
                                        DECReportMustFixIfNotMainThread();
                                        if (auto strongSelf = weakSelf) {
                                          strongSelf->_waitingForDeserialization = NO;
                                          strongSelf.initialDeviceColor = strongSelf.modelController.deviceColor;
                                          strongSelf.initialDevice = strongSelf.modelController.device;
                                          [strongSelf->_modelController
                                            loadSystemInfoModel:[strongSelf _convertDocumentSystemInfoModel]
                                                 withComponents:[strongSelf _getDocumentSystemInfoModelComponents]];

                                          // Make sure to call this last after loading everything from the model so that it is all available.
                                          [strongSelf
                                            _onLoadSerializedRepresentationCompleteWithFileMetadata:fileMetadata
                                                                                           warnings:warnings
                                                                                              error:error];
                                          if (strongSelf.readingCompletion) {
                                            strongSelf.readingCompletion(strongSelf);
                                            strongSelf.readingCompletion = nil;
                                          }
                                        }
                                      }];
  return YES;
}

- (NSDate *)dateAdded
{
  NSDate *rslt = nil;
  MDItemRef inspectedRef = nil;

  NSURL *fileURL = self.fileURL;
  if (fileURL) {
    inspectedRef = MDItemCreateWithURL(kCFAllocatorDefault, (CFURLRef)fileURL);
    if (inspectedRef) {
      CFTypeRef cfRslt = MDItemCopyAttribute(inspectedRef, kMDItemDateAdded);
      if (cfRslt) {
        rslt = (NSDate *)CFBridgingRelease(cfRslt);
      }

      CFRelease(inspectedRef);
    }
  }

  return rslt;
}

- (void)_onLoadSerializedRepresentationCompleteWithFileMetadata:(nullable DEFileMetadata *)fileMetadata
                                                       warnings:(nullable NSArray<NSError *> *)warnings
                                                          error:(nullable NSError *)error
{
  _loadingError = error;

  DEFileMetadata *resultFileMetadata = _metadata;
  BOOL detectDuplicatedOrDownloaded = NO;
  if (_processingDuplicate) {
    // If we are processing a duplicated file, then we don't want to duplicate the metadata/identifier but keep the new one we already generated
    _processingDuplicate = NO; // Also mark we are finished loading as a duplicate
    [self.modelController clearComponentSourceUUIDForDuplication];
  } else if (_isLoadingFromTemplate) {
    // If we loaded from a template, then we don't want to reuse the metadata/identifier, but use the one we generated
    _isLoadingFromTemplate = NO; // Also mark we are finished loading from the template
    [self.modelController clearComponentSourceUUIDForDuplication];
  } else if (!self.isDraft && self.fileURL) {
    // If it's not a duplicating a file, then we wanted to check if the file has ever been duplicated outside of Origami.
    // Or downloaded from elsewhere

    NSDate *dateAdded = self.dateAdded;
    DEReportMustFixIfNil(dateAdded, @"Date Added is nil");
    if (!self.dateAdded) {
      // If there is no added date for some reason, we should not do anything
      resultFileMetadata = [fileMetadata copy];
    } else if (fabs(fileMetadata.createdTime) > DBL_EPSILON) {
      // The Origami file has a creation time saved to the metadata

      // The filemeta data created time might have a lag between the file system added time, so we check
      // if the time difference between added and the file metadata is within a boundary of time
      NSTimeInterval addedTime = dateAdded.timeIntervalSince1970;
      if (fabs(addedTime - fileMetadata.createdTime) <= timeEqualityInterval) {
        resultFileMetadata = [fileMetadata copy];
      } else {
        // If the added date is different to the metadata this indicates that the file has been duplicated
        // outside of origami, so update it to be the metadata for a duplicated file.
        resultFileMetadata = [fileMetadata metadataForDuplicatedFile];
        detectDuplicatedOrDownloaded = YES;
      }
    } else {
      // For old files, that don't have the creation time saved to metadata, we don't treat them as duplicates.
      // We are just gonna write the creation time to the meta data instead, for future duplications.
      resultFileMetadata = [fileMetadata metadataWithCurrentCreatedTime];
    }
  } else {
    resultFileMetadata = [fileMetadata copy];
  }

  self.metadata = resultFileMetadata;

  if (detectDuplicatedOrDownloaded) {
    [self _trackDetectDuplicatedOrDownloadedEvent:resultFileMetadata];
  } else if (_isRestoring) {
    [self _trackRestoredDocumentEvent:resultFileMetadata];
  }

  // Make sure that we have a componentSourceUUID. Note that we will have cleared it above if duplicating
  // or creating from a template to ensure that a new one is generated for new documents.
  [self.modelController generateOrDetermineComponentSourceUUIDIfEmpty];

  [self _checkDocumentHasFinishedLoadingWithWarnings:warnings];
}

- (void)_trackDetectDuplicatedOrDownloadedEvent:(DEFileMetadata *)filemetadata
{
  NSString *const pixelcloudCode = [DEPixelcloudPreferences shortCodeForFileIdentifier:filemetadata.identifier];
  [[DEFalcoAnalytics sharedAnalytics] logCompositionDetectDupedOrDownloaded:filemetadata.identifier
                                                        previousPrototypeId:filemetadata.previousIdentifier
                                                             pixelcloudCode:pixelcloudCode];
}

- (void)_trackRestoredDocumentEvent:(DEFileMetadata *)filemetadata
{
  NSString *pixelcloudCode = [DEPixelcloudPreferences shortCodeForFileIdentifier:filemetadata.identifier];
  [[DEFalcoAnalytics sharedAnalytics] logCompositionRestoration:filemetadata.identifier
                                            previousPrototypeId:filemetadata.previousIdentifier
                                                 pixelcloudCode:pixelcloudCode];
}

- (void)_checkDocumentHasFinishedLoadingWithWarnings:(nullable NSArray<NSError *> *)warnings
{
  if (_editorWindowController == nil) {
    // Window controller has not be created yet, so not finished loading.
    return;
  } else if (_waitingForDeserialization) {
    // Still waiting for deserialization to finish.
    return;
  }

  if (_isRestoring) {
    _isRestoring = NO;
  }

  // If we reached here, then we have everything we need and have finished loading.

  // Opened document successfully so track event
  [_analyticsWithPatchStatistics trackCompositionOpened:self.analyticsVirtualDeviceName];

  // Keep track of the device we loaded from the document and ensure we set this properly
  if (_modelController.device) {
    _initialDevice = _modelController.device;
  }

  // Document fully loaded, so we can build an editor state to reference the specific state for this document.
  _editorState = [DEDocumentEditorState newWithDocument:self];

  if (_loadingError) {
    NSAlert *alert = [NSAlert alertWithError:_loadingError];
    alert.alertStyle = NSAlertStyleCritical;

    // Check if the error has a recovery URL and make relevant text a clickable link
    NSURL *recoveryURL = _loadingError.userInfo[NSURLErrorKey];
    if (recoveryURL) {
      NSString *informativeText = alert.informativeText;
      NSRange linkRange = NSMakeRange(NSNotFound, 0);
      NSRange origamiVersionRange = [informativeText rangeOfString:@"Origami v" options:NSLiteralSearch];
      if (origamiVersionRange.location != NSNotFound) {
        // Extend the range to include the version number (e.g., "Origami v204")
        NSUInteger versionStart = NSMaxRange(origamiVersionRange);
        NSUInteger versionEnd = versionStart;
        while (versionEnd < informativeText.length &&
               [[NSCharacterSet decimalDigitCharacterSet]
                 characterIsMember:[informativeText characterAtIndex:versionEnd]]) {
          versionEnd++;
        }
        linkRange = NSMakeRange(origamiVersionRange.location, versionEnd - origamiVersionRange.location);
      } else {
        NSRange downloadLatestRange = [informativeText rangeOfString:@"download the latest version of Origami"
                                                             options:NSCaseInsensitiveSearch];
        if (downloadLatestRange.location != NSNotFound) {
          linkRange = downloadLatestRange;
        }
      }

      // Apply link attributes if we found a matching pattern
      if (linkRange.location != NSNotFound) {
        NSMutableAttributedString *attrString = [[NSMutableAttributedString alloc] initWithString:informativeText];
        [attrString addAttribute:NSLinkAttributeName value:recoveryURL range:linkRange];
        [attrString addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:linkRange];
        [attrString addAttribute:NSForegroundColorAttributeName value:[NSColor linkColor] range:linkRange];

        // Find the informative text field in the alert and set the attributed string directly
        for (NSView *view in alert.window.contentView.subviews) {
          if (NSTextField *textField = DESafeCastToClass(view, NSTextField)) {
            if ([textField.stringValue isEqualToString:informativeText]) {
              textField.allowsEditingTextAttributes = YES;
              textField.selectable = YES;
              textField.attributedStringValue = attrString;
              break;
            }
          }
        }
      }
    }

    [alert beginSheetModalForWindow:_editorWindowController.window
                  completionHandler:^(NSModalResponse returnCode) {
                    [self close];
                  }];
    return;
  } else if (warnings.count) {
    BOOL multipleWarnings = warnings.count > 1;
    for (NSError *error in warnings) {
      NSAlert *alert = [NSAlert alertWithError:error];
      alert.alertStyle = NSAlertStyleWarning;
      if (multipleWarnings) {
        [alert addButtonWithTitle:NSLocalizedString(@"OK To All", @"Button to close all warnings")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"Button to close all warnings")];
      }
      auto __weak weakSelf = self;
      [alert beginSheetModalForWindow:_editorWindowController.window
                    completionHandler:^(NSModalResponse returnCode) {
                      if (auto strongSelf = weakSelf) {
                        if (returnCode == NSAlertFirstButtonReturn) {
                          for (NSWindow *sheet in strongSelf->_editorWindowController.window.sheets) {
                            [strongSelf->_editorWindowController.window endSheet:sheet];
                          }
                        }
                      }
                    }];
    }
  }
  // Notify our window controller that we have loaded the document, make sure this happens on the main queue
  if ([_editorWindowController respondsToSelector:@selector(documentHasFinishedLoading)]) {
    [_editorWindowController performSelector:@selector(documentHasFinishedLoading)];
  }

  _isLoading = NO;
  [[NSNotificationCenter defaultCenter] postNotificationName:@"com.facebook.diamond.document.didFinishLoading"
                                                      object:self];
}

- (NSURL *)packageURL
{
  return _readBundleFileURL ?: self.fileURL;
}

- (void)zipDocumentWithCallback:(void (^)(NSURL *zipURL, NSError *zipError))callback
{
  // Save the composition to the temporary directory, since we don't know if the current one is
  // saved at all or has the latest changes.
  NSString *fileName = [self.fileURL lastPathComponent];
  if (!fileName) {
    fileName = self.displayName;
  }

  // Write our document to the temporary directory
  NSURL *temp = [NSURL fileURLWithPath:NSTemporaryDirectory()];
  NSURL *zipURL = [temp URLByAppendingPathComponent:fileName];
  if (![zipURL.pathExtension isEqualToString:DDocumentOrigamiExtension]) {
    zipURL = [[zipURL URLByDeletingPathExtension] URLByAppendingPathExtension:DDocumentOrigamiExtension];
  }

  [self saveToURL:zipURL
               ofType:DOrigamiDocumentType
     forSaveOperation:NSSaveToOperation
    completionHandler:^(NSError *_Nullable errorOrNil) {
      callback(errorOrNil ? nil : zipURL, errorOrNil);
    }];
}

- (void)restoreDocumentWindowWithIdentifier:(NSString *)identifier
                                      state:(NSCoder *)state
                          completionHandler:(void (^)(NSWindow *_Nullable, NSError *_Nullable))completionHandler
{
  if ([identifier isEqualToString:@"Viewer"]) {
    // Don't restore our viewer as it's created as a child window
    // Also, don't restore a new unsaved document
    completionHandler(nil, nil);
    return;
  }

  _isRestoring = YES;

  [super restoreDocumentWindowWithIdentifier:identifier
                                       state:state
                           completionHandler:^(NSWindow *w, NSError *e) {
                             // Validate our frame is at least our minimum frame for the editor
                             const CGSize minimum = DEMinimumEditorWindowSize;
                             if (w.frame.size.width < minimum.width || w.frame.size.height < minimum.height) {
                               CGRect frame = w.frame;
                               frame.size = minimum;
                               [w setFrame:frame display:YES];
                             }
                             completionHandler(w, e);
                           }];
}

- (NSDocument *)duplicateAndReturnError:(NSError *_Nullable *)outError
{
  DEDocument *document = [super duplicateAndReturnError:outError];
  document->_processingDuplicate = YES;

  // Generate a new identifier for duplicate files so it's registered as a different file
  // Save the new appVersion but keep the original created version from the old file.
  DEFileMetadata *dupeMetadata = [_metadata metadataForDuplicatedFile];
  document->_metadata = dupeMetadata;

  const NSTimeInterval previousPrototypeTotalActiveTimeSpent =
    [[DEDocumentStateLogger sharedInstance] getTotalActiveTimeSpentUntilNowWithDocumentID:document.previousIdentifier];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.CompositionDuplicated
                                           userInfo:@{@"virtual_device_name" : document.analyticsVirtualDeviceName}];
  [[DEFalcoAnalytics sharedAnalytics] logCompositionDuplicated:document.analyticsVirtualDeviceName
                                                   prototypeId:document.identifier
                                           previousPrototypeId:document.previousIdentifier
                                                pixelcloudCode:document.pixelcloudCode
                         previousPrototypeTotalActiveTimeSpent:previousPrototypeTotalActiveTimeSpent];

  return document;
}

- (void)logDocumentReadyForInteraction
{
  QPLMarkerEnd(QPLOrigamiStudioModule.OPEN_DOCUMENT, _quickPerformanceLoggerInstanceKey, PerfLoggerActions.SUCCESS);
  _debugDocumentTimeToOpen = QPLGetTimestamp() - _debugDocumentOpenStartTime;

  // Also log that this document was created, if this is a draft document. This is the best
  // time to have the document fully setup so we can get information from it but know that
  // this will only be called once on open/create.
  if (self.isDraft) {
    NSString *pixelcloud = [DEPixelcloudPreferences shortCodeForFileIdentifier:self.identifier];
    [[DEFalcoAnalytics sharedAnalytics] logCompositionCreated:self.analyticsVirtualDeviceName
                                                   documentId:self.identifier
                                           previousDocumentId:self.previousIdentifier
                                               pixelcloudCode:pixelcloud];
  }
}

- (BOOL)shouldCheckForUpgrades
{
  // Do not prompt for upgrades if...
  if (self.isLocked // it is immutable and would have to be duplicated)
      || self.isBrowsingVersions) { // we just want to see what was there
    return NO;
  }

  return YES;
}

#pragma mark - System information writing

- (DDocumentSystemInfoModel *)_getDocumentSystemInfoModel:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
  NSData *componentsData = [self _generateComponentsJSON:systemInfoModel.components];

  return [[DDocumentSystemInfoModel alloc]
               initWithName:systemInfoModel.detailsModel.name
                   systemID:systemInfoModel.detailsModel.systemID
             legacySystemID:systemInfoModel.detailsModel.legacySystemID
          systemDescription:systemInfoModel.detailsModel.systemDescription
                     author:systemInfoModel.detailsModel.author
                    version:[systemInfoModel.detailsModel.version toString]
               releaseNotes:systemInfoModel.detailsModel.releaseNotes
                   keywords:systemInfoModel.detailsModel.keywords
                    iconURL:systemInfoModel.detailsModel.iconURL
               thumbnailURL:systemInfoModel.detailsModel.thumbnailURL
              textStylesURL:systemInfoModel.textStylesURL
                  colorsURL:systemInfoModel.colorsURL
             componentsData:componentsData
    localExportDirectoryURL:systemInfoModel.destinationModel.localExportDirectoryURL
                    tagline:systemInfoModel.destinationModel.storeDetailsModel.tagline
         categoryIdentifier:systemInfoModel.destinationModel.storeDetailsModel.category.identifier
              categoryTitle:systemInfoModel.destinationModel.storeDetailsModel.category.name
             bannerImageURL:systemInfoModel.destinationModel.storeDetailsModel.bannerImageURL
             publishToStore:systemInfoModel.destinationModel.publishToStore];
}

- (NSData *)_generateComponentsJSON:(NSArray<DEComponent *> *)components
{
  NSCharacterSet *characterSet = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
  NSString *documentURLEscaped = [[self.fileURL absoluteString] stringByReplacingOccurrencesOfString:@" "
                                                                                          withString:@"%20"];
  NSString *documentURL = [documentURLEscaped stringByTrimmingCharactersInSet:characterSet];

  NSMutableArray<NSDictionary *> *toSerialize = [NSMutableArray new];
  for (DEComponent *component in components) {
    NSMutableDictionary<NSString *, NSObject *> *componentProperties = [NSMutableDictionary new];
    componentProperties[@"export"] = @YES;
    componentProperties[@"identifier"] = @(component.identifier);
    componentProperties[@"documentURL"] = documentURL;
    componentProperties[@"name"] = component.name;
    [toSerialize addObject:componentProperties];
  }
  NSData *jsonData = [NSJSONSerialization dataWithJSONObject:toSerialize options:NSJSONWritingPrettyPrinted error:nil];
  return jsonData;
}

#pragma mark - System information loading

- (DEComponentPublishingSystemInfoModel *)_convertDocumentSystemInfoModel
{
  if (_documentSystemInfoModel) {
    NSError *error = nil;
    DEComponentPublishingSystemInfoModel *const systemInfoModel =
      [DEComponentPublishingSystemInfoModel fromDocumentModel:_documentSystemInfoModel withError:&error];
    if (error || !systemInfoModel) {
      DEReportMustFix(@"Could not convert document info model to system info model. Error: %@", error);
      return nil;
    }

    return systemInfoModel;
  }
  return nil;
}

- (NSSet<NSNumber *> *)_getDocumentSystemInfoModelComponents
{
  if (_documentSystemInfoModel) {
    NSArray *systemInformationComponentsJSON =
      [NSJSONSerialization JSONObjectWithData:_documentSystemInfoModel.componentsData
                                      options:NSJSONReadingMutableContainers
                                        error:nil];
    NSMutableSet *componentIdentifiers = [NSMutableSet new];
    for (NSDictionary *dictionary in systemInformationComponentsJSON) {
      [componentIdentifiers addObject:dictionary[@"identifier"]];
    }
    return [componentIdentifiers copy];
  }
  return nil;
}

@end
