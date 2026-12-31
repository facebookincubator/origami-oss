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

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

/// The size in pixels of the image file, whatever its resolution says, or zero if it cannot be read.
D_EXTERN CGSize DECustomDeviceImagePixelSize(NSURL *_Nullable url);

/// The image file's resolution, or 72, at which NSImage.size is its size in pixels, if it doesn't say.
D_EXTERN CGFloat DECustomDeviceImageDPI(NSURL *_Nullable url);

/// Where the screen seems to be on a frame image.
typedef struct {
  /// In pixels from the top left.
  CGRect screenRect;
  /// In pixels, estimated from the opening's corners.
  CGFloat cornerRadius;
} DECustomDeviceScreenDetection;

/// Image processing produces immutable data so only the final change to the draft needs the main thread.
D_FINAL_CLASS
@interface DECustomDevicePreparedImage : NSObject

D_INIT_AND_NEW_UNAVAILABLE

+ (nullable instancetype)imageAtURL:(NSURL *)url detectScreen:(BOOL)detectScreen error:(NSError **)error;
@property (nonatomic, readonly) NSData *pngData;
@property (nonatomic, readonly) CGSize pixelSize;
/// The screen rectangle is CGRectNull if detection was skipped or found no opening.
@property (nonatomic, readonly) DECustomDeviceScreenDetection detection;

@end

/**
 Finds the opening for the screen on a frame image: the region around the image's center that is transparent, or,
 when the center is opaque, that has the center's color (a mockup with a black screen). Fails when that region
 reaches the image's edge, which means the center is outside the device, or when it is too small to be a screen.
 */
D_EXTERN BOOL DECustomDeviceDetectScreen(CGImageRef image, DECustomDeviceScreenDetection *result);

NS_ASSUME_NONNULL_END
