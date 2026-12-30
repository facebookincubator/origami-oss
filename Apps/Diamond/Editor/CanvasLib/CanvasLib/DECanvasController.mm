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

#import "DECanvasController.h"
#import "DECanvasController+DEAnalytics.h"

#import <map>
#import <optional>

#import <unordered_set>

#import <Carbon/Carbon.h>
#import <Common/DRCursor.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DebugCore/DebugCore.h>
#import <DesktopUIUtils/NSArray+DESelection.h>
#import <DesktopUIUtils/NSImage+Color.h>
#import <EditorLib/DECanvasProspectiveLayoutManager.h>
#import <EditorLib/DEComponentUnlinkBannerView.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorBannerContainerViewController.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEEditorShortcutRouter.h>
#import <EditorLib/DEEditorStatusHostView.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInteractionMenu.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DELayer+VisualLayout.h>
#import <EditorLib/DELayerContextMenu.h>
#import <EditorLib/DELayerEditorSurfaceController+DEAnalytics.h>
#import <EditorLib/DELayerEditorSurfaceController+DELayerContextMenu.h>
#import <EditorLib/DELayerScrubbingDelegateProtocol.h>
#import <EditorLib/DELayout.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEModelController+Query.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchModel+PortCategories.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEQPLTimedAction.h>
#import <EditorLib/DERendererInspector+Utils.h>
#import <EditorLib/DEVisualLayout.h>
#import <EditorLib/DEVisualLayoutReorderOperation.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEModel.h>
#import <EditorUtils/DECanvasProperty.h>
#import <EditorUtils/DECharacterToOpacityFormatter.h>
#import <EditorUtils/DEComponentIndexPath.h>
#import <EditorUtils/DEConnectionDraggingTarget.h>
#import <EditorUtils/DEGestureUtils.h>
#import <EditorUtils/DEUndoManager.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Log/DLog.h>
#import <Model/DECanvasEditorData+Utils.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentAndValues+Utils.h>
#import <Model/DEComposition.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEIdentifier.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchContainer+Traversal.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEValue.h>
#import <Model/DEValueFormatter.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <DiamondPreferences/DEPreferences.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRRenderer.h>
#import <Renderer/DREditingLayerInfo.h>
#import <Renderer/DREvaluator.h>
#import <Renderer/DRRenderStateInspector.h>
#import <RendererBase/DRImage.h>
#import <Utils/CGGeometry+DAdditions.h>
#import <Utils/DDefines.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSEnumerator+DAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <ViewUtils/DEGraphicsUtils.h>
#import <ViewUtils/DEPopover.h>
#import <ViewUtils/NSMenu+DelayedPopUp.h>
#import <ViewUtils/NSView+BackingScaleFactor.h>
#import <boost/bimap.hpp>
#import <diamond/core/didentifier_component_mapping.h>
#import <diamond/foundation/builtins.h>
#import <diamond/foundation/layer_defaults.h>
#import <folly/MapUtil.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DECanvasArtboardDragController.h"
#import "DECanvasComponentStyle.h"
#import "DECanvasControlsView.h"
#import "DECanvasDrawingToolbarItem.h"
#import "DECanvasEditingLayerInfo.h"
#import "DECanvasGuidesModel.h"
#import "DECanvasHitTestFilter.h"
#import "DECanvasLayerManipulationView.h"
#import "DECanvasLayerMeasurementController.h"
#import "DECanvasLayerModel.h"
#import "DECanvasLayerState.h"
#import "DECanvasManipulationInfo.h"
#import "DECanvasManipulator.h"
#import "DECanvasMoveLayerOperation.h"
#import "DECanvasResizeAndMoveLayerOperation.h"
#import "DECanvasResizeLayerOperation.h"
#import "DECanvasResponder.h"
#import "DECanvasRotateLayerOperation.h"
#import "DECanvasScreenStateCreator.h"
#import "DECanvasSelection.h"
#import "DECanvasSelectionModel.h"
#import "DECanvasStateManipulationView.h"
#import "DECanvasStatePositionManager.h"
#import "DECanvasStateRenderersView.h"
#import "DECanvasStateTitlesView.h"
#import "DECanvasTextEditingController.h"
#import "DECanvasToolRecognizer.h"
#import "DECanvasToolbarItem.h"
#import "DECanvasToolbarItemManager.h"
#import "DECanvasTooltipInfo.h"
#import "DECanvasTooltipView.h"
#import "DECanvasValidateSelection.h"
#import "DECanvasView.h"
#import "DELayerHandlesView.h"
#import "DELayerPortMenuItemView.h"
#import "DELayerResizeGestureRecognizer.h"
#import "DELayerRotateGestureRecognizer.h"
#import "DEPanGestureRecognizer.h"
#import "DEPatchPublishPortMenu.h"
#import "DESnappingGuide.h"

@class DEEditorViewController;

@class DECanvasTool;

static NSString *const kDECanvasToolsTouchBarIdentifier = @"com.facebook.origami.canvastools";

#define DCanvasReturnIfEventIsntInCanvasView(event)                                                                    \
  if (!CGRectContainsPoint(self.view.bounds, [self.view convertPoint:event.locationInWindow fromView:nil])) {          \
    return;                                                                                                            \
  }

#define CANVAS_LOGGING 0

#if CANVAS_LOGGING
#define LOG_EVENT() DLogDebug(@"%@ %s", self.class, sel_getName(_cmd))
#define LOG_GESTURE_EVENT() DLogDebug(@"%@ %s %@", self.class, sel_getName(_cmd), DEGestureStateName(gesture.state))
#define CANVAS_LOG(...) NSLog(__VA_ARGS__)
#else
#define LOG_EVENT()
#define LOG_GESTURE_EVENT()
#define CANVAS_LOG(...)
#endif

#pragma mark - Helper Functions

static const CGPoint overlayOffsetFromCursor = (CGPoint) {10, -20};

struct DERendererInfo {
  DEIdentifier identifier = DEIdentifierInvalid;
  DERendererInspector *rendererInfo = nil;
  NSView *view;
};

struct DELayerManipulationState {
  DEFloatVec3 initialDragPosition = {0.0, 0.0, 0.0};
};

struct DECanvasStateStyle {
  NSColor *foregroundColor = nil;
  NSColor *backgroundColor = nil;
};

struct DECanvasHoveredLayer {
  BOOL hoverWasSetOutsideOfCanvas = false;
  NSArray<NSNumber *> *hoveredLayers = nil;
};

struct DECanvasRendererLayerCorrespondence {
  DERendererInspector *rendererInfo = nil;
  BOOL rendererIsPaused = YES;
  diamond::engine::RenderLayer layer = diamond::engine::invalidRenderLayer();
};

typedef NS_OPTIONS(uint8_t, DECanvasVisualOverlays) {
  DECanvasVisualOverlaysNone = 0,
  DECanvasVisualOverlaysGuides = 1 << 0,
  DECanvasVisualOverlaysToolTip = 1 << 1,
};

typedef NS_ENUM(NSInteger, DESelectionDirection) {
  DESelectionDirectionForwards,
  DESelectionDirectionBackwards,
};

inline bool operator==(const CGRect &a, const CGRect &b)
{
  return CGRectEqualToRect(a, b);
}

#pragma mark - DECanvasController

@interface DECanvasController () <DECanvasResponder,
                                  DECanvasViewDelegate,
                                  DECanvasToolInterface,
                                  DEEditorHotkeyHandler,
                                  DELayerContextMenuDelegate,
                                  NSTouchBarDelegate,
                                  DECanvasTextEditingControllerDelegate,
                                  DEVisualLayoutInterface,
                                  DEEditorObserver,
                                  DELayerScrubbingDelegateProtocol,
                                  DEPatchBackStackObserver>

@property (nonatomic, copy) NSArray *states;
@property (nonatomic) DEIdentifier manipulatedLayerModelIdentifier;

/**
 If this is set the item will be shown as selected in the toolbar. This is good for drawing tools.
 Items that don't need to keep state (e.g. inserting a Glyph) might not stay selected
 */
@property (nonatomic, strong) id<DECanvasToolbarItem> selectedToolbarItem;
@property (nonatomic, strong) DECanvasDrawingToolbarItem *selectedDrawingTool;
@property (nonatomic, strong) DECanvasView *view;
@property (nonatomic) DEIdentifier currentCanvasStateIdentifier;

@property (nonatomic, strong) DEComposition *composition;
@end

@implementation DECanvasController {
@package
  // States
  DEIdentifier _renamingStateId;
  CGPoint _initialDraggingStatePosition;
  BOOL _movingArtboardOrState;
  BOOL _hasCalculatedInitialTransform;
  DECanvasArtboardDragController *_artboardDragController;

  DECanvasProspectiveLayoutManager *_prospectiveLayoutManager;
  DEVisualLayoutReorderOperation *_visualLayoutReorderOperation;

  // This flag is a little loosey-goosey but that is okay. It can be raised to measure a frame for a continuous interaction,
  // like a drag. It is okay if it occasionally is raised and not used immediately because that will just result in one
  // extra measurement of some interaction in the future. Used for several types of continuous interactions. nbd
  BOOL _analyzePerformanceOfNextContinuousOperation;

  // Holds information about what layers can be hit in certain artboards/states/contexts. Don't access this directly because
  // it is lazily computed. Use the getter method -hitTestFilter
  DECanvasHitTestFilter *_lazyHitTestFilter;

  __kindof DRRenderer *_currentStateRenderer;

  // Selection
  DECanvasSelection *_currentSelection;
  NSArray *_selectedLayerIdsWithPositionProperty;
  CGRect _unionSelectionRect;
  CGRect _focusedParentLayerFrame;

  // We store this as a struct which can tell us if this was set by canvas or externally
  // If this was set externally then hovering over an invalid layer won't cause the hover to be removed
  DECanvasHoveredLayer _canvasHoveredLayer;

  NSMutableDictionary<NSNumber *, DECanvasEditingLayerInfo *> *_editingLayerInfoById;

  BOOL _spaceDown;

  DEIdentifier _focusedLayerIdentifier;
  DECanvasLayerModel *_manipulatedLayerParentModel;
  DECanvasLayerModel *_manipulatedLayerModel;
  NSArray<DECanvasLayerModel *> *_selectedLayerModels;

  DECanvasManipulator *_manipulator;

  // Canvas Toolbar Items & Drawing Tools
  DECanvasToolbarItemManager *_toolbarItemManager;
  id<DECanvasToolRecognizer> _currentToolRecognizer;
  DECanvasManipulationInfo *_currentToolManipulationInfo;

  // Overlay tooltip
  DECanvasTooltipView *_tooltipView;

  // Drag to select
  BOOL _draggingToSelect;
  CGRect _dragSelectionRect;
  CGPoint _dragSelectionOrigin;
  CGPoint _dragSelectionExtent;

  // Measurements
  DECanvasLayerMeasurementController *_measurementController;

  // Editing stuff
  BOOL _optionDragging;
  DECanvasTextEditingController *_textEditingController;
  DEIdentifier _beginTextEditingIdentifier;
  DEIdentifier _beginTextEditingPortIdentifier;

  // Duplicating patches causes us to focus ALL patches that were duplicated.
  // After patches have been duplicated we want to ensure we only focus patches that share the same parent as the layer being duplicated
  // Otherwise we can end up in a case where option dragging tries to move children inside of a duplicated group
  DEIdentifier _optionDraggingSelectionParent;

  // Handle dragging
  BOOL _scaleDragging;
  CGFloat _scaleDraggingStartScale;

  BOOL _sizeDragging;

  BOOL _rotationDragging;
  DEFloat _rotationGestureStartRotation;
  DEFloat _rotationDraggingStartRotation;

  DEEngineBridge *_engineBridge;

  DECharacterToOpacityFormatter *_opacityFormatter;

  // Components
  BOOL _needsComponentUpdate;

  NSSegmentedControl *_touchBarControl;

  CGPoint _minimumStatePosition;
  DECanvasStatePositionManager *_canvasStatePositionManager;
  folly::F14FastMap<DEIdentifier, CGSize> _naturalSizesOfArtboards;
  folly::F14FastMap<DEIdentifier, CGRect> _stateFrames;

  NSHashTable<id<DECanvasDrawingToolObserver>> *_drawingToolObservers;
  DEComposition *_composition;

  DECanvasComponentStyle *_style;

  // Bidirectional map of stateID to patchID for each state.
  boost::bimap<DEIdentifier, DEIdentifier> _stateIDToPatchID;

  // Whether canvas as a whole is currently enabled.
  BOOL _enabled;
}

@dynamic view;

- (instancetype)init
{
  self = [super init];
  if (self) {
    _enabled = YES;
  }
  return self;
}

+ (NSString *)splitViewItemIdentifier
{
  return @"canvasEditor";
}

- (void)loadView
{
  DECanvasView *canvasView = [[DECanvasView alloc] initWithFrame:CGRectZero];

  canvasView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  canvasView.delegate = self;
  self.view = canvasView;
}

- (void)viewDidLoad
{
  [super viewDidLoad];

  _canvasStatePositionManager = [DECanvasStatePositionManager new];

  // Keep an engine bridge around as canvas uses this directly
  _engineBridge = self.document.engineBridge;

  _opacityFormatter = [DECharacterToOpacityFormatter new];

  _toolbarItemManager = [DECanvasToolbarItemManager new];

  _editingLayerInfoById = [NSMutableDictionary dictionary];

  auto __weak weakSelf = self;
  [_toolbarItemManager loadToolbarItemsWithCompletion:^(std::vector<std::vector<id<DECanvasToolbarItem>>> items) {
    // Force our touchbar to also update
    weakSelf.touchBar = nil;
  }];

  // Register ourselves as a handler for hotkeys
  [self.shortcutRouter addHandlerForHotkeys:self];

  // Set up initial properties for UI layers
  self.view.canvasLayerManipulationView.canvasResponder = self;
  self.view.canvasStateManipulationView.portValuesManager = self.portValuesManager;
  self.view.canvasStateManipulationView.canvasResponder = self;
  self.view.canvasStateRenderersView.engineBridge = self.document.engineBridge;
  self.view.canvasStateRenderersView.canvasResponder = self;
  self.view.canvasStateTitlesView.canvasResponder = self;

  [self.editorInterface.connectionManager registerConnectionTarget:self];

  // Center the views when loading.
  [self.view centerAndFitCanvas];

  _drawingToolObservers = [NSHashTable weakObjectsHashTable];

  self.scrubbingDelegate = self;

  [self.editor addEditorObserver:self];
}

- (void)dealloc
{
  [self.editor removeEditorObserver:self];
}

#pragma mark - Document life cycle notifications

- (void)documentIsReadyForInteraction
{
  [super documentIsReadyForInteraction];
  [self.patchBackStack addObserver:self];

  self.view.canvasStateRenderersView.topObservedInstancePath = self.patchBackStack.topObservedInstancePath;
}

- (void)documentWillClose
{
  [super documentWillClose];
  [self.patchBackStack removeObserver:self];
}

- (void)makeCanvasViewFirstResponder
{
  [self.view.window makeFirstResponder:self.view];
}

- (BOOL)canvasIsEnabledForCurrentContainer:(nullable DEPatchContainer *)currentContainer
{
  // If patch is either the root or a main component, then canvas is enabled for this patch.
  return (self.modelController.editor.currentContainer != nil);
}

#pragma mark - DEEditorHotkeyHandler

- (BOOL)handleHotkey:(NSString *)hotkey withEvent:(NSEvent *)e
{
  if (self.focus.responder != DEEditorResponderLayers) {
    return NO;
  }

  if (hotkey.length > 0) {
    unichar character = [hotkey characterAtIndex:0];
    if ([_opacityFormatter characterIsValidDigit:character]) {
      CGFloat opacity = [_opacityFormatter appendCharacterAndFormatAsOpacity:character];
      [self updateSelectionWithOpacity:opacity];
      return YES;
    }
  }

  return NO;
}

- (BOOL)handleSpecialHotkeyWithEvent:(NSEvent *)event
{
  if (!event.isARepeat) {
    // This will force the canvas measure layer to check if it needs to be displayed
    [self _invalidateMouseEvents:event];
  }

  if (self.focus.responder != DEEditorResponderLayers) {
    return NO;
  }

  NSEventModifierFlags filterModifier = [DEKeyboardHelper filterToSpecialModifiers:event.modifierFlags];
  if (filterModifier == (NSEventModifierFlagShift | NSEventModifierFlagCommand) &&
      [DEKeyboardHelper isKeyName:@"L" forKeycode:event.keyCode]) {
    // Cmd + Shift + L
    DECanvasLayerModel *selectedModel = _selectedLayerModels.firstObject;
    if (selectedModel) {
      [self.editorInterface toggleLockedLayer:selectedModel.identifier];
      return YES;
    }
  } else if (filterModifier == 0 && event.keyCode == kVK_Return) {
    // Just return will enter the layer
    return [self enterLayer];
  } else if (self.focus.target == DEEditorFocusTargetCanvasState &&
             self.focus.selectedCanvasState != DEIdentifierInvalid && filterModifier == NSEventModifierFlagShift &&
             event.keyCode == kVK_Return) {
    // Shift + return when canvas state is selected should rename
    [self canvasBeginRenamingState:self.focus.selectedCanvasState];
    return YES;
  } else {
    id<DECanvasToolbarItem> item = [_toolbarItemManager
      itemForShortcut:[DEKeyboardHelper stringFromKeyCode:event.keyCode modifier:event.modifierFlags]];
    if (item) {
      [NSApp sendAction:item.action to:nil from:item];
      return YES;
    }
  }

  return NO;
}

- (BOOL)handleReleaseSpecialHotkeyWithEvent:(NSEvent *)event
{
  if (!event.isARepeat) {
    // This will force the canvas measure layer to check if it needs to be displayed
    [self _invalidateMouseEvents:event];
  }

  return NO;
}

- (BOOL)enterLayer
{
  if (![self attemptToEnterAsTextLayer]) {
    return [self attemptToEnterAsGroupLayer];
  } else {
    return YES;
  }
}

- (BOOL)attemptToEnterAsGroupLayer
{
  if (!self.currentContainer.supportsCanvasActions) {
    return NO;
  }
  NSArray<NSNumber *> *currentSelection = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
  // Check if it's a group and enter the group
  DELayerHierarchy *layerHierarchy = self.currentContainer.layerHierarchy;

  // Preserve the hierarchyModel when searching for a group.
  __block DELayer *currentHierarchyModel;

  // If we have a multiple selection find the first selected item that has children.
  NSNumber *firstGroup =
    [currentSelection de_firstObjectPassingTest:^BOOL(NSNumber *candidate, NSUInteger idx, BOOL *stop) {
      currentHierarchyModel = [layerHierarchy find:candidate.deIdentifierValue];
      return (currentHierarchyModel.sublayers.count > 0);
    }];

  if (firstGroup) {
    // The first visual element is the last in the sublayer hierarchy because it's in reverse order.
    [self _updateStateSelectionFromKeyboardEvent:[self _canvasStateIDFromLayer:currentHierarchyModel]
                                  selectionState:DECanvasSelectionStateKeyboardPushSelection
                                   selectedLayer:currentHierarchyModel.sublayers.lastObject];
    return YES;
  }

  return NO;
}

- (BOOL)attemptToEnterAsTextLayer
{
  NSArray<NSNumber *> *currentSelection = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
  // If we only have one layer selected and it's a Text Layer, on Enter we should start editing it.
  if (currentSelection.count == 1) {
    DECanvasLayerModel *model = [self canvasLayerModelForIdentifier:currentSelection.firstObject.deIdentifierValue];
    if (model.textProperty) {
      // Initiate editing on this
      [self beginTextEditing:model.identifier textPort:model.textProperty.layerPort.identifier onPoint:nil];
      return YES;
    }
  }

  return NO;
}

- (std::pair<DEIdentifier, std::optional<DEIdentifier>>)_canvasStateAndContainerIDFromLayerIdentifier:
  (DEIdentifier)layerID
{
  const DEIdentifier containerID = _findContainer(self.currentContainer, layerID, _stateIDToPatchID);

  auto ref = _stateIDToPatchID.right.find(containerID);
  if (ref != _stateIDToPatchID.right.end()) {
    return std::make_pair(ref->second, containerID);
  }

  return std::make_pair(DEIdentifierInvalid, std::nullopt);
}

- (DEIdentifier)canvasStateIDFromSelection:(NSArray<NSNumber *> *)selection
{
  for (NSNumber *const layerID in selection) {
    DEIdentifier canvasStateID = DEIdentifierInvalid;
    std::optional<DEIdentifier> containerID = std::nullopt;
    std::tie(canvasStateID, containerID) =
      [self _canvasStateAndContainerIDFromLayerIdentifier:layerID.deIdentifierValue];
    if (containerID.has_value()) {
      return canvasStateID;
    }
  }
  // Default to returning the first canvas state, which is considered the main state.
  return _composition.canvasStates.firstObject.stateID;
}

- (DEIdentifier)_canvasStateIDFromLayer:(DELayer *)layerModel
{
  DEIdentifier canvasStateID = DEIdentifierInvalid;
  std::tie(canvasStateID, std::ignore) = [self _canvasStateAndContainerIDFromLayerIdentifier:layerModel.identifier];
  return canvasStateID;
}

// ESC: We can either cancel the current selected tool
// Or Pop the current selection.
- (void)cancelOperation:(id)sender
{
  if (_selectedToolbarItem) {
    self.selectedToolbarItem = nil;
    self.selectedDrawingTool = nil;
  } else if (self.currentContainer.supportsCanvasActions) {
    NSArray<NSNumber *> *currentSelection = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
    // When working with multiple selection, to keep consistent we pick (somewhat arbitrary) the latest item selected.
    DEIdentifier selectedID = currentSelection.firstObject.deIdentifierValue;

    _focusedLayerIdentifier = DEIdentifierInvalid;

    DELayer *parentLayer = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:selectedID];
    if (parentLayer) {
      _focusedLayerIdentifier = parentLayer.identifier;
    }

    [self _updateStateSelectionFromKeyboardEvent:[self _canvasStateIDFromLayer:parentLayer]
                                  selectionState:DECanvasSelectionStateKeyboardPopSelection
                                   selectedLayer:nil];
  }
}

static DELayer *_nextModel(NSArray<DELayer *> *sublayers, DEIdentifier referenceID, BOOL isForward)
{
  DELayer *currentModel = [sublayers de_firstObjectPassingTest:^BOOL(DELayer *candidate, NSUInteger idx, BOOL *stop) {
    return (candidate.identifier == referenceID);
  }];

  return [sublayers
    firstObjectPassingTest:^BOOL(DELayer *candidate, NSUInteger idx, BOOL *stop) {
      return YES;
    }
          relativeToObject:currentModel
               inDirection:isForward
                  wrapping:YES];
}

- (void)_selectLayerInDirection:(DESelectionDirection)direction
{
  NSArray<NSNumber *> *currentSelection = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
  DEIdentifier selectedID = currentSelection.firstObject.deIdentifierValue;

  // Find the parent of the selected item.
  DELayer *parentLayer = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:selectedID];
  DEReportWarningIfTrue(!parentLayer || parentLayer.isTopLevelHierarchy,
                        @"Parent for layer: %llu was not found or it's not a layer",
                        selectedID);

  // The visual order is reversed from the sublayer hierarchy, to layout properly which layer is in front on which.
  // Therefore natural direction is changed.
  DELayer *nextModel = _nextModel(parentLayer.sublayers, selectedID, direction != DESelectionDirectionForwards);

  if (nextModel) {
    [self _updateStateSelectionFromKeyboardEvent:[self _canvasStateIDFromLayer:nextModel]
                                  selectionState:DECanvasSelectionStateKeyboardPushSelection
                                   selectedLayer:nextModel];
  }
}

// SHIFT+TAB: Moves the selection to the previous sibling in the layer hierarchy
- (void)insertBacktab:(id)sender
{
  if (self.currentContainer.supportsCanvasActions) {
    [self _selectLayerInDirection:DESelectionDirectionBackwards];
  }
}

// TAB: Moves the selection to the next sibling in the layer hierarchy
- (void)insertTab:(id)sender
{
  if (self.currentContainer.supportsCanvasActions) {
    [self _selectLayerInDirection:DESelectionDirectionForwards];
  }
}

#pragma mark - State Frames

- (CGRect)_computeStateFrame:(DECanvasStateModel *const)state
{
  const auto stateID = state.stateID;
  const CGSize naturalSize = folly::get_default(_naturalSizesOfArtboards, stateID, CGSizeZero);

  // If we do not have any information for this state, it could be too early to compute or
  // we could have reset it and are waiting to reload from the composition.
  const auto optionalOrigin = [_canvasStatePositionManager positionForState:stateID];
  if (!optionalOrigin.has_value()) {
    return CGRectNull;
  }

  const CGPoint origin = (CGPoint) {
    .x = optionalOrigin->x - _minimumStatePosition.x,
    .y = optionalOrigin->y - _minimumStatePosition.y,
  };

  CGSize size = state.resizableSize;

  // This means auto width
  if (diamond::math::FloatIsZero(size.width)) {
    if (state.isScreen) {
      size.width = self.device.defaultInterfaceOrientationScreenSize.width;
    } else {
      size.width = naturalSize.width;
    }
  }

  if (diamond::math::FloatIsZero(size.height)) {
    if (state.isScreen) {
      size.height = self.device.defaultInterfaceOrientationScreenSize.height;
    } else {
      size.height = naturalSize.height;
    }
  }

  // If the size is zero then we should use the default size that comes from Device Info.
  if (CGSizeEqualToSize(size, CGSizeZero)) {
    // NOTE: The renderer in canvas is based on the default interface orientation, not the current one,
    // so we want the default screen size which is unrotated and rotate it if the default interface
    // orientation is rotated.
    size = self.device.defaultInterfaceOrientationScreenSize;
  }

  return (CGRect) {
    .origin = origin,
    .size = size,
  };
}

- (void)_updateStateFrames
{
  folly::F14FastMap<DEIdentifier, CGRect> stateFrames;
  for (DECanvasStateModel *const state in _composition.canvasStates) {
    const CGRect stateFrame = [self _computeStateFrame:state];
    if (!CGRectIsNull(stateFrame)) {
      stateFrames[state.stateID] = stateFrame;
    }
  }

  if (_stateFrames == stateFrames) {
    return;
  }

  _stateFrames = stateFrames;
  [self _propagateStateFrameChange];
}

- (void)_updateStateFrameForStateID:(DEIdentifier)stateID
{
  DECanvasStateModel *const state = [_composition.canvasStates
    de_firstObjectPassingTest:^BOOL(DECanvasStateModel *candidateState, NSUInteger idx, BOOL *stop) {
      return candidateState.stateID == stateID;
    }];
  if (!state) {
    return;
  }

  const CGRect stateFrame = [self _computeStateFrame:state];
  if (CGRectIsNull(stateFrame)) {
    return;
  }

  BOOL stateFrameChanged = NO;

  auto stateFrameIt = _stateFrames.find(stateID);
  if (stateFrameIt == _stateFrames.end()) {
    _stateFrames[stateID] = stateFrame;
    stateFrameChanged = YES;
  } else if (!CGRectEqualToRect(stateFrame, stateFrameIt->second)) {
    stateFrameIt->second = stateFrame;
    stateFrameChanged = YES;
  }

  if (stateFrameChanged) {
    [self _propagateStateFrameChange];
  }
}

- (void)_propagateStateFrameChange
{
  self.view.stateFrames = _stateFrames;
}

#pragma mark - Editor Surface Changes

// TODO: update this method to be notified when the composition has changed.
- (void)currentContainerDidChange:(DEPatchContainer *)currentContainer from:(DEPatchContainer *)oldValue
{
  _hasCalculatedInitialTransform = NO;

  // Propagate whether canvas is enabled or not.
  const BOOL canvasEnabled = [self canvasIsEnabledForCurrentContainer:currentContainer];
  self.view.canvasStateManipulationView.hidden = !canvasEnabled;
  self.view.canvasStateTitlesView.hidden = !canvasEnabled;
  self.view.canvasStateRenderersView.hidden = !canvasEnabled;

  self.composition = self.modelController.composition;

  [self _invalidateActiveRenderer];
  [self _invalidateHitTestFilter];
  [self _invalidateComponentStyle];
  [self _invalidateMinimumStatePosition];
  [self _invalidateVisualManipulationStateForPatchOrFocusChange];
}

- (void)canvasStateDidChange:(DECanvasStateModel *)canvasState from:(DECanvasStateModel *)oldValue
{
  _currentCanvasStateIdentifier = canvasState.stateID;
  [self _invalidateTextEditing];

  // Invalidate our current renderer - it will be updated the next time we call self.activeRenderer
  [self _invalidateActiveRenderer];

  // Pass this to our view so it can re-calculate a view transform for visual editing
  self.view.state = canvasState;

  [self _invalidateComponentStyle];
  [self _rebuildVisualManipulationState];
}

- (void)focusDidChange:(DEEditorFocus *)focus from:(DEEditorFocus *)oldValue
{
  // Don't do anything if the target is a Text Selection.
  if (focus.target == DEEditorFocusTargetText) {
    return;
  }

  if (focus.responder != DEEditorResponderLayers) {
    // Invalidate our focus
    [self _invalidateCurrentFocus];
  }

  if ([focus containsAnyPatch:_canvasHoveredLayer.hoveredLayers]) {
    [self.editorInterface setHoveredLayer:DEIdentifierInvalid];
  }

  // If our focus has changed to a layer we are not editing then stop editing text
  if ([_textEditingController textEditingShouldEndWithFocusChange:focus]) {
    [self _invalidateTextEditing];
  }

  // Pass the focus to our value applicator
  [self _invalidateComponentStyle];
  [self _invalidateVisualManipulationStateForPatchOrFocusChange];

  if (focus.target != DEEditorFocusTargetPatch) {
    [_prospectiveLayoutManager cancelPropspectiveLayout];
    _prospectiveLayoutManager = nil;
  }

  // If we are currently showing measurements then we need to update the inputs into our controllers
  if (_measurementController) {
    [_measurementController updateMeasuringAfterFocusChange:_selectedLayerModels];
  }
}

- (void)setHoveredLayers:(nullable NSArray<NSNumber *> *)hoveredLayers
{
  _canvasHoveredLayer = {.hoverWasSetOutsideOfCanvas = true, .hoveredLayers = hoveredLayers};
  [self _invalidateHoveredLayer];
}

- (void)deviceDidChange:(DEDeviceInfo *)device from:(DEDeviceInfo *)oldValue
{
  // Device can be used to determine size, so recompute all the state frames.
  [self _updateStateFrames];

  self.view.canvasStateManipulationView.device = device;
  self.view.canvasStateRenderersView.device = device;
}

- (CGFloat)deviceScreenScale
{
  return self.editorInterface.deviceScreenScale;
}

- (CGSize)deviceScreenSize
{
  return self.device.screenSize;
}

- (void)setPosition:(CGPoint)position ofState:(DEIdentifier)state
{
  [_canvasStatePositionManager setPosition:position forState:state];
  [self _updateStateFrameForStateID:state];
}

- (void)centerArtboard:(DEIdentifier)artboardId
{
  [self centerArtboardOrStateWithIdentifier:artboardId animated:YES];
}

- (void)setZoom:(CGFloat)magnification
{
  self.view.magnification = magnification;
}

- (DEInsertionModel *)_artboardInsertionModelForPatch:(DEPatchInstance *)patch
                                              current:(DEInsertionModel *)current
                                             position:(CGPoint)position
                                                 size:(CGSize)size
{
  // Track if this patch matches a Screen creator. If so we should also insert an artboard for this layer
  NSString *platform = self.device.platform;
  NSString *screenPrototype = platform ? [DECanvasScreenStateCreator layerPrototypeForArtboardWithPlatform:platform]
                                       : DEPatchPrototypeScreenDesktop;
  if ([screenPrototype isEqualToString:patch.prototype]) {
    return [DECanvasScreenStateCreator modelByCreatingArtboardForLayer:patch
                                                     suggestedPosition:position
                                        currentContainerInsertionModel:current
                                                          absoluteSize:size]
      ?: current;
  }
  return current;
}

- (DEInsertionModel *)insertionModel:(DEInsertionModel *)model afterInsertingPatch:(DEPatchInstance *)patch
{
  DEInsertionModel *newModel = [self _artboardInsertionModelForPatch:patch
                                                             current:model
                                                            position:self.modelController.suggestedPositionOfNewArtboard
                                                                size:CGSizeZero];
  // If the model changed, then there was an artboard inserted and we should log it.
  if (newModel != model) {
    [self trackArtboardCreatedForArtboardCountAfterInsertion:_composition.canvasStates.count + 1];
  }

  return newModel;
}

- (DEInsertionModel *)insertionModel:(DEInsertionModel *)model afterPastingPatches:(NSArray<DEPatchInstance *> *)patches
{
  // Add a new state model for this layer if needed. If we are option dragging an existing artboard then we need
  // to position it at the position of the original state
  const BOOL optionDragging = _artboardDragController && _artboardDragController.waitingToDuplicateArtboard;
  CGPoint position = CGPointZero;
  CGSize size = CGSizeZero;
  if (optionDragging) {
    const auto v = [_canvasStatePositionManager positionForState:self.canvasState.stateID];
    if (v.has_value()) {
      position = v.value();
    }
    // Set the size to mimic the artboard we are duplicating
    size = self.canvasState.resizableSize;
  } else {
    size = self.device.defaultInterfaceOrientationScreenSize;
    position = [self.modelController suggestedPositionOfNewArtboard];
  }

  for (DEPatchInstance *subpatch in patches) {
    // Is this an artboard?
    if (!subpatch.isArtboard) {
      continue;
    }

    // Create the new artboard
    DEInsertionModel *withArtboard = [self _artboardInsertionModelForPatch:subpatch
                                                                   current:model
                                                                  position:position
                                                                      size:size];
    if (withArtboard != model) {
      model = withArtboard;
      if (!optionDragging) {
        // Shift for any subsequent artboards being inserted.
        const CGSize offset = [DEModelController offsetForNewArtboard];
        position = CGPointMake(position.x + size.width + offset.width, position.y + offset.height);
      }
    }

    DEPatchInstance *newArtboard = [withArtboard.patch findPatchWithIdentifier:subpatch.identifier];
    DEIdentifier newState = newArtboard.editorData.canvasEditorData.identifier;

    // If we're copying then we need to update our drag controller state with the new state identifier
    if (_artboardDragController && _artboardDragController.waitingToDuplicateArtboard) {
      [_artboardDragController artboardWasDuplicatedWithNewIdentifier:newState];

      // Focus our new state
      model = [model insertionModelWithFocus:[DEEditorFocus canvasState:newState patchID:newArtboard.identifier]];
    }

    // Track the duplicated artboard.
    [self trackArtboardCreatedForArtboardCountAfterInsertion:_composition.canvasStates.count + 1];
  }
  return model;
}

- (void)interfaceHiddenDidChange:(BOOL)interfaceHidden from:(BOOL)oldValue
{
  self.view.canvasControlsView.hidden = interfaceHidden;
}

#pragma mark - Connection Dragging

- (BOOL)connectionManagerCanBegin:(DEEditorConnectionManager *)manager
{
  return [self.editorInterface canEditCurrentContainer];
}

- (void)connectionManagerEndedConnectionDragging:(DEEditorConnectionManager *)manager
{
  _canvasHoveredLayer = {false, nil};
  [self _invalidateHoveredLayer];
}

- (void)connectionManagerEndedDraggingWithoutTarget:(DEEditorConnectionManager *)manager
{
  // no-op
}

- (DEConnectionDragTargetResult)connectionManager:(DEEditorConnectionManager *)manager
                draggingTargetForLocationInWindow:(CGPoint)locationInWindow
                                 lastTargetResult:(nullable DEConnectionDraggingTarget *)lastTargetResult
{
  // Ensure the window point is in our bounds before continuing
  if (![self.view hitTest:[self.view.superview convertPoint:locationInWindow fromView:nil]]) {
    return {};
  }

  // Convert the point to canvas and see what we hit
  CGPoint canvasPoint = [self.view.scrollDocumentView convertPoint:locationInWindow fromView:nil];
  const DERendererInfo rendererInfo = [self rendererForPoint:canvasPoint];
  if (rendererInfo.identifier == DEIdentifierInvalid) {
    return {}; // Nothing hit
  }

  BOOL deepSelect = NSApp.currentEvent.commandIsDown;
  DEIdentifier hit = [self layerToHitAtCanvasPoint:canvasPoint
                                          renderer:rendererInfo
                                        deepSelect:deepSelect
                                            parent:DEIdentifierInvalid];
  DEConnectionDraggingTarget *target = nil;
  if (hit != DEIdentifierInvalid) {
    target = [DEConnectionDraggingTarget targetWithResponder:DEEditorResponderLayers
                                                       ports:@[]
                                                       patch:hit
                                                   component:NSNotFound];
    _canvasHoveredLayer = {false, @[ @(hit) ]};
  } else {
    _canvasHoveredLayer = {false, nil};
  }
  [self _invalidateHoveredLayer];
  DEConnectionDragTargetResult mfi_tmp = {};
  mfi_tmp.target = target;
  return mfi_tmp;
}

#pragma mark - Properties

- (void)setInvertedZoomDirection:(BOOL)invertedZoomDirection
{
  self.view.invertedZoomDirection = invertedZoomDirection;
}

- (BOOL)invertedZoomDirection
{
  return self.view.invertedZoomDirection;
}

- (DERendererInspector *)rendererInfoForStateID:(DEIdentifier)stateID
{
  DEReportMustFixIfNotMainThread();
  DRRenderer *renderer = [self.view rendererForStateID:stateID];

  if (renderer.evaluator.renderStateInspector) {
    return [DERendererInspector newWithInspector:renderer.evaluator.renderStateInspector
                          rootRendererIdentifier:renderer.renderRootIdentifier
                                    canvasStates:self.modelController.composition.canvasStates];
  }

  return nil;
}

- (DRRenderer *)activeRenderer
{
  if (!_currentStateRenderer) {
    _currentStateRenderer = [self.view rendererForStateID:self.canvasState.stateID];
  }
  if (_currentStateRenderer) {
    // Prefer the Viewer if the current renderer is paused (it is likely off screen / being ignored)
    DRRenderer *viewerRender = self.editorInterface.viewerRenderer;

    if (_currentStateRenderer.paused && !viewerRender.paused) {
      return viewerRender;
    } else {
      return _currentStateRenderer;
    }
  } else {
    return self.editorInterface.viewerRenderer;
  }
}

- (nullable DERendererInspector *)activeRenderStateInfo
{
  if (self.activeRenderer.evaluator.renderStateInspector) {
    return [DERendererInspector newWithInspector:self.activeRenderer.evaluator.renderStateInspector
                          rootRendererIdentifier:self.activeRenderer.renderRootIdentifier
                                    canvasStates:self.modelController.composition.canvasStates];
  }

  return nil;
}

- (DERendererInfo)rendererForPoint:(CGPoint)point
{
  for (const auto &it : _stateFrames) {
    if (CGRectContainsPoint(it.second, point)) {
      DRRenderer *renderer = [self.view rendererForStateID:it.first];
      return {
        .identifier = it.first,
        .rendererInfo = [self rendererInfoForStateID:it.first],
        .view = renderer.outputView,
      };
    }
  }
  return {.identifier = DEIdentifierInvalid, .rendererInfo = {}, .view = {}};
}

- (NSUInteger)loopIndex
{
  // TODO(18104551): proper loop support!
  return 0;
}

- (DEEditorFocus *)activeStateFocus
{
  DECanvasStateModel *state = self.canvasState;
  if (state) {
    return [DEEditorFocus canvasState:state.stateID patchID:state.patchID];
  } else {
    return [DEEditorFocus layers];
  }
}

- (DERendererHitTestFilter)hitTestFilterForState:(DEIdentifier)state
{
  return [self.hitTestFilter hitTestFilterForState:state excludeFilter:DECanvasFilterOutFillLayers()];
}

- (CGPoint)canvasPointFromEvent:(NSEvent *)event
{
  return [self.view.scrollDocumentView convertPoint:event.locationInWindow fromView:nil];
}

- (DEIdentifier)layerToHitForEvent:(NSEvent *)event parent:(DEIdentifier)parent
{
  CGPoint p = [self canvasPointFromEvent:event];
  const DERendererInfo rendererInfo = [self rendererForPoint:p];
  if (rendererInfo.identifier == DEIdentifierInvalid) {
    return DEIdentifierInvalid;
  }

  BOOL deepSelect = event.commandIsDown;
  return [self layerToHitAtCanvasPoint:p renderer:rendererInfo deepSelect:deepSelect parent:parent];
}

- (DEIdentifier)layerToHitAtCanvasPoint:(CGPoint)pointInStatesUILayer
                               renderer:(const DERendererInfo &)rendererInfo
                             deepSelect:(BOOL)deepSelect
                                 parent:(DEIdentifier)parent
{
  parent = deepSelect ? DEIdentifierInvalid : parent;

  // Convert the point to our renderer
  CGPoint pointInRenderer = [rendererInfo.view convertPoint:pointInStatesUILayer fromView:self.view.scrollDocumentView];

  // Hit test layers in this renderer
  NSArray<DEPatchIndexPathModel *> *hitTestLayers = [rendererInfo.rendererInfo
    hitTestLayerPatchAndAncestorsForEditing:pointInRenderer
                                parentLayer:parent
                                  loopIndex:self.loopIndex
                                passingTest:[self hitTestFilterForState:rendererInfo.identifier]];

  DEPatchIndexPathModel *hit;
  if (deepSelect) {
    // Just use the deepest hit layer (first object as we are ordered deepest to shallowest)
    hit = hitTestLayers.firstObject;
  } else {
    // Enumerate backwards and return the first layer that is not our parent layer
    for (DEPatchIndexPathModel *h in hitTestLayers.reverseObjectEnumerator) {
      if (h.legacyPatchID == parent) {
        continue;
      }
      // Skip phantom render-root hits that don't map to a real layer model. The
      // focused container's own render root surfaces as the shallowest hit here,
      // but its render id differs from its model id so it isn't caught by the
      // parent check above. Returning it would yield an unselectable, un-enterable
      // identifier (e.g. blocking double-click-to-enter on a layer inside a
      // Document Component Instance / artboard).
      if ([self canvasLayerModelForIdentifier:h.legacyPatchID].identifier == DEIdentifierInvalid) {
        continue;
      }
      hit = h;
      break;
    }
  }
  return hit.legacyPatchID;
}

#pragma mark - Invalidation

- (DECanvasHitTestFilter *)hitTestFilter
{
  if (!_lazyHitTestFilter) {
    _lazyHitTestFilter =
      [DECanvasHitTestFilter hitTestFilterForCurrentContainer:self.currentContainer
                                                 canvasStates:self.modelController.composition.canvasStates];
  }
  return _lazyHitTestFilter;
}

- (void)_invalidateHitTestFilter
{
  _lazyHitTestFilter = nil;
}

- (void)_invalidateActiveRenderer
{
  _currentStateRenderer = nil;
}

- (void)_invalidateMinimumStatePosition
{
  if ( // Avoid updating when dragging, as it looks weird.
    _movingArtboardOrState || // Avoid updating when we are not updating, as values could be wrong.
    !_enabled || // Avoid updating when there are no states to base the calculation on. Could happen when we
    // are inside of a component.
    _composition.canvasStates.count == 0) {
    return;
  }

  // Find the minimum X and Y offset
  CGFloat minX = CGFLOAT_MAX;
  CGFloat minY = CGFLOAT_MAX;
  for (DECanvasStateModel *state in _composition.canvasStates) {
    const CGPoint &pos = state.absolutePosition;
    if (pos.x < minX) {
      minX = pos.x;
    }
    if (pos.y < minY) {
      minY = pos.y;
    }
  }
  const CGPoint minimumStatePosition = CGPointMake(minX, minY);
  if (CGPointEqualToPoint(_minimumStatePosition, minimumStatePosition)) {
    return;
  }

  // Offset our scroll by the difference so we don't look like we moved the states
  const CGPoint offset = minimumStatePosition - _minimumStatePosition;
  [self.view offsetScrollPosition:offset];

  _minimumStatePosition = minimumStatePosition;

  [self _updateStateFrames];
}

- (void)_invalidateComponentStyle
{
  DECanvasComponentStyle *style = [[DECanvasComponentStyle alloc] initWithFocus:self.focus
                                                                    canvasState:self.canvasState.stateID
                                                                          scale:self.view.magnification];

  // Avoid propagating if the computed style is unchanged.
  if ([style isEqualToCanvasComponentStyle:_style]) {
    return;
  }
  _style = style;

  self.view.canvasStateManipulationView.style = style;
  self.view.canvasStateTitlesView.style = style;
  self.view.canvasStateRenderersView.style = style;
}

- (void)_invalidateManipulatedLayerModel
{
  _manipulatedLayerModel = nil;
  _manipulatedLayerParentModel = nil;
}

- (void)_invalidateCurrentFocus
{
  _focusedLayerIdentifier = DEIdentifierInvalid;
  [self _rebuildVisualManipulationState];
}

// This is the slow invalidation as we need to recalculate more things when the focus/currentContainer changes
- (void)_invalidateVisualManipulationStateForPatchOrFocusChange
{
  // This refreshes our content transform and a few other things so it's needed as part of this validation
  [self.view setNeedsLayout];

  NSArray<NSNumber *> *selectedIds = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];

  // Get only layer identifiers that can be selected (not locked, not on different hierachies, etc)
  NSArray<NSNumber *> *validPatchIds =
    validSelectedLayerIds(self.currentContainer, selectedIds, _optionDragging, _optionDraggingSelectionParent);

  [self _updateSelectedLayerModelsWithPatchIdentifiers:validPatchIds];
  [self _updateSelectedLayerIdsWithPositionPropertyWithSelectedLayerModels:_selectedLayerModels];
  [self _updateCurrentFocusForSelectedLayerModels:selectedIds];

  // Call into the fast method to calculate the remaining properties
  [self _rebuildVisualManipulationState];
}

// We do less work in this case as we're not changing focus, just have to update our selected layer bounding rects
- (void)_rebuildVisualManipulationState
{
  [self _updateEditingInfoForSelectedLayerModels:_selectedLayerModels];
  [self _updateFocusedParentLayerFrameFromFocusedLayerIdentifier:_focusedLayerIdentifier];

  // Update component inputs related to visual manipulation
  [self _updateComponentsAfterVisualManipulationChange];
}

- (void)_invalidateTextEditing
{
  if (_textEditingController) {
    [self endTextEditing:_textEditingController];
  }
}

- (void)endTextEditingController:(DECanvasTextEditingController *)textController
{
  if (_textEditingController) {
    [self _endTextEditing:_textEditingController makeCanvasViewFirstResponder:NO];
  }
}

- (void)portsDidBeginUpdateOnInspector:(NSArray<DEPortModel *> *)ports
{
  [_textEditingController portsDidBeginUpdateOnInspector:ports];
}

- (void)portsDidEndUpdateOnInspector:(NSArray<DEPortModel *> *)ports
{
  [_textEditingController portsDidEndUpdateOnInspector:ports];
}

- (void)_invalidateHoveredLayer
{
  self.view.canvasStateRenderersView.calloutLayers = _canvasHoveredLayer.hoveredLayers;
  [self _updateLayerMeasurementsWithEvent:NSApp.currentEvent hoveredLayer:[self _hoveredLayerForMeasurements]];
}

- (void)_updateComponentsAfterVisualManipulationChange
{
  self.view.canvasLayerManipulationView.selectedLayerModels = _selectedLayerModels;
  self.view.canvasLayerManipulationView.editingLayerInfo = _editingLayerInfoById;
  self.view.canvasLayerManipulationView.focusedParentLayerFrame = _focusedParentLayerFrame;

  if (_textEditingController) {
    [_textEditingController
      updateWithEditingLayerInfo:[self _editingInfoForLayerModel:_textEditingController.editingTextModel]];
  }
}

#pragma mark - Visual Manipulation Invalidation Helpers

- (nullable DECanvasLayerModel *)canvasLayerModelForIdentifier:(DEIdentifier)identifier
{
  DEPatchInstance *patch = [self.currentContainer.patchGraph findPatchWithIdentifier:identifier];
  if (!patch) {
    return nil;
  }
  return [DECanvasLayerModel modelWithLayerPatch:patch bindingsState:nil];
}

- (DECanvasEditingLayerInfo *)_editingInfoForLayerModel:(DECanvasLayerModel *)model
{
  if (!model) {
    return nil;
  }

  DERendererInspector *renderInfo = self.activeRenderStateInfo;
  DREditingLayerInfo *info = [renderInfo layerInfoForEditingForLayerPatch:model.identifier loopIndex:self.loopIndex];
  DECanvasEditingLayerInfo *canvasInfo;
  if (info) {
    canvasInfo = [DECanvasEditingLayerInfo
      infoWithRendererBoundingRectInfo:info
                  transformFromContent:self.view.canvasLayerManipulationView.transformFromContent];
  }
  return canvasInfo;
}

// Getting an updated bounding box for the currently editing text layer might be a bit delayed depending on the engine load
// but the values are already calculated by the textEditing controller so we better use those, to make the app more responsive while editing text.
- (DECanvasEditingLayerInfo *)_editingInfoForCurrentlyEditingTextLayerModel:(DECanvasLayerModel *)model
{
  if (!model) {
    return nil;
  }

  DERendererInspector *stateInfo = self.activeRenderStateInfo;
  DREditingLayerInfo *renderInfo = [stateInfo layerInfoForEditingForLayerPatch:model.identifier
                                                                     loopIndex:self.loopIndex];

  if (!renderInfo) {
    return nil;
  }

  // Update the values using the current text editing controller, because it will have the size calculations faster than when the engine returns.
  CGRect boundingRectInRoot = renderInfo.boundingRectInRoot;
  boundingRectInRoot.size = _textEditingController.boundingRect.size;
  CGRect untransformedBoundingRectInRoot = renderInfo.untransformedBoundingRectInRoot;
  untransformedBoundingRectInRoot.size = _textEditingController.boundingRect.size;

  DREditingLayerInfo *updatedInfo = [DREditingLayerInfo infoWithBoundingRectInRoot:boundingRectInRoot
                                                   untransformedBoundingRectInRoot:untransformedBoundingRectInRoot
                                                          parentBoundingRectInRoot:renderInfo.parentBoundingRectInRoot
                                                            textBoundingRectInRoot:renderInfo.textBoundingRectInRoot
                                                                transformsFromRoot:renderInfo.transformsFromRoot
                                                                          position:renderInfo.position
                                                                       anchorPoint:renderInfo.anchorPoint
                                                                        pivotPoint:renderInfo.pivotPoint
                                                                          rotation:renderInfo.rotation
                                                                             scale:renderInfo.scale];

  return [DECanvasEditingLayerInfo
    infoWithRendererBoundingRectInfo:updatedInfo
                transformFromContent:self.view.canvasLayerManipulationView.transformFromContent];
}

- (void)_updateEditingInfoForSelectedLayerModels:(NSArray *)selectedLayerModels
{
  // Keep track of a rect that bounds all the selected layers that are valid for dragging
  DERendererInspector *renderInfo = self.activeRenderStateInfo;
  _unionSelectionRect = [renderInfo boundingRectForLayerPatches:_selectedLayerIdsWithPositionProperty];
  [_editingLayerInfoById removeAllObjects];

  // Get the current bounding rects of the layer models from the renderer
  for (DECanvasLayerModel *model in selectedLayerModels) {
    DECanvasEditingLayerInfo *info;

    // If the current model is a text layer that is currently edited, get the values from the controller.
    if (_textEditingController && (model.identifier == _textEditingController.editingTextModel.identifier)) {
      info = [self _editingInfoForCurrentlyEditingTextLayerModel:model];
    } else {
      info = [self _editingInfoForLayerModel:model];
    }

    if (info) {
      _editingLayerInfoById[@(model.identifier)] = info;
    }
  }
}

- (void)_updateTransformsForEditingInfoModels:(CGAffineTransform)transform
{
  [[_editingLayerInfoById copy]
    enumerateKeysAndObjectsUsingBlock:^(NSNumber *key, DECanvasEditingLayerInfo *info, BOOL *stop) {
      self->_editingLayerInfoById[key] = [info infoWithTransform:transform];
    }];

  self.view.canvasLayerManipulationView.editingLayerInfo = _editingLayerInfoById;
}

- (void)_updateFocusedParentLayerFrameFromFocusedLayerIdentifier:(DEIdentifier)identifier
{
  DECanvasStateModel *artboardState = [self.modelController.composition.canvasStates
    de_firstObjectPassingTest:^BOOL(DECanvasStateModel *obj, NSUInteger idx, BOOL *stop) {
      return (obj.patchID == identifier);
    }];

  // If we don't have a valid parent or the parent is an artboard itself then don't show the focused parent frame.
  if (identifier == DEIdentifierInvalid || artboardState != nil) {
    _focusedParentLayerFrame = CGRectZero;
    return;
  }

  DERendererInspector *renderInfo = self.activeRenderStateInfo;
  _focusedParentLayerFrame = [renderInfo boundingRectForLayerPatch:identifier loopIndex:self.loopIndex];
}

- (NSArray<NSNumber *> *)_selectedLayerPatchIdentifiersWithFocus:(DEEditorFocus *)focus
{
  return [focus.selectedPatches filter:^BOOL(NSNumber *patchIdentifier) {
    return [[self.currentContainer findPatchWithIdentifier:[patchIdentifier deIdentifierValue]] isLayer];
  }];
}

- (DEIdentifier)_parentPatchOfSelectedLayerModels:(NSArray<DECanvasLayerModel *> *)selectedLayers
{
  // If no selection then every sublayer of current container is valid
  if (selectedLayers.count == 0) {
    return self.currentContainer.identifier;
  }

  // Pick the last selected patch and find the parent or mask container.
  const DEIdentifier selectedLayerIdentifier = selectedLayers.lastObject.identifier;
  DELayerHierarchy *const layerHierarchy = self.currentContainer.layerHierarchy;

  DEIdentifier parentIdentifier = DEIdentifierInvalid;

  auto parentLayer = [layerHierarchy findParentOfLayerWithIdentifier:selectedLayerIdentifier];
  if (parentLayer) {
    parentIdentifier = parentLayer.identifier;
  } else {
    // No parent, so may be a masked layer, so try that next.
    parentIdentifier = [layerHierarchy findMaskOfLayerWithIdentifier:selectedLayerIdentifier].identifier;
  }
  return parentIdentifier;
}

- (void)_updateSelectedLayerModelsWithPatchIdentifiers:(NSArray<NSNumber *> *)patchIds
{
  NSArray<DEPatchInstance *> *patches = [self.currentContainer findPatchesWithIdentifiers:patchIds];
  NSArray<DECanvasLayerModel *> *selectedLayerModels = [patches map:^id(DEPatchInstance *patch) {
    return [DECanvasLayerModel modelWithLayerPatch:patch bindingsState:self.bindingsState];
  }];
  // Update only if not equal to keep pointer equality.
  if (![_selectedLayerModels isEqual:selectedLayerModels]) {
    _selectedLayerModels = selectedLayerModels;
  }
}

- (void)_updateSelectedLayerIdsWithPositionPropertyWithSelectedLayerModels:(NSArray *)selectedLayerModels
{
  _selectedLayerIdsWithPositionProperty = [selectedLayerModels map:^id(DECanvasLayerModel *m) {
    // Check if we have a position property
    return m.positionProperty ? @(m.identifier) : nil;
  }];
}

- (void)setManipulatedLayerModelIdentifier:(DEIdentifier)manipulatedLayerModelIdentifier
{
  DSetterReturnIfSameValue(_manipulatedLayerModelIdentifier, manipulatedLayerModelIdentifier);
  _manipulatedLayerModelIdentifier = manipulatedLayerModelIdentifier;
  [self _invalidateManipulatedLayerModel];
}

- (DECanvasLayerModel *)manipulatedLayerModel
{
  if (!_manipulatedLayerModel) {
    _manipulatedLayerModel = [self _findLayerModelToManipulate:_manipulatedLayerModelIdentifier];
  }
  return _manipulatedLayerModel;
}

- (DECanvasLayerModel *)_findLayerModelToManipulate:(DEIdentifier)identifier
{
  return [_selectedLayerModels de_firstObjectPassingTest:^BOOL(DECanvasLayerModel *m, NSUInteger idx, BOOL *stop) {
    return m.identifier == identifier;
  }];
}

- (void)_updateCurrentFocusForSelectedLayerModels:(NSArray *)patchIds
{
  // If there is nothing selected and we have a valid focus we want to leave
  // the focus the same only when the focus stays in the same state, otherwise we need to select the main artboard.
  if (_focusedLayerIdentifier != DEIdentifierInvalid && patchIds.count <= 1 &&
      [patchIds.firstObject deIdentifierValue] == 0) {
    BOOL focusLayerIsPartOfCurrentStateHierarchy = YES;
    if (self.canvasState.isComponent) {
      DEPatchContainer *component = [self.modelController.composition findContainer:self.canvasState.patchID];
      focusLayerIsPartOfCurrentStateHierarchy = ([component findPatchWithIdentifier:_focusedLayerIdentifier] != nil);
    } else {
      focusLayerIsPartOfCurrentStateHierarchy = [self.modelController.composition.root.layerHierarchy
        areAnyAncestorsOfLayer:_focusedLayerIdentifier
               inIdentifierSet:[NSSet setWithArray:@[ @(self.canvasState.patchID) ]]];
    }

    // This allows you to deselect and then drag select inside of a focused layer
    if (focusLayerIsPartOfCurrentStateHierarchy) {
      return;
    }

    // If the selected layer isn't part of the selected Artboard, then deselect the layer and make sure to select the Artboard/Component
    _focusedLayerIdentifier = self.canvasState.patchID;
    return;
  }

  // If we have an artboard selected then the focus should also be the artboard
  if (patchIds.count == 1 && [patchIds.firstObject deIdentifierValue] == self.canvasState.patchID) {
    _focusedLayerIdentifier = self.canvasState.patchID;
    return;
  }

  // Work out the common parent
  __block DELayer *lastParent = nil;
  NSMutableSet<DELayer *> *uniqueLayerHierarchyModels = [NSMutableSet new];
  for (NSNumber *boxedId in patchIds) {
    DELayer *parent = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:boxedId.deIdentifierValue];
    if (parent) {
      [uniqueLayerHierarchyModels addObject:parent];
      lastParent = parent;
    }
  }

  DELayer *focusedParent = nil;
  if (uniqueLayerHierarchyModels.count == 1) {
    focusedParent = [uniqueLayerHierarchyModels anyObject];
  } else {
    // If the layers have different parents then focus the parent of the last selected layer
    focusedParent = lastParent;
  }

  _focusedLayerIdentifier = focusedParent.identifier;
}

/*
 This will select the artboard/canvas state and will focus on layers in side it if there was layers to
 focus, otherwise it will just select the artboard/canvas state container
 */
- (void)_selectArtboardForStateAndUpdateSelection:(DECanvasSelectionModel *)selectionModel
{
  DEIdentifier state = selectionModel.stateToFocus;

  NSArray<NSNumber *> *layersToFocus = selectionModel.layersToFocus;
  if (layersToFocus.count == 0) {
    DECanvasStateModel *canvasState = [_composition findCanvasState:state];

    // When selecting a main component on canvas, we want to focus on the main group inside the component.
    if (canvasState.isComponent) {
      layersToFocus = @[ @(canvasState.renderRootIdentifier) ];
    } else {
      layersToFocus = @[ @(canvasState.patchID) ];
    }
  }

  DEEditorFocus *focus;
  if ([[NSApplication sharedApplication] currentEvent].shiftIsDown) {
    focus = [[DEEditorFocus layers] focusWithSelectedPatches:self.editor.focus.selectedPatches];
  } else {
    focus = [DEEditorFocus layerPatches:layersToFocus];
  }

  [self selectCanvasState:state withFocus:focus];
}

- (void)_popFocusToParentOfFocusAndUpdateSelection:(DEIdentifier)focus state:(DEIdentifier)state
{
  DEIdentifier currentFocus = focus;
  DELayer *parent = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:focus];
  NSArray<NSNumber *> *newFocus;
  if (!parent) {
    _focusedLayerIdentifier = DEIdentifierInvalid;
    newFocus = @[];
  } else {
    _focusedLayerIdentifier = parent.identifier;
    newFocus = @[ @(currentFocus) ];
  }
  [self.editor setFocus:[DEEditorFocus layerPatches:newFocus] andSelectedRenderer:state];
}

#pragma mark - Visual Manipulation Operations

- (DECanvasManipulationInfo *)_manipulationInfoFromCurrentSelectionWithManipulatedLayer:(DEIdentifier)layerId
{
  return [DECanvasManipulationInfo infoWithLayersToManipulate:_selectedLayerModels
                                                  editingInfo:_editingLayerInfoById
                                   manipulatedLayerIdentifier:layerId
                                            unionBoundingRect:_unionSelectionRect];
}

- (void)visuallyManipulateLayersWithInfo:(DECanvasManipulationInfo *)info
                               operation:(id<DECanvasManipulationOperation>)operation
                            gestureState:(DECanvasGestureState *)gestureState
            manipulationFinishedCallback:(void (^)(void))manipulationFinishedCallback
                         layerIdentifier:(DEIdentifier)manipulatedLayer
                                  handle:(DELayerHandle)handle
                            showOverlays:(DECanvasVisualOverlays)overlays
                      shouldUseUndoGroup:(BOOL)shouldUseUndoGroup
{
  DEReportMustFixIfNot([operation conformsToProtocol:@protocol(DECanvasManipulationOperation)],
                       @"Expected the operation class to conform to DECanvasManipulationOperation");

  NSArray<DESnappingGuide *> *alignedGuides = @[];
  DEIdentifier manipulatingLayerId = manipulatedLayer;
  if (!_manipulator) {
    if (gestureState.recognizerState != NSGestureRecognizerStateBegan &&
        gestureState.recognizerState != NSGestureRecognizerStateChanged) {
      // The gesture recognizer has ended and we never created a _manipulator. This is actually kinda common because we can't
      // create a manipulator until we have a DECanvasManipulationInfo, and DECanvasManipulationInfo depends on the Renderer
      // having received the new layer, which is asynchronous and can take a while.
      return;
    }

    // Prepare our operation
    NSSet<NSNumber *> *selectedLayerIds = [info.layers mapToSet:^id(DECanvasLayerModel *model) {
      return @(model.identifier);
    }];
    DECanvasLayerModel *focused = [self canvasLayerModelForIdentifier:_focusedLayerIdentifier];

    const BOOL parentHasLayoutEnabled = [self layerHasLayoutEnabled:focused];
    const BOOL parentHasCapHeightBaselineEnabled = [self layerHasCapHeightBaselineEnabled:focused];

    NSArray<DESnappingGuide *> *staticGuides = @[];

    BOOL hasLayers = info.layers.count > 0;
    DEReportMustFixIfNot(hasLayers, @"Visual manipulation was performed with no layers; this makes no sense.");
    if (hasLayers) {
      DEIdentifier container = _findContainer(self.currentContainer, info.layers[0].identifier, _stateIDToPatchID);
      if (container != DEIdentifierInvalid) {
        DEIdentifier resizingID = info.layers[0].identifier;

        std::unordered_set<DEIdentifier> parentIDs;
        parentIDs.emplace(resizingID);
        DELayer *parent = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:resizingID];
        while (parent != nil && parent.identifier != DEIdentifierInvalid &&
               parent.identifier != self.currentContainer.identifier) {
          parentIDs.emplace(parent.identifier);
          container = parent.identifier;
          parent = [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:parent.identifier];
        }

        DEVisualLayoutLayer __kindof *_Nullable visualLayoutHierarchy = [[self.currentContainer.layerHierarchy
          find:container] convertHierarchyToVisualLayout:self
                                       interestingLayers:parentIDs
                                   convertToAbsoluteSize:^BOOL(DESize size, __kindof DEVisualLayoutLayer *_Nonnull l) {
                                     // For the root we need the absolute value in case the size is based on parent
                                     return (DESizeIsBasedOnParent(size) && l.identifier == container);
                                   }];

        if (visualLayoutHierarchy && [visualLayoutHierarchy asContainer]) {
          DEVisualLayoutLayer __kindof *resizing = [visualLayoutHierarchy findLayerWithID:resizingID];
          staticGuides = [staticGuides
            arrayByAddingObjectsFromArray:[DEVisualLayout snappingGuidesForResizingLayer:resizing
                                                                             inHierarchy:visualLayoutHierarchy]];
        }
      }
    }

    // If the parent has layout, we will be using visual layout and do not want to show static guides.
    // So, only include static guides for the parent, if the parent does not have layout.
    if (!parentHasLayoutEnabled) {
      DEPatchContainer *currentContainer = self.currentContainer;
      staticGuides = [staticGuides
        arrayByAddingObjectsFromArray:[DECanvasGuidesModel
                                        parentStaticGuidesForCurrentContainer:currentContainer
                                                                    stateSize:[self.canvasState
                                                                                canvasArtboardSizeWithDevice:self
                                                                                                               .device]
                                                       focusedLayerIdentifier:_focusedLayerIdentifier
                                                            rendererInspector:self.activeRenderStateInfo
                                                                    loopIndex:self.loopIndex
                                                            capHeightBaseline:parentHasCapHeightBaselineEnabled]];
    }

    // Add static guides for sibling layers.
    staticGuides = [staticGuides
      arrayByAddingObjectsFromArray:[DECanvasGuidesModel
                                      siblingStaticGuidesForCurrentContainer:self.currentContainer
                                                            selectedLayerIds:selectedLayerIds
                                                      focusedLayerIdentifier:_focusedLayerIdentifier
                                                           rendererInspector:self.activeRenderStateInfo
                                                                   loopIndex:self.loopIndex
                                                           capHeightBaseline:parentHasCapHeightBaselineEnabled]];

    _manipulator = [DECanvasManipulator newWithManipulationInfo:info
                                                      operation:operation
                                                         handle:handle
                                                         values:(id)self
                                                   staticGuides:staticGuides
                                                    canvasState:self.canvasState.stateID
                                              capHeightBaseline:parentHasCapHeightBaselineEnabled
                                                      zoomScale:self.view.magnification
                                              deviceScreenScale:self.device.screenScale];

    if (shouldUseUndoGroup) {
      [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasManipulation];
    }
  }

  // Update our operation
  [_manipulator updateWithGestureState:gestureState spaceDown:_spaceDown];

  [self _updateLayerMeasurementsWithEvent:[NSApp currentEvent] hoveredLayer:[self _hoveredLayerForMeasurements]];

  // Check our state - did our operation finish?
  if (_manipulator.finishedManipulating) {
    // Track analytics about this manipulation
    [operation trackAnalyticsEvent];

    // We are finished
    manipulatingLayerId = DEIdentifierInvalid;

    // Clean up our state
    [self _clearOverlayText];

    // Consumers can provide an optional block to call after we have finished manipulating
    if (manipulationFinishedCallback) {
      manipulationFinishedCallback();
    }

    if (shouldUseUndoGroup) {
      [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasManipulation];
    }

    _manipulator = nil;
  } else {
    // Update our overlays
    [self _setOverlayPositionFromCursor];

    if (overlays & DECanvasVisualOverlaysToolTip) {
      [self _setOverlayTextWithInfo:_manipulator.tooltipInfo];
    }

    if (overlays & DECanvasVisualOverlaysGuides) {
      alignedGuides = _manipulator.alignedGuides;
    }
  }

  // Update our UI
  self.view.canvasLayerManipulationView.visibleGuides = [alignedGuides map:^id(DESnappingGuide *guide) {
    // We need to provide the latest min and max coordinates for the dimension guides
    // as the bounding rect may've changed since the guides where computed.
    if ([guide isKindOfClass:[DEDimensionSnappingGuide class]]) {
      DEDimensionSnappingGuide *dimensionGuide = DESafeCastToClass(guide, DEDimensionSnappingGuide);
      CGRect latestBoundingRect = [self boundingRectForLayerPatch:dimensionGuide.layer loopIndex:self.loopIndex];
      if (dimensionGuide.axis == DECanvasGuideAxisHorizontal) {
        return [dimensionGuide withMinCoordinate:CGRectGetMinX(latestBoundingRect)
                                   maxCoordinate:CGRectGetMaxX(latestBoundingRect)];
      } else {
        return [dimensionGuide withMinCoordinate:CGRectGetMinY(latestBoundingRect)
                                   maxCoordinate:CGRectGetMaxY(latestBoundingRect)];
      }
    } else {
      return guide;
    }
  }];
  self.view.canvasLayerManipulationView.manipulatingLayerId = manipulatingLayerId;
}

#pragma mark - Graph Mutations

- (void)insertInsertionModel:(DEInsertionModel *)insertionModel
{
  [self.editor insertInsertionModel:insertionModel];
}

- (void)insertInsertionModel:(DEInsertionModel *)insertionModel priorityRenderer:(DRRenderer *)priorityRenderer
{
  [self.editor insertInsertionModel:insertionModel priorityRenderer:priorityRenderer];
}

- (nullable DEValue *)valueForPort:(DEPortModel *)port ofPatch:(nullable DEPatchInstance *)patch
{
  return [self.editorInterface valueForPort:port ofPatch:patch];
}

- (void)setValue:(DEValue *)value forPort:(DEIdentifier)port
{
  [self.editorInterface setValue:value forPort:port];
}

- (DEValue *)valueFromProperty:(DECanvasProperty *)property
{
  return [super valueForCanvasProperty:property] ?: property.layerPort.defaultValue;
}

- (void)updateSelectionWithOpacity:(CGFloat)opacity
{
  DEValue *value = [DEValue valueWithFloat:opacity];
  for (DECanvasLayerModel *model in _selectedLayerModels) {
    DECanvasProperty *opacityProperty = model.opacityProperty;
    if (!opacityProperty) {
      continue;
    }

    [self setValue:value forCanvasProperty:opacityProperty];
  }
}

#pragma mark - Floating Info Tooltip

- (void)_setOverlayTextWithInfo:(DECanvasTooltipInfo *)info
{
  DSetterReturnIfSameValue(_tooltipView.lines, info.lines);

  if (info.lines.empty()) {
    [self _clearOverlayText];
    return;
  }
  if (!_tooltipView) {
    _tooltipView = [[DECanvasTooltipView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:_tooltipView];
  }
  _tooltipView.lines = info.lines;
}

- (void)_setOverlayPositionFromCursor
{
  NSWindow *const currentWindow = self.view.window;
  const CGPoint mouseLocationInHost = [self.view convertPoint:[currentWindow mouseLocationOutsideOfEventStream]
                                                     fromView:nil];
  const CGFloat scale = currentWindow.screen.backingScaleFactor;
  const CGPoint roundedMouseLocation = {
    .x = round(mouseLocationInHost.x / scale) * scale,
    .y = round(mouseLocationInHost.y / scale) * scale,
  };
  [_tooltipView setFrameOrigin:(CGPoint) {
                                 .x = roundedMouseLocation.x + overlayOffsetFromCursor.x,
                                 .y = roundedMouseLocation.y + overlayOffsetFromCursor.y,
                               }];
}

- (void)_clearOverlayText
{
  if (_tooltipView) {
    [_tooltipView removeFromSuperview];
    _tooltipView = nil;
  }
}

#pragma mark - Selection

- (NSArray<DECanvasLayerModel *> *)selectedLayerModelsForKeyEvents
{
  return _selectedLayerModels;
}

- (void)performSelectionModel:(DECanvasSelectionModel *)selectionModel
{
  if (selectionModel.shouldPopSelectionParent) {
    [self _popFocusToParentOfFocusAndUpdateSelection:_focusedLayerIdentifier state:selectionModel.stateToFocus];
  } else if (selectionModel.shouldSelectContainer) {
    // Should select container will be set to NO when you select a layer that is a different "container" (ie different canvas state)
    [self _selectArtboardForStateAndUpdateSelection:selectionModel];
  } else if (selectionModel.layerModelToPromoteToParentSelection != DEIdentifierInvalid) {
    _focusedLayerIdentifier = selectionModel.layerModelToPromoteToParentSelection;
    [self.editor setFocus:[DEEditorFocus layerPatches:@[]] andSelectedRenderer:selectionModel.stateToFocus];
  } else if (selectionModel.layersToFocus != nil) {
    // After selecting a layer we can invalidate the hovering because the selected layer is the hovered layer at the time.
    _canvasHoveredLayer = {false, nil};
    [self _invalidateHoveredLayer];

    NSMutableSet<NSNumber *> *selectedPatches =
      [NSMutableSet setWithArray:[[[self.currentContainer findPatchesWithIdentifiers:self.editor.focus.selectedPatches]
                                   filter:^BOOL(DEPatchInstance *obj) {
                                     return (obj.type != DEPatchTypeLayer);
                                   }] map:^NSNumber *(DEPatchInstance *patchInstance) {
                      return @(patchInstance.identifier);
                    }]];

    // If command or shift is being held down, aggregate the selected graph patches with the layer patches.
    if ([[NSApplication sharedApplication] currentEvent].commandIsDown ||
        [[NSApplication sharedApplication] currentEvent].shiftIsDown) {
      [selectedPatches unionSet:[NSSet setWithArray:selectionModel.layersToFocus]];

      [self.editor setFocus:[[DEEditorFocus layers] focusWithSelectedPatches:[selectedPatches allObjects]]
        andSelectedRenderer:[self.editorInterface canvasStateForLayers:[selectedPatches allObjects]]];
    } else {
      [self.editor setFocus:[DEEditorFocus layerPatches:selectionModel.layersToFocus]
        andSelectedRenderer:selectionModel.stateToFocus];
    }
  }
}

#pragma mark - Deletion

- (void)deleteSelection
{
  if (self.focus.target == DEEditorFocusTargetCanvasState) {
    // Update analytics and the state position manager.
    [_canvasStatePositionManager removePositionForState:self.canvasState.stateID];
    if (_composition.canvasStates.count > 0) {
      [self trackArtboardDeletedWithRemainingArtboardCount:_composition.canvasStates.count - 1];
    } else {
      DEReportMustFix(@"Canvas artboards count should be at least 1 before hitting this function");
    }
  }

  // Delegate back to the default editor behavior
  [self.editorInterface deleteSelection];
}

#pragma mark - DECanvasResponder

- (void)selectCanvasState:(DEIdentifier)state
{
  DECanvasStateModel *csm = [self.modelController.composition findCanvasState:state];

  [self selectCanvasState:state withFocus:[DEEditorFocus canvasState:state patchID:csm.patchID]];
}

- (void)selectCanvasState:(DEIdentifier)state withFocus:(DEEditorFocus *)focus
{
  DECanvasStateModel *csm = [self.modelController.composition findCanvasState:state];
  DEPatchContainer *container;
  if (csm.isComponent) {
    container = [self.modelController.composition findContainer:csm.patchID];
  } else {
    container = self.modelController.composition.root;
  }

  // Make sure that the current selection knows that this state is now active.
  _currentSelection.activeState = state;

  if (container.identifier != self.currentContainer.identifier) {
    [self.editor selectAndEnterContainer:container withFocus:focus selectedRenderer:state];
  } else {
    [self.editor setFocus:focus andSelectedRenderer:state];
  }
}

- (void)resizedCanvasState:(DEIdentifier)state withSize:(CGSize)newSize gesture:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  if (gesture.state == NSGestureRecognizerStateBegan) {
    [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasStateResize];
  } else if (gesture.state == NSGestureRecognizerStateEnded || gesture.state == NSGestureRecognizerStateCancelled) {
    [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasStateResize];
  }

  const BOOL stateIsBeingResized = (gesture.state != NSGestureRecognizerStateEnded);
  self.view.canvasStateManipulationView.stateIsBeingResized = stateIsBeingResized;

  if (stateIsBeingResized) {
    DEValue *sizeVal = [DEValue valueWithDimensionVec2:diamond::engine::DimensionVec2 {
                                                         diamond::math::FloatIsZero(newSize.width)
                                                           ? diamond::engine::DimensionMakeAuto()
                                                           : diamond::engine::DimensionMake(newSize.width),
                                                         diamond::math::FloatIsZero(newSize.height)
                                                           ? diamond::engine::DimensionMakeAuto()
                                                           : diamond::engine::DimensionMake(newSize.height),
                                                       }];

    [self _setOverlayTextWithInfo:[DECanvasTooltipInfo newWithSize:sizeVal]];
    [self _setOverlayPositionFromCursor];
  } else {
    [self _clearOverlayText];
  }

  DEInsertionModel *model = self.editor.currentContainerInsertionModel;
  model = [model modelByResizingArtboard:state size:newSize inComposition:_composition];
  model = [model insertionModelWithFocus:self.activeStateFocus];

  [self.editor insertInsertionModel:model];
}

- (void)movedCanvasState:(DEIdentifier)state withTranslation:(CGPoint)translation gesture:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  if (gesture.state == NSGestureRecognizerStateBegan) {
    BOOL optionDown = NSApp.currentEvent.optionIsDown;

    // Create a new drag controller to hold dragging state
    _artboardDragController = [[DECanvasArtboardDragController alloc] initWithArtboardToDrag:state
                                                                                   duplicate:optionDown];

    if (optionDown) {
      // Duplicate this artboard
      [self.editorInterface duplicatePatches:@[ @(self.canvasState.patchID) ]];
    }

    _movingArtboardOrState = YES;
    [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasArtboardDragging];
    const auto position = [_canvasStatePositionManager positionForState:state];
    if (position.has_value()) {
      _initialDraggingStatePosition = *position;
    }
  } else if (gesture.state == NSGestureRecognizerStateChanged) {
    // Prevent gestures while we are waiting to duplicate an artboard
    if (_artboardDragController.waitingToDuplicateArtboard) {
      return;
    }

    // Use the identifier from our drag controller
    state = _artboardDragController.artboardIdentifier;

    // If our state has changed as a result of option drag then focus it now
    if (self.canvasState.stateID != state) {
      [self.editor setSelectedRenderer:state];
    }

    // Take zoom into account
    DECanvasView *const canvasView = self.view;
    const CGFloat zoom = canvasView.magnification;
    // NOTE: Intentionally rounding artboards to whole points, not pixel grid (which can be fractional).
    const CGPoint newPosition =
      roundPoint(_initialDraggingStatePosition + CGPointMake(translation.x / zoom, translation.y / zoom));
    [_canvasStatePositionManager setPosition:newPosition forState:state];
    [self _updateStateFrameForStateID:state];
  } else if (gesture.state == NSGestureRecognizerStateEnded || gesture.state == NSGestureRecognizerStateCancelled ||
             gesture.state == NSGestureRecognizerStateFailed) {
    // Use the identifier from our drag controller
    state = _artboardDragController.artboardIdentifier;
    // Close our undo group after finishing dragging

    DEEditor *editor = self.editor;

    const auto finalPosition = [self->_canvasStatePositionManager positionForState:state];
    if (finalPosition.has_value()) {
      DEInsertionModel *model = editor.currentContainerInsertionModel;
      model = [model modelByMovingArtboard:state position:*finalPosition inComposition:_composition];
      model = [model insertionModelWithFocus:self.activeStateFocus];
      [editor insertInsertionModel:model];
    }

    _movingArtboardOrState = NO;
    [self _invalidateMinimumStatePosition];
    [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasArtboardDragging];
  }
}

- (void)addScreenArtboard
{
  DEModelController *modelController = self.modelController;
  DEInsertionModel *current = self.editor.currentContainerInsertionModel;
  DEDeviceInfo *device = self.device;
  if (!modelController || !current || !device) {
    return;
  }
  const CGPoint suggestedPosition = [modelController suggestedPositionOfNewArtboard];

  DPair<DEInsertionModel *, DECanvasEditorData *> *insertionModelAndCanvasState = [DECanvasScreenStateCreator
    modelByCreatingScreenWithPosition:suggestedPosition
       currentContainerInsertionModel:current
                      currentNameList:[_composition.canvasStates
                                        valueForKeyPath:D_CLASS_KEYPATH(DECanvasStateModel, name)]
                         patchLibrary:self.patchLibrary
                               device:device
                           mainLookup:modelController.mainLookup];

  if (!insertionModelAndCanvasState) {
    return;
  }

  DEInsertionModel *model = insertionModelAndCanvasState.first;
  // Make sure that inserting an artboard uses the version of the component already in the composition.
  model = [model insertionModelWithComponentConflictBehavior:
                   DEComponentConflictBehaviorDiscardIncomingAndUpgradeInstancesToComponentAlreadyInComposition];

  [self trackArtboardCreatedForArtboardCountAfterInsertion:_composition.canvasStates.count + 1];

  [self.editor insertInsertionModel:model];
}

- (void)beginTextEditing:(DEIdentifier)textLayer textPort:(DEIdentifier)textPort onPoint:(NSValue *)pointValue
{
  if (_textEditingController) {
    // Are we already editing this layer?
    if (textLayer == _textEditingController.editingTextModel.identifier) {
      return;
    }
    // Stop editing our old layer in preparation for the next editing session
    [self _invalidateTextEditing];
  }

  DECanvasLayerModel *textModel = [self _findLayerModelToManipulate:textLayer];
  DECanvasEditingLayerInfo *editingInfo = [self _editingInfoForLayerModel:textModel];

  // If we clicked to insert a layer with a tool rather than dragging then we may not have rendered the layer yet
  // and the editingInfo would be nil. If this is the case we want to wait until it has rendered.
  if (!editingInfo) {
    _beginTextEditingIdentifier = textLayer;
    _beginTextEditingPortIdentifier = textPort;
    return;
  }

  // Remove the callout layer,
  _canvasHoveredLayer = {.hoverWasSetOutsideOfCanvas = true, .hoveredLayers = nil};
  [self _invalidateHoveredLayer];

  _beginTextEditingIdentifier = DEIdentifierInvalid;
  _beginTextEditingPortIdentifier = DEIdentifierInvalid;

  self.manipulatedLayerModelIdentifier = textLayer;

  DRRenderer *activeRenderer = self.activeRenderer;

  _textEditingController = [[DECanvasTextEditingController alloc] initWithLayerModel:textModel
                                                                         editingInfo:editingInfo
                                                                         canvasState:self.canvasState
                                                                        canvasValues:self
                                                                            renderer:activeRenderer
                                                                               point:pointValue];
  _textEditingController.delegate = self;
  [_textEditingController beginEditing];

  self.view.canvasLayerManipulationView.editingText = YES;
}

- (void)changedText:(DECanvasTextEditingController *)textController
{
  [self setValue:[DEValue valueWithString:[textController.text copy]]
    forCanvasProperty:textController.editingTextModel.textProperty
                range:textController.selectedRange];

  // Also update the bounding box of the layer after the text is updated
  [self _updateEditingInfoForSelectedLayerModels:@[ textController.editingTextModel ]];
  self.view.canvasLayerManipulationView.editingLayerInfo = _editingLayerInfoById;
}

- (void)_endTextEditing:(DECanvasTextEditingController *)textController
  makeCanvasViewFirstResponder:(BOOL)makeCanvasViewFirstResponder
{
  if (_textEditingController) {
    [_textEditingController endEditing];
    _textEditingController = nil;

    self.view.canvasStateRenderersView.calloutLayers = nil;

    self.view.canvasLayerManipulationView.editingText = NO;
    self.manipulatedLayerModelIdentifier = DEIdentifierInvalid;

    if (makeCanvasViewFirstResponder) {
      // After the textController resigns the first responder, make sure Canvas is again the first responder if requested.
      [self makeCanvasViewFirstResponder];
    }
  }
}

- (void)endTextEditing:(DECanvasTextEditingController *)textController
{
  [self _endTextEditing:textController makeCanvasViewFirstResponder:YES];
}

- (void)updatedTextSelection:(DECanvasTextEditingController *)textController
{
  self.editor.focus = [DEEditorFocus textSelection:textController.selectedRange
                                           onPatch:textController.editingTextModel.identifier];
}

- (DELibraryInstance)layoutPlaceholderInstance
{
  return _prospectiveLayoutManager.layoutPlaceholderInstance;
}

- (DEVisualLayoutScenario *)selectedVisualLayoutScenario
{
  return _prospectiveLayoutManager.currentScenario;
}

- (void)mouseClickedInState:(DEIdentifier)state
                   renderer:(DRRenderer *)renderer
                  withPoint:(const CGPoint)point
                    gesture:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  // Make sure we round our point
  const CGPoint roundedPoint = roundPoint(point);

  if (_currentToolRecognizer) {
    if (gesture.state == NSGestureRecognizerStateBegan) {
      // This can begin tool interaction, mutate currentContainer, etc
      [_currentToolRecognizer canvas:self mouseDownAtPoint:roundedPoint inState:state renderer:renderer];
    } else if (gesture.state == NSGestureRecognizerStateEnded) {
      [_currentToolRecognizer canvas:self mouseUpAtPoint:roundedPoint inState:state renderer:renderer];
    }
  } else {
    if (gesture.state == NSGestureRecognizerStateBegan) {
      // NOTE: Do not pass the rounded point here. This is being used for hitTesting where we need the point unchanged.
      [self _updateStateSelection:state atPoint:point selectionState:DECanvasSelectionStateMouseDown renderer:renderer];
    } else if (gesture.state == NSGestureRecognizerStateEnded) {
      [self performSelectionModel:[_currentSelection selectionModelForState:DECanvasSelectionStateMouseClicked
                                                     selectionComesFromRoot:NO
                                                        hitTestResultsArray:nil]];
    }
  }
}

- (nullable DECanvasSelectionModel *)_newSelectionFromState:(DEIdentifier)state
                                               withRenderer:(DRRenderer *)renderer
                                                   andPoint:(CGPoint)point
{
  // Find hit results
  NSArray<DEPatchIndexPathModel *> *hitTestLayers = [renderer.evaluator.renderStateInspector
    hitTestLayerPatchAndAncestorsForEditing:point
                                parentLayer:_currentSelection.hitTestParentForSelection
                                  loopIndex:self.loopIndex
                             rootIdentifier:renderer.renderRootIdentifier
                                   rootSize:renderer.screenSize
                                passingTest:[self hitTestFilterForState:state]];

  if (!hitTestLayers.count) {
    hitTestLayers = [renderer.evaluator.renderStateInspector
      hitTestLayerPatchAndAncestorsForEditing:point
                                  parentLayer:0
                                    loopIndex:self.loopIndex
                               rootIdentifier:renderer.renderRootIdentifier
                                     rootSize:renderer.screenSize
                                  passingTest:[self hitTestFilterForState:state]];
  }

  if (!hitTestLayers) {
    return nil;
  }

  // DECanvasSelection is a little complicated
  DECanvasSelection *fakeSelection = [DECanvasSelection
     newWithSelectionState:state
               activeState:self.canvasState.stateID
             modifierFlags:0
          currentSelection:@[
          ] // Pretend that nothing is selected to answer the question "what layer should get selected based on these hit results"
    currentSelectionParent:_focusedLayerIdentifier
          currentContainer:self.currentContainer];

  return [fakeSelection selectionModelForState:DECanvasSelectionStateMouseDown
                        selectionComesFromRoot:NO
                           hitTestResultsArray:@[ hitTestLayers ]];
}

- (nullable NSMenu *)contextualMenuInState:(DEIdentifier)state
                                  renderer:(DRRenderer *)renderer
                                 withPoint:(CGPoint)point
                                   gesture:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  // We do not have any contextual menu items based on the current tool, so we should clear the tool.
  if (self.selectedToolbarItem) {
    self.selectedDrawingTool = nil;
  }

  DECanvasSelectionModel *newSelection = [self _newSelectionFromState:state withRenderer:renderer andPoint:point];
  if (!newSelection) {
    return nil;
  }

  NSNumber *hit = newSelection.layersToFocus.firstObject;
  if (!hit) {
    return nil;
  }

  NSArray *currentSelection = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];

  // Using the same behavior as Sketch.
  // If the current selection has the right clicked layer then the selection stays the same.
  // Otherwise only the right clicked layer gets selected.

  if (!([currentSelection containsObject:hit] && state == self.canvasState.stateID)) {
    [self performSelectionModel:newSelection];
  }

  BOOL canEditCurrentContainer = [self.editorInterface canEditCurrentContainer];

  DEPatchInstance *layer = [self.currentContainer.patchGraph findPatchWithIdentifier:hit.deIdentifierValue];
  DEDeviceInfo *device = self.editorInterface.device;
  NSView *menuView = gesture.view;
  if (!device || !menuView) {
    return nil;
  }
  return [DELayerContextMenu menuForLayerInstance:layer
                          canEditCurrentContainer:canEditCurrentContainer
                                         fromView:menuView
                                         renderer:renderer
                                       deviceInfo:device
                                         delegate:self];
}

- (void)mouseDoubleClickedInState:(DEIdentifier)state
                         renderer:(DRRenderer *)renderer
                        withPoint:(CGPoint)point
                          gesture:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  DEIdentifier hit = [self layerToHitForEvent:[NSApp currentEvent] parent:_focusedLayerIdentifier];
  if (hit != DEIdentifierInvalid) {
    // Grab a canvas layer model for this hit
    DECanvasLayerModel *model = [self canvasLayerModelForIdentifier:hit];
    if (model.textProperty) {
      // Initiate editing on this
      [self beginTextEditing:model.identifier
                    textPort:model.textProperty.layerPort.identifier
                     onPoint:[NSValue valueWithPoint:NSPointFromCGPoint(point)]];
    } else {
      DEPatchInstance *patch = [self.currentContainer findPatchWithIdentifier:model.identifier];
      if (patch && [self.editorInterface canEnterPatchGroupInstance:patch]) {
        [self.editorInterface inspectComponentInstanceAndCenterInCanvas:patch];
      }
    }
  }
}

- (void)draggingUpdatedInState:(DEIdentifier)state
                     withPoint:(const CGPoint)point
                      renderer:(DRRenderer *)renderer
                       gesture:(DEPanGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  // Prioritize tool gesture handling
  if (_currentToolRecognizer) {
    _spaceDown = gesture.spaceDown;
    [self _draggingUpdatedForToolInState:state withPoint:point renderer:renderer gesture:gesture];
    return;
  }

  // Handle selection normally if we don't have a tool
  DECanvasSelectionModel *model = [_currentSelection selectionModelForState:DECanvasSelectionStateMouseDragged
                                                     selectionComesFromRoot:NO
                                                        hitTestResultsArray:nil];
  if (model.ableToStartDragSelecting) {
    [self _handleDragSelectionWithPoint:point gestureRecognizer:gesture];
  } else if (model.ableToStartMovingSelectedLayers) {
    [self _draggedLayersWithPoint:point gesture:gesture];
  } else {
    [self performSelectionModel:model];
  }
}

- (void)_draggingUpdatedForToolInState:(DEIdentifier)state
                             withPoint:(const CGPoint)point
                              renderer:(DRRenderer *)renderer
                               gesture:(DEPanGestureRecognizer *)gesture
{
  // Floor translation because we want the size to be less than or equal to the drag distance, never more.
  CGPoint translation = [gesture translationInView:gesture.view];
  const CGPoint flooredTranslation = CGPointMake(floor(translation.x), floor(translation.y));

  // Adjust the point with translation to account for DEPanGestureRecognizer's tolerance, and make sure we round.
  const CGPoint roundedAdjustedPoint = roundPoint(CGPointMake(point.x - translation.x, point.y - translation.y));

  if (gesture.state == NSGestureRecognizerStateBegan) {
    // This can start tool recognition
    [_currentToolRecognizer canvas:self
               mouseDraggedAtPoint:roundedAdjustedPoint
                           inState:state
                       translation:flooredTranslation
                          renderer:renderer];
  } else if (gesture.state == NSGestureRecognizerStateChanged) {
    [_currentToolRecognizer canvas:self
               mouseDraggedAtPoint:point
                           inState:state
                       translation:flooredTranslation
                          renderer:renderer];
  } else if (gesture.state == NSGestureRecognizerStateEnded || gesture.state == NSGestureRecognizerStateCancelled ||
             gesture.state == NSGestureRecognizerStateFailed) {
    CGPoint location = [gesture locationInView:renderer.outputView];

    if (gesture.state == NSGestureRecognizerStateCancelled) {
      [_currentToolRecognizer canvas:self mouseCancelledAtPoint:location inState:0 renderer:renderer];
    } else {
      [_currentToolRecognizer canvas:self mouseUpAtPoint:location inState:0 renderer:renderer];
    }
  }
}

- (void)_handleDragSelectionWithPoint:(CGPoint)point gestureRecognizer:(DEPanGestureRecognizer *)gesture
{
  if (gesture.state == NSGestureRecognizerStateBegan) {
    _dragSelectionOrigin = diamond::toCGPoint([self alignPositionWithPixelGrid:{point.x, point.y}]);
    _dragSelectionExtent = _dragSelectionOrigin;
  } else if (gesture.state == NSGestureRecognizerStateChanged) {
    _dragSelectionExtent = point;
    _dragSelectionRect = CGRectStandardize(CGRectMake(_dragSelectionOrigin.x,
                                                      _dragSelectionOrigin.y,
                                                      _dragSelectionExtent.x - _dragSelectionOrigin.x,
                                                      _dragSelectionExtent.y - _dragSelectionOrigin.y));

    // Update selection
    auto *renderInfo = self.activeRenderStateInfo;
    NSArray<NSArray<DEPatchIndexPathModel *> *> *hitTestSets =
      [renderInfo hitTestLayerPatchAndAncestorsForEditingInRect:_dragSelectionRect
                                                    parentLayer:_focusedLayerIdentifier
                                                      loopIndex:self.loopIndex
                                                    passingTest:[self hitTestFilterForState:self.canvasState.stateID]];
    [self performSelectionModel:[_currentSelection selectionModelForState:DECanvasSelectionStateDragSelectionUpdated
                                                   selectionComesFromRoot:NO
                                                      hitTestResultsArray:hitTestSets]];
  } else if (gesture.state == NSGestureRecognizerStateEnded || gesture.state == NSGestureRecognizerStateCancelled ||
             gesture.state == NSGestureRecognizerStateFailed) {
    // Invalidate our selection rect
    _dragSelectionOrigin = CGPointZero;
    _dragSelectionExtent = CGPointZero;
    _dragSelectionRect = CGRectZero;
  }

  self.view.canvasLayerManipulationView.dragSelectionRect = _dragSelectionRect;
}

- (void)_draggedLayersWithPoint:(CGPoint)point gesture:(DEPanGestureRecognizer *)gesture
{
  // Prevent dragging unless we have at least one selected layer with a position property
  if (_selectedLayerIdsWithPositionProperty.count == 0) {
    if (gesture.state == NSGestureRecognizerStateBegan) {
      // We haven't started, so we can just return.
      return;
    } else {
      // Something started, so we need to cancel so cleanup can happen.
      gesture.state = NSGestureRecognizerStateCancelled;
    }
  }

  DEQPLTimedAction *timedAction;

  if (gesture.state == NSGestureRecognizerStateBegan) {
    [self.view.window disableCursorRects];
    _analyzePerformanceOfNextContinuousOperation =
      NO; // Reset this, so that any lingering flag set from last interaction won't be around

    // If we have option down then we need to make copies of our selected layers first
    if (NSApp.currentEvent.optionIsDown) {
      // Grab some state that needs to be restored or known prior to the duplication.
      CGRect previousUnionSelectionRect = _unionSelectionRect;
      // Make sure we say we are option dragging before duplicating patches as some focus change invalidation relies on this
      _optionDragging = YES;
      _optionDraggingSelectionParent = [self _parentPatchOfSelectedLayerModels:_selectedLayerModels];

      // We handle the undo group manually because we have to open it before we insert the duplicated layers.
      [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasManipulation];

      const BOOL duplicated = [self.editorInterface duplicatePatches:_selectedLayerIdsWithPositionProperty];
      if (duplicated) {
        [[DRCursor dragCopyCursor] push];
      } else {
        // If the operation fails, we shouldn't continue.
        _optionDragging = NO;
        _optionDraggingSelectionParent = DEIdentifierInvalid;
        gesture.state = NSGestureRecognizerStateCancelled;
        // Close out the undo group we just opened if duplication failed.
        [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasManipulation];
      }

      self.view.canvasLayerManipulationView.draggingLayers = !_optionDragging || _editingLayerInfoById.count > 0;

      // This gets reset as a result of the duplication so make sure we update it here
      _unionSelectionRect = previousUnionSelectionRect;
    } else {
      [[DRCursor arrowCursor] push];
      timedAction = [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.REORDER_LAYER_SETUP
                                                     startTime:gesture.currentFrameBeginTime];
      [self.activeRenderer trackAction:timedAction];

      NSArray<NSNumber *> *selectedIds = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
      _visualLayoutReorderOperation = [DEVisualLayoutReorderOperation operationWithDelegate:self
                                                                              fromSelection:selectedIds];
      [_visualLayoutReorderOperation startLayoutReordering];
    }
  } else if (gesture.state == NSGestureRecognizerStateEnded || gesture.state == NSGestureRecognizerStateCancelled) {
    // Reset our cursor state
    [DRCursor pop];
    [self.view.window enableCursorRects];
    [self.view.window resetCursorRects];

    self.view.canvasLayerManipulationView.draggingLayers = NO;

    if (gesture.state == NSGestureRecognizerStateCancelled) {
      [_visualLayoutReorderOperation cancelLayoutReordering];
      _visualLayoutReorderOperation = nil;
    }
    if (gesture.state == NSGestureRecognizerStateEnded) {
      if (_visualLayoutReorderOperation.hasCases) {
        timedAction = [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.REORDER_LAYER
                                                       startTime:gesture.currentFrameBeginTime];
        [self.activeRenderer trackAction:timedAction];
      }
    }
  } else if (gesture.state == NSGestureRecognizerStateChanged) {
    self.view.canvasLayerManipulationView.draggingLayers = !_optionDragging || _editingLayerInfoById.count > 0;
  }

  DECanvasVisualOverlays showOverlays = DECanvasVisualOverlaysGuides | DECanvasVisualOverlaysToolTip;
  BOOL supportAxisLock = YES;
  if (_visualLayoutReorderOperation.hasCases) {
    if (_analyzePerformanceOfNextContinuousOperation && !timedAction) {
      timedAction = [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.REORDER_LAYER_PREVIEW
                                                     startTime:gesture.currentFrameBeginTime];
      [self.activeRenderer trackAction:timedAction];
    }

    BOOL changedScenario = [_visualLayoutReorderOperation updateMousePosition:point];

    if (timedAction.actionID == QPLOrigamiStudioModule.REORDER_LAYER_PREVIEW) {
      if (changedScenario) {
        _analyzePerformanceOfNextContinuousOperation = NO;
      } else {
        [timedAction cancel];
        timedAction = nil;
      }
    }

    showOverlays = DECanvasVisualOverlaysNone;
    supportAxisLock = NO;
  } else {
    if (_analyzePerformanceOfNextContinuousOperation) {
      timedAction = [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.DRAG_LAYER_NON_LAYOUT_FIRST_FRAME
                                                     startTime:gesture.currentFrameBeginTime];
      [self.activeRenderer trackAction:timedAction];
      _analyzePerformanceOfNextContinuousOperation = NO;
    }
  }

  // If duplicating and we do not have information for the duplicated layers, yet, try to update them now.
  if (_optionDragging && _editingLayerInfoById.count == 0) {
    [self _updateEditingInfoForSelectedLayerModels:_selectedLayerModels];
  }

  // Only call the manipulate logic if we are not duplicating layers, or if we are duplicating layers,
  // call once we have information about them.
  if (!_optionDragging || _editingLayerInfoById.count > 0) {
    auto __weak weakSelf = self;
    [self
      visuallyManipulateLayersWithInfo:
        [self _manipulationInfoFromCurrentSelectionWithManipulatedLayer:_manipulatedLayerModelIdentifier]
                             operation:[DECanvasMoveLayerOperation moveLayerOperationSupportsAxisLock:supportAxisLock]
                          gestureState:[[DECanvasGestureState alloc]
                                         initWithRecognizerState:gesture.state
                                                     translation:[gesture translationInView:gesture.view]
                                                        rotation:0]
          manipulationFinishedCallback:^{
            if (auto strongSelf = weakSelf) {
              // Reset our option dragging state.
              const BOOL wasOptionDragging = strongSelf->_optionDragging;
              if (wasOptionDragging) {
                strongSelf->_optionDragging = NO;
                strongSelf->_optionDraggingSelectionParent = DEIdentifierInvalid;
              }
              [strongSelf->_visualLayoutReorderOperation commitLayoutReordering];
              strongSelf->_visualLayoutReorderOperation = nil;
              if (wasOptionDragging) {
                // Option dragging handles the undo group itself, so we have to close ourself.
                [strongSelf.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasManipulation];
              }
            }
          }
                       layerIdentifier:DEIdentifierInvalid
                                handle:DELayerHandleAny
                          showOverlays:showOverlays
                    shouldUseUndoGroup:!_optionDragging];
  }

  if (timedAction) {
    // If the renderer tracking this action was used as a priority renderer then this won't be needed because
    // it will have already changed state. If the manipulators didn't use the priorityRenderer API (for example,
    // dragging just sets values without an insertion model) then this makes sure the action is still tracked.
    [timedAction transitionToStateIfAppropriate:DRTimedActionStateSentToEngine];
  }

  if (gesture.state == NSGestureRecognizerStateBegan) {
    _analyzePerformanceOfNextContinuousOperation = YES; // Measure one frame of changing the drag
  }
}

- (void)resizedLayer:(DEIdentifier)layerPatchId
            withRect:(CGRect)screenRect
             gesture:(DELayerResizeGestureRecognizer *)gesture
              handle:(DELayerHandle)handle
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  [self visuallyManipulateLayersWithInfo:[self _manipulationInfoFromCurrentSelectionWithManipulatedLayer:layerPatchId]
                               operation:[DECanvasResizeLayerOperation new]
                            gestureState:[[DECanvasGestureState alloc]
                                           initWithRecognizerState:gesture.state
                                                       translation:{gesture.sizeOffset.width, gesture.sizeOffset.height}
                                                          rotation:0]
            manipulationFinishedCallback:nil
                         layerIdentifier:layerPatchId
                                  handle:handle
                            showOverlays:DECanvasVisualOverlaysGuides | DECanvasVisualOverlaysToolTip
                      shouldUseUndoGroup:YES];
}

- (void)rotatedLayer:(DEIdentifier)layerPatchId
        withRotation:(CGFloat)zRotation
             gesture:(DELayerRotateGestureRecognizer *)gesture
              handle:(DELayerHandle)handle
{
  LOG_GESTURE_EVENT();
  [self _onGestureRecognized:gesture];

  [self visuallyManipulateLayersWithInfo:[self _manipulationInfoFromCurrentSelectionWithManipulatedLayer:layerPatchId]
                               operation:[DECanvasRotateLayerOperation new]
                            gestureState:[[DECanvasGestureState alloc] initWithRecognizerState:gesture.state
                                                                                   translation:CGPointZero
                                                                                      rotation:gesture.currentRotation]
            manipulationFinishedCallback:nil
                         layerIdentifier:layerPatchId
                                  handle:handle
                            showOverlays:DECanvasVisualOverlaysGuides | DECanvasVisualOverlaysToolTip
                      shouldUseUndoGroup:YES];
}

- (void)addInteractionClicked:(DEIdentifier)layerPatchId
                      gesture:(NSGestureRecognizer *)gesture
                       handle:(DELayerHandle)handle
{
  LOG_GESTURE_EVENT();
  DEPatchInstance *layerPatchInstance = [self.currentContainer findPatchWithIdentifier:layerPatchId];
  DEInteractionMenu *interactionMenu = [[DEInteractionMenu alloc] initWithEditorInterface:self.editorInterface
                                                                            patchInstance:layerPatchInstance
                                                                               deviceInfo:self.device];

  [interactionMenu de_popUpMenuPositioningItem:[interactionMenu.itemArray firstObject]
                                    atLocation:[gesture locationInView:gesture.view]
                                        inView:gesture.view];
}

- (void)_onGestureRecognized:(NSGestureRecognizer *)gesture
{
  // Whenever a gesture starts in canvas, make sure that canvas is the first responder.
  if (gesture.state == NSGestureRecognizerStateBegan) {
    [self makeCanvasViewFirstResponder];
  }
}

#pragma mark - Renderer Updates

- (void)canvasUpdatedRenderer:(DRRenderer *)renderer frameNumber:(int64_t)frame forState:(DEIdentifier)identifier
{
  // If the measurement controller exists, then force it to update in case the layer
  // being measured has changed at all.
  if (_measurementController) {
    [_measurementController forceUpdate];
  }

  // bail early if we don't need to update any of the components.
  if (!_enabled) {
    return;
  }

  {
    // Update the natural size, if it has changed.
    const auto &currentSize = renderer.naturalSize;
    const auto previousSize = folly::get_optional<std::optional>(_naturalSizesOfArtboards, identifier);
    if (!previousSize.has_value() || !CGSizeEqualToSize(currentSize, *previousSize)) {
      _naturalSizesOfArtboards[identifier] = currentSize;
      self.view.canvasStateManipulationView.naturalSizesOfArtboards = _naturalSizesOfArtboards;
      [self _updateStateFrameForStateID:identifier];
    }
  }

  if (!_hasCalculatedInitialTransform) {
    _hasCalculatedInitialTransform = YES;
    [self.view invalidateViewTransform];
    [self.view recalculateOverlayCanvasStateFrames];
  }

  if (identifier == self.canvasState.stateID) {
    // This used to fire all the time, but nothing seems broken and canvas states are sort of a
    // half-baked, half-removed feature, so just changed this to a warning.
    DEReportWarningIfNot(renderer == [self activeRenderer], @"These should match since it's the selected state");

    if (_beginTextEditingIdentifier != DEIdentifierInvalid) {
      [self beginTextEditing:_beginTextEditingIdentifier textPort:_beginTextEditingPortIdentifier onPoint:nil];
    }

    [self _rebuildVisualManipulationState];
  }
}

#pragma mark - Canvas Manipulation Utils

- (DEFloatVec2)alignPositionWithPixelGrid:(DEFloatVec2)position
{
  CGFloat scale = self.device.screenScale;
  return {
    roundToPixelGrid(position.x, scale),
    roundToPixelGrid(position.y, scale),
  };
}

- (CGRect)alignRectWithPixelGrid:(CGRect)rect
{
  CGFloat scale = self.device.screenScale;
  return {{
            std::floor(rect.origin.x * scale) / scale,
            std::floor(rect.origin.y * scale) / scale,
          },
          {
            std::ceil(rect.size.width * scale) / scale,
            std::ceil(rect.size.height * scale) / scale,
          }};
}

- (void)canvasBeginRenamingState:(DEIdentifier)ident
{
  self.editor.focus = [DEEditorFocus canvasStateTitle:ident patchID:self.canvasState.patchID context:nil];
}

- (void)canvasChangedName:(NSString *)text forState:(DEIdentifier)stateID
{
  if (stateID != self.canvasState.stateID) {
    DEReportMustFix(@"Should only be attempting to change the name of the active canvas state.");
    return;
  }

  // Focus the state again, so undoing the name change will not refocus the title.
  self.editor.focus = self.activeStateFocus;

  DEInsertionModel *im = nil;
  if (self.canvasState.isScreen) {
    if (DEPatchInstance *const screenModel =
          [self.modelController.composition.root.patchGraph findPatchWithIdentifier:self.canvasState.patchID]) {
      DEPatchInstance *const renamedScreenModel = [screenModel modelByChangingName:text];
      im = self.currentContainerInsertionModel;
      im = [im insertionModelWithPatch:[im.patch modelWithUpdate:renamedScreenModel]];
    } else {
      DEReportMustFix(@"Unable to find screen patch to update name for canvas state.");
    }
  } else if (self.canvasState.isComponent) {
    // Update main component name
    if (DEPatchContainer *const mainComponent =
          [self.modelController.composition findContainer:self.canvasState.patchID]) {
      DEPatchContainer *const renamedMainComponent = [mainComponent modelByChangingName:text];
      im = [DEInsertionModel modelWithPatch:renamedMainComponent];
    } else {
      DEReportMustFix(@"Unable to find main component to update name for canvas state.");
    }
  }
  if (im) {
    [self.editor insertInsertionModel:im];
  } else {
    DEReportMustFix(@"Renaming canvas state did not specify an insertion model to perform update.");
  }

  // HACK: find a better way to reset first responder after it's used on a sub-item, or make a responder for this situation
  [self makeCanvasViewFirstResponder];
}

#pragma mark - Alignments

- (void)alignLayersWithAlignmentOperation:(DECanvasAlignmentOperation)operation
{
  DECanvasLayerModel *layerModel = _selectedLayerModels.firstObject;
  auto rendererAndLayer = [self _findLayerWithCorrespondingRenderer:layerModel.identifier loopIndex:self.loopIndex];
  if (!rendererAndLayer.layer.isValid()) {
    return;
  }

  const auto &alignedRects = DECanvasAlignLayers(
    _selectedLayerModels, rendererAndLayer.rendererInfo, self.currentContainer, operation, self.device.screenScale);

  // Process the aligned info
  for (const auto &alignedInfo : alignedRects) {
    // Grab the model from the aligned info so we make sure to apply to the correct layer if the operation sorted layers
    DECanvasLayerModel *model = alignedInfo.getModel();
    DEFloatVec3 newPosition = alignedInfo.alignedPosition();

    // Apply the new values
    if (model.positionProperty) {
      [self setValue:[DEValue valueWithFloatVec2:{newPosition.x, newPosition.y}]
        forCanvasProperty:model.positionProperty];
    }
  }
}

#pragma mark - Tools

static CGSize _sizeForPlaceholderForDrawingTool(DECanvasDrawingToolbarItem *drawingTool)
{
  if ([drawingTool.layerPrototype isEqualToString:DEPatchPrototypeTextLayer]) {
    return CGSizeMake(28, 17);
  }
  return CGSizeMake(20, 20);
}

- (void)setSelectedDrawingTool:(DECanvasDrawingToolbarItem *)selectedDrawingTool
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_selectedDrawingTool,
                                                                                        selectedDrawingTool);

  auto oldDrawingTool = _selectedDrawingTool;

  _selectedDrawingTool = selectedDrawingTool;
  // Set this so we can keep a single source of 'what tool is selected in the toolbar'
  self.selectedToolbarItem = selectedDrawingTool;

  // Clean any previous visual layout operation.
  [_prospectiveLayoutManager cancelPropspectiveLayout];
  _prospectiveLayoutManager = nil;

  if (selectedDrawingTool) {
    QPLMarkerStart(QPLOrigamiStudioModule.DRAW_LAYER_WITH_LAYOUT_SETUP, kQPLDefaultInstanceKey);

    NSArray<NSNumber *> *selectedIds = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
    _prospectiveLayoutManager =
      [DECanvasProspectiveLayoutManager managerWithDelegate:self
                                              fromSelection:selectedIds
                                        withPlaceholderSize:_sizeForPlaceholderForDrawingTool(selectedDrawingTool)];
    [_prospectiveLayoutManager startProspectiveLayout];

    QPLMarkerEnd(
      QPLOrigamiStudioModule.DRAW_LAYER_WITH_LAYOUT_SETUP, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);

    _analyzePerformanceOfNextContinuousOperation = YES; // Measure one frame of hovering and seeing the layer preview
  }

  // Setup for this tool
  _currentToolRecognizer =
    [[(Class)selectedDrawingTool.recognizerClass alloc] initWithDrawingToolbarItem:selectedDrawingTool];

  [self.view addCursorRect:self.view.bounds
                    cursor:selectedDrawingTool.cursor.cursor ?: [[DRCursor arrowCursor] cursor]];

  for (id<DECanvasDrawingToolObserver> observer in _drawingToolObservers) {
    [observer canvasDrawingToolDidChangeFrom:oldDrawingTool to:selectedDrawingTool];
  }
}

- (nullable id<DEMainLookup>)mainLookup
{
  return self.modelController.mainLookup;
}

- (void)setComposition:(DEComposition *)composition
{
  DSetterReturnIfSameValue(_composition, composition);

  _composition = composition;

  // Pass composition to views.
  self.view.canvasStateManipulationView.composition = _composition;

  // Pass other items to views.
  self.view.canvasStateTitlesView.canvasStates = _composition.canvasStates;
  self.view.canvasStateRenderersView.canvasStates = _composition.canvasStates;

  // Update positions from composition and pass to views.
  [_canvasStatePositionManager readInitialStatePositionsFromComposition:_composition];
  [self _updateStateFrames];

  // Update bimap with mapping from stateID to patchID
  boost::bimap<DEIdentifier, DEIdentifier> stateIDToPatchID;
  for (DECanvasStateModel *const state in _composition.canvasStates) {
    stateIDToPatchID.insert(boost::bimap<DEIdentifier, DEIdentifier>::value_type(state.stateID, state.patchID));
  }
  _stateIDToPatchID = std::move(stateIDToPatchID);
}

- (void)setSelectedToolbarItem:(id<DECanvasToolbarItem>)selectedToolbarItem
{
  // -1 means nothing selected in the touch bar so we should make sure to update if we have a nil item
  // but the touch bar is reflecting a different selection
  BOOL needsUpdate = _selectedToolbarItem != selectedToolbarItem ||
    (selectedToolbarItem == nil && _touchBarControl.selectedSegment >= 0);

  // No-op if not needed
  if (!needsUpdate) {
    return;
  }

  _selectedToolbarItem = selectedToolbarItem;

  [self trackToolChange:selectedToolbarItem];
  if (_touchBarControl) {
    NSInteger index = -1;
    if (_selectedToolbarItem) {
      index = [_toolbarItemManager touchBarIndexForItem:_selectedToolbarItem];
      if (index == NSNotFound) {
        index = -1;
      }
    }
    _touchBarControl.selectedSegment = index;
  }
}

- (DEInsertionModel *)currentContainerInsertionModel
{
  return self.editor.currentContainerInsertionModel;
}

- (DEEditorFocus *)focusForCanvasTool
{
  // Special case for when nothing is selected
  if (self.focus.selectedPatches.count == 0) {
    DECanvasStateModel *const currentCanvasState =
      [self.modelController.composition findCanvasState:self.editor.selectedRenderer];
    if (currentCanvasState) {
      return [DEEditorFocus layerPatch:currentCanvasState.patchID];
    }
  }
  return self.focus;
}

- (DEInsertionModel *)currentContainerInsertionModelForCanvasTool
{
  return [self.currentContainerInsertionModel insertionModelWithFocus:self.focusForCanvasTool];
}

- (DELayer *)hierarchyModelToInsertLayerInto
{
  // Just use default insertion
  return nil;
}

- (BOOL)tool:(DECanvasDrawingToolbarItem *)tool
  insertInsertionModel:(DEInsertionModel *)model
      priorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  if (_selectedDrawingTool == tool) {
    [self insertInsertionModel:model priorityRenderer:priorityRenderer];

    _prospectiveLayoutManager = nil;
    [self trackToolUsed:tool];
    return true;
  } else {
    return false;
  }
}

- (void)setToolInteractingLayer:(DEIdentifier)ident
{
  self.manipulatedLayerModelIdentifier = ident;
}

- (DELibraryInstance)libraryPatchWithPrototype:(NSString *)prototype
{
  return [self.patchLibrary defaultNewInstanceForPrototype:prototype];
}

- (void)_updateStateSelectionFromKeyboardEvent:(DEIdentifier)identifier
                                selectionState:(DECanvasSelectionState)selectionState
                                 selectedLayer:(nullable DELayer *)selectedLayer
{
  _currentSelection = [DECanvasSelection newWithSelectionState:identifier
                                                   activeState:self.canvasState.stateID
                                                 modifierFlags:0
                                              currentSelection:[self _selectedLayerPatchIdentifiersWithFocus:self.focus]
                                        currentSelectionParent:_focusedLayerIdentifier
                                              currentContainer:self.currentContainer];

  [self performSelectionModel:[_currentSelection selectionModelForState:selectionState selectedLayer:selectedLayer]];
}

- (void)_updateStateSelection:(DEIdentifier)identifier
                      atPoint:(CGPoint)point
               selectionState:(DECanvasSelectionState)selectionState
                     renderer:(DRRenderer *)renderer
{
  const int32_t marker = QPLOrigamiStudioModule.SELECT_LAYER;
  QPLMarkerStart(marker, kQPLDefaultInstanceKey);

  NSEventModifierFlags flags = [NSApp currentEvent].modifierFlags;
  NSArray<NSNumber *> *selection = [self _selectedLayerPatchIdentifiersWithFocus:self.focus];
  _currentSelection = [DECanvasSelection newWithSelectionState:identifier
                                                   activeState:self.canvasState.stateID
                                                 modifierFlags:flags
                                              currentSelection:selection
                                        currentSelectionParent:_focusedLayerIdentifier
                                              currentContainer:self.currentContainer];

  NSArray<DEPatchIndexPathModel *> *hitTestLayers = [renderer.evaluator.renderStateInspector
    hitTestLayerPatchAndAncestorsForEditing:point
                                parentLayer:_currentSelection.hitTestParentForSelection
                                  loopIndex:self.loopIndex
                             rootIdentifier:renderer.renderRootIdentifier
                                   rootSize:renderer.screenSize
                                passingTest:[self hitTestFilterForState:identifier]];

  BOOL rootSelection = NO;

  if (!hitTestLayers.count && selection.count) {
    hitTestLayers = [renderer.evaluator.renderStateInspector
      hitTestLayerPatchAndAncestorsForEditing:point
                                  parentLayer:0
                                    loopIndex:self.loopIndex
                               rootIdentifier:renderer.renderRootIdentifier
                                     rootSize:renderer.screenSize
                                  passingTest:[self hitTestFilterForState:identifier]];
    rootSelection = YES;
  }

  DECanvasSelectionModel *selectionModel =
    [_currentSelection selectionModelForState:selectionState
                       selectionComesFromRoot:rootSelection
                          hitTestResultsArray:hitTestLayers ? @[ hitTestLayers ] : nil];

  // CHANGE_CONTAINER is being separately monitored for performance
  if (selectionModel.shouldSelectContainer) {
    QPLMarkerDrop(marker, kQPLDefaultInstanceKey);
  }

  [self performSelectionModel:selectionModel];

  if (!selectionModel.shouldSelectContainer) {
    QPLMarkerPoint(marker, kQPLDefaultInstanceKey, "FinishedSettingState", QPLLogLevelInfo);
    // Some things are not visible until the next runloop, such as the inspector rebuilding itself
    [DRunLoopObserver performOnNextRunloop:^{
      QPLMarkerEnd(marker, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);
    }];
  }
}

- (void)tool:(DECanvasTool *)tool
  didBeginRecognizing:(id<DECanvasToolRecognizer>)recognizer
              atPoint:(CGPoint)point
              inState:(DEIdentifier)state
             renderer:(DRRenderer *)renderer
{
  [_prospectiveLayoutManager endProspectiveLayout];
  [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasTool];
  if (self.canvasState.stateID != state) {
    [self _updateStateSelection:state atPoint:point selectionState:DECanvasSelectionStateMouseDown renderer:renderer];
  }
}

- (void)tool:(DECanvasDrawingToolbarItem *)tool didEndRecognizing:(id<DECanvasToolRecognizer>)recognizer
{
  DEReportMustFixIfNot(_selectedDrawingTool == tool, @"Trying to end recognizing for a non-active tool.");

  self.selectedDrawingTool = nil;
  _sizeDragging = NO;
  _currentToolManipulationInfo = nil;

  [self _updateToolGestureWithState:NSGestureRecognizerStateEnded translation:CGPointZero];

  self.manipulatedLayerModelIdentifier = DEIdentifierInvalid;
  [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasTool];
}

- (BOOL)toolCanBeginResizing:(DECanvasDrawingToolbarItem *)tool
{
  [self _checkForCurrentToolManipulationInfo];
  return _currentToolManipulationInfo != nil;
}

- (BOOL)tool:(DECanvasDrawingToolbarItem *)tool resizeLayerWithRect:(CGRect)rect translation:(CGPoint)translation
{
  _sizeDragging = YES;

  // Take zoom level into account
  const CGFloat zoomLevel = self.view.currentZoomLevel;
  translation = CGPointMake(translation.x * zoomLevel, translation.y * zoomLevel);

  // Set up some initial state if we need to
  [self _checkForCurrentToolManipulationInfo];
  if (!_currentToolManipulationInfo) {
    return NO;
  }

  translation.y *= -1;
  [self _updateToolGestureWithState:NSGestureRecognizerStateChanged translation:translation];
  return YES;
}

- (void)_checkForCurrentToolManipulationInfo
{
  if (!_currentToolManipulationInfo) {
    DERendererInspector *renderInfo = self.activeRenderStateInfo;
    DREditingLayerInfo *info = [renderInfo layerInfoForEditingForLayerPatch:self.manipulatedLayerModelIdentifier
                                                                  loopIndex:self.loopIndex];
    if (!info) {
      // If we haven't gotten information from the renderer yet we should just return and try again when the gesture changes
      return;
    }

    DECanvasLayerModel *manipulatedLayerModel = self.manipulatedLayerModel;
    if (!manipulatedLayerModel) {
      DEReportMustFix(@"We have info for manipulated layer with ID %llu but we do not have a model.",
                      self.manipulatedLayerModelIdentifier);
      return;
    }

    DECanvasEditingLayerInfo *editingInfo = [DECanvasEditingLayerInfo
      infoWithRendererBoundingRectInfo:info
                  transformFromContent:self.view.canvasLayerManipulationView.transformFromContent];

    // Store some info about this layer just created that we can use to visually manipulate as we draw
    _currentToolManipulationInfo =
      [DECanvasManipulationInfo infoWithLayersToManipulate:@[ manipulatedLayerModel ]
                                               editingInfo:@{@(self.manipulatedLayerModelIdentifier) : editingInfo}
                                manipulatedLayerIdentifier:self.manipulatedLayerModelIdentifier
                                         unionBoundingRect:CGRectZero];

    [self _updateToolGestureWithState:NSGestureRecognizerStateBegan translation:CGPointZero];
  }
}

- (void)_updateToolGestureWithState:(NSGestureRecognizerState)state translation:(CGPoint)translation
{
  [self visuallyManipulateLayersWithInfo:_currentToolManipulationInfo
                               operation:[DECanvasResizeAndMoveLayerOperation new]
                            gestureState:[[DECanvasGestureState alloc] initWithRecognizerState:state
                                                                                   translation:translation
                                                                                      rotation:0]
            manipulationFinishedCallback:nil
                         layerIdentifier:self.manipulatedLayerModelIdentifier
                                  handle:DELayerHandleBottomRight
                            showOverlays:DECanvasVisualOverlaysGuides | DECanvasVisualOverlaysToolTip
                      shouldUseUndoGroup:YES];
}

- (void)tool:(DECanvasDrawingToolbarItem *)tool
  beginTextEditingForLayer:(DEIdentifier)layer
                  textPort:(DEIdentifier)layerTextPort
{
  // Deciding on whether text tool is done recognizing yet
  [self beginTextEditing:layer textPort:layerTextPort onPoint:nil];
}

- (DEIdentifier)_sublayerContainerIdentifierInInstance:(DEPatchInstance *)instance
{
  DEComponentInstance *componentInstance = DESafeCastToClass(instance, DEComponentInstance);
  if (componentInstance) {
    DEComponentAndValues *main = [self.modelController.mainLookup componentAndValuesForInstance:componentInstance];
    return [main sublayerContainerIdentifierInInstanceIfAny:componentInstance];
  } else {
    // NOTE: If this is not a component, it cannot have a sublayer container.
    return DEIdentifierInvalid;
  }
}

- (CGPoint)transformedPointFromSelectedParent:(CGPoint)point
{
  id<DEMainLookup> mainLookup = self.mainLookup;
  if (!mainLookup) {
    return point;
  }

  // Selected Patch
  DEIdentifier selectedPatchID = self.focusForCanvasTool.selectedPatches.firstObject.deIdentifierValue;
  DEPatchInstance *selectedPatch = [self.currentContainer.patchGraph findPatchWithIdentifier:selectedPatchID];
  DEReportMustFixIfNil(selectedPatch, @"Patch with id:%llu not found", selectedPatchID);

  BOOL selectedLayerIsMask = [self.currentContainer.layerHierarchy isLayerMask:selectedPatchID];

  // Parent
  DELayer *parentLayerHierarchy =
    [self.currentContainer.layerHierarchy findParentOfLayerWithIdentifier:selectedPatchID];
  DEPatchInstance *parentLayer = nil;
  if (parentLayerHierarchy && !parentLayerHierarchy.isTopLevelHierarchy) {
    parentLayer = [self.currentContainer findPatchWithIdentifier:parentLayerHierarchy.identifier];
    DEReportMustFixIfNil(parentLayer, @"Patch with id:%llu not found", parentLayerHierarchy.identifier);
  }

  BOOL selectedLayerIsGroup = [selectedPatch canContainChildLayers:mainLookup];
  if (selectedLayerIsGroup || [parentLayer canContainChildLayers:mainLookup]) {
    // Work out what our patch identifier is
    DEIdentifier selectedPatchIdentifier = selectedPatch.identifier;
    if (selectedLayerIsGroup) {
      // Make sure we use the sublayer container as this might not be aligned at {0,0} in the parent
      DEIdentifier sublayerContainerIdentifierIfAny = [self _sublayerContainerIdentifierInInstance:selectedPatch];
      if (sublayerContainerIdentifierIfAny != DEIdentifierInvalid) {
        selectedPatchIdentifier = sublayerContainerIdentifierIfAny;
      }
    }

    // Work out what layer we should use to offset by. If the selection is a group and not
    // used as a mask, then use it (as if it is used as a mask, we will insert as masked and
    // want to be in the parent coordinates). Otherwise, use parent.
    DEIdentifier groupIdentifier = selectedLayerIsGroup && !selectedLayerIsMask
      ? selectedPatchIdentifier // Use our group identifier or our sublayer container
      : parentLayer.identifier; // Use our parent identifier

    DERendererInspector *renderInfo = self.activeRenderStateInfo;
    DREditingLayerInfo *info = [renderInfo layerInfoForEditingForLayerPatch:groupIdentifier loopIndex:self.loopIndex];
    if (info) {
      return CGPointMake(point.x - info.boundingRectInRoot.origin.x, point.y - info.boundingRectInRoot.origin.y);
    }
  }

  return point;
}

#pragma mark - Touchbar + Toolbar

// Helper Fn to invoke a toolbar action. Invoking it allows it to be handled by one code path.
NS_INLINE void _invokeToolbarItem(id<DECanvasToolbarItem> item)
{
  if (![NSApp sendAction:item.action to:nil from:item]) {
    NSBeep();
  }
}

- (void)_deselectAllToolbarItems
{
  self.selectedDrawingTool = nil;
  self.selectedToolbarItem = nil;
}

- (void)segmentedControlActivated:(NSSegmentedControl *)sender
{
  const NSUInteger toolIndex = sender.selectedSegment;
  DECanvasDrawingToolbarItem *tool = [_toolbarItemManager touchBarItemForIndex:toolIndex];

  // Invoke this action and let the default handlers take action
  _invokeToolbarItem(tool);
}

- (void)canvasDrawingToolSelected:(DECanvasDrawingToolbarItem *)item
{
  if (self.selectedDrawingTool == item) {
    self.selectedDrawingTool = nil;
  } else {
    self.selectedDrawingTool = item;
  }
}

- (void)insertionMenuControllerDidAddArtboard
{
  [self addScreenArtboard];
}

#pragma mark - NSTouchBar Support

- (NSTouchBar *)makeTouchBar
{
  NSTouchBar *bar = [NSTouchBar new];
  bar.delegate = self;
  bar.defaultItemIdentifiers = @[ kDECanvasToolsTouchBarIdentifier, NSTouchBarItemIdentifierOtherItemsProxy ];
  return bar;
}

- (NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier
{
  if ([identifier isEqualToString:kDECanvasToolsTouchBarIdentifier]) {
    const auto &touchBarButtons = _toolbarItemManager.touchBarItems;

    // We don't just want to check for a nil _touchBarControl as we may lazily load some items
    // so refresh whenever our item count doesn't match the count on the current NSSegmentedControl instance
    if (_touchBarControl.segmentCount != touchBarButtons.size()) {
      // Collect all the touch bar images
      NSMutableArray<NSImage *> *touchBarIcons = [NSMutableArray array];
      std::for_each(touchBarButtons.begin(), touchBarButtons.end(), [&](id<DECanvasToolbarItem> item) {
        if (item.touchBarIcon) {
          NSImage *icon = item.touchBarIcon;
          // Make sure we pass templated icons to the touch bar so they render in the correct color
          if (!icon.isTemplate) {
            [icon setTemplate:YES];
          }
          [touchBarIcons addObject:icon];
        }
      });
      _touchBarControl = [NSSegmentedControl segmentedControlWithImages:touchBarIcons
                                                           trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                 target:self
                                                                 action:@selector(segmentedControlActivated:)];
      for (int i = 0; i < touchBarIcons.count; i++) {
        [_touchBarControl setWidth:44 forSegment:i];
      }
    }
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = _touchBarControl;
    return item;
  }
  return nil;
}

#pragma mark - Mouse Events

- (void)flagsChanged:(NSEvent *)event
{
  [super flagsChanged:event];
  [self _invalidateMouseEvents:event];
}

- (void)mouseMoved:(NSEvent *)event
{
  DCanvasReturnIfEventIsntInCanvasView(event);
  [self _invalidateMouseEvents:event];
}

- (CGPoint)convertPointInRenderer:(CGPoint)pointInRenderer toLayerPatch:(DECanvasLayerModel *)layerPatch
{
  // TODO: Remove this function and implement a custom method in prospective layout.
  DERendererInspector *rendererInfo = [self rendererInfoForStateID:self.editor.selectedRenderer];
  // Since this always would use either a specific top-level component or the root, we don't need to create a patch index path that includes all the history of instances (like with patchBackStack).
  diamond::engine::PatchIndexPath layerToFind = diamond::engine::PatchIndexPath(layerPatch.identifier, self.loopIndex);

  return [rendererInfo convertPoint:pointInRenderer toLayerPath:layerToFind relativeTo:kTopLeftAnchorPoint];
}

- (void)_invalidateMouseEvents:(NSEvent *)event
{
  QPLTimestamp actionStartTime = QPLGetTimestamp();

  DEIdentifier hoveredLayer = [self _hoveredLayerWithEvent:event];

  if (_prospectiveLayoutManager) {
    CGPoint p = [self canvasPointFromEvent:event];
    if (auto topLevelModel = _prospectiveLayoutManager.rootLayerForVisualLayout) {
      DRRenderer *renderer = [self.view rendererForStateID:self.editor.selectedRenderer];
      const CGPoint pointInRenderer = [renderer.outputView convertPoint:p fromView:self.view.scrollDocumentView];
      BOOL changedDisplayedScenario = [_prospectiveLayoutManager updateMousePosition:pointInRenderer];

      if (_analyzePerformanceOfNextContinuousOperation && changedDisplayedScenario) {
        _analyzePerformanceOfNextContinuousOperation = NO;

        DEQPLTimedAction *timedAction =
          [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.DRAW_LAYER_WITH_LAYOUT_PREVIEW
                                           startTime:actionStartTime];
        [timedAction transitionToStateIfAppropriate:DRTimedActionStateSentToEngine];
        [self.activeRenderer trackAction:timedAction];
      }
    }
  }

  // Update if our current hover came from canvas or if there is a valid layer
  BOOL updateHover = !_canvasHoveredLayer.hoverWasSetOutsideOfCanvas ||
    (_canvasHoveredLayer.hoverWasSetOutsideOfCanvas && hoveredLayer != DEIdentifierInvalid);

  if (updateHover) {
    _canvasHoveredLayer = {
      .hoverWasSetOutsideOfCanvas = false,
      .hoveredLayers = hoveredLayer == DEIdentifierInvalid ? nil : @[ @(hoveredLayer) ],
    };
  }

  [self _invalidateHoveredLayer];

  // We don't want to consider the current focus parent for measurements, so hit test anything and support deep hit
  DEIdentifier measurementHoveredLayer = [self layerToHitForEvent:event parent:DEIdentifierInvalid];
  [self _updateLayerMeasurementsWithEvent:event hoveredLayer:measurementHoveredLayer];
}

- (DEIdentifier)_hoveredLayerWithEvent:(NSEvent *)event
{
  if (_selectedDrawingTool) {
    // We don't show the hover when a drawing tool is selected. The next click inserts a layer and wouldn't select the hovered layer
    return DEIdentifierInvalid;
  }

  DEIdentifier hitId = [self layerToHitForEvent:event parent:_focusedLayerIdentifier];
  if ([self.focus containsPatch:hitId]) {
    hitId = DEIdentifierInvalid;
  }
  return hitId;
}

- (DEIdentifier)_hoveredLayerForMeasurements
{
  // We just return the first hovered layer ID. If there are no hovered layers, this will return DEIdentifierInvalid
  return _canvasHoveredLayer.hoveredLayers.firstObject.deIdentifierValue;
}

- (void)_updateLayerMeasurementsWithEvent:(NSEvent *)event hoveredLayer:(DEIdentifier)hoveredLayer
{
  // NOTE: Do not use self.activeRenderer as that can return the Viewer and then this will inject
  // itself into the Viewer and hijinks will ensue.
  auto *const renderer = [self.view rendererForStateID:self.canvasState.stateID];

  // Should we even show measurements right now?
  const BOOL showMeasurements = _selectedLayerModels.count > 0 && !self.shortcutRouter.isHoldingShortcutKey &&
    [DECanvasLayerMeasurementController shouldShowMeasurementsWithEvent:event] && renderer != nil;

  if (showMeasurements) {
    if (!_measurementController) {
      DECanvasLayerModel *focused = [self canvasLayerModelForIdentifier:_focusedLayerIdentifier];
      const BOOL useCapHeightBaseline = [self layerHasCapHeightBaselineEnabled:focused];

      _measurementController = [[DECanvasLayerMeasurementController alloc] initWithRenderer:renderer];
      [_measurementController beginMeasuringWithCapHeightBaseline:useCapHeightBaseline];
    }

    // Update measuring if we're still valid
    [_measurementController updateMeasuringWithRenderer:renderer
                                    selectedLayerModels:_selectedLayerModels
                                     focusedParentLayer:_focusedLayerIdentifier
                                           hoveredLayer:hoveredLayer
                                              zoomScale:self.view.magnification
                                              loopIndex:self.loopIndex];
  } else if (!showMeasurements && _measurementController) {
    // Done measuring for now
    [_measurementController endMeasuring];
    _measurementController = nil;
  }
}

#pragma mark - DECanvasViewDelegate

- (void)canvasView:(DECanvasView *)canvasView changedScrollBounds:(CGRect)bounds
{
  // Invalidate style for zoom level
  [self _invalidateComponentStyle];
  [self _invalidateMouseEvents:[NSApp currentEvent]];

  // Frames could change, so update them.
  [canvasView recalculateOverlayCanvasStateFrames];
}

- (void)canvasView:(DECanvasView *)canvasView mouseDownInEmptyArea:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();

  // Ignore mouse down if we are currently panning, so we don't lose selection.
  if ([self canvasIsPanningOrZoomingToSelection]) {
    return;
  }

  [self _invalidateCurrentFocus];
  [self makeCanvasViewFirstResponder];

  [self.editor setFocus:[DEEditorFocus layers] andSelectedRenderer:DEIdentifierInvalid];
}

- (void)canvasView:(DECanvasView *)canvasView recalculatedTransformFromContent:(CGAffineTransform)transform
{
  [self _updateTransformsForEditingInfoModels:transform];
}

- (CGRect)boundingRectFromSelectedPatches
{
  return [self _boundingRectOfPatches:self.focus.selectedPatches];
}

- (void)canvasState:(DEIdentifier)state
  addedResourceFiles:(NSArray *)filePaths
                type:(DEValueType)type
            position:(CGPoint)position
{
  [self.editorInterface addResourcesFromFiles:filePaths
                                         live:NSApp.currentEvent.optionIsDown
                                         type:type
                      asLayerWithContentPoint:position
                               mutationSource:DEMutationSourceCanvasDrawing];
}

- (BOOL)canvasIsPanningOrZoomingToSelection
{
  return self.view.isPanningOrZooming;
}

- (void)canvasViewDidResignFirstResponder:(DECanvasView *)canvasView
{
  // When focus on the canvas view is lost, cancel the drawing tool selection if any.
  if (_selectedToolbarItem) {
    self.selectedToolbarItem = nil;
    self.selectedDrawingTool = nil;
  }
}

#pragma mark - DELayerContextMenuDelegate

// Note: The rest of the delegate methods are implemented in by the superclass DELayerEditorSurfaceController
// But this method needed to be different for the derived classes.
// Show info uses a different view/anchor rect for each derived class.
- (void)contextMenuShowInfoForLayer:(DEPatchInstance *)layer
                           fromView:(nullable NSView *)fromView
               showHiddenProperties:(BOOL)showHiddenProperties
{
  // Note: fromView ignored as we get the view from the renderer.
  DERendererInspector *rendererInfo = self.activeRenderStateInfo;
  NSView *anchorView = self.activeRenderer.outputView;
  if (!rendererInfo || !anchorView) {
    return;
  }
  CGRect rect = [rendererInfo boundingRectForLayerPatch:layer.identifier loopIndex:self.loopIndex];

  [self.editorInterface showPatchInfoPopoverForPatchInstance:layer
                                                    fromView:anchorView
                                        showHiddenProperties:showHiddenProperties
                                                        rect:rect
                                               preferredEdge:NSRectEdgeMaxX];
}

- (void)setPaused:(BOOL)paused
{
  self.view.paused = paused;
}

// Returns the value DECanvasView has for the pause state.
- (BOOL)paused
{
  return self.view.paused;
}

- (NSArray<DEPatchInstance *> *)selectedPatchesForContextMenu
{
  return [_selectedLayerModels map:^id(DECanvasLayerModel *canvasLayerModel) {
    return canvasLayerModel.patch;
  }];
}

- (DECanvasRendererLayerCorrespondence)_findLayerWithCorrespondingRenderer:(DEIdentifier)layerId
                                                                 loopIndex:(NSUInteger)loopIndex
{
  /*
   Here we try to find the best Renderer for a given layer. The ideal match is from the Canvas Renderer, but that might
   be paused if it is offscreen. We look at other Renderers and try to find one that isn't paused.
   */
  __block DECanvasRendererLayerCorrespondence bestMatch;
  auto checkRenderer = ^(DRRenderer *rendererToCheck, DEIdentifier layerIdInRenderer) {
    auto renderInspector = rendererToCheck.evaluator.renderStateInspector;

    if (!renderInspector || (rendererToCheck.paused && bestMatch.layer.isValid())) {
      // If this renderer is paused and we've already found a match, then this can't
      // be a better match. No need to try.
      return;
    }

    BOOL enabled;

    const DIdentifier renderRootIdentifier = rendererToCheck.renderRootIdentifier;
    const diamond::engine::RenderLayer &layer = [renderInspector findRenderLayerMustCheckIfValid:layerIdInRenderer
                                                                                       loopIndex:loopIndex
                                                                                         enabled:&enabled];
    if (layer.isValid() && enabled) {
      // If we are here, that means that either there wasn't a previous match or we are
      // the first unpaused Renderer to have the layer. This makes is the best match so far.
      DERendererInspector *inspector = nil;
      if (renderInspector) {
        inspector = [DERendererInspector newWithInspector:renderInspector
                                   rootRendererIdentifier:renderRootIdentifier
                                             canvasStates:self.modelController.composition.canvasStates];
      }
      bestMatch = {inspector, rendererToCheck.paused, layer};
    }
  };
  auto foundGreatMatch = ^BOOL() { // If this is true we can stop our search and return immediately
    return bestMatch.rendererInfo && !bestMatch.rendererIsPaused && bestMatch.layer.isValid();
  };

  // First check the active state's renderer for our selected canvas state
  checkRenderer([self.view rendererForStateID:self.canvasState.stateID], layerId);
  if (foundGreatMatch()) {
    return bestMatch;
  }

  // Then check the Viewer
  DEIdentifier layerIDInViewer = layerId;
  if (const DEIdentifier containerInstanceID = self.editor.instanceToObserveValuesOf.legacyPatchID) {
    // If we are inside a component instance then we need to find the *instance* of this
    // layer inside the Viewer, which has a different ID
    layerIDInViewer = DIdentifierComponentMapToInstance(containerInstanceID, self.editor.currentContainerID, layerId);
  }
  checkRenderer(self.editorInterface.viewerRenderer, layerIDInViewer);
  if (foundGreatMatch()) {
    return bestMatch;
  }

  // Now check the rest of the Renderers
  for (DECanvasStateModel *const state in _composition.canvasStates) {
    auto *const renderer = [self.view rendererForStateID:state.stateID];
    checkRenderer(renderer, layerId);
    if (foundGreatMatch()) {
      return bestMatch;
    }
  }

  // Out of options to check, so return what we've got
  return bestMatch;
}

- (CGSize)artboardSizeFromIdentifier:(DEIdentifier)artboardId
{
  return [self.editorInterface artboardSizeFromIdentifier:artboardId];
}

- (CGRect)boundingRectForLayerPatch:(DEIdentifier)patchId loopIndex:(NSUInteger)loopIndex
{
  if (patchId == 0) {
    return (CGRect) {.size = self.activeRenderer.screenSize};
  }
  CGSize artboardSize = [self artboardSizeFromIdentifier:patchId];
  if (CGSizeEqualToSize(CGSizeZero, artboardSize)) {
    auto rendererAndLayer = [self _findLayerWithCorrespondingRenderer:patchId loopIndex:loopIndex];
    if (rendererAndLayer.layer.isValid()) {
      return [rendererAndLayer.rendererInfo boundingRectForLayerPath:rendererAndLayer.layer.layerPath];
    } else {
      DEReportMustFix(@"Couldn't find patch %llu for bounding rect.", patchId);
      return CGRectZero;
    }
  }
  return {{0.0, 0.0}, artboardSize};
}

- (CGSize)computedSizeOfLayerID:(const DEIdentifier)layerID inState:(const DEIdentifier)stateID
{
  DERendererInspector *rendererInfo =
    stateID == DEIdentifierInvalid ? self.activeRenderStateInfo : [self rendererInfoForStateID:stateID];
  if (rendererInfo) {
    return [rendererInfo boundingRectForLayerPatch:layerID loopIndex:self.loopIndex].size;
  }
  return CGSizeZero;
}

- (nullable DREditingLayerInfo *)layerInfoForEditingForLayerPatch:(DEIdentifier)patch loopIndex:(NSUInteger)loopIndex
{
  auto rendererAndLayer = [self _findLayerWithCorrespondingRenderer:patch loopIndex:loopIndex];
  return [rendererAndLayer.rendererInfo layerInfoForEditingForLayerPath:rendererAndLayer.layer.layerPath];
}

#pragma mark - Image Export

- (DRImage *)imageFromLayer:(DEIdentifier)layer scale:(CGFloat)scale canvasStateID:(DEIdentifier)canvasStateID
{
  DRRenderer *renderer = [self _findBestRendererForLayer:layer canvasStateID:canvasStateID];
  return [renderer imageFromLegacyLayerID:layer
                                    scale:scale
                                  flipped:YES
                            updateShadows:YES
                     shouldPauseExecution:YES
                                   opaque:YES
                                  maxSize:CGSizeZero];
}

- (DRRenderer *)_findBestRendererForLayer:(DEIdentifier)layer canvasStateID:(DEIdentifier)canvasStateID
{
  DRRenderer *renderer;
  // If the canvas state is not invalid try to first use the one specified by the caller.
  if (DEIdentifierInvalid != canvasStateID) {
    renderer = [self.view rendererForStateID:canvasStateID];
  }

  // If we don't have a renderer either because we couldn't find it by id
  // or we didn't have an id to begin with
  // try to find one using the layer
  if (renderer == nil) {
    std::tie(canvasStateID, std::ignore) = [self _canvasStateAndContainerIDFromLayerIdentifier:layer];
    if (DEIdentifierInvalid != canvasStateID) {
      renderer = [self.view rendererForStateID:canvasStateID];
    }
  }

  // If the renderer is still empty use the active renderer as a fallback.
  return renderer ?: [self activeRenderer];
}

- (BOOL)canProvideImageFromLayer:(DEIdentifier)layer canvasStateID:(DEIdentifier)canvasStateID
{
  DRRenderer *renderer = [self _findBestRendererForLayer:layer canvasStateID:canvasStateID];
  const auto &renderLayer = [renderer.evaluator.renderStateInspector findRenderLayerMustCheckIfValid:layer loopIndex:0];
  return renderLayer.isValid();
}

- (NSImage *)previewImageForCanvasStateID:(DEIdentifier)stateId
{
  DRRenderer *renderer = [self.view rendererForStateID:stateId];
  DRImage *image = [renderer imageFromRendererWithScale:1.0f
                                                flipped:YES
                                          updateShadows:YES
                                   shouldPauseExecution:YES
                                                 opaque:YES
                                                maxSize:CGSizeZero];
  return [[NSImage alloc] initWithCGImage:image.CGImage size:image.size];
}

#pragma mark - Center Canvas

static DEIdentifier
_findContainer(DEPatchContainer *root, DEIdentifier patchID, const boost::bimap<DEIdentifier, DEIdentifier> &refMap)
{
  // Bail if we hit root or invalid patch
  if (patchID == DEIdentifierInvalid) {
    return DEIdentifierInvalid;
  }
  // If current evaluated patch is an artbord then return patch as the container.
  if (refMap.right.count(patchID)) {
    return patchID;
  }

  // Keep looking up the hierarchy. This will stop at root.
  DELayer *parentLayer = [root.layerHierarchy findParentOfLayerWithIdentifier:patchID];
  if (!parentLayer) {
    return DEIdentifierInvalid;
  }

  return _findContainer(root, parentLayer.identifier, refMap);
}

// Using the bidirectional map we need to convert the layer coordinates into the absolute (scroll view) coordinate system.
static CGPoint _transformPointToContainerCoords(const CGPoint &currentPoint,
                                                DEIdentifier parent,
                                                const folly::F14FastMap<DEIdentifier, CGRect> &stateFrames,
                                                const boost::bimap<DEIdentifier, DEIdentifier> &refMap)
{
  auto ref = refMap.right.find(parent);
  if (ref != refMap.right.end()) {
    auto frame = stateFrames.find(ref->second);
    if (frame != stateFrames.end()) {
      return {currentPoint.x + frame->second.origin.x, currentPoint.y + frame->second.origin.y};
    }
  }
  // If we didn't find a parent don't transform the point.
  return currentPoint;
}

- (CGRect)_boundingRectOfPatches:(NSArray<NSNumber *> *)identifiers
{
  // Bail early if there's no selection.
  if (identifiers.count < 1) {
    return CGRectNull;
  }

  NSArray<DEPatchInstance *> *patches = [self.currentContainer findPatchesWithIdentifiers:identifiers];
  NSArray<DECanvasLayerModel *> *layers = [patches map:^id(DEPatchInstance *patch) {
    return [DECanvasLayerModel modelWithLayerPatch:patch bindingsState:self.bindingsState];
  }];

  CGRect unionRect = CGRectNull;
  // Create a bounding rect with all the layers in the array.
  for (DECanvasLayerModel *layerModel in layers) {
    const DEIdentifier containerID = _findContainer(self.currentContainer, layerModel.identifier, _stateIDToPatchID);
    auto ref = _stateIDToPatchID.right.find(containerID);
    // If we cannot find the correct state for that container, then we should not process this layer frame.
    if (ref == _stateIDToPatchID.right.end()) {
      continue;
    }
    if (layerModel.identifier == containerID) {
      // If the selected layer is already a cointainer just pull the container values.
      auto frame = _stateFrames.find(ref->second);
      if (frame == _stateFrames.end()) {
        // There's no frame for this container, continue with the next layer.
        continue;
      }
      unionRect = CGRectUnion(unionRect, frame->second);
    } else {
      // Select the proper renderer for each layer, otherwise we might get the coordinates based in a different system.
      DERendererInspector *renderInfo = [self rendererInfoForStateID:ref->second];
      DREditingLayerInfo *info = [renderInfo layerInfoForEditingForLayerPatch:layerModel.identifier
                                                                    loopIndex:self.loopIndex];

      if (info) {
        const CGRect boundingRect = info.boundingRectInRoot;
        const CGPoint absolutePosition =
          _transformPointToContainerCoords(boundingRect.origin, containerID, _stateFrames, _stateIDToPatchID);
        unionRect = CGRectUnion(unionRect, {.origin = absolutePosition, .size = boundingRect.size});
      }
    }
  }

  return unionRect;
}

- (IBAction)centerSelection:(id)sender
{
  CGRect selectionBoundingRect = [self boundingRectFromSelectedPatches];

  // If we don't have anything selected, beep and bail.
  if (CGRectIsNull(selectionBoundingRect)) {
    NSBeep();
    return;
  }

  [self.view centerRect:selectionBoundingRect animated:NO];
}

- (void)centerArtboardOrStateWithIdentifier:(DEIdentifier)identifier animated:(BOOL)animated
{
  auto frameIt = _stateFrames.find(identifier);
  if (frameIt != _stateFrames.end()) {
    [self.view centerRect:frameIt->second animated:animated];
  }
}

/**
 Undo/Redo of artboard/home state moves.

 We reset the position manager. Therefore when undo or redo happens

 1. -currentContainerDidChange:oldValue: is called
 2. the position manager is empty
 3. -readInitialStatePositionsForPatch: uses the DECanvasState.absolutePosition that were stored in the graph

 Without the reset, the position manager already has a value for the artboard position in
 -readInitialStatePositionsForPatch:, so the new value is not applied.
 */
- (void)undoManagerWillUndo:(DEUndoManager *)undoManager
{
  [_canvasStatePositionManager reset];
}

- (void)undoManagerWillRedo:(DEUndoManager *)undoManager
{
  [_canvasStatePositionManager reset];
}

- (void)undoManagerDidUndo:(DEUndoManager *)undoManager
{
  if (_textEditingController) {
    // Reset the text after undo if editing text
    [_textEditingController
      updateWithEditingLayerInfo:[self _editingInfoForLayerModel:_textEditingController.editingTextModel]];
  }
}

#pragma mark - DESplitViewItemObserver

- (void)splitViewItem:(DESplitViewItem *)item collapsedChanged:(BOOL)collapsed
{
  _enabled = !collapsed;
}

// TODO: Remove in favor of ModelController transactions
- (void)stopUpdatesForSurfaces:(nullable NSSet<NSNumber *> *)surfaceTypes
                 portsToIgnore:(nullable NSSet<NSNumber *> *)portsToIgnore
{
  [self.editorInterface stopUpdatesForSurfaces:surfaceTypes portsToIgnore:portsToIgnore];
}

// TODO: Remove in favor of ModelController transactions
- (void)resumeUpdatesToSurfaces
{
  [self.editorInterface resumeUpdatesToSurfaces];
}

- (DEEditorSurfaceType)surfaceType
{
  return DEEditorSurfaceTypeCanvas;
}

#pragma mark - DEFloatingViewerContainer

- (CGRect)floatingViewerBoundsForFloatingViewerContainerBounds:(CGRect)bounds
{
  // Account for banners being displayed at the top of our UI
  return CGRect {
    .origin = bounds.origin,
    .size =
      CGSize {
        .width = bounds.size.width,
        .height = bounds.size.height - self.bannerViewController.calculatedBannerHeight,
      },
  };
}

#pragma mark - DECanvasDrawingToolSubscriber

- (void)addDrawingToolObserver:(id<DECanvasDrawingToolObserver>)observer
{
  [_drawingToolObservers addObject:observer];
}

- (void)removeDrawingToolObserver:(id<DECanvasDrawingToolObserver>)observer
{
  [_drawingToolObservers removeObject:observer];
}

#pragma mark - DELayerScrubbingDelegateProtocol

- (void)layerEditorSurfaceControllerDidScrub:(DELayerEditorSurfaceController *)controller
{
  self.view.canvasLayerManipulationView.scrubbing = YES;
}

- (void)layerEditorSurfaceControllerDidFinishScrubbing:(DELayerEditorSurfaceController *)controller
{
  self.view.canvasLayerManipulationView.scrubbing = NO;
}

#pragma mark - DEModelObserver
- (void)editor:(DEEditor *)editor
   didUpdateState:(DEEditorState *)editorState
             from:(DEEditorState *)oldEditorState
  compositionDiff:(nullable DECompositionDiff *)compositionDiff
{
  self.composition = self.modelController.composition;

  {
    // Center newly inserted components or artboards.
    DEPatchInstance *_Nullable instanceToCenter = nil;

    // If any components have been inserted, arbitrarily grab the first one to center.
    if (instanceToCenter == nil && compositionDiff.insertedComponents.count > 0) {
      instanceToCenter =
        [compositionDiff.insertedComponents.objectEnumerator de_firstObjectPassingTest:^BOOL(DEComponent *component) {
          return component.isLayer;
        }];
    }

    // If any artboards have been inserted, arbitrarily grab the first one to center.
    if (instanceToCenter == nil) {
      if (DEContainerDiff *rootDiff = [compositionDiff diffForChangedContainer:self.currentContainer.identifier]) {
        instanceToCenter = [rootDiff.patchGraphDiff.insertedPatchInstances.objectEnumerator
          de_firstObjectPassingTest:^BOOL(DEPatchInstance *instance) {
            return instance.isArtboard;
          }];
      }
    }

    // If any instance was found, center it!
    if (instanceToCenter) {
      [self centerArtboard:instanceToCenter.editorData.canvasEditorData.identifier];
    }
  }
}

#pragma mark - Helpers

- (BOOL)layerHasLayoutEnabled:(DECanvasLayerModel *)canvasLayer
{
  BOOL layoutEnabled = NO;
  if (auto property = canvasLayer.layoutEnabledProperty) {
    layoutEnabled = [self valueForCanvasProperty:property].boolValue;
  }
  return layoutEnabled;
}

- (BOOL)layerHasCapHeightBaselineEnabled:(DECanvasLayerModel *)canvasLayer
{
  BOOL capHeightBaselineEnabled = NO;
  if ([self layerHasLayoutEnabled:canvasLayer]) {
    if (auto property = canvasLayer.layoutWithCapHeightBaselineProperty) {
      capHeightBaselineEnabled = [self valueForCanvasProperty:property].boolValue;
    }
  }
  return capHeightBaselineEnabled;
}

#pragma mark - DEPatchBackStackObserver

- (void)patchBackStackUpdated:(DEPatchBackStack *)stack
{
  self.view.canvasStateRenderersView.topObservedInstancePath = self.patchBackStack.topObservedInstancePath;
}

@end
