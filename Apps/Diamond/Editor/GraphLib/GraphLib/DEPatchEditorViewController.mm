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

#import "DEPatchEditorViewController.h"

#import <algorithm>
#import <stack>

#import <Carbon/Carbon.h>
#import <Common/DPlatformDefines.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DEView/DESafeAreaContainerView.h>
#import <DYDesktop/DYContainerView+Subclass.h>
#import <DYLayout/DYContainer.h>
#import <DYLayout/DYLayout.h>
#import <DesktopUIUtils/NSImage+Color.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <DesktopUIUtils/NSWindow+DEAdditions.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEAnalyticsSources.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DECanvasController.h>
#import <EditorLib/DECanvasDrawingToolbarItem.h>
#import <EditorLib/DECommentPatchViewLayout.h>
#import <EditorLib/DEComponentAlertDialogs.h>
#import <EditorLib/DEConnectionAnalytics.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorBannerContainerViewController.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEEditorFocus+Selection.h>
#import <EditorLib/DEEditorShortcutRouter.h>
#import <EditorLib/DEExternalMediaCoordinator.h>
#import <EditorLib/DEInsertionModel+Comments.h>
#import <EditorLib/DEInsertionModel+ConnectionMutations.h>
#import <EditorLib/DEInsertionModel+LayerGroupingMutations.h>
#import <EditorLib/DEInsertionModel+LayerToggleMutations.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInsertionModel+PortMoving.h>
#import <EditorLib/DEInsertionModel+Resources.h>
#import <EditorLib/DEInsertionModel+WirelessMutations.h>
#import <EditorLib/DEInspectorLayerIDUtils.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DELayerToPatchesStateManager.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPastePatchInfo.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPatchExporter.h>
#import <EditorLib/DEPatchInstance+Layout.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchLoader.h>
#import <EditorLib/DEPatchModel+MutationsWithLibrary.h>
#import <EditorLib/DEPatchPickerUtils.h>
#import <EditorLib/DEPatchViewLayout.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DESharedPatchLibrary.h>
#import <EditorLib/DEStyle.h>
#import <EditorLib/DEValue+NSPasteboardWriting.h>
#import <EditorLib/NSImage+LayerIcons.h>
#import <EditorLib/NSViewController+DEAnalytics.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEModel.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DEConnectionDraggingTarget.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEUndoManager.h>
#import <EditorUtils/NSBundle+ImageLoading.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Log/DLog.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComposition.h>
#import <Model/DEComposition+GlobalVariables.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceSource.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValueFormatter.h>
#import <Model/DEWirelessBroadcastState.h>
#import <OrigamiStyles/DEColor.h>
#import <DiamondPreferences/DEPreferences.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Utils/CGGeometry+DAdditions.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DEScriptTemplate.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSError+DEAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <Utils/NSImage+DEAdditions.h>
#import <ViewUtils/DEGraphicsUtils.h>
#import <ViewUtils/DEPopover.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DECommentPatchView.h"
#import "DEPatchConnectionContextMenu.h"
#import "DEPatchEditorConnectionInterface.h"
#import "DEPatchEditorInsertionInterface.h"
#import "DEPatchEditorView.h"
#import "DEPatchEditorView+AutoLayout.h"
#import "DEPatchEditorViewInterface.h"
#import "DEPatchGraphNavigationBarView.h"
#import "DEPatchInsertionController.h"
#import "DEPatchInsertionControllerProvidesView.h"
#import "DESinglePatchInsertionController.h"

static NSString *const kDEInsertPatchTouchBarIdentifier = @"com.facebook.origami.insertpatch";
static const CGFloat kDEPatchEditorViewPatchFromFrameBottomOffset = 25;

@interface DEPatchEditorViewController () <DEEditorHotkeyHandler,
                                           DEPatchEditorViewInterface,
                                           NSTouchBarDelegate,
                                           DEEditorConnectionSource,
                                           DEEditorConnectionTarget,
                                           DEPatchEditorConnectionInterface,
                                           DEPatchEditorInsertionInterface>

@property (nonatomic, strong) DEView *view;

@end

@implementation DEPatchEditorViewController {
  DYContainer *_root;
  DEPatchGraphNavigationBarView *_navigationBarView;
  DYNode *_navigationBarNode;
  // Because the patch editor can create connections when there is an existing one
  // we want to keep track of the existing connection, so that we can no-op if a
  // new connection is dragged to the same port
  DEConnectionModel *_existingConnection;
  DEIdentifier _draggedPortIdentifier;
  DEIdentifier _draggedPatchIdentifier;
  BOOL _shouldHideAdditionalElements;
  BOOL _draggingFromInputPort;
  // The logic in the patch editor is a little more complex so use this as a helper in case we cancel connection dragging
  // after removing an old connection
  DEConnectionDraggingTarget *_existingConnectionDragTarget;
  BOOL _preventInsertionBetweenExistingConnections;
  BOOL _showPatchEditorAfterNextInsertion;

  // Insertion state
  DEEditorFocus *_insertionFocus;
  id<DEPatchInsertionController> _currentInsertionController;
  // Will be nil if _currentInsertionController doesn't conform to this protocol
  id<DEPatchInsertionControllerProvidesView> _currentInsertionControllerForUI;
  // If replacing a patch, we track the current patch and "mutate" over it to appear as if it's changing
  DEIdentifier _replacingPatchIdentifier;

  // This serves as a reference in the event that we dismiss the connection context menu without selecting
  // an action
  DEConnectionDraggingTarget *_currentDragTarget;

  // Retain values of variable count ports when dragging, so they can repopulate with cached values on the next drag.
  std::map<DEIdentifier, std::stack<DEValue *>> _draggedPortValues;

  BOOL _collapsed;
  BOOL _createdLogicPatch;
  BOOL _invertedZoomDirection;

  NSMenuItem *_patchInsertionMenuItem;

  // Analytics helpers
  BOOL _hasCurrentPickerSession;
  BOOL _shouldLogPatchPickerCancellationEvent;
}

@dynamic view;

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
  self = [super initWithEditorInterface:editorInterface
                                 editor:editor
                               document:document
                           patchLibrary:patchLibrary
                           styleLibrary:styleLibrary
                        resourceManager:resourceManager
                         valueFormatter:valueFormatter
                         patchBackStack:patchBackStack
                         shortcutRouter:shortcutRouter
                      portValuesManager:portValuesManager
                        modelController:modelController
                     layerSearchManager:layerSearchManager
          bannerContainerViewController:bannerContainerViewController];

  if (!self) {
    return nil;
  }

  // Defaults to no logic patch created.
  _createdLogicPatch = NO;

  return self;
}

+ (NSString *)splitViewItemIdentifier
{
  return @"patchEditor";
}

- (void)loadView
{
  self.view = [DEView new];
}

- (void)viewDidLoad
{
  [super viewDidLoad];

  // Set up our layout
  auto *const containerView = [DYView new];
  _root = [DYContainer newWithView:containerView];
  _root.direction = DYContainerDirectionVertical;
  [self.view addSubview:containerView];

  // Patch View
  _patchEditorView = [[DEPatchEditorView alloc] initWithViewInterface:self
                                                      editorInterface:self.editorInterface
                                                  connectionInterface:self
                                                      resourceManager:self.resourceManager
                                                       valueFormatter:self.valueFormatter
                                                         patchLibrary:self.patchLibrary
                                                    portValuesManager:self.portValuesManager];
  _patchEditorView.invertedZoomDirection = _invertedZoomDirection;

  // Navigation bar (shown before the patch view)
  _navigationBarView = [DEPatchGraphNavigationBarView new];
  _navigationBarView.delegate = _patchEditorView;
  id<DYViewProtocol> navBarRootView;
  // On Tahoe+ we need to use the safe area container as the inspector + layer list float
  if (@available(macOS 26.0, *)) {
    DESafeAreaContainerView *const safeAreaContainer = [DESafeAreaContainerView new];
    navBarRootView = (id<DYViewProtocol>)safeAreaContainer;
    [safeAreaContainer addSubview:_navigationBarView];
  } else {
    navBarRootView = (id<DYViewProtocol>)_navigationBarView;
  }
  _navigationBarNode = [DYNode newWithView:navBarRootView];
  _navigationBarNode.size = [DYSize W:DYDimension.Grow H:[DYDimension Fixed:30]];
  [_root addChild:_navigationBarNode];

  DYNode *const patchEditorNode = [DYNode newWithView:(id<DYViewProtocol>)_patchEditorView];
  patchEditorNode.size = [DYSize W:DYDimension.Grow H:DYDimension.Grow];
  [_root addChild:patchEditorNode];

  // Register ourselves as a handler for hotkeys
  [self.shortcutRouter addHandlerForHotkeys:self];

  // Register ourselves as handling connection dragging/dropping
  [self.editorInterface.connectionManager registerConnectionSource:self];
  [self.editorInterface.connectionManager registerConnectionTarget:self];
}

- (void)viewDidLayout
{
  [super viewDidLayout];
  _root.size = [DYSize fromCGSize:self.view.bounds.size];
  _navigationBarNode.margins = [DYEdgeInsets Top:self.view.safeAreaInsets.top];
}

- (id<DEPatchLayoutCoordinator>)patchLayoutCoordinator
{
  return DESafeCastToProtocol(_patchEditorView, DEPatchLayoutCoordinator);
}

#pragma mark - Document Lifecycle

- (void)documentIsReadyForInteraction
{
  [_patchEditorView readyForInteraction];
}

#pragma mark - Menu Items

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item
{
  SEL action = item.action;

  const BOOL patchesSelected = self.currentSelectionType == DEPatchSelectionNormalPatches;
  DEEditorFocus *const focus = self.focus;

  // Patch Info
  if (action == @selector(showPatchInfo:)) {
    return patchesSelected && focus.selectedPatch != DEIdentifierInvalid;
  }
  // Grouping
  else if (action == @selector(createLayerGroupFitContainer:)) {
    DEPatchContainer *container = self.currentContainer;
    return container && [focus selectionCanGroupLayersInCurrentContainer:container];
  }
  // Port publishing
  else if (action == @selector(publishPortSelection:)) {
    return [self canPublishPortSelection];
  }
  // Replacement
  else if (action == @selector(replaceWithPatch:)) {
    if (focus.selectedPatches.count != 1) {
      return NO;
    }
    DEPatchInstance *patchInstance =
      [self.currentContainer findPatchWithIdentifier:focus.selectedPatches.firstObject.deIdentifierValue];
    return (!patchInstance.isLayerBindingOrCombiner && !patchInstance.isLayerOutput);
  }
  // Alignment
  else if (action == @selector(alignPatchesLeft:) || action == @selector(alignPatchesRight:) ||
           action == @selector(alignPatchesTop:) || action == @selector(alignPatchesBottom:)) {
    return focus.selectedPatches.count > 1;
  }

  return YES;
}

- (NSMenuItem *)patchInsertionMenuItem
{
  if (!_patchInsertionMenuItem) {
    _patchInsertionMenuItem = [NSMenuItem new];
    _patchInsertionMenuItem.title = NSLocalizedString(@"Patch\u2026", nil);
    _patchInsertionMenuItem.keyEquivalent = @"\r";
    _patchInsertionMenuItem.keyEquivalentModifierMask = NSEventModifierFlagOption;
    _patchInsertionMenuItem.image = [[NSImage imageNamed:@"glyph-patch-patches"] withTemplate:YES];
    _patchInsertionMenuItem.action = @selector(insertNewPatch:);
    _patchInsertionMenuItem.tag = DEAnalyticsSourceToolbarItem;
  }
  return _patchInsertionMenuItem;
}

#pragma mark - General UI

/**
 UI elements can decide to hide during certain overlays/metadata (including patch insertion).
 Use this method to easily implement this
 */
- (void)_invalidateUIForShowingMetadata:(BOOL)showingMetadata
{
  _shouldHideAdditionalElements = showingMetadata;
}

#pragma mark - NSTouchBar Support

- (NSTouchBar *)makeTouchBar
{
  NSTouchBar *bar = [NSTouchBar new];
  bar.delegate = self;
  bar.defaultItemIdentifiers = @[ kDEInsertPatchTouchBarIdentifier, NSTouchBarItemIdentifierOtherItemsProxy ];
  return bar;
}

- (NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier
{
  if ([identifier isEqualToString:kDEInsertPatchTouchBarIdentifier]) {
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = [NSButton buttonWithTitle:@"Insert Patch" target:self action:@selector(insertNewPatch:)];
    return item;
  }
  return nil;
}

#pragma mark - Focus

- (void)focusDidChange:(DEEditorFocus *)focus from:(DEEditorFocus *)oldValue
{
  _patchEditorView.focus = focus;
  if (focus.responder == DEEditorResponderPatchEditor) {
    // Make our view the first responder
    [_patchEditorView.window makeFirstResponder:_patchEditorView];

    switch (focus.target) {
      case DEEditorFocusTargetNone:
        [_patchEditorView resetFirstResponderToSelf];
        break;

      case DEEditorFocusTargetPatch:
        [_patchEditorView resetFirstResponderToSelf];
        break;

      case DEEditorFocusTargetInputPortDot:
      case DEEditorFocusTargetOutputPortDot: // fall-through
        [_patchEditorView resetFirstResponderToSelf];

        // Make sure the port is visible, unless we are dragging, since we don't want to scroll away
        // and confuse the user.
        if (self.editorInterface.connectionManager.isDraggingConnection) {
          [_patchEditorView ensurePortIsVisible:focus.selectedPort];
        }
        break;

      case DEEditorFocusTargetInputPortValue:
        [self editorViewDidBeginEditingPorts];
        [_patchEditorView ensurePortIsVisible:focus.selectedPort];
        break;

      case DEEditorFocusTargetPatchTitle:
      case DEEditorFocusTargetSearchBar:
      case DEEditorFocusTargetCanvasState:
      case DEEditorFocusTargetCanvasStateTitle:
      case DEEditorFocusTargetText:
      case DEEditorFocusTargetLayerSearchResult:
        break;
      default:
        DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEEditorFocusTarget, focus.target);
    }
  }
}

- (void)_focusGraphPort:(DEIdentifier)port isInput:(BOOL)isInput
{
  [self.currentContainer findPortIdentifier:port
                                  withBlock:^(DEPortModel *_, DEPatchInstance *parent, BOOL __, NSUInteger ___) {
                                    self.editor.focus = [DEEditorFocus graphPort:port
                                                                         onPatch:parent.identifier
                                                                         isInput:isInput];
                                  }];
}

#pragma mark - Graph Mutations

- (void)currentContainerDidChange:(DEPatchContainer *)currentContainer from:(DEPatchContainer *)oldValue
{
  _patchEditorView.currentContainer = currentContainer;
  // If we need to show the editor after insertion we first need to do a layout pass
  // to ensure our patch view is ready to anchor the popover
  if (_showPatchEditorAfterNextInsertion) {
    _showPatchEditorAfterNextInsertion = NO;
    [_patchEditorView layoutSubtreeIfNeeded];
    [self performSelectorOnMainThread:@selector(showPatchEditor:) withObject:nil waitUntilDone:NO];
  }
}

- (void)wirelessBroadcastStateDidChange:(DEWirelessBroadcastState *)wirelessBroadcastState
                                   from:(DEWirelessBroadcastState *)oldValue
{
  _patchEditorView.wirelessBroadcastState = wirelessBroadcastState;
}

- (void)layerToPatchesStateDidChange:(DELayerToPatchesState *)layerToPatchesState from:(DELayerToPatchesState *)oldValue
{
  _patchEditorView.layerToPatchesState = [layerToPatchesState copy];
}

- (void)systemLookupDidChange:(DESystemLookup *)systemLookup from:(DESystemLookup *)oldValue
{
  _patchEditorView.systemLookup = systemLookup;
}

- (void)prototypeNameLookupDidChange:(DEPatchPrototypeNameLookup *)prototypeNameLookup
                                from:(DEPatchPrototypeNameLookup *)oldValue
{
  _patchEditorView.prototypeNameLookup = prototypeNameLookup;
}

- (void)interfaceHiddenDidChange:(BOOL)interfaceHidden from:(BOOL)oldValue
{
  _navigationBarNode.enable = !interfaceHidden;
}

- (void)evaluationTimesDidChange:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
                            from:(DIdentifierDictionary<NSNumber *> *)oldValue
{
  _patchEditorView.evaluationTimes = evaluationTimes;
}

- (void)updatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
  [_patchEditorView updatePatchLoopCounts:patchLoopCounts];
}

- (void)updateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
  _patchEditorView.loopedPorts = loopedPorts;
}

- (void)updateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
  _patchEditorView.backwardsEdges = backwardsEdges;
}

- (void)updateErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
  _patchEditorView.errorPatches = errorPatches;
}

- (void)updateContainerLoopIndex:(NSUInteger)loopIndex loopCount:(NSUInteger)loopCount
{
  [_patchEditorView setContainerLoopIndex:loopIndex loopCount:loopCount];
}

#pragma mark - Undo/Redo

- (void)undoManagerWillUndo:(nonnull DEUndoManager *)undoManager
{
  [self _cancelInsertionForOutsideEvent];
}

- (void)undoManagerWillRedo:(nonnull DEUndoManager *)undoManager
{
  [self _cancelInsertionForOutsideEvent];
}

#pragma mark - Port Values

- (void)observedLoopValuesDidChange:(LoopValues *)observedLoopValues from:(LoopValues *)oldValue
{
  _patchEditorView.fullLoopValues = observedLoopValues;
}

- (void)deleteSelection
{
  if (self.focus.target == DEEditorFocusTargetOutputPortDot || self.focus.target == DEEditorFocusTargetInputPortDot) {
    [self resetFocusedPort];

    // Don't let super handle deletion here
    return;
  }

  // Close popovers for deleted ports
  NSMutableArray *portsGoingAway = [NSMutableArray array];
  for (DEPatchInstance *patch in self.currentContainer.patchGraph.patches) {
    if ([self.focus containsPatch:patch.identifier]) {
      for (DEPortModel *port in patch.inputs) {
        [portsGoingAway addObject:@(port.identifier)];
      }
      for (DEPortModel *port in patch.outputs) {
        [portsGoingAway addObject:@(port.identifier)];
      }
    }
  }
  [_patchEditorView closeDetachedPopoversForPorts:portsGoingAway];

  // Make sure we call super to get the default deletion behavior
  [super deleteSelection];
}

#pragma mark - Patch Coordinate Conversion

- (CGPoint)convertToContentPoint:(CGPoint)p
{
  return [_patchEditorView convertToContentPoint:p];
}

- (CGPoint)convertFromContentPoint:(CGPoint)p
{
  return [_patchEditorView convertFromContentPoint:p];
}

#pragma mark - Insertion Position Helpers

- (CGPoint)centerInsertionPoint
{
  return [_patchEditorView centerInsertionPoint];
}

- (CGPoint)suggestPatchPosition:(CGPoint)point
{
  return [_patchEditorView suggestPatchPosition:point];
}

- (CGPoint)insertionPointForInputPort:(DEIdentifier)outputPort
{
  return [_patchEditorView insertionPointForInputPort:self.focus.selectedPort];
}

- (CGPoint)insertionPointForOutputPort:(DEIdentifier)outputPort
{
  return [_patchEditorView insertionPointForOutputPort:self.focus.selectedPort];
}

// Prefers to insert relative to the port target, if the focus is on one. Otherwise uses center.
- (CGPoint)insertionPointUsingGraphPortTarget:(DEEditorFocusTarget)target
{
  if (self.focus.responder == DEEditorResponderPatchEditor && self.focus.target == target) {
    if (target == DEEditorFocusTargetInputPortDot) {
      return [self insertionPointForInputPort:self.focus.selectedPort];
    } else if (target == DEEditorFocusTargetOutputPortDot) {
      return [self insertionPointForOutputPort:self.focus.selectedPort];
    }
  }
  return [self centerInsertionPoint];
}

#pragma mark - Patch Grouping

- (void)createLayerGroupFitContainer:(id)sender
{
  // Do nothing
}

#pragma mark - Patch Alignment

- (IBAction)alignPatchesLeft:(id)sender
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentLeft];
}

- (IBAction)alignPatchesRight:(id)sender
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentRight];
}

- (IBAction)alignPatchesTop:(id)sender
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentTop];
}

- (IBAction)alignPatchesBottom:(id)sender
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentBottom];
}

- (void)_alignPatches:(NSArray *)patchIdentifiers withAlignment:(DEGraphComponentLayoutAlignment)alignment
{
  NSArray<DEPatchInstance *> *patchUpdates = [_patchEditorView updatedPatches:patchIdentifiers withAlignment:alignment];

  __block DEInsertionModel *insertionModel = self.editorInterface.currentContainerInsertionModel;
  if (patchUpdates.count) {
    [patchUpdates enumerateObjectsUsingBlock:^(DEPatchInstance *patch, NSUInteger idx, BOOL *stop) {
      insertionModel = [insertionModel modelByUpdatingSubpatch:patch];
    }];
    [self.editor insertInsertionModel:insertionModel];
  }
}

#pragma mark - Patch Insertion

- (void)updateCompositionToEnableDeviceRotation
{
  DEPatchInstance *deviceOrientationPatch = [self.currentContainer.patchGraph.patches
    de_firstObjectPassingTest:^BOOL(DEPatchInstance *patch, NSUInteger idx, BOOL *stop) {
      return [patch.prototype isEqualToString:DEPatchPrototypeDeviceOrientation];
    }];

  // If we didn't find a device orientation patch, then we need to insert one.
  if (!deviceOrientationPatch) {
    DELibraryInstance deviceOrientation =
      [self.patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeDeviceOrientation];
    DEReportMustFixIfNil(deviceOrientation.instance, @"Couldn't find the device orientation patch prototype.");

    deviceOrientationPatch = deviceOrientation.instance;

    DEInsertionModel *insertionModel = self.editor.rootInsertionModel;
    insertionModel = [insertionModel insertInstanceFromLibrary:deviceOrientation
                                                    mainLookup:self.modelController.mainLookup];

    [self.editor insertInsertionModel:insertionModel];
  }

  [self bounceAndCenterPatchWithId:deviceOrientationPatch.identifier];
}

#pragma mark - Adding Interactions + Output Bindings

- (BOOL)canAddInteractionsToCurrentContainer
{
  return [self canAddBindingsInCurrentContainer];
}

- (void)addLayerInteraction:(DEIdentifier)patchId
             patchPrototype:(NSString *)patchPrototype
                  component:(NSInteger)componentIndex
{
  if ([self canAddInteractionsToCurrentContainer]) {
    // Determine insertion point.
    CGPoint insertionPoint = [self insertionPointUsingGraphPortTarget:DEEditorFocusTargetInputPortDot];

    DEPatchInstance *layerPatchInstance = [self.currentContainer findPatchWithIdentifier:patchId];
    if (layerPatchInstance && [layerPatchInstance isLayerOrRelatedPatch]) {
      DEInsertionModel *insert;

      // TODO: this only applies to Interaction / similar patches
      DEIdentifier outputConnectionPatchId = DEIdentifierInvalid;
      DEIdentifier outputConnectionPortId = DEIdentifierInvalid;
      if (self.focus.target == DEEditorFocusTargetInputPortDot) {
        // Set input connection port and patch so that we automatically connect the focused output to the input on the
        // new patch.
        outputConnectionPortId = self.focus.selectedPort;
        outputConnectionPatchId = self.focus.selectedPatch;
      }

      DEInsertionModel *currentState = self.editorInterface.currentContainerInsertionModel;
      DECanvasStateModel *stateModel = [self.modelController.composition findCanvasState:self.editor.selectedRenderer];
      DEReportMustFixIfNil(
        stateModel,
        @"Expected the canvas state with identifier %llu to exist in the current context, but it doesn't!",
        self.editor.selectedRenderer);

      // Special case each patch
      if ([patchPrototype isEqualToString:DEPatchPrototypeInteraction]) {
        insert = [currentState addTapForLayer:layerPatchInstance
                                 patchLibrary:self.patchLibrary
                             atInsertionPoint:insertionPoint
                      outputConnectionPatchId:outputConnectionPatchId
                       outputConnectionPortId:outputConnectionPortId
                                   mainLookup:self.modelController.mainLookup];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypeNewScroll]) {
        NSDictionary *layerPortValues = self.portValuesManager.portValues;
        insert = [currentState addScrollPatchForLayer:layerPatchInstance
                                         patchLibrary:self.patchLibrary
                                      layerPortValues:layerPortValues
                                        bindingsState:self.bindingsState
                                     atInsertionPoint:insertionPoint
                                       componentIndex:componentIndex
                                          canvasState:stateModel
                                    connectionManager:self.editorInterface.connectionManager
                                           mainLookup:self.modelController.mainLookup];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypePopSwitch]) {
        NSDictionary *layerPortValues = self.portValuesManager.portValues;
        insert = [currentState addPopSwitchPatchForLayer:layerPatchInstance
                                            patchLibrary:self.patchLibrary
                                         layerPortValues:layerPortValues
                                           bindingsState:self.bindingsState
                                        atInsertionPoint:insertionPoint
                                          componentIndex:componentIndex
                                             canvasState:stateModel
                                       connectionManager:self.editorInterface.connectionManager
                                              mainLookup:self.modelController.mainLookup];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypeLongPress]) {
        insert = [currentState addLongPressForLayer:layerPatchInstance
                                       patchLibrary:self.patchLibrary
                                   atInsertionPoint:insertionPoint
                            outputConnectionPatchId:outputConnectionPatchId
                             outputConnectionPortId:outputConnectionPortId
                                         mainLookup:self.modelController.mainLookup];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypeDoubleTap]) {
        insert = [currentState addDoubleTapForLayer:layerPatchInstance
                                       patchLibrary:self.patchLibrary
                                   atInsertionPoint:insertionPoint
                            outputConnectionPatchId:outputConnectionPatchId
                             outputConnectionPortId:outputConnectionPortId
                                         mainLookup:self.modelController.mainLookup];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypeHover]) {
        insert = [currentState addHoverForLayer:layerPatchInstance
                                   patchLibrary:self.patchLibrary
                               atInsertionPoint:insertionPoint
                        outputConnectionPatchId:outputConnectionPatchId
                         outputConnectionPortId:outputConnectionPortId];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypeDrag]) {
        insert = [currentState addDragForLayer:layerPatchInstance
                                  patchLibrary:self.patchLibrary
                                 bindingsState:self.bindingsState
                              atInsertionPoint:insertionPoint
                                   canvasState:stateModel
                             connectionManager:self.editorInterface.connectionManager
                                    mainLookup:self.modelController.mainLookup];
      } else if ([patchPrototype isEqualToString:DEPatchPrototypeLayerInfo]) {
        insert = [currentState addLayerInfoForLayer:layerPatchInstance
                                       patchLibrary:self.patchLibrary
                                   atInsertionPoint:insertionPoint
                                         mainLookup:self.modelController.mainLookup];
      }

      if (insert) {
        insert = [insert focusInsertedLayersSinceInsertionModel:currentState];
        [self.editor insertInsertionModel:insert];
      }
    }
  }
}

- (void)addLayerBindingForPort:(DEPortModel *)layerPort onLayerPatch:(DEPatchInstance *)layerPatch
{
  [self addLayerBindingForPort:layerPort component:NSNotFound onLayerPatch:layerPatch];
}

- (void)addLayerBindingForPort:(DEPortModel *)layerPort
                     component:(NSUInteger)component
                  onLayerPatch:(DEPatchInstance *)layerPatch
{
  if (![self canAddBindingsInCurrentContainer]) {
    return;
  }
  DECanvasStateModel *stateModel = [self.modelController.composition findCanvasState:self.editor.selectedRenderer];
  DEReportMustFixIfNil(
    stateModel,
    @"Expected the canvas state with identifier %llu to exist in the current context, but it doesn't!",
    self.editor.selectedRenderer);
  DEInsertionModel *insert = self.editorInterface.currentContainerInsertionModel;
  DEPortBindingsState *bindingsState = self.bindingsState;
  if (!insert || !bindingsState || !stateModel) {
    return;
  }
  DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:layerPort
                                                                                   patch:layerPatch
                                                                               component:component
                                                                       portBindingsState:bindingsState
                                                                   currentInsertionModel:insert
                                                                             canvasState:stateModel];

  if (intent.bindingAlreadyExists) {
    const DEIdentifier bindingPatchIdentifier = intent.bindingPatchIdentifier;
    insert = self.editorInterface.currentContainerInsertionModel;
    __block DEEditorFocus *focus = [DEEditorFocus graphPatch:bindingPatchIdentifier];
    // if this value has a source in the patch graph, bounce that source patch as well
    DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:bindingPatchIdentifier];
    DEIdentifier sourcePortID =
      [self.portValuesManager readValueForPort:patchInstance.inputs[0] ofPatch:patchInstance].sourcePortID;
    if (DEPatchInstance *sourcePatch = [self.currentContainer findPatchForPortIdentifier:sourcePortID]) {
      [_patchEditorView bouncePatchWithIdentifier:sourcePatch.identifier];
      [self bounceAndCenterPatchWithId:bindingPatchIdentifier];
      // if the source patch is an input, then we want to focus on the input value, otherwise focus on the source patch as well
      [self.currentContainer
        findPortIdentifier:sourcePortID
                 withBlock:^(
                   DEPortModel *_Nonnull port, DEPatchInstance *_Nonnull owner, BOOL isInput, NSUInteger idx) {
                   if ([owner.inputs containsObject:port]) {
                     focus = [DEEditorFocus graphPortValue:sourcePortID onPatch:owner.identifier];
                   } else {
                     focus = [focus focusByAddingPatches:@[ @(sourcePatch.identifier) ]];
                   }
                 }];
    } else {
      [self bounceAndCenterPatchWithId:bindingPatchIdentifier];
    }
    insert = [insert insertionModelWithFocus:focus];
  } else {
    BOOL wholePortBinding = component == NSNotFound;
    [DEConnectionAnalytics trackCreationOfBindingOnPort:layerPort
                                           selectedPort:self.focus.selectedPort
                                              wholePort:wholePortBinding
                                                 source:DEPortBindingCreationSourceClickedPortName];

    // Commit the intent
    insert = [self.editorInterface.connectionManager createBindingWithIntent:intent
                                                                    position:self.bindingInsertionPoint
                                                                patchLibrary:self.patchLibrary];
  }

  // Insert our insertion model
  [self.editor insertInsertionModel:insert];
}

- (void)addLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
{
  [self addLayerBindingForPorts:layerPorts component:NSNotFound];
}

- (void)addLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
                      component:(NSUInteger)component
{
  if (![self canAddBindingsInCurrentContainer]) {
    return;
  }

  // We need to sort layerPorts by the order of the layers in the layer hierarchy.
  NSArray<NSNumber *> *const layerOrder = [self.currentContainer.layerHierarchy
    layerIDsInOrder:[layerPorts map:^id _Nullable(DPair<DEPortModel *, DEPatchInstance *> *_Nonnull pair) {
      return @(pair.second.identifier);
    }]];
  layerPorts = [layerPorts
    sortedArrayUsingComparator:^NSComparisonResult(DPair<DEPortModel *, DEPatchInstance *> *_Nonnull pair1,
                                                   DPair<DEPortModel *, DEPatchInstance *> *_Nonnull pair2) {
      const auto idx1 = [layerOrder indexOfObject:@(pair1.second.identifier)];
      const auto idx2 = [layerOrder indexOfObject:@(pair2.second.identifier)];
      return idx1 < idx2 ? NSOrderedAscending : NSOrderedDescending;
    }];

  DEInsertionModel *current = self.editorInterface.currentContainerInsertionModel;
  DECanvasStateModel *stateModel = [self.modelController.composition findCanvasState:self.editor.selectedRenderer];
  DEReportMustFixIfNil(
    stateModel,
    @"Expected the canvas state with identifier %llu to exist in the current context, but it doesn't!",
    self.editor.selectedRenderer);

  DEPortBindingsState *bindingsState = self.bindingsState;
  if (!current || !bindingsState || !stateModel) {
    return;
  }
  CGFloat yOffset = 0;
  for (DPair<DEPortModel *, DEPatchInstance *> *const pair in layerPorts) {
    DEPortModel *const port = pair.first;
    DEPatchInstance *const patch = pair.second;

    DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:port
                                                                                     patch:patch
                                                                                 component:component
                                                                         portBindingsState:bindingsState
                                                                     currentInsertionModel:current
                                                                               canvasState:stateModel];
    if (intent.bindingAlreadyExists) {
      [self bounceAndCenterPatchWithId:intent.bindingPatchIdentifier];
    } else {
      BOOL wholePortBinding = component == NSNotFound;
      [DEConnectionAnalytics trackCreationOfBindingOnPort:port
                                             selectedPort:self.focus.selectedPort
                                                wholePort:wholePortBinding
                                                   source:DEPortBindingCreationSourceClickedPortName];

      // Commit the intent
      CGPoint position = self.bindingInsertionPoint + CGPointMake(0, yOffset);
      current = [self.editorInterface.connectionManager createBindingWithIntent:intent
                                                                       position:position
                                                                   patchLibrary:self.patchLibrary];
      yOffset += 4.0;
    }
  }
  [self.editor insertInsertionModel:current];
}

- (void)removeLayerBindingForPort:(DEPortModel *)layerPort onLayerPatch:(DEPatchInstance *)layerPatch
{
  [self removeLayerBindingForPort:layerPort component:NSNotFound onLayerPatch:layerPatch];
}

- (void)removeLayerBindingForPort:(DEPortModel *)layerPort
                        component:(NSUInteger)component
                     onLayerPatch:(DEPatchInstance *)layerPatch
{
  [self removeLayerBindingForPorts:@[ [DPair newWithFirst:layerPort second:layerPatch] ] component:component];
}

- (void)removeLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
{
  [self removeLayerBindingForPorts:layerPorts component:NSNotFound];
}

- (void)removeLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
                         component:(NSUInteger)component
{
  if (![self canAddBindingsInCurrentContainer]) {
    return;
  }

  NSMutableArray<NSNumber *> *identifiersToDelete = [NSMutableArray array];
  NSMutableArray<NSNumber *> *layerPatchIdentifiersToFocus = [NSMutableArray array];

  DEPortBindingsState *bindingsState = self.bindingsState;
  if (!bindingsState) {
    return;
  }

  // NOTE: Order does not matter when removing these, so we do not sort by layer order
  // like we do when adding these.
  for (DPair<DEPortModel *, DEPatchInstance *> *const pair in layerPorts) {
    DEPortModel *const port = pair.first;
    DEPatchInstance *const patch = pair.second;

    [layerPatchIdentifiersToFocus addObject:@(patch.identifier)];
    DECanvasStateModel *stateModel = [self.modelController.composition findCanvasState:self.editor.selectedRenderer];
    DEReportMustFixIfNil(
      stateModel,
      @"Expected the canvas state with identifier %llu to exist in the current context, but it doesn't!",
      self.editor.selectedRenderer);
    DEInsertionModel *insert = self.editorInterface.currentContainerInsertionModel;
    if (!stateModel || !insert) {
      return;
    }
    DEEditorCreateBindingIntent *intent = [DEEditorCreateBindingIntent intentWithLayerPort:port
                                                                                     patch:patch
                                                                                 component:component
                                                                         portBindingsState:bindingsState
                                                                     currentInsertionModel:insert
                                                                               canvasState:stateModel];

    if (intent.bindingAlreadyExists) {
      const DEIdentifier bindingPatchIdentifier = intent.bindingPatchIdentifier;
      [identifiersToDelete addObject:@(bindingPatchIdentifier)];
    }
  }

  if (identifiersToDelete.count > 0) {
    NSSet<NSNumber *> *deletedPatchIDsSet = nil;
    DEPatchContainer *newCurrent = [self.currentContainer modelByDeletingPatchesWithIdentifiers:identifiersToDelete
                                                                          outDeletedIdentifiers:&deletedPatchIDsSet];
    DEInsertionModel *insertionModel =
      [[self.editorInterface.currentContainerInsertionModel insertionModelWithPatch:newCurrent]
        insertionModelWithFocus:[DEEditorFocus layerPatches:layerPatchIdentifiersToFocus]];
    [self.editor insertInsertionModel:insertionModel];
  }
}

- (void)addOutputBindingForPort:(DEPortModel *)layerPort onLayerPatch:(DEPatchInstance *)layerPatch
{
  // We only allow doing this at the root or within a layer currentContainer.
  if (![self canAddBindingsInCurrentContainer]) {
    return;
  }

  // Determine insertion point.
  CGPoint insertionPoint = [self insertionPointUsingGraphPortTarget:DEEditorFocusTargetInputPortDot];

  DEInsertionModel *currentState = self.editorInterface.currentContainerInsertionModel;
  DEInsertionModel *insert = [currentState addOutputBindingForLayerPort:layerPort
                                                           onLayerPatch:layerPatch
                                                       atInsertionPoint:insertionPoint
                                                              withFocus:self.focus];
  [self.editor insertInsertionModel:insert];
}

#pragma mark - Connections

- (BOOL)canAddBindingsInCurrentContainer
{
  DEPatchContainer *container = self.currentContainer;
  return container &&
    ([self.modelController.composition isRoot:container.identifier] || container.type == DEPatchTypeLayer);
}

- (CGPoint)bindingInsertionPoint
{
  return [self insertionPointUsingGraphPortTarget:DEEditorFocusTargetOutputPortDot];
}

- (void)addDraggedConnectionToLayerPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
                               component:(NSUInteger)component
                                   state:(DEIdentifier)stateId
{
  if (![self canAddBindingsInCurrentContainer]) {
    return;
  }
  DECanvasStateModel *stateModel = [self.modelController.composition findCanvasState:self.editor.selectedRenderer];
  DEReportMustFixIfNil(
    stateModel,
    @"Expected the canvas state with identifier %llu to exist in the current context, but it doesn't!",
    self.editor.selectedRenderer);

  DEInsertionModel *current = [self.editorInterface.currentContainerInsertionModel addConnectionsToLayerPorts:layerPorts
    component:component
    canvasState:stateModel
    editor:self.editorInterface
    position:self.bindingInsertionPoint
    bindingsState:self.bindingsState
    patchLibrary:self.patchLibrary
    alreadyExistsBlock:^(__unused DEInsertionModel *updatedIm, DEIdentifier bindingPatchId) {
      // Bounce existing
      [self bounceAndCenterPatchWithId:bindingPatchId];
    }
    newBindingBlock:^(__unused DEInsertionModel *updatedIm, DEIdentifier bindingPatchId, DEPortModel *port) {
      // Track analytics
      BOOL wholePortBinding = component == NSNotFound;
      [DEConnectionAnalytics trackCreationOfBindingOnPort:port
                                             selectedPort:self.focus.selectedPort
                                                wholePort:wholePortBinding
                                                   source:DEPortBindingCreationSourceDraggedConnection];
    }];

  [self.editor insertInsertionModel:current];
}

#pragma mark - Port publishing

- (BOOL)canPublishPortSelection
{
  return [self _canPublishPort:self.focus.selectedPort onPatch:self.focus.selectedPatch];
}

- (BOOL)_canPublishPort:(DEIdentifier)portId onPatch:(DEIdentifier)patchId
{
  // You must have a patch and port in order to publish.
  if (portId == DEIdentifierInvalid || patchId == DEIdentifierInvalid) {
    return NO;
  }

  // You cannot publish ports in the root patch; you must be in a subpatch.
  if ([self.modelController.composition isRoot:self.currentContainer.identifier]) {
    return NO;
  }

  // You can only publish ports on normal patches, not on layers.
  DEPatchInstance *patch = [self.currentContainer findPatchWithIdentifier:patchId];
  if (patch.type != DEPatchTypeNormal) {
    return NO;
  }

  // You have a port on a normal patch in a subpatch, so you're good!
  return YES;
}

- (void)publishPortSelection:(id)sender
{
  DEIdentifier portId = self.focus.selectedPort;
  DEIdentifier patchId = self.focus.selectedPatch;

  CGPoint insertionPoint;
  if (self.focus.responder == DEEditorResponderPatchEditor &&
      (self.focus.target == DEEditorFocusTargetInputPortDot ||
       self.focus.target == DEEditorFocusTargetInputPortValue)) {
    insertionPoint = [_patchEditorView insertionPointForInputPort:portId];
  } else if (self.focus.responder == DEEditorResponderPatchEditor &&
             self.focus.target == DEEditorFocusTargetOutputPortDot) {
    insertionPoint = [_patchEditorView insertionPointForOutputPort:portId];
  } else {
    insertionPoint = [_patchEditorView centerInsertionPoint];
  }

  [self _publishPort:portId onPatch:patchId atPoint:insertionPoint];
}

- (void)_publishPort:(DEIdentifier)portId onPatch:(DEIdentifier)patchId atPoint:(CGPoint)insertionPoint
{
  if (![self _canPublishPort:portId onPatch:patchId]) {
    return;
  }

  // Look at back stack to find parent of currentContainer
  DEInsertionModel *im = self.editorInterface.currentContainerInsertionModel;

  im = [im publishPort:portId
                 onPatch:patchId
        atInsertionPoint:insertionPoint
             changeTagTo:DEIdentifierInvalid
    changeDefaultValueTo:self.portValuesManager.staticPortValues[@(portId)]
              nameLookup:self.modelController.prototypeNameLookup
           bindingsState:self.bindingsState
            patchLibrary:self.patchLibrary];

  [self.editor insertInsertionModel:im];
}

#pragma mark - Delete Value

- (void)resetFocusedPort
{
  if (self.focus.selectedPort == DEIdentifierInvalid) {
    return;
  }
  DEInsertionModel *currentModel = self.editorInterface.currentContainerInsertionModel;
  if (!currentModel) {
    return;
  }
  DEInsertionModel *model = nil;
  if (self.focus.target == DEEditorFocusTargetInputPortDot) {
    DEConnectionModel *connection = [self.currentContainer findConnectionToInputPort:self.focus.selectedPort];
    if (connection) {
      model = [self.editorInterface.connectionManager removeConnections:@[ connection ]
                                                  currentInsertionModel:currentModel];
    } else {
      // If there was no connection we just clear the value
      model = [currentModel insertionModelWithPortValuesToRemove:@[ @(self.focus.selectedPort) ]];
    }
  } else if (self.focus.target == DEEditorFocusTargetOutputPortDot) {
    // Delete all connections going out from this port
    NSArray<DEConnectionModel *> *connections =
      [self.currentContainer findConnectionsFromOutputPort:self.focus.selectedPort];
    if (connections.count > 0) {
      model = [self.editorInterface.connectionManager removeConnections:connections currentInsertionModel:currentModel];
    }
  }
  if (model) {
    [self.editor insertInsertionModel:model];
  }
}

#pragma mark - Patch/Port Editing

#if 0
#define LOG_TO_VERIFY_BEGIN() DLogDebug(@"beginUndoGrouping %s (%tu)", sel_getName(_cmd), _undoManager.groupingLevel)
#define LOG_TO_VERIFY_END() DLogDebug(@"endUndoGrouping %s (%tu)", sel_getName(_cmd), _undoManager.groupingLevel)
#else
#define LOG_TO_VERIFY_BEGIN()
#define LOG_TO_VERIFY_END()
#endif

- (void)editorViewDidBeginDragMove
{
  [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierPatchDragging];
  LOG_TO_VERIFY_BEGIN();
}

- (void)editorViewDidEndDragMove
{
  [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierPatchDragging];
  LOG_TO_VERIFY_END();
}

- (void)editorViewDidBeginEditingPorts
{
  LOG_TO_VERIFY_BEGIN();
}

- (void)editorViewDidEndEditingPorts
{
  LOG_TO_VERIFY_END();
}

#pragma mark - DEPatchEditorViewInterface

- (void)editorView:(DEPatchEditorView *)editorView showInfoForPatchInstance:(DEPatchInstance *)instance
{
  [self _showInfoForPatch:instance];
}

- (void)editorView:(DEPatchEditorView *)editorView showEditorForPatchInstance:(DEPatchInstance *)instance
{
  [self _showEditorForPatch:instance];
}

- (void)editorView:(DEPatchEditorView *)editorView groupPatchesWithPatch:(DEPatchInstance *)patch
{
  [self.editorInterface createComponent:self];
}

- (void)editorView:(DEPatchEditorView *)editorView ungroupPatchesWithPatch:(DEPatchInstance *)patch
{
  [self.editorInterface detachComponent:self];
}

- (void)editorView:(DEPatchEditorView *)editorView editMainComponent:(DEPatchInstance *)patch
{
  [self.editorInterface editMainComponentInstanceAndCenterInCanvas:patch];
}

- (void)editorView:(DEPatchEditorView *)editorView inspectComponentInstance:(DEPatchInstance *)patch
{
  [self.editorInterface inspectComponentInstanceAndCenterInCanvas:patch];
}

- (void)editorView:(DEPatchEditorView *)editorView alignLeftForPatch:(DEPatchInstance *)patch
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentLeft];
}

- (void)editorView:(DEPatchEditorView *)editorView alignRightForPatch:(DEPatchInstance *)patch
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentRight];
}

- (void)editorView:(DEPatchEditorView *)editorView alignTopForPatch:(DEPatchInstance *)patch
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentTop];
}

- (void)editorView:(DEPatchEditorView *)editorView alignBottomForPatch:(DEPatchInstance *)patch
{
  [self _alignPatches:self.focus.selectedPatches withAlignment:DEGraphComponentLayoutAlignmentBottom];
}

- (void)editorView:(DEPatchEditorView *)editorView addComponentToLibrary:(NSString *)componentPrototype
{
  [self.editorInterface addComponentToLibrary:componentPrototype];
}

- (void)editorView:(DEPatchEditorView *)editorView unlinkPatchFromLibrary:(DEPatchInstance *)patch
{
  [self.editorInterface unlinkPatchInstance:patch];
}

- (void)editorView:(DEPatchEditorView *)editorView resetToDefaults:(DEPatchInstance *)patch
{
  [self.editorInterface resetToDefaults:patch];
}

- (BOOL)editorView:(DEPatchEditorView *)editorView canUnlink:(DEPatchInstance *)patch
{
  return [self.editorInterface canUnlinkPatch:patch];
}

- (BOOL)editorView:(DEPatchEditorView *)editorView canRelink:(DEPatchInstance *)patch
{
  return [self.editorInterface canRelinkPatch:patch];
}

- (void)editorView:(DEPatchEditorView *)editorView relinkPatchFromLibrary:(DEPatchInstance *)patch
{
  [self.editorInterface relinkPatchWithModel:patch];
}

- (void)showPatchPickerForReplacement:(DEPatchInstance *)patch
{
  [self.editorInterface showPatchEditorIfNeeded];
  _replacingPatchIdentifier = patch.identifier;

  CGRect boundingRect = [_patchEditorView convertToContentRect:[_patchEditorView boundingRectOfPatch:patch.identifier]];
  CGPoint insertionPoint = _patchEditorView.mousePositionForInsertion;
  if (!CGRectIsEmpty(boundingRect)) {
    insertionPoint = CGPointMake(boundingRect.origin.x + boundingRect.size.width / 2, boundingRect.origin.y);
  }

  DEPortModel *portModel = [_patchEditorView portModelAndPositionForInsertion:&insertionPoint];
  [self _beginPatchInsertionWithSource:SourceNameFromDEAnalyticsSource(DEAnalyticsSourceRightClickMenuItemReplacePatch)
                                action:DEPatchPickerActionReplace
                                 point:insertionPoint
                             portModel:portModel
                           patchHotkey:nil
                      withModifierMask:0
             ignoreExistingConnections:NO];
}

- (NSString *)editorView:(DEPatchEditorView *)editorView menuTitleForAddingPatchToLibrary:(DEPatchInstance *)patch
{
  return [self.editorInterface titleForAddComponentToLibrary:patch];
}

- (BOOL)editorView:(DEPatchEditorView *)editorView canAddComponentToLibrary:(NSString *)componentPrototype
{
  return [self.editorInterface canAddComponentToLibrary:componentPrototype];
}

- (BOOL)editorView:(DEPatchEditorView *)editorView canGroupPatchesWithPatch:(DEPatchInstance *)patch
{
  DEPatchContainer *container = self.currentContainer;
  return container && [self.focus selectionCanCreateComponentInCurrentContainer:container];
}

- (BOOL)editorView:(DEPatchEditorView *)editorView canUngroupPatchesWithPatch:(DEPatchInstance *)patch
{
  DEPatchContainer *container = self.currentContainer;
  DEComposition *composition = self.modelController.composition;
  return container && composition &&
    [self.focus selectionCanDetachComponentsInCurrentContainer:container currentComposition:composition];
}

- (BOOL)editorView:(DEPatchEditorView *)editorView isMultipleSelectionForPatch:(DEPatchInstance *)patch
{
  return self.focus.selectedPatches.count > 1;
}

- (nullable NSArray<DEValue *> *)modifyCachedPortValuesForPatch:(DEPatchInstance *)patch
                                                        isInput:(BOOL)isInput
                                                   newPortCount:(NSUInteger)newCount
{
  NSMutableArray<DEValue *> *portVals;
  auto portMapItr = _draggedPortValues.find(patch.identifier);

  std::stack<DEValue *> cachedVals;
  if (portMapItr != _draggedPortValues.end()) {
    cachedVals = portMapItr->second;
  }
  NSArray<DEPortModel *> *ports = isInput ? patch.inputs : patch.outputs;
  NSUInteger currentCount = isInput ? patch.variableInputPortCount : patch.variableOutputPortCount;
  NSUInteger indexAdjuster = 1 - (ports.count - currentCount);
  if (currentCount > newCount) { // put those dragged away values into the cache stack for that patch
    for (int i = currentCount; i != newCount; --i) {
      DEValue *val = [self.portValuesManager readValueForPort:ports[i - indexAdjuster] ofPatch:patch];
      if (!val) {
        val = [DEValue nullValue];
      }
      cachedVals.push(val);
    }
  } else if (currentCount < newCount) { // pop
    portVals = [NSMutableArray new];
    for (int i = currentCount; i != newCount && !cachedVals.empty(); ++i) {
      [portVals addObject:cachedVals.top()];
      cachedVals.pop();
    }
  }
  _draggedPortValues[patch.identifier] = cachedVals;
  return portVals;
}

- (nullable NSDictionary<NSNumber *, DEValue *> *)mapPortValuesToPortIds:(NSArray *)values
                                                                forPatch:(DEPatchInstance *)patch
                                                                 isInput:(BOOL)isInput
{
  if (!values) {
    return nil;
  }
  NSMutableDictionary<NSNumber *, DEValue *> *portIdsToVals = [NSMutableDictionary new];
  NSArray<DEPortModel *> *ports;
  if (isInput) {
    ports = patch.inputs;
  } else {
    ports = patch.outputs;
  }
  NSUInteger indexDiff = ports.count - values.count;
  for (int i = indexDiff; i != ports.count; ++i) {
    DEValue *val = values[i - indexDiff];
    if (![val isNull]) {
      [portIdsToVals setObject:values[i - indexDiff] forKey:@(ports[i].identifier)];
    }
  }
  return portIdsToVals;
}

- (void)editorView:(DEPatchEditorView *)editorView
  changeNumberOfInputs:(NSUInteger)numberOfInputs
              forPatch:(DEPatchInstance *)patch
{
  DEInsertionModel *insertionModel = self.editorInterface.currentContainerInsertionModel;
  insertionModel = [self modelByChangingInputCount:numberOfInputs forPatch:patch insertionModel:insertionModel];
  [self.editor insertInsertionModel:insertionModel];
}

- (DEInsertionModel *)modelByChangingInputCount:(NSUInteger)numberOfInputs
                                       forPatch:(DEPatchInstance *)patch
                                 insertionModel:(DEInsertionModel *)inInsertionModel
{
  NSArray<DEValue *> *cachedPortVals = [self modifyCachedPortValuesForPatch:patch
                                                                    isInput:YES
                                                               newPortCount:numberOfInputs];
  DEPatchInstance *newPatch = [patch modelByChangingInputPortCountTo:numberOfInputs];
  DEPatchContainer *newCurrent = [self.currentContainer modelByReplacingPatch:patch withPatch:newPatch];
  DEInsertionModel *insertionModel = [inInsertionModel insertionModelWithPatch:newCurrent];
  insertionModel = [insertionModel addValues:[self mapPortValuesToPortIds:cachedPortVals
                                                                 forPatch:newPatch
                                                                  isInput:YES]];
  return insertionModel;
}

- (void)editorView:(DEPatchEditorView *)editorView
  changeNumberOfOutputs:(NSUInteger)numberOfOutputs
               forPatch:(DEPatchInstance *)patch
{
  NSArray<DEValue *> *cachedPortVals = [self modifyCachedPortValuesForPatch:patch
                                                                    isInput:NO
                                                               newPortCount:numberOfOutputs];
  DEPatchInstance *newPatch = [patch modelByChangingOutputPortCountTo:numberOfOutputs];
  DEPatchContainer *newCurrent = [self.currentContainer modelByReplacingPatch:patch withPatch:newPatch];
  DEInsertionModel *insertionModel =
    [self.editorInterface.currentContainerInsertionModel insertionModelWithPatch:newCurrent];
  insertionModel = [insertionModel addValues:[self mapPortValuesToPortIds:cachedPortVals forPatch:newPatch isInput:NO]];
  [self.editor insertInsertionModel:insertionModel];
}

- (void)editorView:(DEPatchEditorView *)editorView
  changeVariableScope:(DEPatchEditorDataVariableScope)variableScope
             forPatch:(DEPatchInstance *)patch
{
  DEInsertionModel *insertion =
    [self.editorInterface.currentContainerInsertionModel changeVariableScope:variableScope
                                                                    forPatch:patch.identifier
                                                                 composition:self.modelController.composition];
  [self.editor insertInsertionModel:insertion];

  // Log analytics.
  NSString *scope = @"";
  switch (variableScope) {
    case DEPatchEditorDataVariableScope::Local:
      scope = @"local";
      break;
    case DEPatchEditorDataVariableScope::Global:
      scope = @"global";
      break;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEPatchEditorDataVariableScope, variableScope);
      break;
  }
  [[DEAnalytics sharedAnalytics]
    trackEventWithName:DEAnalyticsEvent.ChangedPatchScope
              userInfo:@{@"extra_data_fields" : @ {@"scope" : scope, @"prototype" : patch.prototype}}];
  [[DEFalcoAnalytics sharedAnalytics] logChangedPatchScope:scope prototype:patch.prototype];
}

- (void)editorView:(DEPatchEditorView *)editorView
        changeType:(DEValueType)type
        andSubtype:(DEValueSubtype)subtype
          forPatch:(DEPatchInstance *)patch
{
  // No-op if already the same type and subtype.
  if (patch.typeVariant == type && DEValueSubtypesAreEqual(patch.subtypeVariant, subtype)) {
    return;
  }

  DETypeInfo *info = [DETypeInfo typeInfoWithType:type subtype:subtype];

  if (patch.isGlobalWirelessBroadcaster) {
    BOOL broadcasterIsConnectedToReceiver =
      [self.currentContainer globalBroadcasterHasOutgoingConnectionInContainer:patch];
    if (broadcasterIsConnectedToReceiver) {
      DETypeInfo *originalType = patch.outputs[0].typeInfo;
      NSString *originalTypeString = NSStringFromDEValueType(originalType.type, originalType.subtype);
      NSString *newType = NSStringFromDEValueType(info.type, info.subtype);
      NSString *containerPrototype = self.currentContainer.isRoot ? @"root" : self.currentContainer.prototype;
      DEWirelessReceiverOrigin *broadcaster =
        [DEWirelessReceiverOrigin globalBroadcasterWithBroadcasterPatchName:patch.name
                                                   broadcasterPatchTypeInfo:originalType
                                                                  container:containerPrototype];
      DEGlobalBroadcasterToReceiversState *globalVariableState =
        [self.editor.modelController.composition cascadingGlobalVariableState].globalBroadcasterToReceiversState;
      NSDictionary<DEWirelessReceiverOrigin *, NSArray<DEWirelessReceiver *> *> *broadcasterToReceivers =
        globalVariableState.globalBroadcasterToAllReceivers;
      NSUInteger disconnectedReceivers = broadcasterToReceivers[broadcaster].count;

      // Create the message text
      NSString *messageText =
        [NSString stringWithFormat:NSLocalizedString(@"You are changing the type of \"%1$@\" from %2$@ to %3$@.", nil),
                                   patch.name,
                                   originalTypeString,
                                   newType];
      // Create the informative text
      NSString *informativeText = [NSString
        stringWithFormat:
          NSLocalizedString(
            @"%lu variable receivers are currently connected. Would you like to update the receivers, disconnect the receivers, or cancel?",
            nil),
          disconnectedReceivers];

      NSUInteger userSelection = [self presentAlertToUpdateGlobalVariablesWithMessageText:messageText
                                                                       andInformativeText:informativeText];
      switch (userSelection) {
        case 1: {
          // Update all of the associated receivers and proxy ports
          [self.editor.modelController updateGlobalReceiversType:globalVariableState
                                              toMatchBroadcaster:patch
                                                        withType:info
                                                         andName:patch.name
                                                    patchLibrary:self.editor.modelController.patchLibrary];
          return;
        }
        case 2: {
          // Continue on with the existing code to disconnect the global broadcaster from receivers and proxy ports
          NS_FALLTHROUGH;
        }
        case 3: {
          // Cancel the operation
          return;
        }
        default:
          DE_SWITCH_UNEXPECTED_VALUE_REPORT(NSUInteger, userSelection);
          return;
      }
    }
  }
  DEInsertionModel *insertion =
    [self.editorInterface.currentContainerInsertionModel changeTypeInfo:info
                                                               forPatch:patch.identifier
                                                           patchLibrary:self.patchLibrary
                                                             portValues:self.portValuesManager.portValues
                                                        resourceManager:self.resourceManager];
  [self.editor insertInsertionModel:insertion];
}

// Called when replacing a patch with a variant, i.e: + patch replace with a x patch using replace with > sub menu.
- (void)editorView:(DEPatchEditorView *)editorView
   changePrototype:(NSString *)prototype
          forPatch:(DEPatchInstance *)patch
{
  NSArray<DEPatchInstance *> *replacedPatches = [NSArray new];
  NSArray<DEPatchInstance *> *newPatchInstances = [NSArray new];
  BOOL brokeAnyConnections = NO;

  DEPatchLibraryMain *const main = [self.patchLibrary variantPatchForPrototype:prototype
                                                                  withPortType:patch.typeVariant
                                                             preferPortSubtype:patch.subtypeVariant];

  DEInsertionModel *insertion =
    [self.editorInterface.currentContainerInsertionModel changeMain:main
                                                         forPatches:@[ @(patch.identifier) ]
                                                         nameLookup:self.modelController.prototypeNameLookup
                                                         portValues:self.portValuesManager.portValues
                                                    replacedPatches:&replacedPatches
                                               outNewPatchInstances:&newPatchInstances
                                                brokeAnyConnections:&brokeAnyConnections];
  [self.editor insertInsertionModel:insertion];

  /// Analytics logging.
  if (replacedPatches.count ==
      newPatchInstances.count) { // replacedPatches and newPatchInstances should match in size, but just in case...
    for (NSUInteger i = 0; i < replacedPatches.count; i++) {
      DEPatchInstance *oldPatch = replacedPatches[i];
      DEPatchInstance *newPatch = newPatchInstances[i];
      [DEAnalytics.sharedAnalytics
        trackEventWithName:DEAnalyticsEvent.PatchReplacedWithVariant
                  userInfo:[oldPatch analyticsInfoForReplaceWith:newPatch
                                             brokeAnyConnections:brokeAnyConnections
                                                 replacementType:kAnalyticsReplaceTypePatch]];
      [[DEFalcoAnalytics sharedAnalytics] logPatchReplacedWithVariant:oldPatch.prototype
                                                       patchReplaceTo:newPatch.prototype
                                        patchReplaceBrokenConnections:brokeAnyConnections
                                                     patchReplaceType:kAnalyticsReplaceTypePatch];
    }
  }
}

- (NSString *)editorView:(DEPatchEditorView *)editorView menuUnlinkTitle:(DEPatchInstance *)patch
{
  return [self.editorInterface titleForUnlinkComponent:patch];
}

- (NSString *)editorView:(DEPatchEditorView *)editorView menuRelinkTitle:(DEPatchInstance *)patch
{
  return [self.editorInterface titleForRelinkComponent:patch];
}

- (DEPatchGraphNavigationBarView *)navigationBarView
{
  return _navigationBarView;
}

#pragma mark - Connection Dragging

- (CGPoint)_centerOfPortInWindowCoordinates:(DEIdentifier)port
{
  CGPoint location = [_patchEditorView positionOfPortWithIdentifier:port];
  return [_patchEditorView convertPointFromGraph:location toView:nil];
}

- (void)editorViewDidScrollVisibleViewport:(CGRect)visibleViewPort
{
  // Find the updated location for the dragging port if we have scrolled our viewport
  [self.editorInterface.connectionManager
    updateConnectionStartPointWithWindowPoint:[self _centerOfPortInWindowCoordinates:_draggedPortIdentifier]];
}

- (void)editorView:(DEPatchEditorView *)editorView
  beganConnectionDraggingFromPort:(DEIdentifier)port
                          onPatch:(DEIdentifier)patch
                         location:(CGPoint)point
                          isInput:(BOOL)isInput
{
  /*
   Dragging Behavior:
   - You can always drag from an output port.
   - In this case we focus the output port
   - You can only drag from an input port if there is already an existing connection to the port
   - If Option is held, it will make a duplicate connection from the output port of the existing connection
   - In this case we focus the FROM port of the existing connection
   */

  // Reset any state from previous drags
  _existingConnection = nil;
  _existingConnectionDragTarget = nil;
  _draggingFromInputPort = isInput;
  [self _invalidateUIForShowingMetadata:YES];

  // If this is an input port we need to do some pre-processing
  if (isInput) {
    BOOL optionDown = NSApp.currentEvent.optionIsDown;
    // Do we have an existing connection?
    DEConnectionModel *oldConnection = [self.currentContainer findConnectionToInputPort:port];
    DEPatchInstance *sourcePatch = [self.currentContainer findPatchWithIdentifier:oldConnection.fromPatch];

    if (!oldConnection || !sourcePatch) {
      // This should no-op, can't create a connection (for now) from an input port without an existing connection
      return;
    }
    // Keep track of our existing connection, some behaviors change when we drag an existing connection
    _existingConnection = oldConnection;

    // We need to let the old target know that we started on it so that events will match properly.
    auto *const oldTarget = [DEConnectionDraggingTarget targetWithResponder:DEEditorResponderPatchEditor
                                                                      ports:@[ @(oldConnection.toPort) ]
                                                                      patch:oldConnection.toPatch
                                                                  component:NSNotFound];
    if (oldTarget) {
      [_patchEditorView connectionStartedFromOldTarget:oldTarget];
    }

    // If the option key is down, keep the existing connection, we'll be creating a new one from the same output.
    if (!optionDown) {
      // Track where this was connected, too, so that we can make putting it back to where it was a no-op.
      _existingConnectionDragTarget = oldTarget;
      if (DEInsertionModel *currentModel = self.editorInterface.currentContainerInsertionModel) {
        [self.editor insertInsertionModel:[self.editorInterface.connectionManager removeConnections:@[ oldConnection ]
                                                                              currentInsertionModel:currentModel]];
      }
    }
    port = oldConnection.fromPort;
    patch = oldConnection.fromPatch;
  }

  // Begin the drag event
  [self _focusGraphPort:port isInput:NO];
  _draggedPortIdentifier = port;
  _draggedPatchIdentifier = patch;

  [self.editorInterface.connectionManager
    beginConnectionDraggingFromSource:self
                          windowPoint:[self _centerOfPortInWindowCoordinates:_draggedPortIdentifier]
                          normalColor:(deColorEnabled() ? [[DEColor strokePatchConnection] colorWithAlphaComponent:.5]
                                                        : [NSColor deConnectionDragging])validTargetColor
                                     :(deColorEnabled() ? [[DEColor strokePatchConnection] colorWithAlphaComponent:.85]
                                                        : [NSColor deConnectionDraggingValid])originType:nil];
}

- (void)editorView:(DEPatchEditorView *)editorView continuedConnectionDraggingToLocation:(CGPoint)point
{
  [self.editorInterface.connectionManager updateConnectionDragging];
}

- (void)editorView:(DEPatchEditorView *)editorView endedConnectionDraggingToLocation:(CGPoint)point
{
  [self.editorInterface.connectionManager finishConnectionDragging];
}

- (BOOL)editorViewDidBeginDraggingExistingConnection:(DEPatchEditorView *)editorView
{
  return _existingConnection != nil;
}

- (void)editorViewCancelConnectionDragging:(DEPatchEditorView *)editorView
{
  const DEIdentifier currentPatchWhenCancelled =
    self.editorInterface.connectionManager.currentConnectionDraggingTarget.patch;
  [self.editorInterface.connectionManager cancelConnectionDragging];
  [[_patchEditorView viewForPatch:currentPatchWhenCancelled]
    setInputPortAsConnectionCreationTarget:DEIdentifierInvalid];
}

#pragma mark - DEEditorConnectionDragInitiator/DropTarget

- (BOOL)connectionManagerCanBegin:(DEEditorConnectionManager *)manager
{
  return [self.editorInterface canEditCurrentContainer];
}

- (void)connectionManagerEndedConnectionDragging:(DEEditorConnectionManager *)manager
{
  [_patchEditorView connectionCompletedForTarget:_currentDragTarget];
  [self _invalidateUIForShowingMetadata:NO];
  _createdLogicPatch = NO;
  _currentDragTarget = nil;
  _existingConnectionDragTarget = nil;
  _draggedPortIdentifier = DEIdentifierInvalid;
  _draggedPatchIdentifier = DEIdentifierInvalid;
}

- (void)connectionManagerEndedDraggingWithoutTarget:(DEEditorConnectionManager *)manager
{
  [self _invalidateUIForShowingMetadata:NO];
  // If we dragged from an already connected connection then we don't want to show the patch picker
  // for an empty area. We want to allow the user to drag to an empty location to remove that connection.
  // We also don't allow this interaction when the drag was initiated from an input port.
  // Or if the user do not want this to happen.
  if (_existingConnection != nil || _draggingFromInputPort || !self._allowsShowPickerOnEmptyConnection) {
    return;
  }

  // Invoke the patch picker from where we finished dragging
  [self.editorInterface showPatchEditorIfNeeded];
  // Here we really want the mousePositionForInsertion, even though we probably have a port focused
  CGPoint insertionPoint = _patchEditorView.mousePositionForInsertion;
  // We need to offset this a little so it more matches where the connection is actually dragged to.
  // This is very fragile. But we don't really know this offset at this point.
  // TODO(robwood): Think about how we can better know the exact position of where the connection should be
  insertionPoint = {insertionPoint.x - 0.2, insertionPoint.y - 2.5};
  // Pass nil for the in point param so we don't try to change where our insertion occurs
  DEPortModel *portModel = [_patchEditorView portModelAndPositionForInsertion:nil];
  [self _beginPatchInsertionWithSource:SourceNameFromDEAnalyticsSource(DEAnalyticsSourceDraggedConnectionToEmptyArea)
                                action:DEPatchPickerActionInsert
                                 point:insertionPoint
                             portModel:portModel
                           patchHotkey:nil
                      withModifierMask:0
             ignoreExistingConnections:YES];
}

- (DEConnectionDragTargetResult)connectionManager:(DEEditorConnectionManager *)manager
                draggingTargetForLocationInWindow:(CGPoint)locationInWindow
                                 lastTargetResult:(nullable DEConnectionDraggingTarget *)lastTargetResult
{
  // Ensure the window point is in our bounds before continuing
  if (![_patchEditorView hitTest:[_patchEditorView.superview convertPoint:locationInWindow fromView:nil]]) {
    return {nil};
  }

  const CGPoint dragPoint = [_patchEditorView convertPoint:locationInWindow fromView:nil];
  CGPoint updatedPoint = CGPointZero;
  DEConnectionDraggingTarget *target = [_patchEditorView draggingTargetAtPoint:dragPoint updatedPoint:&updatedPoint];
  // Prevent us making connections back to ourself
  if (target.patch == _draggedPatchIdentifier) {
    return {nil};
  }

  // Update which port should be showing as selected to indicate where our connection will connect to
  const DEIdentifier lastTargetPatch = lastTargetResult.patch;
  if (lastTargetPatch != target.patch) {
    [[_patchEditorView viewForPatch:lastTargetPatch] setInputPortAsConnectionCreationTarget:DEIdentifierInvalid];
  }
  [[_patchEditorView viewForPatch:target.patch] setInputPortAsConnectionCreationTarget:target.singleSelectionPort];

  // Work out our adjusted point in window coordinates, or CGPointZero if snapping is not turned on
  const CGPoint snappedPoint = DEStyle.connectionSnapStyle == DEConnectionSnapStyleNone
    ? CGPointZero
    : [_patchEditorView convertPoint:updatedPoint toView:nil];
  return {target, snappedPoint};
}

- (void)connectionManager:(DEEditorConnectionManager *)manager
  didResolveConnectionDropWithTarget:(DEConnectionDraggingTarget *)target
{
  // Check if this is essentially a no-op. If so we can just undo to cancel the gesture and reconnect the original connection
  if ([_existingConnectionDragTarget isEqualToConnectionDraggingTarget:target]) {
    // Even though this method is invoked on the main thread, calling undo immediately while nested
    // inside the connection gesture callbacks can leave NSUndoManager in an inconsistent state on
    // macOS 15 (Tahoe). Defer the undo to the next run loop turn so that AppKit finishes unwinding
    // the gesture and closes any transient undo groups before we cancel the drag.
    DEUndoManager *undoManager = self.modelController.undoManager;
    dispatch_async(dispatch_get_main_queue(), ^{
      [undoManager undoWithoutAllowingRedoRegistration];
    });
    return;
  }

  _currentDragTarget = target;

  if (target.responder == DEEditorResponderLayers) {
    // We need to create bindings
    if (target.singleSelectionPort != DEIdentifierInvalid) {
      // Don't track a connection creation event here as an event will be tracked for creating the layer binding
      // Layers can support multiple selection now so we should ensure to lookup for all ports
      NSMutableArray<DPair<DEPortModel *, DEPatchInstance *> *> *const portPatchPairs = [NSMutableArray new];
      [self.currentContainer
        findPortIdentifiers:target.ports
                  withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                    if ([owner isLayerOrRelatedPatch]) {
                      [portPatchPairs addObject:[DPair newWithFirst:port second:owner]];
                    }
                  }];

      // Add the bindings
      [self addDraggedConnectionToLayerPorts:portPatchPairs
                                   component:target.component
                                       state:self.focus.selectedCanvasState];
    }
  } else if (target.responder == DEEditorResponderPatchEditor) {
    // If holding command, we want to push down the connections and non-default values
    BOOL commandDown = NSApp.currentEvent.commandIsDown;
    if (commandDown) {
      DEInsertionModel *im = self.editorInterface.currentContainerInsertionModel;
      im = [self _createNewPortInPatchIfNecessary:target.patch insertionModel:im];
      im = [im modelByPushingDownConnectionsAndNonDefaultValues:target.patch
                                                           port:target.singleSelectionPort
                                              portValuesManager:self.portValuesManager
                                              connectionManager:self.editorInterface.connectionManager];
      [self.editor insertInsertionModel:im];
    }

    // Determine if target port already has a connection
    DEConnectionModel *existingConnectionModel =
      [self.currentContainer findConnectionToInputPort:target.singleSelectionPort];

    // From port for existing connection
    DEIdentifier existingFromPort = existingConnectionModel.fromPort;

    // Retrieve target port and determine if boolean type
    __block DEPortModel *targetInputPort;
    [self.currentContainer
      findPortIdentifier:target.singleSelectionPort
               withBlock:^(DEPortModel *_Nonnull port, DEPatchInstance *_Nonnull owner, BOOL isInput, NSUInteger idx) {
                 targetInputPort = port;
               }];

    // Retrieve patch from which the new connection was dragged
    __block DEPatchInstance *newFromPatch;
    [self.currentContainer
      findPortIdentifier:_draggedPortIdentifier
               withBlock:^(DEPortModel *_Nonnull port, DEPatchInstance *_Nonnull owner, BOOL isInput, NSUInteger idx) {
                 newFromPatch = owner;
               }];

    BOOL isFromPatchLogicPatch = [newFromPatch.prototype isEqualToString:DEPatchPrototypeOr] ||
      [newFromPatch.prototype isEqualToString:DEPatchPrototypeAnd];
    BOOL isBoolType = targetInputPort.typeInfo.type == DEValueType::BOOLEAN;
    BOOL isSameFromPort = _draggedPortIdentifier == existingFromPort;

    // Requirements to display connection context menu
    BOOL shouldDisplayMenu = existingConnectionModel && isBoolType && !isFromPatchLogicPatch && !isSameFromPort &&
      DEPreferences.enableConnectionContextMenu;

    // If existing connection isn't from the dragged port and target is boolean, display context menu
    if (shouldDisplayMenu) {
      NSMenu *contextMenu = [DEPatchConnectionContextMenu menuForDraggingTarget:target delegate:_patchEditorView];

      if (contextMenu) {
        // If this returns NO then the menu was closed without a selection
        if (![contextMenu popUpMenuPositioningItem:contextMenu.itemArray.firstObject
                                        atLocation:[NSEvent mouseLocation]
                                            inView:nil]) {
          if (!_createdLogicPatch && _currentDragTarget) {
            [self replaceExistingConnectionForDraggingTarget:_currentDragTarget];
          }
        }
      }
    } else {
      // We need to create a normal connection
      DEInsertionModel *insertionModel =
        [self.editorInterface.currentContainerInsertionModel addConnectionToPort:target.singleSelectionPort
                                                                        fromPort:_draggedPortIdentifier];

      // Update focus to refer to the target port
      DEEditorFocus *focus = [DEEditorFocus graphPort:target.singleSelectionPort onPatch:target.patch isInput:YES];
      insertionModel = [insertionModel insertionModelWithFocus:focus];

      [self.editor insertInsertionModel:insertionModel];
      [DEConnectionAnalytics trackCreationOfConnectionWithSource:DEConnectionCreationSourceDrag];
    }
  }
}

- (BOOL)_allowsShowPickerOnEmptyConnection
{
  if (DEPreferences.requireOptionForEmptyConnectionPicker) {
    return NSApp.currentEvent.optionIsDown;
  }
  return YES;
}

- (DEEditorConnectionDragIcon)connectionManager:(DEEditorConnectionManager *)manager
       dragIconToShowForCurrentConnectionTarget:(DEConnectionDraggingTarget *)target
{
  // Don't show the add cursor icon when we started dragging from an existing connection
  if (!target && !_existingConnection && self._allowsShowPickerOnEmptyConnection) {
    return DEEditorConnectionDragIconAdd;
  }
  return DEEditorConnectionDragIconDefault;
}

- (void)connectionManager:(DEEditorConnectionManager *)manager
  didCompleteConnectionDragGestureWithTarget:(DEConnectionDraggingTarget *)target
{
  // Reset any connection dragging port target state
  [[_patchEditorView viewForPatch:target.patch] setInputPortAsConnectionCreationTarget:DEIdentifierInvalid];
  // No extra work required here so simply resolve
  [manager resolveConnectionDropWithTarget:target];
}

#pragma mark - Loop

- (void)editorView:(DEPatchEditorView *)editorView
  mouseDownOnPortDot:(DEIdentifier)port
               patch:(DEIdentifier)patch
             isInput:(BOOL)isInput
{
  // If there is a currently selected output port, connect to here but don't focus
  BOOL shiftDown = NSApp.currentEvent.shiftIsDown;
  BOOL commandDown = NSApp.currentEvent.commandIsDown;

  if (shiftDown) {
    // Disconnect the old connection and focus the port it was connected to
    DEConnectionModel *oldConnection = [self.currentContainer findConnectionToInputPort:port];
    if (oldConnection) {
      if (DEInsertionModel *currentModel = self.editorInterface.currentContainerInsertionModel) {
        [self.editor insertInsertionModel:[self.editorInterface.connectionManager removeConnections:@[ oldConnection ]
                                                                              currentInsertionModel:currentModel]];
      }
      [self _focusGraphPort:oldConnection.fromPort isInput:NO];
      return;
    } else {
      // Don't shift-click to connect when we're actively dragging a connection
      if (self.focus.target == DEEditorFocusTargetOutputPortDot && shiftDown && isInput &&
          !self.editorInterface.connectionManager.isDraggingConnection) {
        // Find the patch, disallow self-connection
        DEIdentifier selectedPatch = self.focus.selectedPatch;
        if (selectedPatch != patch) {
          DEInsertionModel *im = self.editorInterface.currentContainerInsertionModel;
          if (commandDown) {
            im = [self _createNewPortInPatchIfNecessary:patch insertionModel:im];
            // if we created a new port, we need to grab the new currentContainerInsertionModel since it has changed with the port addition
            im = [im modelByPushingDownConnectionsAndNonDefaultValues:patch
                                                                 port:port
                                                    portValuesManager:self.portValuesManager
                                                    connectionManager:self.editorInterface.connectionManager];
          }
          [DEConnectionAnalytics trackCreationOfConnectionWithSource:DEConnectionCreationSourceShiftClicked];
          im = [im addConnectionToPort:port fromPort:self.focus.selectedPort];
          [self.editor insertInsertionModel:im];
        }
      } else {
        [self _focusGraphPort:port isInput:YES];
      }
    }
  } else {
    [self _focusGraphPort:port isInput:isInput];
  }
}

- (DEInsertionModel *)_createNewPortInPatchIfNecessary:(DEIdentifier)patch
                                        insertionModel:(DEInsertionModel *)insertionModel
{
  // special scenario: if the last value has a connection or a non-zero value, we add a port to create space for it to be "pushed" down
  DEPatchInstance *patchInstance = [insertionModel.patch findPatchWithIdentifier:patch];
  NSArray<DEPortModel *> *inputs = patchInstance.inputs;
  DEConnectionModel *lastConnection =
    [insertionModel.patch findConnectionToInputPort:inputs[inputs.count - 1].identifier];
  DEValue *lastPortValue = self.portValuesManager.staticPortValues[@(inputs[inputs.count - 1].identifier)];
  if (lastConnection || lastPortValue) {
    if (patchInstance.hasInputCountVariance) {
      insertionModel = [self modelByChangingInputCount:inputs.count + 1
                                              forPatch:patchInstance
                                        insertionModel:insertionModel];
    }
  }
  return insertionModel;
}

#pragma mark - Patch Info

- (void)_showInfoForPatch:(DEPatchInstance *)instance
{
  [self _showEditor:NO forPatch:instance];
}

- (void)_showEditorForPatch:(DEPatchInstance *)instance
{
  [self _showEditor:YES forPatch:instance];
}

- (void)_showEditor:(BOOL)editor forPatch:(DEPatchInstance *)instance
{
  CGRect boundingRect = [_patchEditorView boundingRectOfPatch:instance.identifier];
  NSView *const patchView = [_patchEditorView viewForPatch:instance.identifier];
  if (CGRectIsEmpty(boundingRect)) {
    return;
  }
  if (editor) {
    [self.editorInterface showPatchEditorPopoverForPatchInstance:instance
                                                        fromView:patchView
                                            showHiddenProperties:NSApp.currentEvent.shiftIsDown
                                                            rect:patchView.bounds
                                                   preferredEdge:NSRectEdgeMinY];
  } else {
    [self.editorInterface showPatchInfoPopoverForPatchInstance:instance
                                                      fromView:patchView
                                          showHiddenProperties:NSApp.currentEvent.shiftIsDown
                                                          rect:patchView.bounds
                                                 preferredEdge:NSRectEdgeMinY];
  }
}

- (void)showPatchInfo:(id)sender
{
  DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatch];
  if (patchInstance) {
    [self _showInfoForPatch:patchInstance];
  }
}

- (void)showPatchEditor:(id)sender
{
  DEPatchInstance *instance = [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatch];
  if (instance) {
    [self _showEditorForPatch:instance];
  } else {
    [self.editorInterface showPatchEditor];
  }
}

- (void)_showEditorIfRequiredForPatch:(DEPatchInstance *)patch
{
  if ([patch patchHasEditor]) {
    [self _showPatchEditorAfterInsertion];
  }
}

- (void)_showPatchEditorAfterInsertion
{
  _showPatchEditorAfterNextInsertion = YES;
}

#pragma mark - DEEditorHotkeyHandler

- (BOOL)handleSpecialHotkeyWithEvent:(NSEvent *)e
{
  NSEventModifierFlags modifier = [DEKeyboardHelper filterToSpecialModifiers:e.modifierFlags];
  if (e.keyCode == kVK_Return) {
    if (modifier == NSEventModifierFlagShift && self.focus.target == DEEditorFocusTargetPatch) {
      // Shift + Return
      if ([self.editorInterface canPatchBeRenamed:self.focus.selectedPatch]) {
        self.editor.focus = [DEEditorFocus graphPatchTitle:self.focus.selectedPatch];
      } else {
        self.editor.focus = [DEEditorFocus layerPatchTitle:self.focus.selectedPatch context:@"title"];
      }
      [_patchEditorView setNeedsLayout];
      return YES;
    } else if ((modifier == NSEventModifierFlagOption) ||
               (modifier == (NSEventModifierFlagShift | NSEventModifierFlagOption))) {
      // Option + Return or Option + Shift + Return
      [self insertNewPatch:self];
      return YES;
    }
  } else if (e.keyCode == kVK_Escape) {
    if (self.editorInterface.connectionManager.isDraggingConnection) {
      [self editorViewCancelConnectionDragging:_patchEditorView];
      return YES;
    }
  } else if (e.commandIsDown) {
    if ((e.keyCode == kVK_UpArrow || e.keyCode == kVK_DownArrow)) {
      // Cmd + [↑ or ↓] or Cmd + Shift + [↑ or ↓] for moving ports up or down. Shift will move to the top or bottom.
      if (self.focus.target == DEEditorFocusTargetOutputPortDot ||
          self.focus.target == DEEditorFocusTargetInputPortDot ||
          self.focus.target == DEEditorFocusTargetInputPortValue) {
        DEPatchInstance *patch = [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatch];
        if (patch && patch.hasInputCountVariance) {
          DEPortMoveDirection direction;
          if (e.keyCode == kVK_UpArrow) {
            if (e.shiftIsDown) {
              direction = DEPortMoveDirectionTop;
            } else {
              direction = DEPortMoveDirectionUp;
            }
          } else { // e.keyCode == kVK_DownArrow
            if (e.shiftIsDown) {
              direction = DEPortMoveDirectionBottom;
            } else {
              direction = DEPortMoveDirectionDown;
            }
          }
          DEInsertionModel *im =
            [self.editorInterface.currentContainerInsertionModel modelByMovingPort:self.focus.selectedPort
                                                                          forPatch:patch
                                                                         direction:direction];
          [self.editor insertInsertionModel:im];

          // Log analytics.
          BOOL shiftPressed = e.shiftIsDown;
          [[DEAnalytics sharedAnalytics]
            trackEventWithName:DEAnalyticsEvent.PatchPortsReorderedUsingShortcut
                      userInfo:@{@"extra_data_fields" : @ {@"shift_pressed" : @(shiftPressed)}}];
          [[DEFalcoAnalytics sharedAnalytics] logPatchPortsReorderedUsingShortcut:shiftPressed];

          return YES;
        }
      }
    }

    if (e.shiftIsDown && [e.charactersIgnoringModifiers isEqualToString:@"A"]) {
      // CMD + SHIFT + A will deselect all patches
      self.editorInterface.editor.focus = [DEEditorFocus graph];
      return YES;
    }
  }
  return NO;
}

- (BOOL)handleReleaseSpecialHotkeyWithEvent:(NSEvent *)e
{
  return NO;
}

- (BOOL)handleHotkey:(NSString *)hotkey withEvent:(NSEvent *)event
{
  if (event.type != NSEventTypeKeyDown) {
    return NO;
  }

  // We don't handle repeats here
  if (event.isARepeat) {
    return NO;
  }

  if (self.focus.responder != DEEditorResponderPatchEditor) {
    return NO;
  }

  // Publishing with Option + P
  if ([hotkey isEqualToString:@"\u03C0"] && [self canPublishPortSelection]) {
    [self publishPortSelection:nil];
    return YES;
  }

  CGPoint point = [_patchEditorView convertPoint:_patchEditorView.window.mouseLocationOutsideOfEventStream
                                        fromView:nil];
  point = [_patchEditorView convertPointToGraph:point fromView:_patchEditorView];
  return [_patchEditorView handleKeyboardShortcut:[DEKeyboardHelper stringFromKeyCode:event.keyCode]
                                 withModifierMask:event.modifierFlags
                                       graphPoint:point];
}

#pragma mark - Insertion

- (void)insertNewPatch:(id)sender
{
  [self _insertNewPatch:sender withCenteredInsertionPoint:NO];
}

- (void)insertNewPatchCentered:(id)sender
{
  [self _insertNewPatch:sender withCenteredInsertionPoint:YES];
}

- (void)_insertNewPatch:(id)sender withCenteredInsertionPoint:(BOOL)centeredInsertionPoint
{
  [self.editorInterface showPatchEditorIfNeeded];
  CGPoint insertionPoint =
    centeredInsertionPoint ? [self centerInsertionPoint] : _patchEditorView.mousePositionForInsertion;
  DEPortModel *portModel = [_patchEditorView portModelAndPositionForInsertion:&insertionPoint];
  NSMenuItem *senderItem = DESafeCastToClass(sender, NSMenuItem);
  DEAnalyticsSource source = DEAnalyticsSourcInsertPatchWithHotkey;
  if (senderItem) {
    source = static_cast<DEAnalyticsSource>(senderItem.tag);
  }
  [self _beginPatchInsertionWithSource:SourceNameFromDEAnalyticsSource(source)
                                action:DEPatchPickerActionInsert
                                 point:insertionPoint
                             portModel:portModel
                           patchHotkey:nil
                      withModifierMask:0
             ignoreExistingConnections:NO];
}

- (BOOL)editorViewCanBeginInsertion:(DEPatchEditorView *)editorView
{
  return [_patchPickerController canBeginInsertion];
}

- (void)editorView:(DEPatchEditorView *)editorView
  beginPatchInsertionAtPoint:(CGPoint)pointInEditorView
                   portModel:(DEPortModel *)port
                 patchHotkey:(NSString *)patchHotkey
            withModifierMask:(NSEventModifierFlags)modifierMask
{
  DEAnalyticsSource source =
    (!patchHotkey && !modifierMask) ? DEAnalyticsSourceDoubleClick : DEAnalyticsSourcInsertPatchWithHotkey;
  [self _beginPatchInsertionWithSource:SourceNameFromDEAnalyticsSource(source)
                                action:DEPatchPickerActionInsert
                                 point:pointInEditorView
                             portModel:port
                           patchHotkey:patchHotkey
                      withModifierMask:modifierMask
             ignoreExistingConnections:NO];
}

- (void)editorViewShouldInsertSelectedPatch:(DEPatchEditorView *)editorView
{
  DEReportMustFixIfNot(_patchEditorView.inserting,
                       @"Expected to be inserting a patch when -editorViewShouldInsertSelectedPatch is called");
  [_patchPickerController insertTheCurrentPatchBeingInserted];
}

- (BOOL)editorViewCanEditCurrentContainer:(DEPatchEditorView *)editorView
{
  return [self.editorInterface canEditCurrentContainer];
}

- (void)_beginPatchInsertionWithSource:(NSString *)source
                                action:(DEPatchPickerAction)action
                                 point:(CGPoint)point
                             portModel:(DEPortModel *)portModelForInsertion
                           patchHotkey:(NSString *)hotkey
                      withModifierMask:(NSEventModifierFlags)modifierMask
             ignoreExistingConnections:(BOOL)ignoreExistingConnections
{
  NSParameterAssert(source);

  if (![self.editorInterface canEditCurrentContainer]) {
    // disable Patch picker inside external components
    NSBeep();
    return;
  }

  [self _invalidateUIForShowingMetadata:YES];

  // Keep track of our focus during insertion so we know where to position patches
  // that are being inserted even if our focus changes during the insertion operation
  _insertionFocus = self.focus;
  _preventInsertionBetweenExistingConnections = ignoreExistingConnections;

  // If we have a hotkey we can short circuit the patch picker controller here
  if (hotkey.length > 0) {
    [self _insertPatchWithHotkey:hotkey
                withModifierMask:modifierMask
                         atPoint:point
                 connectedToPort:portModelForInsertion];
    return;
  }

  if (_patchEditorView.inserting) {
    DLogDebug(@"EditorView stuck inserting. Cancelling it.");
    [self _endInsertion:YES];
    return;
  }

  // Log analytics about this patch insertion
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchPopoverOpened userInfo:@{@"source" : source}];
  [[DEFalcoAnalytics sharedAnalytics] logPatchPopoverOpened:source];

  [self _beginInsertionAtPoint:point];

  [self.editorInterface ensureEditorWindowIsKey];

  // If we don't have a current session identifier then we should create one here
  [self _beginNewPatchPickerSessionForAnalyticsIfNeeded];
  [_patchPickerController showPatchPickerRelativeToView:_patchEditorView.insertionTargetView
                                                 action:action
                                       connectingToPort:portModelForInsertion
                                                atPoint:point];
}

/**
 The two methods below are the primary entry points to show the picker. We need to reset certain state when these are called
 so if additional methods are added to show the picker, ensure that [self _resetInsertionStateBeforeOpeningPicker]; is called.
 */
- (void)_beginInsertionWithCurrentFocus
{
  // Reset any picker state
  [self _resetInsertionStateBeforeOpeningPicker];
  [_patchEditorView beginInsertion];
}

- (void)_beginInsertionAtPoint:(CGPoint)point
{
  // Reset any picker state
  [self _resetInsertionStateBeforeOpeningPicker];
  // Show the patch picker
  CGRect insertionFrame = [_patchEditorView insertionFrameForPoint:point];

  // Make sure that the position we will try to show this will be visible, or else the popover cannot show.
  DEEdgeInsets insets = DEEdgeInsetsMakeWithSameInset(-deGrid * 2); // sneaky outset
  CGRect ensureVisibleRect = DEEdgeInsetsInsetRect(insertionFrame, insets);
  [_patchEditorView ensureRectIsVisible:ensureVisibleRect];

  // Begin insertion
  [_patchEditorView beginInsertionAtPoint:point];
}

- (void)_insertPatchWithHotkey:(NSString *)hotkey
              withModifierMask:(NSEventModifierFlags)modifierMask
                       atPoint:(CGPoint)point
               connectedToPort:(DEPortModel *)port
{
  modifierMask = [DEKeyboardHelper filterToSpecialModifiers:modifierMask];

  __block DEPatchLibraryMain *model;

  model = [self.patchLibrary patchForHotkey:hotkey withModifierMask:modifierMask port:port];
  // If we insert JS from a hotkey we also want to set the default template
  // so we special case the insertion here.
  if ([model.libraryInfo.prototype isEqualToString:DEPatchPrototypeJavascript]) {
    [_patchPickerController setInsertionPointForJSPatchInsertion:point];
    [self _insertJavascriptPatchWithInsertionController:_patchPickerController
                                                   main:model
                                                 source:DEPatchInsertionSourceKeyboardShortcut
                               analyticsExtraDataFields:@{}];
    // Make sure to call this so we can trigger our editor. This is called in the usual insertion flow
    [self _showEditorIfRequiredForPatch:model.newUniqueInstance.instance];
    return;
  }

  if (port) {
    __block BOOL portIsInput = NO;

    // For wireless patches, if you are on a port, we want to just insert the right patch, broadcaster or
    // receiver, based on the port you are connected to, not whether you chose the right one to press.

    [self.currentContainer
      findPortIdentifier:port.identifier
               withBlock:^(DEPortModel *innerPort, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                 portIsInput = isInput;
               }];

    if ([model.libraryInfo.prototype isEqualToString:DEPatchPrototypeWirelessBroadcaster] && portIsInput) {
      model = [self.patchLibrary variantPatchForPrototype:DEPatchPrototypeWirelessReceiver
                                             withPortType:port.typeInfo.type
                                        preferPortSubtype:port.typeInfo.subtype];
    } else if ([model.libraryInfo.prototype isEqualToString:DEPatchPrototypeWirelessReceiver] && !portIsInput) {
      model = [self.patchLibrary variantPatchForPrototype:DEPatchPrototypeWirelessBroadcaster
                                             withPortType:port.typeInfo.type
                                        preferPortSubtype:port.typeInfo.subtype];
    }
  }

  // Stop if no model corresponding to hotkey.
  if (!model) {
    return;
  }

  // We only allow inserting normal patches (not layers) via hotkeys.
  if (model.libraryInfo.type != DEPatchTypeNormal) {
    return;
  }

  DELibraryInstance libraryInstance = [model newUniqueInstance];
  [self trackInsertionEventForPatch:libraryInstance.instance
                       patchLibrary:model
                             source:DEPatchInsertionSourceKeyboardShortcut
                    extraDataFields:@{}];

  [_patchEditorView beginInsertionAtPoint:point];

  DESinglePatchInsertionController *const insertionController =
    [[DESinglePatchInsertionController alloc] initWithPatchToInsert:libraryInstance
                                                    connectedToPort:port
                                         connectedToInsertedPortTag:nil
                                                   isSuggestedPatch:NO
                                                replacingIdentifier:DEIdentifierInvalid];
  [self _beginInsertionWithController:insertionController];
  [self _performInsertionWithCurrentInsertionController];
}

/**
 This should be the main method used to perform actual insertion into the document. This method will wrap insertionBlock undo/redo groups
 and perform performance tracking automatically for the insertion. postInsertionCleanupBlock is an optional block that will be called AFTER
 all of the insertion logic has been finalized.
 */
- (void)_performInsertionWithBlock:(void (^)(DEPatchEditorViewController *patchEditor))insertionBlock
                         portModel:(DEPortModel *)portModel
                   insertedPatches:(NSArray<NSNumber *> *)insertedPatches
                     postInsertion:
                       (nullable void (^)(DEPatchEditorViewController *patchEditor))postInsertionCleanupBlock
{
  // Prepare undo/redo state and perf markers
  const int32_t perfMarker = QPLOrigamiStudioModule.INSERT_PATCH;
  QPLMarkerStart(perfMarker, kQPLDefaultInstanceKey);
  [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierInsertInsertionModel];
  // Do actual insertion
  insertionBlock(self);
  // Finish undo state and perform any post insertion operations
  // Mark the insertion as finished on the next runloop after CK has had time to reflow
  [DRunLoopObserver performOnNextRunloop:^{
    QPLMarkerEnd(perfMarker, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);
    // Move overlapping patches over if necessary
    if (portModel) {
      [self.currentContainer
        findPortIdentifier:portModel.identifier
                 withBlock:^(DEPortModel *_Nonnull _, DEPatchInstance *_Nonnull __, BOOL isInput, NSUInteger ___) {
                   // TODO(Stack): Confirm this behavior for multiple insertion
                   for (NSNumber *identifier in insertedPatches) {
                     if (isInput) {
                       [self->_patchEditorView moveOverlappingPatchesBeforePatch:identifier.deIdentifierValue];
                     } else {
                       [self->_patchEditorView moveOverlappingPatchesAfterPatch:identifier.deIdentifierValue];
                     }
                   }
                 }];
    }
    // Always finish our undo grouping
    [self.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierInsertInsertionModel];
    // Give our optional cleanup/post insertion block a chance to run
    DESafeCallBlock(postInsertionCleanupBlock, self);
  }];
}

/**
 This method is the final insertion step for the insertion controller API
 */
- (void)_performInsertionWithCurrentInsertionController
{
  DEPatchInsertionState *const state = [self _insertionStateFromCurrentController];
  id<DEPatchInsertionInterface> insertionInterface = (id<DEPatchInsertionInterface>)self.editorInterface;
  if (!state || !insertionInterface) {
    [self _endInsertion:YES];
    return;
  }
  [self
    _performInsertionWithBlock:^(DEPatchEditorViewController *patchEditor) {
      [patchEditor->_currentInsertionController insertionWillBeCommitted];
      [patchEditor->_currentInsertionController commitInsertionWithState:state insertionInterface:insertionInterface];
      [patchEditor _endInsertionForCurrentController:NO];
    }
    portModel:nil
    insertedPatches:state.insertedPatchIdentifiers
    postInsertion:^(DEPatchEditorViewController *patchEditor) {
      [patchEditor _endInsertion:NO];
    }];
}

/**
 This is a legacy callback that handles both insertion controller for single patches as well as older insertion before insertion controllers.
 TODO: Eventually, this will be cleaned up and all paths will flow through the insertion controller API above
 */
- (void)_insertPatch:(DEPatchLibraryMain *)main
                         atPoint:(CGPoint)point
                 connectedToPort:(DEPortModel *)port
       ignoreExistingConnections:(BOOL)ignoreExistingConnections
  suggestedInsertedPortToConnect:(nullable NSNumber *)suggestedInsertedPortToConnect
                          source:(DEPatchInsertionSource)source
        analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields
{
  DELibraryInstance instance = [main newUniqueInstance];
  // Regardless of API being used, record we're inserting a patch
  [self trackInsertionEventForPatch:instance.instance
                       patchLibrary:main
                             source:source
                    extraDataFields:analyticsExtraDataFields];
  [self _showEditorIfRequiredForPatch:instance.instance];
  // Delegate to our newer API if we have an insertion controller here
  if (_currentInsertionController) {
    [self _performInsertionWithCurrentInsertionController];
    return;
  }

  // Older, legacy API
  [self
    _performInsertionWithBlock:^(DEPatchEditorViewController *patchEditor) {
      DEInsertionModel *insertionModel = [patchEditor _insertionModelAfterInsertingPatch:instance
                                                                 connectedToExistingPort:port
                                                              connectedToInsertedPortTag:suggestedInsertedPortToConnect
                                               preventInsertionBetweenExistingConnection:ignoreExistingConnections
                                                                              atPosition:point];

      // check if Patch Model is Wireless Broadcaster to auto-focus the name
      BOOL isWirelessBroadcaster = [instance.instance isWirelessBroadcaster];
      if (isWirelessBroadcaster) {
        insertionModel =
          [insertionModel insertionModelWithFocus:[DEEditorFocus graphPatchTitle:instance.instance.identifier]];
      }
      // Perform the actual insertion
      [patchEditor.editorInterface insertPatch:instance.instance
                            withInsertionModel:insertionModel
                              priorityRenderer:nil];
    }
                     portModel:port
               insertedPatches:@[ @(instance.instance.identifier) ]
                 postInsertion:nil];

  // We assume the picker was involved, but either way reset our UI state here
  [self _invalidateUIForShowingMetadata:NO];
}

// Called when replacing a patch with another patch from the library.
- (void)_replaceWithPatch:(DEPatchLibraryMain *)main
                   atPoint:(CGPoint)point
           connectedToPort:(DEPortModel *)port
                    source:(DEPatchInsertionSource)source
  analyticsExtraDataFields:(NSDictionary *)analyticsExtraDataFields
{
  NSArray<DEPatchInstance *> *replacedPatchInstances = [NSArray new];
  NSArray<DEPatchInstance *> *newPatchInstances = [NSArray new];
  BOOL brokeAnyConnections = NO;
  DEInsertionModel *insertion =
    [self.editorInterface.currentContainerInsertionModel changeMain:main
                                                         forPatches:self.focus.selectedPatches
                                                         nameLookup:self.modelController.prototypeNameLookup
                                                         portValues:self.portValuesManager.portValues
                                                    replacedPatches:&replacedPatchInstances
                                               outNewPatchInstances:&newPatchInstances
                                                brokeAnyConnections:&brokeAnyConnections];
  if (newPatchInstances.count) {
    // Commit the insertion.
    [self.editor insertInsertionModel:insertion];

    // Analytics logging.
    if (replacedPatchInstances.count ==
        newPatchInstances.count) { // replacedPatches and newPatchInstances should match in size, but just in case...
      for (NSUInteger i = 0; i < replacedPatchInstances.count; i++) {
        DEPatchInstance *oldPatch = replacedPatchInstances[i];
        DEPatchInstance *newPatch = newPatchInstances[i];
        [self trackInsertionEventForPatch:newPatch
                             patchLibrary:main
                                   source:source
                          extraDataFields:analyticsExtraDataFields];
        [DEAnalytics.sharedAnalytics trackEventWithName:DEAnalyticsEvent.PatchReplacedWithPatchFromLibrary
                                               userInfo:@{
                                                 @"patch_replace_from" : oldPatch.prototype,
                                                 @"patch_replace_to" : newPatch.prototype,
                                                 @"patch_replace_broken_connections" : @(brokeAnyConnections),
                                                 @"patch_replace_type" : kAnalyticsReplaceTypePatch
                                               }];
        [[DEFalcoAnalytics sharedAnalytics] logPatchReplacedWithPatchFromLibrary:oldPatch.prototype
                                                                  patchReplaceTo:newPatch.prototype
                                                   patchReplaceBrokenConnections:brokeAnyConnections
                                                                patchReplaceType:kAnalyticsReplaceTypePatch];
      }
    }
  }

  // If any broken connection, show an alert.
  if (brokeAnyConnections) {
    [self.editorInterface showBrokenConnectionsAlert:main.main.type];
  }
}

- (DEInsertionModel *)_insertionModelAfterInsertingPatch:(DELibraryInstance)libraryInstance
                                 connectedToExistingPort:(DEPortModel *)port
                              connectedToInsertedPortTag:(nullable NSNumber *)connectedToInsertedPortTag
               preventInsertionBetweenExistingConnection:(BOOL)preventInsertionBetweenExistingConnection
                                              atPosition:(CGPoint)point
{
  DEInsertionModel *insertionModel = self.editorInterface.currentContainerInsertionModel;
  if (!libraryInstance.instance) {
    return insertionModel;
  }

  // Ensure this patch is positioned at the right point
  libraryInstance.instance = [libraryInstance.instance modelWithPosition:point];

  insertionModel = [insertionModel insertPatchFromLibrary:libraryInstance
                                             patchLibrary:self.patchLibrary
                                  connectedToExistingPort:port
                               connectedToInsertedPortTag:connectedToInsertedPortTag
                preventInsertionBetweenExistingConnection:preventInsertionBetweenExistingConnection
                                     baseStaticPortValues:self.portValuesManager.staticPortValues
                                   wirelessBroadcastState:self.wirelessBroadcastState
                                          parentHierarchy:nil
                                                    focus:insertionModel.focus
                                           mutationSource:DEMutationSourceUnknown
                                               mainLookup:self.modelController.mainLookup];

  // Update the name of wireless broadcasters.
  if ([libraryInstance.instance.prototype isEqualToString:DEPatchPrototypeWirelessBroadcaster]) {
    insertionModel = [insertionModel customNamedBroadcasterForPatch:libraryInstance.instance
                                                         nameLookup:self.modelController.prototypeNameLookup
                                                               port:port];
  }

  return insertionModel;
}

- (void)bounceAndCenterPatchWithId:(DEIdentifier)patchId
{
  [_patchEditorView bounceAndCenterPatchWithIdentifier:patchId];
}

- (void)_trackCancellationOfPatchPicker
{
  if (_shouldLogPatchPickerCancellationEvent) {
    [_patchPickerController trackCancellationOfPickerForAnalytics];
    _hasCurrentPickerSession = NO;
    _shouldLogPatchPickerCancellationEvent = NO;
  }
}

- (void)_endInsertion:(BOOL)cancelled
{
  // This event could be called multiple times so only ensure that we handle cancellation once
  if (_patchEditorView.inserting) {
    [_patchEditorView endInsertion];
    [self _endInsertionForCurrentController:cancelled];
  }
  // If cancelled, we should track this event, and reset our patch picker session state
  // unless we know that this event is being triggered by the picker closing due to insertion
  // and will reopen due to copilot behaviors
  if (cancelled) {
    [self _trackCancellationOfPatchPicker];
  }
  [self _invalidateUIForShowingMetadata:NO];
}

- (void)_cancelInsertionForOutsideEvent
{
  // We consider any change to the container (outside of insertion) to be considered a cancellation
  [self _endInsertion:YES];
  // In this case we also need to explicitly close our patch picker
  [_patchPickerController close];
}

- (void)_resetInsertionStateBeforeOpeningPicker
{
  _shouldLogPatchPickerCancellationEvent = YES;
}

/**
 For copilot, we log a persistent session identifier over the course of automatically re-opening the picker.
 This may be nil if the picker is invoked as a layer picker, and we need to ensure it's set if we ever switch to patches
 */
- (void)_beginNewPatchPickerSessionForAnalyticsIfNeeded
{
  if (!_hasCurrentPickerSession) {
    _hasCurrentPickerSession = YES;
    [_patchPickerController startNewPatchPickerSession];
  }
}

#pragma mark - Insertion Controller API

- (void)_beginInsertionWithController:(id<DEPatchInsertionController>)controller
{
  DEReportWarningIf(_currentInsertionController != nil && _patchEditorView.inserting == NO,
                    @"View was not inserting but we have an insertion controller.");
  // Ending insertion will reset this value but it's possible that we end insertion and begin
  // a new insertion when switching between picker sections, so we need to keep this value.
  CGPoint mouseInsertionPoint = _patchEditorView.insertionPoint;
  if (_currentInsertionController) {
    // This is considered a cancellation as another insertion event took precedence
    [self _endInsertion:YES];
    _currentInsertionController = nil;
  }
  [controller prepareForInsertionWithPatchEditorInterface:self];
  _currentInsertionController = controller;
  _currentInsertionControllerForUI =
    DESafeCastToProtocol(_currentInsertionController, DEPatchInsertionControllerProvidesView);
  // Depending on how this call was made, we may or may not already be inserting.
  // It's important that we call this to ensure our view state is ready for custom insertion views
  // but the method asserts if called twice (it should, we don't need to do this logic more than once)
  if (!_patchEditorView.inserting) {
    // Ask the controller how it wants to position the inserted patches/views
    const CGPoint insertionPoint = (controller.insertionPosition == DEPatchInsertionPositionAtMousePosition)
      ? mouseInsertionPoint
      : _patchEditorView.centerInsertionPoint;
    [_patchEditorView beginInsertionAtPoint:insertionPoint];
  }
  [self _updateInsertionStateFromCurrentController];
}

- (nullable DEPatchInsertionState *)_insertionStateFromCurrentController
{
  return [_currentInsertionController currentInsertionState:self insertionPosition:_patchEditorView.insertionPoint];
}

- (void)_updateInsertionStateFromCurrentController
{
  // Apply the insertion state to our views only when there is a model to preview.
  DEPatchInsertionState *const currentState = [self _insertionStateFromCurrentController];
  if (!currentState) {
    return;
  }
  // If we have autolayout enabled, we actually need to insert and then insert again after layout
  // but in this case we'll delay doing additional processing (like sizing/positioning custom views)
  // until the layout pass has completed successfully
  _patchEditorView.insertionPatchIDs = currentState.insertedPatchIdentifiers;
  _patchEditorView.insertedPatchesAreHidden = YES;

  // Update the wireless broadcast state BEFORE setting currentContainer.
  // This is necessary because setCurrentContainer may trigger layout which needs
  // the updated wireless state to correctly display broadcaster names on receivers.
  DEWirelessBroadcastState *updatedWirelessState =
    [self.editor wirelessBroadcastStateForCurrentContainer:currentState.insertionModel.patch];
  if (updatedWirelessState) {
    _patchEditorView.wirelessBroadcastState = updatedWirelessState;
  }

  _patchEditorView.currentContainer = currentState.insertionModel.patch;
  if (currentState.autolayoutInsertedPatches) {
    // For now, hide the patches so we don't show them until AFTER layout
    // Delay processing in this case
    auto __weak weakSelf = self;
    [DRunLoopObserver performOnNextRunloop:^{
      if (const auto strongSelf = weakSelf) {
        DEInsertionModel *newInsertionModel =
          [strongSelf->_patchEditorView insertionModelForAutoLayout:currentState.insertionModel
                                                          selection:currentState.insertedPatchIdentifiers];
        strongSelf->_patchEditorView.currentContainer = (newInsertionModel ?: currentState.insertionModel).patch;
        [strongSelf _updateViewInsertionStateForCurrentState:currentState forceLayout:YES];
        strongSelf->_patchEditorView.insertedPatchesAreHidden = NO;
      }
    }];
  } else {
    _patchEditorView.insertedPatchesAreHidden = NO;
    [self _updateViewInsertionStateForCurrentState:currentState forceLayout:NO];
  }
}

- (void)_updateViewInsertionStateForCurrentState:(DEPatchInsertionState *)currentState forceLayout:(BOOL)forceLayout
{
  _patchEditorView.insertionPatchIsSuggested = currentState.isSuggestedPatch;
  // If our insertion controller provides a view, then we need to also update that
  if (_currentInsertionControllerForUI) {
    NSView *const insertionView = _currentInsertionControllerForUI.insertionView;
    // Ask the insertion controller what size this view should be for the patches being inserted
    CGSize updatedViewSize = [_currentInsertionControllerForUI
      insertionViewSizeForInsertedPatchesBoundingRect:_patchEditorView.boundingRectOfInsertionPatches];
    // If this is our first layout pass our our frame doesn't match the size the insertion controller told us
    // then we should always tell the view to layout the insertion view
    const BOOL viewChanged = _patchEditorView.customInsertionView != insertionView;
    const BOOL sizeChanged = !CGSizeEqualToSize(insertionView.bounds.size, updatedViewSize);
    const BOOL needsLayout = forceLayout || (viewChanged || sizeChanged);
    // Provide this view to our patch editor view so it can be inserted if needed
    _patchEditorView.customInsertionView = insertionView;
    if (needsLayout) {
      CGPoint additionalOffset =
        [_currentInsertionControllerForUI additionalPatchInsetsForCustomViewSize:updatedViewSize];
      // TODO(Stack): I think animated frame changes would be nice here, maybe optionally from the insertion controller
      const BOOL centerInsertionView =
        _currentInsertionController.insertionPosition == DEPatchInsertionPositionCentered;
      // We always center horizontally so inserting multiple patches will be aligned with the center of the popover
      [_patchEditorView layoutCustomInsertionViewWithSize:updatedViewSize
                                       centerHorizontally:YES
                                               vertically:centerInsertionView
                                    additionalPatchOffset:additionalOffset];
    }
  }
}

- (void)_endInsertionForCurrentController:(BOOL)cancelled
{
  if (cancelled) {
    [_currentInsertionController insertionWasCancelled];
  }
  [_currentInsertionController insertionFinished];
  _currentInsertionController = nil;
}

#pragma mark - Replacement

- (IBAction)replaceWithPatch:(id)sender
{
  if (self.focus.selectedPatches.count != 1) {
    return;
  }
  DEPatchInstance *patch =
    [self.currentContainer findPatchWithIdentifier:self.focus.selectedPatches.firstObject.deIdentifierValue];
  [self showPatchPickerForReplacement:patch];
}

#pragma mark - DEPatchPickerControllerDelegate

- (void)patchPickerControllerSwitchedToTab:(DEPatchPickerType)tab
{
  // Clean up insertion state, but this isn't a cancellation
  [self _endInsertion:NO];
}

- (void)patchPickerControllerSwitchedToPatches:(id<DEInsertionControllerInterface>)controller atPoint:(CGPoint)point
{
  // Ensure we have a current patch picker session for analytics
  [self _beginNewPatchPickerSessionForAnalyticsIfNeeded];
  // Keep track of our focus during insertion so we know where to position patches
  // that are being inserted even if our focus changes during the insertion operation
  _insertionFocus = self.focus;

  [self _beginInsertionAtPoint:point];
}

- (CGPoint)patchPickerControllerSwitchedToPatches:(id<DEInsertionControllerInterface>)controller
                                  relativeToFrame:(CGRect)frame
{
  CGPoint bottomOfViewPoint =
    CGPointMake(frame.origin.x + (frame.size.width / 2), frame.origin.y - kDEPatchEditorViewPatchFromFrameBottomOffset);
  CGPoint point = [_patchEditorView convertGlobalPositionForInsertion:bottomOfViewPoint];

  [self patchPickerControllerSwitchedToPatches:controller atPoint:point];

  return point;
}

- (void)patchPickerControllerCancelled:(id<DEInsertionControllerInterface>)controller
{
  [self _endInsertion:YES];
}

- (void)patchPickerControllerDidInsertNonPatch
{
  // We should ensure we aren't inserting here and if not
  // we should consider this a cancellation event
  if (!_patchEditorView.inserting) {
    [self _trackCancellationOfPatchPicker];
  }
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)controller
                     didPickMain:(DEPatchLibraryMain *)main
  suggestedInsertedPortToConnect:(nullable NSNumber *)suggestedInsertedPortToConnect
                          action:(DEPatchPickerAction)action
        analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields
{
  if (_patchEditorView.inserting) {
    // If we insert a patch during this picker being open, we never want to consider this a cancel event
    // even though some code will be called to indicate as such due to how the patch picker intercepts closing events.
    _shouldLogPatchPickerCancellationEvent = NO;

    if (action == DEPatchPickerActionInsert) {
      [self _insertPatch:main
                               atPoint:controller.insertionPoint
                       connectedToPort:controller.portToConnectTo
             ignoreExistingConnections:_preventInsertionBetweenExistingConnections
        suggestedInsertedPortToConnect:suggestedInsertedPortToConnect
                                source:DEPatchInsertionSourcePopover
              analyticsExtraDataFields:analyticsExtraDataFields];
    } else if (action == DEPatchPickerActionReplace) {
      [self _replaceWithPatch:main
                         atPoint:controller.insertionPoint
                 connectedToPort:controller.portToConnectTo
                          source:DEPatchInsertionSourcePopover
        analyticsExtraDataFields:analyticsExtraDataFields];
    }
  }
}

- (void)patchPickerControllerShouldCommitCurrentInsertionState:(id<DEInsertionControllerInterface>)controller
{
  [self _performInsertionWithCurrentInsertionController];
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)controller
     didChooseDeleteComponent:(DEPatchLibraryMain *)main
             withSuccessBlock:(void (^)())onSuccess
{
  if (main.libraryInfo.name.length == 0) {
    return;
  }

  DEComponentAndValues *componentAndValues = DESafeCastToClass(main.main, DEComponentAndValues);
  if (componentAndValues == nil) {
    DEReportMustFix(
      @"The main should not be nil, and it should either be an instance of DEComponent or DEComponentAndValues: %@",
      main);
    return;
  }

  DEComponent *component = componentAndValues.component;
  NSSet<DEComponent *> *components = [NSSet setWithObject:component];

  [self.editorInterface deleteMainComponents:components
                            withConfirmation:YES
                       withConfirmationBlock:onSuccess
                            priorityRenderer:nil];
}

- (void)patchPickerControllerInsertDefaultTemplateScript:(id<DEInsertionControllerInterface>)controller
                                            selectedMain:(DEPatchLibraryMain *)main
                                analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields
{
  [self _insertJavascriptPatchWithInsertionController:controller
                                                 main:main
                                               source:DEPatchInsertionSourcePopover
                             analyticsExtraDataFields:analyticsExtraDataFields];
}

- (void)_insertJavascriptPatchWithInsertionController:(id<DEInsertionControllerInterface>)controller
                                                 main:(DEPatchLibraryMain *)main
                                               source:(DEPatchInsertionSource)source
                             analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields
{
  [self _endInsertion:NO];
  NSURL *scriptFileURL = [DEScriptTemplate scriptFileURL];
  if (scriptFileURL == nil) {
    return;
  }
  // Make sure we log that this patch was inserted
  DEPatchInstance *const instance = main.newUniqueInstance.instance;
  [self trackInsertionEventForPatch:instance patchLibrary:main source:source extraDataFields:@{}];
  [self.editorInterface addResourcesFromFiles:@[ scriptFileURL.path ]
                                         live:NO
                               resourceSource:DEResourceSource::Template
                          asPatchAtGraphPoint:controller.insertionPoint];
  [self _showEditorIfRequiredForPatch:instance];
}

- (void)patchPickerControllerDeselectedMain:(id<DEInsertionControllerInterface>)controller
{
  if (DESinglePatchInsertionController *const existingController =
        DESafeCastToClass(_currentInsertionController, DESinglePatchInsertionController)) {
    [existingController stopPreviewingInsertion];
  }
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)controller
             changedSelectedMain:(DEPatchLibraryMain *)main
               isPatchSuggestion:(BOOL)isPatchSuggestion
                     isReplacing:(BOOL)isReplacing
  suggestedInsertedPortToConnect:(nullable NSNumber *)suggestedInsertedPortToConnect
{
  DELibraryInstance libraryInstance = [main newUniqueInstance];
  // We may not always reset this ivar, so make sure we only use it when needed
  const DEIdentifier replacingIdentifier = isReplacing ? _replacingPatchIdentifier : DEIdentifierInvalid;
  // If we don't have a main here, it could mean we switched tabs.
  // In this case we should be sure to cancel our current controller
  if (!main) {
    [self _endInsertionForCurrentController:YES];
    return;
  }
  // If we have an existing single patch insertion controller, we can just update certain properties
  if (DESinglePatchInsertionController *const existingController =
        DESafeCastToClass(_currentInsertionController, DESinglePatchInsertionController)) {
    [existingController updateInsertionLibraryInstance:libraryInstance
                            connectedToInsertedPortTag:suggestedInsertedPortToConnect
                                      isSuggestedPatch:isPatchSuggestion
                                   replacingIdentifier:replacingIdentifier];
  } else {
    // Start a new insertion
    DESinglePatchInsertionController *const insertionController =
      [[DESinglePatchInsertionController alloc] initWithPatchToInsert:libraryInstance
                                                      connectedToPort:controller.portToConnectTo
                                           connectedToInsertedPortTag:suggestedInsertedPortToConnect
                                                     isSuggestedPatch:isPatchSuggestion
                                                  replacingIdentifier:replacingIdentifier];
    [self _beginInsertionWithController:insertionController];
  }
}

#pragma mark - DEInsertionControllerAdditionalSectionDelegate

- (void)insertionController:(id<DEInsertionControllerInterface>)controller
  didUpdateSelectionStateForAdditionalSection:(id<DEPatchPickerSectionSelectionState>)selectionState
{
  // Find the right insertion controller to handle this selection state.
  // There may be cases where selection state maps to the same insertion controller but from different picker sections.
  id<DEPatchInsertionController> newInsertionController = DEPatchInsertionControllerForSelectionState(selectionState);
  if (!newInsertionController) {
    [self _endInsertion:YES];
    return;
  }
  // If we have an existing controller AND it's the same expected type then we can reuse
  if (_currentInsertionController && [_currentInsertionController isKindOfClass:newInsertionController.class]) {
    [_currentInsertionController updateSelectionState:selectionState];
  } else {
    // Start a new insertion for this controller
    [self _beginInsertionWithController:newInsertionController];
    [newInsertionController updateSelectionState:selectionState];
  }
}

#pragma mark - Comments

- (void)addCommentPatchInRect:(CGRect)contentCoordRect
{
  [self addCommentPatchInRect:contentCoordRect commentTitle:nil];
}

- (void)addCommentPatchInRect:(CGRect)contentCoordRect commentTitle:(NSString *)title
{
  DEInsertionModel *const current = self.editorInterface.currentContainerInsertionModel;
  id<DEMainLookup> mainLookup = self.modelController.mainLookup;
  if (!current || !mainLookup) {
    return;
  }
  DEInsertionModel *const commentInsertion = [current insertCommentAroundContentRect:contentCoordRect
                                                                               title:title
                                                                        patchLibrary:self.patchLibrary
                                                                          mainLookup:mainLookup];
  DEPatchInstance *const comment = [commentInsertion.patch.patchGraph.patches
    de_firstObjectPassingTest:^BOOL(DEPatchInstance *patch, NSUInteger idx, BOOL *stop) {
      return [current.patch.patchGraph findPatchWithIdentifier:patch.identifier] == nil;
    }];
  if (!comment) {
    return;
  }
  [self.editor insertInsertionModel:commentInsertion];
  // We also want to log that we inserted a comment patch here to get accurate usage of comments
  // TODO: Maybe patch_inserted should be logged when we diff the insertion model but for now
  // we want to fix logging for comments specifically so doing that first.
  [self trackInsertionEventForPatch:comment
                       patchLibrary:[self.patchLibrary defaultMainForPrototype:DEPatchPrototypeComment]
                             source:DEPatchInsertionSourceToolbarMenu
                    extraDataFields:@{}];
}

#pragma mark - Wireless

- (void)wirelessReceiver:(DEIdentifier)receiverId
  shouldConnectToGlobalBroadcasterWithType:(DETypeInfo *)broadcasterTypeInfo
                                   andName:(NSString *)broadcasterName
{
  DEPatchInstance *receiver = [self.currentContainer findPatchWithIdentifier:receiverId];
  if (!receiver) {
    DEReportMustFix(
      @"Requested to connect receiver %llu to broadcaster, but receiver does not exist in currentContainer.",
      receiverId);
    return;
  }

  DEInsertionModel *im = self.editorInterface.currentContainerInsertionModel;
  im = [im modelWithWirelessReceiver:receiverId
    connectedToGlobalBroadcasterWithType:broadcasterTypeInfo
                                 andName:broadcasterName
                        withPatchLibrary:self.patchLibrary
                    andPortValuesManager:self.portValuesManager
                             composition:self.modelController.composition];
  [self.editor insertInsertionModel:im];
}

// Method to remove any incoming connections from a global wireless receiver and display it as "None".
- (void)globalWirelessReceiverRemoveConnection:(DEIdentifier)patchIdentifier
{
  if (![self.currentContainer findPatchWithIdentifier:patchIdentifier]) {
    DEReportMustFix(
      @"Requested to remove connection from receiver %llu, but receiver does not exist in currentContainer.",
      patchIdentifier);
    return;
  }
  [self.editor insertInsertionModel:[self.editorInterface.currentContainerInsertionModel
                                      modelByUnlinkingGlobalWirelessReceiver:patchIdentifier
                                                                 composition:self.modelController.composition]];
}

- (void)wirelessReceiver:(DEIdentifier)receiverId shouldConnectToBroadcaster:(DEIdentifier)broadcasterId
{
  DEInsertionModel *const insertionModel =
    [self.editorInterface.currentContainerInsertionModel modelWithWirelessReceiver:receiverId
                                                       connectedToLocalBroadcaster:broadcasterId
                                                                      patchLibrary:self.patchLibrary
                                                                       composition:self.modelController.composition];
  if (!insertionModel) {
    DEReportMustFix(
      @"Requested to connect receiver %llu to broadcaster %llu, but one of them does not exist in currentContainer.",
      receiverId,
      broadcasterId);
    return;
  }
  [self.editor insertInsertionModel:insertionModel];
}

#pragma mark - DESplitItemViewObserver

- (void)splitViewItem:(DESplitViewItem *)item collapsedChanged:(BOOL)collapsed
{
  DSetterReturnIfSameValue(_collapsed, collapsed);

  _collapsed = collapsed;
}

#pragma mark - DEFloatingViewerContainer

- (CGRect)floatingViewerBoundsForFloatingViewerContainerBounds:(CGRect)bounds
{
  // Account for banners being displayed at the top of our UI and here, also account for our top navigation bar
  return CGRect {
    .origin = bounds.origin,
    .size =
      CGSize {
        .width = bounds.size.width,
        .height =
          bounds.size.height - self.bannerViewController.calculatedBannerHeight - _navigationBarView.bounds.size.height,
      },
  };
}

#pragma mark - DEPatchEditorConnectionDelegate

- (void)replaceExistingConnectionForDraggingTarget:(DEConnectionDraggingTarget *)target
{
  // We need to create a normal connection
  [self.editor insertInsertionModel:[self.editorInterface.currentContainerInsertionModel
                                      addConnectionToPort:target.singleSelectionPort
                                                 fromPort:_draggedPortIdentifier]];
  [DEConnectionAnalytics trackCreationOfConnectionWithSource:DEConnectionCreationSourceDrag];
}

- (void)createLogicPatchForDraggingTarget:(DEConnectionDraggingTarget *)target withPrototypeKey:(NSString *)key
{
  // first find the existing connection
  DEConnectionModel *existingConnection = [self.currentContainer findConnectionToInputPort:target.singleSelectionPort];

  // Add new insertion model
  [self.editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierLogicInsertion];
  [self.editor insertInsertionModel:[self.editorInterface.currentContainerInsertionModel
                                      addLogicPatchConnectionsForTarget:target
                                                       withPrototypeKey:key
                                                       currentContainer:self.currentContainer
                                                            draggedPort:_draggedPortIdentifier
                                                           patchLibrary:self.patchLibrary
                                                      connectionManager:self.editorInterface.connectionManager
                                                             mainLookup:self.modelController.mainLookup]];
  [DEConnectionAnalytics trackCreationOfConnectionWithSource:DEConnectionCreationSourceDrag];

  // now run the push over logic from the existingConnection's fromPatch
  // we need to wait for the patch to appear in the patch editor before trying to push over
  // @TODO: once logic is not view dependent, move this to work with insertionModel instead
  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    if (const auto strongSelf = weakSelf) {
      [strongSelf->_patchEditorView moveOverlappingPatchesAfterPatch:existingConnection.fromPatch];
      [strongSelf.editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierLogicInsertion];
    }
  });

  // Set boolean value to confirm that patch was successfully inserted
  _createdLogicPatch = YES;
}

- (DEEditorSurfaceType)surfaceType
{
  return DEEditorSurfaceTypePatch;
}

#pragma mark - DEPatchEditorInsertionInterface

- (nullable DEInsertionModel *)currentContainerInsertionModel
{
  return self.editorInterface.currentContainerInsertionModel;
}

- (nullable DEPatchEditorInsertionContext *)insertionContext
{
  DEEditorFocus *focus = self.focus;
  DEModelController *modelController = self.modelController;
  DEWirelessBroadcastState *wirelessBroadcastState = self.wirelessBroadcastState;
  if (!focus || !modelController || !wirelessBroadcastState) {
    return nil;
  }
  return [[DEPatchEditorInsertionContext alloc] initWithFocus:focus
                                              modelController:modelController
                                                 patchLibrary:self.patchLibrary
                                            portValuesManager:self.portValuesManager
                                       wirelessBroadcastState:wirelessBroadcastState
                    preventInsertionBetweenExistingConnection:_preventInsertionBetweenExistingConnections];
}

- (void)updateInsertionModel
{
  [self _updateInsertionStateFromCurrentController];
}

- (NSDictionary<NSNumber *, NSValue *> *)positionsOfInsertedPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiers
{
  return [_patchEditorView positionsOfPatchesWithIdentifiers:identifiers];
}

#pragma mark -

// Graph handles drawing tools by inserting default layer insetad
- (void)canvasDrawingToolSelected:(DECanvasDrawingToolbarItem *)item
{
  NSString *prototype = item.layerPrototype;
  // Try loading from the the patch library first.
  DEPatchLibraryMain *model = [self.patchLibrary defaultMainForPrototype:prototype];

  if (!model) {
    DEReportMustFix(@"Unable to find patch for prototype %@", prototype);
    return;
  }

  [self.editorInterface insertFromLibrary:model source:DEPatchInsertionSourceToolbarMenu analyticsExtraDataFields:@{}];
}

- (NSUInteger)presentAlertToUpdateGlobalVariablesWithMessageText:(NSString *)messageText
                                              andInformativeText:(NSString *)informativeText
{
  NSAlert *alert = [NSAlert new];

  alert.messageText = messageText;
  alert.informativeText = informativeText;

  NSString *changeButtonTitle = NSLocalizedString(@"Disconnect", nil);
  NSString *updateButtonTitle = NSLocalizedString(@"Update", nil);
  NSString *cancelButtonTitle = NSLocalizedString(@"Cancel", nil);

  [alert addButtonWithTitle:updateButtonTitle];
  [alert addButtonWithTitle:changeButtonTitle];
  [alert addButtonWithTitle:cancelButtonTitle];
  NSModalResponse response = [alert runModal];
  switch (response) {
    case NSAlertFirstButtonReturn: {
      return 1;
    }
    case NSAlertSecondButtonReturn: {
      return 2;
    }
    case NSAlertThirdButtonReturn: {
      return 3;
    }
    default: {
      return 3;
    }
  }
}

- (void)setInvertedZoomDirection:(BOOL)invertedZoomDirection
{
  DSetterReturnIfSameValue(_invertedZoomDirection, invertedZoomDirection);

  _invertedZoomDirection = invertedZoomDirection;

  _patchEditorView.invertedZoomDirection = invertedZoomDirection;
}

@end
