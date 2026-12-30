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

#import "DEPatchContextMenu.h"

#import <Carbon/Carbon.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSMenu+DEAdditions.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DEMenuTitleHeader.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibrary+ReplaceablePrototypes.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorModel/DEModel.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Model/DECommonPatches.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchTypeVarianceResolver.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DETypeInfo.h>
#import <Model/DETypeInfo+Factories.h>
#import <OrigamiStyles/NSFont+DEFonts.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/NSArray+DAdditions.h>
#import <diamond/foundation/builtins.h>

#import "DEPatchContextMenuManager.h"

#pragma mark - DEPatchContextMenu

@implementation DEPatchContextMenu

+ (NSMenuItem *)_numberOfPortsMenuWithTitle:(NSString *)menuTitle
                                      patch:(DEPatchInstance *)patch
                                        min:(NSUInteger)min
                                        max:(NSUInteger)max
                                     action:(SEL)action
                                     target:(id)target
{
  NSMenu *numberOfInputsMenu = [[NSMenu alloc] initWithTitle:@""];
  for (NSUInteger i = min; i <= max; i++) {
    NSString *title = [NSString stringWithFormat:@"%u", (unsigned)i];
    NSMenuItem *item = [NSMenuItem new];
    item.title = title;
    item.action = action;
    item.representedObject = @(i);
    item.target = target;
    [numberOfInputsMenu addItem:item];
  }

  NSMenuItem *numberOfInputsMenuItem = [NSMenuItem new];
  numberOfInputsMenuItem.title = menuTitle;
  numberOfInputsMenuItem.submenu = numberOfInputsMenu;
  numberOfInputsMenuItem.representedObject = target;
  return numberOfInputsMenuItem;
}

+ (nullable NSMenu *)_buildMenuWithElements:(NSArray<id> *)elements
                                     action:(SEL)action
                                     target:(id)target
                                 blockTitle:(NSString * (^)(id obj))blockTitle
{
  if (elements.count > 0) {
    NSMenu *elementsContextMenu = [[NSMenu alloc] initWithTitle:@""];

    for (id element in elements) {
      NSString *title = blockTitle(element);
      if (!title) {
        continue; // Skip any values that are not explicitly named to be displayed.
      }
      NSMenuItem *item = [NSMenuItem new];
      item.title = title;
      item.action = action;
      item.representedObject = element;
      item.target = target;
      [elementsContextMenu addItem:item];
    }
    return elementsContextMenu;
  }
  return nil;
}

+ (NSMenuItem *)_itemWithTitle:(NSString *)title action:(SEL)action target:(id)target
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
  item.target = target;
  item.representedObject = target;
  return item;
}

+ (NSMenuItem *)_buildAlignSubMenu:(id)helper
{
  NSMenu *alignContextMenu = [[NSMenu alloc] initWithTitle:@""];
  NSMenuItem *item = [self _itemWithTitle:NSLocalizedString(@"Left", nil) action:@selector(alignLeft:) target:helper];
  [item setKeyEquivalentModifierMask:NSEventModifierFlagCommand];
  [item setKeyEquivalent:@"["];
  item.image = [NSImage imageWithSystemSymbolName:@"align.horizontal.left" accessibilityDescription:@"Align Left"];
  [alignContextMenu addItem:item];

  item = [self _itemWithTitle:NSLocalizedString(@"Right", nil) action:@selector(alignRight:) target:helper];
  [item setKeyEquivalentModifierMask:NSEventModifierFlagCommand];
  [item setKeyEquivalent:@"]"];
  item.image = [NSImage imageWithSystemSymbolName:@"align.horizontal.right" accessibilityDescription:@"Align Right"];
  [alignContextMenu addItem:item];

  item = [self _itemWithTitle:NSLocalizedString(@"Top", nil) action:@selector(alignTop:) target:helper];
  [item setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
  [item setKeyEquivalent:@"["];
  item.image = [NSImage imageWithSystemSymbolName:@"align.vertical.top" accessibilityDescription:@"Align Top"];
  [alignContextMenu addItem:item];

  item = [self _itemWithTitle:NSLocalizedString(@"Bottom", nil) action:@selector(alignBottom:) target:helper];
  [item setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
  [item setKeyEquivalent:@"]"];
  item.image = [NSImage imageWithSystemSymbolName:@"align.vertical.bottom" accessibilityDescription:@"Align Bottom"];
  [alignContextMenu addItem:item];
  NSMenuItem *alignMenuItem = [NSMenuItem new];
  alignMenuItem.title = NSLocalizedString(@"Align", nil);
  [alignMenuItem setSubmenu:alignContextMenu];
  alignMenuItem.representedObject = helper;
  return alignMenuItem;
}

+ (NSMenu *)_menuByAppendingGenericOptionsForPatchInstance:(DEPatchInstance *)patchInstance
                                   canEditCurrentContainer:(BOOL)canEditCurrentContainer
                                              patchLibrary:(DEPatchLibrary *)patchLibrary
                                               contextMenu:(NSMenu *)contextMenu
                                               menuManager:(DEPatchContextMenuManager *)manager
                                           editorInterface:(id<DEEditorControllerInterface>)editorInterface
{
  if (nil == contextMenu) {
    contextMenu = [[NSMenu alloc] initWithTitle:@""];
  }
  if (contextMenu.numberOfItems > 0) {
    [contextMenu addItem:[NSMenuItem separatorItem]];
  }
  NSMenuItem *patchInfoItem = [self _itemWithTitle:NSLocalizedString(@"Patch Info", @"Gets the patch information")
                                            action:@selector(showInfoForPatch:)
                                            target:manager];
  [patchInfoItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
  [patchInfoItem setKeyEquivalent:@"I"];
  [contextMenu addItem:patchInfoItem];
  [contextMenu addItem:[NSMenuItem separatorItem]];

  BOOL isMacroPatch = [manager.delegate contextMenuCanUngroupPatches:patchInstance];
  BOOL canEnterPatchGroup = [editorInterface canEnterPatchGroupInstance:patchInstance];

  if (isMacroPatch) {
    [contextMenu addItem:[self _itemWithTitle:kMenuTitleEnterMainComponent
                                       action:@selector(editMainComponent:)
                                       target:manager]];
  }
  if (isMacroPatch || canEnterPatchGroup) {
    NSMenuItem *const inspectInstanceItem = [self _itemWithTitle:kMenuTitleEnterComponent
                                                          action:@selector(inspectComponentInstance:)
                                                          target:manager];
    if (auto *const keyEquivalent = [DEKeyboardHelper stringFromKeyCode:kVK_DownArrow]) {
      inspectInstanceItem.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
      inspectInstanceItem.keyEquivalent = keyEquivalent;
    }
    [contextMenu addItem:inspectInstanceItem];
    [contextMenu addItem:[NSMenuItem separatorItem]];
  }

  if (!canEditCurrentContainer) {
    return contextMenu;
  }

  BOOL isMultipleSelection = [manager.delegate contextMenuIsMultipleSelection:patchInstance];
  if (isMultipleSelection) {
    [contextMenu addItem:[self _buildAlignSubMenu:manager]];
  }

  NSMenuItem *commentAroundItem = [self _itemWithTitle:NSLocalizedString(@"Comment Around", nil)
                                                action:@selector(commentAround:)
                                                target:manager];
  [commentAroundItem setKeyEquivalentModifierMask:NSEventModifierFlagControl | NSEventModifierFlagOption];
  [commentAroundItem setKeyEquivalent:@"c"];
  [contextMenu addItem:commentAroundItem];

  if (isMultipleSelection) {
    NSMenuItem *menuItem = [self _itemWithTitle:NSLocalizedString(@"Tidy Up", nil)
                                         action:@selector(layoutPatches:)
                                         target:manager];
    [menuItem setKeyEquivalentModifierMask:NSEventModifierFlagControl];
    [menuItem setKeyEquivalent:@"t"];
    [contextMenu addItem:menuItem];
  }
  [contextMenu addItem:[NSMenuItem separatorItem]];

  // This just asks if there can be any subset of selected patches can be grouped together.
  BOOL canPartiallyGroupPatches = [manager.delegate contextMenuCanGroupPatches:patchInstance];
  if (canPartiallyGroupPatches) {
    [contextMenu addItem:[self _itemWithTitle:kMenuTitleCreateComponent
                                       action:@selector(groupPatches:)
                                       target:manager]];
  }

  if (isMacroPatch) {
    [contextMenu addItem:[self _itemWithTitle:kMenuTitleDetachComponent
                                       action:@selector(ungroupPatches:)
                                       target:manager]];
  }

  if ([manager.delegate contextMenuCanUnlink:patchInstance]) {
    [contextMenu addItem:[self _itemWithTitle:[manager.delegate contextMenuTitleForUnlinkComponent:patchInstance]
                                       action:@selector(unlinkFromLibrary:)
                                       target:manager]];
  }

  if ([manager.delegate contextMenuCanRelink:patchInstance]) {
    [contextMenu addItem:[self _itemWithTitle:[manager.delegate contextMenuTitleForRelinkComponent:patchInstance]
                                       action:@selector(relinkFromLibrary:)
                                       target:manager]];
  }

  BOOL addLibrarySeparator = NO;
  if ([manager canAddToLibrary:patchInstance]) {
    [contextMenu addItem:[self _itemWithTitle:[manager menuTitleAddToLibrary:patchInstance]
                                       action:@selector(addToLibrary:)
                                       target:manager]];
    addLibrarySeparator = YES;
  }

  if (addLibrarySeparator) {
    [contextMenu addItem:[NSMenuItem separatorItem]];
  }

  return contextMenu;
}

+ (nullable NSMenu *)_variableScopeChangeMenuForWirelessBroadcaster:(DEPatchContextMenuManager *)manager
{
  // turn scopes into supported types for NSArray
  NSArray *variableScopes =
    @[ @((NSUInteger)DEPatchEditorDataVariableScope::Local), @((NSUInteger)DEPatchEditorDataVariableScope::Global) ];

  // build scope menu for wireless broadcasters
  return [self _buildMenuWithElements:variableScopes
                               action:@selector(changeVariableScopeForPatch:)
                               target:manager
                           blockTitle:^NSString *(NSNumber *variableScope) {
                             NSString *title = @"";
                             switch ((DEPatchEditorDataVariableScope)variableScope.unsignedIntegerValue) {
                               case DEPatchEditorDataVariableScope::Local:
                                 title = @"Local";
                                 break;
                               case DEPatchEditorDataVariableScope::Global:
                                 title = @"Global";
                                 break;
                               default:
                                 DE_SWITCH_UNEXPECTED_VALUE_REPORT(
                                   DEPatchEditorDataVariableScope,
                                   (DEPatchEditorDataVariableScope)variableScope.unsignedIntegerValue);
                                 break;
                             }
                             return title;
                           }];
}

+ (nullable NSMenu *)_typeChangeMenuForPatch:(DEPatchInstance *)patchInstance
                                 menuManager:(DEPatchContextMenuManager *)manager
                        typeVarianceResolver:(id<DEPatchTypeVarianceResolver>)typeVarianceResolver
{
  if (![typeVarianceResolver canChangeTypeOfPatch:patchInstance]) {
    return nil;
  }

  NSArray<DETypeInfo *> *supportedTypes = [typeVarianceResolver supportedTypesForPatch:patchInstance];

  if (supportedTypes.count > 1) {
    // Make the supported types into a helper that also contains the name and then sort by that name.
    NSArray<DEPatchContextMenuTypeInfoHelper *> *supportedTypeInfoHelpers =
      [[supportedTypes map:^DEPatchContextMenuTypeInfoHelper *(DETypeInfo *typeInfo) {
        DEPatchContextMenuTypeInfoHelper *typeInfoHelper = [DEPatchContextMenuTypeInfoHelper new];
        typeInfoHelper.name = NSStringFromDEValueType(typeInfo.type, typeInfo.subtype);
        typeInfoHelper.typeInfo = typeInfo;
        return typeInfoHelper;
      }] sortedArrayUsingComparator:^NSComparisonResult(DEPatchContextMenuTypeInfoHelper *helperA,
                                                        DEPatchContextMenuTypeInfoHelper *helperB) {
        return [helperA.name localizedCaseInsensitiveCompare:helperB.name];
      }];

    return [self _buildMenuWithElements:supportedTypeInfoHelpers
                                 action:@selector(changeTypeForPatch:)
                                 target:manager
                             blockTitle:^NSString *(DEPatchContextMenuTypeInfoHelper *typeInfoHelper) {
                               return typeInfoHelper.name;
                             }];
  }

  return nil;
}

+ (nullable NSMenu *)variableScopeChangeMenuForPatchInstance:(DEPatchInstance *)patchInstance
                                                 menuManager:(DEPatchContextMenuManager *)manager
{
  if (!patchInstance) {
    return nil;
  }

  NSMenu *menu = [self _variableScopeChangeMenuForWirelessBroadcaster:manager];
  return menu;
}

+ (nullable NSMenu *)typeChangeMenuForPatchInstance:(DEPatchInstance *)patchInstance
                               typeVarianceResolver:(id<DEPatchTypeVarianceResolver>)typeVarianceResolver
                                    resourceManager:(DEResourceManager *)resourceManager
                                        menuManager:(DEPatchContextMenuManager *)manager
{
  if (!patchInstance) {
    return nil;
  }

  NSMenu *menu = [self _typeChangeMenuForPatch:patchInstance
                                   menuManager:manager
                          typeVarianceResolver:typeVarianceResolver];
  return menu;
}

+ (NSMenu *)menuForPatchInstance:(DEPatchInstance *)patchInstance
         canEditCurrentContainer:(BOOL)canEditCurrentContainer
                    patchLibrary:(DEPatchLibrary *)library
            typeVarianceResolver:(id<DEPatchTypeVarianceResolver>)typeVarianceResolver
                 resourceManager:(DEResourceManager *)resourceManager
                 editorInterface:(id<DEEditorControllerInterface>)editorInterface
                     menuManager:(DEPatchContextMenuManager *)manager
{
  if (!patchInstance) {
    return nil;
  }

  NSMenu *contextMenu = nil;

  NSMenu *inputTypeMenu = [self _typeChangeMenuForPatch:patchInstance
                                            menuManager:manager
                                   typeVarianceResolver:typeVarianceResolver];

  // if the patch is a wireless broadcaster, create a menu to choose the scope of the broadcaster
  NSMenu *inputVariableScopeMenu = nil;
  if (patchInstance.isWirelessBroadcaster) {
    inputVariableScopeMenu = [self _variableScopeChangeMenuForWirelessBroadcaster:manager];
  }

  NSArray<DEPatchLibraryMain *> *replaceablePrototypes =
    [library replaceablePrototypesFromSelection:@[ patchInstance ]];

  NSMenu *replaceWithMenu;
  if ((inputTypeMenu || inputVariableScopeMenu || replaceablePrototypes.count >= 1 ||
       patchInstance.hasInputCountVariance) &&
      canEditCurrentContainer) {
    contextMenu = [[NSMenu alloc] initWithTitle:@""];

    if (patchInstance.hasInputCountVariance) {
      [contextMenu
        addItem:[self _numberOfPortsMenuWithTitle:NSLocalizedString(@"Number of Inputs",
                                                                    @"Name of input count picking menu")
                                            patch:patchInstance
                                              min:patchInstance.editorData.inputCountMin ?: defaultPortCountMin
                                              max:patchInstance.editorData.inputCountMax ?: defaultPortCountMax
                                           action:@selector(changeNumberOfInputsForPatch:)
                                           target:manager]];
    }

    if (patchInstance.hasOutputCountVariance) {
      [contextMenu
        addItem:[self _numberOfPortsMenuWithTitle:NSLocalizedString(@"Number of Outputs",
                                                                    @"Name of output count picking menu")
                                            patch:patchInstance
                                              min:patchInstance.editorData.outputCountMin ?: defaultPortCountMin
                                              max:patchInstance.editorData.outputCountMax ?: defaultPortCountMax
                                           action:@selector(changeNumberOfOutputsForPatch:)
                                           target:manager]];
    }

    if (inputTypeMenu) {
      NSMenuItem *inputTypeMenuItem = [NSMenuItem new];
      inputTypeMenuItem.title = NSLocalizedString(@"Type", @"Name of type picking menu");
      [inputTypeMenuItem setSubmenu:inputTypeMenu];
      inputTypeMenuItem.representedObject = manager;
      [contextMenu addItem:inputTypeMenuItem];
    }

    if (inputVariableScopeMenu && canEditCurrentContainer) {
      NSMenuItem *inputVariableScopeMenuItem = [NSMenuItem new];
      inputVariableScopeMenuItem.title = NSLocalizedString(@"Scope", @"Name of scope picking menu");
      [inputVariableScopeMenuItem setSubmenu:inputVariableScopeMenu];
      inputVariableScopeMenuItem.representedObject = manager;
      [contextMenu addItem:inputVariableScopeMenuItem];
    }

    replaceWithMenu = [self _buildMenuWithElements:replaceablePrototypes
                                            action:@selector(replacePatchForPatch:)
                                            target:manager
                                        blockTitle:^NSString *(DEPatchLibraryMain *obj) {
                                          return obj.libraryInfo.name;
                                        }];
    if (replaceWithMenu) {
      NSMenuItem *const replaceWithMenuItem = [NSMenuItem new];
      replaceWithMenuItem.title = NSLocalizedString(@"Replace With", @"Name of replace patch menu");
      [replaceWithMenuItem setSubmenu:replaceWithMenu];
      replaceWithMenuItem.representedObject = manager;
      [contextMenu addItem:replaceWithMenuItem];
    }
  } else if (diamond::engine::Builtin::DATA_FILE == static_cast<diamond::engine::Builtin>(patchInstance.builtin)) {
    DEPortModel *port = patchInstance.inputs.firstObject;
    DEValue *value = port ? [editorInterface valueForPort:port ofPatch:patchInstance] : nil;
    DEResourceInfo *dataFileResourceInfo = [resourceManager resourceInfoForOpaque:[value opaqueValue]];

    // This contextual menu option is only available for Live JSON Files.
    if ([dataFileResourceInfo hasURLForType:DEResourceInfoURLTypeBookmark]) {
      contextMenu = [[NSMenu alloc] initWithTitle:@""];
      manager.resource = dataFileResourceInfo;

      NSMenuItem *item = [NSMenuItem new];
      item.title = NSLocalizedString(@"Open in Default Editor", @"Opens a Data File in an external editor");
      item.action = @selector(openLiveFileInExternalEditor:);
      item.target = manager;
      item.representedObject = manager;
      [contextMenu addItem:item];
    }
  } else if (diamond::engine::Builtin::JAVASCRIPT == static_cast<diamond::engine::Builtin>(patchInstance.builtin)) {
    DEPortModel *port = patchInstance.inputs.firstObject;
    DEValue *value = port ? [editorInterface valueForPort:port ofPatch:patchInstance] : nil;
    DEResourceInfo *dataFileResourceInfo = [resourceManager resourceInfoForOpaque:[value opaqueValue]];

    contextMenu = [[NSMenu alloc] initWithTitle:@""];
    manager.resource = dataFileResourceInfo;

    const std::vector<std::pair<NSString *, SEL>> items = {
      {NSLocalizedString(@"Open JavaScript Console", @"Opens the JavaScript console if it's not already visible"),
       @selector(openJavascriptConsole:)},
      {NSLocalizedString(@"Open in Default Editor", @"Opens a JavaScript File in an external editor"),
       @selector(openInExternalEditor:)}};
    for (const auto &it : items) {
      NSMenuItem *item = [NSMenuItem new];
      item.title = it.first;
      item.action = it.second;
      item.target = manager;
      item.representedObject = manager;
      [contextMenu addItem:item];
    }

    NSURL *url = [dataFileResourceInfo URLForType:DEResourceInfoURLTypeFile];
    if (url) {
      NSMenuItem *selectAppMenu = [NSMenuItem new];
      selectAppMenu.title = NSLocalizedString(@"Open With", @"Opens a JavaScript File in an external editor");
      [selectAppMenu setSubmenu:[NSMenu menuOpenWithExternalAppForURL:url
                                                             selector:@selector(openWithSelectedApp:)
                                                               target:manager]];
      [contextMenu addItem:selectAppMenu];
      [contextMenu addItem:[NSMenuItem separatorItem]];
    }
  }

  if (![manager.delegate contextMenuIsMultipleSelection:patchInstance] && !patchInstance.isLayerBindingOrCombiner &&
      !patchInstance.isLayerOutput && canEditCurrentContainer) {
    if (!contextMenu) {
      contextMenu = [[NSMenu alloc] initWithTitle:@""];
    }

    NSMenuItem *const replaceWithItem = [NSMenuItem new];
    replaceWithItem.title = replaceWithMenu
      ? NSLocalizedString(@"Other\u2026", @"Replace layer with another layer")
      : NSLocalizedString(@"Replace With\u2026", @"Replace layer with another layer");
    replaceWithItem.keyEquivalent = @"r";
    replaceWithItem.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
    replaceWithItem.action = @selector(replacePatchWith:);
    replaceWithItem.target = manager;

    NSMenuItem *const replaceWithItemAlternate = [NSMenuItem new];
    replaceWithItemAlternate.title = replaceWithMenu
      ? NSLocalizedString(@"Other\u2026", @"Replace layer with another layer")
      : NSLocalizedString(@"Replace With\u2026", @"Replace layer with another layer");
    replaceWithItemAlternate.keyEquivalent = @"r";
    replaceWithItemAlternate.keyEquivalentModifierMask =
      NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift;
    replaceWithItemAlternate.tag = 1; // To tell the action this is the alternate.
    [replaceWithItemAlternate setHidden:YES];
    [replaceWithItemAlternate setAlternate:YES];
    replaceWithItemAlternate.action = @selector(replacePatchWith:);
    replaceWithItemAlternate.target = manager;

    if (replaceWithMenu) {
      [replaceWithMenu addItem:[NSMenuItem separatorItem]];
      [replaceWithMenu addItem:replaceWithItem];
      [replaceWithMenu addItem:replaceWithItemAlternate];
    } else {
      [contextMenu addItem:replaceWithItem];
      [contextMenu addItem:replaceWithItemAlternate];
    }

    NSMenuItem *resetMenuItem = [self _itemWithTitle:NSLocalizedString(@"Reset to Default", nil)
                                              action:@selector(resetToDefaults:)
                                              target:manager];
    [contextMenu addItem:resetMenuItem];
  }

  if ([patchInstance patchHasEditor]) {
    NSMenuItem *const editorItem = [NSMenuItem new];
    editorItem.title = NSLocalizedString(@"Show Editor", @"Title for option to show the editor for the specific patch");
    editorItem.action = @selector(showEditorForPatch:);
    editorItem.target = manager;
    editorItem.representedObject = manager;
    // We want to prepend the Show Editor option at the start
    [contextMenu insertItem:editorItem atIndex:0];
  }

  return [self _menuByAppendingGenericOptionsForPatchInstance:patchInstance
                                      canEditCurrentContainer:canEditCurrentContainer
                                                 patchLibrary:library
                                                  contextMenu:contextMenu
                                                  menuManager:manager
                                              editorInterface:editorInterface];
}

+ (void)appendOutputPortItemsToMenu:(NSMenu *)menu
                            forPort:(DEIdentifier)portID
                            ofPatch:(DEPatchInstance *)patchInstance
                        menuManager:(DEPatchContextMenuManager *)manager
{
  if (menu.numberOfItems > 0) {
    [menu addItem:[NSMenuItem separatorItem]];
  }

  NSMenuItem *outputToLoopBuilderItem = [[NSMenuItem alloc]
    initWithTitle:NSLocalizedString(@"Output to Loop Builder",
                                    @"Capture the current output value(s) into a static Loop Builder patch")
           action:@selector(outputToLoopBuilder:)
    keyEquivalent:@""];
  outputToLoopBuilderItem.target = manager;
  manager.targetPortID = portID;
  [menu addItem:outputToLoopBuilderItem];

  [menu
    addItem:
      [self
        _itemWithTitle:
          NSLocalizedString(
            @"Replace with Broadcaster",
            @"Output-port context menu action in Origami Studio that replaces cables with wireless broadcaster and receiver patches")
                action:@selector(replaceWithBroadcaster:)
                target:manager]];
}

@end
