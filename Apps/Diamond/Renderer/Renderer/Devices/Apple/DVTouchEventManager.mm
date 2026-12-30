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

#import "DVTouchEventManager.h"

#import <EngineTypeAdapter/objc_interop.h>

#if TARGET_OS_IPHONE

namespace diamond::client::apple {
std::optional<std::vector<diamond::engine::Touch>> DVTouchEventManager::dequeueNextTouches()
{
  if (!touchEventInputBuffer_.empty()) {
    auto touches = folly::copy(touchEventInputBuffer_.front());
    touchEventInputBuffer_.pop_front();
    return touches;
  }

  return std::nullopt;
}

engine::Point DVTouchEventManager::touchLocation_(UITouch *_Nonnull touch)
{
  engine::Point point = diamond::fromCGPoint([touch locationInView:nil]);
  point = (point / scaleFactor_) - offset_;
  return point;
}

void DVTouchEventManager::processTouchesForEngine_(NSSet<UITouch *> *_Nonnull touches)
{
  NSArray<UITouch *> *orderedTouches =
    [[touches allObjects] sortedArrayUsingComparator:^NSComparisonResult(UITouch *obj1, UITouch *obj2) {
      double t1 = touchIDToStartTime_[obj1.hash];
      double t2 = touchIDToStartTime_[obj2.hash];
      if (t1 > t2) {
        return NSOrderedDescending;
      } else if (t1 == t2) {
        return NSOrderedSame;
      } else {
        return NSOrderedAscending;
      }
    }];
  std::vector<diamond::engine::Touch> abstractTouches;

  for (UITouch *touch in orderedTouches) {
    const engine::ID touchIdentifier = touch.hash;
    std::vector<diamond::engine::PatchIndexPath> layers = hitResultsForTouches_[touchIdentifier];
    const auto point = touchLocation_(touch);
    engine::Float touchForce = 1;
    if ([touch respondsToSelector:@selector(force)]) {
      touchForce = touch.force;
    }
    abstractTouches.push_back(touchForHitLayers_(layers, touchIdentifier, point, touchForce));
  }
  if (!abstractTouches.empty()) {
    touchEventInputBuffer_.push_back(abstractTouches);
  }
}

void DVTouchEventManager::touchesBegan(NSSet<UITouch *> *_Nonnull touches)
{
  for (UITouch *touch in touches) {
    const auto point = touchLocation_(touch);
    hitResultsForTouches_[touch.hash] = renderStateInspector_->hitLayerAndInteractiveAncestorsAtPoint(point);
    touchIDToStartTime_[touch.hash] = touch.timestamp;
  }
  processTouchesForEngine_(touches);
}

void DVTouchEventManager::touchesEnded(NSSet<UITouch *> *_Nonnull touches)
{
  for (UITouch *t in touches) {
    auto iter = touchIDToStartTime_.find(t.hash);
    touchIDToStartTime_.erase(iter);
    hitResultsForTouches_.erase(t.hash);
  }
  processTouchesForEngine_(touches);
}

void DVTouchEventManager::touchesMoved(NSSet<UITouch *> *_Nonnull touches)
{
  processTouchesForEngine_(touches);
}

void DVTouchEventManager::setOffset(const diamond::engine::Point &offset)
{
  offset_ = offset;
}

void DVTouchEventManager::setZoomScale(const diamond::engine::Float zoomScale)
{
  scaleFactor_ = zoomScale;
}
} // namespace diamond::client::apple

#endif
