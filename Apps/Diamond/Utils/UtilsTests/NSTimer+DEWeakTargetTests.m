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

#import <XCTest/XCTest.h>

#import <Utils/NSTimer+DEWeakTarget.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEWeakTargetTestObject : NSObject
@property (nonatomic, assign) NSUInteger fireCount;
- (void)timerDidFire:(NSTimer *)timer;
@end

@implementation DEWeakTargetTestObject
- (void)timerDidFire:(NSTimer *)timer
{
  ++self.fireCount;
}
@end

@interface DEWeakTargetTimerTests : XCTestCase
@end

@implementation DEWeakTargetTimerTests

- (void)testInvalidatesWhenTheWeakTargetIsReleased
{
  NSTimer *timer;
  @autoreleasepool {
    DEWeakTargetTestObject *target = [DEWeakTargetTestObject new];
    timer = [NSTimer timerWithTimeInterval:1
                                weakTarget:target
                                  selector:@selector(timerDidFire:)
                                  userInfo:nil
                                   repeats:YES];
  }

  XCTAssertTrue(timer.valid);
  [timer fire];
  XCTAssertFalse(timer.valid);
}

- (void)testDeliversToALiveTarget
{
  DEWeakTargetTestObject *target = [DEWeakTargetTestObject new];
  NSTimer *timer = [NSTimer timerWithTimeInterval:1
                                       weakTarget:target
                                         selector:@selector(timerDidFire:)
                                         userInfo:nil
                                          repeats:YES];

  [timer fire];
  XCTAssertEqual(target.fireCount, 1u);
  [timer invalidate];
}

@end

NS_ASSUME_NONNULL_END
