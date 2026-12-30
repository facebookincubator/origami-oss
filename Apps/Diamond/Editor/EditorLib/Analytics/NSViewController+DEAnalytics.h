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

#import <AppKit/AppKit.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+DEAnalytics.h>
#import <Model/DEIdentifier.h>
#import <Model/DEPatchModel+Classifications.h>

@class DEDeviceInfo;
@class DEPastePatchInfo;
@class DEPortBindingsState;
@class DEResourceInfo;

typedef NS_ENUM(NSUInteger, DENavigationDestination) {
  DENavigationDestinationCanvas,
  DENavigationDestinationPatchEditor,
};

typedef NS_ENUM(NSUInteger, DEUpgradePromptInteractionResult) {
  DEUpgradePromptInteractionResultPressedReview,
  DEUpgradePromptInteractionResultPressedDismiss,
  DEUpgradePromptInteractionResultOtherwiseDismissed,
};

typedef NS_ENUM(NSUInteger, DEUpgradeEntrypoint) {
  DEUpgradeEntrypointPrompt,
  DEUpgradeEntrypointLayerList,
  DEUpgradeEntrypointPatchPicker,
  DEUpgradeEntrypointComponentMenu,
};

typedef NS_ENUM(NSUInteger, DEUpgradeSheetInteractionResult) {
  DEUpgradeSheetInteractionResultPressedUpdate,
  DEUpgradeSheetInteractionResultPressedCancel,
};

typedef NS_ENUM(NSUInteger, DEComponentSystemPublishingInteractionResult) {
  DEComponentSystemPublishingInteractionResultPressedContinue,
  DEComponentSystemPublishingInteractionResultPressedCancel,
};

NS_ASSUME_NONNULL_BEGIN

@interface NSViewController (DEAnalytics)

- (void)trackInsertionEventForPatch:(DEPatchInstance *)patch
                       patchLibrary:(nullable DEPatchLibraryMain *)main
                             source:(DEPatchInsertionSource)source
                    extraDataFields:(nullable NSDictionary<NSString *, id> *)extraDataFields;

// Tracks insertion for every pasted patch. A missing paste payload produces no events.
- (void)trackMergePasteEvent:(nullable DEPastePatchInfo *)info optionDragging:(BOOL)optionDragging;

- (void)trackDeletionEventForPatches:(NSArray<DEPatchInstance *> *)patches
                             inPatch:(DEPatchContainer *)currentContainer
                       bindingsState:(DEPortBindingsState *)bindingsState
                              source:(DEPatchDeletionSource)source;

- (void)trackGroupingOfLayers:(NSArray<NSNumber *> *)layers inPatchContainer:(DEPatchContainer *)currentContainer;

- (void)trackCreateComponent:(NSUInteger)numberOfLayers numberOfPatches:(NSUInteger)numberOfPatches;

- (void)trackGroupingOfPatches:(NSArray<NSNumber *> *)patches inPatchContainer:(DEPatchContainer *)currentContainer;

- (void)trackUngroupingOfPatches:(NSArray<NSNumber *> *)patches inPatchContainer:(DEPatchContainer *)currentContainer;

- (void)trackInsertionOfResource:(DEResourceInfo *)info;

- (void)trackNavigationToDestination:(DENavigationDestination)destination;

- (void)trackUnlinkComponent:(DEPatchInstance *)patch containerType:(DEPatchContainerType)containerType;

- (void)trackRelinkComponent:(DEPatchInstance *)patch;

- (void)trackAddPatchToLibrary:(DEPatchContainer *)patch;

- (void)trackPaste:(nullable NSString *)pasteSource versionNumberString:(nullable NSString *)versionNumberString;

- (void)trackPaste:(nullable NSString *)pasteSource
  versionNumberString:(nullable NSString *)versionNumberString
            withStats:(nullable NSDictionary *)stats;

- (void)trackUpgradePrompt:(DEUpgradePromptInteractionResult)interactionResult;

- (void)trackUpgradeFlowResult:(DEUpgradeEntrypoint)entrypoint
                        result:(DEUpgradeSheetInteractionResult)interactionResult
             componentsUpdated:(NSUInteger)componentsUpdated
              updatesAvailable:(NSUInteger)updatesAvailable;

- (void)trackComponentSystemPublishingComponentSelection:(DEComponentSystemPublishingInteractionResult)interactionResult
                                      componentsSelected:(NSUInteger)componentsSelected
                                     componentsAvailable:(NSUInteger)componentsAvailable
                                             isNewSystem:(BOOL)isNewSystem
                                     editedComponentInfo:(BOOL)editedComponentInfo;

- (void)trackComponentSystemPublishingMetadataEntry:(DEComponentSystemPublishingInteractionResult)interactionResult
                                 descriptionEntered:(BOOL)descriptionEntered
                      customSystemIdentifierEntered:(BOOL)customSystemIdentifierEntered
                               customVersionEntered:(BOOL)customVersionEntered
                                       iconIncluded:(BOOL)iconIncluded
                                 textStylesIncluded:(BOOL)textStylesIncluded
                                     colorsIncluded:(BOOL)colorsIncluded
                                       dataIncluded:(BOOL)dataIncluded
                                        isNewSystem:(BOOL)isNewSystem;

@property (nonatomic, readonly, nullable) DEDeviceInfo *device;

@end

NS_ASSUME_NONNULL_END
