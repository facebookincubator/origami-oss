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

#import "DECustomDeviceImageAnalysis.h"

#import <ImageIO/ImageIO.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <vector>

NS_ASSUME_NONNULL_BEGIN

static NSString *const kDECustomDeviceImageErrorDomain = @"DECustomDeviceImage";

static NSDictionary *_Nullable DEImageProperties(NSURL *url)
{
  CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
  if (!source) {
    return nil;
  }
  NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
  CFRelease(source);
  return properties;
}

CGSize DECustomDeviceImagePixelSize(NSURL *_Nullable url)
{
  if (!url) {
    return CGSizeZero;
  }
  NSDictionary *properties = DEImageProperties(url);
  NSNumber *width = properties[(__bridge NSString *)kCGImagePropertyPixelWidth];
  NSNumber *height = properties[(__bridge NSString *)kCGImagePropertyPixelHeight];
  if (![width isKindOfClass:[NSNumber class]] || ![height isKindOfClass:[NSNumber class]]) {
    return CGSizeZero;
  }
  return CGSizeMake(width.doubleValue, height.doubleValue);
}

static CGFloat DEResolution(NSDictionary *_Nullable properties)
{
  for (NSString *key in
       @[ (__bridge NSString *)kCGImagePropertyDPIWidth, (__bridge NSString *)kCGImagePropertyDPIHeight ]) {
    NSNumber *dpi = properties[key];
    if ([dpi isKindOfClass:[NSNumber class]] && dpi.doubleValue > 0 && std::fabs(dpi.doubleValue - 72.0) > 0.5) {
      return dpi.doubleValue;
    }
  }
  return 72;
}

CGFloat DECustomDeviceImageDPI(NSURL *_Nullable url)
{
  return url ? DEResolution(DEImageProperties(url)) : 72;
}

static NSError *DEImageError(NSURL *url, NSString *reason)
{
  NSString *const description =
    [NSString stringWithFormat:NSLocalizedString(@"“%@” could not be used as a device image.",
                                                 @"Error when importing an image into the device builder fails"),
                               url.lastPathComponent ?: @""];
  return [NSError errorWithDomain:kDECustomDeviceImageErrorDomain
                             code:1
                         userInfo:@ {
                           NSLocalizedDescriptionKey : description,
                           NSLocalizedRecoverySuggestionErrorKey : reason,
                         }];
}

static NSData *_Nullable DEEncodePNG(CGImageRef image)
{
  NSMutableData *data = [NSMutableData data];
  CGImageDestinationRef destination =
    CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, CFSTR("public.png"), 1, NULL);
  if (!destination) {
    return nil;
  }
  NSDictionary *properties = @{
    (__bridge NSString *)kCGImagePropertyDPIWidth : @72,
    (__bridge NSString *)kCGImagePropertyDPIHeight : @72,
  };
  CGImageDestinationAddImage(destination, image, (__bridge CFDictionaryRef)properties);
  const bool finalized = CGImageDestinationFinalize(destination);
  CFRelease(destination);
  return finalized ? data : nil;
}

@implementation DECustomDevicePreparedImage

- (instancetype)initWithPNGData:(NSData *)data
                      pixelSize:(CGSize)pixelSize
                      detection:(DECustomDeviceScreenDetection)detection
{
  self = [super init];
  if (self) {
    _pngData = data;
    _pixelSize = pixelSize;
    _detection = detection;
  }
  return self;
}

+ (nullable instancetype)imageAtURL:(NSURL *)url detectScreen:(BOOL)detectScreen error:(NSError **)error
{
  NSData *input = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:error];
  if (!input) {
    return nil;
  }
  CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)input, NULL);
  CGImageRef image = nullptr;
  BOOL reusePNG = NO;
  if (source) {
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    NSNumber *orientation = properties[(__bridge NSString *)kCGImagePropertyOrientation];
    // Conversion and detection share one decoded image. Never read back the newly written PNG.
    NSMutableDictionary *options = [@{(__bridge NSString *)kCGImageSourceShouldCache : @(detectScreen)} mutableCopy];
    if (orientation && orientation.intValue != 1) {
      // Only a thumbnail, here as large as the image, comes turned the way a photo was taken.
      options[(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways] = @YES;
      options[(__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform] = @YES;
      options[(__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize] =
        @(std::max([properties[(__bridge NSString *)kCGImagePropertyPixelWidth] doubleValue],
                   [properties[(__bridge NSString *)kCGImagePropertyPixelHeight] doubleValue]));
      image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    } else {
      CFStringRef type = CGImageSourceGetType(source);
      reusePNG = type && CFEqual(type, CFSTR("public.png")) && CGImageSourceGetCount(source) == 1 && properties &&
        DEResolution(properties) == 72;
      image = CGImageSourceCreateImageAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    }
    CFRelease(source);
  }
  if (!image) {
    if (error) {
      *error = DEImageError(url, NSLocalizedString(@"Use a PNG, JPEG, HEIC or TIFF image.", nil));
    }
    return nil;
  }

  const CGSize size = CGSizeMake(CGImageGetWidth(image), CGImageGetHeight(image));
  NSData *png = reusePNG ? input : DEEncodePNG(image);
  DECustomDeviceScreenDetection detection = {CGRectNull, 0};
  if (png && detectScreen) {
    DECustomDeviceDetectScreen(image, &detection);
  }
  CGImageRelease(image);
  if (!png) {
    if (error) {
      *error = DEImageError(url, NSLocalizedString(@"The image could not be converted to PNG.", nil));
    }
    return nil;
  }
  return [[self alloc] initWithPNGData:png pixelSize:size detection:detection];
}

@end

BOOL DECustomDeviceDetectScreen(CGImageRef image, DECustomDeviceScreenDetection *result)
{
  const size_t sourceWidth = CGImageGetWidth(image);
  const size_t sourceHeight = CGImageGetHeight(image);
  if (sourceWidth < 8 || sourceHeight < 8) {
    return NO;
  }

  // Large monitor images are scanned at a reduced size; a pixel or two of error there is invisible.
  const double scale = std::min(1.0, 4096.0 / (double)std::max(sourceWidth, sourceHeight));
  const size_t width = std::max<size_t>(8, (size_t)std::llround(sourceWidth * scale));
  const size_t height = std::max<size_t>(8, (size_t)std::llround(sourceHeight * scale));

  std::vector<uint8_t> pixels(width * height * 4, 0);
  CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(pixels.data(),
                                               width,
                                               height,
                                               8,
                                               width * 4,
                                               colorSpace,
                                               (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(colorSpace);
  if (!context) {
    return NO;
  }
  CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
  // The first row of a bitmap context's memory is the top of the image.
  CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
  CGContextRelease(context);

  const size_t center = (height / 2) * width + width / 2;
  const uint8_t *const centerPixel = &pixels[center * 4];
  const bool transparentCenter = centerPixel[3] < 128;
  const int red = centerPixel[0], green = centerPixel[1], blue = centerPixel[2];

  auto inOpening = [&](size_t index) -> bool {
    const uint8_t *const p = &pixels[index * 4];
    if (transparentCenter) {
      return p[3] < 128;
    }
    if (p[3] < 128) {
      return false;
    }
    return std::abs(p[0] - red) + std::abs(p[1] - green) + std::abs(p[2] - blue) <= 48;
  };

  // Four-connected flood fill. Each pending seed represents a horizontal run, so a wide
  // rectangular opening needs only a few seeds instead of a stack of millions of pixels.
  std::vector<uint8_t> mask(width * height, 0);
  std::vector<size_t> seeds = {center};
  size_t minX = width / 2, maxX = width / 2, minY = height / 2, maxY = height / 2;
  size_t count = 0;
  while (!seeds.empty()) {
    const size_t seed = seeds.back();
    seeds.pop_back();
    if (mask[seed]) {
      continue;
    }
    const size_t y = seed / width;
    const size_t row = y * width;
    if (y == 0 || y == height - 1) {
      return NO;
    }

    size_t left = seed, right = seed;
    while (left > row && inOpening(left - 1)) {
      --left;
    }
    while (right < row + width - 1 && inOpening(right + 1)) {
      ++right;
    }
    if (left == row || right == row + width - 1) {
      // The opening reaches an edge, so it isn't enclosed by the frame.
      return NO;
    }
    std::fill(mask.begin() + left, mask.begin() + right + 1, 1);
    count += right - left + 1;
    minX = std::min(minX, left - row);
    maxX = std::max(maxX, right - row);
    minY = std::min(minY, y);
    maxY = std::max(maxY, y);

    // A notch or cutout can split the adjacent row into several runs.
    for (size_t start : {left - width, left + width}) {
      bool inside = false;
      for (size_t i = start; i <= start + (right - left); ++i) {
        const bool open = !mask[i] && inOpening(i);
        if (open && !inside) {
          seeds.push_back(i);
        }
        inside = open;
      }
    }
  }

  const size_t openingWidth = maxX - minX + 1;
  const size_t openingHeight = maxY - minY + 1;
  if (count < (width * height) / 50 || openingWidth < 16 || openingHeight < 16) {
    return NO;
  }

  // A rounded corner of radius r crosses the corner's diagonal r * (1 - 1/sqrt(2)) in from the corner. Walk each
  // diagonal to the opening and take the median, which ignores one odd corner such as a camera cutout.
  const long limit = (long)std::min(openingWidth, openingHeight) / 2;
  auto diagonalGap = [&](long x0, long y0, long dx, long dy) -> double {
    for (long t = 0; t < limit; t++) {
      if (mask[(size_t)(y0 + dy * t) * width + (size_t)(x0 + dx * t)]) {
        return (double)t;
      }
    }
    return (double)limit;
  };
  double gaps[] = {
    diagonalGap((long)minX, (long)minY, 1, 1),
    diagonalGap((long)maxX, (long)minY, -1, 1),
    diagonalGap((long)minX, (long)maxY, 1, -1),
    diagonalGap((long)maxX, (long)maxY, -1, -1),
  };
  std::sort(std::begin(gaps), std::end(gaps));
  const double gap = (gaps[1] + gaps[2]) / 2;
  const double radius = std::min(gap / (1.0 - M_SQRT1_2), (double)limit);

  result->screenRect = CGRectMake(minX / scale, minY / scale, openingWidth / scale, openingHeight / scale);
  result->cornerRadius = radius / scale;
  return YES;
}

NS_ASSUME_NONNULL_END
