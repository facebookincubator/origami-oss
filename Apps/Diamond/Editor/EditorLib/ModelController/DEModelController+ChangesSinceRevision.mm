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

#import "DEModelController+ChangesSinceRevision.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DECompositionChange.h>
#import <EditorLib/DECompositionChangeLog.h>
#import <EditorLib/DEPortValueChange.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEValue.h>
#import <Model/DIdentifierMutableDictionary.h>
#import <Model/NSNumber+DEIdentifier.h>

NS_ASSUME_NONNULL_BEGIN

/**
 The document just before the changes after a revision: the composition at the revision (from the oldest change after it)
 and, for every port changed since, its value at the revision (from its oldest change; NSNull for a port without a value).
 */
struct DEStateBeforeChanges {
  DEComposition *_Nullable composition = nil;
  NSDictionary<NSNumber *, id> *portValuesBefore = @{};
};

@implementation DEModelController (ChangesSinceRevision)

- (DECompositionChangesSinceRevision *)changesSinceRevision:(uint64_t)revision
{
  DEReportMustFixIfNotMainThread();

  DECompositionChangeLog *const changeLog = self.changeLog;
  const uint64_t currentRevision = changeLog.revision;
  if (revision == currentRevision) {
    return [DECompositionChangesSinceRevision upToDateAtRevision:currentRevision];
  }
  if (![changeLog coversRevision:revision]) {
    return [DECompositionChangesSinceRevision resyncRequiredAtRevision:currentRevision];
  }

  const DEStateBeforeChanges stateBeforeChanges = [self _stateBeforeChangesAfterRevision:revision];
  DEComposition *const compositionAtRevision = stateBeforeChanges.composition;
  DEComposition *const currentComposition = self.composition;
  if (!compositionAtRevision || !currentComposition) {
    return [DECompositionChangesSinceRevision resyncRequiredAtRevision:currentRevision];
  }
  NSDictionary<NSNumber *, id> *const valuesAtRevision = stateBeforeChanges.portValuesBefore;

  DIdentifierDictionary<DEValue *> *const currentValues = self.portValuesManager.staticPortValues;
  NSMutableArray<DEPortValueChange *> *const portValueChanges = [NSMutableArray array];
  for (NSNumber *portID in [valuesAtRevision.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
    DEValue *const valueBefore = valuesAtRevision[portID] == [NSNull null] ? nil : valuesAtRevision[portID];
    DEValue *const valueAfter = [currentValues objectForIdentifier:portID.deIdentifierValue];
    if (valueBefore == valueAfter || [valueBefore isEqualToDEValue:valueAfter]) {
      continue;
    }
    [portValueChanges addObject:[[DEPortValueChange alloc] initWithPortID:portID.deIdentifierValue
                                                              valueBefore:valueBefore
                                                               valueAfter:valueAfter]];
  }

  return [DECompositionChangesSinceRevision
    changesFromRevision:revision
             toRevision:currentRevision
        compositionDiff:[DECompositionDiff diffChangesFromComposition:compositionAtRevision
                                                        toComposition:currentComposition]
       portValueChanges:portValueChanges];
}

- (nullable DEDocumentStateAtRevision *)documentStateAtRevision:(uint64_t)revision
{
  DEReportMustFixIfNotMainThread();

  DECompositionChangeLog *const changeLog = self.changeLog;
  if (revision == changeLog.revision) {
    DEComposition *const composition = self.composition;
    if (!composition) {
      return nil;
    }
    return [[DEDocumentStateAtRevision alloc] initWithRevision:revision
                                                   composition:composition
                                              staticPortValues:self.portValuesManager.staticPortValues
                                                changedPortIDs:[NSSet set]];
  }
  if (![changeLog coversRevision:revision]) {
    return nil;
  }
  const DEStateBeforeChanges stateBeforeChanges = [self _stateBeforeChangesAfterRevision:revision];
  DEComposition *const compositionAtRevision = stateBeforeChanges.composition;
  if (!compositionAtRevision) {
    return nil;
  }
  NSDictionary<NSNumber *, id> *const changedValues = stateBeforeChanges.portValuesBefore;
  DIdentifierMutableDictionary<DEValue *> *const values =
    [DIdentifierMutableDictionary mutableCopyOf:self.portValuesManager.staticPortValues];
  [changedValues enumerateKeysAndObjectsUsingBlock:^(NSNumber *portID, id value, BOOL *stop) {
    [values setObject:value == [NSNull null] ? nil : value forIdentifier:portID.deIdentifierValue];
  }];
  return [[DEDocumentStateAtRevision alloc] initWithRevision:revision
                                                 composition:compositionAtRevision
                                            staticPortValues:[values immutableCopy]
                                              changedPortIDs:[NSSet setWithArray:changedValues.allKeys]];
}

#pragma mark - Private

- (DEStateBeforeChanges)_stateBeforeChangesAfterRevision:(uint64_t)revision
{
  DEStateBeforeChanges state;
  NSMutableDictionary<NSNumber *, id> *const portValuesBefore = [NSMutableDictionary dictionary];
  for (DECompositionChange *change in self.changeLog.changes) {
    if (change.toRevision <= revision) {
      continue;
    }
    state.composition = state.composition ?: change.compositionBefore;
    for (NSNumber *portID in change.changedPortIDs) {
      if (!portValuesBefore[portID]) {
        portValuesBefore[portID] = change.portValuesBefore[portID] ?: [NSNull null];
      }
    }
  }
  state.portValuesBefore = portValuesBefore;
  return state;
}

@end

NS_ASSUME_NONNULL_END
