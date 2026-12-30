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

#import <Carbon/Carbon.h>
#import <EditorLib/DEKeyboardHelper.h>

@interface DEKeyboardHelperTests : XCTestCase

@end

@implementation DEKeyboardHelperTests
static NSString *const SHORTCUT_CMD_STRING = @"\u2318";
static NSString *const SHORTCUT_OPT_STRING = @"\u2325";
static NSString *const SHORTCUT_CTL_STRING = @"\u2303";
static NSString *const SHORTCUT_SHIFT_STRING = @"\u21E7";

- (void)testConvertNoModifierOrKeyCodeToString
{
  // Testing that disqualified modifiers do not output strings
  XCTAssertNil([DEKeyboardHelper stringFromKeyString:nil modifier:0]);

  for (NSNumber *modifier : [self disqualifiedModifiers]) {
    XCTAssertNil([DEKeyboardHelper stringFromKeyString:nil modifier:[modifier unsignedIntegerValue]]);
  }
}

- (void)testConvertSingleModifierToString
{
  // Testing that single modifier outputing the correct string
  NSDictionary<NSNumber *, NSString *> *stringMap = [self qualifiedModifierToStringMap];
  for (NSNumber *modifier : [self qualifiedModifiers]) {
    NSEventModifierFlags modifierFlag = [modifier unsignedIntegerValue];
    NSString *expected = stringMap[modifier];
    NSString *actual = [DEKeyboardHelper stringFromKeyString:nil modifier:modifierFlag];
    XCTAssertTrue([expected isEqualToString:actual]);
  }
}

- (void)testConvertSingleModifierWithDisqualifiedToString
{
  // Testing having one qualified modifier and multiple disqualified modifiers
  // The expected outcome should be a string that only consist of the qualified modifier cause disqualified modifier get ignored

  NSDictionary<NSNumber *, NSString *> *stringMap = [self qualifiedModifierToStringMap];
  NSArray<NSNumber *> *disqualifiedModifiers = [self disqualifiedModifiers];
  for (NSNumber *modifier : [self qualifiedModifiers]) {
    NSEventModifierFlags modifierFlag = [modifier unsignedIntegerValue];
    NSString *expected = stringMap[modifier];

    for (NSNumber *d in disqualifiedModifiers) {
      modifierFlag |= [d unsignedIntegerValue];
      NSString *actual = [DEKeyboardHelper stringFromKeyString:nil modifier:modifierFlag];
      XCTAssertTrue([expected isEqualToString:actual]);
    }
  }
}

- (void)testConvertMultipleQualifiersToString
{
  // Testing combining modifiers it will out put the correct string
  NSEventModifierFlags modifierFlag = 0;
  NSDictionary<NSNumber *, NSString *> *stringMap = [self qualifiedModifierToStringMap];

  NSMutableArray<NSString *> *expectedStrings = [NSMutableArray array];
  for (NSNumber *modifier : [self qualifiedModifiers]) {
    [expectedStrings addObject:stringMap[modifier]];
    modifierFlag |= [modifier unsignedIntegerValue];
    NSString *actual = [DEKeyboardHelper stringFromKeyString:nil modifier:modifierFlag];
    for (NSString *expected in expectedStrings) {
      XCTAssertTrue([actual containsString:expected]);
    }
  }
}

- (void)testFunctionKeyDisplayStringPreservesMissingInput
{
  XCTAssertNil([DEKeyboardHelper stringFromFunctionKey:nil]);
}

- (void)testConvertKeyCodeOnly
{
  {
    NSString *actual = [DEKeyboardHelper stringFromKeyCode:kVK_F1];
    XCTAssertTrue([actual isEqualTo:@"F1"]);
  }

  {
    NSString *actual = [DEKeyboardHelper stringFromKeyCode:kVK_F1 modifier:NSEventModifierFlagCapsLock];
    XCTAssertTrue([actual isEqualTo:@"F1"]);
  }

  {
    NSString *actual = [DEKeyboardHelper stringFromKeyString:@"F1" modifier:0];
    XCTAssertTrue([actual isEqualTo:@"F1"]);
  }

  {
    NSString *actual = [DEKeyboardHelper stringFromKeyString:@"F1" modifier:NSEventModifierFlagCapsLock];
    XCTAssertTrue([actual isEqualTo:@"F1"]);
  }
}

- (void)testConvertKeyAndModifier
{
  NSEventModifierFlags modifierFlag = 0;
  NSDictionary<NSNumber *, NSString *> *stringMap = [self qualifiedModifierToStringMap];

  NSMutableArray<NSString *> *expectedStrings = [@[ @"A" ] mutableCopy];
  for (NSNumber *modifier : [self qualifiedModifiers]) {
    [expectedStrings addObject:stringMap[modifier]];
    modifierFlag |= [modifier unsignedIntegerValue];
    NSString *actual = [DEKeyboardHelper stringFromKeyString:@"A" modifier:modifierFlag];
    for (NSString *expected in expectedStrings) {
      XCTAssertTrue([actual containsString:expected]);
    }
  }
}

- (void)testOrderingOfKeyAndModifierString
{
  /*
   Modifiers should be displayed before the Key and modifiers should be displayed in the following order;
   Control, Option, Shift, Command
   */

  NSString *letter = @"A";
  {
    NSEventModifierFlags modifierFlag = NSEventModifierFlagShift;
    NSString *actual = [DEKeyboardHelper stringFromKeyString:letter modifier:modifierFlag];
    NSString *expected = [SHORTCUT_SHIFT_STRING stringByAppendingString:letter];
    XCTAssertTrue([actual isEqualToString:expected]);
  }

  {
    NSEventModifierFlags modifierFlag = NSEventModifierFlagOption | NSEventModifierFlagShift;
    NSString *actual = [DEKeyboardHelper stringFromKeyString:letter modifier:modifierFlag];
    NSString *expected = [@[ SHORTCUT_OPT_STRING, SHORTCUT_SHIFT_STRING, letter ] componentsJoinedByString:@""];
    XCTAssertTrue([actual isEqualToString:expected]);
  }

  {
    NSEventModifierFlags modifierFlag =
      NSEventModifierFlagOption | NSEventModifierFlagShift | NSEventModifierFlagCommand;
    NSString *actual = [DEKeyboardHelper stringFromKeyString:@"A" modifier:modifierFlag];
    NSString *expected =
      [@[ SHORTCUT_OPT_STRING, SHORTCUT_SHIFT_STRING, SHORTCUT_CMD_STRING, letter ] componentsJoinedByString:@""];
    XCTAssertTrue([actual isEqualToString:expected]);
  }

  {
    NSEventModifierFlags modifierFlag =
      (NSEventModifierFlagOption | NSEventModifierFlagShift | NSEventModifierFlagCommand | NSEventModifierFlagControl);
    NSString *actual = [DEKeyboardHelper stringFromKeyString:@"A" modifier:modifierFlag];
    NSString *expected =
      [@[ SHORTCUT_CTL_STRING, SHORTCUT_OPT_STRING, SHORTCUT_SHIFT_STRING, SHORTCUT_CMD_STRING, letter ]
        componentsJoinedByString:@""];
    XCTAssertTrue([actual isEqualToString:expected]);
  }
}

- (NSArray<NSNumber *> *)qualifiedModifiers
{
  return @[
    @(NSEventModifierFlagShift),
    @(NSEventModifierFlagCommand),
    @(NSEventModifierFlagControl),
    @(NSEventModifierFlagOption)
  ];
}

- (NSDictionary<NSNumber *, NSString *> *)qualifiedModifierToStringMap
{
  return @{
    @(NSEventModifierFlagControl) : SHORTCUT_CTL_STRING,
    @(NSEventModifierFlagCommand) : SHORTCUT_CMD_STRING,
    @(NSEventModifierFlagShift) : SHORTCUT_SHIFT_STRING,
    @(NSEventModifierFlagOption) : SHORTCUT_OPT_STRING
  };
}

- (NSArray<NSNumber *> *)disqualifiedModifiers
{
  return @[
    @(NSEventModifierFlagCapsLock),
    @(NSEventModifierFlagHelp),
    @(NSEventModifierFlagFunction),
    @(NSEventModifierFlagNumericPad)
  ];
}

@end
