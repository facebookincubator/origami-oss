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

#pragma once

#import <TargetConditionals.h>

#if TARGET_OS_IPHONE

#import <map>

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import <DeviceClient/input/IPointerEventManager.h>
#import <diamond/foundation/PatchIndexPath.h>
#import <diamond/foundation/touch.h>

namespace diamond::client::apple {
/// Class that inherits from IPointerEventManager and is responsible for sending the touches information to the deviceClient. This class is purely an implementation meant for iOS.
class DVTouchEventManager : public diamond::client::input::IPointerEventManager {
public:
  ~DVTouchEventManager() override = default;

  std::optional<std::vector<diamond::engine::Touch>> dequeueNextTouches() override;

  void touchesBegan(NSSet<UITouch *> *_Nonnull touches);
  void touchesEnded(NSSet<UITouch *> *_Nonnull touches);
  void touchesMoved(NSSet<UITouch *> *_Nonnull touches);

  /// If the renderer has an offset we also need to account for this on the pointer event manager.
  void setOffset(const diamond::engine::Point &offset);

  /// If the renderer has some scaling applied it has to be accounted by the pointer event manager too.
  void setZoomScale(const diamond::engine::Float zoomScale);

private:
  std::map<diamond::engine::ID, double> touchIDToStartTime_;
  std::map<diamond::engine::ID, std::vector<diamond::engine::PatchIndexPath>> hitResultsForTouches_;
  std::deque<std::vector<engine::Touch>> touchEventInputBuffer_;
  engine::Float scaleFactor_ {1.0};
  engine::Point offset_ {engine::PointZero};

  void processTouchesForEngine_(NSSet<UITouch *> *_Nonnull touches);
  engine::Point touchLocation_(UITouch *_Nonnull touch);
};
} // namespace diamond::client::apple

#endif
