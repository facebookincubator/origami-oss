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

NS_ASSUME_NONNULL_BEGIN

@interface NSImage (Transformations)

/// Returns the rotated image, or the original if no rotation is needed or the source cannot be decoded for rotation.
- (NSImage *)rotateImageByDegrees:(double)degrees;

/// Scales the image proportionally, with size as the largest axis. Returns nil if the scaled TIFF cannot be decoded.
- (nullable NSImage *)scaleProportionally:(CGFloat)size;

/// Returns the scaled image, the original if size is zero or a TIFF could not be produced, or nil if decoding fails.
- (nullable NSImage *)scaleToSize:(CGSize)size;

@end

NS_ASSUME_NONNULL_END
