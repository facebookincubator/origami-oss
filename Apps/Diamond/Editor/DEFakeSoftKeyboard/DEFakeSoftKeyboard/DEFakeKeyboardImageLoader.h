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

#import <Foundation/Foundation.h>

#import <AppKit/AppKit.h>
#import <DEFakeSoftKeyboard/DESoftKeyboardProps.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

/// This object handles the logic of searching for the images with the correct notation for the Fake Keyboard
/// also handles its caching internally.
D_FINAL_CLASS
@interface DEFakeKeyboardImageLoader : NSObject
D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithSoftKeyboardProps:(DESoftKeyboardProps *)props NS_DESIGNATED_INITIALIZER;

@property (nullable, nonatomic, readonly) NSImage *baseImage;
@property (nullable, nonatomic, readonly) NSImage *variantImage;
@property (nullable, nonatomic, readonly) NSImage *spellBoxImage;
@property (nullable, nonatomic, readonly) NSImage *emojiBarImage;

@end

NS_ASSUME_NONNULL_END
