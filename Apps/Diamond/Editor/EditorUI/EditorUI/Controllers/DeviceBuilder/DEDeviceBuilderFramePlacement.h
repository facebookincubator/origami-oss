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
@class DECustomDeviceFrameVariant;

/// A proposed frame change. Image work runs on a snapshot, then the user can choose how to fit
/// the opening before the image and placement are applied as one undoable edit.
D_FINAL_CLASS
@interface DEDeviceBuilderFramePlacement : NSObject

D_INIT_AND_NEW_UNAVAILABLE

+ (nullable instancetype)importURL:(NSURL *)url
                             draft:(DECustomDeviceDraft *)draft
                         colorName:(nullable NSString *)colorName
                           overlay:(BOOL)overlay
                             error:(NSError **)error;
+ (nullable instancetype)detectOpeningAtURL:(NSURL *)url;

@property (nullable, nonatomic, readonly) NSString *colorName;
@property (nonatomic, readonly) BOOL firstFrame;
@property (nonatomic, readonly) BOOL foundOpening;

- (void)chooseFitForSize:(CGSize)screenSize inWindow:(NSWindow *)window completion:(void (^)(BOOL fill))completion;
- (void)applyToDraft:(DECustomDeviceDraft *)draft fillOpening:(BOOL)fill;

@end

NS_ASSUME_NONNULL_END
