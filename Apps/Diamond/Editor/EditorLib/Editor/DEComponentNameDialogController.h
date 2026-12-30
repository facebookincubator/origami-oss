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
#import <DYDesktop/DYViewController.h>
#import <EditorLib/DEComponentNameDialogView.h>
#import <EditorLib/DEEditorFocus+Selection.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryInfo.h>
#import <Utils/DDefines.h>

typedef NS_ENUM(NSUInteger, DEComponentDialogPurpose) {
  DEComponentDialogPurposeCreate,
  DEComponentDialogPurposeUnlink,
};

@class DEModelController;

@protocol DEComponentNameDialogDelegate;

NS_ASSUME_NONNULL_BEGIN

/**
 Pops up a component dialog to name the component that is about to be created
 */
@interface DEComponentNameDialogController : DYViewController <DEComponentNameDialogViewDelegate>

D_INIT_AND_NEW_UNAVAILABLE

- (nullable instancetype)initWithComponentNames:(NSArray<NSString *> *)names
                                        patchId:(DEIdentifier)patchId
                             patchSelectionType:(DEPatchSelectionType)patchSelectionType
                                        purpose:(DEComponentDialogPurpose)purpose
                                   patchLibrary:(DEPatchLibrary *)patchLibrary
                                modelController:(DEModelController *)modelController
                                       delegate:(id<DEComponentNameDialogDelegate>)delegate NS_DESIGNATED_INITIALIZER;
D_INIT_WITH_CODER_AND_NIB_NAME_UNAVAILABLE
@end

@protocol DEComponentNameDialogDelegate <NSObject>
- (void)componentDialog:(DEComponentNameDialogController *)dialogController
  didConfirmComponentWithName:(NSString *)name
                   forPatchId:(DEIdentifier)patchId
                   forPurpose:(DEComponentDialogPurpose)purpose;
- (void)componentDialogDidCancel:(DEComponentNameDialogController *)dialogController;
@end

NS_ASSUME_NONNULL_END
