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

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

struct DEKeyboardShortcutTupple {
  NSString *key;
  NSEventModifierFlags flags;
};

extern NSString *const kDESpecialKeyArrowUp;
extern NSString *const kDESpecialKeyArrowDown;
extern NSString *const kDESpecialKeyArrowLeft;
extern NSString *const kDESpecialKeyArrowRight;
extern NSString *const kDESpecialKeyTab;
extern NSString *const kDESpecialKeyEnter;
extern NSString *const kDESpecialKeyDelete;
extern NSString *const kDESpecialKeyEscape;
extern NSString *const kDESpecialKeySpace;
extern NSString *const kDESpecialKeyShift;
extern NSString *const kDESpecialKeyControl;
extern NSString *const kDESpecialKeyOption;
extern NSString *const kDESpecialKeyCommand;
extern NSString *const kDESpecialKeyCapsLock;
extern NSDictionary<NSNumber *, NSString *> *const modifierKeyCodeToString;
extern NSDictionary<NSNumber *, NSNumber *> *const modifierKeyCodeNormalized;
extern NSDictionary<NSNumber *, NSNumber *> *const modifierKeyCodeToNSEventFlag;

@interface DEKeyboardHelper : NSObject
+ (nullable NSString *)stringFromKeyCode:(UInt16)keyCode modifier:(NSEventModifierFlags)modifier;
+ (nullable NSString *)stringFromKeyString:(nullable NSString *)keyString modifier:(NSEventModifierFlags)modifier;
+ (nullable NSNumber *)keyCodeFromString:(NSString *)string;
+ (nullable NSString *)stringFromKeyCode:(UInt16)keyCode;
+ (NSEventModifierFlags)eventModifierFromKeyModifier:(uint16_t)modifier;
+ (BOOL)isKeyName:(NSString *)keyName forKeycode:(UInt16)keyCode;
+ (NSEventModifierFlags)filterToSpecialModifiers:(NSEventModifierFlags)flags;
+ (NSEventModifierFlags)specialModifiersFlags;
+ (NSString *)removeModifierFlag:(NSEventModifierFlags)modifierFlags fromString:(NSString *)string;
+ (DEKeyboardShortcutTupple)shortcutFromString:(NSString *)string;
/// Converts a function key to its display string, or returns the input unchanged (including nil).
+ (nullable NSString *)stringFromFunctionKey:(nullable NSString *)string;
+ (NSString *)functionKeyFromString:(NSString *)string;
+ (nullable NSString *)getModifierDown:(NSEvent *)event;
@end

NS_ASSUME_NONNULL_END
