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

#include "KeyEventManagerImpl.h"

#include <Foundation/Foundation.h>

#if TARGET_OS_IPHONE
namespace diamond::client::input::apple {
KeyEventManagerImpl::KeyEventManagerImpl()
  : _queue([NSMutableArray new])
{
}

std::optional<std::vector<std::string>> KeyEventManagerImpl::dequeueNextKeysDown()
{
  if ([_queue count] == 0) {
    return std::vector<std::string> {};
  }

  std::set<std::string> keys;
  for (NSString *key in _queue) {
    if (const char *utf8 = key.UTF8String) {
      keys.emplace(utf8);
    }
  }
  // purge the queue to return all key presses at the moment
  [_queue removeAllObjects];
  return std::vector<std::string>(keys.begin(), keys.end());
}

void KeyEventManagerImpl::onPressBegan(NSSet<UIPress *> *_Nonnull presses)
{
  for (UIPress *press in presses) {
    NSString *const keyString = keyStringForPress(press);
    if (keyString.length) {
      [_queue addObject:keyString];
    }
  }
}

void KeyEventManagerImpl::onPressEnded(NSSet<UIPress *> *_Nonnull presses)
{
  for (UIPress *press in presses) {
    NSString *const keyString = keyStringForPress(press);
    if (keyString.length) {
      [_queue removeObject:keyString];
    }
  }
}

NSString *_Nullable KeyEventManagerImpl::keyStringForPress(UIPress *_Nonnull const press)
{
  UIKey *const key = press.key;
  if (key == nil) {
    return nil;
  }

  auto it = _keyCodeToUnicharMap.find(key.keyCode);
  if (it != _keyCodeToUnicharMap.end()) {
    return it->second;
  } else {
    return key.characters;
  }
}

bool KeyEventManagerImpl::isHardwareBackButtonPressed() const
{
  return NO;
}
} // diamond::client::input::apple
#endif
