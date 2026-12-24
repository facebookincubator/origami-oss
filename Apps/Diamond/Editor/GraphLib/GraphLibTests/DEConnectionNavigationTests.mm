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

#import <OCMock/OCMock.h>
#import <XCTest/XCTest.h>

#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorTestInfra/DETestEditor.h>
#import <GraphLib/DEPatchEditorConnectionInterface.h>
#import <GraphLib/DEPatchEditorView.h>
#import <GraphLib/DEPatchEditorViewInterface.h>
#import <Model/DECommonPorts.h>
#import <Model/DEPatchModel+Search.h>

using namespace diamond::engine;

@interface DEConnectionNavigationTests : XCTestCase
@end

@implementation DEConnectionNavigationTests

- (void)testShiftArrowsCycleInputsConnectedToTheSameOutput
{
  const DEIdentifier source = DEIdentifierCreate();
  const DEIdentifier first = DEIdentifierCreate();
  const DEIdentifier second = DEIdentifierCreate();
  const DEIdentifier third = DEIdentifierCreate();
  const DEIdentifier other = DEIdentifierCreate();
  DTComposition composition = DTComposition()
                                .child(DTSplitter(Type::FLOAT, "Source", source))
                                .child(DTSplitter(Type::FLOAT, "First", first))
                                .child(DTSplitter(Type::FLOAT, "Second", second))
                                .child(DTSplitter(Type::FLOAT, "Third", third))
                                .child(DTSplitter(Type::FLOAT, "Other", other))
                                .connect({.from = {.patch = source, .tag = DESplitterPortTagResult},
                                          .to = {.patch = first, .tag = DESplitterPortTagInput}})
                                .connect({.from = {.patch = first, .tag = DESplitterPortTagResult},
                                          .to = {.patch = other, .tag = DESplitterPortTagInput}})
                                .connect({.from = {.patch = source, .tag = DESplitterPortTagResult},
                                          .to = {.patch = second, .tag = DESplitterPortTagInput}})
                                .connect({.from = {.patch = source, .tag = DESplitterPortTagResult},
                                          .to = {.patch = third, .tag = DESplitterPortTagInput}});

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:composition
                                                            settings:{.useRenderer = NO}
                                                                test:self
                                                               error:&error];
  XCTAssertNil(error);
  id editorInterface = OCMProtocolMock(@protocol(DEEditorControllerInterface));
  OCMStub([editorInterface editor]).andReturn(testEditor.editor);
  DEPatchEditorView *view =
    [[DEPatchEditorView alloc] initWithViewInterface:OCMProtocolMock(@protocol(DEPatchEditorViewInterface))
                                     editorInterface:editorInterface
                                 connectionInterface:OCMProtocolMock(@protocol(DEPatchEditorConnectionInterface))
                                     resourceManager:nil
                                      valueFormatter:nil
                                        patchLibrary:testEditor.patchLibrary
                                   portValuesManager:testEditor.modelController.portValuesManager];
  view.currentContainer = testEditor.editor.currentContainer;

  auto input = [&](DEIdentifier patch) {
    DEPortModel *port =
      [[view.currentContainer findPatchWithIdentifier:patch] findInputPortWithTag:DESplitterPortTagInput];
    return [DEEditorFocus graphPort:port.identifier onPatch:patch isInput:YES];
  };
  DEPortModel *output =
    [[view.currentContainer findPatchWithIdentifier:source] findOutputPortWithTag:DESplitterPortTagResult];
  DEEditorFocus *start = [DEEditorFocus graphPort:output.identifier onPatch:source isInput:NO];
  view.focus = start;
  [view moveRight:nil];
  XCTAssertEqualObjects(testEditor.editor.focus, input(first));

  for (DEIdentifier destination : {second, third, first}) {
    view.focus = testEditor.editor.focus;
    [view moveRightAndModifySelection:nil];
    XCTAssertEqualObjects(testEditor.editor.focus, input(destination));
  }

  view.focus = testEditor.editor.focus;
  [view moveLeftAndModifySelection:nil];
  XCTAssertEqualObjects(testEditor.editor.focus, input(third));
  view.focus = testEditor.editor.focus;
  [view moveLeft:nil];
  XCTAssertEqualObjects(testEditor.editor.focus, start);

  for (DEIdentifier destination : {source, other}) {
    testEditor.editor.focus = input(destination);
    view.focus = testEditor.editor.focus;
    [view moveRightAndModifySelection:nil];
    XCTAssertEqualObjects(testEditor.editor.focus, input(destination));
  }
}

@end
