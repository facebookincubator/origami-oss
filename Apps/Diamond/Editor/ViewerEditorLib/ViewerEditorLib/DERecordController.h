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
#import <Utils/DDefines.h>

#import "DERecordSourceConfig.h"

@class DEAnalyticsWithPatchStatistics;
@class DEDeviceInfo;
@class DEDocumentEditorState;
@class DERecordReviewView;
@protocol DERecordControllerDelegate;

NS_ASSUME_NONNULL_BEGIN

@interface DERecordController : NSObject

D_INIT_AND_NEW_UNAVAILABLE

@property (nullable, nonatomic, readwrite, weak) id<DERecordControllerDelegate> delegate;

- (instancetype)initWithDevice:(DEDeviceInfo *)device
                  sourceConfig:(const DERecordSourceConfig &)config
            documentIdentifier:(NSString *)documentIdentifier
           documentEditorState:(DEDocumentEditorState *)documentEditorState
           pixelcloudShortCode:(nullable NSString *)pixelcloudShortCode
               analyticsLogger:(DEAnalyticsWithPatchStatistics *)analyticsLogger NS_DESIGNATED_INITIALIZER;

- (void)stopOrCancelRequested;
- (void)didEnterFullScreenWithWindow:(NSWindow *)window;
- (void)didExitFullScreen;
- (void)preloadFinished:(nullable NSError *)error;

+ (NSURL *)temporaryVideoURL;

+ (BOOL)isInRecordMode;

/// Checks whether the user can access screen recording. Will prompt if not.
+ (BOOL)canAccessScreenRecording;

@end

@protocol DERecordControllerDelegate <NSObject>

- (NSArray<NSString *> *)recordControllerTagsForSharing:(DERecordController *)recordController;

- (void)recordController:(DERecordController *)recordController
  shouldBeginShowingReviewView:(DERecordReviewView *)recordReviewView;
- (void)recordController:(DERecordController *)recordController
  shouldEndShowingReviewView:(nullable DERecordReviewView *)recordReviewView;

- (void)recordController:(DERecordController *)recordController
  shouldUpdateSourceConfig:(const DERecordSourceConfig &)sourceConfig;
- (void)recordControllerShouldPrepareForRecording:(DERecordController *)recordController;
- (void)recordControllerShouldBeginRecording:(DERecordController *)recordController;
/// A file URL may be present even if capture reports an error.
- (void)recordController:(DERecordController *)recordController
  shouldEndRecordingWithCompletion:(void (^)(NSError *_Nullable error, NSURL *_Nullable fileURL))completion;
- (void)recordControllerDidFailRecording:(DERecordController *)recordController;
- (void)recordController:(DERecordController *)recordController shouldUseVideoAsPreviewURL:(NSURL *)videoURL;

- (void)recordControllerShouldEndRecordingMode:(DERecordController *)recordController;

/// Called to get a zipped copy of the current document. On failure, the callback gets a nil URL and an error.
- (void)recordController:(DERecordController *)recordController
  zipDocumentWithCallback:(void (^)(NSURL *_Nullable zipURL, NSError *_Nullable zipError))callback;

- (NSString *)recordControllerDefaultNameForVideoFile:(DERecordController *)recordController;

@end

NS_ASSUME_NONNULL_END
