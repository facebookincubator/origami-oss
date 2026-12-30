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

#import <Foundation/Foundation.h>

#import <EditorModel/DEComponentConflictBehavior.h>
#import <Model/DEIdentifier.h>

NS_ASSUME_NONNULL_BEGIN

@class DEComponent;
@class DEComponentAndValues;
@class DEEditorFocus;
@class DEExternalComponent;
@class DEPatchContainer;
@class DEPatchModel;
@class DEResourceInfo;
@class DEValue;

typedef NS_ENUM(NSUInteger, DEUndoBehavior) {
  /// This will create an undo group around this edit so it becomes one undo action from the user's perspective
  DEUndoBehaviorCreateUndoPoint = 0,
  /// This will be merged with whatever action is performed next
  DEUndoBehaviorCoalesceWithNextAction,
};

// Represents enough information to apply a mutation to the current graph model
@interface DEInsertionModel : NSObject <NSCopying>

/**
 * @param patch                     currentContainer with mutations applied (or in general an argument to updatePatch:)
 * @param values                    Values that must be set in the engine
 * @param focus                     What should be selected in the editor after performing this insertion?
 * @param resources                 The resources that should be added/updated before inserting/updating patches and values
 * @param canvasState               The canvas state to select (not focus) after an insertion model. Pass DEIdentifierInvalid to not change
 * @param undoBehavior              Defaults to "createUndoPoint"
 * @param componentConflictBehavior Defaults to "fail"
 * @param portValuesToRemove        ids from ports whose values should be deleted from the engine.
 */
+ (instancetype)modelWithPatch:(DEPatchModel *)patch
                        values:(nullable NSDictionary<NSNumber *, DEValue *> *)values
           focusAfterInsertion:(nullable DEEditorFocus *)focus
                     resources:(nullable NSArray<DEResourceInfo *> *)resources
                   canvasState:(DEIdentifier)canvasState
                  undoBehavior:(DEUndoBehavior)undoBehavior
     componentConflictBehavior:(DEComponentConflictBehavior)componentConflictBehavior
            portValuesToRemove:(nullable NSArray<NSNumber *> *)portValuesToRemove
            insertedComponents:(nullable NSDictionary<NSString *, DEComponentAndValues *> *)insertedComponents
             changedComponents:(nullable NSDictionary<NSString *, DEComponent *> *)changedComponents
     changedExternalComponents:(nullable NSDictionary<NSString *, DEExternalComponent *> *)changedExternalComponents
             deletedComponents:(nullable NSSet<NSString *> *)deletedComponents;

/**
 Convenience initializer for creating a simple insertion model with every other property empty/default.
 */
+ (instancetype)modelWithPatch:(DEPatchModel *)patch;

/**
 Convenience initializer for creating a simple insertion model with every other property empty/default.
 */
+ (instancetype)modelWithPatch:(DEPatchModel *)patch values:(NSDictionary<NSNumber *, DEValue *> *)values;

/**
 Convenience initializer for creating a simple insertion model with every other property empty/default.
 */
+ (instancetype)modelWithPatch:(DEPatchModel *)patch
                        values:(nullable NSDictionary<NSNumber *, DEValue *> *)values
           focusAfterInsertion:(nullable DEEditorFocus *)focus;

@property (nonatomic, readonly, copy) __kindof DEPatchContainer *patch;
@property (nullable, nonatomic, readonly, copy) NSDictionary<NSNumber *, DEValue *> *values;
@property (nullable, nonatomic, readonly, copy) NSArray<NSNumber *> *portValuesToRemove;
@property (nullable, nonatomic, readonly, copy) DEEditorFocus *focus;
@property (nullable, nonatomic, readonly, copy) NSArray<DEResourceInfo *> *resources;
@property (nonatomic, readonly, assign) DEIdentifier canvasState;
@property (nonatomic, readonly, assign) DEUndoBehavior undoBehavior;
@property (nonatomic, readonly, assign) DEComponentConflictBehavior componentConflictBehavior;
@property (nullable, nonatomic, readonly, copy) NSDictionary<NSString *, DEComponentAndValues *> *insertedComponents;
@property (nullable, nonatomic, readonly, copy) NSDictionary<NSString *, DEComponent *> *changedComponents;
@property (nullable, nonatomic, readonly, copy)
  NSDictionary<NSString *, DEExternalComponent *> *changedExternalComponents;
@property (nullable, nonatomic, readonly, copy) NSSet<NSString *> *deletedComponents;

#pragma mark - Mutations

- (instancetype)insertionModelWithPatch:(DEPatchModel *)patch;
- (instancetype)insertionModelWithValues:(nullable NSDictionary<NSNumber *, DEValue *> *)values;
- (instancetype)insertionModelWithFocus:(nullable DEEditorFocus *)focus;
- (instancetype)insertionModelWithResources:(NSArray<DEResourceInfo *> *)resources;
- (instancetype)insertionModelWithCanvasState:(DEIdentifier)canvasState;
- (instancetype)insertionModelWithUndoBehavior:(DEUndoBehavior)undoBehavior;
- (instancetype)insertionModelWithComponentConflictBehavior:(DEComponentConflictBehavior)componentConflictBehavior;
- (instancetype)insertionModelWithPortValuesToRemove:(NSArray<NSNumber *> *)portValuesToRemove;
- (instancetype)insertionModelWithInsertedComponents:
  (NSDictionary<NSString *, DEComponentAndValues *> *)insertedComponents;
- (instancetype)insertionModelWithChangedComponents:(NSDictionary<NSString *, DEComponent *> *)changedComponents;
- (instancetype)insertionModelWithChangedExternalComponents:
  (NSDictionary<NSString *, DEExternalComponent *> *)changedExternalComponents;
- (instancetype)insertionModelWithDeletedComponents:(NSSet<NSString *> *)deletedComponents focus:(DEEditorFocus *)focus;

#pragma mark - Misc

- (BOOL)isEqualToInsertionModel:(DEInsertionModel *)other;

@end

NS_ASSUME_NONNULL_END
