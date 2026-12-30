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

#import "DCompositionDownloadController.h"

#import <Common/DDocument.h>
#import <Common/OrigamiRemoteFileURL.h>
#import <Deeplinking/DPixelcloudFileURLResolver.h>
#import <Utils/DESafeAccess.h>

NSString *const kDCompositionDownloadControllerErrorDomain = @"com.facebook.origami.compositiondownload";

NS_ASSUME_NONNULL_BEGIN

@interface DCompositionDownloadController () <NSURLSessionDownloadDelegate>

@property (nonatomic, readonly, strong) DDeeplinkingAlertViewController *alertsController;
@property (nullable, nonatomic, readonly, strong) id<DPixelcloudFileURLResolver> pixelcloudFileURLResolver;
@property (nonatomic, readonly, copy) NSURL *url;

@end

@implementation DCompositionDownloadController {
  NSAlert *_Nullable _progressAlert;
  NSProgressIndicator *_Nullable _progressIndicator;

  NSURL *_folderForComposition;

  // @TODO: Remove this when we refactor this downloadController
  // Only meant to be used in the Viewer app.
  NSString *_Nullable _finalFileName;
  BOOL _downloadSourceIsAlreadyTrusted;

  void (^_downloadCompletionHandlerOnMainQueue)(NSURL *_Nullable, NSError *_Nullable);
}

+ (instancetype)startDownloadWithURL:(NSURL *)url
                  folderForComposition:(NSURL *)folder
                         finalFileName:(nullable NSString *)finalFileName
        downloadSourceIsAlreadyTrusted:(BOOL)downloadSourceIsAlreadyTrusted
             pixelcloudFileURLResolver:(nullable id<DPixelcloudFileURLResolver>)pixelcloudFileURLResolver
  downloadCompletionHandlerOnMainQueue:(void (^)(NSURL *_Nullable fileLocation, NSError *_Nullable error))callback
{
  DCompositionDownloadController *downloadController = [[self alloc] initWithDownloadURL:url
                                                                    folderForComposition:folder
                                                                           finalFileName:finalFileName
                                                          downloadSourceIsAlreadyTrusted:downloadSourceIsAlreadyTrusted
                                                               pixelcloudFileURLResolver:pixelcloudFileURLResolver
                                                    downloadCompletionHandlerOnMainQueue:callback];
  [downloadController startDownload];
  return downloadController;
}

- (instancetype)initWithDownloadURL:(NSURL *)url
                  folderForComposition:(NSURL *)folder
                         finalFileName:(nullable NSString *)finalFileName
        downloadSourceIsAlreadyTrusted:(BOOL)downloadSourceIsAlreadyTrusted
             pixelcloudFileURLResolver:(nullable id<DPixelcloudFileURLResolver>)pixelcloudFileURLResolver
  downloadCompletionHandlerOnMainQueue:(void (^)(NSURL *_Nullable, NSError *_Nullable))callback
{
  self = [super init];
  if (self) {
    _alertsController = [[DDeeplinkingAlertViewController alloc] init];
    _url = [url copy];
    _folderForComposition = [folder copy];
    _finalFileName = [finalFileName copy];
    _pixelcloudFileURLResolver = pixelcloudFileURLResolver;
    _downloadSourceIsAlreadyTrusted = downloadSourceIsAlreadyTrusted;
    _downloadCompletionHandlerOnMainQueue = [callback copy];
    _progressAlert = nil;
    _progressIndicator = nil;
  }
  return self;
}

- (void)startDownload
{
  NSURL *downloadURL = [DCompositionDownloadController addressForFileDownloadFromURL:_url];
  if (!downloadURL) {
    return;
  }

  NSURLComponents *components = [NSURLComponents componentsWithURL:downloadURL resolvingAgainstBaseURL:NO];
  if (_downloadSourceIsAlreadyTrusted || [[components scheme] isEqualToString:@"file"]) {
    [self continueOpenRemoteFileWithDownloadURL:downloadURL];
  } else {
    [self->_alertsController confirmUserIntentThenPerformAction:^(void) {
      [self continueOpenRemoteFileWithDownloadURL:downloadURL];
    }];
  }
}

+ (NSURL *_Nullable)addressForFileDownloadFromURL:(NSURL *)url
{
  NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:false];
  if ([components.host isEqualToString:@"downloadURL"]) {
    // This is a URL where we store everything as percent-encoded parameters
    for (NSURLQueryItem *item in components.queryItems) {
      if ([item.name isEqualToString:@"url"]) {
        NSString *downloadURLString;
        if ([item.value hasPrefix:@"file:///"]) {
          downloadURLString = item.value;
        } else {
          downloadURLString = [item.value stringByRemovingPercentEncoding];
        }
        return downloadURLString ? [NSURL URLWithString:downloadURLString] : nil;
      }
    }
    // Didn't find the "url" parameter
    return nil;
  } else {
    // Just replace the origami remote file url scheme (origami-file/origami-public) with https
    components.scheme = @"https";
    return [components URL];
  }
}

/*
 Once the download is complete this writes the file and on iOS it also makes sure the .origami file is turned into a .diamond file.

 The returned URL will also be in a temporary folder.
 */
+ (NSURL *_Nullable)prepareDownloadedFileForOpeningWithData:(NSData *)data
                                                newFileName:(NSString *)fileName
                                                      error:(NSError **)outError
{
  NSURL *temporaryDirectory = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
  NSURL *file = [temporaryDirectory URLByAppendingPathComponent:fileName];
  if (file == nil) {
    if (outError) {
      *outError =
        [NSError errorWithDomain:kDCompositionDownloadControllerErrorDomain
                            code:0
                        userInfo:@{
                          NSLocalizedFailureReasonErrorKey : NSLocalizedString(@"Unable to create temporary file", @"")
                        }];
    }
    return nil;
  }
  NSError *error;
  if (![data writeToURL:file options:NSDataWritingAtomic error:&error]) {
    if (outError) {
      *outError = error;
    }
    return nil;
  }

  return file;
}

/*
 Once the download is complete this writes the file and on iOS it also makes sure the .origami file is turned into a .diamond file.

 The returned URL will also be in a temporary folder.
 */
+ (NSURL *_Nullable)prepareDownloadedFileForOpening:(NSURL *)downloadedFile
                                        newFileName:(NSString *)fileName
                                              error:(NSError **)outError
{
  // We rename the file so that it has the correct file extension
  NSError *error;
  // We make a new unique folder to put it in, so there aren't name collisions if the same file is downloaded twice
  NSURL *temporaryDirectory =
    [[downloadedFile URLByDeletingLastPathComponent] URLByAppendingPathComponent:[NSUUID UUID].UUIDString];
  [[NSFileManager defaultManager] createDirectoryAtURL:temporaryDirectory
                           withIntermediateDirectories:YES
                                            attributes:nil
                                                 error:&error];

  NSURL *renamedFile = [temporaryDirectory URLByAppendingPathComponent:fileName];
  if (![[NSFileManager defaultManager] moveItemAtURL:downloadedFile toURL:renamedFile error:&error]) {
    if (outError) {
      *outError = error;
    }
    return nil;
  }

  return renamedFile;
}

+ (NSURL *_Nullable)convertToDiamond:(NSURL *)file error:(NSError **)outError
{
  NSError *error;
  NSURL *convertedFileLocation = [DDocument bundleDocumentFromOrigamiDocumentAtURL:file error:&error];
  if (![convertedFileLocation isEqual:file]) {
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
  }

  if (convertedFileLocation == nil) {
    if (outError) {
      *outError = error;
    }
    return nil;
  }

  return convertedFileLocation;
}

+ (NSURL *_Nullable)moveFileToDestinationFolder:(NSURL *)destinationFolder
                               fromTemporaryURL:(NSURL *)temporaryURL
                                          error:(NSError **)outError
{
  NSString *fileName = [temporaryURL lastPathComponent];

  NSURL *newFileLocation = [destinationFolder URLByAppendingPathComponent:fileName];
  NSError *movingError;
  BOOL success = false;
  int fileNumber = 1;
  NSString *oldFileName = [newFileLocation lastPathComponent];
  while (!success) { // keep trying if the error is that the file already exists
    success = [[NSFileManager defaultManager] moveItemAtURL:temporaryURL toURL:newFileLocation error:&movingError];
    if (success) {
      [NSFileManager.defaultManager removeItemAtURL:temporaryURL error:nil];
      break;
    } else if (movingError && movingError.code == NSFileWriteFileExistsError) {
      // if a file with the same name exists, append/increment number at the end
      NSString *newFileName = [[oldFileName stringByDeletingPathExtension]
        stringByAppendingString:[NSString stringWithFormat:@" %d", fileNumber++]];
      NSString *const pathExtension = oldFileName.pathExtension;
      if (pathExtension.length > 0) {
        newFileName = [newFileName stringByAppendingPathExtension:pathExtension] ?: newFileName;
      }
      newFileLocation = [destinationFolder URLByAppendingPathComponent:newFileName];
    } else { // failure
      if (movingError && outError) {
        *outError = movingError;
      }
      return nil;
    }
  }

  return newFileLocation;
}

- (void)continueOpenRemoteFileWithDownloadURL:(NSURL *)downloadURL
{
  NSURLComponents *const downloadURLComponents = [NSURLComponents componentsWithURL:downloadURL
                                                            resolvingAgainstBaseURL:false];
  if (![downloadURLComponents.path containsString:@"/pixelcloud/frame/"] &&
      ![downloadURLComponents.path containsString:@"/pixelcloudnew/asset/"]) {
    [self continueOpenRemoteFileViaNSURLSessionWithDownloadURL:downloadURL];
    return;
  }

  const id<DPixelcloudFileURLResolver> resolver = _pixelcloudFileURLResolver;
  if (!resolver) {
    _downloadCompletionHandlerOnMainQueue(
      nil,
      [NSError errorWithDomain:kDCompositionDownloadControllerErrorDomain
                          code:0
                      userInfo:@{
                        NSLocalizedFailureReasonErrorKey : NSLocalizedString(@"This link type is not supported", @"")
                      }]);
    return;
  }

  auto __weak weakSelf = self;
  [resolver resolveFileURLForURL:downloadURL
                      completion:^(NSURL *fileURL) {
                        [weakSelf continueOpenRemoteFileViaNSURLSessionWithDownloadURL:fileURL];
                      }];
}

- (void)continueOpenRemoteFileViaNSURLSessionWithDownloadURL:(NSURL *)downloadURL
{
  NSURLSession *urlSession =
    [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.defaultSessionConfiguration
                                  delegate:self
                             delegateQueue:nil];
  NSURLSessionDownloadTask *downloadTask = [urlSession downloadTaskWithURL:downloadURL];

  auto __weak weakSelf = self;

  dispatch_async(dispatch_get_main_queue(), ^{
    auto strongSelf = weakSelf;
    if (!strongSelf) {
      return;
    }
    [strongSelf->_alertsController
      showDownloadProgressAlertWithDownloadTaskCancellation:^{
        [downloadTask cancel];
      }
      completion:^(NSProgressIndicator *progressView, NSAlert *alertView

      ) {
        strongSelf->_progressIndicator = progressView;
        strongSelf->_progressAlert = alertView;

        [downloadTask resume];
      }];
  });
}

- (void)showFileAccessAlert
{
  [self->_alertsController
    showAlertWithTitle:NSLocalizedString(@"Unable to access file", nil)
               message:NSLocalizedString(
                         @"There was an error accessing the file. Please log in and then try to open the file again.",
                         nil)
            completion:nil];
}

- (void)showFileTypeAlert
{
  [self->_alertsController
    showAlertWithTitle:NSLocalizedString(@"Unable to open file", nil)
               message:NSLocalizedString(@"You can only open files with .origami or .diamond extensions.", nil)
            completion:nil];
}

// Note that we should call completion even if progressAlert wasn't currently showing
- (void)_callOnMainQueueAfterDismissingProgressAlert:(void (^)(void))completion
{
  dispatch_async(dispatch_get_main_queue(), ^{
    if (self->_progressAlert) {
      if (NSWindow *const window = self->_progressAlert.window) {
        [NSApp endSheet:window];
      }
      self->_progressAlert = nil;
      self->_progressIndicator = nil;
    }
    if (completion) {
      completion();
    }
  });
}

#pragma mark - NSURLSessionDownloadDelegate

- (void)URLSession:(NSURLSession *)session
               downloadTask:(NSURLSessionDownloadTask *)downloadTask
               didWriteData:(int64_t)bytesWritten
          totalBytesWritten:(int64_t)totalBytesWritten
  totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite
{
  dispatch_async(dispatch_get_main_queue(), ^{
    if (self->_progressIndicator) {
      self->_progressIndicator.doubleValue = (float)totalBytesWritten / (float)totalBytesExpectedToWrite;
    }
  });
}

- (void)URLSession:(nonnull NSURLSession *)session
               downloadTask:(nonnull NSURLSessionDownloadTask *)downloadTask
  didFinishDownloadingToURL:(nonnull NSURL *)location
{
  if (downloadTask.error || !downloadTask.response || !location) {
    [self _callOnMainQueueAfterDismissingProgressAlert:^{
      [self->_alertsController showAlertWithError:downloadTask.error completion:nil];
    }];
    return;
  }

  NSString *fileName = _finalFileName ?: [downloadTask.response suggestedFilename];

  // Often html files downloading are due to authentication issues, warn user of this
  if ([[fileName pathExtension] isEqualToString:@"html"]) {
    [self _callOnMainQueueAfterDismissingProgressAlert:^{
      [self showFileAccessAlert];
    }];
    return;
  }

  // don't attempt to save or open unsupported file types
  if (![[fileName pathExtension] isEqualToString:DDocumentOrigamiExtension] &&
      ![[fileName pathExtension] isEqualToString:DDocumentBundleExtension]) {
    [self _callOnMainQueueAfterDismissingProgressAlert:^{
      [self showFileTypeAlert];
    }];
    return;
  }

  // Download was successful
  NSError *moveError;
  NSURL *newFileLocation = [DCompositionDownloadController prepareDownloadedFileForOpening:location
                                                                               newFileName:fileName
                                                                                     error:&moveError];
  if (newFileLocation) {
    newFileLocation = [DCompositionDownloadController moveFileToDestinationFolder:_folderForComposition
                                                                 fromTemporaryURL:newFileLocation
                                                                            error:&moveError];
  }
  [self _callOnMainQueueAfterDismissingProgressAlert:^{
    if (newFileLocation) {
      self->_downloadCompletionHandlerOnMainQueue(newFileLocation, nil);
    } else if (moveError) {
      [self->_alertsController showAlertWithError:moveError
                                       completion:^{
                                         self->_downloadCompletionHandlerOnMainQueue(nil, moveError);
                                       }];
    }
  }];
}

@end

NS_ASSUME_NONNULL_END
