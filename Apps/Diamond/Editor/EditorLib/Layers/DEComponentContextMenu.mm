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

#import "DEComponentContextMenu.h"

#import <Carbon/Carbon.h>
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

@interface _DEComponentContextMenuHelper : NSObject

@property (nonatomic, copy) DEComponent *component;
@property (nonatomic, weak) id<DEComponentContextMenuDelegate> delegate;
@property (nonatomic, strong) NSView *fromView;
- (void)showInfoForLayer:(id)sender;
- (void)editMainComponent:(id)sender;
- (void)exitComponent:(id)sender;
- (void)addComponentToLibrary:(id)sender;
- (void)addComponentToOtherLibrary:(id)sender;
- (void)deleteComponent:(id)sender;

@end

@implementation DEComponentContextMenu

+ (NSMenu *)menuForComponent:(DEComponent *)component
     canEditCurrentContainer:(BOOL)canEditCurrentContainer
           isInsideComponent:(BOOL)isInsideComponent
                    fromView:(NSView *)view
                    delegate:(id<DEComponentContextMenuDelegate>)delegate
{
  NSMenu *contextMenu = [[NSMenu alloc] initWithTitle:@""];
  NSString *layerInfoTitle = NSLocalizedString(@"Component Info", @"Gets the component information");
  _DEComponentContextMenuHelper *helper = [_DEComponentContextMenuHelper new];
  helper.component = component;
  helper.delegate = delegate;
  helper.fromView = view;
  NSMenuItem *layerInfoItem = [NSMenuItem itemWithTitle:layerInfoTitle
                                                 action:@selector(showInfoForLayer:)
                                                 target:helper];
  [layerInfoItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
  [layerInfoItem setKeyEquivalent:@"I"];
  [contextMenu addItem:layerInfoItem];

  if (isInsideComponent) {
    NSMenuItem *const exitComponent = [NSMenuItem itemWithTitle:kMenuTitleExitComponent
                                                         action:@selector(exitComponent:)
                                                         target:helper];
    if (auto *const keyEquivalent = [DEKeyboardHelper stringFromKeyCode:kVK_UpArrow]) {
      exitComponent.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
      exitComponent.keyEquivalent = keyEquivalent;
    }
    [contextMenu addItem:exitComponent];
  } else {
    NSMenuItem *const enterComponent = [NSMenuItem itemWithTitle:kMenuTitleEnterComponent
                                                          action:@selector(editMainComponent:)
                                                          target:helper];
    if (auto *const keyEquivalent = [DEKeyboardHelper stringFromKeyCode:kVK_DownArrow]) {
      enterComponent.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
      enterComponent.keyEquivalent = keyEquivalent;
    }
    [contextMenu addItem:enterComponent];
  }

  NSString *addTitle = [helper.delegate contextMenuCanAddComponentToLibrary:component]
    ? [helper.delegate contextMenuTitleForAddComponentToLibrary:component]
    : nil;
  if (addTitle) {
    [contextMenu addItem:NSMenuItem.separatorItem];
    [contextMenu addItem:[NSMenuItem itemWithTitle:addTitle action:@selector(addComponentToLibrary:) target:helper]];
    [contextMenu addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Add to Other Library\u2026", nil)
                                            action:@selector(addComponentToOtherLibrary:)
                                            target:helper]];
  }

  if (canEditCurrentContainer) {
    [contextMenu addItem:NSMenuItem.separatorItem];
    [contextMenu
      addItem:[NSMenuItem itemWithTitle:NSLocalizedString(@"Delete", @"Menu item that deletes the selected component")
                                 action:@selector(deleteComponent:)
                                 target:helper]];
  }

  return contextMenu;
}

@end

@implementation _DEComponentContextMenuHelper

- (void)showInfoForLayer:(id)sender
{
  [self.delegate contextMenuShowInfoForComponent:self.component
                                        fromView:self.fromView
                            showHiddenProperties:NSApp.currentEvent.shiftIsDown];
}

- (void)editMainComponent:(id)sender
{
  [self.delegate contextMenuEditMainComponent:self.component];
}

- (void)exitComponent:(id)sender
{
  [self.delegate contextMenuExitComponent];
}

- (void)addComponentToLibrary:(id)sender
{
  [self.delegate contextMenuAddComponentToLibrary:self.component];
}

- (void)addComponentToOtherLibrary:(id)sender
{
  [self.delegate contextMenuAddComponentToOtherLibrary:self.component];
}

- (void)deleteComponent:(id)sender
{
  [self.delegate contextMenuDeleteComponent:self.component];
}

@end

NS_ASSUME_NONNULL_END
