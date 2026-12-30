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

#import "DEInsertionModel.h"

#import <EditorRemodel/DEEditorFocus.h>
#import <Model/DEPatchModel.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DEInsertionModel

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
             deletedComponents:(nullable NSSet<NSString *> *)deletedComponents
{
  DEInsertionModel *im = [DEInsertionModel new];
  if (!im) {
    return nil;
  }

  im->_patch = (DEPatchContainer *)[patch copy];
  im->_values = [values copy] ?: @{};
  im->_focus = [focus copy];
  im->_resources = [resources copy];
  im->_canvasState = canvasState;
  im->_undoBehavior = undoBehavior;
  im->_componentConflictBehavior = componentConflictBehavior;
  im->_portValuesToRemove = [portValuesToRemove copy];
  im->_insertedComponents = [insertedComponents copy];
  im->_changedComponents = [changedComponents copy];
  im->_changedExternalComponents = [changedExternalComponents copy];
  im->_deletedComponents = [deletedComponents copy];

  return im;
}

+ (instancetype)modelWithPatch:(DEPatchModel *)patch
{
  return [self modelWithPatch:patch
                       values:nil
          focusAfterInsertion:nil
                    resources:nil
                  canvasState:DEIdentifierInvalid
                 undoBehavior:DEUndoBehaviorCreateUndoPoint
    componentConflictBehavior:DEComponentConflictBehaviorFail
           portValuesToRemove:nil
           insertedComponents:nil
            changedComponents:nil
    changedExternalComponents:nil
            deletedComponents:nil];
}

+ (instancetype)modelWithPatch:(DEPatchModel *)patch values:(NSDictionary<NSNumber *, DEValue *> *)values
{
  return [self modelWithPatch:patch
                       values:values
          focusAfterInsertion:nil
                    resources:nil
                  canvasState:DEIdentifierInvalid
                 undoBehavior:DEUndoBehaviorCreateUndoPoint
    componentConflictBehavior:DEComponentConflictBehaviorFail
           portValuesToRemove:nil
           insertedComponents:nil
            changedComponents:nil
    changedExternalComponents:nil
            deletedComponents:nil];
}

+ (instancetype)modelWithPatch:(DEPatchModel *)patch
                        values:(nullable NSDictionary<NSNumber *, DEValue *> *)values
           focusAfterInsertion:(nullable DEEditorFocus *)focus
{
  return [self modelWithPatch:patch
                       values:values
          focusAfterInsertion:focus
                    resources:nil
                  canvasState:DEIdentifierInvalid
                 undoBehavior:DEUndoBehaviorCreateUndoPoint
    componentConflictBehavior:DEComponentConflictBehaviorFail
           portValuesToRemove:nil
           insertedComponents:nil
            changedComponents:nil
    changedExternalComponents:nil
            deletedComponents:nil];
}

- (id)copyWithZone:(nullable NSZone *)zone
{
  return self;
}

- (BOOL)isEqualToInsertionModel:(DEInsertionModel *)other
{
  if (other == self) {
    return YES;
  }

  return other && ([_patch isEqual:other->_patch]) &&
    (_values == other->_values || [_values isEqualToDictionary:other->_values]) &&
    (_focus == other->_focus || [_focus isEqual:other->_focus]) &&
    (_resources == other->_resources || [_resources isEqualToArray:other->_resources]) &&
    (_portValuesToRemove == other->_portValuesToRemove ||
     [_portValuesToRemove isEqualToArray:other->_portValuesToRemove]) &&
    (_canvasState == other->_canvasState) && (_undoBehavior == other->_undoBehavior) &&
    (_componentConflictBehavior == other->_componentConflictBehavior) &&
    (_insertedComponents == other->_insertedComponents || [_insertedComponents isEqual:other->_insertedComponents]) &&
    (_changedComponents == other->_changedComponents || [_changedComponents isEqual:other->_changedComponents]) &&
    (_changedExternalComponents == other->_changedExternalComponents ||
     [_changedExternalComponents isEqual:other->_changedExternalComponents]) &&
    (_deletedComponents == other->_deletedComponents || [_deletedComponents isEqual:other->_deletedComponents]);
}

- (BOOL)isEqual:(id)object
{
  if (object == self) {
    return YES;
  }

  return [object isKindOfClass:self.class] && [self isEqualToInsertionModel:object];
}

- (NSUInteger)hash
{
  return _patch.hash ^ _values.hash ^ _focus.hash ^ _resources.hash ^ _undoBehavior ^ _portValuesToRemove.hash ^
    _insertedComponents.hash ^ _changedComponents.hash ^ _changedExternalComponents.hash ^ _deletedComponents.hash;
}

#pragma mark - Mutations

- (instancetype)insertionModelWithPatch:(DEPatchModel *)patch
{
  return [self.class modelWithPatch:patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithValues:(nullable NSDictionary<NSNumber *, DEValue *> *)values
{
  return [self.class modelWithPatch:self.patch
                             values:values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithFocus:(nullable DEEditorFocus *)focus
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithResources:(NSArray<DEResourceInfo *> *)resources
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithCanvasState:(DEIdentifier)canvasState
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithUndoBehavior:(DEUndoBehavior)undoBehavior
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithComponentConflictBehavior:(DEComponentConflictBehavior)componentConflictBehavior
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithPortValuesToRemove:(NSArray<NSNumber *> *)portValuesToRemove
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithInsertedComponents:
  (NSDictionary<NSString *, DEComponentAndValues *> *)insertedComponents
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithChangedComponents:(NSDictionary<NSString *, DEComponent *> *)changedComponents
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithChangedExternalComponents:
  (NSDictionary<NSString *, DEExternalComponent *> *)changedExternalComponents
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:self.focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:changedExternalComponents
                  deletedComponents:self.deletedComponents];
}

- (instancetype)insertionModelWithDeletedComponents:(NSSet<NSString *> *)deletedComponents focus:(DEEditorFocus *)focus
{
  return [self.class modelWithPatch:self.patch
                             values:self.values
                focusAfterInsertion:focus
                          resources:self.resources
                        canvasState:self.canvasState
                       undoBehavior:self.undoBehavior
          componentConflictBehavior:self.componentConflictBehavior
                 portValuesToRemove:self.portValuesToRemove
                 insertedComponents:self.insertedComponents
                  changedComponents:self.changedComponents
          changedExternalComponents:self.changedExternalComponents
                  deletedComponents:deletedComponents];
}

@end

NS_ASSUME_NONNULL_END
