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

#include <set>

#include <Foundation/Foundation.h>

#if TARGET_OS_IPHONE
namespace diamond::client::input::apple {
std::optional<std::vector<std::string>> KeyEventManagerImpl::dequeueNextKeysDown()
{
  // Publish a snapshot. Several physical keys can produce the same character.
  std::set<std::string> keys;
  for (const auto &[keyCode, characters] : _keysDown) {
    keys.insert(characters);
  }
  return std::vector<std::string>(keys.begin(), keys.end());
}

void KeyEventManagerImpl::onPressBegan(NSSet<UIPress *> *presses)
{
  for (UIPress *press in presses) {
    UIKey *const key = press.key;
    if (!key) {
      continue;
    }
    const auto it = _keyCodeToUnicharMap.find(key.keyCode);
    NSString *const characters = it != _keyCodeToUnicharMap.end() ? it->second : key.characters;
    if (characters.length) {
      _keysDown.try_emplace(key.keyCode, characters.UTF8String);
    }
  }
}

void KeyEventManagerImpl::onPressEnded(NSSet<UIPress *> *presses)
{
  for (UIPress *press in presses) {
    if (UIKey *const key = press.key) {
      _keysDown.erase(key.keyCode);
    }
  }
}

void KeyEventManagerImpl::clearKeysDown()
{
  _keysDown.clear();
}

bool KeyEventManagerImpl::isHardwareBackButtonPressed() const
{
  return NO;
}
} // diamond::client::input::apple
#endif
