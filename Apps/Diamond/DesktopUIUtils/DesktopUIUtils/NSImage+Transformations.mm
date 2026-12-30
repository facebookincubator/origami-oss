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

#import "NSImage+Transformations.h"

NS_ASSUME_NONNULL_BEGIN

@implementation NSImage (Transformations)

- (NSImage *)rotateImageByDegrees:(double)degrees
{
  if (fmod(degrees, 360) == 0) {
    return self;
  }
  // Using CIImage to lazily apply the transformation until rendered for improved performance.
  NSData *data = self.TIFFRepresentation;
  if (!data) {
    return self;
  }
  CIImage *ciImage = [[CIImage alloc] initWithData:data];
  if (!ciImage) {
    return self;
  }
  CGFloat angle = degrees * M_PI / 180.0;
  CIImage *output = [ciImage imageByApplyingTransform:CGAffineTransformMakeRotation(angle)];
  NSImage *image =
    [[NSImage alloc] initWithSize:NSMakeSize(self.size.width * fabs(cos(angle)) + self.size.height * fabs(sin(angle)),
                                             self.size.width * fabs(sin(angle)) + self.size.height * fabs(cos(angle)))];
  [image addRepresentation:[NSCIImageRep imageRepWithCIImage:output]];
  return image;
}

- (nullable NSImage *)scaleProportionally:(CGFloat)size
{
  CGFloat newW;
  CGFloat newH;
  CGFloat scaleFactor;

  if (self.size.width > self.size.height) {
    scaleFactor = self.size.width / size;
    newW = size;
    newH = self.size.height / scaleFactor;
  } else {
    scaleFactor = self.size.height / size;
    newH = size;
    newW = self.size.width / scaleFactor;
  }

  return [self scaleToSize:CGSizeMake(newW, newH)];
}

- (nullable NSImage *)scaleToSize:(CGSize)size
{
  // Don't do anything if size is 0.
  if (CGSizeEqualToSize(CGSizeZero, size)) {
    return self;
  }

  NSImage *newImage = [[NSImage alloc] initWithSize:size];
  [newImage lockFocus];

  const NSRect rect = NSMakeRect(0., 0., size.width, size.height);
  const NSRect from = NSMakeRect(0., 0., self.size.width, self.size.height);
  [self drawInRect:rect fromRect:from operation:NSCompositingOperationCopy fraction:1.];

  [newImage unlockFocus];

  NSData *data = newImage.TIFFRepresentation;
  if (data) {
    return [[NSImage alloc] initWithData:data];
  }

  return self;
}

@end

NS_ASSUME_NONNULL_END
