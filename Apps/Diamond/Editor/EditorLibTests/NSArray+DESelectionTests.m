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

#import <DesktopUIUtils/NSArray+DESelection.h>
#import <Utils/NSArray+DAdditions.h>

@interface DESelectionTests : XCTestCase

@end

@implementation DESelectionTests

#pragma mark - Contiguous Tests

- (void)testContiguousSimpleSelection
{
  NSEventModifierFlags modifierFlags = 0;

  // No selection + select item => item selected.
  [self _assertContiguousSelecting:@1 previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // One item selected + select other item => other item selected.
  [self _assertContiguousSelecting:@2
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @2 ]
                 withModifierFlags:modifierFlags];

  // One item selected + reselect item => selection unchanged.
  [self _assertContiguousSelecting:@1
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @1 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select other item => other item selected.
  [self _assertContiguousSelecting:@9
                 previousSelection:@[ @1, @3, @4 ]
                 expectedSelection:@[ @9 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select one of them => selection unchanged.
  [self _assertContiguousSelecting:@3
                 previousSelection:@[ @1, @3, @4 ]
                 expectedSelection:@[ @3 ]
                 withModifierFlags:modifierFlags];

  // Multiple items select + select nothing => nothing selected.
  [self _assertContiguousSelecting:nil
                 previousSelection:@[ @1, @4 ]
                 expectedSelection:@[]
                 withModifierFlags:modifierFlags];
}

- (void)testContiguousShiftSelection
{
  NSEventModifierFlags modifierFlags = NSEventModifierFlagShift;

  // NOTE: Shift selection, should not change the last selected object, which is the last object in the selection.

  // No selection + select item => item selected.
  [self _assertContiguousSelecting:@1 previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // Selected item + reselect item => item selected.
  [self _assertContiguousSelecting:@1
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @1 ]
                 withModifierFlags:modifierFlags];

  // One item selected + select other item => range of [item, other item] selected.
  [self _assertContiguousSelecting:@3
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @3, @2, @1 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select other item outside those values => range of [last item, other item] selected.
  [self _assertContiguousSelecting:@7
                 previousSelection:@[ @1, @3, @4 ]
                 expectedSelection:@[ @7, @6, @5, @4 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select other item inside those values => range of [last item, other item] selected.
  [self _assertContiguousSelecting:@2
                 previousSelection:@[ @1, @4 ]
                 expectedSelection:@[ @2, @3, @4 ]
                 withModifierFlags:modifierFlags];

  // Multiple items select + select nothing => original selection.
  [self _assertContiguousSelecting:nil
                 previousSelection:@[ @1, @4 ]
                 expectedSelection:@[ @1, @4 ]
                 withModifierFlags:modifierFlags];
}

- (void)testContiguousCommandSelection
{
  NSEventModifierFlags modifierFlags = NSEventModifierFlagCommand;

  // No selection + select item => item selected.
  [self _assertContiguousSelecting:@1 previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // One item selected + reselect item => no selection.
  [self _assertContiguousSelecting:@1 previousSelection:@[ @1 ] expectedSelection:@[] withModifierFlags:modifierFlags];

  // One item selected + select other item => both items selected.
  [self _assertContiguousSelecting:@2
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @1, @2 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select other item => old selection + selected item.
  [self _assertContiguousSelecting:@7
                 previousSelection:@[ @1, @3, @4 ]
                 expectedSelection:@[ @1, @3, @4, @7 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + reselect item => old selection - selected item.
  [self _assertContiguousSelecting:@3
                 previousSelection:@[ @1, @3, @4 ]
                 expectedSelection:@[ @1, @4 ]
                 withModifierFlags:modifierFlags];

  // Multiple items select + select nothing => original selection.
  [self _assertContiguousSelecting:nil
                 previousSelection:@[ @1, @4 ]
                 expectedSelection:@[ @1, @4 ]
                 withModifierFlags:modifierFlags];
}

- (void)testContiguousShiftSelectionWithPatchAndLayersDoesNotDeselectThePatch
{
  NSEventModifierFlags modifierFlags = NSEventModifierFlagShift;

  // No selection + select item => item selected.
  [self _assertContiguousSelecting:@3
                 previousSelection:@[ @100, @1 ] // 100 == Patch identifier
                 expectedSelection:@[ @3, @2, @1, @100 ]
                 withModifierFlags:modifierFlags];
}

- (void)testContiguousCommandShiftSelection
{
  NSEventModifierFlags modifierFlags = NSEventModifierFlagCommand | NSEventModifierFlagShift;

  // No selection + select item => item selected.
  [self _assertContiguousSelecting:@1 previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // One item selected + select other item => Range of [item, other item] selected.
  [self _assertContiguousSelecting:@3
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @3, @2, @1 ]
                 withModifierFlags:modifierFlags];

  // One item selected + reselect item => item selected.
  [self _assertContiguousSelecting:@1
                 previousSelection:@[ @1 ]
                 expectedSelection:@[ @1 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select other item outside those values => old selection + range of [last item, other item].
  [self _assertContiguousSelecting:@6
                 previousSelection:@[ @1, @3, @4 ]
                 expectedSelection:@[ @1, @3, @6, @5, @4 ]
                 withModifierFlags:modifierFlags];

  // Multiple items selected + select other item inside those values => old selection + range of [last item, other item].
  [self _assertContiguousSelecting:@3
                 previousSelection:@[ @1, @5, @6 ]
                 expectedSelection:@[ @1, @3, @4, @5, @6 ]
                 withModifierFlags:modifierFlags];

  // Multiple items select + select nothing => original selection.
  [self _assertContiguousSelecting:nil
                 previousSelection:@[ @1, @4 ]
                 expectedSelection:@[ @1, @4 ]
                 withModifierFlags:modifierFlags];
}

- (void)testContiguousShiftSelectingNothingWithNoOldSelection
{
  [self _assertContiguousSelecting:nil
                 previousSelection:@[]
                 expectedSelection:@[]
                 withModifierFlags:NSEventModifierFlagShift];
}

- (void)testUnorderedSelectingNothingWithModifierKeepsSelection
{
  NSArray<NSNumber *> *selection = @[ @1 ];
  NSArray *withShift = [selection de_modifiedUnorderedSelectionBySelecting:nil
                                                         afterOldSelection:selection
                                                         overrideSelection:NO
                                                         withModifierFlags:NSEventModifierFlagShift
                                                             ignoreCommand:YES];
  NSArray *withCommand = [selection de_modifiedUnorderedSelectionBySelecting:nil
                                                           afterOldSelection:selection
                                                           overrideSelection:NO
                                                           withModifierFlags:NSEventModifierFlagCommand
                                                               ignoreCommand:NO];
  XCTAssertEqualObjects(withShift, selection);
  XCTAssertEqualObjects(withCommand, selection);
}

#pragma mark - Drag Tests

- (void)testDragSimpleSelection
{
  // Simple dragging should replace selection.
  NSEventModifierFlags modifierFlags = (NSEventModifierFlags)0;

  // No selection + select item => new item selected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // One item selected + select other item => new item selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1 ]
           expectedSelection:@[ @2 ]
           withModifierFlags:modifierFlags];

  // One item selected + reselect item => new item selected.
  [self _assertDragSelecting:@[ @1 ]
           previousSelection:@[ @1 ]
           expectedSelection:@[ @1 ]
           withModifierFlags:modifierFlags];

  // Two items selected + select one item => new item selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1, @2 ]
           expectedSelection:@[ @2 ]
           withModifierFlags:modifierFlags];

  // Item selected + select nothing => new item selected.
  [self _assertDragSelecting:@[] previousSelection:@[ @1 ] expectedSelection:@[] withModifierFlags:modifierFlags];
}

- (void)testDragShiftSelection
{
  // Shift dragging should toggle items in previous selection.
  NSEventModifierFlags modifierFlags = NSEventModifierFlagShift;

  // No selection + select item => item selected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // One item selected + select other item => those two items selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1 ]
           expectedSelection:@[ @1, @2 ]
           withModifierFlags:modifierFlags];

  // One item selected + reselect item => item deselected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[ @1 ] expectedSelection:@[] withModifierFlags:modifierFlags];

  // Two items selected + select one item => other item still selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1, @2 ]
           expectedSelection:@[ @1 ]
           withModifierFlags:modifierFlags];

  // Item selected + select nothing => item still selected.
  [self _assertDragSelecting:@[] previousSelection:@[ @1 ] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];
}

- (void)testDragCommandSelection
{
  // Command dragging should remove items from previous selection.
  NSEventModifierFlags modifierFlags = NSEventModifierFlagCommand;

  // No selection + select item => nothing still selected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[] expectedSelection:@[] withModifierFlags:modifierFlags];

  // One item selected + select other item => original item still selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1 ]
           expectedSelection:@[ @1 ]
           withModifierFlags:modifierFlags];

  // One item selected + reselect item => item deselected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[ @1 ] expectedSelection:@[] withModifierFlags:modifierFlags];

  // Two items selected + select one item => other item still selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1, @2 ]
           expectedSelection:@[ @1 ]
           withModifierFlags:modifierFlags];

  // Item selected + select nothing => item still selected.
  [self _assertDragSelecting:@[] previousSelection:@[ @1 ] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];
}

- (void)testDragCommandShiftSelection
{
  // Command+Shift dragging should be the same as Shift dragging, toggling items.
  NSEventModifierFlags modifierFlags = NSEventModifierFlagCommand | NSEventModifierFlagShift;

  // No selection + select item => item selected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];

  // One item selected + select other item => those two items selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1 ]
           expectedSelection:@[ @1, @2 ]
           withModifierFlags:modifierFlags];

  // One item selected + reselect item => item deselected.
  [self _assertDragSelecting:@[ @1 ] previousSelection:@[ @1 ] expectedSelection:@[] withModifierFlags:modifierFlags];

  // Two items selected + select one item => other item still selected.
  [self _assertDragSelecting:@[ @2 ]
           previousSelection:@[ @1, @2 ]
           expectedSelection:@[ @1 ]
           withModifierFlags:modifierFlags];

  // Item selected + select nothing => item still selected.
  [self _assertDragSelecting:@[] previousSelection:@[ @1 ] expectedSelection:@[ @1 ] withModifierFlags:modifierFlags];
}

#pragma mark - Helpers

- (void)_assertContiguousSelecting:(id)selectedObject
                 previousSelection:(NSArray<id> *)previousSelection
                 expectedSelection:(NSArray<id> *)expectedSelection
                 withModifierFlags:(NSEventModifierFlags)modifierFlags
{
  NSArray<id> *array = @[ @1, @2, @3, @4, @5, @6, @7, @8, @9, @10 ];
  NSArray<id> *actualSelection = [array de_modifiedContiguousSelectionBySelecting:selectedObject
                                                                afterOldSelection:previousSelection
                                                                withModifierFlags:modifierFlags];

  XCTAssertEqualObjects(actualSelection, expectedSelection, @"Selection does not match expected selection");
}

- (void)_assertDragSelecting:(NSArray<id> *)dragSelection
           previousSelection:(NSArray<id> *)previousSelection
           expectedSelection:(NSArray<id> *)expectedSelection
           withModifierFlags:(NSEventModifierFlags)modifierFlags
{
  BOOL commandDragging = (modifierFlags & NSEventModifierFlagCommand) != 0;
  BOOL shiftDragging = (modifierFlags & NSEventModifierFlagShift) != 0;
  NSArray<id> *actualSelection = [dragSelection de_modifiedSelectionWithInitialSelection:previousSelection
                                                                         commandDragging:commandDragging
                                                                           shiftDragging:shiftDragging];
  XCTAssertEqualObjects(actualSelection, expectedSelection, @"Selection does not match expected selection");
}

@end
