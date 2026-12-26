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

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

#import <Renderer/DRCALayer.h>
#import <Renderer/DRNativeViewContainer.h>
#import <Utils/DDefines.h>
#import <diamond/foundation/types.h>

NS_ASSUME_NONNULL_BEGIN

@interface DRReflectiveLayer : DRCALayer

D_INIT_AND_NEW_UNAVAILABLE

@property (nonatomic, assign) diamond::engine::FloatVec4 tintColor;

@property (nonatomic, copy) NSDictionary<NSString *, id> *props;

- (void)applyFallbackFill;

@end

API_AVAILABLE(ios(26.0), macos(26.0))
@interface DRGlassViewContainer : DRNativeViewContainer

- (void)updateGlassWithCornerRadius:(const diamond::engine::FloatVec4 &)cornerRadius;

@end

NS_ASSUME_NONNULL_END
