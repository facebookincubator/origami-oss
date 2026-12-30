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
#import <EditorLib/DEEditorControllerToolbarInterface.h>
#import <EditorLib/DEEditorViewControllerInterface.h>
#import <EditorLib/DEInsertionMenuController.h>
#import <EditorLib/DEPatchUpgradePromptViewController.h>
#import <EditorLib/DEPatchUpgradeReviewViewController.h>
#import <EditorLib/DEPatchUpgradeSheetViewController.h>
#import <EditorLib/DESelectedDrawingToolObserver.h>
#import <PatchPickerLib/DEPatchPickerController.h>
#import <Utils/DDefines.h>

@class DEDeviceInfo;
@class DEDocument;
@class DEJavascriptPatchRequestManager;
@class DEShaderPatchRequestManager;

typedef NS_ENUM(NSUInteger, DEUpgradeEntrypoint);

static const CGFloat kDESearchViewHeight = 40;

NS_ASSUME_NONNULL_BEGIN

// This is the topmost view controller of the editor. It handles setting up child view controllers
// and coordinates between various parts of the app. Specific functionality should be split into separate controllers
// that are instantiated by the editor controller rather than the editor controller becoming too heavy
@interface DEEditorViewController : NSViewController <DECanvasDrawingToolSubscriber,
                                                      DEEditorViewControllerInterface,
                                                      DEEditorControllerToolbarInterface,
                                                      DELayerPatchPickerControllerDelegate,
                                                      DEInsertionMenuControllerDelegate,
                                                      DEPatchUpgradePromptViewControllerDelegate,
                                                      DEPatchUpgradeSheetViewControllerDelegate,
                                                      DEPatchUpgradeReviewViewControllerDelegate>

D_INIT_AND_NEW_UNAVAILABLE

// Must be able to be initialized on any thread
- (nullable instancetype)initWithDocument:(DEDocument *)document NS_DESIGNATED_INITIALIZER;
D_INIT_WITH_CODER_AND_NIB_NAME_UNAVAILABLE

// Called when the document is loaded.
- (void)documentHasFinishedLoading;

// Called when the document is closed or Studio is quit
- (void)documentWillClose;

// Called when the document becomes/resigns the main document
- (void)becameMainEditor;
- (void)resignMainEditor;

// Called when the first responder will change. This method allows us to optionally specify a different first responder if we want
- (nullable NSResponder *)firstResponderWillChange:(nullable NSResponder *)responder;

// This is to allow the Cmd+. shortcut to stop recording
- (void)stopRecording;

- (void)titlebarStyleChanged:(BOOL)expanded;

// This is to allow hiding/showing of the main menu component upgrade items
- (BOOL)documentHasUpgrades;
- (void)showUpgradeSheet:(DEUpgradeEntrypoint)entrypoint;
- (void)externalComponentsAvailable:(NSUInteger)newVersionsAvailable;

// Semaphore reads these properties off of this controller for now so expose as readonly publicly
@property (nullable, nonatomic, readonly, weak) DEDocument *document;

@property (nullable, nonatomic, readonly, copy) NSString *documentTitle;

@property (nonatomic, readonly, strong) DEDeviceInfo *device;

@property (nonatomic, assign) BOOL interfaceHidden;

@property (nonatomic, readonly, assign) BOOL isRecording;

@property (nonatomic, assign) BOOL editorWindowIsVisible;

@property (nonatomic, assign) BOOL viewerIsVisible;

@property (nonatomic, readonly, assign) BOOL documentFullyLoaded;

/// Manages background AI copilot requests that persist across popover open/close cycles until document teardown.
@property (nullable, nonatomic, readonly, strong) DEJavascriptPatchRequestManager *javascriptPatchRequestManager;

/// Manages background shader AI requests that persist across popover open/close cycles until document teardown.
@property (nullable, nonatomic, readonly, strong) DEShaderPatchRequestManager *shaderPatchRequestManager;

#pragma mark - Editor Methods
// Methods should be added sparingly here. If a part of the app wants to talk back to the editor the API should
// exist in DEEditorControllerInterface

#pragma mark - Plugin Methods

// Exposed for plugins
- (void)pluginInsertSemaphoreFromString:(NSString *)semaphoreString;

@end

NS_ASSUME_NONNULL_END
