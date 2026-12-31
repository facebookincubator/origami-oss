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

#import "DEInspectorRowStackView.h"

#import <Inspector/DEInspectorRowProtocol.h>

#import "DEInspectorRow.h"

@implementation DEInspectorRowStackView {
  NSMutableArray<NSView<DEInspectorRow> *> *_rows;
}

- (instancetype)init
{
  self = [super initWithFrame:CGRectZero];
  if (!self) {
    return nil;
  }

  _rows = [NSMutableArray new];
  _minRowHeight = 18;
  return self;
}

#pragma mark - Properties

- (NSArray<NSView<DEInspectorRow> *> *)rows
{
  return _rows;
}

- (void)setMinRowHeight:(CGFloat)minRowHeight
{
  if (_minRowHeight != minRowHeight) {
    _minRowHeight = minRowHeight;
    [self setNeedsLayout:YES];
  }
}

#pragma mark - Layout & Display

static const CGFloat padding = 6;

- (CGSize)sizeThatFits:(CGSize)size
{
  CGFloat rowHeight = 0;
  for (DEInspectorRow *row in _rows) {
    rowHeight += MAX(row.requiredHeight, _minRowHeight);
  }
  // Padding goes between rows; none without rows (count - 1 would wrap around).
  const CGFloat paddingCount = _rows.count > 0 ? (CGFloat)(_rows.count - 1) : 0;
  return {.width = 0, .height = (rowHeight + paddingCount * padding)};
}

- (void)layout
{
  [super layout];

  const CGRect bounds = self.bounds;

  CGRect rowFrame = {.origin = bounds.origin, .size = {CGRectGetWidth(bounds), 0}};
  for (DEInspectorRow *row in _rows) {
    rowFrame.size.height = MAX(row.requiredHeight, _minRowHeight);
    row.frame = rowFrame;
    rowFrame.origin.y = CGRectGetMaxY(rowFrame) + padding;
  }
}

#pragma mark -

- (void)addRow:(DEInspectorRow *)row
{
  [_rows addObject:row];
  [self addSubview:row];
  [self setNeedsLayout:YES];
}

- (void)removeRow:(NSView<DEInspectorRow> *)row
{
  [_rows removeObject:row];
  [row removeFromSuperview];
  [self setNeedsLayout:YES];
}

- (void)setRows:(NSArray<NSView<DEInspectorRow> *> *)rows
{
  if ([rows isEqualToArray:_rows]) {
    return;
  }
  _rows = [rows mutableCopy];
  [self setSubviews:_rows];
  [self setNeedsLayout:YES];
}

@end
