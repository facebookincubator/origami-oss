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

#import <Cocoa/Cocoa.h>
#import <Common/DPlatformDefines.h>
#import <DEDevice/DEDeviceLibrary.h>

@class DDocumentColors;
@class DDocumentInfoModel;
@class DEAnalyticsWithPatchStatistics;
@class DEDeviceInfo;
@class DEDocument;
@class DEDocumentEditorState;
@class DEEngineBridge;
@class DEModelController;
@class DEResourceManager;
@class DFontManager;

// This will be posted after the document has been loaded
extern NSString *const DEDocumentDidFinishLoadingNotification;
extern NSString *const DEDocumentIsClosed;
extern NSString *const DEDocumentIsSaved;
extern NSString *const DEDocumentIsSavedAs;

@protocol DEDocumentDelegate <NSObject>

- (void)documentHasFinishedLoading;

@end

typedef void (^DEDocumentReadingCompletion)(DEDocument *);

#pragma mark - DEDocument

@interface DEDocument : NSDocument

- (instancetype)init NS_DESIGNATED_INITIALIZER;
+ (instancetype)new NS_UNAVAILABLE;

/**
 Not saved with the document and optional.
 */
@property (nonatomic, copy) DEDeviceInfo *initialDevice;

@property (nonatomic, copy) NSString *initialDeviceColor;

/**
 The cache directory created for this document
 */
@property (nonatomic, readonly, copy) NSURL *cacheDirectory;

/**
 The directory holding this document's embedded font files (the `fonts/` subfolder of the cache
 directory). Populated on open from the bundle and by font import/scan. Fonts here are written back
 into the bundle's `fonts/` folder on save.
 */
@property (nonatomic, readonly, copy) NSURL *fontsDirectoryURL;

/**
 Per-document manager that registers this prototype's embedded fonts with CoreText so they resolve
 by PostScript name while the document is open, and unregisters them when the document closes.
 */
@property (nonatomic, readonly) DFontManager *fontManager;

/**
 Filenames of the embedded fonts (in `fontsDirectoryURL`) that should be written into the bundle on
 save. Set by the Fonts drawer's model to commit staged embed/un-embed decisions. When nil, all font
 files in the folder are written.
 */
@property (nullable, nonatomic, copy) NSSet<NSString *> *fontFileNamesToEmbed;

/**
 The model controller is needed to load the document but we use this in other parts so allow it to be read here
 NOTE: STRONG AS THIS IS THE ONE AND TRUE MODEL CONTROLLER
 */
@property (nonatomic, readonly, strong) DEModelController *modelController;

/**
 The resource manager is used to add resources to the document
 */
@property (nonatomic, readonly, strong) DEResourceManager *resourceManager;

/**
 The engine bridge is used for serializing and is used right now by the editor so expose it here
 */
@property (nonatomic, readonly, strong) DEEngineBridge *engineBridge;

/**
 Can be loaded before the graph by using DDocument directly
 */
@property (nonatomic, copy) DDocumentInfoModel *infoModel;

/// Updates the document preview without marking the document dirty. Generated previews
/// are persisted on the next normal save/autosave and never replace user preview media.
- (void)updateGeneratedPreviewImage:(DImage *)previewImage autosave:(BOOL)autosave;

/// Copies a user-selected preview video into the document cache and marks the
/// document dirty so the video is saved into the document bundle.
- (BOOL)updatePreviewVideoURL:(NSURL *)previewVideoURL error:(NSError **)error;

/**
 Model for document-level color swatches (solid colors and gradients).
 */
@property (nullable, nonatomic, copy) DDocumentColors *documentColors;

/**
 Writes the current version (including unsaved changes) to a zip file in the temporary directory
 */
- (void)zipDocumentWithCallback:(void (^)(NSURL *zipURL, NSError *))callback;

/**
 This is to uniquely identifier a origami file, this is used for px cloud uploader so we can associate
 Origami file with a px cloud post.
 */
@property (nonatomic, readonly) NSString *identifier;

/**
 This is the identifier of the origami file that the file was branched or duplicated from
 */
@property (nullable, nonatomic, readonly) NSString *previousIdentifier;

/**
 This is the file creation date that is recorded for the file
 */
@property (nullable, nonatomic, readonly) NSDate *fileCreationDate;
/**
 Persistent state to read/write with state that persists for this document outside of the document
 on the local machine.
 */
@property (nonatomic, readonly, strong) DEDocumentEditorState *editorState;

/**
 Call this when the document is ready for interaction. The time will be measured using
 QuickPerformanceLogger and available via debugDocumentTimeToOpen too.
 */
- (void)logDocumentReadyForInteraction;

- (void)forceAutosaveAndResetChangeCount;

/**
 Document opening happens too early for our performance debug command to observer it. In addition to
 QuickPerformanceLogger this will also contain the time to open the document. Will be 0 until
 logDocumentReadyForInteraction is called.
 */
@property (nonatomic, readonly) NSTimeInterval debugDocumentTimeToOpen;

/**
 Whether this document should be checked for upgrades. For example, locked documents
 should not be because we should not change them.
 */
@property (nonatomic, readonly) BOOL shouldCheckForUpgrades;

/**
 Called when the ModelController has finished loading the document from disk.
 This can be set on DEDocument right when it is created and used as a finished callback. This is to make
 up for the fact that NSDocument doesn't have async loading callbacks.
 */
@property (nonatomic, copy) DEDocumentReadingCompletion readingCompletion;

/**
 Set to true on the outside when loading from a template so that we know. Unfortunately, DEDocumentController
 is the one that knows we are loading from a template and there is no NSDocument API to know that directly.
 */
@property (nonatomic, assign) BOOL isLoadingFromTemplate;

/**
 For logging events which should also include information about the document, such as number of patches, the
 number of components, the number of groups with layout enabled, etc.
 */
@property (nonatomic, readonly, strong) DEAnalyticsWithPatchStatistics *analyticsWithPatchStatistics;

/**
 Returns the size of the graph file. This is only updated when reading/writing from/to disk.
 */
@property (nonatomic, readonly, assign) NSUInteger graphFileSize;

@property (nonatomic, readonly) NSDate *dateAdded;

@property (nullable, nonatomic, readonly) NSString *prefilledPixelcloudCode;
@property (nullable, nonatomic, readonly) NSString *pixelcloudCode;

@property (nonatomic, readonly, assign) BOOL isLoading;

/// Set before a scratch document is shown. The policy follows the open instance, including after Save As.
@property (nonatomic, assign) BOOL omitsFromRecentDocuments;

/// True from the start of a save request through AppKit's save completion.
@property (nonatomic, readonly, assign) BOOL isSaving;

/// Also match the destination of a save in progress, before AppKit updates fileURL.
- (BOOL)isSavingToURL:(NSURL *)url;

/// Only call this when the document is closing or app is terminating to make sure that we teardown anything related to this document.
- (void)tearDown;

@end
