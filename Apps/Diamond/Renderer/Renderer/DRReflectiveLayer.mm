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

#import "DRReflectiveLayer.h"

#import <Common/DRColor+MainColorSpace.h>
#import <Utils/DESafeAccess.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DRReflectiveLayer
@end

@implementation DRGlassViewContainer {
#if TARGET_OS_IPHONE
  UIVisualEffectView *_glass;
  diamond::engine::FloatVec4 _cornerRadius;
#else
  NSGlassEffectView *_glass;
#endif
  diamond::engine::FloatVec4 _tint;
  BOOL _clear;
}

+ (Class)layerClass
{
  return DRReflectiveLayer.class;
}

#if !TARGET_OS_IPHONE
- (nullable NSView *)hitTest:(NSPoint)point
{
  return nil;
}
#endif

- (void)updateGlassWithCornerRadius:(const diamond::engine::FloatVec4 &)cornerRadius
{
  DRReflectiveLayer *const layer = DESafeCastToClass(self.renderLayer, DRReflectiveLayer);
  // The bundled Liquid Glass component resolves its Type and Appearance inputs into
  // three material presets. Clear has no bleed. The regular presets use white or black fill.
  NSDictionary *const material = DESafeDictionary(layer.props[@"reflectiveProps"]);
  NSNumber *const bleed = DESafeNumber(material[@"inputBleedAmount"]);
  const BOOL clear = bleed != nil && bleed.doubleValue == 0;
  NSDictionary *const fill = DESafeDictionary(material[@"inputFaceColorMatrixFillColor"]);
  NSNumber *const brightness = clear ? nil : DESafeNumber(fill[@"r"]);
  const BOOL dark = brightness.doubleValue < 0.5;
  const BOOL firstUpdate = _glass == nil;
  if (firstUpdate) {
#if TARGET_OS_IPHONE
    _glass = [[UIVisualEffectView alloc] initWithEffect:nil];
    _glass.userInteractionEnabled = NO;
#else
    _glass = [[NSGlassEffectView alloc] initWithFrame:self.bounds];
    _glass.contentView = [[NSView alloc] initWithFrame:self.bounds];
    _glass.wantsLayer = YES;
#endif
    [self addSubview:_glass];
  }
  if (!CGRectEqualToRect(_glass.frame, self.bounds)) {
    _glass.frame = self.bounds;
  }

  const auto tint = layer.tintColor;
  if (firstUpdate || _clear != clear || _tint != tint) {
    _clear = clear;
    _tint = tint;
    DRColor *const color =
      tint.w > 0 ? [DRColor colorWithMainColorSpaceRed:tint.x green:tint.y blue:tint.z alpha:tint.w] : nil;
#if TARGET_OS_IPHONE
    UIGlassEffect *const effect =
      [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
    effect.tintColor = color;
    _glass.effect = effect;
#else
    _glass.style = clear ? NSGlassEffectViewStyleClear : NSGlassEffectViewStyleRegular;
    _glass.tintColor = color;
#endif
  }

#if TARGET_OS_IPHONE
  const UIUserInterfaceStyle style =
    !brightness ? UIUserInterfaceStyleUnspecified : (dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight);
  if (_glass.overrideUserInterfaceStyle != style) {
    _glass.overrideUserInterfaceStyle = style;
  }
  if (firstUpdate || _cornerRadius != cornerRadius) {
    _cornerRadius = cornerRadius;
    _glass.cornerConfiguration =
      [UICornerConfiguration configurationWithTopLeftRadius:[UICornerRadius fixedRadius:MAX(0, cornerRadius.x)]
                                             topRightRadius:[UICornerRadius fixedRadius:MAX(0, cornerRadius.y)]
                                           bottomLeftRadius:[UICornerRadius fixedRadius:MAX(0, cornerRadius.z)]
                                          bottomRightRadius:[UICornerRadius fixedRadius:MAX(0, cornerRadius.w)]];
  }
#else
  NSAppearance *const appearance =
    brightness ? [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] : nil;
  if (_glass.appearance != appearance) {
    _glass.appearance = appearance;
  }
  // AppKit supports a single radius. The renderer already constrains it to the layer's bounds.
  if (_glass.cornerRadius != layer.cornerRadius) {
    _glass.cornerRadius = layer.cornerRadius;
  }
#endif
}

@end

NS_ASSUME_NONNULL_END
