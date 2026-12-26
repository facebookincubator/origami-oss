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

#import "DRNativeViewContainer.h"

#import <Utils/DESafeAccess.h>

#import "DRCALayer.h"

NS_ASSUME_NONNULL_BEGIN

#if !TARGET_OS_IPHONE

// AppKit can move view-backed layers above ordinary layers when it commits the first
// layout. Restore the renderer's order only if the original children are all still here.
@interface DRNativeViewBackingLayer : DRCALayer
@property (nonatomic, copy, nullable) NSArray<CALayer *> *modelOrder;
@end

@implementation DRNativeViewBackingLayer

- (void)layoutSublayers
{
  [super layoutSublayers];
  NSArray<CALayer *> *const children = self.sublayers;
  if (!_modelOrder || children.count != _modelOrder.count || [children isEqualToArray:_modelOrder]) {
    return;
  }
  for (CALayer *const child in _modelOrder) {
    if (child.superlayer != self) {
      return;
    }
  }
  self.sublayers = _modelOrder;
}

@end

#endif

@implementation DRNativeViewContainer

+ (Class)layerClass
{
#if TARGET_OS_IPHONE
  return DRCALayer.class;
#else
  return DRNativeViewBackingLayer.class;
#endif
}

- (instancetype)initWithFrame:(CGRect)frame
{
  self = [super initWithFrame:frame];
  if (!self) {
    return nil;
  }

#if !TARGET_OS_IPHONE
  self.wantsLayer = YES;
  self.layer = [self.class.layerClass layer];
#endif

  _renderLayer = DESafeCastToClass(self.layer, DRCALayer);
  return self;
}

#if TARGET_OS_IPHONE

- (nullable UIView *)hitTest:(CGPoint)point withEvent:(nullable UIEvent *)event
{
  UIView *const hitView = [super hitTest:point withEvent:event];
  return hitView == self ? nil : hitView;
}

#else

- (void)preserveSublayerOrder
{
  DRNativeViewBackingLayer *const layer = DESafeCastToClass(self.renderLayer, DRNativeViewBackingLayer);
  layer.modelOrder = layer.sublayers;
}

- (BOOL)isFlipped
{
  return YES;
}

- (nullable NSView *)hitTest:(NSPoint)point
{
  NSView *const hitView = [super hitTest:point];
  return hitView == self ? nil : hitView;
}

#endif

- (void)prepareForPosition:(CGPoint)position size:(CGSize)size pivot:(CGPoint)pivot
{
  const CGRect frame =
    CGRectMake(position.x - pivot.x * size.width, position.y - pivot.y * size.height, size.width, size.height);
  if (!CGRectEqualToRect(self.frame, frame)) {
    self.frame = frame;
  }
}

- (void)placeNativeSubview:(DRView *)nativeSubview atIndex:(NSUInteger)index
{
#if TARGET_OS_IPHONE
  [self insertSubview:nativeSubview atIndex:index];
#else
  NSMutableArray<DRView *> *const otherSubviews = [self.subviews mutableCopy];
  [otherSubviews removeObjectIdenticalTo:nativeSubview];
  DRView *_Nullable const previousSubview = index > 0 && index <= otherSubviews.count ? otherSubviews[index - 1] : nil;
  [self addSubview:nativeSubview positioned:index == 0 ? NSWindowBelow : NSWindowAbove relativeTo:previousSubview];
#endif
}

- (void)reconcileNativeSubviews:(NSArray<DRView *> *)nativeSubviews
{
  const NSSet<DRView *> *const expectedSubviews = [NSSet setWithArray:nativeSubviews];
  for (DRView *const subview in [self.subviews copy]) {
    if (![expectedSubviews containsObject:subview]) {
      [subview removeFromSuperview];
    }
  }

  for (DRView *const subview in nativeSubviews) {
    if (subview.superview != self) {
      [self addSubview:subview];
    }
  }
}

@end

NS_ASSUME_NONNULL_END
