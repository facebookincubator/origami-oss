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

#import "DEPatchModel+MutationsWithLibrary.h"

#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+UnsafeMutations.h>
#import <Model/DEPatchModel+Utils.h>
#import <Utils/NSArray+DAdditions.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DEPatchInstance (MutationsWithLibrary)

- (nullable instancetype)modelByChangingVariantType:(DEValueType)type
                                            subtype:(DEValueSubtype)subtype
                                  usingPatchLibrary:(nullable DEPatchLibrary *)patchLibrary
{
  // Find a prototype similar to the current one but with the desired type
  DEPatchLibraryMain *main = [patchLibrary variantPatchForPrototype:self.prototype
                                                       withPortType:type
                                                  preferPortSubtype:subtype];
  DEPatchInstance *newPatch;
  if (main) {
    newPatch = [main newUniqueInstance].instance;
    // Keep the old patch name and identifier
    newPatch = [newPatch modelByChangingName:self.name];
    newPatch = [newPatch unsafe_modelByChangingIdentifier:self.identifier];
    // Keep the old patch's number of ports
    NSInteger inputPortCount = [self variableInputPortCount];
    if (inputPortCount > 0) {
      newPatch = [newPatch modelByChangingInputPortCountTo:inputPortCount];
    }
    NSInteger outputPortCount = [self variableOutputPortCount];
    if (outputPortCount > 0) {
      newPatch = [newPatch modelByChangingOutputPortCountTo:outputPortCount];
    }
    // Apply editor data such as position data from old patch
    newPatch = [newPatch modelByApplyingEditorData:self.editorData];
  }
  return newPatch;
}

- (DELibraryInstance)modelByReplacingWithMain:(DEPatchLibraryMain *)main name:(nullable NSString *)name
{
  DELibraryInstance newPatch;
  if (main) {
    newPatch = [main newUniqueInstance];
    if (name) {
      newPatch.instance = [newPatch.instance modelByChangingName:name];
    }

    if (self.hasInputCountVariance && newPatch.instance.hasInputCountVariance) {
      const NSInteger inputPortCount = [self variableInputPortCount];
      if (inputPortCount != [newPatch.instance variableInputPortCount]) {
        newPatch.instance = [newPatch.instance modelByChangingInputPortCountTo:inputPortCount];
      }
    }
    if (self.hasOutputCountVariance && newPatch.instance.hasOutputCountVariance) {
      const NSInteger outputPortCount = [self variableOutputPortCount];
      if (outputPortCount != [newPatch.instance variableOutputPortCount]) {
        newPatch.instance = [newPatch.instance modelByChangingOutputPortCountTo:outputPortCount];
      }
    }

    // Apply editor data such as position data from old patch
    DEPatchEditorData *ed = self.editorData;
    ed = [ed withInputCountMin:newPatch.instance.editorData.inputCountMin];
    ed = [ed withInputCountMax:newPatch.instance.editorData.inputCountMax];
    ed = [ed withOutputCountMin:newPatch.instance.editorData.outputCountMin];
    ed = [ed withOutputCountMax:newPatch.instance.editorData.outputCountMax];
    newPatch.instance = [newPatch.instance modelByApplyingEditorData:ed];
  }
  return newPatch;
}

@end

NS_ASSUME_NONNULL_END
