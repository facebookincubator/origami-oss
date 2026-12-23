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

#import <GraphLib/DEPatchEditorView.h>
#import <GraphLib/DEPatchView.h>
#import <Model/DEPatchModel.h>
#import <Model/DIdentifierMutableDictionary.h>

@interface DEGraphPortHoverTests : XCTestCase
@end

@implementation DEGraphPortHoverTests

- (void)testConnectionHoverAfterPanning
{
  [self checkConnectionHoverAtZoom:1 scrollOrigin:CGPointMake(80, 40)];
}

- (void)testConnectionHoverAfterZooming
{
  [self checkConnectionHoverAtZoom:2 scrollOrigin:CGPointZero];
}

- (void)checkConnectionHoverAtZoom:(CGFloat)zoom scrollOrigin:(CGPoint)origin
{
  DEPatchEditorView *editor = [[DEPatchEditorView alloc] initWithViewInterface:nil
                                                               editorInterface:nil
                                                           connectionInterface:nil
                                                               resourceManager:nil
                                                                valueFormatter:nil
                                                                  patchLibrary:nil
                                                             portValuesManager:nil];
  editor.frame = CGRectMake(0, 0, 640, 480);
  NSView *graph = editor.patchesContainerView;
  NSScrollView *scrollView = graph.enclosingScrollView;
  scrollView.frame = editor.bounds;
  scrollView.documentView.frame = CGRectMake(0, 0, 1600, 1200);
  scrollView.magnification = zoom;
  [scrollView.contentView scrollToPoint:origin];

  const DEIdentifier patchID = 1;
  DEPatchInstance *patch = OCMClassMock(DEPatchInstance.class);
  OCMStub(patch.identifier).andReturn(patchID);
  DEPatchView *patchView = OCMClassMock(DEPatchView.class);
  OCMStub(patchView.patch).andReturn(patch);
  OCMStub(patchView.patchID).andReturn(patchID);
  OCMStub(patchView.frame).andReturn(CGRectMake(160, 100, 120, 100));
  DIdentifierMutableDictionary<DEPatchView *> *patchViews = [DIdentifierMutableDictionary new];
  patchViews[patchID] = patchView;
  [editor setValue:patchViews forKey:@"patchViews"];

  // The first drag event enters the patch. The next one updates its input hover.
  CGPoint snappedPoint = CGPointZero;
  [editor draggingTargetAtPoint:[editor convertPoint:CGPointMake(176, 140) fromView:graph] updatedPoint:&snappedPoint];
  [editor draggingTargetAtPoint:[editor convertPoint:CGPointMake(176, 160) fromView:graph] updatedPoint:&snappedPoint];

  OCMVerify([patchView connectionDragEventAtPoint:CGPointMake(16, 60)]);
}

@end
