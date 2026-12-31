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

#import "DEDeviceBuilderFramePlacement.h"

#import <Utils/NSString+DUniqueString.h>

#import <DEDevice/DEDeviceInfo.h>

#import "DECustomDeviceDraft.h"
#import "DECustomDeviceImageAnalysis.h"

#include <algorithm>
#include <cmath>

NS_ASSUME_NONNULL_BEGIN

/// A name for a color from its image's file name: "iPhone-Deep-Blue@3x.png" is "iPhone Deep Blue".
static NSString *DEColorNameForFileURL(NSURL *url)
{
  NSString *base = url.URLByDeletingPathExtension.lastPathComponent;
  base = [base stringByReplacingOccurrencesOfString:@"@2x" withString:@""];
  base = [base stringByReplacingOccurrencesOfString:@"@3x" withString:@""];
  NSArray<NSString *> *words =
    [base componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-_ ."]];
  words = [words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
  return words.count ? [words componentsJoinedByString:@" "]
                     : NSLocalizedString(@"Color", @"Default name of a color frame");
}

@implementation DEDeviceBuilderFramePlacement {
  NSString *_Nullable _fileName;
  BOOL _overlay;
  CGFloat _cornerRadiusAtImport;
  DECustomDeviceScreenDetection _detection;
}

- (instancetype)initWithDetection:(DECustomDeviceScreenDetection)detection
{
  self = [super init];
  if (self) {
    _detection = detection;
  }
  return self;
}

+ (nullable instancetype)importURL:(NSURL *)url
                             draft:(DECustomDeviceDraft *)draft
                         colorName:(nullable NSString *)colorName
                           overlay:(BOOL)overlay
                             error:(NSError **)error
{
  const BOOL firstFrame = !overlay && !draft.hasFrameImage;
  DECustomDevicePreparedImage *image = [DECustomDevicePreparedImage imageAtURL:url detectScreen:firstFrame error:error];
  if (!image) {
    return nil;
  }
  NSString *name = colorName
    ?: [NSString uniqueNameForPrefix:DEColorNameForFileURL(url) currentNames:[draft.variants valueForKey:@"name"]];
  NSString *fileName = [draft writePreparedImage:image suggestedName:name error:error];
  if (!fileName) {
    return nil;
  }
  DEDeviceBuilderFramePlacement *result = [[self alloc] initWithDetection:image.detection];
  result->_fileName = fileName;
  result->_colorName = [name copy];
  result->_overlay = overlay;
  result->_firstFrame = firstFrame;
  result->_cornerRadiusAtImport = draft.cornerRadius;
  return result;
}

+ (nullable instancetype)detectOpeningAtURL:(NSURL *)url
{
  DECustomDevicePreparedImage *image = [DECustomDevicePreparedImage imageAtURL:url detectScreen:YES error:nil];
  return image && !CGRectIsNull(image.detection.screenRect) ? [[self alloc] initWithDetection:image.detection] : nil;
}

- (BOOL)foundOpening
{
  return !CGRectIsNull(_detection.screenRect);
}

- (void)_installImageInDraft:(DECustomDeviceDraft *)draft
{
  NSMutableArray<DECustomDeviceFrameVariant *> *variants = [draft.variants mutableCopy];
  const NSUInteger index = [[variants valueForKey:@"name"] indexOfObject:_colorName];
  DECustomDeviceFrameVariant *old = index == NSNotFound ? nil : variants[index];
  // An overlay that was the frame image follows it.
  const BOOL shared = [old.overlayFileName isEqualToString:old.imageFileName ?: @""];
  variants[old ? index : variants.count] =
    [[DECustomDeviceFrameVariant alloc] initWithName:_colorName
                                       imageFileName:_overlay ? old.imageFileName : _fileName
                                     overlayFileName:_overlay || shared ? _fileName : old.overlayFileName];
  draft.variants = variants;
}

- (void)applyToDraft:(DECustomDeviceDraft *)draft fillOpening:(BOOL)fill
{
  if (_fileName) {
    [self _installImageInDraft:draft];
  }
  if (!self.foundOpening) {
    if (_firstFrame) {
      [draft centerScreenInFrame];
    }
    return;
  }

  const CGRect found = _detection.screenRect;
  if (fill) {
    const CGFloat height = std::round(draft.screenSize.width * found.size.height / found.size.width);
    draft.screenSize = CGSizeMake(draft.screenSize.width, height);
  }
  const CGFloat aspect = draft.screenSize.height / std::max(draft.screenSize.width, (CGFloat)1);
  const CGFloat width = aspect > 0 ? std::min(found.size.width, found.size.height / aspect) : found.size.width;
  draft.screenCenterInImage = CGPointMake(CGRectGetMidX(found), CGRectGetMidY(found));
  draft.screenWidthInImage = width;
  // A first frame still needs placing if the user edited the radius while the image loaded.
  if ((!_firstFrame || draft.cornerRadius == _cornerRadiusAtImport) && draft.pixelsPerPoint > 0) {
    draft.cornerRadius = std::round(_detection.cornerRadius / draft.pixelsPerPoint * 2) / 2;
  }
}

- (void)chooseFitForSize:(CGSize)screenSize inWindow:(NSWindow *)window completion:(void (^)(BOOL fill))completion
{
  const CGRect found = _detection.screenRect;
  if (!self.foundOpening || screenSize.width <= 0 || screenSize.height <= 0) {
    completion(NO);
    return;
  }
  const CGFloat foundAspect = found.size.height / found.size.width;
  const CGFloat screenAspect = screenSize.height / screenSize.width;
  if (std::fabs(foundAspect / screenAspect - 1) < 0.01) {
    completion(NO);
    return;
  }

  NSAlert *alert = [NSAlert new];
  alert.messageText = NSLocalizedString(@"The opening is a different shape from the screen.", nil);
  alert.informativeText = [NSString
    stringWithFormat:NSLocalizedString(@"The frame’s opening is %@ × %@ pixels, but the screen is %@ × %@ points. "
                                       @"Keep the screen’s size and fit it in the opening, or make the screen %@ × %@ "
                                       @"points to fill the opening?",
                                       nil),
                     [DEDeviceInfo stringForScale:std::round(found.size.width)],
                     [DEDeviceInfo stringForScale:std::round(found.size.height)],
                     [DEDeviceInfo stringForScale:screenSize.width],
                     [DEDeviceInfo stringForScale:screenSize.height],
                     [DEDeviceInfo stringForScale:screenSize.width],
                     [DEDeviceInfo stringForScale:std::round(screenSize.width * foundAspect)]];
  [alert addButtonWithTitle:NSLocalizedString(@"Keep Screen Size", nil)];
  [alert addButtonWithTitle:NSLocalizedString(@"Fill the Opening", nil)];
  [alert beginSheetModalForWindow:window
                completionHandler:^(NSModalResponse response) {
                  completion(response == NSAlertSecondButtonReturn);
                }];
}

@end

NS_ASSUME_NONNULL_END
