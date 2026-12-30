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

#import <DEDevice/DEDeviceInfo.h>
#import <DEFakeSoftKeyboard/DEFakeKeyboardView.h>
#import <DEFakeSoftKeyboard/DESoftKeyboardProps.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEFakeKeyboardTests : XCTestCase
@end

@implementation DEFakeKeyboardTests

- (void)testMissingKeyboardImagesDoNotCreateAView
{
  DESoftKeyboardProps *props = [[DESoftKeyboardProps alloc] initWithKey:@"missing-keyboard-test"
                                                                   type:@"qwerty"
                                                                subtype:@"default"
                                                            orientation:@"portrait"
                                                                  theme:@"light"
                                                    spellcheckBoxHeight:0
                                                             deviceType:DESoftKeyboardDeviceTypeIPhone];
  DEDeviceInfo *device = [[DEDeviceInfo alloc] initWithSerializedRepresentation:@{}];
  DEFakeKeyboardView *keyboard = [[DEFakeKeyboardView alloc] initWithKeyboardProps:props
                                                                        deviceInfo:device
                                                                 spellcheckEnabled:YES];

  XCTAssertNil(keyboard);
}

@end

NS_ASSUME_NONNULL_END
