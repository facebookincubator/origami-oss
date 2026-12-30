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

#import "DERecordController.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEAnalyticsWithPatchStatistics.h>
#import <EditorLib/DEDocumentEditorState.h>
#import <PixelcloudCore/DEPixelcloud.h>
#import <PixelcloudCore/DEPixelcloudProvider.h>
#import <PixelcloudCore/DEPixelcloudRecordingHost.h>
#import <PixelcloudCore/DEPixelcloudUploadResult.h>

#import "DERecordCountdownView.h"
#import "DERecordReviewView.h"
#import "DERecordSettingsView.h"
#import "DERecordSourceConfig.h"
#import "DERecordWindow.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * Recording goes through various states and can be sent back to previous states, so we have a
 * little state machine which knows what to do when entering and leaving states, so we just set
 * the state to what we want it to be and expect the controller to sort out getting us there.
 */
typedef NS_ENUM(NSInteger, DERecordControllerState) {
  DERecordControllerStateBegin = 0,
  DERecordControllerStateSettings,
  DERecordControllerStateCountdown,
  DERecordControllerStateRecording,
  DERecordControllerStateProcessing,
  DERecordControllerStateReviewing,
  DERecordControllerStateEnd,
};

NSString *DERecordControllerErrorDomain = @"com.fb.origami.recordcontroller";

// NOTE: We will only ever have one instance of DERecordController at a time, since we record in full screen.
// This tracks whether we are in record mode in a classs method so that we can check it in the app delegate.
static BOOL __recordingInstanceExists;

@interface DERecordController () <DERecordSettingsViewDelegate,
                                  DERecordCountdownViewDelegate,
                                  DERecordReviewViewDelegate,
                                  DEPixelcloudRecordingHost>

@property (nonatomic, readwrite, assign) DERecordControllerState state;
@property (nonatomic, readonly, strong) DERecordWindow *childWindow;

@end

@implementation DERecordController {
  DEDeviceInfo *_device;

  __weak NSWindow *_Nullable _parentWindow;
  DERecordWindow *_Nullable _childWindow;

  DERecordReviewView *_Nullable _recordReviewView;
  DERecordCountdownView *_Nullable _countdownView;
  NSURL *_Nullable _videoURL;

  DERecordControllerState _state;
  DERecordSourceConfig _sourceConfig;

  NSString *_documentIdentifier;
  DEDocumentEditorState *_documentEditorState;

  DEAnalyticsWithPatchStatistics *_analyticsLogger;
  DERecordSettingsView *_Nullable _settingsView;
  NSString *_Nullable _pixelcloudShortCode;
}

- (instancetype)initWithDevice:(DEDeviceInfo *)device
                  sourceConfig:(const DERecordSourceConfig &)sourceConfig
            documentIdentifier:(NSString *)documentIdentifier
           documentEditorState:(DEDocumentEditorState *)documentEditorState
           pixelcloudShortCode:(nullable NSString *)pixelcloudShortCode
               analyticsLogger:(DEAnalyticsWithPatchStatistics *)analyticsLogger
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _device = device;
  _sourceConfig = sourceConfig;
  _documentIdentifier = documentIdentifier;
  _documentEditorState = documentEditorState;
  _analyticsLogger = analyticsLogger;
  __recordingInstanceExists = YES;
  _pixelcloudShortCode = pixelcloudShortCode;
  return self;
}

- (void)dealloc
{
  __recordingInstanceExists = NO;

  // Make sure that the child window gets closed when this goes away.
  if (DERecordWindow *childWindow = _childWindow) {
    [_parentWindow removeChildWindow:childWindow];
  }
}

+ (BOOL)isInRecordMode
{
  return __recordingInstanceExists;
}

- (void)setState:(DERecordControllerState)state
{
  DEReportMustFixIfNotMainThread();

  if (_state == state) {
    return;
  }

  DERecordControllerState oldState = _state;
  _state = state;

  // Leaving state
  switch (oldState) {
    case DERecordControllerStateRecording: {
      auto __weak weakSelf = self;
      [self.delegate recordController:self
        shouldEndRecordingWithCompletion:^(NSError *_Nullable error, NSURL *_Nullable fileURL) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf didCompleteRecordingWithFileURL:fileURL error:error];
          });
        }];
      break;
    }

    case DERecordControllerStateReviewing:
      [self closeVideoReview];
      break;

    case DERecordControllerStateBegin:
    case DERecordControllerStateSettings:
    case DERecordControllerStateCountdown:
    case DERecordControllerStateProcessing:
    case DERecordControllerStateEnd:
    default:
      break;
  }

  // Entering state
  switch (_state) {
    case DERecordControllerStateSettings:
      [self showSettingsWindow];
      break;

    case DERecordControllerStateCountdown:
      [self showCountdownWindow];
      [self.delegate recordControllerShouldPrepareForRecording:self];
      break;

    case DERecordControllerStateRecording:
      [self closeChildWindow];
      [self.delegate recordControllerShouldBeginRecording:self];
      break;

    case DERecordControllerStateReviewing:
      [self showVideoReview];
      break;

    case DERecordControllerStateEnd:
      [self closeChildWindow];
      [self.delegate recordControllerShouldEndRecordingMode:self];
      break;

    case DERecordControllerStateBegin:
    case DERecordControllerStateProcessing:
    default:
      break;
  }
}

- (void)preloadFinished:(nullable NSError *)error
{
  if (error) {
    self.state = DERecordControllerStateEnd;
  }
  [_countdownView preloadFinished];
}

- (void)didEnterFullScreenWithWindow:(NSWindow *)window
{
  _parentWindow = window;

  self.state = DERecordControllerStateSettings;
}

- (void)didExitFullScreen
{
  self.state = DERecordControllerStateEnd;
}

- (void)stopOrCancelRequested
{
  // canceling is disabled while the video trimming controls are visible
  if (_recordReviewView.trimming) {
    return;
  }
  switch (_state) {
    case DERecordControllerStateSettings:
      self.state = DERecordControllerStateEnd;
      break;

    case DERecordControllerStateCountdown:
      self.state = DERecordControllerStateSettings;
      break;

    case DERecordControllerStateRecording:
      self.state = DERecordControllerStateProcessing;
      break;

    case DERecordControllerStateReviewing:
      self.state = DERecordControllerStateSettings;
      break;

    case DERecordControllerStateBegin:
    case DERecordControllerStateProcessing:
    case DERecordControllerStateEnd:
    default:
      break;
  }
}

- (void)showVideoReview
{
  NSURL *videoURL = _videoURL;
  if (!videoURL) {
    return;
  }

  DERecordReviewView *reviewView = [[DERecordReviewView alloc] initWithVideoURL:videoURL];
  _recordReviewView = reviewView;
  reviewView.delegate = self;

  [self.delegate recordController:self shouldBeginShowingReviewView:reviewView];
}

- (void)closeVideoReview
{
  DERecordReviewView *recordReviewView = _recordReviewView;
  _recordReviewView = nil;

  // Cleanup temporary video since we don't need it anymore.
  if (NSURL *videoURL = _videoURL) {
    [[NSFileManager defaultManager] removeItemAtURL:videoURL error:NULL];
    _videoURL = nil;
  }

  [self.delegate recordController:self shouldEndShowingReviewView:recordReviewView];
}

- (void)didCompleteRecordingWithFileURL:(nullable NSURL *)fileURL error:(nullable NSError *)error
{
  DEReportMustFixIfNotMainThread();

  NSString *source = DERecordSourceToAnalyticsString(_sourceConfig.source) ?: @"";
  NSDictionary *userInfo = @{
    @"source" : source,
  };

  if (fileURL) {
    _videoURL = fileURL;
    self.state = DERecordControllerStateReviewing;
    [_analyticsLogger trackRecordingRecordSuccededWithSource:source];
  } else {
    NSError *recordingError = error
      ?: [[NSError alloc]
           initWithDomain:@"com.facebook.diamond"
                     code:-1
                 userInfo:@{
                   NSLocalizedFailureReasonErrorKey : @"An unknown recording error occurred. Please try again."
                 }];
    [[NSAlert alertWithError:recordingError] runModal];
    self.state = DERecordControllerStateSettings;
    [self.delegate recordControllerDidFailRecording:self];
    [[DEFalcoAnalytics sharedAnalytics] logRecordingRecordFailed:source];
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.RecordingRecordFailed userInfo:userInfo];
  }
}

- (void)saveVideoLocallyAtURL:(NSURL *)videoURL useAsPreview:(BOOL)useAsPreview
{
  NSSavePanel *panel = [NSSavePanel savePanel];

  [panel setNameFieldStringValue:[self videoFileName]];
  [panel setAllowedFileTypes:@[ @"mov" ]];
  auto __weak weakSelf = self;

  [panel beginWithCompletionHandler:^(NSInteger result) {
    if (result != NSModalResponseOK) {
      [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.RecordingSaveToFileCancelled];
      [[DEFalcoAnalytics sharedAnalytics] logRecordingSaveToFileCancelled];
      return;
    }

    NSURL *destURL = panel.URL;
    NSString *destPath = destURL.path;
    if (!destURL || !destPath) {
      return;
    }

    NSError *error;
    NSFileManager *fileManager = [NSFileManager defaultManager];

    // User would be prompted to confirm if they chose a file that exists, so remove it.
    if ([fileManager fileExistsAtPath:destPath]) {
      [fileManager removeItemAtURL:destURL error:&error];
    }

    if (!error) {
      // Copy so that we keep the original in our temporary directory for further possible use.
      [[NSFileManager defaultManager] copyItemAtURL:videoURL toURL:destURL error:&error];

      // Create user notification
      NSUserNotification *notification = [NSUserNotification new];
      notification.title = @"Saved";
      notification.subtitle = destURL.lastPathComponent;

      NSString *informativeText = NSLocalizedString(
        @"Video has been saved to %1$@.", @"Informative text in notification for video saved to local folder.");
      NSString *folder = [[destURL URLByDeletingLastPathComponent] lastPathComponent];
      notification.informativeText = [NSString stringWithFormat:informativeText, folder];

      if (NSString *absoluteString = destURL.absoluteString) {
        notification.userInfo = @ {@"url" : absoluteString};
      }
      [[NSUserNotificationCenter defaultUserNotificationCenter] deliverNotification:notification];

      // Return to recording settings state
      dispatch_async(dispatch_get_main_queue(), ^{
        if (auto strongSelf = weakSelf) {
          strongSelf.state = DERecordControllerStateSettings;
        }
      });

      if (auto strongSelf = weakSelf) {
        if (useAsPreview) {
          [strongSelf.delegate recordController:strongSelf shouldUseVideoAsPreviewURL:videoURL];
        }
        [strongSelf->_analyticsLogger trackRecordingSaveToFileSucceeded];
      }
    }

    if (error) {
      [[NSAlert alertWithError:error] runModal];
      [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.RecordingSaveToFileFailed];
      [[DEFalcoAnalytics sharedAnalytics] logRecordingSaveToFileFailed];
    }
  }];
}

#pragma mark - DERecordReviewViewDelegate

- (void)recordReviewView:(DERecordReviewView *)view shouldSaveVideoURL:(NSURL *)videoURL useAsPreview:(BOOL)useAsPreview
{
  [self saveVideoLocallyAtURL:videoURL useAsPreview:useAsPreview];
}

- (void)recordReviewView:(DERecordReviewView *)view
  shouldPostToPixelcloudVideoURL:(NSURL *)videoURL
                    useAsPreview:(BOOL)useAsPreview
{
  [DEPixelcloud.provider uploadRecordingAtURL:videoURL useAsPreview:useAsPreview host:self];
}

- (void)recordReviewViewShouldCancel:(DERecordReviewView *)view
{
  self.state = DERecordControllerStateSettings;
}

#pragma mark - Settings

- (void)_showUploadWarning:(nullable DEPixelcloudUploadWarning *)warning
{
  _settingsView.uploadWarning = warning;
}

- (void)recordSettingsViewSizeUpdate:(DERecordSettingsView *)view
{
  DERecordWindow *w = self.childWindow;
  if (!w.isVisible || !_settingsView) {
    return;
  }

  _settingsView.frame = {CGPointZero, _settingsView.preferredContentSize};
  [w setContentSize:_settingsView.preferredContentSize];
  [w repositionInScreenRect:_parentWindow.screen.visibleFrame];
}

- (void)showSettingsWindow
{
  DERecordWindow *w = self.childWindow;

  w.canBecomeKeyWindow = YES;
  w.movableByWindowBackground = YES;

  _settingsView = [[DERecordSettingsView alloc] initWithDevice:_device sourceConfig:_sourceConfig];

  _settingsView.delegate = self;
  w.contentView = _settingsView;
  [w setContentSize:_settingsView.preferredContentSize];
  [w repositionInScreenRect:_parentWindow.screen.visibleFrame];

  [self _showUploadWarning:nil];
  auto __weak weakSelf = self;
  [DEPixelcloud.provider checkRecordingUploadWithCompletion:^(DEPixelcloudUploadWarning *_Nullable warning) {
    [weakSelf _showUploadWarning:warning];
  }];

  [w makeKeyAndOrderFront:nil];
}

- (void)recordSettingsView:(DERecordSettingsView *)view updatedSourceConfig:(const DERecordSourceConfig &)sourceConfig
{
  _sourceConfig = sourceConfig;
  [self.delegate recordController:self shouldUpdateSourceConfig:sourceConfig];
}

- (void)recordSettingsViewShouldCancel:(DERecordSettingsView *)view
{
  [self stopOrCancelRequested];
}

- (void)recordSettingsViewShouldRecord:(DERecordSettingsView *)view
{
  self.state = DERecordControllerStateCountdown;
}

#pragma mark - Countdown

- (void)showCountdownWindow
{
  DERecordWindow *w = self.childWindow;
  w.canBecomeKeyWindow = NO;
  w.movableByWindowBackground = NO;

  NSRect contentRect = NSMakeRect(0, 0, 324, 280);
  _countdownView = [[DERecordCountdownView alloc] initWithFrame:contentRect];
  _countdownView.delegate = self;
  w.contentView = _countdownView;

  // Shift up from record settings window
  NSRect frame = [w convertRectToScreen:w.contentView.frame];
  frame.size = contentRect.size;
  // Make sure we don't shift up off the screen
  const CGFloat paddingFromTopOfScreen = 8;
  if (frame.origin.y + frame.size.height > w.parentWindow.frame.size.height - paddingFromTopOfScreen) {
    frame.origin.y = w.parentWindow.frame.size.height - frame.size.height - paddingFromTopOfScreen;
  }
  [w setFrame:frame display:YES animate:YES];

  [w makeKeyWindow];
}

- (void)recordCountdownViewDidEnd:(DERecordCountdownView *)countdownView
{
  self.state = DERecordControllerStateRecording;
}

#pragma mark - Child Window

- (DERecordWindow *)childWindow
{
  DERecordWindow *window = _childWindow;
  if (!window) {
    window = [[DERecordWindow alloc] initWithContentRect:NSZeroRect
                                               styleMask:NSWindowStyleMaskBorderless
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
    _childWindow = window;
    [_parentWindow addChildWindow:window ordered:NSWindowAbove];
  }

  return window;
}

- (void)closeChildWindow
{
  if (DERecordWindow *window = _childWindow) {
    [window orderOut:self];
    [_parentWindow removeChildWindow:window];
    _childWindow = nil;
  }
}

#pragma mark - DEPixelcloudRecordingHost

- (nullable NSWindow *)parentWindow
{
  return _recordReviewView.window;
}

- (NSString *)documentIdentifier
{
  return _documentIdentifier;
}

- (nullable NSString *)shortCode
{
  return _pixelcloudShortCode;
}

- (NSArray<NSString *> *)tagsForSharing
{
  return [self.delegate recordControllerTagsForSharing:self] ?: @[];
}

- (NSString *)videoFileName
{
  return [self.delegate recordControllerDefaultNameForVideoFile:self] ?: @"Recording.mov";
}

- (void)useVideoAsPreviewAtURL:(NSURL *)videoURL
{
  [self.delegate recordController:self shouldUseVideoAsPreviewURL:videoURL];
}

- (void)zipDocumentWithCompletion:(void (^)(NSURL *_Nullable zipURL))completion
{
  id<DERecordControllerDelegate> delegate = self.delegate;
  if (!delegate) {
    completion(nil);
    return;
  }

  [delegate recordController:self
     zipDocumentWithCallback:^(NSURL *_Nullable zipURL, NSError *_Nullable zipError) {
       completion(zipError == nil ? zipURL : nil);
     }];
}

- (void)recordingUploadDidSucceedWithResult:(DEPixelcloudUploadResult *)result
{
  // Return to recording settings state
  self.state = DERecordControllerStateSettings;
  if (result.revisedPost) {
    [_analyticsLogger trackPixelcloudRevisePostSucceeded:result.uploadType
                                                 postURL:result.postURL
                                       numberOfArtboards:nil
                                              totalBytes:result.totalBytes
                                               totalTime:result.totalTime];
  } else {
    [_analyticsLogger trackPixelcloudNewPostSucceeded:result.uploadType
                                              postURL:result.postURL
                                     numberOfArboards:nil
                                           totalBytes:result.totalBytes
                                            totalTime:result.totalTime];
  }
}

#pragma mark - DEPixelcloudUploadDocumentProperties

- (NSArray<NSNumber *> *)selectedArtboardIdentifiers
{
  return _documentEditorState.selectedArtboardsForPXUpload;
}

- (void)setSelectedArtboardIdentifiers:(NSArray<NSNumber *> *)selectedArtboardIdentifiers
{
  _documentEditorState.selectedArtboardsForPXUpload = selectedArtboardIdentifiers;
  [_documentEditorState persist];
}

- (nullable NSString *)selectedTitle
{
  return _documentEditorState.uploadTitle;
}

- (void)setTitle:(nullable NSString *)title
{
  _documentEditorState.uploadTitle = title;
  [_documentEditorState persist];
}

- (nullable NSString *)defaultTitle
{
  return _documentEditorState.pixelcloudDefaultTitle;
}

- (nullable NSString *)selectedDescription
{
  return _documentEditorState.uploadDescription;
}

- (void)setDescription:(nullable NSString *)description
{
  _documentEditorState.uploadDescription = description;
  [_documentEditorState persist];
}

- (nullable NSArray<DEPixelcloudProject *> *)selectedProjects
{
  return _documentEditorState.uploadProjects;
}

- (void)setProjects:(NSArray<DEPixelcloudProject *> *)projects
{
  _documentEditorState.uploadProjects = projects;
  [_documentEditorState persist];
}

- (nullable NSString *)pixelcloudVersionNotes
{
  return _documentEditorState.pixelcloudVersionNotes;
}

- (void)setPixelcloudVersionNotes:(nullable NSString *)pixelcloudVersionNotes
{
  _documentEditorState.pixelcloudVersionNotes = pixelcloudVersionNotes;
  [_documentEditorState persist];
}

#pragma mark - Helpers

+ (NSURL *)temporaryVideoURL
{
  NSString *fileName = [NSString stringWithFormat:@"%@.mov", [[NSProcessInfo processInfo] globallyUniqueString]];
  return [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:fileName]];
}

+ (BOOL)canAccessScreenRecording
{
  if (!CGPreflightScreenCaptureAccess()) {
    return CGRequestScreenCaptureAccess();
  }
  return YES;
}

@end

NS_ASSUME_NONNULL_END
