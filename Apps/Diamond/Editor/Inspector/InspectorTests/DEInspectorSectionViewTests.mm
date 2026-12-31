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

#import <OCMock/OCMock.h>
#import <XCTest/XCTest.h>

#import <Inspector/DEInspectorRowProtocol.h>
#import <Inspector/DEInspectorRowStackView.h>
#import <Inspector/DEInspectorSectionView.h>

#pragma mark - Test Double

@interface _DETestInspectorRow : NSView <DEInspectorRow>
- (instancetype)initWithFrame:(NSRect)frame NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, assign) CGFloat requiredHeight;
@end

@implementation _DETestInspectorRow

- (instancetype)initWithFrame:(NSRect)frame
{
  return [super initWithFrame:frame];
}

@end

#pragma mark - Test Class

@interface DEInspectorSectionViewTests : XCTestCase
@end

@implementation DEInspectorSectionViewTests {
  DEInspectorSectionView *_sectionView;
  id _mockDelegate;
}

- (void)setUp
{
  [super setUp];
  _sectionView = [[DEInspectorSectionView alloc] init];
  _mockDelegate = OCMProtocolMock(@protocol(DEInspectorSectionViewDelegate));
  _sectionView.delegate = _mockDelegate;
}

- (void)tearDown
{
  [_mockDelegate stopMocking];
  _sectionView = nil;
  [super tearDown];
}

#pragma mark - sizeThatFits: Header/Expanded Combinations

- (void)testSizeThatFits_WhenCollapsedWithHeader_ReturnsHeaderHeight
{
  _sectionView.hasHeader = YES;
  _sectionView.expanded = NO;

  CGSize size = [_sectionView sizeThatFits:CGSizeZero];

  XCTAssertEqualWithAccuracy(size.height, 26.0, 0.001, @"Collapsed with header should return titleHeight (26)");
}

- (void)testSizeThatFits_WhenCollapsedWithoutHeader_ReturnsZeroHeight
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = NO;

  CGSize size = [_sectionView sizeThatFits:CGSizeZero];

  XCTAssertEqualWithAccuracy(size.height, 0.0, 0.001, @"Collapsed without header should be zero");
}

- (void)testSizeThatFits_WithoutRows_IsHeaderAndInsets
{
  _sectionView.hasHeader = YES;
  _sectionView.expanded = YES;

  XCTAssertEqual([_sectionView.stackView sizeThatFits:CGSizeZero].height, 0);
  XCTAssertEqualWithAccuracy([_sectionView sizeThatFits:CGSizeZero].height, 26.0 + 4.0 + 13.0, 0.001);
}

- (void)testSizeThatFits_WhenExpandedWithHeader_IncludesHeaderStackAndInsets
{
  _sectionView.hasHeader = YES;
  _sectionView.expanded = YES;

  CGSize size = [_sectionView sizeThatFits:CGSizeZero];

  CGFloat stackHeight = [_sectionView.stackView sizeThatFits:CGSizeZero].height;
  CGFloat expected = 26.0 + stackHeight + 4.0 + 13.0;
  XCTAssertEqualWithAccuracy(
    size.height, expected, 0.001, @"Expanded with header: header + stack + top inset + bottom inset");
}

- (void)testSizeThatFits_WhenExpandedWithoutHeader_IncludesStackAndInsetsOnly
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = YES;

  CGSize size = [_sectionView sizeThatFits:CGSizeZero];

  CGFloat stackHeight = [_sectionView.stackView sizeThatFits:CGSizeZero].height;
  CGFloat expected = stackHeight + 4.0 + 13.0;
  XCTAssertEqualWithAccuracy(size.height, expected, 0.001, @"Expanded without header: stack + insets only");
}

- (void)testSizeThatFits_CustomContentInsets_AffectsExpandedHeight
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = YES;
  _sectionView.contentInsets = NSEdgeInsetsMake(10, 0, 20, 0);

  CGSize size = [_sectionView sizeThatFits:CGSizeZero];

  CGFloat stackHeight = [_sectionView.stackView sizeThatFits:CGSizeZero].height;
  CGFloat expected = stackHeight + 10.0 + 20.0;
  XCTAssertEqualWithAccuracy(size.height, expected, 0.001, @"Custom top/bottom insets should be reflected");
}

#pragma mark - Layout stackView Visibility

- (void)testLayout_WhenCollapsed_StackViewIsHidden
{
  _sectionView.expanded = NO;
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  XCTAssertTrue(_sectionView.stackView.hidden, @"stackView should be hidden when collapsed");
}

- (void)testLayout_WhenExpanded_StackViewIsVisible
{
  _sectionView.expanded = YES;
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  XCTAssertFalse(_sectionView.stackView.hidden, @"stackView should be visible when expanded");
}

#pragma mark - Layout stackView Geometry

- (void)testLayout_WhenExpandedWithHeader_StackViewStartsBelowHeader
{
  _sectionView.hasHeader = YES;
  _sectionView.expanded = YES;
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  CGFloat expectedMinY = 26.0 + _sectionView.contentInsets.top;
  XCTAssertEqualWithAccuracy(CGRectGetMinY(_sectionView.stackView.frame),
                             expectedMinY,
                             0.001,
                             @"stackView should start below the header offset by top inset");
}

- (void)testLayout_WhenExpandedWithoutHeader_StackViewStartsAtTopInset
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = YES;
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  CGFloat expectedMinY = _sectionView.contentInsets.top;
  XCTAssertEqualWithAccuracy(CGRectGetMinY(_sectionView.stackView.frame),
                             expectedMinY,
                             0.001,
                             @"stackView should start at top inset when no header");
}

- (void)testLayout_WhenExpandedWithCustomInsets_StackViewWidthReflectsInsets
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = YES;
  _sectionView.contentInsets = NSEdgeInsetsMake(0, 15, 0, 25);
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  CGFloat expectedWidth = 200.0 - 15.0 - 25.0;
  XCTAssertEqualWithAccuracy(CGRectGetWidth(_sectionView.stackView.frame),
                             expectedWidth,
                             0.001,
                             @"stackView width should be bounds minus left/right insets");
}

#pragma mark - Layout Header Subview Management

- (void)testLayout_WhenHasHeaderNO_RemovesTitleViewFromHierarchy
{
  _sectionView.hasHeader = NO;
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  XCTAssertEqual(_sectionView.subviews.count, 1u, @"Only stackView should remain when hasHeader=NO");
}

- (void)testLayout_WhenHasHeaderYES_BothSubviewsPresent
{
  _sectionView.hasHeader = YES;
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  [_sectionView layout];

  XCTAssertEqual(_sectionView.subviews.count, 2u, @"Both titleView and stackView should be present");
}

- (void)testLayout_TogglingHasHeader_RestoresTitleView
{
  _sectionView.frame = NSMakeRect(0, 0, 200, 100);

  _sectionView.hasHeader = NO;
  [_sectionView layout];
  XCTAssertEqual(_sectionView.subviews.count, 1u, @"Precondition: titleView removed");

  _sectionView.hasHeader = YES;
  [_sectionView layout];
  XCTAssertEqual(_sectionView.subviews.count, 2u, @"titleView should be restored after toggling hasHeader back to YES");
}

#pragma mark - Delegate Callback

- (void)testOnArrowEvent_NotifiesDelegate
{
  OCMExpect([_mockDelegate onArrowClickInSection:_sectionView]);

  SEL selector = NSSelectorFromString(@"_onArrowEvent:");
  NSMethodSignature *sig = [_sectionView methodSignatureForSelector:selector];
  NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:sig];
  invocation.selector = selector;
  id nilSender = nil;
  [invocation setArgument:&nilSender atIndex:2];
  [invocation invokeWithTarget:_sectionView];

  OCMVerifyAll(_mockDelegate);
}

#pragma mark - addRow / setRows Observable Effects

- (void)testAddRow_IncreasesExpandedHeight
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = YES;

  _DETestInspectorRow *row1 = [[_DETestInspectorRow alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
  row1.requiredHeight = 30.0;
  [_sectionView addRow:row1];
  CGSize sizeWithOne = [_sectionView sizeThatFits:CGSizeZero];

  _DETestInspectorRow *row2 = [[_DETestInspectorRow alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
  row2.requiredHeight = 30.0;
  [_sectionView addRow:row2];
  CGSize sizeWithTwo = [_sectionView sizeThatFits:CGSizeZero];

  XCTAssertGreaterThan(sizeWithTwo.height, sizeWithOne.height, @"Adding a second row should increase expanded height");
}

- (void)testSetRows_ReplacesExistingRowsAndReducesHeight
{
  _sectionView.hasHeader = NO;
  _sectionView.expanded = YES;

  _DETestInspectorRow *row1 = [[_DETestInspectorRow alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
  row1.requiredHeight = 30.0;
  _DETestInspectorRow *row2 = [[_DETestInspectorRow alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
  row2.requiredHeight = 30.0;
  [_sectionView addRow:row1];
  [_sectionView addRow:row2];
  CGSize sizeWithTwo = [_sectionView sizeThatFits:CGSizeZero];

  _DETestInspectorRow *singleRow = [[_DETestInspectorRow alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
  singleRow.requiredHeight = 30.0;
  [_sectionView setRows:@[ singleRow ]];
  CGSize sizeWithOne = [_sectionView sizeThatFits:CGSizeZero];

  XCTAssertLessThan(sizeWithOne.height, sizeWithTwo.height, @"Replacing with fewer rows should reduce height");
}

@end
