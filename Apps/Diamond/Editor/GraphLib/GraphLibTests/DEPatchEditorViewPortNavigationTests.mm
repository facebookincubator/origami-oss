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
#import <GraphLib/DEPatchEditorView.h>
#import <Model/DEPatchModel+Search.h>

using namespace diamond::engine;

@interface DEPatchEditorViewPortNavigationTests : XCTestCase
@end

@implementation DEPatchEditorViewPortNavigationTests

- (void)testArrowKeysSkipHiddenInputs
{
  const DEIdentifier patchID = DEIdentifierCreate();
  const DEIdentifier receiverID = DEIdentifierCreate();
  DTComposition composition =
    DTComposition()
      .child(DTBuiltinPatch(Type::UNSTRUCTURED, "Network Request", "builtin.network.request", patchID))
      .child(DTWirelessReceiverPatch(Type::FLOAT, "Receiver", receiverID));
  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:composition
                                                            settings:{.useRenderer = NO}
                                                                test:self
                                                               error:&error];
  XCTAssertNil(error);
  id editorInterface = OCMProtocolMock(@protocol(DEEditorControllerInterface));
  OCMStub([editorInterface editor]).andReturn(testEditor.editor);
  DEPatchEditorView *view =
    [[DEPatchEditorView alloc] initWithViewInterface:nil
                                     editorInterface:editorInterface
                                 connectionInterface:nil
                                     resourceManager:nil
                                      valueFormatter:nil
                                        patchLibrary:testEditor.patchLibrary
                                   portValuesManager:testEditor.modelController.portValuesManager];
  view.currentContainer = testEditor.editor.currentContainer;

  DEPatchInstance *patch = [view.currentContainer findPatchWithIdentifier:patchID];
  DEPortModel *request = [patch findInputPortWithName:@"Request"];
  DEPortModel *timeout = [patch findInputPortWithName:@"Disable Timeout"];
  DEPortModel *url = [patch findInputPortWithName:@"URL"];
  // The hidden "Expect GraphQL Stream" input sits between Disable Timeout and Request.
  view.focus = [DEEditorFocus graphPort:request.identifier onPatch:patchID isInput:YES];
  [view moveUp:nil];
  XCTAssertEqual(testEditor.editor.focus.selectedPort, timeout.identifier);
  view.focus = [DEEditorFocus graphPort:request.identifier onPatch:patchID isInput:YES];
  [view moveDown:nil];
  XCTAssertEqual(testEditor.editor.focus.selectedPort, url.identifier);

  // A wireless receiver has no visible input.
  testEditor.editor.focus = [DEEditorFocus graphPatch:receiverID];
  view.focus = testEditor.editor.focus;
  [view moveLeft:nil];
  XCTAssertEqualObjects(testEditor.editor.focus, [DEEditorFocus graphPatch:receiverID]);
}

@end
