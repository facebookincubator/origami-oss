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

#import "DELayerListDragDestinationView.h"

#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEPatchLibrary.h>
#import <Model/DECommonPatches.h>
#import <Utils/NSEvent+DAdditions.h>

@implementation DELayerListDragDestinationView {
  __weak id<DEEditorControllerInterface> _editor;
  BOOL _hasDropLocation;
  DEIdentifier _dropParentLayerIdentifier;
  NSUInteger _dropChildIndex;
}

- (instancetype)initWithEditor:(nullable id<DEEditorControllerInterface>)editor frame:(CGRect)frame
{
  self = [super initWithFrame:frame];
  if (!self) {
    return nil;
  }

  _editor = editor;

  return self;
}

- (void)layout
{
  [super layout];

  /**
   This is a workaround to fix NSDraggingDestinationViews from rendering the drop area based on the size of the scroll view this view is contained in (and not the size of this view).
   */
  for (NSView *view in self.subviews) {
    if ([NSStringFromClass([view class]) containsString:@"NSDragging"]) {
      view.frame = self.bounds;
    }
  }
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
       parentLayerIdentifier:(DEIdentifier)parentLayerIdentifier
                  childIndex:(NSUInteger)childIndex
{
  if (!_editor) {
    return NO;
  }
  _hasDropLocation = YES;
  _dropParentLayerIdentifier = parentLayerIdentifier;
  _dropChildIndex = childIndex;

  [self draggingEntered:sender];
  const BOOL accepted = [super performDragOperation:sender];

  _hasDropLocation = NO;
  return accepted;
}

- (void)_addResourcesFromFiles:(NSArray<NSString *> *)filesToImport type:(DEValueType)type
{
  if (_hasDropLocation) {
    [_editor addResourcesFromFiles:filesToImport
                              live:NSApp.currentEvent.optionIsDown
                              type:type
           asLayerWithContentPoint:CGPointZero
             parentLayerIdentifier:_dropParentLayerIdentifier
                        childIndex:_dropChildIndex
                    mutationSource:DEMutationSourceDragAndDrop];
  } else {
    [_editor addResourcesFromFiles:filesToImport
                              live:NSApp.currentEvent.optionIsDown
                              type:type
           asLayerWithContentPoint:CGPointZero
                    mutationSource:DEMutationSourceDragAndDrop];
  }
}

+ (BOOL)acceptsDraggedImages
{
  return YES;
}

- (void)acceptDraggedImages:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _addResourcesFromFiles:filesToImport type:DEValueType::IMAGE];
}

+ (BOOL)acceptsDraggedVideos
{
  return YES;
}

- (void)acceptDraggedVideos:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _addResourcesFromFiles:filesToImport type:DEValueType::VIDEO];
}

+ (BOOL)acceptsDraggedPasteboardData
{
  return YES;
}

- (void)acceptDraggedPasteboardData:(NSPasteboard *)pasteboard atPoint:(NSPoint)point
{
  if (NSApp.currentEvent.optionIsDown) {
    [_editor pasteAlternateFromPasteboard:pasteboard position:CGPointZero usePosition:NO];
  } else {
    [_editor pasteFromPasteboard:pasteboard position:CGPointZero usePosition:NO insertInsideIfPossible:YES];
  }
}

+ (BOOL)acceptsDraggedKeyframes
{
  return YES;
}

- (void)acceptDraggedKeyframes:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
  [self _addResourcesFromFiles:filesToImport type:DEValueType::KEYFRAMES];
}

@end
