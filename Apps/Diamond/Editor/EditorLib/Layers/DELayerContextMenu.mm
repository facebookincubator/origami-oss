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

#import "DELayerContextMenu.h"

#import <Carbon/Carbon.h>
#import <DEDevice/DEDeviceInfo.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorModel/DEModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DEPatchModel+Classifications.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Renderer/DRRenderer.h>
#import <Utils/NSEvent+DAdditions.h>
#import <diamond/core/gated_defines.h>

#import "DEMenuTitleHeader.h"
#import "DEModelController.h"
#import "DESharedPatchLoader.h"
#import "NSMenuItem+ConvenienceInitializer.h"

NS_ASSUME_NONNULL_BEGIN

@interface _DELayerContextMenuHelper : NSObject

@property (nonatomic, copy) DEPatchInstance *patch;
@property (nullable, nonatomic, retain) DRRenderer *renderer;
@property (nonatomic, copy) DEDeviceInfo *device;
@property (nonatomic, weak) id<DELayerContextMenuDelegate> delegate;
@property (nonatomic, strong) NSView *fromView;
- (void)showInfoForLayer:(id)sender;
- (void)groupFitToSelection:(id)sender;
- (void)groupFitToContainer:(id)sender;
- (void)groupWithLayout:(id)sender;
- (void)ungroupLayer:(id)sender;
- (void)editMainComponent:(id)sender;
- (void)inspectComponentInstance:(id)sender;
- (void)detachComponent:(id)sender;
- (void)newComponent:(id)sender;
- (void)addComponentToLibrary:(id)sender;
- (void)unlinkComponentFromLibrary:(id)sender;
- (void)relinkComponentFromLibrary:(id)sender;
- (void)useLayerAsMask:(id)sender;
- (void)addLayerToMask:(id)sender;
- (void)exportAsImage:(id)sender;
- (void)reviewComponentUpdates:(id)sender;
- (void)navigateToPatchId:(id)sender;
- (void)rasterize:(id)sender;
- (void)unrasterize:(id)sender;
- (void)replaceWith:(id)sender;
- (void)openPatchGraphSearchWithLayer:(id)sender;
- (void)resetToDefaults:(id)sender;

@end

@implementation DELayerContextMenu

+ (nullable NSMenu *)navigationMenuForLayerModels:(NSArray<DEPatchContainer *> *)layerModel
                                   rootIdentifier:(DEIdentifier)rootIdentifier
                                         fromView:(NSView *)view
                                         delegate:(id<DELayerContextMenuDelegate>)delegate
{
  NSMenu *contextMenu = [[NSMenu alloc] initWithTitle:@""];
  for (DEPatchInstance *const layer in layerModel) {
    const auto isRootLayer = rootIdentifier == layer.identifier;

    _DELayerContextMenuHelper *helper = [_DELayerContextMenuHelper new];
    helper.patch = layer;
    helper.delegate = delegate;
    helper.fromView = view;
    [contextMenu
      addItem:[NSMenuItem itemWithTitle:isRootLayer
                            ? NSLocalizedString(@"Document Home",
                                                @"Menu item navigating user from nested components back to home")
                            : layer.name
                                 action:@selector(navigateToPatchId:)
                                 target:helper]];
    if (isRootLayer) {
      [contextMenu addItem:NSMenuItem.separatorItem];
    }
  }

  return contextMenu;
}

+ (nullable NSMenu *)menuForLayerInstance:(nullable DEPatchInstance *)layerInstance
                  canEditCurrentContainer:(BOOL)canEditCurrentContainer
                                 fromView:(NSView *)view
                                 renderer:(nullable DRRenderer *)renderer
                               deviceInfo:(DEDeviceInfo *)device
                                 delegate:(id<DELayerContextMenuDelegate>)delegate
{
  if (!layerInstance) {
    return nil;
  }

  NSMenu *contextMenu = [[NSMenu alloc] initWithTitle:@""];
  _DELayerContextMenuHelper *helper = [_DELayerContextMenuHelper new];
  helper.patch = layerInstance;
  helper.renderer = renderer;
  helper.delegate = delegate;
  helper.fromView = view;
  helper.device = device;

  const BOOL isComponent = layerInstance.isComponent;
  const BOOL isVirtualSublayer = layerInstance.isVirtualLayer;
  NSString *menuTitle;
  if (isComponent) {
    if (isVirtualSublayer) {
      menuTitle = NSLocalizedString(@"Virtual Sublayer Info", @"Gets the virtual Sublayer information");
    } else {
      menuTitle = NSLocalizedString(@"Component Info", @"Gets the component information");
    }
  } else {
    menuTitle = NSLocalizedString(@"Layer Info", @"Gets the layer information");
  }
  NSMenuItem *layerInfoItem = [NSMenuItem itemWithTitle:menuTitle action:@selector(showInfoForLayer:) target:helper];
  [layerInfoItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
  [layerInfoItem setKeyEquivalent:@"I"];
  [contextMenu addItem:layerInfoItem];

  [contextMenu addItem:[NSMenuItem separatorItem]];

  const BOOL hasAssociatedPatches = [helper.delegate contextMenuHasAssociatedPatchesWithLayer:layerInstance];
  NSMenuItem *const layerToPatchesMenuItem =
    [NSMenuItem itemWithTitle:NSLocalizedString(@"View Associated Patches\u2026", nil)
                       action:hasAssociatedPatches ? @selector(openPatchGraphSearchWithLayer:) : nil
                       target:helper];
  layerToPatchesMenuItem.keyEquivalent = @"f";
  layerToPatchesMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand;
  [contextMenu addItem:layerToPatchesMenuItem];
  [contextMenu addItem:[NSMenuItem separatorItem]];

  if (isComponent && [helper.delegate contextMenuCanEnterComponentInstance:layerInstance]) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:kMenuTitleEnterMainComponent
                                            action:@selector(editMainComponent:)
                                            target:helper]];

    NSMenuItem *const inspectInstanceItem = [NSMenuItem itemWithTitle:kMenuTitleEnterComponent
                                                               action:@selector(inspectComponentInstance:)
                                                               target:helper];
    if (auto *const keyEquivalent = [DEKeyboardHelper stringFromKeyCode:kVK_DownArrow]) {
      inspectInstanceItem.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
      inspectInstanceItem.keyEquivalent = keyEquivalent;
    }
    [contextMenu addItem:inspectInstanceItem];
    [contextMenu addItem:[NSMenuItem separatorItem]];
  }

  NSMenu *groupMenu = [[NSMenu alloc] initWithTitle:@""];

  [groupMenu
    addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"With layout enabled", @"Creates a group with layout enabled")
                               action:@selector(groupWithLayout:)
                               target:helper]];

  [groupMenu
    addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Fit to Selection",
                                                        @"Creates a group with the selected items fit to the selection")
                               action:@selector(groupFitToSelection:)
                               target:helper]];
  [groupMenu
    addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Fit to Container",
                                                        @"Creates a group with the selected items fit to the container")
                               action:@selector(groupFitToContainer:)
                               target:helper]];

  NSMenuItem *groupMenuItem =
    [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Group", @"Creates a group with the selected items")
                               action:nil
                        keyEquivalent:@""];
  groupMenuItem.submenu = groupMenu;
  // Virtual sublayers should not be grouped
  // We might want to change this in the future, but for now, let's prevent this action that doesn't work and might lead to undefined behavior.
  if (!isVirtualSublayer && canEditCurrentContainer) {
    [contextMenu addItem:groupMenuItem];
  }

  if ([helper.delegate contextMenuUngroupAvailableForLayer:layerInstance] && canEditCurrentContainer) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Ungroup", @"Ungroups the current group")
                                            action:@selector(ungroupLayer:)
                                            target:helper]];
  }
  [contextMenu addItem:[NSMenuItem separatorItem]];

  // virtual sublayers should not be allowed to group into component && current container should not be an external component
  if (!isVirtualSublayer && canEditCurrentContainer) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:kMenuTitleCreateComponent
                                            action:@selector(newComponent:)
                                            target:helper]];
  }

  if (isComponent && [helper.delegate contextMenuCanDetachComponentInstance] && canEditCurrentContainer) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:kMenuTitleDetachComponent
                                            action:@selector(detachComponent:)
                                            target:helper]];
  }

  NSString *unlinkTitle = [helper.delegate contextMenuCanUnlinkComponentInstance:layerInstance]
    ? [helper.delegate contextMenuTitleForUnlinkComponentInstance:layerInstance]
    : nil;
  if (unlinkTitle) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:unlinkTitle
                                            action:@selector(unlinkComponentFromLibrary:)
                                            target:helper]];
  }

  NSString *relinkTitle =
    [helper.delegate contextMenuCanRelinkComponentInstance:layerInstance] && canEditCurrentContainer
    ? [helper.delegate contextMenuTitleForRelinkComponentInstance:layerInstance]
    : nil;
  if (relinkTitle) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:relinkTitle
                                            action:@selector(relinkComponentFromLibrary:)
                                            target:helper]];
  }

  [contextMenu addItem:[NSMenuItem separatorItem]];

  if (isComponent && !isVirtualSublayer) {
    NSString *addTitle = [helper.delegate contextMenuCanAddComponentInstanceToLibrary:layerInstance]
      ? [helper.delegate contextMenuTitleForAddComponentInstanceToLibrary:layerInstance]
      : nil;
    if (addTitle) {
      [contextMenu addItem:[NSMenuItem itemWithTitle:addTitle action:@selector(addComponentToLibrary:) target:helper]];
    }

    [contextMenu addItem:[NSMenuItem separatorItem]];
  }

  if (!isVirtualSublayer && helper.delegate.selectedPatchesForContextMenu.count == 1 && canEditCurrentContainer) {
    NSMenuItem *replaceWithItem =
      [NSMenuItem itemWithTitle:NSLocalizedString(@"Replace With\u2026", @"Replace layer with another layer")
                         action:@selector(replaceWith:)
                         target:helper];
    replaceWithItem.keyEquivalent = @"r";
    replaceWithItem.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagCommand;
    [contextMenu addItem:replaceWithItem];

    NSMenuItem *replaceWithItemAlternate =
      [NSMenuItem itemWithTitle:NSLocalizedString(@"Replace With\u2026", @"Replace layer with another layer")
                         action:@selector(replaceWith:)
                         target:helper];
    replaceWithItemAlternate.keyEquivalent = @"r";
    replaceWithItemAlternate.keyEquivalentModifierMask =
      NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagShift;
    replaceWithItemAlternate.tag = 1; // To tell the action this is the alternate.
    [replaceWithItemAlternate setHidden:YES];
    [replaceWithItemAlternate setAlternate:YES];
    [contextMenu addItem:replaceWithItemAlternate];

    NSMenuItem *resetMenuItem = [NSMenuItem itemWithTitle:NSLocalizedString(@"Reset to Default", nil)
                                                   action:@selector(resetToDefaults:)
                                                   target:helper];
    [contextMenu addItem:resetMenuItem];
    [contextMenu addItem:[NSMenuItem separatorItem]];
  }

  BOOL isMasked = [helper.delegate contextIsLayerMasked:layerInstance];
  // can't create mask if container is external component
  BOOL canCreateLayerMask = [helper.delegate contextCanCreateLayerMask:layerInstance] && canEditCurrentContainer;
  BOOL isAlreadyMask = [helper.delegate contextIsLayerAlreadyMask:layerInstance];

  // If it's a mask already, show the menu item checked. If it is not a mask, check to see if it can be one, and show the item. If it can't, show nothing.
  if (((canCreateLayerMask && !isMasked) || isAlreadyMask) && canEditCurrentContainer) {
    NSMenuItem *useMaskItem = [NSMenuItem itemWithTitle:NSLocalizedString(@"Use as Mask", @"Use Layer as Mask")
                                                 action:@selector(useLayerAsMask:)
                                                 target:helper];

    [useMaskItem setState:isAlreadyMask];
    [contextMenu addItem:useMaskItem];
  }

  // can't add to mask if container is external component
  BOOL canAddToLayerMask = [helper.delegate contextCanAddToLayerMask:layerInstance] && canEditCurrentContainer;

  // If the layer can be added to the mask, that is if there is a masked hierarchy
  if ((canAddToLayerMask || isMasked) && canEditCurrentContainer) {
    NSMenuItem *addToMaskItem = [NSMenuItem itemWithTitle:NSLocalizedString(@"Add to Mask", @"Add Layer to Mask")
                                                   action:@selector(addLayerToMask:)
                                                   target:helper];
    [contextMenu addItem:addToMaskItem];
    [addToMaskItem setState:isMasked];
  }

  if (!isVirtualSublayer) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Export As Image\u2026", nil)
                                            action:@selector(exportAsImage:)
                                            target:helper]];
  }

  if (canEditCurrentContainer && [delegate componentUpdatesAvailable:layerInstance]) {
    [contextMenu addItem:[NSMenuItem separatorItem]];
    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Component Update Available", nil)
                                            action:nil
                                            target:helper]];

    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Review Component Updates", nil)
                                            action:@selector(reviewComponentUpdates:)
                                            target:helper]];
  }

  if (layerInstance.editorData.rasterizedHierarchy && canEditCurrentContainer) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Unrasterize", nil)
                                            action:@selector(unrasterize:)
                                            target:helper]];
  } else if ([helper.delegate contextMenuCanRasterize:layerInstance] && canEditCurrentContainer) {
    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Rasterize", nil)
                                            action:@selector(rasterize:)
                                            target:helper]];
  }

  return contextMenu;
}

@end

@implementation _DELayerContextMenuHelper

- (void)showInfoForLayer:(id)sender
{
  [self.delegate contextMenuShowInfoForLayer:self.patch
                                    fromView:self.fromView
                        showHiddenProperties:NSApp.currentEvent.shiftIsDown];
}

- (void)groupFitToSelection:(id)sender
{
  [self.delegate contextMenuGroupLayer:self.patch fitToContainer:NO enableLayout:NO priorityRenderer:self.renderer];
}

- (void)groupFitToContainer:(id)sender
{
  [self.delegate contextMenuGroupLayer:self.patch fitToContainer:YES enableLayout:NO priorityRenderer:self.renderer];
}

- (void)groupWithLayout:(id)sender
{
  [self.delegate contextMenuGroupLayer:self.patch fitToContainer:NO enableLayout:YES priorityRenderer:self.renderer];
}

- (void)ungroupLayer:(id)sender
{
  [self.delegate contextMenuUngroupLayer:self.patch];
}

- (void)editMainComponent:(id)sender
{
  [self.delegate contextMenuEditMainComponentInstance:self.patch];
}

- (void)inspectComponentInstance:(id)sender
{
  [self.delegate contextMenuInspectComponentInstance:self.patch];
}

- (void)detachComponent:(id)sender
{
  [self.delegate contextMenuDetachComponentInstance:self.patch];
}

- (void)newComponent:(id)sender
{
  [self.delegate contextMenuNewComponentInstance:self.patch];
}

- (void)addComponentToLibrary:(id)sender
{
  [self.delegate contextMenuAddComponentInstanceToLibrary:self.patch];
}

- (void)resetToDefaults:(id)sender
{
  [self.delegate contextMenuResetToDefaults:self.patch];
}

- (void)unlinkComponentFromLibrary:(id)sender
{
  [self.delegate contextMenuUnlinkComponentInstanceFromLibrary:self.patch];
}

- (void)relinkComponentFromLibrary:(id)sender
{
  [self.delegate contextMenuRelinkComponentInstanceFromLibrary:self.patch];
}

- (void)useLayerAsMask:(id)sender
{
  [self.delegate contextMenuUseLayerAsMask:self.patch];
}

- (void)addLayerToMask:(id)sender
{
  [self.delegate contextMenuAddLayerToMask:self.patch];
}

- (void)exportAsImage:(id)sender
{
  [self.delegate contextMenuExportAsImage:self.patch deviceScreenScale:self.device.screenScale];
}

- (void)reviewComponentUpdates:(id)sender
{
  [self.delegate enterComponentUpdateFlow];
}

- (void)navigateToPatchId:(NSMenuItem *)sender
{
  [self.delegate contextMenuNavigateToPatch:self.patch];
}

- (void)rasterize:(id)sender
{
  [self.delegate contextMenuRasterize:self.patch];
}

- (void)unrasterize:(id)sender
{
  [self.delegate contextMenuUnrasterize:self.patch];
}

- (void)replaceWith:(id)sender
{
  [self.delegate contextShowReplaceLayerPickerAndShowHidden:((NSMenuItem *)sender).tag == 1];
}

- (void)openPatchGraphSearchWithLayer:(id)sender
{
  [self.delegate contextMenuOpenPatchGraphSearchWithLayer:self.patch];
}

@end

NS_ASSUME_NONNULL_END
