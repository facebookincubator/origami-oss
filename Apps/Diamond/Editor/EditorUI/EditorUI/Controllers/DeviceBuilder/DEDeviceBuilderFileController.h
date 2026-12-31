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

#pragma once

#import <AppKit/AppKit.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@class DECustomDeviceDraft;
@class DEDeviceBuilderFramePlacement;

typedef void (^DEBuilderDraftCompletion)(DECustomDeviceDraft *_Nullable draft, NSError *_Nullable error);
typedef void (^DEBuilderFrameCompletion)(DEDeviceBuilderFramePlacement *_Nullable placement, NSError *_Nullable error);

/// Presents file panels and prepares drafts and images in the background. Completions run on the main queue.
D_FINAL_CLASS
@interface DEDeviceBuilderFileController : NSObject

- (void)openDeviceInWindow:(NSWindow *)window completion:(DEBuilderDraftCompletion)completion;
- (void)loadBundleAtURL:(NSURL *)url asCopy:(BOOL)asCopy completion:(DEBuilderDraftCompletion)completion;
- (void)exportDraft:(DECustomDeviceDraft *)draft inWindow:(NSWindow *)window onError:(void (^)(NSError *))onError;
- (void)chooseImageInWindow:(NSWindow *)window overlay:(BOOL)overlay completion:(void (^)(NSURL *))completion;
- (void)importImageAtURL:(NSURL *)url
                   draft:(DECustomDeviceDraft *)draft
               colorName:(nullable NSString *)colorName
                 overlay:(BOOL)overlay
              completion:(DEBuilderFrameCompletion)completion;
- (void)detectOpeningAtURL:(NSURL *)url completion:(DEBuilderFrameCompletion)completion;

@end

NS_ASSUME_NONNULL_END
