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

#import "DEEditorSurfaceViewController.h"
#import "DEEditorSurfaceViewController+Internal.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEEditor.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DEUndoManager.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Utils/DSetterDefines.h>

#import "DEEditorShortcutRouter.h"
#import "DELayerToPatchesStateManager.h"
#import "DEModelController.h"
#import "DEPortValuesManager.h"
#import "DESystemLookup.h"

@interface DEEditorSurfaceViewController ()

@property (nullable, nonatomic, strong) NSEvent *keyDownEventBeingInterpreted;

@end

@implementation DEEditorSurfaceViewController

- (instancetype)initWithEditorInterface:(id<DEEditorControllerInterface>)editorInterface
                                 editor:(DEEditor *)editor
                               document:(DEDocument *)document
                           patchLibrary:(DEPatchLibrary *)patchLibrary
                           styleLibrary:(DEStyleLibrary *)styleLibrary
                        resourceManager:(DEResourceManager *)resourceManager
                         valueFormatter:(DEValueFormatter *)valueFormatter
                         patchBackStack:(DEPatchBackStack *)patchBackStack
                         shortcutRouter:(DEEditorShortcutRouter *)shortcutRouter
                      portValuesManager:(DEPortValuesManager *)portValuesManager
                        modelController:(DEModelController *)modelController
                     layerSearchManager:(DELayerSearchManager *)layerSearchManager
          bannerContainerViewController:(DEEditorBannerContainerViewController *)bannerContainerViewController
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _document = document;
  _editorInterface = editorInterface;
  _editor = editor;
  _patchLibrary = patchLibrary;
  _styleLibrary = styleLibrary;
  _resourceManager = resourceManager;
  _valueFormatter = valueFormatter;
  _patchBackStack = patchBackStack;
  _shortcutRouter = shortcutRouter;
  _portValuesManager = portValuesManager;
  _modelController = modelController;
  _layerSearchManager = layerSearchManager;
  _bannerViewController = bannerContainerViewController;
  return self;
}

- (DEEditorSurfaceType)surfaceType
{
  DEReportMustFix(@"Must implement this method in your Surface");
  return DEEditorSurfaceTypeNone;
}

- (void)documentIsReadyForInteraction
{
  // no-op in the super class. This will usually be overridden by subclasses
}

- (void)documentWillClose
{
  // no-op in the super class. This will usually be overridden by subclasses
}

- (DEInsertionModel *)insertionModel:(DEInsertionModel *)model afterInsertingPatch:(DEPatchModel *)patch
{
  // no-op in the super class. This will usually be overridden by subclasses
  return model;
}

- (DEInsertionModel *)insertionModel:(DEInsertionModel *)model afterPastingPatches:(NSArray<DEPatchInstance *> *)patches
{
  // no-op in the super class. This will usually be overridden by subclasses
  return model;
}

#pragma mark - Updates

- (void)setCurrentContainer:(DEPatchContainer *)currentContainer
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_currentContainer,
                                                                                        currentContainer);
  const auto oldValue = _currentContainer;
  _currentContainer = currentContainer;
  [self currentContainerDidChange:_currentContainer from:oldValue];
}

- (void)currentContainerDidChange:(DEPatchContainer *)currentContainer from:(DEPatchContainer *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setFocus:(DEEditorFocus *)focus
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_focus, focus);
  const auto oldValue = _focus;
  _focus = focus;
  [self focusDidChange:_focus from:oldValue];
}

- (void)focusDidChange:(DEEditorFocus *)focus from:(DEEditorFocus *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setBindingsState:(DEPortBindingsState *)bindingsState
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_bindingsState, bindingsState);
  const auto oldValue = _bindingsState;
  _bindingsState = bindingsState;
  [self bindingsStateDidChange:_bindingsState from:oldValue];
}

- (void)bindingsStateDidChange:(DEPortBindingsState *)bindingsState from:(DEPortBindingsState *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setWirelessBroadcastState:(DEWirelessBroadcastState *)wirelessBroadcastState
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_wirelessBroadcastState,
                                                                                        wirelessBroadcastState);
  const auto oldValue = _wirelessBroadcastState;
  _wirelessBroadcastState = wirelessBroadcastState;
  [self wirelessBroadcastStateDidChange:_wirelessBroadcastState from:oldValue];
}

- (void)wirelessBroadcastStateDidChange:(DEWirelessBroadcastState *)bindingsState
                                   from:(DEWirelessBroadcastState *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setLayerToPatchesState:(DELayerToPatchesState *)layerToPatchesState
{
  DSetterReturnIfEqualObjects(_layerToPatchesState, layerToPatchesState);
  const auto oldValue = _layerToPatchesState;
  _layerToPatchesState = [layerToPatchesState copy];
  [self layerToPatchesStateDidChange:_layerToPatchesState from:oldValue];
}

- (void)layerToPatchesStateDidChange:(DELayerToPatchesState *)layerToPatchesState from:(DELayerToPatchesState *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setCanvasState:(DECanvasStateModel *)canvasState
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_canvasState, canvasState);
  const auto oldValue = _canvasState;
  _canvasState = canvasState;
  [self canvasStateDidChange:_canvasState from:oldValue];
}

- (void)canvasStateDidChange:(DECanvasStateModel *)canvasState from:(DECanvasStateModel *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setDevice:(DEDeviceInfo *)device
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_device, device);
  const auto oldValue = _device;
  _device = device;
  [self deviceDidChange:_device from:oldValue];
}

- (void)deviceDidChange:(DEDeviceInfo *)device from:(DEDeviceInfo *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_deviceColor, deviceColor);
  const auto oldValue = _deviceColor;
  _deviceColor = deviceColor;
  [self deviceColorDidChange:_deviceColor from:oldValue];
}

- (void)deviceColorDidChange:(NSString *)deviceColor from:(NSString *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setSystemLookup:(DESystemLookup *)systemLookup
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_systemLookup, systemLookup);
  const auto oldValue = _systemLookup;
  _systemLookup = systemLookup;
  [self systemLookupDidChange:_systemLookup from:oldValue];
}

- (void)systemLookupDidChange:(DESystemLookup *)systemLookup from:(DESystemLookup *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setPrototypeNameLookup:(DEPatchPrototypeNameLookup *)prototypeNameLookup
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_prototypeNameLookup,
                                                                                        prototypeNameLookup);
  const auto oldValue = _prototypeNameLookup;
  _prototypeNameLookup = prototypeNameLookup;
  [self prototypeNameLookupDidChange:_prototypeNameLookup from:oldValue];
}

- (void)prototypeNameLookupDidChange:(DEPatchPrototypeNameLookup *)prototypeNameLookup
                                from:(DEPatchPrototypeNameLookup *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setInterfaceHidden:(BOOL)interfaceHidden
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_interfaceHidden,
                                                                                        interfaceHidden);
  const auto oldValue = _interfaceHidden;
  _interfaceHidden = interfaceHidden;
  [self interfaceHiddenDidChange:_interfaceHidden from:oldValue];
}

- (void)interfaceHiddenDidChange:(BOOL)interfaceHidden from:(BOOL)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setEvaluationTimes:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_evaluationTimes,
                                                                                        evaluationTimes);
  const auto oldValue = _evaluationTimes;
  _evaluationTimes = evaluationTimes;
  [self evaluationTimesDidChange:_evaluationTimes from:oldValue];
}

- (void)evaluationTimesDidChange:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
                            from:(DIdentifierDictionary<NSNumber *> *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setObservedLoopValues:(LoopValues *)observedLoopValues
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_observedLoopValues,
                                                                                        observedLoopValues);
  const auto oldValue = _observedLoopValues;
  _observedLoopValues = observedLoopValues;
  [self observedLoopValuesDidChange:_observedLoopValues from:oldValue];
}

- (void)observedLoopValuesDidChange:(LoopValues *)observedLoopValues from:(LoopValues *)oldValue
{
  // Override in subclasses to respond to changes.
}

- (void)setHoveredLayers:(nullable NSArray<NSNumber *> *)hoveredLayers
{
}

- (void)updatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
}

- (void)updateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
{
}

- (void)updateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
}

- (void)updateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
}

- (void)updateErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
}

- (void)updateContainerLoopIndex:(NSUInteger)loopIndex loopCount:(NSUInteger)loopCount
{
}

#pragma mark - Editing

- (void)deleteSelection
{
  [_editorInterface deleteSelection];
}

- (void)duplicateSelection
{
  [_editorInterface duplicateSelection];
}

- (void)didInsertPatches:(NSSet<DEPatchInstance *> *)patchInstances
              portValues:(NSDictionary<NSNumber *, DEValue *> *)portValues
{
}

- (void)didDeletePatches:(NSSet<DEPatchInstance *> *)patchInstances
{
}

- (DEPatchSelectionType)currentSelectionType
{
  DEPatchContainer *currentContainer = self.currentContainer;
  return currentContainer ? [self.focus selectionTypeInCurrentContainer:currentContainer] : DEPatchSelectionEmpty;
}

#pragma mark - NSResponder

- (void)flagsChanged:(NSEvent *)event
{
  [[NSNotificationCenter defaultCenter] postNotificationName:DEKeyboardFlagsChangedNotification
                                                      object:self
                                                    userInfo:@{DEKeyboardFlagsChangedEventKey : event}];
}

- (void)keyDown:(NSEvent *)event
{
  if ([self.shortcutRouter handleSpecialHotkeysWithEvent:event]) {
    return;
  }
  // Potential hotkey, but start handling at our view level and bubble up if needed
  NSEvent *previousKeyDownEventBeingInterpreted = self.keyDownEventBeingInterpreted;
  self.keyDownEventBeingInterpreted = event;
  // patternlint-disable-next-line try-catch-in-mm
  @try {
    [self.view interpretKeyEvents:@[ event ]];
  } @finally {
    self.keyDownEventBeingInterpreted = previousKeyDownEventBeingInterpreted;
  }
}

- (void)keyUp:(NSEvent *)event
{
  if ([self.shortcutRouter handleReleaseSpecialHotKeysWithEvent:event]) {
    return;
  }

  [super keyUp:event];
}

- (void)insertText:(id)insertString
{
  NSEvent *event = self.keyDownEventBeingInterpreted ?: [NSApp currentEvent];
  if (event.type != NSEventTypeKeyDown) {
    return;
  }

  [self.shortcutRouter handleHotkey:insertString event:event];
}

- (void)delete:(id)sender
{
  [self deleteSelection];
}

- (void)deleteForward:(id)sender
{
  [self deleteSelection];
}

- (void)deleteBackward:(id)sender
{
  [self deleteSelection];
}

- (void)duplicate:(id)sender
{
  [self duplicateSelection];
}

- (void)undoManagerWillUndo:(DEUndoManager *)undoManager
{
}

- (void)undoManagerDidUndo:(DEUndoManager *)undoManager
{
}

- (void)undoManagerWillRedo:(DEUndoManager *)undoManager
{
}

- (void)undoManagerDidRedo:(DEUndoManager *)undoManager
{
}

- (BOOL)validateUserInterfaceItem:(nonnull id<NSValidatedUserInterfaceItem>)item
{
  const SEL action = item.action;
  if (action == @selector(duplicate:) || action == @selector(copy:) || action == @selector(cut:) ||
      action == @selector(delete:)) {
    return self.focus.selectedPatches.count > 0;
  }
  return YES;
}

@end
