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
#import <Model/DEIdentifier.h>

@class DEDeviceInfo;
@class DEPatchContainer;
@class DEPatchInstance;
@class DRRenderer;

NS_ASSUME_NONNULL_BEGIN

@protocol DELayerContextMenuDelegate

// TODO (stack): overall migrate DEPatchModel to DEPatchInstance
/**
 Shows info for the specified layer or editor if a local component.
 @param layer The layer for which to show info.
 @param fromView Optional view relative to which to show popover.
 @param withHiddenProperties Show non-essential switches that could add noise if shown normally.
 */
- (void)contextMenuShowInfoForLayer:(DEPatchInstance *)layer
                           fromView:(nullable NSView *)fromView
               showHiddenProperties:(BOOL)showHiddenProperties;

- (void)contextMenuGroupLayer:(DEPatchInstance *)layer
               fitToContainer:(BOOL)fitToContainer
                 enableLayout:(BOOL)enableLayout
             priorityRenderer:(nullable DRRenderer *)renderer;
- (void)contextMenuUngroupLayer:(DEPatchInstance *)layer;
- (void)contextMenuEditMainComponentInstance:(DEPatchInstance *)layer;
- (void)contextMenuInspectComponentInstance:(DEPatchInstance *)layer;
- (void)contextMenuDetachComponentInstance:(DEPatchInstance *)layer;
- (void)contextMenuResetToDefaults:(DEPatchInstance *)layer;
- (void)contextMenuNewComponentInstance:(DEPatchInstance *)layer;
- (void)contextMenuAddComponentInstanceToLibrary:(DEPatchInstance *)layer;
- (void)contextMenuUnlinkComponentInstanceFromLibrary:(DEPatchInstance *)layer;
- (void)contextMenuRelinkComponentInstanceFromLibrary:(DEPatchInstance *)layer;
- (void)contextMenuUseLayerAsMask:(DEPatchInstance *)layer;
- (void)contextMenuAddLayerToMask:(DEPatchInstance *)layer;
- (void)contextMenuExportAsImage:(DEPatchInstance *)patch deviceScreenScale:(CGFloat)deviceScreenScale;
- (void)contextMenuNavigateToPatch:(DEPatchInstance *)patch;
- (void)contextMenuRasterize:(DEPatchInstance *)patch;
- (void)contextMenuUnrasterize:(DEPatchInstance *)patch;
- (BOOL)contextMenuCanRasterize:(DEPatchInstance *)patch;
- (void)contextShowReplaceLayerPickerAndShowHidden:(BOOL)showHidden;
- (void)enterComponentUpdateFlow;

- (BOOL)contextMenuUngroupAvailableForLayer:(DEPatchInstance *)layer;
- (BOOL)contextIsLayerMasked:(DEPatchInstance *)layer;
- (BOOL)contextIsLayerAlreadyMask:(DEPatchInstance *)layer;
- (BOOL)contextCanCreateLayerMask:(DEPatchInstance *)layer;
- (BOOL)contextCanAddToLayerMask:(DEPatchInstance *)layer;
- (BOOL)contextMenuCanAddComponentInstanceToLibrary:(DEPatchInstance *)layer;
- (BOOL)contextMenuCanEnterComponentInstance:(DEPatchInstance *)layer;
- (BOOL)contextMenuCanUnlinkComponentInstance:(DEPatchInstance *)layer;
- (BOOL)contextMenuCanRelinkComponentInstance:(DEPatchInstance *)layer;
- (BOOL)contextMenuCanDetachComponentInstance;
- (nullable NSString *)contextMenuTitleForAddComponentInstanceToLibrary:(DEPatchInstance *)layer;
- (nullable NSString *)contextMenuTitleForUnlinkComponentInstance:(DEPatchInstance *)layer;
- (nullable NSString *)contextMenuTitleForRelinkComponentInstance:(DEPatchInstance *)layer;
- (BOOL)componentUpdatesAvailable:(nullable DEPatchInstance *)layerModel;
- (NSArray<DEPatchInstance *> *)selectedPatchesForContextMenu;
- (void)contextMenuOpenPatchGraphSearchWithLayer:(nullable DEPatchInstance *)layer;
- (BOOL)contextMenuHasAssociatedPatchesWithLayer:(DEPatchInstance *)layer;

@end

@interface DELayerContextMenu : NSObject

+ (nullable NSMenu *)menuForLayerInstance:(nullable DEPatchInstance *)layerInstance
                  canEditCurrentContainer:(BOOL)canEditCurrentContainer
                                 fromView:(NSView *)view
                                 renderer:(nullable DRRenderer *)renderer
                               deviceInfo:(DEDeviceInfo *)device
                                 delegate:(id<DELayerContextMenuDelegate>)delegate;

+ (nullable NSMenu *)navigationMenuForLayerModels:(NSArray<DEPatchContainer *> *)layerModel
                                   rootIdentifier:(DEIdentifier)rootIdentifier
                                         fromView:(NSView *)view
                                         delegate:(id<DELayerContextMenuDelegate>)delegate;

@end

NS_ASSUME_NONNULL_END
