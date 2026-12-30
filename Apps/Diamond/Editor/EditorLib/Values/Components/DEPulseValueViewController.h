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

#import <EditorLib/DEPortValueViewController.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEPulseValueViewController : DEPortValueViewController

D_INIT_AND_NEW_UNAVAILABLE
D_INIT_WITH_CODER_UNAVAILABLE
D_INIT_WITH_NIB_NAME_UNAVAILABLE

- (nullable instancetype)initWithPort:(nullable DEPortModel *)model
                           identifier:(DEIdentifier)identifier
                              isInput:(BOOL)isInput
                             location:(DEPortValueLocation)location
                           customSize:(std::optional<CGSize>)customSize
                         bindingModel:(nullable DEPortBindingModel *)bindingModel
                                style:(const DEPortValueComponentStylingAttributes &)style
                            component:(NSUInteger)component
                              editing:(BOOL)editing
                       editingSubport:(NSUInteger)editingSubport
                   currentContainerID:(DEIdentifier)currentContainerID
                      modelController:(nullable DEModelController *)modelController
                                 path:(DEComponentIndexPath *)path
                      resourceManager:(nullable DEResourceManager *)resourceManager
                       valueFormatter:(nullable DEValueFormatter *)valueFormatter
                  overrideHiddenValue:(BOOL)overrideHiddenValue
                  shouldOverrideValue:(BOOL)shouldOverrideValue
                        overrideValue:(nullable DEValue *)overrideValue NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
