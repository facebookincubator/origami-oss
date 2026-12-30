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

#import "NSTimer+DEWeakTarget.h"

#import "DEWeakTimerTargetProxy.h"

NS_ASSUME_NONNULL_BEGIN

@implementation NSTimer (DEWeakTarget)

+ (instancetype)scheduledTimerWithTimeInterval:(NSTimeInterval)ti
                                    weakTarget:(nullable id)aTarget
                                      selector:(SEL)aSelector
                                      userInfo:(nullable id)userInfo
                                       repeats:(BOOL)yesOrNo
{
  DEWeakTimerTargetProxy *proxy = [[DEWeakTimerTargetProxy alloc] initWithTarget:aTarget selector:aSelector];
  return [NSTimer scheduledTimerWithTimeInterval:ti
                                          target:proxy
                                        selector:@selector(timerFired:)
                                        userInfo:userInfo
                                         repeats:yesOrNo];
}

+ (instancetype)timerWithTimeInterval:(NSTimeInterval)ti
                           weakTarget:(nullable id)aTarget
                             selector:(SEL)aSelector
                             userInfo:(nullable id)userInfo
                              repeats:(BOOL)yesOrNo
{
  DEWeakTimerTargetProxy *proxy = [[DEWeakTimerTargetProxy alloc] initWithTarget:aTarget selector:aSelector];
  return [NSTimer timerWithTimeInterval:ti
                                 target:proxy
                               selector:@selector(timerFired:)
                               userInfo:userInfo
                                repeats:yesOrNo];
}

@end

NS_ASSUME_NONNULL_END
