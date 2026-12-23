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

#import <diamond/core/range.h>

using namespace diamond;

@interface RangeTests : XCTestCase

@end

@implementation RangeTests

- (void)testRangeEquality {
  Range r1(3, 10);
  Range r2;
  r2.location = 3;
  r2.length = 10;
  Range r3 = Range();
  XCTAssertTrue(r1 == r2);
  // Test commutativity
  XCTAssertTrue(r2 == r1);
  XCTAssertFalse(r1 == r3);
}

- (void)testEmptyRange {
  Range empty = Range();
  Range second(0, 0);
  Range third(3, 0);
  XCTAssertTrue(empty.isEmpty());
  XCTAssertTrue(second.isEmpty());
  XCTAssertTrue(third.isEmpty());
  // Test that even when location is not 0, the range is empty.
  XCTAssertFalse(second == third);
  XCTAssertTrue(empty == second);
}

- (void)testLocationInRange {
  Range r1 = Range();
  Range r2(3, 3);
  XCTAssertTrue(r2.locationLiesInRange(3));
  XCTAssertTrue(r2.locationLiesInRange(4));
  XCTAssertTrue(r2.locationLiesInRange(5));
  XCTAssertFalse(r2.locationLiesInRange(6));
  XCTAssertFalse(r2.locationLiesInRange(2));

  XCTAssertFalse(r1.locationLiesInRange(3));
  // Even 0 position should not lie in an empty range.
  XCTAssertFalse(r1.locationLiesInRange(0));
}

- (void)testIntersection {
  // Intersecting Equal ranges.
  Range r1(3, 3);
  Range r2(3, 3);
  XCTAssertTrue(r1.intersects(r2));
  Range i1 = intersectionRange(r1, r2);
  // Test commutativity the intersection of r1,r2 should be the same as r2,r1
  XCTAssertTrue(intersectionRange(r2, r1) == i1);
  XCTAssertTrue(i1 == r1);
  XCTAssertTrue(r2 == i1);

  // Not intersecting ranges.
  Range r3(0, 2);
  XCTAssertFalse(r1.intersects(r3));
  Range i2 = intersectionRange(r1, r3);
  XCTAssertTrue(intersectionRange(r3, r1) == i2);
  XCTAssertTrue(i2.isEmpty());

  // Intersection between and empty range.
  Range r4 = Range();
  XCTAssertFalse(r1.intersects(r4));
  Range i3 = intersectionRange(r1, r4);
  XCTAssertTrue(intersectionRange(r4, r1) == i3);
  XCTAssertTrue(i3.isEmpty());
}

- (void)testEmptyRangeInsideAnotherRangeDoesNotIntersect {
  const Range range(1, 5);
  const Range empty(3, 0);

  XCTAssertFalse(range.intersects(empty));
  XCTAssertFalse(empty.intersects(range));
  XCTAssertTrue(intersectionRange(range, empty) == Range());
  XCTAssertTrue(intersectionRange(empty, range) == Range());
  XCTAssertTrue(leftOuterRange(range, empty).isEmpty());
  XCTAssertTrue(leftOuterRange(empty, range).isEmpty());
  XCTAssertTrue(rightOuterRange(range, empty).isEmpty());
  XCTAssertTrue(rightOuterRange(empty, range).isEmpty());
}

- (void)testUnionRange {
  // Union of two contiguous ranges.
  Range r1(0, 3);
  Range r2(3, 3);
  Range u1 = unionRange(r1, r2);
  XCTAssertEqual(u1.length, 6);
  XCTAssertTrue(u1.locationLiesInRange(0));
  XCTAssertTrue(u1.locationLiesInRange(5));

  // Union of the same range should result in the same range.
  XCTAssertTrue(unionRange(r2, Range(3, 3)) == r2);

  // Union of two intersecting ranges.
  Range r3(2, 3);
  Range u2 = unionRange(r1, r3);
  XCTAssertEqual(u2.length, 5);
  XCTAssertTrue(u2.locationLiesInRange(0));
  XCTAssertTrue(u2.locationLiesInRange(4));
  XCTAssertFalse(u2.locationLiesInRange(5));

  // Test commutativity of the union
  XCTAssertTrue(unionRange(r3, r1) == u2);

  // Union of an empty range.
  Range empty(2, 0);
  XCTAssertTrue(unionRange(r1, empty) == r1);

  Range empty2 = Range();
  XCTAssertTrue(unionRange(empty, empty2).isEmpty());
}

- (void)testRightOuter {
  Range r1(3, 3);
  Range r2(6, 3);
  Range r3(5, 3);
  Range rx(6, 2);
  Range r4(0, 6);
  Range r5(0, 0);
  Range r6(3, 3);

  // This should be empty because ranges do not intersect.
  XCTAssertTrue(rightOuterRange(r1, r2) == Range());
  // Test commutativity.
  XCTAssertTrue(rightOuterRange(r2, r1).isEmpty());
  // This ranges intersect and the right left out part is rx
  XCTAssertTrue(rightOuterRange(r1, r3) == rx);
  // The order of the testing should give the same results.
  XCTAssertTrue(rightOuterRange(r3, r1) == rx);
  // Although r1 and r4 intersect, there is nothing on the right side, so it
  // should be empty
  XCTAssertTrue(r1.intersects(r4));
  XCTAssertTrue(rightOuterRange(r1, r4).isEmpty());
  // There's no intersection with an empty range so this should be empty too.
  XCTAssertTrue(rightOuterRange(r1, r5).isEmpty());

  // The same range does intersect but shouldn't be empty on both (left and
  // right side)
  XCTAssertTrue(r1.intersects(r6));
  XCTAssertTrue(rightOuterRange(r1, r6).isEmpty());
  XCTAssertTrue(leftOuterRange(r1, r6).isEmpty());
}

- (void)testLeftOuter {
  Range r1(3, 3);
  Range r2(0, 3);
  Range r3(5, 3);
  Range rx(3, 2);
  Range r4(3, 6);
  Range r5(0, 0);

  // This should be empty because ranges do not intersect.
  XCTAssertTrue(leftOuterRange(r1, r2) == Range());
  // Test commutativity.
  XCTAssertTrue(leftOuterRange(r2, r1).isEmpty());
  // This ranges intersect and the left part is rx
  XCTAssertTrue(leftOuterRange(r1, r3) == rx);
  // The order of the testing should give the same results.
  XCTAssertTrue(leftOuterRange(r3, r1) == rx);
  // Although r1 and r4 intersect, there is nothing on the left side, so it
  // should be empty
  XCTAssertTrue(r1.intersects(r4));
  XCTAssertTrue(leftOuterRange(r1, r4).isEmpty());
  // There's no intersection with an empty range so this should be empty too.
  XCTAssertTrue(leftOuterRange(r1, r5).isEmpty());
}

- (void)testClipRange {
  Range r1(3, 2);
  Range r2(2, 5);
  Range r3(4, 0);
  Range r4(3, 0);

  XCTAssert(clipRange(r1, 4) == Range(3, 1));
  XCTAssert(clipRange(r2, 4) == Range(2, 2));
  XCTAssert(clipRange(r3, 4) == Range(3, 0));
  XCTAssert(clipRange(r4, 4) == r4);
  XCTAssert(clipRange(r1, 0) == Range());
}

@end
