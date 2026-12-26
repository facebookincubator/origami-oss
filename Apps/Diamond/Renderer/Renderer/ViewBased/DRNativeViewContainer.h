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

#import <Common/DPlatformDefines.h>
#import <Utils/DDefines.h>

@class DRCALayer;

NS_ASSUME_NONNULL_BEGIN

@interface DRNativeViewContainer : DRView

+ (instancetype)new NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithFrame:(CGRect)frame NS_DESIGNATED_INITIALIZER;
D_INIT_WITH_CODER_UNAVAILABLE

@property (nonatomic, readonly, strong) DRCALayer *renderLayer;

- (void)prepareForPosition:(CGPoint)position size:(CGSize)size pivot:(CGPoint)pivot;
- (void)placeNativeSubview:(DRView *)nativeSubview atIndex:(NSUInteger)index;
- (void)reconcileNativeSubviews:(NSArray<DRView *> *)nativeSubviews;

#if !TARGET_OS_IPHONE
- (void)preserveSublayerOrder;
#endif

@end

NS_ASSUME_NONNULL_END
