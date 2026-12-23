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

#import <EditorLib/DEPatchLibrary.h>
#import <EditorTestInfra/DERealBuiltinTestCase.h>
#import <GraphLib/DEDefaultPatchView.h>
#import <GraphLib/DEPatchEditorView.h>
#import <GraphLib/DEPatchEditorViewController.h>
#import <Model/DECommonPatches.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPortModel.h>

@interface DEPatchEditorViewController (ConnectionDraggingTests) <DEEditorConnectionSource>
@end

@interface DEGraphConnectionDraggingTests : DERealBuiltinTestCase
@end

@implementation DEGraphConnectionDraggingTests

- (void)testLeavingPatchAfterShiftDropKeepsNewInput
{
  [self checkLeavingPatchAfterDrop:YES];
}

- (void)testLeavingPatchWithoutDroppingRemovesTemporaryInput
{
  [self checkLeavingPatchAfterDrop:NO];
}

- (void)checkLeavingPatchAfterDrop:(BOOL)didDrop
{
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
  XCTAssertNotNil(controller.view);
  DEPatchEditorView *editorView = controller.patchEditorView;
  DEPatchInstance *add = [self.patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeAdd].instance;
  add = [add modelByChangingInputPortCountTo:2];
  id delegate = OCMProtocolMock(@protocol(DEPatchViewDelegate));
  DEDefaultPatchView *patchView = [[DEDefaultPatchView alloc] initWithPatch:add
                                                                   delegate:delegate
                                                            modelController:controller.modelController
                                                             valueFormatter:controller.valueFormatter
                                                            resourceManager:controller.resourceManager];

  // Hovering over the last connected input adds a temporary third input.
  [editorView setValue:patchView forKey:@"currentConnectionHitPatch"];
  [patchView connectionDragEnteredFrame];
  DEPatchInstance *expanded = [add modelByChangingInputPortCountTo:3];
  [patchView mountPatch:expanded];

  if (didDrop) {
    DEConnectionDraggingTarget *target =
      [DEConnectionDraggingTarget targetWithResponder:DEEditorResponderPatchEditor
                                                ports:@[ @(expanded.inputs.lastObject.identifier) ]
                                                patch:expanded.identifier
                                            component:NSNotFound];
    [controller connectionManager:OCMClassMock(DEEditorConnectionManager.class)
      didResolveConnectionDropWithTarget:target];
  }

  // With Shift held, the next drag can leave the patch before the manager ends the sequence.
  CGPoint updatedPoint = CGPointZero;
  [editorView draggingTargetAtPoint:CGPointZero updatedPoint:&updatedPoint];
  OCMVerify(times(didDrop ? 0 : 1), [delegate contextMenuChangeNumberOfInputs:2 forPatch:expanded]);
}

@end
