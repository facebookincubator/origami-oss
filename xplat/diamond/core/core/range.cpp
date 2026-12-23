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

#include "range.h"

#include <algorithm>

namespace diamond {
bool Range::operator==(const Range& other) const {
  return location == other.location && length == other.length;
}

bool Range::isEmpty() const {
  return length == 0;
}

bool Range::locationLiesInRange(unsigned long loc) const {
  return loc - location < length;
}

unsigned long Range::maxRange() const {
  return length > 0 ? location + length : 0;
}

bool Range::intersects(const Range& other) const {
  Range tmp = intersectionRange(*this, other);
  return tmp.length > 0;
}

#pragma mark - Utility methods

Range intersectionRange(const Range& r1, const Range& r2) {
  const auto start = std::max(r1.location, r2.location);
  const auto end = std::min(r1.maxRange(), r2.maxRange());
  if (start >= end) {
    return {};
  }
  return {start, end - start};
}

Range leftOuterRange(const Range& r1, const Range& r2) {
  const auto overlap = intersectionRange(r1, r2);
  if (overlap.isEmpty()) {
    return {};
  }
  const auto start = std::min(r1.location, r2.location);
  return {start, overlap.location - start};
}

Range rightOuterRange(const Range& r1, const Range& r2) {
  const auto overlap = intersectionRange(r1, r2);
  if (overlap.isEmpty()) {
    return {};
  }
  const auto start = overlap.maxRange();
  const auto end = std::max(r1.maxRange(), r2.maxRange());
  return {start, end - start};
}

Range unionRange(const Range& r1, const Range& r2) {
  unsigned long max1 = r1.maxRange();
  unsigned long max2 = r2.maxRange();
  unsigned long maxMax = std::max(max1, max2);
  unsigned long minLocation =
      r1.location < r2.location ? r1.location : r2.location;
  return {minLocation, maxMax - minLocation};
}

Range clipRange(const Range& r1, const unsigned long length) {
  if (length == 0) {
    return {};
  }
  if (r1.isEmpty()) {
    if (r1.location < length) {
      return r1;
    } else {
      return {length - 1, 0};
    }
  }
  return intersectionRange(r1, Range(0, length));
}
} // namespace diamond
