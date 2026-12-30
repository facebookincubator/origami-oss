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

#include <TargetConditionals.h>

#include <Foundation/Foundation.h>

#if TARGET_OS_IPHONE
#pragma once
#include <map>
#include <set>

#include <UIKit/UIKit.h>

#include <DeviceClient/input/IKeyEventManager.h>

namespace diamond::client::input::apple {
class KeyEventManagerImpl final : public IKeyEventManager {
public:
  explicit KeyEventManagerImpl();
  std::optional<std::vector<std::string>> dequeueNextKeysDown() override;
  void onPressBegan(NSSet<UIPress *> *_Nonnull presses);
  void onPressEnded(NSSet<UIPress *> *_Nonnull presses);
  bool isHardwareBackButtonPressed() const override;

private:
  NSString *_Nullable keyStringForPress(UIPress *_Nonnull const press);
  NSMutableArray<NSString *> *_Nonnull _queue;
  std::map<UIKeyboardHIDUsage, NSString *> _keyCodeToUnicharMap = {
    {UIKeyboardHIDUsageKeyboardDeleteOrBackspace, @"\u007f"},
    {UIKeyboardHIDUsageKeyboardRightArrow, @"\uF703"},
    {UIKeyboardHIDUsageKeyboardLeftArrow, @"\uF702"},
    {UIKeyboardHIDUsageKeyboardDownArrow, @"\uF701"},
    {UIKeyboardHIDUsageKeyboardUpArrow, @"\uF700"}};
};
} // namespace diamond::client::input::apple
#endif
