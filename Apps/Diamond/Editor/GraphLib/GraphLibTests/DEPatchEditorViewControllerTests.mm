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

#import <EditorLib/DEPatchLibrary.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorTestInfra/DEPatchModel+TestUtils.h>
#import <EditorTestInfra/DERealBuiltinTestCase.h>
#import <GraphLib/DEPatchEditorViewController.h>
#import <Model/DECommonPatches.h>
#import <Model/DEConnectionModel.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortModel.h>

@interface DEPatchEditorViewController (TestExposure)

- (DEInsertionModel *)_createNewPortInPatchIfNecessary:(DEIdentifier)patch
                                        insertionModel:(DEInsertionModel *)insertionModel;

@end

@interface DEPatchEditorViewControllerTests : DERealBuiltinTestCase
@end

@implementation DEPatchEditorViewControllerTests

- (void)testCommandDragAddsOneOptionWhenLastOptionIsConnected
{
  DEPatchInstance *source = [self.patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter].instance;
  DEPatchInstance *picker = [self.patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeOptionPicker].instance;
  DEConnectionModel *connection = [[DEConnectionModel alloc] initWithFromPort:source.outputs.firstObject.identifier
                                                                    fromPatch:source.identifier
                                                                       toPort:picker.inputs.lastObject.identifier
                                                                      toPatch:picker.identifier];
  DERoot *root = [[DERoot _fakeRoot:@{}] modelWithSubpatches:@[ source, picker ]];
  root = [root modelWithConnections:@[ connection ]];

  DEPatchEditorViewController *controller =
    [[DEPatchEditorViewController alloc] initWithEditorInterface:nil
                                                          editor:nil
                                                        document:nil
                                                    patchLibrary:self.patchLibrary
                                                    styleLibrary:nil
                                                 resourceManager:nil
                                                  valueFormatter:nil
                                                  patchBackStack:nil
                                                  shortcutRouter:nil
                                               portValuesManager:nil
                                                 modelController:nil
                                              layerSearchManager:nil
                                   bannerContainerViewController:nil];
  [controller setCurrentContainer:root];
  DEInsertionModel *result = [controller _createNewPortInPatchIfNecessary:picker.identifier
                                                           insertionModel:[DEInsertionModel modelWithPatch:root]];
  DEPatchInstance *updated = [result.patch findPatchWithIdentifier:picker.identifier];
  XCTAssertEqual(updated.inputCountVariant, picker.inputCountVariant + 1);
  XCTAssertEqual(updated.inputs.firstObject.identifier, picker.inputs.firstObject.identifier);
}

@end
