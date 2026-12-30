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

#import <Cocoa/Cocoa.h>
#import <EditorLib/DECanvasAlignmentProtocol.h>
#import <Model/DEIdentifier.h>
#import <Utils/DDefines.h>
#import <folly/container/F14Map.h>

@protocol DEEditorControllerInterface;

@class DECanvasStateModel;
@class DEInspectorSelection;
@class DEInspectorViewController;
@class DEPatchContainer;
@class DEPatchInstance;
@class DEPortBindingModel;
@class DEStyleLibrary;

NS_ASSUME_NONNULL_BEGIN

@interface DEInspectorActionHandler : NSResponder <DECanvasAlignmentProtocol>

D_INIT_AND_NEW_UNAVAILABLE
D_INIT_WITH_CODER_UNAVAILABLE

- (instancetype)initWithEditor:(id<DEEditorControllerInterface>)editor
                     inspector:(__weak DEInspectorViewController *)inspector
                  styleLibrary:(DEStyleLibrary *)styleLibrary
              currentContainer:(DEPatchContainer *)currentContainer
            inspectorSelection:(DEInspectorSelection *)selection
       patchesByPortIdentifier:(const folly::F14FastMap<DEIdentifier, DEPatchInstance *> &)patchesByPortIdentifier
                   canvasState:(nullable DECanvasStateModel *)canvasState
             selectedTextRange:(NSRange)selectedTextRange
              bindingsByPortID:(const folly::F14FastMap<DEIdentifier, DEPortBindingModel *> &)bindingsByPortID
  NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
