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

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSArray <__covariant ObjectType>(DESelection)

// This takes an array of values, a current selection of values in that array, and a new value to select with
// modifier keys and determines what the new selection should be. This is useful for any list of items where
// you want the user to be able to curate a selection.
//
// NOTE: This assumes that the last value in the old selection is the item from which shift selections should
// start, so this is usually the last item selected (but if the last selection operation was a shift selection,
// then it will be the start of that shift selection, so subsequent shift selections will also use that start).
// This returns a selection that meets this criteria.
//
// This method is designed for modifing selection of contiguous elements, such as in the layer hierarchy
// It allows for shift based ranged select. A nil selectedObject clears the selection unless shift or command is held.

- (NSArray<ObjectType> *)de_modifiedContiguousSelectionBySelecting:(nullable ObjectType)selectedObject
                                                 afterOldSelection:(NSArray<ObjectType> *)oldSelection
                                                 withModifierFlags:(NSEventModifierFlags)modifierFlags;

// This method is designed for modifing selection of unordered elements, such as in the graph or canvas
// It doesn't allow for shift based ranged select as that doesn't make sense in these situations.
// Instead, command and shift are treated the same, unless ignoreCommand is YES in which case command
// will be treated as never pressed. A nil selectedObject clears the selection unless shift or command is held.

- (NSArray<ObjectType> *)de_modifiedUnorderedSelectionBySelecting:(nullable ObjectType)selectedObject
                                                afterOldSelection:(NSArray<ObjectType> *)oldSelection
                                                overrideSelection:(BOOL)overrideSelection
                                                withModifierFlags:(NSEventModifierFlags)modifierFlags
                                                    ignoreCommand:(BOOL)ignoreCommand;

// This takes an initial selection when drag selecting began. Based on the commandDragging and shiftDragging inputs
// this will return an array of what should be selected

- (NSArray<ObjectType> *)de_modifiedSelectionWithInitialSelection:(NSArray<ObjectType> *)initialSelection
                                                  commandDragging:(BOOL)commandDragging
                                                    shiftDragging:(BOOL)shiftDragging;
@end

NS_ASSUME_NONNULL_END
