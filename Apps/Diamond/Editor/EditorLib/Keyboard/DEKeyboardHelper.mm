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

#import "DEKeyboardHelper.h"

#import <vector>

#import <Carbon/Carbon.h>
#import <Engine/util/shortcutkey_utils.h>
#import <EngineTypeAdapter/objc_interop.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kDESpecialKeyArrowUp = @"↑";
extern NSString *const kDESpecialKeyArrowDown = @"↓";
extern NSString *const kDESpecialKeyArrowLeft = @"←";
extern NSString *const kDESpecialKeyArrowRight = @"→";
extern NSString *const kDESpecialKeyTab = @"⇥";
extern NSString *const kDESpecialKeyEnter = @"⏎";
extern NSString *const kDESpecialKeyDelete = @"⌫";
extern NSString *const kDESpecialKeyEscape = @"⎋";
extern NSString *const kDESpecialKeySpace = @"␣";
extern NSString *const kDESpecialKeyShift = @"⇧";
extern NSString *const kDESpecialKeyControl = @"⌃";
extern NSString *const kDESpecialKeyOption = @"⌥";
extern NSString *const kDESpecialKeyCommand = @"⌘";
extern NSString *const kDESpecialKeyCapsLock = @"⇪";

// modifier keycode to character
extern NSDictionary<NSNumber *, NSString *> *const modifierKeyCodeToString = @{
  @(kVK_Shift) : kDESpecialKeyShift,
  @(kVK_Option) : kDESpecialKeyOption,
  @(kVK_Control) : kDESpecialKeyControl,
  @(kVK_Command) : kDESpecialKeyCommand,
  @(kVK_CapsLock) : kDESpecialKeyCapsLock,
};

// right keys should be normalized to standard (left) keys
extern NSDictionary<NSNumber *, NSNumber *> *const modifierKeyCodeNormalized = @{
  @(kVK_Shift) : @(kVK_Shift),
  @(kVK_Option) : @(kVK_Option),
  @(kVK_Control) : @(kVK_Control),
  @(kVK_Command) : @(kVK_Command),
  @(kVK_CapsLock) : @(kVK_CapsLock),
  @(kVK_RightShift) : @(kVK_Shift),
  @(kVK_RightOption) : @(kVK_Option),
  @(kVK_RightControl) : @(kVK_Control),
  @(kVK_RightCommand) : @(kVK_Command),
};

// modifier flag nsevent bitmasking map
extern NSDictionary<NSNumber *, NSNumber *> *const modifierKeyCodeToNSEventFlag = @{
  @(kVK_Shift) : @(NSEventModifierFlagShift),
  @(kVK_Option) : @(NSEventModifierFlagOption),
  @(kVK_Control) : @(NSEventModifierFlagControl),
  @(kVK_Command) : @(NSEventModifierFlagCommand),
  @(kVK_CapsLock) : @(NSEventModifierFlagCapsLock),
};

struct _DENormalToSpecialKeyPair {
  NSString *normal = nil;
  NSString *special = nil;
};

static const std::vector<_DENormalToSpecialKeyPair> &_normalToSpecialKeyLUT(void)
{
  static const std::vector<_DENormalToSpecialKeyPair> lut = {
    {kDESpecialKeyArrowUp, [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey]},
    {kDESpecialKeyArrowDown, [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey]},
    {kDESpecialKeyArrowLeft, [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey]},
    {kDESpecialKeyArrowRight, [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey]},
    {kDESpecialKeyTab, [NSString stringWithFormat:@"%C", (unichar)NSTabCharacter]},
    {kDESpecialKeyEnter, [NSString stringWithFormat:@"%C", (unichar)NSCarriageReturnCharacter]},
    {kDESpecialKeyDelete, [NSString stringWithFormat:@"%C", (unichar)NSDeleteCharacter]},
    {kDESpecialKeyEscape, [NSString stringWithFormat:@"%C", (unichar)NSTextMovementCancel]},
    {kDESpecialKeySpace, @" "},
  };
  return lut;
}

@implementation DEKeyboardHelper

/// Returns the special character for the modifier key on the event. Will return nil if multiple modifiers are down or none.
+ (nullable NSString *)getModifierDown:(NSEvent *)event
{
  NSEventModifierFlags flags = event.modifierFlags;
  flags &= NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption |
    NSEventModifierFlagCommand | NSEventModifierFlagCapsLock;
  if (flags == NSEventModifierFlagShift) {
    return kDESpecialKeyShift;
  } else if (flags == NSEventModifierFlagOption) {
    return kDESpecialKeyOption;
  } else if (flags == NSEventModifierFlagControl) {
    return kDESpecialKeyControl;
  } else if (flags == NSEventModifierFlagCommand) {
    return kDESpecialKeyCommand;
  } else if (flags == NSEventModifierFlagCapsLock) {
    return kDESpecialKeyCapsLock;
  }
  return nil;
}

+ (nullable NSString *)stringFromFunctionKey:(nullable NSString *)string
{
  if (string.length == 1) {
    const auto &lut = _normalToSpecialKeyLUT();
    for (const auto &pair : lut) {
      if ([string isEqualToString:pair.special]) {
        return pair.normal;
      }
    }
  }
  return string;
}

+ (NSString *)functionKeyFromString:(NSString *)string
{
  if (string.length == 1) {
    const auto &lut = _normalToSpecialKeyLUT();
    for (const auto &pair : lut) {
      if ([string isEqualToString:pair.normal]) {
        return pair.special;
      }
    }
  }
  return string;
}

+ (NSDictionary<NSString *, NSNumber *> *)stringToKeyCodeMap
{
  static NSDictionary<NSString *, NSNumber *> *map = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSMutableDictionary<NSString *, NSNumber *> *keyCodeMap = [NSMutableDictionary dictionary];
    for (int i = 0; i < 128; i++) {
      keyCodeMap[[self stringFromKeyCode:i].uppercaseString] = @(i);
    }
    map = keyCodeMap;
  });
  return map;
}

+ (NSDictionary<NSNumber *, NSString *> *)specialKeycodeToStringMap
{
  static NSDictionary<NSNumber *, NSString *> *map = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    map = @{
      @(kVK_F1) : @"F1",
      @(kVK_F2) : @"F2",
      @(kVK_F3) : @"F3",
      @(kVK_F4) : @"F4",
      @(kVK_F5) : @"F5",
      @(kVK_F6) : @"F6",
      @(kVK_F7) : @"F7",
      @(kVK_F8) : @"F8",
      @(kVK_F9) : @"F9",
      @(kVK_F10) : @"F10",
      @(kVK_F11) : @"F11",
      @(kVK_F12) : @"F12",
      @(kVK_F13) : @"F13",
      @(kVK_F14) : @"F14",
      @(kVK_F15) : @"F15",
      @(kVK_F16) : @"F16",
      @(kVK_F17) : @"F17",
      @(kVK_F18) : @"F18",
      @(kVK_F19) : @"F19",
      @(kVK_F20) : @"F20",
      @(kVK_Space) : NSLocalizedString(@"SpaceCharacter", comment : "Spacebar shortcut title."),
      @(kVK_Delete) : @"\u232b",
      @(kVK_ForwardDelete) : @"\u2326",
      @(kVK_ANSI_KeypadClear) : @"\u2327",
      @(kVK_LeftArrow) : @"\u2190",
      @(kVK_RightArrow) : @"\u2192",
      @(kVK_UpArrow) : @"\u2191",
      @(kVK_DownArrow) : @"\u2193",
      @(kVK_End) : @"\u2198",
      @(kVK_Escape) : @"\u238B",
      @(kVK_PageDown) : @"\u21DF",
      @(kVK_PageUp) : @"\u21DE",
      @(kVK_Return) : @"\u21A9",
      @(kVK_ANSI_KeypadEnter) : @"\u2305",
      @(kVK_Tab) : @"\u21E5",
      @(kVK_Help) : @"?"
    };
  });
  return map;
}

+ (nullable NSNumber *)keyCodeFromString:(NSString *)string
{
  return self.stringToKeyCodeMap[string.uppercaseString];
}

+ (BOOL)isKeyName:(NSString *)keyName forKeycode:(UInt16)keyCode
{
  NSString *keyCodeName = [self stringFromKeyCode:keyCode];
  return [keyCodeName caseInsensitiveCompare:keyName] == NSOrderedSame;
}

+ (nullable NSString *)stringFromKeyCode:(UInt16)keyCode
{
  NSString *text = self.specialKeycodeToStringMap[@(keyCode)];
  if (text == nil) {
    text = [self printableCharacter:keyCode];
  }
  return text;
}

+ (nullable NSString *)printableCharacter:(UInt16)keyCode
{
  TISInputSourceRef layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();

  CFDataRef layoutDataProperty = (CFDataRef)TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData);

  if (layoutDataProperty == nil) {
    return @"";
  }

  const UCKeyboardLayout *keyboardLayout = (const UCKeyboardLayout *)CFDataGetBytePtr(layoutDataProperty);

  if (keyboardLayout == nil) {
    return @"";
  }

  UInt32 deadKeyState = 0;
  UniCharCount maxStringLength = 1;
  UniCharCount actualLength = 0;

  UniChar unicodeString[maxStringLength];

  OSStatus status = UCKeyTranslate(keyboardLayout,
                                   keyCode,
                                   kUCKeyActionDisplay,
                                   0,
                                   LMGetKbdType(),
                                   kUCKeyTranslateNoDeadKeysBit,
                                   &deadKeyState,
                                   maxStringLength,
                                   &actualLength,
                                   unicodeString);

  if (status != noErr) {
    return @"";
  }

  NSString *result = [NSString stringWithCharacters:unicodeString length:actualLength].uppercaseString;

  return result.length == 0 ? nil : result;
}

+ (nullable NSString *)stringFromKeyCode:(UInt16)keyCode modifier:(NSEventModifierFlags)modifier
{
  return [self stringFromKeyString:[self stringFromKeyCode:keyCode] modifier:modifier];
}

using namespace diamond::engine::shortcut;

+ (nullable NSString *)stringFromKeyString:(nullable NSString *)keyString modifier:(NSEventModifierFlags)modifier
{
  keyString = keyString ? [keyString uppercaseString] : @"";
  std::string cString = diamond::engine::shortcut::toString(diamond::fromNSString(keyString),
                                                            [self shortcutKeyModifierFromEventModifier:modifier]);

  NSString *result = [NSString stringWithCString:cString.c_str() encoding:NSUTF8StringEncoding];
  return result.length > 0 ? result : nil;
}

+ (uint16_t)shortcutKeyModifierFromEventModifier:(NSEventModifierFlags)modifier
{
  modifier = [self filterToSpecialModifiers:modifier];

  uint16_t keyModifier = km::None;

  if (modifier == 0) {
    return keyModifier;
  }

  if (modifier & NSEventModifierFlagCommand) {
    keyModifier = keyModifier | km::Cmd;
  }

  if (modifier & NSEventModifierFlagShift) {
    keyModifier |= km::Shift;
  }

  if (modifier & NSEventModifierFlagControl) {
    keyModifier |= km::Ctrl;
  }

  if (modifier & NSEventModifierFlagOption) {
    keyModifier |= km::Opt;
  }
  return keyModifier;
}

+ (DEKeyboardShortcutTupple)shortcutFromString:(NSString *)string
{
  const auto result = fromString([string cStringUsingEncoding:NSUTF8StringEncoding]);
  return {
    .key = [[NSString alloc] initWithCString:std::get<0>(result).c_str() encoding:NSUTF8StringEncoding],
    .flags = [self eventModifierFromKeyModifier:std::get<1>(result)],
  };
}

+ (NSEventModifierFlags)eventModifierFromKeyModifier:(uint16_t)modifier
{
  NSEventModifierFlags flag = 0;
  if (modifier == 0) {
    return flag;
  }

  if (modifier & km::Cmd) {
    flag |= NSEventModifierFlagCommand;
  }

  if (modifier & km::Shift) {
    flag |= NSEventModifierFlagShift;
  }

  if (modifier & km::Opt) {
    flag |= NSEventModifierFlagOption;
  }

  if (modifier & km::Ctrl) {
    flag |= NSEventModifierFlagControl;
  }
  return flag;
}

+ (NSEventModifierFlags)filterToSpecialModifiers:(NSEventModifierFlags)flags
{
  return flags & self.specialModifiersFlags;
}

+ (NSEventModifierFlags)specialModifiersFlags
{
  return (NSEventModifierFlagOption | NSEventModifierFlagCommand | NSEventModifierFlagShift |
          NSEventModifierFlagControl);
}

+ (NSString *)stringFromModifier:(NSEventModifierFlags)modifier
{
  return [self stringFromKeyString:@"" modifier:modifier];
}

+ (NSString *)removeModifierFlag:(NSEventModifierFlags)modifier fromString:(NSString *)string
{
  modifier = [self filterToSpecialModifiers:modifier];
  if (modifier == 0) {
    return string;
  }

  if ((modifier & NSEventModifierFlagCommand) != 0) {
    string = [string stringByReplacingOccurrencesOfString:[self stringFromModifier:NSEventModifierFlagCommand]
                                               withString:@""];
  }

  if ((modifier & NSEventModifierFlagShift) != 0) {
    string = [string stringByReplacingOccurrencesOfString:[self stringFromModifier:NSEventModifierFlagShift]
                                               withString:@""];
  }

  if ((modifier & NSEventModifierFlagOption) != 0) {
    string = [string stringByReplacingOccurrencesOfString:[self stringFromModifier:NSEventModifierFlagOption]
                                               withString:@""];
  }

  if ((modifier & NSEventModifierFlagControl) != 0) {
    string = [string stringByReplacingOccurrencesOfString:[self stringFromModifier:NSEventModifierFlagControl]
                                               withString:@""];
  }

  return string;
}

@end

NS_ASSUME_NONNULL_END
