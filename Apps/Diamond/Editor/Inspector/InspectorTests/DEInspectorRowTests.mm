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

#import <Inspector/DEInspectorRow.h>
#import <Inspector/DEInspectorRowContentDefaultLayout.h>
#import <Inspector/DEInspectorTextField.h>

@interface DEInspectorRowTests : XCTestCase
@end

@implementation DEInspectorRowTests {
  DEInspectorRow *_row;
  NSArray<DEInspectorTextField *> *_fields;
}

- (void)setUp
{
  [super setUp];
  _row = [[DEInspectorRow alloc] initWithLayoutType:DEInspectorRowLayoutTypeHorizontal];
  _row.contentLayout = [DEInspectorRowContentDefaultLayout new];
  _row.supportsPublishing = NO;
  _row.label = @"Portrait";
  _fields = @[
    [[DEInspectorTextField alloc] initWithFrame:CGRectZero],
    [[DEInspectorTextField alloc] initWithFrame:CGRectZero],
    [[DEInspectorTextField alloc] initWithFrame:CGRectZero],
    [[DEInspectorTextField alloc] initWithFrame:CGRectZero],
  ];
  _row.values = _fields;
  _row.frame = CGRectMake(0, 0, 300, 22);
}

/// The fields' widths, all together.
- (CGFloat)_fieldsWidth
{
  [_row layoutSubtreeIfNeeded];
  CGFloat width = 0;
  for (DEInspectorTextField *field in _fields) {
    width += field.frame.size.width;
  }
  return width;
}

- (void)testByDefaultTheLabelGrowsWithTheRowAndValuesKeepPublishButtonSpace
{
  XCTAssertTrue(_row.reservesPublishButtonSpace);
  XCTAssertFalse(_row.labelWidthIsFixed);
  // The label takes 35% of the row, and each value 15 points before it for its publish button.
  XCTAssertEqualWithAccuracy([self _fieldsWidth], 300 - 105 - 4 - 3 * 2 - 4 * 15, 4);
}

- (void)testAFixedLabelWidthAndNoPublishButtonSpaceGiveTheValuesTheRest
{
  _row.labelWidth = 60;
  _row.labelWidthIsFixed = YES;
  _row.reservesPublishButtonSpace = NO;
  // Each field starts a point into its share of the rest.
  XCTAssertEqualWithAccuracy([self _fieldsWidth], 4 * (std::floor((300 - 60 - 4 - 3 * 2) / 4.0) - 1), 1);

  // Values set later take the row's setting.
  _fields = @[ [[DEInspectorTextField alloc] initWithFrame:CGRectZero] ];
  _row.values = _fields;
  XCTAssertEqualWithAccuracy([self _fieldsWidth], 300 - 60 - 4, 2);
}

@end
