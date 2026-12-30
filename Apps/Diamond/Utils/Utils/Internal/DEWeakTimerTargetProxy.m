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

#import "DEWeakTimerTargetProxy.h"

NS_ASSUME_NONNULL_BEGIN

@interface DEWeakTimerTargetProxy () {
  __weak id _Nullable _target;
  SEL _selector;
}
@end

@implementation DEWeakTimerTargetProxy

- (instancetype)initWithTarget:(nullable id)target selector:(SEL)sel
{
  if ((self = [super init])) {
    _target = target;
    _selector = sel;
  }

  return self;
}

- (void)timerFired:(NSTimer *)sender
{
  id target = _target;
  if (target != nil) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [target performSelector:_selector withObject:sender];
#pragma clang diagnostic pop
  } else {
    [sender invalidate];
  }
}

@end

NS_ASSUME_NONNULL_END
