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

#import "DEMCPContainerRead.h"

#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchTypeVarianceManager.h>
#import <EditorMCP/DEMCPContainerReader.h>
#import <EditorMCP/DEMCPValueEncoder.h>
#import <Model/DEPatchModel.h>

NS_ASSUME_NONNULL_BEGIN

NSDictionary<NSString *, id> *DEMCPReadContainer(DEPatchContainer *container,
                                                 BOOL external,
                                                 id<DEMCPIdentifierNames> identifierNames,
                                                 NSDictionary<NSNumber *, DEValue *> *staticPortValues,
                                                 DECommentMembership *_Nullable commentMembership,
                                                 DEModelController *modelController)
{
  DEMCPValueEncoder *const valueEncoder =
    [[DEMCPValueEncoder alloc] initWithIdentifierRegistry:identifierNames
                                         resourceRegistry:[modelController compactIdentifierRegistryForResources]
                                          resourceManager:modelController.resourceManager];
  DEMCPContainerReader *const reader =
    [[DEMCPContainerReader alloc] initWithContainer:container
                                   staticPortValues:staticPortValues
                                 identifierRegistry:identifierNames
                                       valueEncoder:valueEncoder
                                  commentMembership:commentMembership
                               typeVarianceResolver:modelController.typeVarianceManager];
  NSMutableDictionary<NSString *, id> *const result = [NSMutableDictionary dictionary];
  if ([container isKindOfClass:[DEComponent class]]) {
    result[@"component"] = container.prototype;
    result[@"name"] = container.name;
    [result addEntriesFromDictionary:[reader interface]];
    if (external) {
      result[@"external"] = @YES;
      result[@"editable"] = @NO;
    }
  } else {
    result[@"component"] = @"root";
  }
  result[@"patches"] = [reader patches];
  result[@"layers"] = [reader layers];
  result[@"comments"] = [reader comments];
  return result;
}

NS_ASSUME_NONNULL_END
