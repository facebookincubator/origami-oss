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

#include <algorithm>

#import <Common/DRColor+MainColorSpace.h>
#import <Utils/DESafeAccess.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DRReflectiveLayer

- (void)applyFallbackFill
{
  // Earlier systems can still show the component's shape, tint and light/dark preset.
  const auto tint = self.tintColor;
  NSDictionary *const material = DESafeDictionary(self.props[@"reflectiveProps"]);
  NSDictionary *const fill = DESafeDictionary(material[@"inputFaceColorMatrixFillColor"]);
  const CGFloat red = tint.w > 0 ? tint.x : DESafeNumber(fill[@"r"]).doubleValue;
  const CGFloat green = tint.w > 0 ? tint.y : DESafeNumber(fill[@"g"]).doubleValue;
  const CGFloat blue = tint.w > 0 ? tint.z : DESafeNumber(fill[@"b"]).doubleValue;
  const CGFloat alpha = tint.w > 0 ? tint.w : DESafeNumber(fill[@"a"]).doubleValue;
  self.backgroundColor = [DRColor colorWithMainColorSpaceRed:red green:green blue:blue alpha:alpha].CGColor;
}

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
  BOOL _interactive;
}

+ (Class)layerClass
{
  return DRReflectiveLayer.class;
}

#if !TARGET_OS_IPHONE
- (nullable NSView *)hitTest:(NSPoint)point
{
  return _interactive ? [super hitTest:point] : nil;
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
    _glass.multipleTouchEnabled = YES;
#else
    _glass = [[NSGlassEffectView alloc] initWithFrame:self.bounds];
    _glass.contentView = [[NSView alloc] initWithFrame:self.bounds];
    _glass.wantsLayer = YES;
#endif
    [self addSubview:_glass];
  }
  // The system animates the glass beyond its resting frame while pressed.
  // Resize only when the model changes, never in response to that animation.
  if (firstUpdate || !CGSizeEqualToSize(_glass.bounds.size, self.bounds.size)) {
#if TARGET_OS_IPHONE
    _glass.bounds = (CGRect) {.size = self.bounds.size};
    _glass.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
#else
    _glass.frame = self.bounds;
#endif
  }

  BOOL interactive = NO;
#if TARGET_OS_IPHONE
  interactive = DESafeBool(layer.props[@"interactive"]);
#elif __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
  if (@available(macOS 27.0, *)) {
    interactive = DESafeBool(layer.props[@"interactive"]);
    if (firstUpdate || _interactive != interactive) {
      _glass.effectIsInteractive = interactive;
    }
  }
#endif
  // The native view draws its own rounded silhouette, including the expanded
  // press state. Leave masks on the user's enclosing groups intact.
  if (interactive) {
    layer.masksToBounds = NO;
#if TARGET_OS_IPHONE
    if (layer.mask && layer.mask == layer.dr_cornerRadiusMaskLayer) {
      layer.mask = nil;
    }
#endif
  }
  const auto tint = layer.tintColor;
  if (firstUpdate || _clear != clear || _tint != tint || _interactive != interactive) {
    _interactive = interactive;
    _clear = clear;
    _tint = tint;
    DRColor *const color =
      tint.w > 0 ? [DRColor colorWithMainColorSpaceRed:tint.x green:tint.y blue:tint.z alpha:tint.w] : nil;
#if TARGET_OS_IPHONE
    UIGlassEffect *const effect =
      [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
    effect.interactive = interactive;
    effect.tintColor = color;
    _glass.userInteractionEnabled = interactive;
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
      [UICornerConfiguration configurationWithTopLeftRadius:[UICornerRadius fixedRadius:std::max(0.0, cornerRadius.x)]
                                             topRightRadius:[UICornerRadius fixedRadius:std::max(0.0, cornerRadius.y)]
                                           bottomLeftRadius:[UICornerRadius fixedRadius:std::max(0.0, cornerRadius.z)]
                                          bottomRightRadius:[UICornerRadius fixedRadius:std::max(0.0, cornerRadius.w)]];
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
