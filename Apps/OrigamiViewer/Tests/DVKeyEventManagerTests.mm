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

#import <Renderer/KeyEventManagerImpl.h>

NS_ASSUME_NONNULL_BEGIN

using diamond::client::input::apple::KeyEventManagerImpl;

@interface DVTestKey : UIKey
@property (nonatomic, readwrite) UIKeyboardHIDUsage keyCode;
@property (nonatomic, copy, readwrite) NSString *characters;
@end

@implementation DVTestKey
@synthesize keyCode = _keyCode;
@synthesize characters = _characters;
@end

@interface DVTestPress : UIPress
@property (nonatomic, strong, readwrite, nullable) UIKey *key;
@end

@implementation DVTestPress
@synthesize key = _key;
@end

static NSSet<UIPress *> *press(UIKeyboardHIDUsage code, NSString *characters)
{
  DVTestKey *key = [DVTestKey new];
  key.keyCode = code;
  key.characters = characters;
  DVTestPress *press = [DVTestPress new];
  press.key = key;
  return [NSSet setWithObject:press];
}

@interface DVKeyEventManagerTests : XCTestCase
@end

@implementation DVKeyEventManagerTests

- (void)testReleasingOneKeyKeepsTheOtherKeyDown
{
  KeyEventManagerImpl manager;
  auto w = press(UIKeyboardHIDUsageKeyboardW, @"w");
  auto d = press(UIKeyboardHIDUsageKeyboardD, @"d");

  manager.onPressBegan(w);
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"w"});
  manager.onPressBegan(d);
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string>({"d", "w"}));
  manager.onPressEnded(d);
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"w"});
  manager.onPressEnded(w);
  XCTAssertTrue(manager.dequeueNextKeysDown()->empty());
}

- (void)testReleaseMatchesThePhysicalKeyWhenModifiersChange
{
  KeyEventManagerImpl manager;
  manager.onPressBegan(press(UIKeyboardHIDUsageKeyboardA, @"A"));
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"A"});
  manager.onPressEnded(press(UIKeyboardHIDUsageKeyboardA, @"a"));
  XCTAssertTrue(manager.dequeueNextKeysDown()->empty());
}

- (void)testKeysProducingTheSameCharacterAreReleasedIndependently
{
  KeyEventManagerImpl manager;
  auto digit = press(UIKeyboardHIDUsageKeyboard1, @"1");
  auto keypad = press(UIKeyboardHIDUsageKeypad1, @"1");
  manager.onPressBegan(digit);
  manager.onPressBegan(keypad);
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"1"});
  manager.onPressEnded(digit);
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"1"});
  manager.onPressEnded(keypad);
  XCTAssertTrue(manager.dequeueNextKeysDown()->empty());
}

- (void)testRepeatedAndNonCharacterPressesPreserveTheHeldArrow
{
  KeyEventManagerImpl manager;
  auto arrow = press(UIKeyboardHIDUsageKeyboardRightArrow, @"");
  manager.onPressBegan(arrow);
  manager.onPressBegan(arrow);
  manager.onPressBegan(press(UIKeyboardHIDUsageKeyboardLeftShift, @""));
  manager.onPressEnded([NSSet setWithObject:[DVTestPress new]]);
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"\uF703"});
  manager.onPressEnded(arrow);
  XCTAssertTrue(manager.dequeueNextKeysDown()->empty());
}

- (void)testClearingKeysAfterAnInterruption
{
  KeyEventManagerImpl manager;
  manager.onPressBegan(press(UIKeyboardHIDUsageKeyboardW, @"w"));
  manager.onPressBegan(press(UIKeyboardHIDUsageKeyboardD, @"d"));
  manager.clearKeysDown();
  XCTAssertTrue(manager.dequeueNextKeysDown()->empty());
  manager.onPressBegan(press(UIKeyboardHIDUsageKeyboardDeleteOrBackspace, @""));
  XCTAssertTrue(manager.dequeueNextKeysDown() == std::vector<std::string> {"\x7f"});
}

@end

NS_ASSUME_NONNULL_END
