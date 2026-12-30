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

#ifndef DE_DEPatchEditorInsertionInterface_h
#define DE_DEPatchEditorInsertionInterface_h

#import <Foundation/Foundation.h>

#import <EditorLib/DEPatchEditorInsertionContext.h>

@class DEInsertionModel;

NS_ASSUME_NONNULL_BEGIN

/**
 Defines the main API that insertion controllers can use to communicate back with the patch editor
 */
@protocol DEPatchEditorInsertionInterface <NSObject>

#pragma mark - Properties

/**
 If a controller wants to provide variants during insertion, it should keep track of this before insertion
 and use it as the default state for additional insertions. It is nil when there is no current container.
 */
@property (nullable, nonatomic, readonly) DEInsertionModel *currentContainerInsertionModel;

/**
 Helper object to access some other properties used during insertion. Most of these will be used
 during the final insertion model generation. It is nil until the surface has current editor state.
 */
@property (nullable, nonatomic, readonly) DEPatchEditorInsertionContext *insertionContext;

#pragma mark - Patch Insertion API
/**
 If an insertion controller wants to change what's being inserted, it can call this to update the patch editor state.
 This is useful if the insertion controller provides additional UI for picking variants etc.
 This will trigger the -currentInsertionState:insertionPosition: method of DEPatchInsertionController to be invoked
 to get an updated insertion model.
 */
- (void)updateInsertionModel;

/**
 This API allows an insertion controller to get the specific patch positions after auto layout has run so they can be used for the final insertion.
 This allows patches to be inserted exactly where the preview was.
 */
- (NSDictionary<NSNumber *, NSValue * /* CGPoint */> *)positionsOfInsertedPatchesWithIdentifiers:
  (NSArray<NSNumber *> *)identifiers;

@end

NS_ASSUME_NONNULL_END
#endif // DE_DEPatchEditorInsertionInterface_h
