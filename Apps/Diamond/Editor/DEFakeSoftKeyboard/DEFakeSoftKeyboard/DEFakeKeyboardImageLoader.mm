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

#import "DEFakeKeyboardImageLoader.h"

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DEFakeKeyboardImageLoader {
  DESoftKeyboardProps *_props;
}

+ (NSCache<NSString *, NSImage *> *)_fakeKeyboardImageCache
{
  static NSCache<NSString *, NSImage *> *fakeKeyboardImageCache;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    fakeKeyboardImageCache = [NSCache new];
  });
  return fakeKeyboardImageCache;
}

+ (nullable NSBundle *)_fakeKeyboardBundle
{
  static NSBundle *fakeKeyboardBundle;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSString *const bundlePath = [[NSBundle bundleForClass:self.class] pathForResource:@"FakeKeyboardAssets"
                                                                                ofType:nil
                                                                           inDirectory:nil];
    if (bundlePath != nil) {
      fakeKeyboardBundle = [NSBundle bundleWithPath:bundlePath];
    }
  });
  return fakeKeyboardBundle;
}

- (instancetype)initWithSoftKeyboardProps:(DESoftKeyboardProps *)props
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _props = [props copy];

  return self;
}

- (NSString *)_baseImageNameWithTheme:(NSString *)theme
{
  NSString *type = _props.type;
  // Phone keyboard doesn't exist on iPad, so we must use the numbers and punctuation one
  if (_props.deviceType == DESoftKeyboardDeviceTypeIPad && [type isEqualToString:@"phone"]) {
    type = @"number";
  }
  return [NSString stringWithFormat:@"%@_%@_base-%@-%@", _props.key, type, theme, _props.orientation];
}

- (NSString *)_variantImageNameWithTheme:(NSString *)theme
{
  return
    [NSString stringWithFormat:@"%@_%@_%@-%@-%@", _props.key, _props.type, _props.subtype, theme, _props.orientation];
}

- (NSString *)_fallbackVariantImageNameWithTheme:(NSString *)theme
{
  return [NSString stringWithFormat:@"%@_%@_default-%@-%@", _props.key, _props.type, theme, _props.orientation];
}

- (NSString *)_spellboxImageName
{
  // We use the same image for everything, this one is just basically a color, so stretching it doesn't matter.
  return [NSString stringWithFormat:@"iphone12_phone_ascii_and_number-%@-portrait", _props.theme];
}

- (NSString *)_emojiBarImageName
{
  return [NSString stringWithFormat:@"%@_emojiFull-%@-%@", _props.key, _props.theme, _props.orientation];
}

- (nullable NSImage *)_uncachedImageWithName:(NSString *)imageName
{
  return [[self.class _fakeKeyboardBundle] imageForResource:imageName];
}

- (nullable NSImage *)_cachedImageForName:(NSString *)imageName
{
  NSImage *image = [[self.class _fakeKeyboardImageCache] objectForKey:imageName];
  if (!image) {
    image = [self _uncachedImageWithName:imageName];
    if (image != nil) {
      [[self.class _fakeKeyboardImageCache] setObject:image forKey:imageName];
    }
  }
  return image;
}

- (nullable NSImage *)baseImage
{
  auto img = [self _cachedImageForName:[self _baseImageNameWithTheme:_props.theme]];
  if (img == nil) {
    // if the image does not exist with the requested theme try to get the light theme, as the default should exist for every keyboard.
    img = [self _cachedImageForName:[self _baseImageNameWithTheme:@"light"]];
  }
  return img;
}

- (nullable NSImage *)variantImage
{
  auto img = [self _cachedImageForName:[self _variantImageNameWithTheme:_props.theme]];

  // Fallback options:
  // return the default keyboard if the requested variant is not available
  // if the theme is not available use the default one.
  if (img == nil) {
    img = [self _cachedImageForName:[self _fallbackVariantImageNameWithTheme:_props.theme]];
  }
  if (img == nil) {
    img = [self _cachedImageForName:[self _variantImageNameWithTheme:@"light"]];
  }
  if (img == nil) {
    img = [self _cachedImageForName:[self _fallbackVariantImageNameWithTheme:@"light"]];
  }

  return img;
}

- (nullable NSImage *)spellBoxImage
{
  return [self _cachedImageForName:self._spellboxImageName];
}

- (nullable NSImage *)emojiBarImage
{
  return [self _cachedImageForName:self._emojiBarImageName];
}

@end

NS_ASSUME_NONNULL_END
