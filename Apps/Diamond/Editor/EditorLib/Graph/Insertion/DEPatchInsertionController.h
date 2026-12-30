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

#ifndef DE_DEPatchInsertionController_h
#define DE_DEPatchInsertionController_h

#import <Foundation/Foundation.h>

#import <EditorLib/DEPatchInsertionState.h>
#import <EditorUtils/DEPatchInsertionInterface.h>

#import "DEPatchEditorInsertionInterface.h"

@protocol DEPatchPickerSectionSelectionState;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, DEPatchInsertionBehavior) {
  /// Default, the patch editor decides when insertion is done (e.g. the picker closed)
  DEPatchInsertionBehaviorEditorDriven,
  /// This delegates insertion completion to the insertion controller itself (insertion can always be cancelled by outside events)
  DEPatchInsertionBehaviorControllerDriven,
};

typedef NS_ENUM(NSUInteger, DEPatchInsertionPosition) {
  /// Default, will insert the new patches left -> right starting at the center of the patch editor.
  /// If the insertion controller provides a view, then the views center will be positioned at the patch editor center
  DEPatchInsertionPositionCentered,
  /// Positions insertion at the last mouse position before insertion occurred.
  DEPatchInsertionPositionAtMousePosition,
};

/**
 Represents a way to handle insertion of patch(es) into the current container.
 This allows us to write insertion controllers for more complex insertion (e.g. chains of patches at a time)
 */
@protocol DEPatchInsertionController <NSObject>

@property (nonatomic, readonly) DEPatchInsertionBehavior insertionBehavior;
@property (nonatomic, readonly) DEPatchInsertionPosition insertionPosition;

/**
 This method will be called to configure the controller before insertion. The controller should grab properties it needs off of
 patchEditorInterface (and can optionally hold onto this for later API access).
 */
- (void)prepareForInsertionWithPatchEditorInterface:(id<DEPatchEditorInsertionInterface>)patchEditorInterface;

/**
 This will be called whenever information for this insertion controller is changed from the picker. The insertion controller
 should know the concrete type of the selectionState model. We use this to determine what insertion controller to initially use
 whenver the picker first makes a selection. See DEPatchInsertionControllerForSelectionState for where this mapping occurs.
 */
- (void)updateSelectionState:(id<DEPatchPickerSectionSelectionState>)selectionState;

/**
 This is called periodically to update the patch editor views with the correct insertion state. It can be cached internally if it doesn't need to change and just returned here.
 Returns nil if there is no model to preview or commit.
 */
- (nullable DEPatchInsertionState *)currentInsertionState:(id<DEPatchEditorInsertionInterface>)patchEditorInterface
                                        insertionPosition:(CGPoint)insertionPoint;

/**
 This will be called right before the final call to -currentInsertionState to get the state we will use for committing the insertion
 */
- (void)insertionWillBeCommitted;

/**
 Will be called with the result of -currentInsertionState:insertionPoint: to perform the actual insertion logic via the insertionInterface.
 Other logic such as undo/redo supports are handled outside of this method, so this should just purely perform the insertion(s).
 */
- (void)commitInsertionWithState:(DEPatchInsertionState *)state
              insertionInterface:(id<DEPatchInsertionInterface>)insertionInterface;

/**
 Called if the insertion is cancelled from some outside event (e.g. the current container changed)
 */
- (void)insertionWasCancelled;

/**
 Called always to allow the controller a chance to cleanup any state before being deallocated.
 In the case of cancellation, -insertionWasCancelled will be called and then -insertionFinished
 */
- (void)insertionFinished;

@end

NS_ASSUME_NONNULL_END
#endif // DE_DEPatchInsertionController_h
