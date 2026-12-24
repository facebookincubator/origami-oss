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

#import "DEPatchEditorView.h"
#import "DEPatchEditorView+AutoLayout.h"

#import <map>

#import <Carbon/Carbon.h>
#import <Common/DPlatformDefines.h>
#import <Common/DPlatformFileTypes.h>
#import <Common/DRCursor.h>
#import <ComponentInfoLib/DEJavascriptPatchRequestManager.h>
#import <ComponentLibraryPublishingModel/DEComponentPublishingSystemInfoModel.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DEView/DEPassthroughView.h>
#import <DesktopUIUtils/NSArray+DESelection.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEAppAppearance.h>
#import <EditorLib/DEAutocompleteValueViewController.h>
#import <EditorLib/DEAutocompleteVectorValueViewController.h>
#import <EditorLib/DECommentMembership.h>
#import <EditorLib/DECommentPatchViewLayout.h>
#import <EditorLib/DEContainerPatchLayouts.h>
#import <EditorLib/DEDefaultPatchViewLayout.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEExtendedPortValueViewController.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInsertionModel+WirelessMutations.h>
#import <EditorLib/DEInspectorLayerIDUtils.h>
#import <EditorLib/DELayerToPatchesStateManager.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPanGestureRecognizer.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPatchGraphRightClickGestureRecognizer.h>
#import <EditorLib/DEPatchLayoutManager.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+MutationsWithLibrary.h>
#import <EditorLib/DEPatchSearchController.h>
#import <EditorLib/DEPatchTypeVarianceManager.h>
#import <EditorLib/DEPatchView+Utils.h>
#import <EditorLib/DEPatchViewLayout.h>
#import <EditorLib/DEPatchViewLayout+Utils.h>
#import <EditorLib/DEPortValueComponentResponder.h>
#import <EditorLib/DEPortValueViewController.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEPortViewLayout.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DEStyle.h>
#import <EditorLib/DESystemLookup.h>
#import <EditorLib/DETextFieldValueViewController.h>
#import <EditorLib/DEValueInspectorPopoverController.h>
#import <EditorLib/DEVecValueViewController.h>
#import <EditorLib/NSViewController+DEAnalytics.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DEComponentIndexPath.h>
#import <EditorUtils/DEConnectionDraggingTarget.h>
#import <EditorUtils/DEGestureUtils.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEUndoManager.h>
#import <EngineBridge/DEEngineValueObserverContext.h>
#import <Log/DLog.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComposition.h>
#import <Model/DEComposition+GlobalVariables.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEConnectionModel.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEInstanceDiff.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchGraphSearchQuery.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceSource.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValueFormatter.h>
#import <Model/DEWirelessBroadcastState.h>
#import <Model/DEWirelessReceiverOrigin.h>
#import <Model/DIdentifierMutableDictionary.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <OrigamiStyles/DEColor.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <DiamondPreferences/DEPreferencesObserver.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Utils/CGGeometry+DAdditions.h>
#import <Utils/DEEditorData.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DPair.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <Utils/NSString+DAdditions.h>
#import <Utils/NSTimer+DEWeakTarget.h>
#import <ViewUtils/DEAnimatedOutlineView.h>
#import <ViewUtils/DEDoubleClickGestureRecognizer.h>
#import <ViewUtils/DEInfiniteClipView.h>
#import <ViewUtils/DELoggablePanGestureRecognizer.h>
#import <ViewUtils/DEMiddleClickDraggingGestureRecognizer.h>
#import <ViewUtils/DEPopover.h>
#import <ViewUtils/DEScrollView.h>
#import <ViewUtils/DESimpleMouseDownGestureRecognizer.h>
#import <ViewUtils/DESpaceDraggingGestureRecognizer.h>
#import <ViewUtils/NSMenu+DelayedPopUp.h>
#import <ViewUtils/NSView+BackingScaleFactor.h>
#import <diamond/foundation/builtins.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Map.h>
#import <folly/container/F14Set.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DEAllConnectionsView.h"
#import "DECommentPatchView.h"
#import "DEConnectionDraggingGestureRecognizer.h"
#import "DEDefaultPatchView.h"
#import "DEGraphComponentLayoutQueries.h"
#import "DEGraphComponentResponder.h"
#import "DEJavascriptPatchView.h"
#import "DEMediaPatchView.h"
#import "DEPatchConnectionContextMenu.h"
#import "DEPatchContextMenu.h"
#import "DEPatchContextMenuManager.h"
#import "DEPatchEditorConnectionInterface.h"
#import "DEPatchEditorScrollState.h"
#import "DEPatchEditorViewController.h"
#import "DEPatchEditorViewInterface.h"
#import "DEPatchGraphAppearance.h"
#import "DEPatchObserver.h"
#import "DEPatchView.h"
#import "DEWirelessBroadcasterPatchView.h"
#import "DEWirelessReceiverPatchView.h"

#if 0
#define LOG_EVENT() DLogDebug(@"%@ %s", self.class, sel_getName(_cmd))
#else
#define LOG_EVENT()
#endif

#if 0
#define LOG_GESTURE_EVENT() DLogDebug(@"%@ %s %@", self.class, sel_getName(_cmd), DEGestureStateName(gesture.state))
#else
#define LOG_GESTURE_EVENT()
#endif

typedef NS_ENUM(NSUInteger, DEEditorViewAutoScrollMode) {
  DEEditorViewAutoScrollModeDefault,
  DEEditorViewAutoScrollModeDraggingPatches,
  DEEditorViewAutoScrollModeMakingConnection,
};

static CGFloat rectArea(CGRect rect)
{
  return rect.size.width * rect.size.height;
}

static CGRect rectDividedByMagnification(CGRect rect, CGFloat magnification)
{
  return CGRectMake(rect.origin.x / magnification,
                    rect.origin.y / magnification,
                    rect.size.width / magnification,
                    rect.size.height / magnification);
}

static BOOL canBeginDraggingPatches(CGPoint a, CGPoint b, BOOL optionDown)
{
  // Allow a tiny threshold for normal drag but a larger one for option dragging.
  const CGFloat tolerance = optionDown ? 1.5 : .75;
  return CGPointDistance(a, b) > tolerance;
}

@interface DEPatchEditorView () <NSTextFieldDelegate,
                                 DEPatchContextMenuDelegate,
                                 DEModelObserver,
                                 DEPatchViewDelegate,
                                 DEPatchSearchControllerDelegate,
                                 DEPatchConnectionContextMenuDelegate,
                                 NSGestureRecognizerDelegate,
                                 NSWindowDelegate,
                                 DEPatchViewLayoutDelegate,
                                 DEPortValueObserver,
                                 DEPreferencesObserver,
                                 DEPortValueComponentResponder,
                                 DEAppAppearanceObserver,
                                 DEJavascriptPatchRequestManagerDelegate>

@property (nonatomic, readonly, weak) DEModelController *modelController;
@property (nonatomic, readonly, strong) DEResourceManager *resourceManager;
@property (nonatomic, readonly, strong) DEValueFormatter *valueFormatter;
@property (nonatomic, readonly, strong) DEPatchLibrary *patchLibrary;
@property (nonatomic, readonly, copy) NSSet<NSNumber *> *connectedPorts;
@property (nonatomic, assign) BOOL userInitiatedScrollViewBoundsChange;
@property (nonatomic, assign) BOOL needToRepositionValueInspector;
@property (nonatomic, assign) BOOL changingFullscreenMode;
@end

@implementation DEPatchEditorView {
  DEView *_patchesView;
  DEAllConnectionsView *_overlayConnectionsView;
  DEPassthroughView *_overlayView;

  // Value inspector popovers/windows
  // Key: input port ID for single value inspectors, output port ID for loop popovers
  NSMutableDictionary<NSNumber *, DEValueInspectorViewController *> *_detachedValueInspectors;
  DEIdentifier _changedPatchId;
  NSMutableDictionary<NSNumber *, NSNumber *> *_changedPortIdsByTag;
  DEValueInspectorPopoverController *_valuePopoverController;
  CGRect _valueInspectorFocusRect;

  // Drag moving
  BOOL _isDragMoving;
  CGPoint _dragMovingOrigin; // Origin of start of patch drag in document view coords
  CGPoint _dragMovingDelta;
  std::map<DEIdentifier, CGPoint> _dragMovingPatchPositions;
  BOOL _shouldDragInsert;

  // Drag selection
  BOOL _isDragSelecting;
  BOOL _isShiftDragSelecting;
  BOOL _isCommandDragSelecting;
  BOOL _zPressedOnMouseDown;
  NSArray *_selectedPatchesBeforeDrag;
  CGPoint _dragSelectionOrigin;
  CGPoint _dragSelectionExtent;
  DEView *_dragSelectionView;
  DEView *_insertionTargetView;
  DEAnimatedOutlineView *_insertionOutlineView;

  // Canvas dragging
  BOOL _spaceDragging;
  CGPoint _spaceDraggingBeginScrollPoint;
  CGPoint _spaceDraggingBeginPoint;

  // ScrollViews
  CGRect _contentWindow;
  DEScrollView *_scrollView;
  NSTimer *_autoscrollTimer;
  DEEditorViewAutoScrollMode _autoscrollMode;
  BOOL _isAutoscrolling;
  DEPatchEditorScrollState *_stateToRestore;
  BOOL _canOptimizeLayoutDuringInsertion;

  BOOL _forceTouchDown;

  NSMutableSet<NSNumber *> *_patchesToBounce;

  // Pending "Output to Loop Builder" action waiting for loop values
  DEIdentifier _pendingLoopBuilderPortID;
  DEPatchInstance *_pendingLoopBuilderPatch;

  __weak id<DEPatchEditorViewInterface> _controller;
  __weak id<DEPatchEditorConnectionInterface> _connectionController;

  // Native Patch View dragging input "tool tip" view
  DEView *_patchEditingPortCountBackground;
  NSTextField *_patchEditingPortCountField;

  DEPatchContextMenuManager *_menuManager;
  DEPortValuesManager *_portValuesManager;

  CGFloat _magnificationGestureStart;

  // extended values view
  DEPortValueViewController *_focusedPortValueViewController;

  // From DENativePatchEditorView below
  DIdentifierMutableDictionary<DEPatchViewLayout __kindof *> *_patchLayouts;
  DIdentifierMutableDictionary<DEPatchView *> *_patchViews;

  // Keep track of the port positions (in OUR coordinate space)
  std::unordered_map<DEIdentifier, CGPoint> _portPositions;

  NSMutableDictionary<NSNumber *, DEPatchEditorScrollState *> *_scrollStatesByIdentifier;

  /// Constant. The size of the grid patches snap to.
  CGSize _gridSize;
  /// The size of the enclosing Scroll View. Updated if needed on @c layout.
  CGSize _scrollViewSize;

  /// The union of all the patch view frames, in OUR coordinate space. Updated if needed on @c layout
  CGRect _currentBoundingRect;

  CGPoint _contentOrigin;
  CGSize _contentSize;

  BOOL _needsPatchPropertiesUpdate;

  BOOL _patchEditorNeedsRecenter;
  BOOL _patchEditorNeedsBoundsUpdate;
  BOOL _needsBoundingRectUpdate;

  NSHashTable<id<DEPortPositionObserver>> *_positionObservers;
  DEPatchView *_currentConnectionHitPatch;

  // For each comment patch, an entry from its size port id to the id of the comment patch
  std::unordered_map<DEIdentifier, DEIdentifier> _commentSizePortIdToCommentId;

  // Patch graph search
  DEPatchSearchController *_patchSearchController;

  NSArray<NSNumber *> *_observedPatchIdentifiers;
}

- (instancetype)initWithViewInterface:(id<DEPatchEditorViewInterface>)viewInterface
                      editorInterface:(id<DEEditorControllerInterface>)editorInterface
                  connectionInterface:(id<DEPatchEditorConnectionInterface>)connectionInterface
                      resourceManager:(DEResourceManager *)resourceManager
                       valueFormatter:(DEValueFormatter *)valueFormatter
                         patchLibrary:(DEPatchLibrary *)patchLibrary
                    portValuesManager:(DEPortValuesManager *)portValuesManager
{
  self = [super initWithFrame:CGRectZero];
  if (!self) {
    return nil;
  }

  _changedPatchId = 0;
  _changedPortIdsByTag = [NSMutableDictionary new];
  _detachedValueInspectors = [NSMutableDictionary new];
  _controller = viewInterface;
  _editorInterface = editorInterface;
  _modelController = editorInterface.modelController;
  _connectionController = connectionInterface;

  _resourceManager = resourceManager;
  _valueFormatter = valueFormatter;
  _patchLibrary = patchLibrary;
  _portValuesManager = portValuesManager;
  _patchesToBounce = [NSMutableSet new];

  self.wantsLayer = YES;
  self.wantsCursorUpdateEvents = YES;
  _needToRepositionValueInspector = NO;

  _scrollView = [[DEScrollView alloc] initWithFrame:CGRectZero];
  _scrollView.drawsBackground = NO;
  _scrollView.usesPredominantAxisScrolling = NO;
  _scrollView.hasHorizontalScroller = YES;
  _scrollView.hasVerticalScroller = YES;
  _scrollView.allowsMagnification = YES;
  _scrollView.minMagnification = [DEStyle patchGraphMinZoom];
  _scrollView.maxMagnification = [DEStyle patchGraphMaxZoom];
  _scrollView.scrollerKnobStyle = NSScrollerKnobStyleLight;

  [_scrollView.contentView setPostsBoundsChangedNotifications:YES];
  [self addSubview:_scrollView];

  // NOTE: If you find yourself wanting to remove this gesture recognizer because it seemingly
  // is not needed (the scroll view itself handling the magnification gesture), then think again.
  // Removing this resulted in a bug in macOS 14 where the patch graph would sometimes become
  // unresponsive to any other interactions when you pinch zoomed with a trackpad. It would become
  // responsive again after using the trackpad to pinch zoom sometimes. Gating this to only before
  // macOS 15 so that we can eventually grow out of this behavior.
  if (@available(macOS 15.0, *)) {
    // Skip for macOS 15 and above.
  } else {
    auto magnificationGR =
      [[NSMagnificationGestureRecognizer alloc] initWithTarget:self
                                                        action:@selector(scrollViewZoomingWithGestureRecognizer:)];
    [self addGestureRecognizer:magnificationGR];
  }

  NSNotificationCenter *defaultCenter = [NSNotificationCenter defaultCenter];

  // Keep track of when we scroll so we can disable things while scrolling (for perf)
  [defaultCenter addObserver:self
                    selector:@selector(scrollViewWillBeginScrolling:)
                        name:NSScrollViewWillStartLiveScrollNotification
                      object:_scrollView];
  [defaultCenter addObserver:self
                    selector:@selector(scrollViewDidEndScrolling:)
                        name:NSScrollViewDidEndLiveScrollNotification
                      object:_scrollView];
  [defaultCenter addObserver:self
                    selector:@selector(scrollViewWillStartLiveZoom:)
                        name:NSScrollViewWillStartLiveMagnifyNotification
                      object:_scrollView];
  [defaultCenter addObserver:self
                    selector:@selector(scrollViewDidEndLiveZoom:)
                        name:NSScrollViewDidEndLiveMagnifyNotification
                      object:_scrollView];

  [defaultCenter addObserver:self
                    selector:@selector(floatingWindowDidMove:)
                        name:NSWindowDidMoveNotification
                      object:[_editorInterface viewerWindow]];
  [defaultCenter addObserver:self
                    selector:@selector(floatingWindowDidResize:)
                        name:NSWindowDidResizeNotification
                      object:[_editorInterface viewerWindow]];

  // Keep track of diffs from the DEModelController
  [_editorInterface.modelController addModelObserver:self];

  // Setup our custom clip view to center the content when zooming out
  DEInfiniteClipView *contentView = [[DEInfiniteClipView alloc] initWithFrame:CGRectZero];
  contentView.centersDocumentView = YES;
  contentView.preventInfiniteScroll = YES;
  contentView.automaticallyAdjustsContentInsets = NO;
  _scrollView.contentView = contentView;

  // Setup document view
  DEView *documentView = [[DEView alloc] initWithFrame:CGRectZero];
  documentView.userInteractionEnabled = YES;
  documentView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

  // Init of DENativePatchEditorView below
  _gridSize = DEGraphGrid;
  // Used to track scroll info as we go in and out of macro patches (so we can restore scroll position)
  _scrollStatesByIdentifier = [NSMutableDictionary dictionary];

  // Observe window changes
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(updateContentsScale)
                                               name:NSWindowDidChangeBackingPropertiesNotification
                                             object:nil];

  [[DEPreferencesObservationManager sharedInstance] addObserver:self];

  [[DEAppAppearanceManager sharedInstance] addObserver:self];

  _editorInterface.javascriptPatchRequestManager.delegate = self;

  _positionObservers = [NSHashTable weakObjectsHashTable];

  // End of init of DENativePatchEditorView

  _patchesView = [[DEView alloc] initWithFrame:CGRectZero];
  _patchesView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _needsPatchPropertiesUpdate = YES;
  [documentView addSubview:_patchesView];

  _overlayConnectionsView = [[DEAllConnectionsView alloc] initWithFrame:documentView.bounds];
  _overlayConnectionsView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _overlayConnectionsView.highlightBackwardsEdges = DEPreferences.highlightBackwardsConnections;
  _overlayConnectionsView.connectionStyle = (DEConnectionStyle)DEPreferences.connectionStyle;
  [documentView addSubview:_overlayConnectionsView];
  _overlayConnectionsView.patchEditorView = self;

  _scrollView.documentView = documentView;
  self.mainScrollView = _scrollView;

  _overlayView = [[DEPassthroughView alloc] initWithFrame:self.bounds];
  _overlayView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [self addSubview:_overlayView];

  // Observe scroll changes
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(clipViewDidScroll)
                                               name:NSViewBoundsDidChangeNotification
                                             object:_scrollView.contentView];

  // Set up other views
  _dragSelectionView = [DEView new];
  _dragSelectionView.backgroundColor = [[NSColor fbeDragSelectionColor] colorWithAlphaComponent:0.1];
  _dragSelectionView.alpha = 0.0;
  _dragSelectionView.layer.borderColor = [NSColor fbeDragSelectionColor].CGColor;
  _dragSelectionView.layer.borderWidth = 1;
  _dragSelectionView.userInteractionEnabled = NO;
  [documentView addSubview:_dragSelectionView];

  _insertionTargetView = [[DEView alloc] initWithFrame:CGRectZero];
  _insertionTargetView.userInteractionEnabled = NO;
  [documentView addSubview:_insertionTargetView];

  // Set up a controller to handle searching patches in the graph
  _patchSearchController = [DEPatchSearchController new];
  _patchSearchController.delegate = self;

  auto *dragSelectGestureRecognizer =
    [[DELoggablePanGestureRecognizer alloc] initWithTarget:self action:@selector(draggedEmptyArea:)];
  dragSelectGestureRecognizer.delegate = self;
  [documentView addGestureRecognizer:dragSelectGestureRecognizer];

  // Setup other gestures
  DESimpleMouseDownGestureRecognizer *clickEmptyRecognizer =
    [[DESimpleMouseDownGestureRecognizer alloc] initWithTarget:self action:@selector(clickedEmptyAreaOrCable:)];
  clickEmptyRecognizer.delegate = self;
  [documentView addGestureRecognizer:clickEmptyRecognizer];

  DEMiddleClickDraggingGestureRecognizer *middleClickDragRecognizer =
    [[DEMiddleClickDraggingGestureRecognizer alloc] initWithTarget:self action:@selector(spaceDragged:)];
  middleClickDragRecognizer.delegate = self;
  [documentView addGestureRecognizer:middleClickDragRecognizer];

  DESpaceDraggingGestureRecognizer *spaceDragRecognizer =
    [[DESpaceDraggingGestureRecognizer alloc] initWithTarget:self action:@selector(spaceDragged:)];
  spaceDragRecognizer.delegate = self;
  [documentView addGestureRecognizer:spaceDragRecognizer];

  DEDoubleClickGestureRecognizer *doubleClickGestureRecognizer =
    [[DEDoubleClickGestureRecognizer alloc] initWithTarget:self action:@selector(doubleClickedEmptyArea:)];
  doubleClickGestureRecognizer.delegate = self;
  [documentView addGestureRecognizer:doubleClickGestureRecognizer];

  _valueInspectorFocusRect = CGRectNull;

  _patchEditingPortCountBackground = [DEView new];
  _patchEditingPortCountBackground.wantsLayer = YES;
  _patchEditingPortCountBackground.layer.cornerRadius = [DEStyle patchChangePortCountFieldRadius];
  _patchEditingPortCountBackground.backgroundColor = [NSColor fbePortToolTipColor];
  [self addSubview:_patchEditingPortCountBackground];

  _patchEditingPortCountField = [NSTextField new];
  _patchEditingPortCountField.font = [NSFont fbePatchPickerPopoverRecentItemHeaderFont];
  _patchEditingPortCountField.backgroundColor = [NSColor clearColor];
  _patchEditingPortCountField.textColor = [NSColor whiteColor];
  _patchEditingPortCountField.alignment = NSTextAlignmentCenter;
  _patchEditingPortCountField.bordered = NO;
  _patchEditingPortCountField.editable = NO;
  _patchEditingPortCountField.selectable = NO;
  [self addSubview:_patchEditingPortCountField];

  _menuManager = [DEPatchContextMenuManager new];
  _menuManager.delegate = self;

  _patchLayoutManager = [DEPatchLayoutManager new];

  DEPatchGraphAppearanceSync(self);
  [self updateBackground];

  return self;
}

struct NotificationSelector {
  NSString *notification = nil;
  SEL selector = nil;
};

static std::vector<NotificationSelector> _windowObservations()
{
  return {
    {NSWindowWillStartLiveResizeNotification, @selector(parentWindowWillStartLiveResize:)},
    {NSWindowDidEndLiveResizeNotification, @selector(parentWindowDidEndLiveResize:)},
    {NSWindowWillExitFullScreenNotification, @selector(parentWindowWillExitFullScreen:)},
    {NSWindowDidExitFullScreenNotification, @selector(parentWindowDidExitFullScreen:)},
    {NSWindowWillEnterFullScreenNotification, @selector(parentWindowWillEnterFullScreen:)},
    {NSWindowDidEnterFullScreenNotification, @selector(parentWindowWillEnterFullScreen:)},
  };
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  if (NSWindow *window = self.window) {
    NSNotificationCenter *defaultCenter = [NSNotificationCenter defaultCenter];
    for (const NotificationSelector &pair : _windowObservations()) {
      [defaultCenter addObserver:self selector:pair.selector name:pair.notification object:window];
    }
  }
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
  if (NSWindow *window = self.window) {
    NSNotificationCenter *defaultCenter = [NSNotificationCenter defaultCenter];
    for (const NotificationSelector &pair : _windowObservations()) {
      [defaultCenter removeObserver:self name:pair.notification object:window];
    }
  }
  [super viewWillMoveToWindow:newWindow];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];

  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];

  [[DEAppAppearanceManager sharedInstance] removeObserver:self];

  [self.modelController.portValuesManager removeObserver:self];
}

- (DEView *)patchesContainerView
{
  return _patchesView;
}

- (DEPatchGraphSearchQuery *)patchGraphSearchQuery
{
  NSNumber *const layerID =
    _patchSearchController.layerId.has_value() ? @(_patchSearchController.layerId.value()) : nil;
  NSString *const layerName = layerID != nil
    ? nameForLayerMenuItem([layerID deIdentifierValue], _currentContainer, _editorInterface.modelController.composition)
    : kPatchGraphSearchDefaultLayerLabel;
  return [[DEPatchGraphSearchQuery alloc] initWithFilterCategories:_patchSearchController.filterCategories
                                                             query:_patchSearchController.currentQuery
                                                           layerId:layerID
                                                         layerName:layerName
                                              currentSearchResults:_patchSearchController.currentSearchResults
                                                       searchIndex:_patchSearchController.searchIndex
                                                         isFocused:_focus.target == DEEditorFocusTargetSearchBar];
}

- (void)patchGraphSearchRefreshSearchResults
{
  [_patchSearchController refreshSearchResults];
}

- (void)openPatchGraphSearchWithLayer:(nullable DEPatchInstance *)layer
{
  [_editorInterface showPatchEditorIfNeeded];
  [self navBarSearchShouldBegin];

  if (layer) {
    _patchSearchController.layerId = layer.identifier;
    [_controller.navigationBarView preselectLayerFilterWithLayerName:layer.name];
  } else {
    _patchSearchController.layerId = std::nullopt;
  }

  [[DEFalcoAnalytics sharedAnalytics] logEnteredPatchGraphSearchWithEntrypoint:DEPatchGraphSearchEntryPointLayerList];
}

- (void)restorePatchGraphSearchQuery:(DEPatchGraphSearchQuery *)searchQuery
{
  [_controller.navigationBarView restorePatchGraphSearchQuery:searchQuery];
  [_patchSearchController restorePatchGraphSearchQuery:searchQuery];
}

- (void)readyForInteraction
{
  self.userInteractionEnabled = YES;
  [self setNeedsLayout];
}

- (NSView *)scrollViewDocument
{
  return _patchesView;
}

- (void)updateBackground
{
  // Set our own background to the desired background color.
  self.backgroundColor = deColorOr([DEColor backgroundPatchGraph], [NSColor fbeSolidBackground]);
}

- (CGRect)documentVisibleRect
{
  return _scrollView.documentVisibleRect;
}

- (void)addViewToOverlay:(__kindof NSView *)view
{
  [_overlayView addSubview:view];
}

- (NSView *)overlayView
{
  return _overlayView;
}

- (CGPoint)convertPositionFromDocumentToOverlay:(CGPoint)point
{
  return [_overlayView convertPoint:point fromView:_scrollView.documentView];
}

- (void)updateOverlayForMagnification
{
  // We fade out our overlays when we zoom out too much
  _overlayView.animator.alphaValue = self.magnification > 0.35 ? 1 : 0;
}

#pragma mark - Insertion Outline

- (void)_updateSelectionOutlineFrameForBoundingFrame:(CGRect)boundingBox
{
  [_insertionOutlineView setFrameToBorderFrame:boundingBox];
}

- (CGRect)boundingRectOfInsertionPatches
{
  // Enumerate all rects and make a union bounding rect of all patches
  CGRect unionRect = CGRectZero;
  for (NSNumber *patchID in _insertionPatchIDs) {
    DEPatchViewLayout *const layout = _patchLayouts[patchID.deIdentifierValue];
    if (CGRectEqualToRect(unionRect, CGRectZero)) {
      unionRect = layout.frame;
    } else {
      unionRect = CGRectUnion(unionRect, layout.frame);
    }
  }
  return unionRect;
}

- (void)_updateInsertionBoundingRect
{
  if (_customInsertionView) {
    [self _updateSelectionOutlineFrameForBoundingFrame:_customInsertionView.frame];
  } else {
    [self _updateSelectionOutlineFrameForBoundingFrame:self.boundingRectOfInsertionPatches];
  }
}

- (void)_hideAnimatedOutlineView
{
  [_insertionOutlineView removeFromSuperview];
  _insertionOutlineView = nil;
}

- (void)_showInsertionOutlineIfNeeded
{
  const BOOL shouldShowOutline = (_insertionPatchIDs.count > 0 || _customInsertionView);
  if (!shouldShowOutline) {
    [self _hideAnimatedOutlineView];
  } else {
    const auto style =
      _insertionPatchIsSuggested ? DEAnimatedOutlineStyleAISuggestedPatch : DEAnimatedOutlineStyleNormalPatch;
    if (!_insertionOutlineView) {
      _insertionOutlineView = [[DEAnimatedOutlineView alloc] initWithStyle:style];
      _insertionOutlineView.userInteractionEnabled = NO;
      _insertionOutlineView.borderLineLength = 10;
      [_patchesView addSubview:_insertionOutlineView];
    } else {
      [_insertionOutlineView updateStyle:style];
    }
    [self _updateInsertionBoundingRect];
  }
}

#pragma mark Text Editing

- (void)resetFirstResponderToSelf
{
  if (!self.window) {
    return;
  }
  if (self.inserting) {
    return;
  }

  // Only assert OK if we have a valid window
  BOOL ok = [self.window makeFirstResponder:self];
  DEReportMustFixIfNot(ok, @"%@ could not become 1st responder again", self);
}

- (BOOL)resignFirstResponder
{
  const BOOL resignedFirstResponder = [super resignFirstResponder];

  [self _closeValueInspectorIfNeeded];

  return resignedFirstResponder;
}

#pragma mark Drag and Drop

+ (BOOL)acceptsDraggedFolders
{
  return YES;
}

- (void)acceptDraggedFilesInFolders:(NSArray<NSString *> *)folderPaths atPoint:(NSPoint)point
{
  // TODO: @zats
  // Import resources as loops with the loop builder patch
  // For now only handle images and videos.

  NSMutableArray<NSString *> *imageFilesToImportAsLoop = [NSMutableArray new];
  NSMutableArray<NSString *> *videoFilesToImportAsLoop = [NSMutableArray new];
  NSMutableArray<NSString *> *keyframeFilesToImportAsLoop = [NSMutableArray new];
  NSMutableArray<NSString *> *lottieAnimationsToImportAsLoop = [NSMutableArray new];
  NSMutableArray<NSString *> *modelFilesToImportAsLoop = [NSMutableArray new];

  for (NSString *folderPath in folderPaths) {
    for (NSString *filename in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folderPath error:nil]) {
      NSString *pathExtension = [filename.pathExtension lowercaseString];
      // Valid image or video?
      if ([[DPlatformFileTypes imageTypes] containsObject:pathExtension]) {
        [imageFilesToImportAsLoop addObject:[folderPath stringByAppendingPathComponent:filename]];
      } else if ([[DPlatformFileTypes videoTypes] containsObject:pathExtension]) {
        [videoFilesToImportAsLoop addObject:[folderPath stringByAppendingPathComponent:filename]];
      } else if ([[DPlatformFileTypes keyframesTypes] containsObject:pathExtension]) {
        [keyframeFilesToImportAsLoop addObject:[folderPath stringByAppendingPathComponent:filename]];
      } else if ([[DPlatformFileTypes lottieTypes] containsObject:pathExtension]) {
        [lottieAnimationsToImportAsLoop addObject:[folderPath stringByAppendingPathComponent:filename]];
      } else if ([[DPlatformFileTypes modelTypes] containsObject:pathExtension]) {
        [modelFilesToImportAsLoop addObject:[folderPath stringByAppendingPathComponent:filename]];
      }
    }
  }

  DETypeToFilePathsMutableMap *filePathsForTypes = [DETypeToFilePathsMutableMap new];
  DEValueSubtype subtype = {.raw = 0};

  if (imageFilesToImportAsLoop.count > 0) {
    // Make sure that these have a consistent Finder-like ordering.
    [imageFilesToImportAsLoop sortUsingSelector:@selector(localizedStandardCompare:)];
    [filePathsForTypes setObject:imageFilesToImportAsLoop forKey:NSStringFromDEValueType(DEValueType::IMAGE, subtype)];
  }

  if (videoFilesToImportAsLoop.count > 0) {
    // Make sure that these have a consistent Finder-like ordering.
    [videoFilesToImportAsLoop sortUsingSelector:@selector(localizedStandardCompare:)];
    [filePathsForTypes setObject:videoFilesToImportAsLoop forKey:NSStringFromDEValueType(DEValueType::VIDEO, subtype)];
  }

  if (keyframeFilesToImportAsLoop.count > 0) {
    // Make sure that these have a consistent Finder-like ordering.
    [keyframeFilesToImportAsLoop sortUsingSelector:@selector(localizedStandardCompare:)];
    [filePathsForTypes setObject:keyframeFilesToImportAsLoop
                          forKey:NSStringFromDEValueType(DEValueType::KEYFRAMES, subtype)];
  }

  if (modelFilesToImportAsLoop.count > 0) {
    // Make sure that these have a consistent Finder-like ordering.
    [modelFilesToImportAsLoop sortUsingSelector:@selector(localizedStandardCompare:)];
    [filePathsForTypes setObject:modelFilesToImportAsLoop
                          forKey:NSStringFromDEValueType(DEValueType::MODEL_3D, subtype)];
  }

  NSPoint contentPoint = [self _dropPointToContentPoint:point];
  [_editorInterface addResourcesFromFiles:filePathsForTypes asLoopPatchAtGraphPoint:contentPoint];
}

+ (BOOL)acceptsDraggedImages
{
  return YES;
}

- (void)acceptDraggedImages:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport withType:DEValueType::IMAGE atPoint:point supportsLive:YES];
}

+ (BOOL)acceptsDraggedVideos
{
  return YES;
}

- (void)acceptDraggedVideos:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport withType:DEValueType::VIDEO atPoint:point supportsLive:YES];
}

+ (BOOL)acceptsDraggedSounds
{
  return YES;
}

- (void)acceptDraggedSounds:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport withType:DEValueType::SOUND atPoint:point supportsLive:YES];
}

+ (BOOL)acceptsDraggedDataFiles
{
  return YES;
}

- (void)acceptDraggedDataFile:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
  point = [self _dropPointToContentPoint:point];
  bool optionDown = NSApp.currentEvent.optionIsDown;

  [_editorInterface addResourcesFromFiles:filesToImport
                                     live:optionDown
                           resourceSource:DEResourceSource::ExternalFile
                      asPatchAtGraphPoint:point];
}

+ (BOOL)acceptsDraggedScripts
{
  static BOOL acceptsDraggedScripts = NO;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    acceptsDraggedScripts = [[DEPatchLibrary sharedLibrary] patchInfoForPrototype:DEPatchPrototypeJavascript] != nil;
  });
  return acceptsDraggedScripts;
}

- (void)acceptDraggedScript:(NSArray *)filesToImport atPoint:(NSPoint)point
{
  point = [self _dropPointToContentPoint:point];
  [_editorInterface addResourcesFromFiles:filesToImport
                                     live:false
                           resourceSource:DEResourceSource::ExternalFile
                      asPatchAtGraphPoint:point];
}

+ (BOOL)acceptsDraggedKeyframes
{
  return YES;
}

- (void)acceptDraggedKeyframes:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport withType:DEValueType::KEYFRAMES atPoint:point supportsLive:YES];
}

+ (BOOL)acceptsDraggedLottieAnimations
{
  return YES;
}

- (void)acceptDraggedLottieAnimations:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport withType:DEValueType::LOTTIE_ANIMATION atPoint:point supportsLive:NO];
}

+ (BOOL)acceptsDragged3DModels
{
  return YES;
}

- (void)acceptDragged3DModels:(NSArray<NSString *> *)filesToImport atPoint:(NSPoint)point
{
  [self _acceptDraggedFiles:filesToImport withType:DEValueType::MODEL_3D atPoint:point supportsLive:YES];
}

- (void)_acceptDraggedFiles:(NSArray<NSString *> *)files
                   withType:(DEValueType)type
                    atPoint:(NSPoint)point
               supportsLive:(BOOL)supportsLive
{
  point = [self _dropPointToContentPoint:point];

  BOOL optionDown = NSApp.currentEvent.optionIsDown;
  BOOL live = supportsLive && optionDown;

  [_editorInterface addResourcesFromFiles:files
                                     live:live
                           resourceSource:DEResourceSource::ExternalFile
                      asPatchAtGraphPoint:point];
}

- (CGPoint)_dropPointToContentPoint:(CGPoint)dropPoint
{
  // Because we are the DEDragDestinationView then the point is in our coordinate system
  CGPoint graphPoint = [self convertPointToGraph:dropPoint fromView:self];
  CGPoint contentPoint = [self convertToContentPoint:graphPoint];
  return roundPatchPosition(contentPoint);
}

#pragma mark View Management

- (void)forceReload
{
  [self setCurrentContainer:_currentContainer forceReload:YES];
}

/*
 Note that this "currentContainer" is a bit crazy because it might be different from DEEditor.currentContainer.
 This is done so we can take DEEditor.currentContainer and then show the Patch Picker's inserted patch as a
 preview without actually inserting that patch.
 */
- (void)setCurrentContainer:(DEPatchContainer *)currentContainer
{
  // If our current container changes while dragging then make sure to apply our drag offset before continuing
  if (_isDragMoving) {
    currentContainer = applyPatchDraggingDelta(currentContainer, _dragMovingPatchPositions, _dragMovingDelta);
  }

  // Check after we apply our drag offset in case our offset changes equality
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_currentContainer,
                                                                                        currentContainer);

  // Save our current container scroll offset if our current container is changing
  BOOL currentContainerLevelChanging = _currentContainer.identifier != currentContainer.identifier;

  [self setCurrentContainer:currentContainer forceReload:NO];
  _overlayConnectionsView.connections = currentContainer.patchGraph.connections;

  {
    NSMutableSet *const connectedPorts = [NSMutableSet new];
    [currentContainer.patchGraph.connections
      enumerateObjectsUsingBlock:^(DEConnectionModel *connection, NSUInteger idx, BOOL *stop) {
        [connectedPorts addObject:@(connection.fromPort)];
        [connectedPorts addObject:@(connection.toPort)];
      }];
    if (![connectedPorts isEqualToSet:_connectedPorts]) {
      _connectedPorts = [connectedPorts copy];
      [self _invalidatePropertiesForAllPatchViews];
    }
  }

  if (currentContainerLevelChanging) {
    if ([_editorInterface.modelController.composition isRoot:currentContainer.identifier]) {
      [_controller.navigationBarView clearContainerContext];
    } else {
      const BOOL isInstance = _editorInterface.editor.instanceToObserveValuesOf.legacyPatchID != DEIdentifierInvalid;
      [_controller.navigationBarView setContainerName:currentContainer.name isInstance:isInstance];
    }

    // close all detached value inspectors
    if (_detachedValueInspectors.count) {
      [self closeDetachedPopoversForPorts:_detachedValueInspectors.allKeys];
    }
  }

  // close any open value inspector
  [self closeValueInspector:DEValueInspectorAutomaticCloseByViewer];

  // Refresh our search results in case we insert a patch that matches our query
  [_patchSearchController refreshSearchResults];

  // if the portModel has changed, update the value inspectors with its new output portIds
  if (_changedPatchId != 0) {
    DEPatchInstance *patchModel = [_currentContainer.patchGraph findPatchWithIdentifier:_changedPatchId];
    // loop through all ports with value inspectors that need to be updated
    for (NSNumber *tag in _changedPortIdsByTag) {
      // remove old key:value pairing
      NSNumber *portId = [_changedPortIdsByTag objectForKey:tag];
      DEValueInspectorViewController *inspectorVC = [_detachedValueInspectors objectForKey:portId];
      BOOL isDetached = inspectorVC != nil;

      if (!inspectorVC && _valuePopoverController.dictionaryPortId == portId.deIdentifierValue) {
        inspectorVC = _valuePopoverController.valueInspector;
      }

      if (inspectorVC) {
        for (DEPortModel *portModel in [patchModel visibleOutputs]) {
          if ([@(portModel.tag) isEqualToNumber:tag]) {
            NSArray<DEValue *> *fullLoopValuesForPort = [self valuesForValueInspector:portModel];
            [inspectorVC setValues:fullLoopValuesForPort];

            // add the new key:value pairing
            if (isDetached) {
              [_detachedValueInspectors removeObjectForKey:portId];
              [_detachedValueInspectors setObject:inspectorVC forKey:@(portModel.identifier)];
            }
          }
        }
      }
    }

    _changedPatchId = 0;
    [_changedPortIdsByTag removeAllObjects];
    [self updateVisibleLoopPorts];
  }

  [self setNeedsLayout];
}

- (void)setCurrentContainerDuringDrag:(DEPatchContainer *)currentContainer
{
  // Just a slightly more optimized version to prevent applying to drag movement twice
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_currentContainer,
                                                                                        currentContainer);
  [self setCurrentContainer:currentContainer forceReload:NO];
  _overlayConnectionsView.connections = currentContainer.patchGraph.connections;
  [self setNeedsLayout];
}

- (void)setCurrentContainer:(DEPatchContainer *)currentContainer forceReload:(BOOL)forceReload
{
  if (!forceReload) {
    DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_currentContainer,
                                                                                          currentContainer);
  }

  if (forceReload || _currentContainer.identifier != currentContainer.identifier) {
    // When we switch patches completely (such as entering a component) it is a good time to clear out all
    // cached state.
    [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull view, BOOL *_Nonnull stop) {
      [view removeFromSuperview];
    }];
    _patchLayouts = [DIdentifierMutableDictionary new];
    _patchViews = [DIdentifierMutableDictionary new];
    _portPositions.clear();

    // Save the current scroll state for the container we are leaving
    _scrollStatesByIdentifier[@(_currentContainer.identifier)] =
      [DEPatchEditorScrollState stateWithContentOrigin:_contentOrigin
                                           contentSize:_contentSize
                                        scrollPosition:_scrollView.documentVisibleRect.origin];

    // Restore the old scroll state for the new container, or just remember to recenter later
    auto stateToRestore = _scrollStatesByIdentifier[@(currentContainer.identifier)];
    if (stateToRestore) {
      _contentSize = stateToRestore.contentSize;
      _scrollView.documentView.frame = (CGRect) {CGPointZero, _contentSize};
      _contentOrigin = stateToRestore.contentOrigin;
      [_scrollView.contentView scrollToPoint:stateToRestore.scrollPosition];
      _patchEditorNeedsRecenter = NO;
    } else {
      // Default to re-centering if we didn't have a saved state
      _patchEditorNeedsRecenter = YES;
      _contentOrigin = CGPointZero;
    }
  }
  _currentContainer = currentContainer;

  DIdentifierMutableDictionary<DEPatchViewLayout *> *oldPatchLayouts = [DIdentifierMutableDictionary new];
  [oldPatchLayouts addEntriesFrom:_patchLayouts.immutableCopy];

  // Update new state
  BOOL portsChangedPosition = NO;
  // Patches to layout
  NSMutableArray<NSNumber *> *patchesToLayout = [NSMutableArray new];
  for (DEPatchInstance *subpatch in currentContainer.patchGraph.patches) {
    // First, determine if this patch should be shown
    if (![DEContainerPatchLayouts isPatchShownInPatchEditor:subpatch]) {
      // This patch is not shown in the patch editor
      continue;
    }

    DEPatchViewLayout *const oldLayout = oldPatchLayouts[subpatch.identifier];
    if (oldLayout == nil) {
      if (subpatch.editorData.needsAutoLayout) {
        [patchesToLayout addObject:@(subpatch.identifier)];
      }

      if (DEPortModel *_Nullable commentSizePort = [subpatch findInputPortWithTag:DECommentPortTagSize]) {
        _commentSizePortIdToCommentId[commentSizePort.identifier] = subpatch.identifier;
        [self.modelController.portValuesManager addObserver:self forPort:commentSizePort.identifier];
      }
      DEPatchViewLayout *patchLayout =
        [DEContainerPatchLayouts layoutForPatch:subpatch
                                         origin:[self originInEditorPosition:subpatch.editorData.position]
                                           size:[DEContainerPatchLayouts
                                                  layoutSizeForPatch:subpatch
                                                          portValues:self.modelController.portValuesManager.portValues]
                            prototypeNameLookup:_prototypeNameLookup
                                 layoutDelegate:self];

      [self updatePatchLayout:patchLayout];
    } else {
      // Can reuse the current patch layout
      DEPatchViewLayout *const patchLayout = oldLayout;
      // Mark this view as re-used by removing it
      oldPatchLayouts[subpatch.identifier] = nil;

      // Explicitly set the current container for the patch view if it exists, even if not visible
      if (DEPatchView *const patchView = _patchViews[subpatch.identifier]) {
        patchView.currentContainer = currentContainer;
      }

      // If the patch model is unchanged, then the patch view layout will not change.
      // However, if their layout is based on another patch (usually the name), then
      // we have to still update because we do not know if the other patch changed.
      if ((patchLayout.patch == subpatch || [patchLayout.patch isEqual:subpatch]) &&
          !([subpatch isWirelessReceiver] || [subpatch isLayerBinding] || [subpatch isLayerOutput])) {
        continue;
      }

      const CGPoint previousPatchFrameOrigin = patchLayout.frame.origin;

      DEPatchViewLayout *updatedPatchLayout =
        [DEContainerPatchLayouts layoutForPatch:subpatch
                                         origin:[self originInEditorPosition:subpatch.editorData.position]
                                           size:patchLayout.size
                            prototypeNameLookup:_prototypeNameLookup
                                 layoutDelegate:self];

      [self updatePatchLayout:updatedPatchLayout];

      if (DEPatchView *const patchView = _patchViews[subpatch.identifier]) {
        [patchView mountPatch:updatedPatchLayout.patch];
      }

      if (!CGPointEqualToPoint(patchLayout.frame.origin, previousPatchFrameOrigin)) {
        portsChangedPosition = YES;
      }
    }
  }

  // run autolayout on patches to layout
  if (patchesToLayout.count > 1) {
    [self autoLayoutSelectedPatches:patchesToLayout];
  }

  [oldPatchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull oldLayout, BOOL *_Nonnull stop) {
      // Note that if a port was removed from a patch that still exists then this won't clear it. That is rare and is acceptable.
      [oldLayout enumeratePortLayouts:^(DEPortViewLayout *_Nonnull layout) {
        self->_portPositions.erase(layout.portModel.identifier);
      }];

      if (DEPatchView *oldView = self->_patchViews[identifier]) {
        [oldView removeFromSuperview];
        self->_patchViews[identifier] = nil;
      }
      self->_patchLayouts[identifier] = nil;

      DEPortModel *_Nullable commentSizePort = [oldLayout.patch findInputPortWithTag:DECommentPortTagSize];
      if (commentSizePort) {
        _commentSizePortIdToCommentId.erase(commentSizePort.identifier);
        [self.modelController.portValuesManager removeObserver:self forPort:commentSizePort.identifier];
      }
    }];

  _needsBoundingRectUpdate = YES;
  [self setNeedsLayout];
  [self _updatePatchesOffscreenStatus];

  if (portsChangedPosition) {
    [self notifyPortPositionObservers];
  }
}

/// This will return the patch view for the patch layout, it will only create the patch view if onscreen or
/// createIfOffscreen is YES. In either case, the isOffscreen property will be updated to reflect if it is onscreen.
- (nullable DEPatchView *)getOrCreatePatchViewForLayout:(DEPatchViewLayout *)patchLayout
                                      createIfOffscreen:(const BOOL)createIfOffscreen
{
  const DEIdentifier patchID = patchLayout.patch.identifier;
  DEPatchView *patchView = _patchViews[patchID];

  const BOOL offscreen = !CGRectIntersectsRect(patchLayout.frame, _scrollView.documentVisibleRect);
  if (createIfOffscreen || !offscreen) {
    if (!patchView) {
      patchView = [DEPatchView getViewForPatch:patchLayout.patch
                                      delegate:self
                               modelController:self.modelController
                                valueFormatter:self.valueFormatter
                               resourceManager:self.resourceManager];
      patchView.contentsScale = [self patchContentsScale];
      patchView.magnification = self.magnification;
      patchView.currentContainer = self.currentContainer;
      if (DEPreferences.showPatchLoopCounts) {
        patchView.loopCount = [self.modelController patchLoopCount:patchID];
      }

      [self _updatePatchViewProperties:patchView];

      // Set initial AI processing state for JavaScript patches
      if (DEJavascriptPatchView *jsPatchView = DESafeCastToClass(patchView, DEJavascriptPatchView)) {
        BOOL isActive =
          [_editorInterface.javascriptPatchRequestManager hasActiveRequestForPatchInstance:patchLayout.patch];
        jsPatchView.isProcessingAIRequest = isActive;
      }

      _patchViews[patchID] = patchView;
      [_patchesView addSubview:patchView];
    } else {
      [patchView mountPatch:patchLayout.patch];
    }
    patchView.isOffscreen = offscreen;

    return patchView;
  } else {
    patchView.isOffscreen = offscreen;
  }
  return nil;
}

- (void)setPrototypeNameLookup:(DEPatchPrototypeNameLookup *)prototypeNameLookup
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_prototypeNameLookup,
                                                                                        prototypeNameLookup);

  _prototypeNameLookup = [prototypeNameLookup copy];

  [self _updateLayoutsBy:^DEPatchViewLayout *(DEIdentifier identifier, DEPatchViewLayout *layout, BOOL *stop) {
    return [layout layoutWithPrototypeName:[_prototypeNameLookup nameForPatch:layout.patch]];
  }];
}

- (void)setSystemLookup:(DESystemLookup *)systemLookup
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_systemLookup, systemLookup);

  _systemLookup = [systemLookup copy];
  [self _invalidatePropertiesForAllPatchViews];
}

- (CGPoint)_centerGraphPoint
{
  CGPoint viewPoint = CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2);
  return [self convertPointToGraph:viewPoint fromView:self];
}

- (CGPoint)centerInsertionPoint
{
  CGPoint graphPoint = [self _centerGraphPoint];
  CGPoint insertionPoint = [self convertToContentPoint:graphPoint];
  // Make sure to round to integral coordinates
  return [self suggestPatchPosition:insertionPoint];
}

- (void)setLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_loopedPorts, loopedPorts);

  _loopedPorts = loopedPorts;
  _overlayConnectionsView.loopedPorts = _loopedPorts;

  [self _invalidatePropertiesForAllPatchViews];
}

- (void)setBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_backwardsEdges,
                                                                                        backwardsEdges);
  _backwardsEdges = backwardsEdges;
  _overlayConnectionsView.backwardsEdges = backwardsEdges;
}

- (void)setErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_errorPatches, errorPatches);
  _errorPatches = errorPatches;
  _overlayConnectionsView.errorPatches = _errorPatches;
}

#pragma mark - Resources

- (void)setResourceManager:(DEResourceManager *)resourceManager
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_resourceManager,
                                                                                        resourceManager);

  _resourceManager = resourceManager;
  [self _invalidatePropertiesForAllPatchViews];
}

#pragma mark - Hit testing

- (DEConnectionDraggingTarget *)draggingTargetAtPoint:(CGPoint)point updatedPoint:(CGPoint *)updatedPoint
{
  CGPoint locationInGraph = [_patchesView convertPoint:point fromView:self];
  const auto result = [self targetAtPoint:locationInGraph snappedPoint:updatedPoint];

  // Handle enter/drag/exit for patch views based on what we hit.
  const DEIdentifier patchID = result.parent.identifier;
  DEPatchView *const patchView = [self viewForPatch:patchID];
  if (_currentConnectionHitPatch != nil) {
    if (patchView.patchID == _currentConnectionHitPatch.patchID) {
      // Each port frame will be in the patch's view coordinates, so we convert the point
      const CGPoint pointInPatch = point - patchView.frame.origin;
      [_currentConnectionHitPatch connectionDragEventAtPoint:pointInPatch];
    } else {
      [_currentConnectionHitPatch connectionDragExitedFrame];
      _currentConnectionHitPatch = nil;
    }
  }
  if (_currentConnectionHitPatch != patchView) {
    _currentConnectionHitPatch = patchView;
    [_currentConnectionHitPatch connectionDragEnteredFrame];
  }

  // Return target based on whether we hit a port.
  if (result.port && result.isInput) {
    const DEIdentifier portID = result.port.identifier;
    return [DEConnectionDraggingTarget targetWithResponder:DEEditorResponderPatchEditor
                                                     ports:@[ @(portID) ]
                                                     patch:patchID
                                                 component:NSNotFound];
  }
  return nil;
}

- (void)connectionStartedFromOldTarget:(DEConnectionDraggingTarget *)target
{
  // Make sure we start with this as the hit patch so that when we get a drag
  // we will get the exited frame event.
  if (const DEIdentifier patchID = target.patch) {
    _currentConnectionHitPatch = [self viewForPatch:patchID];
    [_currentConnectionHitPatch connectionDragEnteredFrame];
  }
}

- (void)connectionCompletedForTarget:(DEConnectionDraggingTarget *)target
{
  if (_currentConnectionHitPatch) {
    [_currentConnectionHitPatch connectionCompletedForTarget:target];
  }
  _currentConnectionHitPatch = nil;
}

#pragma mark - Conversion

- (CGPoint)convertPointToGraph:(CGPoint)point fromView:(NSView *)view
{
  return [_scrollView.documentView convertPoint:point fromView:view];
}

- (CGPoint)convertPointFromGraph:(CGPoint)point toView:(NSView *)view
{
  return [_scrollView.documentView convertPoint:point toView:view];
}

#pragma mark - DEAllConnectionsView

- (void)prepareConnectionsForPatchLayoutAnimation
{
  [_overlayConnectionsView prepareForLayoutAnimation];
}

- (void)animatePreparedConnectionsForPatchLayoutWithDuration:(NSTimeInterval)duration
{
  [_overlayConnectionsView animatePreparedLayoutWithDuration:duration];
}

- (void)cancelPreparedConnectionsForPatchLayoutAnimation
{
  [_overlayConnectionsView cancelPreparedLayoutAnimation];
}

- (void)showValueInspectorForConnection:(DEConnectionModel *)connection atPoint:(NSPoint)point
{
  __block DEIdentifier port = connection.toPort;
  __block DEIdentifier patch = connection.toPatch;

  // if there already exists a popover with the same fromPort as this connection, use that port
  [_currentContainer.patchGraph
    enumerateConnectionsFromOutputPort:connection.fromPort
                             withBlock:^(DEConnectionModel *_Nonnull otherConnection, BOOL *_Nonnull stop) {
                               if (_detachedValueInspectors[@(otherConnection.toPort)] != nil) {
                                 port = otherConnection.toPort;
                                 patch = otherConnection.toPatch;
                                 *stop = YES;
                               }
                             }];
  if (port != _valuePopoverController.dictionaryPortId) {
    [self closeValueInspector:DEValueInspectorAutomaticCloseOpenAnotherLoop];
    [self showValueInspectorForPort:port forPatch:patch atPoint:point isLoopedValue:NO];
  }
}

- (void)closeValueInspectorIfOpenWhileDraggingPatch
{
  [self closeValueInspector:DEValueInspectorAutomaticCloseByDraggingPatch];
}

- (void)insertPatchOnDragEndIfOverlappingConnection:(DEIdentifier)patchIdentifier
{
  DEConnectionModel *connection = _overlayConnectionsView.highlightedConnectionForRectIntersection;
  DEIdentifier fromPatch = connection.fromPatch;
  DEIdentifier fromPort = connection.fromPort;
  DEIdentifier toPatch = connection.toPatch;
  DEIdentifier toPort = connection.toPort;

  // clear out the highlight
  _overlayConnectionsView.highlightedConnectionForRectIntersection = nil;

  // find the first input and output ports for the dragged patch that correlate with the old connection type
  // fallback to the first input and output port
  __block DETypeInfo *typeInfo;
  [_currentContainer.patchGraph
    findPortWithIdentifier:fromPort
            withFoundBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
              typeInfo = port.typeInfo;
            }];

  DEPatchInstance *patchInstance = [_currentContainer.patchGraph findPatchWithIdentifier:patchIdentifier];
  DEIdentifier inputPort = [patchInstance bestInputPortForConnectionWithTypeInfo:typeInfo].identifier;
  DEIdentifier outputPort = [patchInstance bestOutputPortForConnectionWithTypeInfo:typeInfo].identifier;

  // create the new connections and insert them
  DEConnectionModel *leftConnection = [[DEConnectionModel alloc] initWithFromPort:fromPort
                                                                        fromPatch:fromPatch
                                                                           toPort:inputPort
                                                                          toPatch:patchIdentifier];
  DEConnectionModel *rightConnection = [[DEConnectionModel alloc] initWithFromPort:outputPort
                                                                         fromPatch:patchIdentifier
                                                                            toPort:toPort
                                                                           toPatch:toPatch];

  DEInsertionModel *model = [_editorInterface currentContainerInsertionModel];
  model = [_editorInterface.connectionManager removeConnections:@[ connection ] currentInsertionModel:model];
  model = [model addConnection:leftConnection];
  model = [model addConnection:rightConnection];

  // insert the patch with no overlaps from the previous patch if it is not on an edge whose from patch is to the right of the to patch
  CGPoint leftConnectionFromPosition =
    CGPoint {[self convertToContentRect:[self boundingRectOfPatch:leftConnection.fromPatch]].origin.x, 0};
  CGPoint leftConnectionToPosition =
    CGPoint {[self convertToContentRect:[self boundingRectOfPatch:leftConnection.toPatch]].origin.x, 0};
  if (leftConnectionFromPosition.x <= leftConnectionToPosition.x) {
    std::map<DEIdentifier, CGPoint> arrangementPositions =
      patchPositions([NSArray arrayWithObject:@(patchIdentifier)], _currentContainer, nullptr);
    CGPoint fromPosition = CGPoint {[self convertToContentRect:[self boundingRectOfPatch:fromPatch]].origin.x, 0};
    CGPoint fromWidth = CGPoint {[self convertToContentRect:[self boundingRectOfPatch:fromPatch]].size.width + 1, 0};
    CGPoint currentPosition =
      CGPoint {[self convertToContentRect:[self boundingRectOfPatch:patchIdentifier]].origin.x, 0};
    if (fromPosition.x + fromWidth.x > currentPosition.x) {
      CGPoint delta = roundPatchPosition(fromPosition + fromWidth - currentPosition);
      delta.y = currentPosition.y;
      model = [model insertionModelWithPatch:applyPatchDraggingDelta(model.patch, arrangementPositions, delta)];
    }
  }
  [_editorInterface.editor insertInsertionModel:model];

  // move over patches to make room for the inserted patch
  [self moveOverlappingPatchesAfterPatch:patchIdentifier];
}

#pragma mark - Layout Queries

- (CGRect)boundingRectOfPatch:(DEIdentifier)identifier
{
  const CGRect boundingRect = [self layoutForPatch:identifier].frame;
  DEReportMustFixIf(CGRectIsEmpty(boundingRect), @"Unable to finding bounding rect for patch %llu.", identifier);
  return boundingRect;
}

- (CGPoint)suggestPatchPosition:(CGPoint)point
{
  return roundPatchPosition(point);
}

- (CGPoint)_mouseGraphPointInPatchEditor
{
  CGPoint windowPoint = self.window.mouseLocationOutsideOfEventStream;
  return [self _graphPointInPatchEditor:windowPoint];
}

- (CGPoint)_graphPointInPatchEditor:(CGPoint)windowPoint
{
  CGPoint viewPoint = [self convertPoint:windowPoint fromView:nil];

  // If the mouse is within the editor, position at the mouse, otherwise, position in the center of the editor.
  if (!CGRectContainsPoint(self.bounds, viewPoint)) {
    return [self _centerGraphPoint];
  } else {
    return [self convertPointToGraph:viewPoint fromView:self];
  }
}

- (CGPoint)mousePositionForInsertion
{
  CGPoint graphPoint = [self _mouseGraphPointInPatchEditor];
  return [self _positionForInsertion:graphPoint];
}

- (CGPoint)convertGlobalPositionForInsertion:(CGPoint)point
{
  CGPoint graphPoint = [self _graphPointInPatchEditor:point];
  return [self _positionForInsertion:graphPoint];
}

- (CGPoint)_positionForInsertion:(CGPoint)graphPoint
{
  CGPoint insertionPoint = [self convertToContentPoint:graphPoint];
  return [self suggestPatchPosition:insertionPoint];
}

- (DEPortModel *)portModelAndPositionForInsertion:(CGPoint *)outInsertionPoint
{
  __block DEPatchInstance *patchInstance;
  __block DEPortModel *portModel;
  __block BOOL isInputPort = NO;

  // See if we have a focused port
  if (!portModel && _focus.selectedPort) {
    [self.currentContainer
      findPortIdentifier:_focus.selectedPort
               withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                 patchInstance = owner;
                 portModel = port;
                 isInputPort = isInput;
               }];
  }

  // If we found a port, make sure it is visible and on a graph patch.
  if (portModel) {
    if (patchInstance.editorData.hidden || patchInstance.type == DEPatchTypeLayer || portModel.editorData.hidden) {
      patchInstance = nil;
      portModel = nil;
    }
  }

  // If we found a valid port then find the insertion point
  if (portModel && outInsertionPoint) {
    // Get a new point from the port location
    CGPoint newPoint = isInputPort ? [self insertionPointForInputPort:portModel.identifier]
                                   : [self insertionPointForOutputPort:portModel.identifier];
    // Leave space so patches next to each other have some spacing
    newPoint = CGPointMake(newPoint.x + kDEPaddingForClickableSpace, newPoint.y);
    // Set our insertionPoint that was passed in
    *outInsertionPoint = newPoint;
  }
  return portModel;
}

#pragma mark - Events

- (void)keyDown:(NSEvent *)theEvent
{
  // Here we handle a few shortcuts
  // - Enter to rename patch if we have a single selection
  // - CTRL+T to arrange patches for multiple selection
  // - CTRL+T with a comment selected to arrange patches inside the comment

  // Prepare state to make checks later cleaner
  const BOOL ctrlPressed = (theEvent.modifierFlags & NSEventModifierFlagControl) != 0;
  const BOOL enterPressed = theEvent.keyCode == UInt16(kVK_Return);
  const BOOL tPressed = theEvent.keyCode == UInt16(kVK_ANSI_T);
  const BOOL hasSingleSelectedPatch = self.focus.selectedPatches.count == 1;
  const BOOL isPatchEditor = self.focus.target == DEEditorFocusTargetPatch;
  NSArray<NSNumber *> *const selection = self.focus.selectedPatches;

  if (isPatchEditor) {
    if (enterPressed && hasSingleSelectedPatch) {
      // Rename
      [self patchTitleBeganEditing:selection.firstObject.deIdentifierValue];
      return;
    }
    if (ctrlPressed && tPressed && hasSingleSelectedPatch) {
      // See if we have a comment selected
      NSNumber *patchIdentifier = selection.firstObject;
      DEIdentifier patchID = patchIdentifier.deIdentifierValue;
      DECommentPatchView *potentialCommentView = DESafeCastToClass([self viewForPatch:patchID], DECommentPatchView);
      if (potentialCommentView != nil) {
        [self autoLayoutComment:patchID];
        return;
      }
    }
    if (ctrlPressed && tPressed) {
      // See if we have a valid multiple selection
      if (selection.count > 0) {
        [self autoLayoutPatches:selection];
        return;
      }
    }
  }
  [super keyDown:theEvent];
}

- (IBAction)findPatches:(id)sender
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [_patchSearchController beginSearching];
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

// esc
- (void)cancelOperation:(id)sender
{
  if (_focus.target == DEEditorFocusTargetOutputPortDot || _focus.target == DEEditorFocusTargetInputPortDot) {
    // esc on a port => focus patch
    [_currentContainer findPortIdentifier:_focus.selectedPort
                                withBlock:^(DEPortModel *port, DEPatchInstance *parent, BOOL isInput, NSUInteger idx) {
                                  self->_editorInterface.editor.focus = [DEEditorFocus graphPatch:parent.identifier];
                                }];
  } else if (_focus.target == DEEditorFocusTargetPatch) {
    // esc on a patch => none
    _editorInterface.editor.focus = [DEEditorFocus graph];
  }

  [self _closeValueInspectorIfNeeded];
}

- (BOOL)_attemptInsertionWithHotkey:(NSString *)hotkey
                   withModifierMask:(NSEventModifierFlags)modifierMask
                       requiresPort:(BOOL)requiresPort
{
  if (![_controller editorViewCanBeginInsertion:self]) {
    return NO;
  }
  CGPoint insertionPoint = [self mousePositionForInsertion];
  DEPortModel *portModel = [self portModelAndPositionForInsertion:&insertionPoint];
  if (!portModel && requiresPort) {
    return NO;
  }

  // If we HAVE a hotkey but don't get a patch from the patch library we can bail early
  if (hotkey.length > 0 && ![self.patchLibrary patchForHotkey:hotkey withModifierMask:modifierMask port:portModel]) {
    return NO;
  }

  [_controller editorView:self
    beginPatchInsertionAtPoint:insertionPoint
                     portModel:portModel
                   patchHotkey:hotkey
              withModifierMask:modifierMask];
  return YES;
}

- (BOOL)handleKeyboardShortcut:(NSString *)shortcut
              withModifierMask:(NSEventModifierFlags)modifierMask
                    graphPoint:(CGPoint)graphPoint
{
  // Patch insertion hotkeys
  return [self _attemptInsertionWithHotkey:shortcut withModifierMask:modifierMask requiresPort:NO];
}

- (CGPoint)insertionPointForInputPort:(DEIdentifier)portId
{
  // The initial position uses xGridOffset:0 since the actual offset will be calculated
  // in DESinglePatchInsertionController based on the left edge of the existing patch and the actual width of the patch being inserted.
  // We offset by the distance from the first port to the top of the patch.
  return [self _insertionPointRelativeToPort:portId xGridOffset:0 yGridOffset:-2];
}

- (CGPoint)insertionPointForOutputPort:(DEIdentifier)portId
{
  // 1 is the distance needed for one grid space between the patches.
  // We offset by the distance from the first port to the top of the patch.
  return [self _insertionPointRelativeToPort:portId xGridOffset:[DEStyle patchEditorXGridOffset] yGridOffset:-2];
}

- (CGPoint)_insertionPointRelativeToPort:(DEIdentifier)portId
                             xGridOffset:(CGFloat)xGridOffset
                             yGridOffset:(CGFloat)yGridOffset
{
  // Find our focused port
  CGPoint point = [self positionOfPortWithIdentifier:portId];
  if (CGPointEqualToPoint(point, CGPointZero)) {
    DEReportMustFix(@"Couldn't find focused port (%lld) location; there is likely a bug focusing an invalid port.",
                    portId);
    return self.centerInsertionPoint;
  }

  DEPatchPosition pp = [self convertToContentPoint:point];
  DEPatchPosition ppoffset = pp + CGPoint {xGridOffset, yGridOffset};
  return [self suggestPatchPosition:ppoffset];
}

- (void)clipViewDidScroll
{
  [self _updatePatchesOffscreenStatus];

  [self setNeedsLayout];

  if (self.userInitiatedScrollViewBoundsChange) {
    [self handleValueInspectorOutOfBounds];
  }
}

#pragma mark - parent window resizing notifications
/*
 When window is being resized by dragging the corners of the window, the window will send notifications,
 "NSWindowWillStartLiveResizeNotification" and "NSWindowDidEndLiveResizeNotification in sequence.

 When window changes fullscreen mode it will notify us with the following notifications in sequence
 - NSWindowWillEnterFullScreenNotification/NSWindowWillExitFullScreenNotification
 - NSWindowWillStartLiveResizeNotification
 - NSWindowDidEndLiveResizeNotification
 - NSWindowDidEnterFullScreenNotification/NSWindowDidExitFullScreenNotification

 So in the fullscreen mode, we only care about the first and last state (will exit/enter full screen
 and did exit/enter full screen). So we ignore notifications in between because otherwise we get this weird popover jumping
 behaviour because when it's at "EndLiveResize" state the view is not in the final resized position.
 */
- (void)parentWindowWillStartLiveResize:(NSNotification *)notification
{
  if (!self.changingFullscreenMode) {
    [self hideValueInspector];
  }
}

- (void)parentWindowDidEndLiveResize:(NSNotification *)notification
{
  if (!self.changingFullscreenMode) {
    [self showHiddenValueInspector];
  }
}

- (void)parentWindowWillEnterFullScreen:(NSNotification *)notification
{
  self.changingFullscreenMode = YES;
  [self hideValueInspector];
}

- (void)parentWindowDidEnterFullScreen:(NSNotification *)notification
{
  self.changingFullscreenMode = NO;
  [self showHiddenValueInspector];
}

- (void)parentWindowWillExitFullScreen:(NSNotification *)notification
{
  self.changingFullscreenMode = YES;
  [self hideValueInspector];
}

- (void)parentWindowDidExitFullScreen:(NSNotification *)notification
{
  self.changingFullscreenMode = NO;
  [self showHiddenValueInspector];
}

#pragma mark -

- (void)handleValueInspectorOutOfBounds
{
  CGRect loopFocusRect = _valueInspectorFocusRect;
  if (!_valuePopoverController.popoverShown) {
    return;
  }

  if (!CGRectIsNull(loopFocusRect)) {
    if (!CGRectIntersectsRect(_scrollView.documentVisibleRect, loopFocusRect)) {
      [self closeValueInspector:DEValueInspectorAutomaticCloseScrollingOutOfVisibility];
    } else if ([_editorInterface viewerIsDocked]) {
      NSWindow *viewerWindow = [_editorInterface viewerWindow];
      NSWindow *editorWindow = self.window;
      CGRect frame = viewerWindow.frame;
      CGRect viewerFrame = [editorWindow convertRectFromScreen:frame];
      viewerFrame = [self convertRect:viewerFrame fromView:nil];
      viewerFrame = [self convertRect:viewerFrame toView:_scrollView.documentView];

      if (CGRectIntersectsRect(viewerFrame, loopFocusRect)) {
        [self closeValueInspector:DEValueInspectorAutomaticCloseScrollingOutOfVisibility];
      }
    }
  }
}

- (void)ensureRectIsVisibleAndCenter:(CGRect)targetRect
{
  CGRect uncoveredRect = [self uncoveredScrollRect];
  CGFloat x = CGRectGetMinX(targetRect) - CGRectGetMidX(uncoveredRect) + CGRectGetWidth(targetRect) / 2;
  CGFloat y = CGRectGetMinY(targetRect) - CGRectGetMidY(uncoveredRect) + CGRectGetHeight(targetRect) / 2;

  if (uncoveredRect.size.width < targetRect.size.width || uncoveredRect.size.height < targetRect.size.height) {
    // When the rect can't fit, then we want it to center the left hand corner instead
    x = x - CGRectGetWidth(targetRect) / 2;
    y = y - CGRectGetHeight(targetRect) / 2;
  }

  [NSAnimationContext beginGrouping];
  [[NSAnimationContext currentContext] setDuration:0.25];
  NSClipView *clipView = [_scrollView contentView];
  NSPoint newOrigin = CGPoint {x, y};
  [[clipView animator] setBoundsOrigin:newOrigin];
  [NSAnimationContext endGrouping];
}

- (void)ensureRectIsVisible:(CGRect)targetRect
{
  CGRect visibleRect = _scrollView.documentVisibleRect;
  visibleRect.origin.y += 30; // account for search bar height
  visibleRect.size.height -= 30;

  // only scroll to rect if it is not currently visible at all
  if (!CGRectIntersectsRect(targetRect, visibleRect)) {
    [(NSView *)_scrollView.documentView scrollRectToVisible:targetRect];
  }
}

- (CGRect)uncoveredScrollRect
{
  if (![_editorInterface viewerIsDocked]) {
    // If the viewers is not docked in front of the editor then it's not covering the editor
    return CGRect {.size = _scrollView.documentVisibleRect.size};
  } else {
    // We figure out whether the space to the left, right, top, or bottom of the viewer is larger
    // and then will return that rect to provide the largest uncovered rect.
    //
    // +-----+----------+  +----------------+
    // | VWR |          |  |          | VWR |
    // |     |          |  |          |     |
    // |     |   LEFT   |  |  RIGHT   |     |
    // +-----+          |  |          +-----+
    // |     |          |  |          |     |
    // |     |          |  |          |     |
    // +-----+----------+  +----------+-----+
    //
    // +----------------+  +-------+--------+
    // |                |  |  VWR  |        |
    // |     TOP        |  |       |        |
    // |                |  +-------+--------+
    // +----------------+  |                |
    // |        |  VWR  |  |     BOTTOM     |
    // |        |       |  |                |
    // +--------+-------+  +----------------+

    NSWindow *viewerWindow = [_editorInterface viewerWindow];
    NSWindow *editorWindow = self.window;
    CGRect frame = viewerWindow.frame;

    CGRect viewerFrame = [editorWindow convertRectFromScreen:frame];
    viewerFrame = [self convertRect:viewerFrame fromView:nil];
    CGRect bounds = self.bounds;

    CGRect leftRect = CGRect {.size = CGSize {CGRectGetMinX(viewerFrame), bounds.size.height}};
    leftRect = CGRectIntersection(leftRect, bounds);

    CGRect result = leftRect;
    CGFloat maxArea = rectArea(leftRect);

    CGRect rightRect =
      CGRectIntersection(DEEdgeInsetsInsetRect(bounds, NSEdgeInsets {0, CGRectGetMaxX(viewerFrame), 0, 0}), bounds);
    CGRect topRect =
      CGRectIntersection(CGRect {.size = CGSize {bounds.size.width, CGRectGetMinY(viewerFrame)}}, bounds);
    CGRect bottomRect =
      CGRectIntersection(DEEdgeInsetsInsetRect(bounds, NSEdgeInsets {CGRectGetMaxY(viewerFrame), 0, 0, 0}), bounds);

    NSArray *rects = @[ @(rightRect), @(topRect), @(bottomRect) ];

    for (NSValue *value in rects) {
      CGRect rect = [value rectValue];
      CGFloat area = rectArea(rect);
      if (area > maxArea) {
        maxArea = area;
        result = rect;
      }
    }

    return rectDividedByMagnification(result, _scrollView.magnification);
  }
}

- (void)ensurePortIsVisible:(DEIdentifier)port
{
  CGPoint point = [self positionOfPortWithIdentifier:port];
  if (!CGPointEqualToPoint(point, CGPointZero)) {
    [self ensureRectIsVisible:{.origin = point}];
  }
}

- (BOOL)isPatchVisible:(DEIdentifier)patch
{
  CGRect r = [self boundingRectOfPatch:patch];
  if (CGRectIsEmpty(r)) {
    return NO;
  }

  CGRect visibleRect = _scrollView.documentVisibleRect;
  visibleRect.origin.y += 30; // account for search bar height
  visibleRect.size.height -= 30;

  return CGRectIntersectsRect(visibleRect, r);
}

- (void)ensurePatchIsVisibleAndCenter:(DEIdentifier)patch
{
  CGRect r = [self boundingRectOfPatch:patch];
  if (!CGRectIsEmpty(r)) {
    [self ensureRectIsVisibleAndCenter:r];
  }
}

- (void)bouncePatchWithIdentifier:(DEIdentifier)patch
{
  [self _bouncePatchWithIdentifier:patch deferIfNotFound:YES centerPatch:NO];
}

- (void)bounceAndCenterPatchWithIdentifier:(DEIdentifier)patch
{
  [self _bouncePatchWithIdentifier:patch deferIfNotFound:YES centerPatch:YES];
}

- (void)_bouncePatchWithIdentifier:(DEIdentifier)patch
                   deferIfNotFound:(BOOL)deferIfNotFound
                       centerPatch:(BOOL)shouldCenter
{
  // Check if we have patch layout, if not, then defer this as it might not be inserted yet.
  DEPatchViewLayout *patchLayout = [self layoutForPatch:patch];
  if (!patchLayout) {
    // May have just been inserted, so try to find on the next layout.
    if (deferIfNotFound) {
      [_patchesToBounce addObject:@(patch)];
    }
    return;
  }

  // Only center if specified, or if the patch is not currently visible.
  // Do this if we have a patch layout and even if we do not have a view, so that we will move to
  // where the view would be in the patch graph.
  if (shouldCenter || ![self isPatchVisible:patch]) {
    [self ensurePatchIsVisibleAndCenter:patch];
  }

  // Check that we have a view to bounce, if not, then defer this as it might not be inserted yet.
  NSView *view = [self viewForPatch:patch];
  if (!view) {
    if (deferIfNotFound) {
      [_patchesToBounce addObject:@(patch)];
    }
    return;
  }

  // Move to front and animate the bounce.
  [self drawPatchesInFront:@[ @(patch) ]];
  CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"position"];
  animation.duration = 0.08;
  animation.autoreverses = YES;
  animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
  animation.fromValue = [NSValue valueWithPoint:CGPointMake(CGRectGetMinX(view.frame), CGRectGetMinY(view.frame))];
  animation.toValue = [NSValue valueWithPoint:CGPointMake(CGRectGetMinX(view.frame), CGRectGetMinY(view.frame) - 8.f)];
  [view.layer addAnimation:animation forKey:@"shake"];
}

- (void)startAutoscrollingWithMode:(DEEditorViewAutoScrollMode)mode
{
  [self stopAutoscrolling];
  _autoscrollMode = mode;
  _isAutoscrolling = YES;

  _autoscrollTimer = [NSTimer timerWithTimeInterval:0.05
                                         weakTarget:self
                                           selector:@selector(_autoscroll:)
                                           userInfo:nil
                                            repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:_autoscrollTimer forMode:NSRunLoopCommonModes];
}

- (void)stopAutoscrolling
{
  _autoscrollMode = DEEditorViewAutoScrollModeDefault;
  _isAutoscrolling = NO;
  [_autoscrollTimer invalidate];
}

- (void)_autoscroll:(NSTimer *)t
{
  NSEvent *e = [[NSApp currentEvent] copy];

  // When this event type is fired by the system, it creates some weird and undesired movement on the scroll, so do nothing when this happens.
  if (e.type == NSEventTypeAppKitDefined) {
    return;
  }

  BOOL autoscroll = _autoscrollMode != DEEditorViewAutoScrollModeMakingConnection;
  if (!autoscroll) {
    // If we are dragging a connection then only autoscroll when the mouse is actually inside the scrollable area
    NSPoint pointInsideScrollHost = [_scrollView convertPoint:[e locationInWindow] fromView:nil];
    // Outset a tiny bit to still allow autoscrolling
    const CGFloat outset = 20;
    CGRect bounds = CGRectInset(_scrollView.bounds, -outset, -outset);
    // Even less margin on the right, because we don't want it to scroll when someone is dropping a connection to the Inspector
    bounds.size.width -= (outset - 5); // Leave only the 5 points outset on the right
    autoscroll = CGRectContainsPoint(bounds, pointInsideScrollHost);
  }

  if (autoscroll) {
    if ([_scrollView.documentView autoscroll:e]) {
      [self setNeedsLayout];
      [_controller editorViewDidScrollVisibleViewport:_scrollView.documentVisibleRect];
    }
  }
}

- (void)_focusGraphPort:(DEIdentifier)port isInput:(BOOL)isInput
{
  [self.currentContainer findPortIdentifier:port
                                  withBlock:^(DEPortModel *_, DEPatchInstance *parent, BOOL __, NSUInteger ___) {
                                    self->_editorInterface.editor.focus = [DEEditorFocus graphPort:port
                                                                                           onPatch:parent.identifier
                                                                                           isInput:isInput];
                                  }];
}

- (void)_focusGraphPortValue:(DEIdentifier)port
{
  [self.currentContainer findPortIdentifier:port
                                  withBlock:^(DEPortModel *_, DEPatchInstance *parent, BOOL __, NSUInteger ___) {
                                    self->_editorInterface.editor.focus =
                                      [DEEditorFocus graphPortValue:port onPatch:parent.identifier];
                                  }];
}

- (void)_focusGraphSubportValue:(NSUInteger)subport port:(DEIdentifier)port
{
  [self.currentContainer findPortIdentifier:port
                                  withBlock:^(DEPortModel *_, DEPatchInstance *parent, BOOL __, NSUInteger ___) {
                                    self->_editorInterface.editor.focus =
                                      [DEEditorFocus graphSubportValue:subport port:port onPatch:parent.identifier];
                                  }];
}

// Left arrow pressed
- (void)moveLeft:(id)sender
{
  if (_focus.target == DEEditorFocusTargetOutputPortDot) {
    // Switch to inputs
    DEPatchGraphFoundPortBlock resultBlock =
      ^(DEPortModel *port, DEPatchInstance *parent, BOOL isInput, NSUInteger idx) {
        if (isInput) {
          DECReportMustFix(@"Focus was on outputs but had input port focused");
          return;
        }
        NSArray *searchInputs = DEPreferences.showHiddenPatchesAndPorts ? parent.inputs : parent.visibleInputs;
        NSUInteger count = searchInputs.count;
        if (count > 0) {
          DEPortModel *nextModel = searchInputs[std::min(idx, count - 1)];
          [self _focusGraphPort:nextModel.identifier isInput:YES];
        }
      };
    [_currentContainer.patchGraph findPortWithIdentifier:_focus.selectedPort withFoundBlock:resultBlock];
  } else if (_focus.target == DEEditorFocusTargetInputPortDot || _focus.target == DEEditorFocusTargetInputPortValue) {
    // Find a connection into this port
    DEConnectionModel *connection = [_currentContainer findConnectionToInputPort:_focus.selectedPort];
    if (connection) {
      [self _focusGraphPort:connection.fromPort isInput:NO];
    } else {
      DLogVerbose(@"TODO: Raycast to visually leftward port");
    }
  } else if (_focus.target == DEEditorFocusTargetPatch) {
    DEPortModel *firstInputPort = [[self _firstSelectedPatch].inputs firstObject];
    if (firstInputPort) {
      [self _focusGraphPort:firstInputPort.identifier isInput:YES];
    }
  }
}

// Left arrow pressed
- (void)moveRight:(id)sender
{
  if (_focus.target == DEEditorFocusTargetInputPortDot || _focus.target == DEEditorFocusTargetInputPortValue) {
    // Switch to outputs
    DEPatchGraphFoundPortBlock resultBlock =
      ^(DEPortModel *port, DEPatchInstance *parent, BOOL isInput, NSUInteger idx) {
        if (!isInput) {
          DECReportMustFix(@"Focus was on inputs but had output port focused");
          return;
        }
        NSArray *searchOutputs = DEPreferences.showHiddenPatchesAndPorts ? parent.outputs : parent.visibleOutputs;
        NSUInteger count = searchOutputs.count;
        if (count > 0) {
          DEPortModel *nextModel = searchOutputs[std::min(idx, count - 1)];
          [self _focusGraphPort:nextModel.identifier isInput:NO];
        }
      };
    [_currentContainer.patchGraph findPortWithIdentifier:_focus.selectedPort withFoundBlock:resultBlock];
  } else if (_focus.target == DEEditorFocusTargetOutputPortDot) {
    BOOL found = NO;
    for (DEConnectionModel *connection in _currentContainer.patchGraph.connections) {
      if (connection.fromPort == _focus.selectedPort) {
        [self _focusGraphPort:connection.toPort isInput:YES];
        found = YES;
        break;
      }
    }
    if (!found) {
      DLogVerbose(@"TODO: Raycast to visually rightward port");
    }
  } else if (_focus.target == DEEditorFocusTargetPatch) {
    DEPortModel *firstOutputPort = [[self _firstSelectedPatch].outputs firstObject];
    if (firstOutputPort) {
      [self _focusGraphPort:firstOutputPort.identifier isInput:NO];
    }
  }
}

- (void)moveUp:(id)sender
{
  if (_focus.target == DEEditorFocusTargetOutputPortDot || _focus.target == DEEditorFocusTargetInputPortDot ||
      _focus.target == DEEditorFocusTargetInputPortValue) {
    DEPatchGraphFoundPortBlock resultBlock =
      ^(DEPortModel *port, DEPatchInstance *parent, BOOL isInput, NSUInteger idx) {
        NSArray *ports;
        if (DEPreferences.showHiddenPatchesAndPorts) {
          ports = isInput ? parent.inputs : parent.outputs;
        } else {
          ports = isInput ? parent.visibleInputs : parent.visibleOutputs;
        }
        NSInteger count = ports.count;
        DEPortModel *nextModel = ports[(idx + count - 1) % count];
        [self _focusGraphPort:nextModel.identifier isInput:isInput];
      };
    [_currentContainer.patchGraph findPortWithIdentifier:_focus.selectedPort withFoundBlock:resultBlock];
  } else if (_focus.target == DEEditorFocusTargetPatch) {
    DLogVerbose(@"TODO: move patch up visually? Select next patch?");
  }
}

- (void)moveDown:(id)sender
{
  if (_focus.target == DEEditorFocusTargetOutputPortDot || _focus.target == DEEditorFocusTargetInputPortDot ||
      _focus.target == DEEditorFocusTargetInputPortValue) {
    DEPatchGraphFoundPortBlock resultBlock =
      ^(DEPortModel *port, DEPatchInstance *parent, BOOL isInput, NSUInteger idx) {
        NSArray *ports;
        if (DEPreferences.showHiddenPatchesAndPorts) {
          ports = isInput ? parent.inputs : parent.outputs;
        } else {
          ports = isInput ? parent.visibleInputs : parent.visibleOutputs;
        }
        NSInteger count = ports.count;
        DEPortModel *nextModel = ports[(idx + count + 1) % count];
        [self _focusGraphPort:nextModel.identifier isInput:isInput];
      };
    [_currentContainer.patchGraph findPortWithIdentifier:_focus.selectedPort withFoundBlock:resultBlock];
  } else if (_focus.target == DEEditorFocusTargetPatch) {
    DLogVerbose(@"TODO: move patch up visually? Select next patch?");
  }
}

- (void)moveRightAndModifySelection:(id)sender
{
  [self _cycleConnectedInputsForward:YES];
}

- (void)moveLeftAndModifySelection:(id)sender
{
  [self _cycleConnectedInputsForward:NO];
}

- (void)_cycleConnectedInputsForward:(BOOL)forward
{
  if (_focus.target != DEEditorFocusTargetInputPortDot) {
    return;
  }

  DEConnectionModel *current = [_currentContainer findConnectionToInputPort:_focus.selectedPort];
  if (!current) {
    return;
  }

  // Use the same connection order as moveRight: and skip inputs that aren't displayed in the graph.
  NSArray<DEConnectionModel *> *connections = [_currentContainer findConnectionsFromOutputPort:current.fromPort];
  NSUInteger index = [connections indexOfObjectIdenticalTo:current];
  if (index == NSNotFound) {
    return;
  }

  for (NSUInteger step = 1; step < connections.count; ++step) {
    NSUInteger offset = forward ? step : connections.count - step;
    DEConnectionModel *next = connections[(index + offset) % connections.count];
    if (_portPositions.contains(next.toPort)) {
      [self _focusGraphPort:next.toPort isInput:YES];
      return;
    }
  }
}

- (void)centerRect:(CGRect)rect
{
  CGFloat W = _scrollView.contentView.documentVisibleRect.size.width;
  CGFloat H = _scrollView.contentView.documentVisibleRect.size.height;

  CGFloat w = rect.size.width;
  CGFloat h = rect.size.height;

  CGFloat x = rect.origin.x;
  CGFloat y = rect.origin.y;

  CGFloat Sx = x - (W / 2. - w / 2.);
  CGFloat Sy = y - (H / 2. - h / 2.);

  [[_scrollView documentView] scrollPoint:{Sx, Sy}];
}

- (NSSet<NSNumber *> *)_layerIdentifiersFromContainer
{
  return [self.currentContainer.patchGraph.patches mapToSet:^id _Nullable(DEPatchInstance *_Nonnull obj) {
    if (!obj.isLayer) {
      return @(obj.identifier);
    }
    return nil;
  }];
}

- (void)centerAllPatchesInDisplayOfSize:(CGSize)displaySize
{
  NSSet<NSNumber *> *subPatches = [self _layerIdentifiersFromContainer];

  CGRect boundingRect = [self boundingRectOfPatches:subPatches];
  [self centerRect:boundingRect];

  // If the bounding rect doesn't fit in the expected display size, we can zoom out.
  const CGFloat boundingWidth = boundingRect.size.width;
  const CGFloat boundingHeight = boundingRect.size.height;
  if (!CGRectContainsRect(CGRectMake(0., 0., displaySize.width, displaySize.height),
                          CGRectMake(0., 0., boundingWidth, boundingHeight))) {
    CGFloat zoomOutFactorX = boundingWidth / displaySize.width;
    CGFloat zoomOutFactorY = boundingHeight / displaySize.height;
    [self magnifyAndNotifyScrollContainer:self.magnification / std::max(zoomOutFactorX, zoomOutFactorY)];
  }
}

- (IBAction)centerSelection:(id)sender
{
  NSSet<NSNumber *> *currentSubpatches;
  if (_focus.selectedPatches.count == 0) {
    currentSubpatches = [self _layerIdentifiersFromContainer];
  } else {
    currentSubpatches = [NSSet setWithArray:_focus.selectedPatches];
  }

  CGRect boundingRect = [self boundingRectOfPatches:currentSubpatches];
  [self centerRect:boundingRect];
}

- (IBAction)zoomIn:(id)sender
{
  CGFloat delta = self.magnification >= 1 ? 0.5 : 0.25;
  [self magnifyAndNotifyScrollContainer:self.magnification + delta];
}

- (IBAction)zoomOut:(id)sender
{
  CGFloat delta = self.magnification > 1 ? 0.5 : 0.25;
  [self magnifyAndNotifyScrollContainer:self.magnification - delta];
}

- (IBAction)zoom100:(id)sender
{
  [self magnifyAndNotifyScrollContainer:1.0];
}

- (void)magnifyAndNotifyScrollContainer:(CGFloat)magnification
{
  self.magnification = magnification;
  [self updateContentsScale];
  [self updateOverlayForMagnification];
}

- (void)scrollViewZoomingWithGestureRecognizer:(NSMagnificationGestureRecognizer *)sender
{
  if (@available(macOS 15.0, *)) {
    // See comment at creation of gesture recognizer that calls this method. It is only used
    // before macOS 15, so gating here for clarity on behavior.
  } else {
    switch (sender.state) {
      case NSGestureRecognizerStateBegan: {
        [self _handleScrollViewWillStartLiveZoom];
        _magnificationGestureStart = sender.magnification;
        break;
      }
      case NSGestureRecognizerStateChanged: {
        CGFloat magnification = sender.magnification - _magnificationGestureStart + self.magnification;
        _magnificationGestureStart = sender.magnification;
        magnification = std::max(magnification, _scrollView.minMagnification);
        magnification = std::min(magnification, _scrollView.maxMagnification);
        NSPoint point = [_scrollView.documentView convertPoint:[sender locationInView:_scrollView]
                                                      fromView:_scrollView];
        [_scrollView setMagnification:magnification centeredAtPoint:point];
        [self updateContentsScale];
        [self updateOverlayForMagnification];
        break;
      }
      case NSGestureRecognizerStateEnded:
      case NSGestureRecognizerStateCancelled:
      case NSGestureRecognizerStateFailed: {
        [self _handleScrollViewDidEndLiveZoom];
        break;
      }
      case NSGestureRecognizerStatePossible:
        break;
      default:
        break;
    }
  }
}

- (void)scrollViewWillBeginScrolling:(NSNotification *)notification
{
  self.userInitiatedScrollViewBoundsChange = YES;
}

- (void)scrollViewDidEndScrolling:(NSNotification *)notification
{
  self.userInitiatedScrollViewBoundsChange = NO;
}

- (void)scrollViewWillStartLiveZoom:(NSNotification *)notification
{
  // NOTE: Below macOS 15, this logic is handled in scrollViewZoomingWithGestureRecognizer:.
  if (@available(macOS 15.0, *)) {
    [self _handleScrollViewWillStartLiveZoom];
  }
}

- (void)scrollViewDidEndLiveZoom:(NSNotification *)notification
{
  // NOTE: Below macOS 15, this logic is handled in scrollViewZoomingWithGestureRecognizer:.
  if (@available(macOS 15.0, *)) {
    [self _handleScrollViewDidEndLiveZoom];
  }

  self.magnification = _scrollView.magnification;
  [self updateContentsScale];
  [self updateOverlayForMagnification];
}

#pragma mark - DEJavascriptPatchRequestManagerDelegate

- (void)javascriptPatchRequestManager:(DEJavascriptPatchRequestManager *)manager
    didBeginRequestForPatchIdentifier:(DEIdentifier)patchIdentifier
{
  DEPatchView *view = _patchViews[patchIdentifier];
  if (DEJavascriptPatchView *jsView = DESafeCastToClass(view, DEJavascriptPatchView)) {
    jsView.isProcessingAIRequest = YES;
  }
}

- (void)javascriptPatchRequestManager:(DEJavascriptPatchRequestManager *)manager
      didEndRequestForPatchIdentifier:(DEIdentifier)patchIdentifier
{
  DEPatchView *view = _patchViews[patchIdentifier];
  if (DEJavascriptPatchView *jsView = DESafeCastToClass(view, DEJavascriptPatchView)) {
    jsView.isProcessingAIRequest = NO;
  }
}

- (void)_handleScrollViewWillStartLiveZoom
{
  self.userInitiatedScrollViewBoundsChange = YES;
}

- (void)_handleScrollViewDidEndLiveZoom
{
  self.userInitiatedScrollViewBoundsChange = NO;

  const int32_t marker = QPLOrigamiStudioModule.PATCH_GRAPH_ZOOM_END;
  auto randomInstanceKey = random();
  QPLMarkerStart(marker, randomInstanceKey);

  // zooming is finished at the end of next run loop when everything has been redrawn
  dispatch_async(dispatch_get_main_queue(), ^{
    QPLMarkerEnd(marker, randomInstanceKey, PerfLoggerActions.SUCCESS);
  });
}

- (void)floatingWindowDidMove:(NSNotification *)notification
{
  [self handleValueInspectorOutOfBounds];
}

- (void)floatingWindowDidResize:(NSNotification *)notification
{
  [self handleValueInspectorOutOfBounds];
}

- (DEPatchInstance *)_firstSelectedPatch
{
  for (NSNumber *patchID in _focus.selectedPatches) {
    if (auto subpatch = [_currentContainer.patchGraph findPatchWithIdentifier:patchID.deIdentifierValue]) {
      return subpatch;
    }
  }
  return nil;
}

- (void)setFocus:(DEEditorFocus *)focus
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_focus, focus);
  _focus = focus;
  [self updateSearchResultsWithFocus:_focus];
  [_overlayConnectionsView updateWithFocus:focus];
  [self _invalidatePropertiesForAllPatchViews];
}

- (void)setContainerLoopIndex:(NSUInteger)loopIndex loopCount:(NSUInteger)loopCount
{
  [_controller.navigationBarView setContainerLoopIndex:loopIndex loopCount:loopCount];
}

- (void)setWirelessBroadcastState:(DEWirelessBroadcastState *)wirelessBroadcastState
{
  DSetterReturnIfEqualObjects(_wirelessBroadcastState, wirelessBroadcastState);
  _wirelessBroadcastState = wirelessBroadcastState;
  [self _invalidatePropertiesForAllPatchViews];
}

- (void)setLayerToPatchesState:(DELayerToPatchesState *)layerToPatchesState
{
  DSetterReturnIfEqualObjects(_layerToPatchesState, layerToPatchesState);
  _layerToPatchesState = [layerToPatchesState copy];
  [_patchSearchController refreshSearchResults];
}

- (void)setEvaluationTimes:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
{
  const CGFloat containerEvaluationTime = [evaluationTimes[@(self.currentContainer.identifier)] doubleValue];
  [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull patchView, BOOL *_Nonnull stop) {
    if (containerEvaluationTime > 0.) {
      // Container evaluation time so set on patches as a percent of total time.
      const CGFloat patchEvaluationTime = [evaluationTimes[identifier] doubleValue];
      patchView.evaluationPercent = patchEvaluationTime / containerEvaluationTime;
    } else {
      // No container evaluation time, so clear all evaluation times.
      patchView.evaluationPercent = std::nullopt;
    }
  }];
}

- (void)updateSearchResultsWithFocus:(DEEditorFocus *)focus
{
  const BOOL hasFocus = focus.target == DEEditorFocusTargetSearchBar;
  const BOOL isSearching = hasFocus || ![_controller.navigationBarView isSearchBarEmpty];
  [_controller.navigationBarView setIsSearching:isSearching hasFocus:hasFocus];
  if (!isSearching) {
    [_patchSearchController endSearching];

    // If we have search results and our focus changes then see if we can update our current search index
    // to match the patch we just selected. This means that when re-focusing the search bar we won't jump around unexpectedly
    if (_patchSearchController.currentSearchResults.count > 0) {
      if (_focus.selectedPatch != DEIdentifierInvalid) {
        NSUInteger indexOfPatchInSearchResults =
          [_patchSearchController.currentSearchResults indexOfObject:@(_focus.selectedPatch)];
        if (indexOfPatchInSearchResults != NSNotFound) {
          [_patchSearchController updateSearchResultsWithResultAtIndex:indexOfPatchInSearchResults];
        }
      }
    }
  }
}

- (void)maybeCloseValueInspector
{
  bool hide = _inserting;

  if (hide) {
    [self closeValueInspector:DEValueInspectorAutomaticCloseInsertingPatch];
  }
}

- (void)setFullLoopValues:(NSDictionary<NSNumber *, NSArray<DEValue *> *> *)fullLoopValues
{
  // Check for pending "Output to Loop Builder" action BEFORE the early return
  if (_pendingLoopBuilderPortID != DEIdentifierInvalid && _pendingLoopBuilderPatch != nil) {
    NSArray<DEValue *> *values = fullLoopValues[@(_pendingLoopBuilderPortID)];
    [self _executeOutputToLoopBuilderWithValues:values portID:_pendingLoopBuilderPortID patch:_pendingLoopBuilderPatch];
    _pendingLoopBuilderPortID = DEIdentifierInvalid;
    _pendingLoopBuilderPatch = nil;
    [self updateVisibleLoopPorts];
  }

  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_fullLoopValues,
                                                                                        fullLoopValues);

  _fullLoopValues = fullLoopValues;

  if (_valuePopoverController && _valuePopoverController.dictionaryPortId != DEIdentifierInvalid) {
    NSArray<DEValue *> *fullLoopValuesForPort =
      [self valuesForValueInspector:_valuePopoverController.valueInspector.portModel];
    [_valuePopoverController setValues:fullLoopValuesForPort];
  }

  // update all detached value inspectors
  [_detachedValueInspectors enumerateKeysAndObjectsUsingBlock:^(NSNumber *_Nonnull key,
                                                                DEValueInspectorViewController *_Nonnull inspectorVC,
                                                                BOOL *_Nonnull stop) {
    NSArray<DEValue *> *fullLoopValuesForPort = [self valuesForValueInspector:inspectorVC.portModel];
    [inspectorVC setValues:fullLoopValuesForPort];
  }];
}

- (NSArray<DEValue *> *)valuesForValueInspector:(DEPortModel *)port
{
  NSArray *fullLoopValuesForPort = _fullLoopValues[@(port.identifier)];
  if (fullLoopValuesForPort.count == 0) {
    DEValue *value = [_portValuesManager valueGetterPortValueForPort:port];
    if (value) {
      fullLoopValuesForPort = @[ value ];
    }
  }
  return fullLoopValuesForPort;
}

- (void)hideValueInspector
{
  if (!_valuePopoverController.popoverShown) {
    return;
  }
  // Close the popover and also ignore popover delegate methods for now since we are not really closing for the popover entirely
  [_valuePopoverController hideValueInspector];
}

- (void)showHiddenValueInspector
{
  // Reassigning popover delegate so we are getting notified popover changes;
  [_valuePopoverController showValueInspector:self];
  [self positionValueInspector:NSZeroPoint];
  [self handleValueInspectorOutOfBounds];
}

- (void)setValueFormatter:(DEValueFormatter *)valueFormatter
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_valueFormatter,
                                                                                        valueFormatter);

  _valueFormatter = valueFormatter;
  [self _invalidatePropertiesForAllPatchViews];
}

#pragma mark - Loop Counts

- (void)updatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
  if (!DEPreferences.showPatchLoopCounts) {
    return;
  }

  [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull patchView, BOOL *_Nonnull stop) {
    if (NSNumber *patchLoopCount = patchLoopCounts[identifier]; patchLoopCount != nil) {
      patchView.loopCount = patchLoopCount.unsignedIntegerValue;
    }
  }];
}

#pragma mark - Insertion

- (CGRect)insertionFrameForPoint:(CGPoint)insertionPoint
{
  CGRect rect = CGRect {.origin = [self convertFromContentPoint:insertionPoint],
                        .size = [DEDefaultPatchViewLayout patchSizeForInsertion]};
  // Offset the rect slightly for our selection frame in vertical direction
  // as the picker can either show above or below the patch
  return CGRectInset(rect, 0, -12);
}

- (void)beginInsertionAtPoint:(CGPoint)insertionPoint
{
  DEReportMustFixIf(_inserting, @"Attempted to begin inserting when inserting already began.");
  if (_inserting) {
    return;
  }

  _inserting = YES;
  _insertionPoint = insertionPoint;
  _insertionTargetView.frame = [self insertionFrameForPoint:insertionPoint];

  [self maybeCloseValueInspector];
}

- (void)beginInsertion
{
  [_editorInterface presentPatchPickerForCurrentFocus];
}

- (void)endInsertion
{
  DEReportMustFixIfNot(_inserting, @"Attempted to end inserting when inserting not already began.");
  if (!_inserting) {
    return;
  }

  // Restore back to the source-of-truth current container
  self.currentContainer = _editorInterface.editor.currentContainer;

  _inserting = NO;
  _insertionPoint = CGPointZero;
  self.insertionPatchIDs = @[];
  self.customInsertionView = nil;

  [self maybeCloseValueInspector];
  [self _hideAnimatedOutlineView];
}

- (void)layoutCustomInsertionViewWithSize:(CGSize)size
                       centerHorizontally:(BOOL)centerX
                               vertically:(BOOL)centerY
                    additionalPatchOffset:(CGPoint)additionalPatchOffset
{
  CGPoint origin = [self originInEditorPosition:self.insertionPoint];
  CGPoint offset = {
    centerX ? size.width / 2 : 0,
    centerY ? size.height / 2 : 0,
  };
  _customInsertionView.frame = {{origin.x - offset.x, origin.y - offset.y}, size};
  // Also adjust our inserted patches so they're centered inside of our view
  const CGSize currentBoundingSize = self.boundingRectOfInsertionPatches.size;
  const CGSize patchOffset = {
    ((_customInsertionView.bounds.size.width - currentBoundingSize.width) / 2) + additionalPatchOffset.x,
    ((_customInsertionView.bounds.size.height - currentBoundingSize.height) / 2) + additionalPatchOffset.y};
  [self _updateLayoutsBy:^DEPatchViewLayout *(DEIdentifier identifier, DEPatchViewLayout *layout, BOOL *stop) {
    if ([_insertionPatchIDs containsObject:@(identifier)]) {
      layout = [layout layoutWithOrigin: {(layout.frame.origin.x - offset.x) + patchOffset.width,
                                          layout.frame.origin.y + patchOffset.height}];
    }
    return layout;
  }];
  [self _updateInsertionBoundingRect];
}

- (NSView *)insertionTargetView
{
  return _insertionTargetView;
}

- (void)setInsertionPatchIDs:(NSArray<NSNumber *> *)insertionPatchIDs
{
  DSetterReturnIfEqualObjects(_insertionPatchIDs, insertionPatchIDs) NSArray<NSNumber *> *const previousInsertionIDs =
    _insertionPatchIDs;
  _insertionPatchIDs = insertionPatchIDs;
  _overlayConnectionsView.insertedPatches = insertionPatchIDs;

  for (NSNumber *identifier in previousInsertionIDs) {
    [self _updatePatchViewProperties:_patchViews[identifier.deIdentifierValue]];
  }
  for (NSNumber *identifier in _insertionPatchIDs) {
    [self _updatePatchViewProperties:_patchViews[identifier.deIdentifierValue]];
  }
  [self _showInsertionOutlineIfNeeded];
}

- (void)setInsertionPatchIsSuggested:(BOOL)insertionPatchIsSuggested
{
  DSetterReturnIfSameValue(_insertionPatchIsSuggested, insertionPatchIsSuggested);
  _insertionPatchIsSuggested = insertionPatchIsSuggested;
  [_insertionOutlineView
    updateStyle:insertionPatchIsSuggested ? DEAnimatedOutlineStyleAISuggestedPatch : DEAnimatedOutlineStyleNormalPatch];
}

- (void)setInsertedPatchesAreHidden:(BOOL)insertedPatchesAreHidden
{
  DSetterReturnIfSameValue(_insertedPatchesAreHidden, insertedPatchesAreHidden);
  _insertedPatchesAreHidden = insertedPatchesAreHidden;
  _overlayConnectionsView.hideInsertedConnections = insertedPatchesAreHidden;
  for (NSNumber *identifier in _insertionPatchIDs) {
    [self _updatePatchViewProperties:_patchViews[identifier.deIdentifierValue]];
  }
}

- (void)setCustomInsertionView:(NSView *)customInsertionView
{
  DSetterReturnIfEqualObjects(_customInsertionView, customInsertionView);
  [_customInsertionView removeFromSuperview];
  _customInsertionView = customInsertionView;
  [_patchesView addSubview:_customInsertionView];
  [self _showInsertionOutlineIfNeeded];
}

#pragma mark - Patch Search

- (DEPatchInstance *)patchInstanceForGraphPoint:(CGPoint)point
{
  return [self patchAtPoint:point];
}

#pragma mark - Actions

// Make a box around the given patches
- (void)commentAroundPatches:(NSArray<NSNumber *> *)patches
{
  // Find the rect of the current selection
  CGRect br = [self boundingRectOfPatches:patches];
  CGRect commentRect = [self convertToContentRect:br];
  [_controller addCommentPatchInRect:commentRect];
}

- (void)commentAroundPatches:(NSArray<NSNumber *> *)patches withComment:(NSString *)comment
{
  CGRect br = [self boundingRectOfPatches:patches];
  CGRect commentRect = [self convertToContentRect:br];
  [_controller addCommentPatchInRect:commentRect commentTitle:comment];
}

- (IBAction)commentPatches:(id)sender
{
  [self commentAroundPatches:_focus.selectedPatches];
}

- (void)showValueInspectorForPort:(DEIdentifier)selectedPort
                         forPatch:(DEIdentifier)patchId
                          atPoint:(NSPoint)point
                    isLoopedValue:(BOOL)isLoopedValue
{
  // Find the current port
  if (selectedPort == DEIdentifierInvalid || _valuePopoverController.dictionaryPortId == selectedPort) {
    return;
  }

  // Bounce detached popup for the port if it already exists
  if (DEValueInspectorViewController *inspectorVC = _detachedValueInspectors[@(selectedPort)]) {
    NSView *view = inspectorVC.view;
    if (view) {
      _overlayConnectionsView.highlightedConnection = nil;
      CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"frameOrigin"];
      animation.duration = 0.08;
      animation.autoreverses = YES;
      animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
      animation.fromValue =
        [NSValue valueWithPoint:CGPointMake(CGRectGetMinX(view.window.frame), CGRectGetMinY(view.window.frame))];
      animation.toValue =
        [NSValue valueWithPoint:CGPointMake(CGRectGetMinX(view.window.frame), CGRectGetMinY(view.window.frame) + 8.f)];
      [view.window setAnimations:[NSDictionary dictionaryWithObject:animation forKey:@"frameOrigin"]];
      [[view.window animator] setFrameOrigin:[view.window frame].origin];
    }
    return;
  }

  [self.currentContainer
    findPortIdentifier:selectedPort
             withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
               CGRect boundingRect = [self portAnchorRect:port.identifier];
               if (CGRectIsEmpty(boundingRect)) {
                 return;
               }

               if (!self->_valuePopoverController) {
                 NSArray<DEValue *> *fullLoopValuesForPort = [self valuesForValueInspector:port];

                 DEValueInspectorPopoverController *popoverController = [[DEValueInspectorPopoverController alloc]
                    initWithDelegate:self
                             patchId:patchId
                           portModel:port
                              values:fullLoopValuesForPort
                     modelController:self->_editorInterface.modelController
                     resourceManager:self->_resourceManager
                      valueFormatter:self->_valueFormatter
                           container:self->_currentContainer
                   selectedLoopIndex:self->_editorInterface.editor.visibleLoopIndex
                       isLoopedValue:isLoopedValue
                             isInput:isInput];
                 DEValueInspectorViewController *valueInspector = popoverController.valueInspector;

                 // if single value, get the from patch
                 if (!isLoopedValue) {
                   DEConnectionModel *const connection =
                     [self->_currentContainer findConnectionToInputPort:port.identifier];
                   if (connection) {
                     DEPatchInstance *const patchModel =
                       [self->_currentContainer.patchGraph findPatchWithIdentifier:connection.fromPatch];
                     valueInspector.name = patchModel.name;
                   } else {
                     valueInspector.name = owner.name;
                   }

                   [self.currentContainer
                     findPortIdentifier:connection.fromPort
                              withBlock:^(
                                DEPortModel *fromPortModel, DEPatchInstance *parent, BOOL __, NSUInteger ___) {
                                valueInspector.portModel = fromPortModel;
                              }];
                 } else {
                   valueInspector.name = owner.name;
                   valueInspector.portModel = port;
                 }
                 self->_valuePopoverController = popoverController;
               }
               [self positionValueInspector:point];

               // ensure all observed ports are set visible
               [self updateVisibleLoopPorts];
             }];
}

- (void)positionValueInspector:(NSPoint)point
{
  if (!_valuePopoverController) {
    // Don't process if value inspector doesn't exist
    return;
  }

  DEIdentifier portId = _valuePopoverController.dictionaryPortId;
  CGRect boundingRect = [self portAnchorRect:portId];
  NSRectEdge edge = NSRectEdgeMaxX;
  if (!NSEqualPoints(point, NSZeroPoint)) {
    boundingRect.origin = point;
    edge = NSRectEdgeMinY;
  }
  [_valuePopoverController showRelativeToRect:boundingRect ofView:_patchesView preferredEdge:edge];
  _valueInspectorFocusRect = boundingRect;
}

- (CGRect)portAnchorRect:(DEIdentifier)portId
{
  return CGRectInset({.origin = [self positionOfPortWithIdentifier:portId]}, -5, -5);
}

- (void)_closeValueInspectorIfNeeded
{
  if (_valuePopoverController) {
    [self closeValueInspector:DEValueInspectorAutomaticCloseUnknown];
  }
}

- (void)closeValueInspector:(DEValueInspectorCloseReason)reason
{
  _valueInspectorFocusRect = CGRectNull;

  if (_valuePopoverController) {
    if (reason != DEValueInspectorAutomaticCloseDetachedWindow) {
      // If this was closed and not detached, make sure that an entry is not stuck in _detachedValueInspectors as one
      // will be created if it might start to but not actually detach (e.g. when clicking but not dragging in popover.)
      [_detachedValueInspectors removeObjectForKey:@(_valuePopoverController.dictionaryPortId)];
    }

    // CAREFUL! When the popover is closed we get a delegate callback
    // that the popover closed, which might trigger this method in a
    // re-entrant way. We avoid bugs by updating the ivars first before
    // triggering any callbacks.
    DEValueInspectorPopoverController *popoverController = _valuePopoverController;
    _valuePopoverController = nil;

    _overlayConnectionsView.highlightedConnection = nil;
    [_overlayConnectionsView layout];
    [self trackValueInspectorClose:reason];
    [popoverController
      closePopover]; // This will call a delegate method, which can call closeValueInspector again re-entrant
  }
}

- (void)trackValueInspectorClose:(DEValueInspectorCloseReason)reason
{
  NSString *closeReason = @"unknown";
  switch (reason) {
    case DEValueInspectorCloseUserClickCloseButton:
      closeReason = @"closeByUserClickCloseButton";
      break;
    case DEValueInspectorAutomaticCloseByDraggingPatch:
      closeReason = @"automaticCloseByDraggingPatch";
      break;
    case DEValueInspectorAutomaticCloseOpenAnotherLoop:
      closeReason = @"automaticCloseByOpenAnotherValue";
      break;
    case DEValueInspectorAutomaticCloseNoLongerLoop:
      closeReason = @"automaticCloseBecauseNoLongerLoop";
      break;
    case DEValueInspectorAutomaticCloseOpenAnotherPopover:
      closeReason = @"automaticCloseByOpenAnotherPopover";
      break;
    case DEValueInspectorAutomaticCloseScrollingOutOfVisibility:
      closeReason = @"automaticCloseByScrollingOutOfVisibility";
      break;
    case DEValueInspectorAutomaticCloseInsertingPatch:
      closeReason = @"automaticCloseByInsertingPatch";
      break;
    case DEValueInspectorAutomaticCloseByViewer:
      closeReason = @"automaticCloseByViewer";
      break;
    case DEValueInspectorAutomaticCloseUnknown:
      closeReason = @"automaticCloseUnknown";
      break;
    case DEValueInspectorAutomaticCloseNoLongerPort:
      closeReason = @"automaticCloseNoLongerPort";
      break;
    case DEValueInspectorAutomaticCloseDetachedWindow:
      closeReason = @"automaticCloseDetachedWindow";
      break;
    case DEValueInspectorAutomaticCloseByDraggingPort:
      closeReason = @"automaticCloseByDraggingPort";
      break;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEValueInspectorCloseReason, reason);
      break;
  }

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.LoopBuilderInspectorOpened
                                           userInfo:@{@"close_reason" : closeReason}];
  [[DEFalcoAnalytics sharedAnalytics] logLoopBuilderInspectorOpened:closeReason];
}

- (BOOL)valueInspectorIsOpen
{
  return (_valuePopoverController != nil);
}

- (void)closeDetachedPopoversForPorts:(NSArray<NSNumber *> *)portIDs
{
  for (NSNumber *portID in portIDs) {
    if (DEValueInspectorViewController *valueInspector = _detachedValueInspectors[portID]) {
      [valueInspector closeDetachedWindow];
      // The close should come back via windowDidClose: to remove this, but let's just make sure.
      [_detachedValueInspectors removeObjectForKey:portID];
    }
  }
}

#pragma mark - NSPopoverDelegate
// NSPopover delegates don't get called when we temporary close/hide the popover

- (void)popoverDidClose:(NSNotification *)notification
{
  DEValueInspectorCloseReason inspectorCloseReason = DEValueInspectorCloseUserClickCloseButton;
  // If the close reason is the detach, trigger our detach method on the detached inspector.
  NSString *popoverCloseReason = [notification.userInfo valueForKey:NSPopoverCloseReasonKey];

  if (popoverCloseReason == NSPopoverCloseReasonDetachToWindow) {
    DEValueInspectorViewController *detachedInspectorVC =
      _detachedValueInspectors[@(_valuePopoverController.dictionaryPortId)];
    [detachedInspectorVC updateForDetachedWindow];
    inspectorCloseReason = DEValueInspectorAutomaticCloseDetachedWindow;
  }

  if (_valuePopoverController) {
    [self trackValueInspectorClose:DEValueInspectorAutomaticCloseUnknown];
  }

  [self closeValueInspector:inspectorCloseReason];
  [self updateVisibleLoopPorts];
}

- (BOOL)popoverShouldDetach:(NSPopover *)popover
{
  return YES;
}

- (NSWindow *)detachableWindowForPopover:(NSPopover *)popover
{
  NSWindow *window = [DEValueInspectorPopoverController detachableWindowForPopover:popover];
  window.delegate = self;

  // Grab and store as the detached value inspector from the window
  if (auto valueInspector = DESafeCastToClass(window.contentViewController, DEValueInspectorViewController)) {
    _detachedValueInspectors[@(valueInspector.dictionaryPortId)] = valueInspector;
  }

  return window;
}

- (void)updateVisibleLoopPorts
{
  NSSet<NSNumber *> *set = [NSSet setWithArray:[_detachedValueInspectors allKeys]];
  if (_valuePopoverController) {
    set = [set setByAddingObject:@(_valuePopoverController.dictionaryPortId)];
  }
  [_editorInterface.editor setVisibleLoopPorts:set];
}

#pragma mark - Scaling

- (CGFloat)magnification
{
  return _scrollView.magnification;
}

- (void)setMagnification:(CGFloat)magnification
{
  _scrollView.magnification = magnification;
  [self handleValueInspectorOutOfBounds];

  [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull patchView, BOOL *_Nonnull stop) {
    patchView.magnification = magnification;
  }];
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item
{
  if (item.action == @selector(zoomIn:)) {
    return _scrollView.magnification != _scrollView.maxMagnification;
  } else if (item.action == @selector(zoomOut:)) {
    return _scrollView.magnification != _scrollView.minMagnification;
  }
  return YES;
}

- (void)setInvertedZoomDirection:(BOOL)invertedZoomDirection
{
  _scrollView.invertedZoomDirection = invertedZoomDirection;
}

- (BOOL)invertedZoomDirection
{
  return _scrollView.invertedZoomDirection;
}

#pragma mark -

- (void)layout
{
  if (self.hiddenOrHasHiddenAncestor) {
    [super layout];
    return;
  }

  [_controller viewWillLayout];
  CGRect bounds = self.bounds;
  _scrollView.frame = bounds;
  [super layout];

  // If there are any patches that need bouncing, try to bounce them now, giving up if not found.
  if (_patchesToBounce.count) {
    [_patchesToBounce enumerateObjectsUsingBlock:^(NSNumber *identifier, BOOL *stop) {
      [self _bouncePatchWithIdentifier:[identifier deIdentifierValue] deferIfNotFound:NO centerPatch:YES];
    }];
    [_patchesToBounce removeAllObjects];
  }

  if (_inserting) {
    _insertionTargetView.frame = [self insertionFrameForPoint:_insertionPoint];
  }

  if (_stateToRestore) {
    [self layoutSubtreeIfNeeded];
    [_scrollView scrollToPosition:_stateToRestore.scrollPosition];
    _stateToRestore = nil;
  }

  [_controller viewDidLayout];

  if (_needToRepositionValueInspector) {
    _needToRepositionValueInspector = NO;
    [self positionValueInspector:NSZeroPoint];
    [self handleValueInspectorOutOfBounds];
  }

  // DENativePatchEditorView layout below

  if (_needsPatchPropertiesUpdate) {
    [_patchViews enumerateObjects:^(DEIdentifier identifier, id _Nonnull patchView, BOOL *_Nonnull stop) {
      [self _updatePatchViewProperties:patchView];
    }];

    _needsPatchPropertiesUpdate = NO;
  }

  // When we insert, it causes a new patch to be rendered, which causes our bounds to change,
  // which then causes issues with the patch picker popover jumping. We determine a flag in
  // -updatePatchLayout which allows us to delay this logic until after insertion. The cases
  // when we can do this are when the new patch is already inside of our existing scroll view area,
  // not just in the calculated bounds of our patches.
  const BOOL canDelayComplexLayout = _canOptimizeLayoutDuringInsertion && _inserting;
  // If we were optimizing layout and insertion finished, then force a bounds update now
  if (_canOptimizeLayoutDuringInsertion && !_inserting) {
    _needsBoundingRectUpdate = YES;
  }
  if (!canDelayComplexLayout) {
    // Reset our optimization state as we determined we can't delay layout
    _canOptimizeLayoutDuringInsertion = NO;
    // Perform our more complex layout logic
    [self _performBoundingRectInvalidationLayout];
  }

  // Ensure we always do this to clear out state if needed
  [self _recenterPatchEditorIfNeeded];
  [self _updatePatchesOffscreenStatus];
  [self _updateInsertionBoundingRect];
}

- (void)_performBoundingRectInvalidationLayout
{
  if (_needsBoundingRectUpdate) {
    const CGRect calculated = [self _boundingRectForAllPatchLayouts];
    [self _updateBoundingRect:calculated];
  }

  if (!CGSizeEqualToSize(_scrollViewSize, _scrollView.frame.size)) {
    _scrollViewSize = _scrollView.frame.size;
    _patchEditorNeedsBoundsUpdate = YES;
  }

  if (_patchEditorNeedsBoundsUpdate && !CGSizeEqualToSize(_scrollViewSize, CGSizeZero)) {
    _patchEditorNeedsBoundsUpdate = NO;

    // Padding outside the content rect of all patches should be at least ratio the dimension
    const CGFloat paddingRatio = 5.0 / 8.0;
    CGSize scrollPadding = {
      fmax(100, _scrollViewSize.width * paddingRatio),
      fmax(100, _scrollViewSize.height * paddingRatio),
    };

    CGRect visibleDocumentRect = _scrollView.documentVisibleRect;

    // Offset both rects by our content origin
    CGRect currentVisibleContentRect = CGRectOffset(visibleDocumentRect, _contentOrigin.x, _contentOrigin.y);
    CGRect boundingContentRect = CGRectOffset(_currentBoundingRect, _contentOrigin.x, _contentOrigin.y);

    // Expand the content rect that we want to create by our scrollPadding
    CGRect expandedDesiredContentRect = CGRectInset(boundingContentRect, -scrollPadding.width, -scrollPadding.height);

    // Keep everything that's currently visible still visible and scrollable
    CGRect desiredContentRectMaintainingVisible =
      CGRectIntegral(CGRectUnion(currentVisibleContentRect, expandedDesiredContentRect));

    // Only attempt to adjust if necessary
    if (!CGSizeEqualToSizeWithTolerance(_contentSize, desiredContentRectMaintainingVisible.size, 0.01)) {
      CGPoint currentScrollPoint = _scrollView.contentView.bounds.origin;

      // Offsetting the contentOrigin so adjust scroll point to match
      CGPoint desiredScrollPoint = {
        currentScrollPoint.x + (_contentOrigin.x - desiredContentRectMaintainingVisible.origin.x),
        currentScrollPoint.y + (_contentOrigin.y - desiredContentRectMaintainingVisible.origin.y),
      };

      _contentOrigin = desiredContentRectMaintainingVisible.origin;
      _contentSize = desiredContentRectMaintainingVisible.size;

      CGRect r = (CGRect) {CGPointZero, _contentSize};
      // Adjust new frame based on magnification if we are zoomed out to prevent scroll issues
      CGFloat magnification = _scrollView.magnification;
      if (magnification < 1) {
        r.size.width = r.size.width / magnification;
        r.size.height = r.size.height / magnification;
      }
      _scrollView.documentView.frame = r;
      _patchesView.frame = r;

      if (!CGPointEqualToPointWithTolerance(desiredScrollPoint, currentScrollPoint, 0.01)) {
        // Actually cause scrollView to scroll
        [_scrollView.contentView scrollToPoint:desiredScrollPoint];
        [_scrollView reflectScrolledClipView:_scrollView.contentView];
      }

      [self recalculateLayoutOriginsAndUpdatePortPositions];
    }
  }
}

#pragma mark - DEPatchContextMenuDelegate

- (void)contextMenuShowInfoforPatch:(DEPatchInstance *)instance
{
  [_controller editorView:self showInfoForPatchInstance:instance];
}

- (void)contextMenuShowEditorforPatch:(DEPatchInstance *)instance
{
  [_controller editorView:self showEditorForPatchInstance:instance];
}

- (void)contextMenuGroupPatches:(DEPatchInstance *)patch
{
  [_controller editorView:self groupPatchesWithPatch:patch];
}

- (void)contextMenuUngroupPatches:(DEPatchInstance *)patch
{
  [_controller editorView:self ungroupPatchesWithPatch:patch];
}

- (void)contextMenuAlignLeft:(DEPatchInstance *)patch
{
  [_controller editorView:self alignLeftForPatch:patch];
}

- (void)contextMenuAlignRight:(DEPatchInstance *)patch
{
  [_controller editorView:self alignRightForPatch:patch];
}

- (void)contextMenuAlignTop:(DEPatchInstance *)patch
{
  [_controller editorView:self alignTopForPatch:patch];
}

- (void)contextMenuAlignBottom:(DEPatchInstance *)patch
{
  [_controller editorView:self alignBottomForPatch:patch];
}

- (void)contextMenuCommentAround:(DEPatchInstance *)patch
{
  NSArray *selection = _focus.selectedPatches;
  if (![_focus.selectedPatches containsObject:@(patch.identifier)]) {
    selection = [selection arrayByAddingObject:@(patch.identifier)];
  }

  [self commentAroundPatches:selection];
}

- (void)contextMenuResetToDefaults:(DEPatchInstance *)patch
{
  [self.editorInterface resetToDefaults:patch];
}

- (void)contextMenuLayoutPatches:(DEPatchInstance *)patch
{
  NSArray *selection = _focus.selectedPatches;
  if (![_focus.selectedPatches containsObject:@(patch.identifier)]) {
    selection = [selection arrayByAddingObject:@(patch.identifier)];
  }
  [self autoLayoutPatches:selection];
}

- (void)contextMenuEditMainComponent:(DEPatchInstance *)patch
{
  [_controller editorView:self editMainComponent:patch];
}

- (void)contextMenuInspectComponentInstance:(DEPatchInstance *)patch
{
  [_controller editorView:self inspectComponentInstance:patch];
}

- (void)contextMenuAddToLibrary:(DEPatchInstance *)patch
{
  [_controller editorView:self addComponentToLibrary:patch.prototype];
}

- (void)contextMenuUnlinkFromLibrary:(DEPatchInstance *)patch
{
  [_controller editorView:self unlinkPatchFromLibrary:patch];
}

- (void)contextMenuRelinkFromLibrary:(DEPatchInstance *)patch
{
  [_controller editorView:self relinkPatchFromLibrary:patch];
}

- (void)contextMenuReplacePatch:(DEPatchInstance *)patch
{
  [_controller showPatchPickerForReplacement:patch];
}

- (BOOL)contextMenuCanGroupPatches:(DEPatchInstance *)patch
{
  return [_controller editorView:self canGroupPatchesWithPatch:patch];
}

- (BOOL)contextMenuCanUngroupPatches:(DEPatchInstance *)patch
{
  return [_controller editorView:self canUngroupPatchesWithPatch:patch];
}

- (BOOL)contextMenuIsMultipleSelection:(DEPatchInstance *)patch
{
  return [_controller editorView:self isMultipleSelectionForPatch:patch];
}

- (void)contextMenuChangeNumberOfInputs:(NSUInteger)inputCount forPatch:(DEPatchInstance *)patch
{
  [_controller editorView:self changeNumberOfInputs:inputCount forPatch:patch];
}

- (void)patchPortCountBeganChanging:(DEIdentifier)patch
{
  [_editorInterface.modelController.undoManager
    beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierPatchPortCountChange];
}

- (void)patchPortCountEndedChanging:(DEIdentifier)patch
{
  [_editorInterface.modelController.undoManager
    endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierPatchPortCountChange];
}

- (void)contextMenuChangeNumberOfOutputs:(NSUInteger)outputCount forPatch:(DEPatchInstance *)patch
{
  [_controller editorView:self changeNumberOfOutputs:outputCount forPatch:patch];
}

- (void)contextMenuChangeVariableScope:(DEPatchEditorDataVariableScope)variableScope forPatch:(DEPatchInstance *)patch
{
  [_controller editorView:self changeVariableScope:variableScope forPatch:patch];
}

- (void)contextMenuChangeType:(DEValueType)type andSubtype:(DEValueSubtype)subtype forPatch:(DEPatchInstance *)patch
{
  [_controller editorView:self changeType:type andSubtype:subtype forPatch:patch];
}

- (void)contextMenuChangePrototype:(NSString *)prototype forPatch:(DEPatchInstance *)patch
{
  [_controller editorView:self changePrototype:prototype forPatch:patch];
}

- (BOOL)contextMenuCanUnlink:(DEPatchInstance *)patch
{
  return [_controller editorView:self canUnlink:patch];
}

- (BOOL)contextMenuCanRelink:(DEPatchInstance *)patch
{
  return [_controller editorView:self canRelink:patch];
}

- (NSString *)contextMenuTitleForUnlinkComponent:(DEPatchInstance *)patch
{
  return [_controller editorView:self menuUnlinkTitle:patch];
}

- (NSString *)contextMenuTitleForRelinkComponent:(DEPatchInstance *)patch
{
  return [_controller editorView:self menuRelinkTitle:patch];
}

- (BOOL)contextMenuCanAddToLibrary:(DEPatchInstance *)patch
{
  return [_controller editorView:self canAddComponentToLibrary:patch.prototype];
}

- (NSString *)contextMenuTitleToAddLibrary:(DEPatchInstance *)patch
{
  return [_controller editorView:self menuTitleForAddingPatchToLibrary:patch];
}

- (void)contextMenuOpenJavascriptConsole:(DEPatchInstance *)patch
{
  [_editorInterface setBottomHUDExpanded:YES];
}

- (void)contextMenuReplaceWithBroadcaster:(DEIdentifier)portID forPatch:(DEPatchInstance *)patch
{
  if (![self canEditCurrentContainer] ||
      ![[_currentContainer findPatchWithIdentifier:patch.identifier] findOutputPort:portID]) {
    return;
  }

  NSString *broadcasterTitle = [self.prototypeNameLookup patchHasCustomName:patch] ? patch.name : @"";
  NSMutableArray<NSValue *> *receiverFrames = [NSMutableArray new];
  DEInsertionModel *before = [_editorInterface currentContainerInsertionModel];
  DEInsertionModel *model = [before
    replaceOutputPortWithBroadcaster:portID
                        patchLibrary:self.patchLibrary
                          nameLookup:self.prototypeNameLookup
                 broadcasterPosition:[self insertionPointForOutputPort:portID]
                    receiverPosition:^CGPoint(DEPatchInstance *receiver, DEIdentifier inputPortID) {
                      Class layoutClass = [DEPatchViewLayout layoutForPatch:receiver];
                      DEPatchViewLayout *layout = [[layoutClass alloc] initWithPatch:receiver
                                                                              origin:CGPointZero
                                                                                size:CGSizeZero
                                                                               title:broadcasterTitle
                                                                            subtitle:nil
                                                                            typeName:nil
                                                                       prototypeName:receiver.prototype
                                                                      layoutDelegate:nil];
                      CGRect frame = [layout frameInGridToLeftOfPoint:[self insertionPointForInputPort:inputPortID]
                                                       avoidingFrames:receiverFrames];
                      [receiverFrames addObject:[NSValue valueWithRect:frame]];
                      return frame.origin;
                    }
                          mainLookup:_modelController.mainLookup];
  if (model != before) {
    [_editorInterface.editor insertInsertionModel:model];
  }
}

- (void)contextMenuOutputToLoopBuilder:(DEIdentifier)portID forPatch:(DEPatchInstance *)patch
{
  if (![self canEditCurrentContainer]) {
    return;
  }

  DEPortModel *outputPort = nil;
  for (DEPortModel *port in patch.outputs) {
    if (port.identifier == portID) {
      outputPort = port;
      break;
    }
  }
  if (!outputPort) {
    return;
  }

  // Register port for loop value observation
  NSMutableSet<NSNumber *> *loopPorts = [NSMutableSet setWithArray:[_detachedValueInspectors allKeys]];
  if (_valuePopoverController) {
    [loopPorts addObject:@(_valuePopoverController.dictionaryPortId)];
  }
  [loopPorts addObject:@(portID)];
  [_editorInterface.editor setVisibleLoopPorts:loopPorts];

  // Store pending action - will be executed when setFullLoopValues: is called
  _pendingLoopBuilderPortID = portID;
  _pendingLoopBuilderPatch = patch;
}

- (void)_executeOutputToLoopBuilderWithValues:(NSArray<DEValue *> *)values
                                       portID:(DEIdentifier)portID
                                        patch:(DEPatchInstance *)patch
{
  DEPortModel *outputPort = nil;
  for (DEPortModel *port in patch.outputs) {
    if (port.identifier == portID) {
      outputPort = port;
      break;
    }
  }
  if (!outputPort) {
    return;
  }

  // Filter out any nil values from the loop
  NSMutableArray<DEValue *> *filteredValues = [NSMutableArray arrayWithCapacity:values.count];
  for (DEValue *value in values) {
    if (value) {
      [filteredValues addObject:value];
    }
  }
  if (filteredValues.count == 0) {
    return;
  }
  values = filteredValues;

  if (values.count > 100) {
    values = [values subarrayWithRange:NSMakeRange(0, 100)];
  }
  NSUInteger count = values.count;

  DEValueType valueType = outputPort.typeInfo.type;
  DEValueSubtype valueSubtype = outputPort.typeInfo.subtype;

  DELibraryInstance builder = [self.patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeLoopBuilder];
  if (!builder.instance) {
    return;
  }

  CGPoint insertionPoint = [self insertionPointForOutputPort:portID];
  insertionPoint.x += kDEPaddingForClickableSpace;
  builder.instance = [builder.instance modelWithPosition:insertionPoint];
  builder.instance = [builder.instance modelByChangingVariantType:valueType
                                                          subtype:valueSubtype
                                                usingPatchLibrary:self.patchLibrary];
  builder.instance = [builder.instance modelByChangingInputPortCountTo:count];

  DIdentifierMutableDictionary<DEValue *> *builderValues = [DIdentifierMutableDictionary mutableCopyOf:builder.values];
  NSArray<DEPortModel *> *builderInputs = builder.instance.inputs;
  for (NSUInteger i = 0; i < count && i < builderInputs.count; i++) {
    DEPortModel *inputPort = builderInputs[i];
    builderValues[inputPort.identifier] = values[i];
  }
  builder.values = builderValues.immutableCopy;

  DEInsertionModel *model = [_editorInterface currentContainerInsertionModel];
  model = [model insertInstanceFromLibrary:builder mainLookup:_modelController.mainLookup];

  NSMutableArray<DEResourceInfo *> *resourceInfos = [NSMutableArray new];
  NSMutableSet<NSNumber *> *seenOpaques = [NSMutableSet new];
  for (DEValue *value in values) {
    DEOpaque opaque = value.opaqueValue;
    if (opaque) {
      NSNumber *key = @(opaque);
      if (![seenOpaques containsObject:key]) {
        DEResourceInfo *info = [_resourceManager resourceInfoForOpaque:opaque];
        if (info) {
          [resourceInfos addObject:info];
          [seenOpaques addObject:key];
        }
      }
    }
  }
  if (resourceInfos.count > 0) {
    model = [model insertionModelWithResources:[model.resources ?: @[] arrayByAddingObjectsFromArray:resourceInfos]];
  }

  DEPortModel *loopBuilderOutput = [builder.instance findOutputPortWithTag:DELoopBuilderPortTagOutput];
  if (loopBuilderOutput) {
    NSArray<DEConnectionModel *> *downstreamConnections = [_currentContainer findConnectionsFromOutputPort:portID];
    if (downstreamConnections.count > 0) {
      model = [_editorInterface.connectionManager removeConnections:downstreamConnections currentInsertionModel:model];
      for (DEConnectionModel *connection in downstreamConnections) {
        DEConnectionModel *newConnection = [[DEConnectionModel alloc] initWithFromPort:loopBuilderOutput.identifier
                                                                             fromPatch:builder.instance.identifier
                                                                                toPort:connection.toPort
                                                                               toPatch:connection.toPatch];
        model = [model addConnection:newConnection];
      }
    }
  }

  [_editorInterface.editor insertInsertionModel:model];
}

- (BOOL)canEditCurrentContainer
{
  return [_controller editorViewCanEditCurrentContainer:self];
}

#pragma mark - New Components Actions

- (void)patchTitleBeganEditing:(DEIdentifier)patch
{
  LOG_EVENT();
  if ([_editorInterface canPatchBeRenamed:patch]) {
    _editorInterface.editor.focus = [DEEditorFocus graphPatchTitle:patch];
  }
}

- (void)patchTitleEndedEditing:(DEIdentifier)patch withText:(NSString *)text
{
  LOG_EVENT();
  // De-select the title before inserting the insertion model, so that
  // the captured undo won't include the title editing editorFocus
  _editorInterface.editor.focus = [DEEditorFocus graphPatch:patch];

  DEPatchInstance *currentPatch = [_currentContainer findPatchWithIdentifier:patch];
  if (!text.hasContentOtherThanWhitespaces) {
    text = [self.prototypeNameLookup nameForPatch:currentPatch] ?: @"";
  }

  // No-op if the name is not changing.
  if ([currentPatch.name isEqualToString:text]) {
    return;
  }

  // If the patch is a global wireless broadcaster, see if it has any outgoing connections
  if ([currentPatch isGlobalWirelessBroadcaster]) {
    BOOL broadcasterIsConnectedToReceiver =
      [_currentContainer globalBroadcasterHasOutgoingConnectionInContainer:currentPatch];
    if (broadcasterIsConnectedToReceiver) {
      // For global wireless broadcasters with connections to global wireless receivers, we want to alert the user and warn them that all current associated global wireless receivers will be disconnected.  This warning should display two options for the user: Change or Cancel.
      NSString *originalName = currentPatch.name;
      NSString *containerPrototype = _currentContainer.isRoot ? @"root" : _currentContainer.prototype;
      DEWirelessReceiverOrigin *broadcaster =
        [DEWirelessReceiverOrigin globalBroadcasterWithBroadcasterPatchName:currentPatch.name
                                                   broadcasterPatchTypeInfo:currentPatch.outputs[0].typeInfo
                                                                  container:containerPrototype];
      DEGlobalBroadcasterToReceiversState *globalVariableState =
        [_editorInterface.modelController.composition cascadingGlobalVariableState].globalBroadcasterToReceiversState;
      NSDictionary<DEWirelessReceiverOrigin *, NSArray<DEWirelessReceiver *> *> *broadcasterToReceivers =
        globalVariableState.globalBroadcasterToAllReceivers;
      NSUInteger disconnectedReceivers = broadcasterToReceivers[broadcaster].count;

      NSString *messageText =
        [NSString stringWithFormat:NSLocalizedString(@"You are changing the name of \"%1$@\" from %2$@ to %3$@.", nil),
                                   currentPatch.name,
                                   originalName,
                                   text];
      NSString *informativeText = [NSString
        stringWithFormat:
          NSLocalizedString(
            @"%lu variable receivers are currently connected. Would you like to update the receivers, disconnect the receivers, or cancel?",
            nil),
          disconnectedReceivers];

      NSUInteger userSelection =
        [_editorInterface.patchEditorController presentAlertToUpdateGlobalVariablesWithMessageText:messageText
                                                                                andInformativeText:informativeText];
      switch (userSelection) {
        case 1: {
          // Update all of the associated receivers and proxy ports
          [_editorInterface.editor.modelController
            updateGlobalReceiversType:globalVariableState
                   toMatchBroadcaster:currentPatch
                             withType:currentPatch.outputs[0].typeInfo
                              andName:text
                         patchLibrary:_editorInterface.modelController.patchLibrary];

          DEPatchInstance *patchModel = [self.currentContainer findPatchWithIdentifier:patch];
          for (DEPortModel *portModel in [patchModel visibleOutputs]) {
            if (DEValueInspectorViewController *inspectorVC = _detachedValueInspectors[@(portModel.identifier)]) {
              [inspectorVC setName:text];
            }
            [_currentContainer.patchGraph
              enumerateConnectionsFromOutputPort:portModel.identifier
                                       withBlock:^(DEConnectionModel *_Nonnull connection, BOOL *_Nonnull stop) {
                                         if (DEValueInspectorViewController *inspectorVC =
                                               _detachedValueInspectors[@(connection.toPort)]) {
                                           [inspectorVC setName:text];
                                         }
                                       }];
          }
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
          break;
      }
    }
  }

  DEInsertionModel *model = [_editorInterface currentContainerInsertionModel];
  model = [model setName:text forPatch:patch];
  [_editorInterface.editor insertInsertionModel:model];

  folly::F14FastSet<DEIdentifier> outputPortIDs;
  DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:patch];
  for (DEPortModel *portModel in [patchInstance visibleOutputs]) {
    const DEIdentifier portID = portModel.identifier;
    outputPortIDs.insert(portID);
    if (DEValueInspectorViewController *inspectorVC = _detachedValueInspectors[@(portID)]) {
      [inspectorVC setName:text];
    }
  }
  for (DEConnectionModel *connection in _currentContainer.patchGraph.connections) {
    if (outputPortIDs.contains(connection.fromPort)) {
      if (DEValueInspectorViewController *inspectorVC = _detachedValueInspectors[@(connection.toPort)]) {
        [inspectorVC setName:text];
      }
    }
  }
}

- (void)patchLayerPreviewSingleClicked:(DEIdentifier)patch
{
  LOG_EVENT();
  _editorInterface.editor.focus = [DEEditorFocus layerPatch:patch];
}

#pragma mark - Gesture Actions

- (void)mouseDownOnPortDot:(NSView *)portDot port:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput
{
  LOG_EVENT();
  [_controller editorView:self mouseDownOnPortDot:port patch:patch isInput:isInput];
}

- (void)draggedPortDot:(NSGestureRecognizer *)gesture
              withView:(NSView *)portView
           gestureTime:(QPLTimestamp)gestureTime
                  port:(DEIdentifier)port
                 patch:(DEIdentifier)patch
                 point:(CGPoint)point
               isInput:(BOOL)isInput
{
  LOG_GESTURE_EVENT();
  int32_t perfMarkerID = 0;
  int32_t perfMarkerInstanceKey = random();

  CGPoint ourPoint = [gesture locationInView:self];
  if (gesture.state == NSGestureRecognizerStateBegan) {
    perfMarkerID = QPLOrigamiStudioModule.CONNECTION_DRAG_START;
    QPLMarkerStartEx(perfMarkerID, perfMarkerInstanceKey, gestureTime, QPLCancelOnBackground);
    [self closeValueInspector:DEValueInspectorAutomaticCloseByDraggingPort];

    [self startAutoscrollingWithMode:DEEditorViewAutoScrollModeMakingConnection];
    [_controller editorView:self beganConnectionDraggingFromPort:port onPatch:patch location:ourPoint isInput:isInput];
    // If we're dragging an existing connection then we don't want to be able to use escape to cancel
    const BOOL existingConnection = [_controller editorViewDidBeginDraggingExistingConnection:self];
    if (const auto connectionGesture = DESafeCastToClass(gesture, DEConnectionDraggingGestureRecognizer)) {
      connectionGesture.allowEscapeToCancelGesture = !existingConnection;
    } else {
      DEReportMustFix(@"Expected connection drag gesture to be of class DEConnectionDraggingGestureRecognizer");
    }
  } else if (gesture.state == NSGestureRecognizerStateChanged) {
    if (random() % 1000 == 1) { // This one we want to sample only 1:1000
      perfMarkerID = QPLOrigamiStudioModule.CONNECTION_DRAG_CONTINUOUS;
      QPLMarkerStartEx(perfMarkerID, perfMarkerInstanceKey, gestureTime, QPLCancelOnBackground);
    }
    [_controller editorView:self continuedConnectionDraggingToLocation:ourPoint];
  } else if (gesture.state == NSGestureRecognizerStateEnded) {
    perfMarkerID = QPLOrigamiStudioModule.CONNECTION_DRAG_END;
    QPLMarkerStartEx(perfMarkerID, perfMarkerInstanceKey, gestureTime, QPLCancelOnBackground);

    [self stopAutoscrolling];
    [_controller editorView:self endedConnectionDraggingToLocation:ourPoint];
  } else if (gesture.state == NSGestureRecognizerStateCancelled) {
    [self stopAutoscrolling];
    [_controller editorViewCancelConnectionDragging:self];
  }

  if (perfMarkerID != 0) {
    // These actions are considered complete on the next runloop, after the views have had a chance to run layout and display
    [DRunLoopObserver performOnNextRunloop:^{
      QPLMarkerEnd(perfMarkerID, perfMarkerInstanceKey, PerfLoggerActions.SUCCESS);
    }];
  }
}

- (void)doubleClickedPortDot:(NSView *)portDot port:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput
{
  LOG_EVENT();
  [self _focusGraphPort:port isInput:isInput];
  [self _attemptInsertionWithHotkey:nil withModifierMask:0 requiresPort:YES];
}

- (void)singleClickedPortDot:(NSView *)portDot port:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput
{
  if (port != _valuePopoverController.dictionaryPortId) {
    if ([_loopedPorts containsObject:@(port)]) {
      [self closeValueInspector:DEValueInspectorAutomaticCloseOpenAnotherLoop];
      [self showValueInspectorForPort:port forPatch:patch atPoint:NSZeroPoint isLoopedValue:YES];
    }
    DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:patch];
    if ([patchInstance findOutputPort:port]) {
      [self showValueInspectorForPort:port forPatch:patch atPoint:NSZeroPoint isLoopedValue:NO];
    }
  }
}

- (void)mouseDownOnPatch:(NSGestureRecognizer *)gesture patch:(DEIdentifier)patch
{
  LOG_GESTURE_EVENT();

  if (gesture.state == NSGestureRecognizerStateBegan) {
    const int32_t marker = QPLOrigamiStudioModule.PATCH_GRAPH_SELECT;
    QPLMarkerStart(marker, kQPLDefaultInstanceKey);

    // We mark the action as finished when we get to the next runloop. This should allow the measurement
    // to include to time for layout and drawing to happen in this runloop.
    [DRunLoopObserver performOnNextRunloop:^{
      QPLMarkerEnd(marker, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);
    }];
    NSEventModifierFlags flags = [NSApp currentEvent].modifierFlags;
    NSArray<NSNumber *> *newSelection =
      [_focus.selectedPatches de_modifiedUnorderedSelectionBySelecting:@(patch)
                                                     afterOldSelection:_focus.selectedPatches
                                                     overrideSelection:NO
                                                     withModifierFlags:flags
                                                         ignoreCommand:NO];
    [self drawPatchesInFront:newSelection];
    _editorInterface.editor.focus = [DEEditorFocus graphPatches:newSelection];
    _overlayConnectionsView.considerLastClickedPoint = NO;
  }
}

- (void)draggedPatch:(DEPanGestureRecognizer *)gr patch:(DEIdentifier)patch
{
  LOG_EVENT();
  BOOL optionDown = NSApp.currentEvent.optionIsDown;

  const auto selectedPatchIDs = _focus.selectedPatches;
  if (gr.state == NSGestureRecognizerStateBegan) {
    [self.window disableCursorRects];

    // We used to check if patches were selected here but it doesn't matter to setup this state and
    // if there are no patches, it doesn't cancel this gesture. This can get us into a situation
    // where our delta is wrong in the changed state below so we should always do this logic
    CGPoint originalPoint = [gr locationInView:_patchesView] - [gr translationInView:_patchesView];
    _dragMovingOrigin = [self convertToContentPoint:originalPoint];

    if (optionDown) {
      [[DRCursor dragCopyCursor] push];
    } else {
      [[DRCursor arrowCursor] push];
    }

    // To support this, we need to make the dragging look at node host coordinates not window coords, since the patch detaches
    [self startAutoscrollingWithMode:DEEditorViewAutoScrollModeDraggingPatches];

    _shouldDragInsert = YES;
    DEPatchInstance *patchModel = [_currentContainer.patchGraph findPatchWithIdentifier:patch];
    // special case: wireless patches should be treated as if they have connections
    if ([patchModel.prototype isEqual:DEPatchPrototypeWirelessBroadcaster] ||
        [patchModel.prototype isEqual:DEPatchPrototypeWirelessReceiver]) {
      _shouldDragInsert = NO;
    }
    // if the patch has no VISIBLE input or output ports, we should not allow drag insertion
    if (patchModel.visibleInputs.count == 0 || patchModel.visibleOutputs.count == 0) {
      _shouldDragInsert = NO;
    }
    if (_shouldDragInsert) {
      for (DEPortModel *output in patchModel.outputs) {
        if ([_currentContainer.patchGraph hasConnectionFromOutputPort:output.identifier]) {
          _shouldDragInsert = NO;
          break;
        }
      }
    }
    if (_shouldDragInsert) {
      for (DEPortModel *input in patchModel.inputs) {
        if ([_currentContainer.patchGraph findConnectionToInputPort:input.identifier] != nil) {
          _shouldDragInsert = NO;
          break;
        }
      }
    }
  } else if (gr.state == NSGestureRecognizerStateChanged) {
    CGPoint current = [self convertToContentPoint:[gr locationInView:_patchesView]];

    if (!_isDragMoving) {
      if (canBeginDraggingPatches(_dragMovingOrigin, current, optionDown)) {
        [_controller editorViewDidBeginDragMove];
        _isDragMoving = YES;

        NSArray<NSNumber *> *draggingPatchIDs = [self _addPatchesSurroundedByComments:selectedPatchIDs];
        if (optionDown) {
          // Duplicate and determine ids of duplicated patches
          [_editorInterface duplicatePatches:draggingPatchIDs];
          draggingPatchIDs = _editorInterface.editor.focus.selectedPatches;
        }

        // Get positions of patches being dragged
        _dragMovingPatchPositions = patchPositions(draggingPatchIDs, _currentContainer, nullptr);
      }
    }

    if (_isDragMoving && !_dragMovingPatchPositions.empty()) {
      if (_valuePopoverController && _valuePopoverController.patchId == patch) {
        [self closeValueInspector:DEValueInspectorAutomaticCloseByDraggingPatch];
      }
      _dragMovingDelta = current - _dragMovingOrigin;
      [self setCurrentContainerDuringDrag:applyPatchDraggingDelta(
                                            self.currentContainer, _dragMovingPatchPositions, _dragMovingDelta)];

      if (_dragMovingPatchPositions.size() == 1 && _shouldDragInsert && NSApp.currentEvent.commandIsDown &&
          !optionDown) {
        CGRect patchRect = [self boundingRectOfPatch:patch];
        [_overlayConnectionsView highlightCableIfIntersectsRectangle:patchRect];
      }
    }
  } else if (gr.state == NSGestureRecognizerStateEnded || gr.state == NSGestureRecognizerStateCancelled) {
    // Technically we should completely rollback on cancel, but we just treat like ending.

    [DRCursor pop];
    [self.window enableCursorRects];
    [self.window resetCursorRects];

    [self stopAutoscrolling];

    if (_isDragMoving) {
      _isDragMoving = NO;

      // Commit our drag back to the root editor
      DEInsertionModel *currentInsertion = _editorInterface.currentContainerInsertionModel;
      currentInsertion = [currentInsertion insertionModelWithPatch:applyPatchDraggingDelta(currentInsertion.patch,
                                                                                           _dragMovingPatchPositions,
                                                                                           _dragMovingDelta)];
      [_editorInterface.editor insertInsertionModel:currentInsertion];

      // if the patch overlaps an existing connection, insert the patch with new connections between the patches of the existing connection
      if (_dragMovingPatchPositions.size() == 1 && _overlayConnectionsView.highlightedConnectionForRectIntersection) {
        [self insertPatchOnDragEndIfOverlappingConnection:patch];
        [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.DragOverConnectionInsertion];
        [[DEFalcoAnalytics sharedAnalytics] logDragOverConnectionInsertion];
      }

      _dragMovingPatchPositions.clear();
      [_controller editorViewDidEndDragMove];
    }

    [self setNeedToRepositionValueInspector:YES];
  }
}

- (NSArray<NSNumber *> *)_addPatchesSurroundedByComments:(NSArray<NSNumber *> *)selectedPatchIDs
{
  // Go through comment patches in selectedPatchIDs, and for each one add any contained children.
  // Check for shift key.
  if (!NSApp.currentEvent.shiftIsDown) {
    auto selectedPatchIDSet = [NSMutableSet<NSNumber *> setWithArray:selectedPatchIDs];
    for (NSNumber *selectedPatchNumber in selectedPatchIDs) {
      const DEIdentifier selectedPatchID = selectedPatchNumber.deIdentifierValue;
      DEPatchInstance *selectedPatchInstance = [self.currentContainer findPatchWithIdentifier:selectedPatchID];
      if (selectedPatchInstance.isComment) {
        // Add patches contained in comment patch to selected patches
        const CGRect boundingRect = [self boundingRectOfPatch:selectedPatchID];
        NSArray<NSNumber *> *childrenPatches = [self patchesForSelectionInCommentRect:boundingRect];
        [selectedPatchIDSet addObjectsFromArray:childrenPatches];
      }
    }
    selectedPatchIDs = [selectedPatchIDSet allObjects];
  }
  return selectedPatchIDs;
}

- (void)doubleClicked:(NSGestureRecognizer *)gesture patch:(DEIdentifier)patch
{
  LOG_EVENT();
  DEPatchInstance *patchInstance = [_currentContainer findPatchWithIdentifier:patch];
  if ([_editorInterface canEnterPatchGroupInstance:patchInstance]) {
    [_editorInterface inspectComponentInstanceAndCenterInCanvas:patchInstance];
  } else if ([patchInstance patchHasEditor]) {
    [_controller editorView:self showEditorForPatchInstance:patchInstance];
  }
}

- (void)patchClickedDuringInsertion:(DEIdentifier)patch
{
  [_controller editorViewShouldInsertSelectedPatch:self];
}

- (void)rightClickSelectionForPatch:(DEIdentifier)patch
{
  // Using the same behavior as Sketch.
  // If the current selection has the right clicked patch then the commands apply to the whole selection.
  // Otherwise only the right clicked object gets selected.

  NSArray *selection = _focus.selectedPatches;
  if (![_focus.selectedPatches containsObject:@(patch)]) {
    selection = @[ @(patch) ];
  }

  _editorInterface.editor.focus = [DEEditorFocus graphPatches:selection];
}

- (NSMenu *)menuForPatch:(DEIdentifier)patch
{
  [self rightClickSelectionForPatch:patch];
  DEPatchInstance *patchInstance = [_currentContainer findPatchWithIdentifier:patch];
  DEReportMustFixIfNil(patchInstance, @"Patch with id:%llu not found", patch);
  return [_menuManager menuForPatchInstance:patchInstance
                    canEditCurrentContainer:[self canEditCurrentContainer]
                               patchLibrary:self.patchLibrary
                       typeVarianceResolver:self.modelController.typeVarianceManager
                            resourceManager:_resourceManager
                            editorInterface:_editorInterface];
}

- (BOOL)hasTypeMenuForNativePath:(DEIdentifier)patch
{
  DEPatchInstance *patchInstance = [_currentContainer findPatchWithIdentifier:patch];
  return [self.modelController.typeVarianceManager canChangeTypeOfPatch:patchInstance];
}

static void transferMenuItems(NSMenu *fromMenu, NSMenu *toMenu)
{
  while (fromMenu.itemArray.count > 0) {
    NSMenuItem *item = fromMenu.itemArray.firstObject;
    [fromMenu removeItem:item];
    [toMenu addItem:item];
  }
}

- (nullable NSMenu *)contextMenuForNativePatch:(DEIdentifier)patch
{
  DEPatchInstance *patchInstance = [_currentContainer findPatchWithIdentifier:patch];
  if (!patchInstance) {
    DEReportMustFixIfNil(patchInstance, @"Patch with id:%llu not found", patch);
    return nil;
  }

  NSMenu *combinedMenu = [NSMenu new];
  // if the patch is a Wireless Broadcaster, we want to add a scope menu for users to choose a local or global broadcaster
  if ([self canEditCurrentContainer] && patchInstance.isWirelessBroadcaster) {
    NSMenu *variableScopeMenu = [_menuManager variableScopeChangeMenuForPatchInstance:patchInstance];
    // users don't know the scope menu is for scopes, add disabled item "Scope:" to the top of the menu to act as a menu title
    NSMenuItem *variableScopeMenuTitle = [NSMenuItem new];
    variableScopeMenuTitle.title =
      NSLocalizedString(@"Scope:", @"This is a title in a menu for changing the scope of a variable broadcaster");
    [combinedMenu addItem:variableScopeMenuTitle];
    // add in the elements of the scope menu to the combined menu
    transferMenuItems(variableScopeMenu, combinedMenu);
    [combinedMenu addItem:[NSMenuItem separatorItem]];
  }

  if ([self canEditCurrentContainer]) {
    NSMenu *typeMenu = [_menuManager typeChangeMenuForPatchInstance:patchInstance
                                               typeVarianceResolver:self.modelController.typeVarianceManager
                                                    resourceManager:_resourceManager];
    if (typeMenu) {
      // users don't know the type menu is for types, add disabled item "Patch Type:" to the top of the menu to act as a menu title
      NSMenuItem *typeMenuTitle = [NSMenuItem new];
      typeMenuTitle.title =
        NSLocalizedString(@"Patch Type:", @"This is a title in a  menu for changing the type of a patch");
      [combinedMenu addItem:typeMenuTitle];
      // add in the elements of the type menu to the combined menu
      transferMenuItems(typeMenu, combinedMenu);
    }
  }

  // Only return if we have any items to show.
  return combinedMenu.numberOfItems > 0 ? combinedMenu : nil;
}

- (nullable NSMenu *)menuForPortDot:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput
{
  if (isInput) {
    return nil;
  }

  DEPatchInstance *patchInstance = [_currentContainer findPatchWithIdentifier:patch];
  if (!patchInstance) {
    return nil;
  }

  NSMenu *menu = [[NSMenu alloc] init];
  _menuManager.patch = patchInstance;
  [DEPatchContextMenu appendOutputPortItemsToMenu:menu forPort:port ofPatch:patchInstance menuManager:_menuManager];

  return menu;
}

- (void)spaceDragged:(DEPanGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();

  CGPoint point = [gesture locationInView:self.scrollViewDocument];
  switch (gesture.state) {
    case NSGestureRecognizerStateBegan: {
      _spaceDragging = YES;
      _spaceDraggingBeginPoint = point;
      _spaceDraggingBeginScrollPoint = _scrollView.contentView.bounds.origin;
      break;
    }

    case NSGestureRecognizerStateChanged: {
      // Offsetting the contentOrigin so adjust scroll point to match
      CGPoint offset = [gesture translationInView:nil];

      CGPoint desiredScrollPoint = _spaceDraggingBeginScrollPoint + CGPoint {-offset.x, offset.y};
      desiredScrollPoint.x = floorf(desiredScrollPoint.x);
      desiredScrollPoint.y = floorf(desiredScrollPoint.y);

      // Actually cause scrollView to scroll
      desiredScrollPoint = [_scrollView.contentView constrainScrollPoint:desiredScrollPoint];
      [_scrollView.contentView scrollToPoint:desiredScrollPoint];
      break;
    }

    case NSGestureRecognizerStateEnded:
    case NSGestureRecognizerStateFailed:
    case NSGestureRecognizerStateCancelled: {
      _spaceDragging = NO;
      _spaceDraggingBeginPoint = CGPointZero;

      break;
    }
    case NSGestureRecognizerStatePossible:
      break;
    default:
      break;
  }
}

- (void)draggedEmptyArea:(NSPanGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();

  CGPoint point = [gesture locationInView:_patchesView];
  CGPoint origin = point - [gesture translationInView:_patchesView];
  if (gesture.state == NSGestureRecognizerStateBegan) {
    BOOL shiftDown = NSApp.currentEvent.shiftIsDown;
    BOOL commandDown = NSApp.currentEvent.commandIsDown;

    // Remember if shift or command key was down when starting a drag. This is standard Mac behavior (can't change drag select mode after it has started).
    _isShiftDragSelecting = shiftDown;
    _isCommandDragSelecting = commandDown && !shiftDown; // shift selection takes priority
    _zPressedOnMouseDown = self.isZoomToSelection;

    if (!_zPressedOnMouseDown) {
      if (_isShiftDragSelecting || _isCommandDragSelecting) {
        // The Finder-style shift-drag algorithm requires that we remember which patches were selected when the shift-drag began.
        _selectedPatchesBeforeDrag = [_focus.selectedPatches copy];
      } else {
        // Deselect everything when clicking on nothing, unless the shift or command keys are down.
        // We don't want to deselect everything if the user misses one patch in a series of shift clicks to multi-select.
        _editorInterface.editor.focus = [DEEditorFocus graph];
      }
    }

    _isDragSelecting = YES;

    _dragSelectionOrigin = origin;
    _dragSelectionExtent = point;

    _dragSelectionView.alpha = 1.0;
    _dragSelectionView.frame = CGRectZero;

    [self startAutoscrollingWithMode:DEEditorViewAutoScrollModeDefault];
  } else if (gesture.state == NSGestureRecognizerStateChanged) {
    // Drag selection
    _dragSelectionOrigin = origin;
    _dragSelectionExtent = point;

    CGRect draggedRect = CGRectStandardize(CGRectMake(_dragSelectionOrigin.x,
                                                      _dragSelectionOrigin.y,
                                                      _dragSelectionExtent.x - _dragSelectionOrigin.x,
                                                      _dragSelectionExtent.y - _dragSelectionOrigin.y));

    _dragSelectionView.frame = draggedRect;

    if (!_zPressedOnMouseDown) {
      NSArray<NSNumber *> *newSelection = [self patchesForSelectionInRect:draggedRect];
      // Handle shift-drag and command-drag by having the former add to the selection and the latter remove from it.
      if (_isShiftDragSelecting || _isCommandDragSelecting) {
        NSMutableArray *mutableSelection = [_selectedPatchesBeforeDrag mutableCopy];
        if (_isShiftDragSelecting) {
          for (NSString *patchID in newSelection) {
            if (![_selectedPatchesBeforeDrag containsObject:patchID]) {
              [mutableSelection addObject:patchID];
            } else {
              // if contains the element just remove it
              [mutableSelection removeObject:patchID];
            }
          }
        } else { // _isCommandDragSelecting
          [mutableSelection removeObjectsInArray:newSelection];
        }
        newSelection = mutableSelection;
      }

      [self drawPatchesInFront:newSelection];
      _editorInterface.editor.focus = [DEEditorFocus graphPatches:newSelection];
    }

    [self setNeedsLayout];
  } else if (gesture.state == NSGestureRecognizerStateEnded) {
    _isDragSelecting = NO;

    if (_zPressedOnMouseDown) {
      _dragSelectionOrigin = origin;
      _dragSelectionExtent = point;
      CGRect draggedRect = CGRectStandardize(CGRectMake(_dragSelectionOrigin.x,
                                                        _dragSelectionOrigin.y,
                                                        _dragSelectionExtent.x - _dragSelectionOrigin.x,
                                                        _dragSelectionExtent.y - _dragSelectionOrigin.y));
      [_scrollView.animator magnifyToFitRect:draggedRect];
    }
    _zPressedOnMouseDown = NO;

    _dragSelectionExtent = CGPointZero;
    _dragSelectionView.frame = CGRectZero;

    [self stopAutoscrolling];
  }
}

- (void)clickedEmptyAreaOrCable:(NSGestureRecognizer *)gesture
{
  if (gesture.state != NSGestureRecognizerStateRecognized) {
    return;
  }

  // If its ctrl-click catch it as a right-click
  if (@available(macOS 26.0, *)) {
    auto gr = DESafeCastToClass(gesture, DESimpleMouseDownGestureRecognizer);
    if ((gr.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) == NSEventModifierFlagControl) {
      [self rightClickedEmptyArea:gesture];
      return;
    }
  } else {
    auto event = [NSApp currentEvent];
    if ((event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) == NSEventModifierFlagControl) {
      [self rightClickedEmptyArea:gesture];
      return;
    }
  }

  LOG_GESTURE_EVENT();
  if (!_isDragSelecting) {
    [self resetFirstResponderToSelf];
    _editorInterface.editor.focus = [DEEditorFocus graph];

    // send click to connections view
    [_overlayConnectionsView selectCableAtPoint:[gesture locationInView:_patchesView]];

    // close value inspector if necessary
    [self _closeValueInspectorIfNeeded];
  }
}

- (void)doubleClickedEmptyArea:(NSGestureRecognizer *)gesture
{
  LOG_GESTURE_EVENT();
  if (gesture.state == NSGestureRecognizerStateRecognized) {
    [self _attemptInsertionWithHotkey:nil withModifierMask:0 requiresPort:NO];
  }

  [self _closeValueInspectorIfNeeded];
}

- (nullable NSMenu *)rightClickMenu
{
  DEPatchEditorViewController *const patchEditorVC = DESafeCastToClass(_controller, DEPatchEditorViewController);
  NSMenu *menu = nil;
  if (patchEditorVC) {
    menu = [NSMenu new];
    NSMenuItem *const insertPatchMenuItem = [NSMenuItem new];
    insertPatchMenuItem.title = NSLocalizedString(@"Insert Patch\u2026", nil);
    insertPatchMenuItem.keyEquivalent = @"\r";
    insertPatchMenuItem.keyEquivalentModifierMask = NSEventModifierFlagOption;
    insertPatchMenuItem.target = patchEditorVC;
    insertPatchMenuItem.action = @selector(insertNewPatch:);
    [menu addItem:insertPatchMenuItem];
  }
  return menu;
}

- (nullable NSMenu *)menuForEvent:(NSEvent *)event
{
  return [self rightClickMenu];
}

- (void)rightClickedEmptyArea:(NSGestureRecognizer *)recognizer
{
  LOG_GESTURE_EVENT();

  if (![self canEditCurrentContainer]) {
    return;
  }
  if (auto menu = [self rightClickMenu]) {
    CGPoint const popUpLocation = [recognizer locationInView:recognizer.view];
    [menu de_popUpMenuPositioningItem:nil atLocation:popUpLocation inView:recognizer.view];
  }
}

- (BOOL)gestureRecognizerShouldBegin:(NSGestureRecognizer *)gestureRecognizer
{
  //If space bar is down, then we can begin recognizer for space dragging
  DESpaceDraggingGestureRecognizer *spaceDragging =
    DESafeCastToClass(gestureRecognizer, DESpaceDraggingGestureRecognizer);
  if (spaceDragging && [spaceDragging gestureCanBeRecognized]) {
    return YES;
  }

  // All of our other gesture recognizers should only fire in empty areas
  CGPoint clickPoint = [gestureRecognizer locationInView:self.superview];

  NSPanGestureRecognizer *panGestureRecognizer = DESafeCastToClass(gestureRecognizer, NSPanGestureRecognizer);
  if (panGestureRecognizer != nil) {
    const CGPoint translation = [panGestureRecognizer translationInView:self.superview];
    clickPoint.x -= translation.x;
    clickPoint.y -= translation.y;
  }

  NSView *clickedView = [self hitTest:clickPoint];
  return clickedView == _patchesView;
}

- (BOOL)gestureRecognizer:(NSGestureRecognizer *)gestureRecognizer
  shouldBeRequiredToFailByGestureRecognizer:(NSGestureRecognizer *)otherGestureRecognizer
{
  // Determines whether other gesture recognizers should wait for this one to fail.
  //
  // Previously, this always required other gestures to wait for space-drag to fail,
  // but this caused the zoom bug: if space-drag stayed in NSGestureRecognizerStatePossible
  // indefinitely (without space being pressed), magnify events would never propagate
  // to the scroll view.
  //
  // Now we only require waiting if space-drag can actually be recognized (space is down).
  BOOL result = NO;
  DESpaceDraggingGestureRecognizer *spaceDragging =
    DESafeCastToClass(gestureRecognizer, DESpaceDraggingGestureRecognizer);

  if (spaceDragging && [spaceDragging gestureCanBeRecognized]) {
    // Space bar is down, so other gestures should wait for space-drag to fail
    result = YES;
  } else if ([gestureRecognizer isKindOfClass:NSPanGestureRecognizer.class] &&
             [otherGestureRecognizer isKindOfClass:DESimpleMouseDownGestureRecognizer.class] &&
             gestureRecognizer.view == otherGestureRecognizer.view) {
    // Click gesture recognizer shouldn't register if dragging empty area
    result = YES;
  }

  if (result) {
    DELogGestureForView(self,
                        [NSString stringWithFormat:@"shouldBeRequiredToFailBy (result: %@)", @(result)],
                        @[ gestureRecognizer, otherGestureRecognizer ]);
  }

  return result;
}

- (void)valueChanged:(DEValue *)value patch:(DEIdentifier)patch port:(DEIdentifier)port
{
  LOG_EVENT();

  if (value) {
    [_editorInterface setValue:value forPort:port];
    [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
  }
}

- (void)valueChangedFromScrub:(DEValue *)value patch:(DEIdentifier)patch port:(DEIdentifier)port
{
  LOG_EVENT();

  if (value) {
    [_editorInterface setValue:value forPort:port];
    [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
  }
}

- (void)valueDidBeginEditingOnPatch:(DEIdentifier)patch port:(DEIdentifier)port
{
  LOG_EVENT();

  [self _focusGraphPortValue:port];
}

- (void)valueShouldEndEditingOnPatch:(DEIdentifier)patch port:(DEIdentifier)port
{
  LOG_EVENT();

  [self _focusGraphPort:port isInput:YES];
}

- (void)valueDidBeginEditingOnPatch:(DEIdentifier)patch port:(DEIdentifier)port subport:(DEIdentifier)subport
{
  LOG_EVENT();

  [self _focusGraphSubportValue:subport port:port];
}

- (void)valueDidBeginScrubbing
{
  LOG_EVENT();

  [_controller editorViewDidBeginEditingPorts];
  [[DRCursor resizeLeftRightCursor] push];
}

- (void)valueDidEndScrubbing
{
  LOG_EVENT();

  [_controller editorViewDidEndEditingPorts];
  [DRCursor pop];
  _focusedPortValueViewController = nil;
}

- (void)valueDidEndEditingFromPopover
{
  LOG_EVENT();

  [_controller editorViewDidEndEditingPorts];
  [DRCursor pop];
  _focusedPortValueViewController = nil;
}

- (void)shouldSelectNextPortInDirection:(BOOL)isForward patch:(DEIdentifier)patch port:(DEIdentifier)port
{
  LOG_EVENT();
  DEComponentIndexPath *result = [self nextEditingPortInPatch:patch port:port inForwardDirection:isForward];
  if (result) {
    if (result.subport != NSNotFound) {
      [self _focusGraphSubportValue:result.subport port:result.port];
    } else {
      [self _focusGraphPortValue:result.port];
    }
  }
}

- (void)quickLookWithEvent:(NSEvent *)event
{
  CGPoint graphPoint = [self convertPointToGraph:event.locationInWindow fromView:nil];
  DEPatchInstance *instance = [self patchInstanceForGraphPoint:graphPoint];
  if (instance != nil) {
    [_controller editorView:self showInfoForPatchInstance:instance];
  }
}

- (void)pressureChangeWithEvent:(NSEvent *)event
{
  [super pressureChangeWithEvent:event];
  if (event.stage == 2 && !_forceTouchDown) {
    NSInteger forceClick = [[NSUserDefaults standardUserDefaults] integerForKey:@"com.apple.trackpad.forceClick"];
    _forceTouchDown = YES;
    if (forceClick == 1) { // corresponds to the "Force click with 1 finger" option in System Preferences > Trackpad
      [self quickLookWithEvent:event];
    }
  } else if (event.stage < 2 && _forceTouchDown) {
    _forceTouchDown = NO;
  }
}

- (void)updatePatchEditingPortCountFieldInWindow:(NSPoint)locationInWindow
                                 shouldShowCount:(BOOL)shouldShowCount
                                            text:(NSAttributedString *)text
{
  _patchEditingPortCountBackground.hidden = !shouldShowCount;
  _patchEditingPortCountField.hidden = !shouldShowCount;
  if (shouldShowCount && text.length) {
    CGPoint mouseLocation = [_scrollView convertPoint:locationInWindow fromView:nil];
    _patchEditingPortCountField.attributedStringValue = text;
    [_patchEditingPortCountField sizeToFit];
    const CGPoint mouseLocationAndToolTipPadding = CGPointMake(14, -4);
    const CGFloat toolTipWidthPadding = 10;
    const CGFloat toolTipHeightPadding = 6;
    _patchEditingPortCountBackground.frame = {
      mouseLocation + mouseLocationAndToolTipPadding,
      CGSizeMake(_patchEditingPortCountField.frame.size.width + toolTipWidthPadding,
                 _patchEditingPortCountField.frame.size.height + toolTipHeightPadding),
    };
    // center the _patchEditingPortCountField in _patchEditingPortCountBackground
    _patchEditingPortCountField.frame = {
      CGPointMake(
        _patchEditingPortCountBackground.frame.origin.x +
          ((_patchEditingPortCountBackground.frame.size.width - _patchEditingPortCountField.frame.size.width) / 2),
        _patchEditingPortCountBackground.frame.origin.y +
          ((_patchEditingPortCountBackground.frame.size.height - _patchEditingPortCountField.frame.size.height) / 2)),
      _patchEditingPortCountField.frame.size};
  }
}

#pragma mark - Media replacement

- (void)mediaPreviewRemovedMediaForPort:(DEPortModel *)port
{
  [_editorInterface setValue:port.defaultValue forPort:port.identifier];
}

- (void)mediaPreviewWasUpdatedWithURL:(NSURL *)URL forPort:(DEIdentifier)port
{
  DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:URL liveResource:NO];
  [_editorInterface updateResource:resource ports:@[ @(port) ]];
}

- (void)mediaPreviewWasUpdatedWithData:(NSData *)data
                                  type:(NSString *)type
                              fileName:(NSString *)fileName
                               forPort:(DEIdentifier)port
{
  [_editorInterface updateResourceWithData:data type:type fileName:fileName ports:@[ @(port) ] sourceResourceInfo:nil];
}

- (void)mediaPreviewOfType:(DEResourceType)type wasDoubleClickedForPorts:(NSArray<NSNumber *> *)portIdentifiers
{
  [_editorInterface updateResourceBySelectingMediaOfType:type ports:portIdentifiers];
}

- (NSArray *)validFileExtensionsForMediaPreviewOfType:(DEResourceType)type
{
  switch (type) {
    case DEResourceTypeImage:
      return [DPlatformFileTypes imageTypes];
    case DEResourceTypeVideo:
      return [DPlatformFileTypes videoTypes];
    case DEResourceTypeSound:
      return [DPlatformFileTypes audioTypes];
    case DEResourceTypeModel3D:
      return [DPlatformFileTypes modelTypes];
    case DEResourceTypeLottieAnimation:
    case DEResourceTypeSparkEffect:
    case DEResourceTypeScript:
    case DEResourceTypeDataFile:
    case DEResourceTypeKeyframes:
    case DEResourceTypeUnknown:
    default:
      return nil;
  }
}

- (NSArray *)validPastedDataContentTypesForMediaPreview
{
  return [_editorInterface validPastedDataContentTypes];
}

#pragma mark - DEPatchGraphNavigationBarDelegate

- (void)navBarShouldBeginPatchInsertion
{
  DEPatchEditorViewController *const patchEditorVC = DESafeCastToClass(_controller, DEPatchEditorViewController);
  if (patchEditorVC) {
    [patchEditorVC insertNewPatchCentered:nil];
  }
}

- (void)navBarSearchShouldBegin
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [_patchSearchController beginSearching];
}

- (void)navBarSearchShouldEnd
{
  [_patchSearchController updateSearchResultsWithQuery:nil];
  [_patchSearchController endSearching];
  _editorInterface.editor.focus = [DEEditorFocus graph];
}

- (void)navBarSearchShowPreviousResult
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [_patchSearchController updateSearchResultsWithNextResultInDirection:DESearchDirectionBackward];
}

- (void)navBarSearchShowNextResult
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [_patchSearchController updateSearchResultsWithNextResultInDirection:DESearchDirectionForward];
}

- (void)navBarDidChangeQuery:(nullable NSString *)query
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [_patchSearchController updateSearchResultsWithQuery:query];
}

- (void)navBarDidChangeLoopIndex:(NSUInteger)loopIndex
{
  [_editorInterface.editor.patchBackStack changeToLoopIndex:loopIndex];
}

- (void)navBarDidChangeFilterCategories:(NSArray<NSNumber *> *)filterCategories
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [self _removeSelectedLayerIDIfNeededWithFilterCategories:filterCategories];
  [_patchSearchController updateSearchResultsWithFilterCategories:filterCategories
                                                          layerId:_patchSearchController.layerId];
}

- (void)navBarDidChangeQuery:(nullable NSString *)query filterCategories:(NSArray<NSNumber *> *)filterCategories
{
  _editorInterface.editor.focus = [DEEditorFocus graphSearch];
  [self _removeSelectedLayerIDIfNeededWithFilterCategories:filterCategories];
  [_patchSearchController updateSearchResultsWithQuery:query
                                      filterCategories:filterCategories
                                               layerId:_patchSearchController.layerId];
}

- (void)_removeSelectedLayerIDIfNeededWithFilterCategories:(NSArray<NSNumber *> *)filterCategories
{
  BOOL hasLayerFilterCategory = NO;
  for (NSNumber *filterCategory in filterCategories) {
    const DEPatchGraphSearchFilterCategory category =
      static_cast<DEPatchGraphSearchFilterCategory>(filterCategory.unsignedIntegerValue);
    if (category == DEPatchGraphSearchFilterCategoryLayer) {
      hasLayerFilterCategory = YES;
      break;
    }
  }

  if (!hasLayerFilterCategory) {
    _patchSearchController.layerId = std::nullopt;
  }
}

- (DEDropdownMenu)navBarSearchGetLayerMenu
{
  DEDropdownMenu menu = menuItemsForLayersOfContainer(_patchSearchController.layerId,
                                                      _currentContainer,
                                                      _editorInterface.modelController.composition,
                                                      self,
                                                      @selector(layerIDMenuOptionPicked:));

  // Disable the menu item if the layer doesn't have patch associated with it
  for (NSMenuItem *const item in menu.menu.itemArray) {
    const DEIdentifier layerId = [item.representedObject deIdentifierValue];
    if ([_layerToPatchesState associatedPatchIdsForLayerId:layerId].count == 0) {
      item.enabled = NO;
    }
  }

  // Manually add the "invalid layer" item to the menu only for patch graph search
  // layer list menu, if it doesn't exist yet
  const NSInteger indexOfInvalidLayer = [menu.menu indexOfItemWithTitle:kInvalidLayerItemTitle];
  if ([_layerToPatchesState associatedPatchIdsForInvalidLayer].count && indexOfInvalidLayer == -1) {
    NSMenuItem *const invalidLayerMenuItem = [[NSMenuItem alloc] initWithTitle:kInvalidLayerItemTitle
                                                                        action:@selector(invalidLayerMenuOptionPicked:)
                                                                 keyEquivalent:@""];
    invalidLayerMenuItem.target = self;
    invalidLayerMenuItem.indentationLevel = 1;
    invalidLayerMenuItem.state = _patchSearchController.layerId == kInvalidLayerID;
    [menu.menu insertItem:invalidLayerMenuItem atIndex:0];
    [menu.menu insertItem:[NSMenuItem separatorItem] atIndex:1];
  }

  return menu;
}

- (void)invalidLayerMenuOptionPicked:(NSMenuItem *)option
{
  if (_patchSearchController.layerId.has_value()) {
    DSetterReturnIfSameValue(_patchSearchController.layerId.value(), kInvalidLayerID);
  }

  _patchSearchController.layerId = kInvalidLayerID;
  [self _updatePatchGraphSearchSelectedLayer];
}

- (void)layerIDMenuOptionPicked:(NSMenuItem *)option
{
  if (![option.representedObject isKindOfClass:[NSNumber class]]) {
    DEReportMustFix(@"MenuItem representedObject should have been a number but it was %@",
                    [option.representedObject class]);
    return;
  }

  const DEIdentifier selectedLayerID = [option.representedObject deIdentifierValue];
  if (_patchSearchController.layerId.has_value()) {
    DSetterReturnIfSameValue(_patchSearchController.layerId.value(), selectedLayerID);
  }

  _patchSearchController.layerId = selectedLayerID;
  [self _updatePatchGraphSearchSelectedLayer];
}

- (void)_updatePatchGraphSearchSelectedLayer
{
  NSString *const selectedLayerName = _patchSearchController.layerId.has_value()
    ? nameForLayerMenuItem(
        _patchSearchController.layerId.value(), _currentContainer, _editorInterface.modelController.composition)
    : kPatchGraphSearchDefaultLayerLabel;
  [_controller.navigationBarView updateSelectedLayerName:selectedLayerName shouldFocus:YES];
  [_patchSearchController updateSearchResultsWithFilterCategories:_patchSearchController.filterCategories
                                                          layerId:_patchSearchController.layerId];
}

#pragma mark - DEPatchSearchControllerDelegate

- (NSArray<NSNumber *> *)searchController:(DEPatchSearchController *)controller searchResultsForQuery:(NSString *)query
{
  if (query.length == 0) {
    return nil;
  }

  NSArray<DEPatchInstance *> *const filteredPatches =
    [_currentContainer findSubpatchesMatchingSearchQuery:query
                                     prototypeNameLookup:_prototypeNameLookup
                                  wirelessBroadcastState:self.wirelessBroadcastState];
  return [filteredPatches map:^id(DEPatchInstance *obj) {
    return @(obj.identifier);
  }];
}

- (NSArray<NSNumber *> *)searchController:(DEPatchSearchController *)controller
        searchResultsWithFilterCategories:(NSArray<NSNumber *> *)filterCategories
                                  layerId:(std::optional<DEIdentifier>)layerId
{
  return [_layerToPatchesState associatedPatchIdsWithFilterCategories:filterCategories layerId:layerId];
}

- (void)searchController:(DEPatchSearchController *)controller
    didUpdateSearchIndex:(NSUInteger)index
             resultCount:(NSUInteger)count
{
  _selectedSearchResultIndex = index;
  // Make sure that the corresponding patch for the search result has a view, so that we
  // can center on it and have it be visible.
  if (_searchResults.count > _selectedSearchResultIndex) {
    const auto searchResultPatchID = _searchResults[_selectedSearchResultIndex].deIdentifierValue;
    DEPatchViewLayout *patchLayout = [_patchLayouts objectForIdentifier:searchResultPatchID];
    [self getOrCreatePatchViewForLayout:patchLayout createIfOffscreen:YES];
  }

  [self _invalidatePropertiesForAllPatchViews];

  [_controller.navigationBarView setSearchResultIndex:index andCount:count];
}

- (void)searchController:(DEPatchSearchController *)controller shouldFocusSearchResult:(NSNumber *)searchResult
{
  DEIdentifier identifier = searchResult.deIdentifierValue;
  self.userInitiatedScrollViewBoundsChange = YES;
  [self bounceAndCenterPatchWithIdentifier:identifier];
  self.userInitiatedScrollViewBoundsChange = NO;
}

- (void)searchController:(DEPatchSearchController *)controller
    updatedSearchResults:(nullable NSArray<NSNumber *> *)searchResults
    isCurrentlySearching:(BOOL)currentlySearching
{
  // If we are currently searching then update the component to reflect search UI.
  // If not clear out the search results so we show our normal UI state
  if (currentlySearching && searchResults.count > 0) {
    _searchResults = searchResults;
  } else {
    _searchResults = nil;
  }
  [self _invalidatePropertiesForAllPatchViews];
}

#pragma mark - Wireless

- (void)wirelessReceiver:(DEIdentifier)receiver shouldFocusBroadcaster:(DEIdentifier)broadcaster
{
  _editorInterface.editor.focus = [DEEditorFocus graphPatch:broadcaster];
  [self bounceAndCenterPatchWithIdentifier:broadcaster];
}

- (void)wirelessReceiver:(DEIdentifier)receiver shouldConnectToBroadcaster:(DEIdentifier)broadcaster
{
  [_controller wirelessReceiver:receiver shouldConnectToBroadcaster:broadcaster];
}

- (void)wirelessReceiverShouldConnectToGlobalBroadcasterWithType:(DETypeInfo *)broadcasterTypeInfo
                                                         andName:(NSString *)broadcasterName
                                                        forPatch:(DEIdentifier)patchIdentifier
{
  [_controller wirelessReceiver:patchIdentifier
    shouldConnectToGlobalBroadcasterWithType:broadcasterTypeInfo
                                     andName:broadcasterName];
}

// Method to be called when wireless receiver connection is "None"
- (void)globalWirelessReceiverRemoveConnection:(DEIdentifier)patchIdentifier
{
  [_controller globalWirelessReceiverRemoveConnection:patchIdentifier];
}

#pragma mark - Cursor Management

- (void)cursorUpdate:(NSEvent *)event
{
  if (_spaceDragging) {
    [[DRCursor closedHandCursor] set];
  } else {
    [super cursorUpdate:event];
  }
}

#pragma mark - DEConnectionContextMenuDelegate

- (void)contextMenuReplaceExistingConnectionForDraggingTarget:(DEConnectionDraggingTarget *)target
{
  [_connectionController replaceExistingConnectionForDraggingTarget:target];
}

- (void)contextMenuCreateLogicPatchForDraggingTarget:(DEConnectionDraggingTarget *)target
                                    withPrototypeKey:(NSString *)key
{
  [_connectionController createLogicPatchForDraggingTarget:target withPrototypeKey:key];
}

#pragma mark - DEModelObserver

- (void)modelController:(DEModelController *)modelController
   didUpdateComposition:(DEComposition *)updatedComposition
               withDiff:(DECompositionDiff *)diff
{
  DEContainerDiff *currentContainerDiff = [diff diffForChangedContainer:_currentContainer.identifier];

  // Bail early if no popovers and no selected layer in search.
  // Be sure to add more checks to avoid early return if you need to check things below.
  if ((!_valuePopoverController && _detachedValueInspectors.count == 0) &&
      !_patchSearchController.layerId.has_value()) {
    return;
  }

  // Update popovers for changed patches
  for (DEInstanceDiff *changedPatch in currentContainerDiff.patchGraphDiff.changedPatches) {
    DEPatchInstance *newPatchInstance = changedPatch.updatedInstance;
    DEPatchInstance *oldPatchInstance = changedPatch.oldInstance;
    NSMutableArray *newPorts = [NSMutableArray arrayWithArray:newPatchInstance.inputs];
    [newPorts addObjectsFromArray:newPatchInstance.outputs];
    NSMutableArray *oldPorts = [NSMutableArray arrayWithArray:oldPatchInstance.outputs];
    [oldPorts addObjectsFromArray:oldPatchInstance.outputs];
    [self updateValueInspectorsForPatch:newPatchInstance
                               newPorts:[NSSet setWithArray:newPorts]
                               oldPorts:[NSSet setWithArray:oldPorts]];

    // The layer's name can be changed, update search bar layer label to match the current layer's name
    if (_patchSearchController.layerId.has_value() &&
        newPatchInstance.identifier == _patchSearchController.layerId.value() &&
        ![newPatchInstance.name isEqualToString:oldPatchInstance.name]) {
      [_controller.navigationBarView updateSelectedLayerName:newPatchInstance.name shouldFocus:NO];
    }
  }

  for (DEPatchInstance *deletedPatch in currentContainerDiff.patchGraphDiff.deletedPatchInstances) {
    // A layer can be deleted, update search bar layer label to "Invalid Layer" in this case
    if (_patchSearchController.layerId.has_value() &&
        deletedPatch.identifier == _patchSearchController.layerId.value()) {
      _patchSearchController.layerId = kInvalidLayerID;
      [self _updatePatchGraphSearchSelectedLayer];
    }
  }

  // Remove value inspectors for removed connections
  NSSet<DEConnectionModel *> *deletedConnections = currentContainerDiff.patchGraphDiff.deletedConnections;
  NSMutableArray<NSNumber *> *removedConnectionPortIDs = [NSMutableArray arrayWithCapacity:deletedConnections.count];
  for (DEConnectionModel *connection in deletedConnections) {
    [removedConnectionPortIDs addObject:@(connection.toPort)];
  }
  [self closeDetachedPopoversForPorts:removedConnectionPortIDs];
}

- (void)updateValueInspectorsForPatch:(DEPatchInstance *)newPatchInstance
                             newPorts:(NSSet<DEPortModel *> *)newPorts
                             oldPorts:(NSSet<DEPortModel *> *)oldPorts
{
  NSMutableSet<DEPortModel *> *removedPorts = oldPorts.mutableCopy;
  [removedPorts minusSet:newPorts];

  // delete removed ports
  NSMutableArray<NSNumber *> *removedPortIDs = [NSMutableArray arrayWithCapacity:removedPorts.count];
  for (DEPortModel *port in removedPorts) {
    [removedPortIDs addObject:@(port.identifier)];
  }
  [self closeDetachedPopoversForPorts:removedPortIDs];

  // close attached popover as necessary
  [self closeValueInspector:DEValueInspectorAutomaticCloseNoLongerPort];

  [self updateVisibleLoopPorts];
}

- (void)modelControllerDidUpdateExecutionContext:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didLoadSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
}

- (void)modelController:(DEModelController *)modelController
    didUpdateSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
}

- (void)modelController:(DEModelController *)modelController didUpdateResources:(DEResourceManager *)resourceManager
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
{
}

- (void)modelController:(DEModelController *)modelController didUpdateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
}

- (void)modelController:(DEModelController *)modelController didUpdateErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
}

- (void)modelController:(DEModelController *)modelController
  didCommitValueForPortId:(DEIdentifier)portID
              commitValue:(nullable DEValue *)value
                 oldValue:(nullable DEValue *)oldValue
{
}

- (void)modelControllerDidAttemptToEditExternalComponent:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didAddConnections:(NSArray<DEConnectionModel *> *)connections
{
}

- (void)modelController:(DEModelController *)modelController
   didRemoveConnections:(NSArray<DEConnectionModel *> *)connections
{
}

#pragma mark - DEValueInspectorViewControllerDelegate

- (void)valueInspector:(DEValueInspectorViewController *)controller
  changeSelectedLoopIndex:(NSUInteger)selectedLoopIndex
{
  [_editorInterface.editor setVisibleLoopIndex:selectedLoopIndex];

  for (NSNumber *portId in _detachedValueInspectors) {
    [_detachedValueInspectors[portId] setSelectedLoopIndex:selectedLoopIndex];
  }
  if (_valuePopoverController.valueInspector) {
    [_valuePopoverController.valueInspector setSelectedLoopIndex:selectedLoopIndex];
  }
}

#pragma mark - NSWindowDelegate

- (void)windowWillClose:(NSNotification *)notification
{
  NSWindow *window = [notification object];
  // Grab the content view as the view controller may have already been cleared.
  if (auto inspectorView = DESafeCastToClass(window.contentView, DEValueInspectorView)) {
    // Remove it, but do not trigger a close, so we do not double close.
    [_detachedValueInspectors removeObjectForKey:@(inspectorView.dictionaryPortId)];
  }
}

#pragma mark - DEPatchViewDelegate

- (void)repositionPatchWithDelta:(CGPoint)delta forPatch:(DEPatchInstance *)patch
{
  if (![self canEditCurrentContainer]) {
    return;
  }

  DEInsertionModel *currentInsertion = _editorInterface.currentContainerInsertionModel;
  _dragMovingPatchPositions = patchPositions(@[ @(patch.identifier) ], _currentContainer, nullptr);
  currentInsertion = [currentInsertion
    insertionModelWithPatch:applyPatchDraggingDelta(currentInsertion.patch, _dragMovingPatchPositions, delta)];
  [_editorInterface.editor insertInsertionModel:currentInsertion];
}

- (void)autoLayoutComment:(DEIdentifier)commentIdentifier
{
  NSArray<NSNumber *> *patchesInComment =
    [self patchesForSelectionInCommentRect:[self boundingRectOfPatch:commentIdentifier]];
  if (patchesInComment.count > 0) {
    [self autoLayoutPatches:patchesInComment];
  }
}

/**
 Pass in a location in the graph coordinates to see if the desired patch view is the top view visible at said location for hover
 events. Comment patch views do not respond to hover events, so they are ignored.
 */
- (BOOL)isTopPatchForHoverEvents:(DEPatchView *)patchView atPoint:(NSPoint)point
{
  CGPoint locationInGraph = [self convertPointToGraph:point fromView:nil];
  for (const NSView *subview in _patchesView.subviews.reverseObjectEnumerator) {
    // We do not want to include comment patch views in processing hover events because comment patch views have
    // not hover functionality, and they can block events getting to the patches "beneath" them.
    if (CGRectContainsPoint(subview.frame, locationInGraph) && DESafeCastToClass(subview, DECommentPatchView) == nil) {
      return subview == patchView;
    }
  }
  return NO;
}

- (BOOL)shouldDismissExtendedPortViewUsingMouseLocation:(CGPoint)mouseLocationInWindow
{
  if ([_focusedPortValueViewController isEditing]) {
    return NO;
  }
  return YES;
}

- (BOOL)isDisplayingExtendedViewForPortController:(DEPortValueViewController *)portValueViewController
                                   editingSubport:(NSUInteger)editingSubport
{
  return NO;
}

- (void)showExtendedValue:(DEPortValueViewController *)portValueViewController
           componentIndex:(NSUInteger)componentIndex
                  editing:(BOOL)editing
                    force:(BOOL)force
{
  if (_focusedPortValueViewController != portValueViewController &&
      (![_focusedPortValueViewController isEditing] || portValueViewController == nil || force)) {
    [portValueViewController setEditing:editing withSubport:componentIndex];
    _focusedPortValueViewController = portValueViewController;
  }
}

- (BOOL)isShowingExtendedValueViewForPatch:(DEIdentifier)identifier
{
  return _focusedPortValueViewController.path.patch == identifier;
}

- (void)autoLayoutSelectedPatches:(NSArray<NSNumber *> *)patches
{
  [self autoLayoutPatches:patches];
}

#pragma mark - Private methods from DENativePatchEditorView

- (void)_invalidatePropertiesForAllPatchViews
{
  _needsPatchPropertiesUpdate = YES;
  [self setNeedsLayout];
}

- (void)_updatePatchViewProperties:(nullable DEPatchView *)hostView
{
  if (!hostView) { // Convenient to allow nil to this function
    return;
  }

  hostView.focus = self.focus;
  hostView.connectedPorts = self.connectedPorts;
  hostView.loopedPorts = self.loopedPorts;
  hostView.systemLookup = self.systemLookup;
  hostView.currentContainer = self.currentContainer;

  if ([hostView isKindOfClass:[DEWirelessReceiverPatchView class]]) {
    ((DEWirelessReceiverPatchView *)hostView).wirelessBroadcastState = self.wirelessBroadcastState;
  }

  DEPatchInstance *patch = hostView.patch;
  hostView.isStillBeingInserted = [_insertionPatchIDs containsObject:@(patch.identifier)];
  // Only sync the hidden state on patches being inserted as offscreen patches are hidden
  // and we could otherwise unhide them and cause chaos when you move patches around.
  if (hostView.isStillBeingInserted) {
    hostView.hidden = self.insertedPatchesAreHidden;
  }

  DEPatchSearchStyle searchStyle = DEPatchSearchStyleNotSearching;
  if (_searchResults != nil && self.focus.target == DEEditorFocusTargetSearchBar) {
    if ([_searchResults containsObject:@(patch.identifier)]) {
      if ([_searchResults indexOfObject:@(patch.identifier)] == _selectedSearchResultIndex) {
        searchStyle = DEPatchSearchStyleMatchedActive;
      } else {
        searchStyle = DEPatchSearchStyleMatchedNotActive;
      }
    } else {
      // Searching, but not a match
      searchStyle = DEPatchSearchStyleNotMatched;
    }
  }
  hostView.searchStyle = searchStyle;
}

#pragma mark - Content Size

- (CGRect)_boundingRectForAllPatchLayouts
{
  __block CGRect totalFrame = CGRectNull;
  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull patchView, BOOL *_Nonnull stop) {
      totalFrame = CGRectUnion(totalFrame, patchView.frame);
    }];
  if (CGRectIsNull(totalFrame)) {
    totalFrame = CGRectZero;
  }
  return totalFrame;
}

- (void)_updateBoundingRect:(CGRect)newBoundingRect
{
  if (!CGRectEqualToRect(_currentBoundingRect, newBoundingRect) || CGSizeEqualToSize(_contentSize, CGSizeZero)) {
    _patchEditorNeedsBoundsUpdate = YES;
    _currentBoundingRect = newBoundingRect;
  }
  _needsBoundingRectUpdate = NO;
}

/**
 For manual changes to magnification (cmd+/cmd-), and when live zoom ends, notify this scroll container to update content scale
 */
- (void)updateContentsScale
{
  const CGFloat contentScale = [self patchContentsScale];
  [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull patchView, BOOL *_Nonnull stop) {
    patchView.contentsScale = contentScale;
  }];
}

- (CGFloat)patchContentsScale
{
  return self.de_backingScaleFactor;
}

- (void)recalculateLayoutOriginsAndUpdatePortPositions
{
  [self _updateLayoutsBy:^DEPatchViewLayout *(DEIdentifier identifier, DEPatchViewLayout *layout, BOOL *stop) {
    return [layout layoutWithOrigin:[self originInEditorPosition:layout.patch.editorData.position]];
  }];
}

- (void)_updatePatchesOffscreenStatus
{
  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull patchLayout, BOOL *_Nonnull stop) {
      [self getOrCreatePatchViewForLayout:patchLayout createIfOffscreen:NO];
    }];
}

- (void)_recenterPatchEditorIfNeeded
{
  if (!_patchEditorNeedsRecenter) {
    return;
  }
  if (CGSizeEqualToSize(_scrollViewSize, CGSizeZero)) {
    return; // We can't center until the scrollView has a size
  }

  _patchEditorNeedsRecenter = NO;

  // Short circuit if we have no frames
  if (_patchLayouts.count == 0) {
    return;
  }

  // Finds the average center of all the patches and then builds a rect around the center the size of the
  // editor, so we can ensure it is visible as a way of centering the editor on the graph. Note that if
  // a composition has two separate clusters of patches, we'll go in the middle, which might be empty.
  __block NSUInteger patchCount = 0;
  __block CGPoint center = CGPointZero;
  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull patchViewLayout, BOOL *_Nonnull stop) {
      CGRect frame = patchViewLayout.frame;
      center.x += frame.origin.x + frame.size.width / 2;
      center.y += frame.origin.y + frame.size.height / 2;
      ++patchCount;
    }];

  center.x /= static_cast<CGFloat>(patchCount);
  center.y /= static_cast<CGFloat>(patchCount);

  CGSize size = _scrollView.superview.bounds.size;
  CGRect rect = CGRectMake(center.x - size.width / 2, center.y - size.height / 2, size.width, size.height);
  [_scrollView.documentView scrollRectToVisible:rect];
}

#pragma mark - DENativePatchComponentHostViewDelegate

/**
 Searches for a port at a point in the patch. Skips dimmed patches. If the action is dragging, events will be passed through to the patch.
 */
- (DEHitPortResult)targetAtPoint:(CGPoint)point
{
  return [self targetAtPoint:point snappedPoint:nil /* No snapping for this API */];
}

/**
 Same as above, but allows the callsite to know if snapping occurred. If snappedPoint is nil, then this code will presume that we don't want to enable snapping
 */
- (DEHitPortResult)targetAtPoint:(CGPoint)point snappedPoint:(nullable CGPoint *)snappedPoint
{
  const DEConnectionSnapStyle snapStyle = DEStyle.connectionSnapStyle;
  const CGFloat snapExpansion = -([DEStyle snapAmountForSnapStyle:snapStyle]);
  const BOOL shouldSnap = (snapStyle != DEConnectionSnapStyleNone) && snappedPoint != nil;
  __block DEHitPortResult result;
  [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull patchView, BOOL *_Nonnull stop) {
    // For snapping, we also want to increase where our patch frame is, since we
    // don't check the ports if the mouse position is outside our frame
    CGRect patchViewFrame = patchView.frame;
    if (shouldSnap) {
      patchViewFrame = CGRectInset(patchViewFrame, snapExpansion, snapExpansion);
    }
    // Ignore if being inserted or does not intersect this patch.
    if (patchView.isStillBeingInserted || !CGRectContainsPoint(patchViewFrame, point)) {
      return;
    }

    // We found the patch
    result.parent = patchView.patch;

    // Each port frame will be in the patch's view coordinates, so we convert the point
    const CGPoint pointInPatch = point - patchView.frame.origin;
    __block DEPortModel *foundPort = nil;
    __block BOOL foundPortIsInput = NO;
    const auto patchLayout = self->_patchLayouts[patchView.patch.identifier];
    [patchLayout enumeratePortLayouts:^(DEPortViewLayout *_Nonnull layout) {
      const CGPoint portLayoutOrigin = [patchLayout originForPortLayoutInParent:layout];
      CGRect portFrameRelativeToPatch = {portLayoutOrigin - patchLayout.frame.origin, layout.frame.size};
      // If we support snapping, expand our port frame to be a larger target
      CGPoint portAlignmentCenter = CGPointZero;
      if (shouldSnap) {
        // Work out where this snap should anchor
        portAlignmentCenter = {
          portFrameRelativeToPatch.origin.x + layout.portDotFrame.origin.x + (layout.portDotFrame.size.width / 2),
          portFrameRelativeToPatch.origin.y + layout.portDotFrame.origin.y + (layout.portDotFrame.size.height / 2)};
        // Expand our frame so the snapping can occur (but only in a horizontal direction)
        // Otherwise it will conflict with other ports in the stack
        portFrameRelativeToPatch = CGRectInset(portFrameRelativeToPatch, snapExpansion, 0);
      }
      if (CGRectContainsPoint(portFrameRelativeToPatch, pointInPatch)) {
        foundPort = layout.portModel;
        foundPortIsInput = layout.isInput;
        if (shouldSnap && snappedPoint) {
          // Return where this real target is inside the patch and convert back to view coordinate
          const CGPoint withPatchOrigin = portAlignmentCenter + patchView.frame.origin;
          *snappedPoint = [self convertPoint:withPatchOrigin fromView:patchView.superview];
        }
      }
    }];

    if (foundPort != nil) {
      result.port = foundPort;
      result.isInput = foundPortIsInput;
      *stop = YES;
    }
  }];
  return result;
}

- (DIdentifierDictionary<DEPatchViewLayout *> *)patchLayouts
{
  return _patchLayouts.immutableCopy;
}

#pragma mark - DEPatchViewDelegate

- (DEPatchViewLayout *)patchLayoutByID:(DEIdentifier)patchID
{
  auto layout = _patchLayouts[patchID];
  DEReportMustFixIfNil(layout, @"Layout must exist.");
  return layout;
}

- (void)updatePatchLayout:(DEPatchViewLayout *)patchViewLayout
{
  DEPatchViewLayout *oldPatchViewLayout = _patchLayouts[patchViewLayout.patch.identifier];

  _patchLayouts[patchViewLayout.patch.identifier] = patchViewLayout;

  // Work out info from the layout and cache it so we can query it as needed

  // Position changed if we didn't have an old position or the origin of the patch changed.
  __block BOOL positionChanged =
    oldPatchViewLayout == nil || !CGPointEqualToPoint(oldPatchViewLayout.frame.origin, patchViewLayout.frame.origin);

  // Check for updated port positions
  [patchViewLayout enumeratePortLayouts:^(DEPortViewLayout *_Nonnull portLayout) {
    const CGPoint portPosition = [patchViewLayout originForPortLayoutInParent:portLayout] +
      (CGPoint) {CGRectGetMidX(portLayout.portDotFrame), CGRectGetMidY(portLayout.portDotFrame)};

    if (!positionChanged) {
      const auto &oldPosition = self->_portPositions.find(portLayout.portModel.identifier);
      if (oldPosition == self->_portPositions.end() || !CGPointEqualToPoint(oldPosition->second, portPosition)) {
        positionChanged = YES;
      }
    }

    self->_portPositions[portLayout.portModel.identifier] = portPosition;
  }];

  DEPatchView *patchView;

  if (positionChanged) {
    [self notifyPortPositionObservers];
    patchView = [self viewForPatch:patchViewLayout.patch.identifier];
    [patchView mountPatch:patchViewLayout.patch];
    if (patchView.isStillBeingInserted) {
      [self _updateInsertionBoundingRect];
    }
  }

  // If we did not grab the patch view above, grab one now, but only if it's onscreen.
  // We only want to force reconfiguration for offscreen views if their port positions change.
  if (!patchView) {
    patchView = [self getOrCreatePatchViewForLayout:patchViewLayout createIfOffscreen:NO];
  }

  if (patchView) {
    [patchView setNeedsReconfiguration];
  }

  // If we're inserting and the patch view fits within the visible scroll document then we can optimize
  // adjusting our bounds until after insertion has finished. This makes insertion faster because there is less
  // layout triggered. This layout can cause the patch picker to jump around as well so this helps it open more
  // consistently without an additional layout pass after the picker is shown.
  const CGRect inScrollView = [_scrollView convertRect:patchViewLayout.frame fromView:self];
  _canOptimizeLayoutDuringInsertion = _inserting && CGRectContainsRect(_scrollView.documentView.bounds, inScrollView);
  if (!_canOptimizeLayoutDuringInsertion) {
    if (!CGRectContainsRect(_currentBoundingRect, patchViewLayout.frame)) {
      _needsBoundingRectUpdate = YES;
      [self setNeedsLayout];
    }
  }
}

- (CGPoint)originInEditorPosition:(CGPoint)position
{
  return [self convertFromContentPoint:position];
}

- (NSArray<NSString *> *)componentPrototypesInDependencyOrder
{
  return [self.modelController.composition componentPrototypesInDependencyOrder];
}

- (NSArray<DEWirelessReceiverOrigin *> *)globalBroadcasterPatches
{
  return _wirelessBroadcastState.globalBroadcasterPatches;
}

- (NSArray<DEWirelessReceiverOrigin *> *)localBroadcasterPatches
{
  return _wirelessBroadcastState.localBroadcasterPatches;
}

- (nullable DEWirelessReceiverOrigin *)receiverOriginForReceiverPatch:(DEIdentifier)identifier
{
  return [_wirelessBroadcastState receiverOriginForReceiverPatch:identifier];
}

- (nullable NSString *)layerNameForPatch:(DEPatchInstance *)patch
{
  if (([patch isLayerOutput] || [patch isLayerBindingOrCombiner]) && patch.editorData.layerId != DEIdentifierInvalid) {
    DEPatchInstance *const layerPatchInstance =
      [self.currentContainer findPatchWithIdentifier:patch.editorData.layerId];
    return layerPatchInstance.name;
  }
  return nil;
}

#pragma mark - Queries

- (CGPoint)convertToContentPoint:(CGPoint)p
{
  p.x += _contentOrigin.x;
  p.y += _contentOrigin.y;
  p.x /= _gridSize.width;
  p.y /= _gridSize.height;
  return p;
}

- (CGPoint)convertFromContentPoint:(CGPoint)p
{
  p.x *= _gridSize.width;
  p.y *= _gridSize.height;
  p.x -= _contentOrigin.x;
  p.y -= _contentOrigin.y;
  return p;
}

- (CGRect)convertToContentRect:(CGRect)rect
{
  return {.origin = [self convertToContentPoint:rect.origin],
          .size = {
            rect.size.width / _gridSize.width,
            rect.size.height / _gridSize.height,
          }};
}

- (NSDictionary<NSNumber *, NSValue * /* CGPoint */> *)positionsOfPatchesWithIdentifiers:
  (NSArray<NSNumber *> *)identifiers
{
  NSMutableDictionary<NSNumber *, NSValue *> *const results = [NSMutableDictionary new];
  for (NSNumber *identifier in identifiers) {
    DEPatchViewLayout *const layout = _patchLayouts[identifier.deIdentifierValue];
    results[identifier] = [NSValue valueWithPoint:[self convertToContentPoint:layout.frame.origin]];
  }
  return results;
}

- (CGPoint)positionOfPortWithIdentifier:(DEIdentifier)identifier
{
  const auto &it = _portPositions.find(identifier);
  if (it == _portPositions.end()) {
    return CGPointZero;
  }
  return it->second;
}

- (std::unordered_map<DEIdentifier, CGPoint> &)portLocationsInPatchEditor
{
  return _portPositions;
}

- (void)addPortPositionObserver:(id<DEPortPositionObserver>)observer
{
  [_positionObservers addObject:observer];
}

- (void)removePortPositionObserver:(id<DEPortPositionObserver>)observer
{
  [_positionObservers removeObject:observer];
}

- (void)notifyPortPositionObservers
{
  for (id<DEPortPositionObserver> observer in _positionObservers) {
    [observer portPositionsChanged];
  }
}

/**
 Given a set of patch identifiers, this returns the CGRectUnion of all the frames

 @param identifiers The identifiers of patches
 @return The union rect of the passed in patches
 */
- (CGRect)boundingRectOfPatches:(id<NSFastEnumeration>)identifiers
{
  CGRect unionFrame = CGRectNull;
  for (NSNumber *boxed in identifiers) {
    const CGRect patchFrame = [self boundingRectOfPatch:boxed.deIdentifierValue];
    if (!CGRectIsEmpty(patchFrame)) {
      unionFrame = CGRectUnion(unionFrame, patchFrame);
    }
  }
  if (CGRectIsNull(unionFrame)) {
    unionFrame = CGRectZero;
  }
  return unionFrame;
}

- (NSArray<NSNumber *> *)commentPatchesAroundPatchID:(DEIdentifier)patchID
{
  DEPatchViewLayout *patchLayout = [self layoutForPatch:patchID];
  if (patchLayout == nil) {
    DEReportMustFix(@"Unable to finding layout for patch %llu.", patchID);
    return @[];
  }

  NSMutableArray<NSNumber *> *result = [NSMutableArray array];
  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull candidatePatchLayout, BOOL *_Nonnull stop) {
      if (DECommentPatchViewLayout *commentLayout = DESafeCastToClass(candidatePatchLayout, DECommentPatchViewLayout)) {
        if ([DECommentMembership commentFrame:commentLayout.frame containsPatchFrame:patchLayout.frame]) {
          [result addObject:@(identifier)];
        }
      }
    }];
  return [result copy];
}

- (NSArray<NSNumber *> *)patchesForSelectionInRect:(CGRect)selectionRect
{
  NSMutableArray<NSNumber *> *s = [NSMutableArray array];

  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull patchLayout, BOOL *_Nonnull stop) {
      const CGRect &patchFrame = patchLayout.frame;
      DECommentPatchViewLayout *commentLayout = DESafeCastToClass(patchLayout, DECommentPatchViewLayout);
      bool intersects = !commentLayout && CGRectIntersectsRect(patchFrame, selectionRect);
      if (intersects) {
        [s addObject:@(patchLayout.patch.identifier)];
      }
      // When selecting a comment patch you can't just intersect with the comment patch you need to intersect the top background
      if (commentLayout) {
        if ([commentLayout rectIntersectsTopBackground:selectionRect]) {
          [s addObject:@(patchLayout.patch.identifier)];
        }
      }
    }];

  return s;
}

- (NSArray<NSNumber *> *)patchesForSelectionInCommentRect:(CGRect)selectionRect
{
  NSMutableArray<NSNumber *> *s = [NSMutableArray array];

  // When dragging a comment we automatically add the contained patches. A patch must be totally contained,
  // which makes it different from the other methods which just look for intersection.
  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull patchLayout, BOOL *_Nonnull stop) {
      const CGRect &patchFrame = patchLayout.frame;
      if (CGRectContainsRect(selectionRect, patchFrame)) {
        [s addObject:@(patchLayout.patch.identifier)];
      }
    }];

  return s;
}

- (nullable DEPatchInstance *)patchAtPoint:(CGPoint)point
{
  __block DEPatchInstance *instance;
  [_patchLayouts
    enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *_Nonnull patchLayout, BOOL *_Nonnull stop) {
      if (CGRectContainsPoint(patchLayout.frame, point)) {
        instance = patchLayout.patch;
        *stop = YES;
      }
    }];
  return instance;
}

- (nullable DEPatchViewLayout *)layoutForPatch:(DEIdentifier)identifier
{
  return _patchLayouts[identifier];
}

- (void)_updateLayoutsBy:
  (DEPatchViewLayout *(NS_NOESCAPE ^)(DEIdentifier identifier, DEPatchViewLayout *layout, BOOL *stop))updateBlock
{
  DIdentifierMutableDictionary<DEPatchViewLayout *> *updatedLayouts = [DIdentifierMutableDictionary new];
  [_patchLayouts enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *layout, BOOL *stop) {
    DEPatchViewLayout *updated = updateBlock(identifier, layout, stop);
    if (updated != layout) {
      updatedLayouts[identifier] = updated;
    }
  }];

  if (updatedLayouts.count > 0) {
    [updatedLayouts enumerateObjects:^(DEIdentifier identifier, DEPatchViewLayout *layout, BOOL *stop) {
      [self updatePatchLayout:layout];
    }];
    [self setNeedsLayout];
  }
}

- (nullable DEPatchView *)viewForPatch:(DEIdentifier)identifier
{
  return _patchViews[identifier];
}

- (void)drawPatchesInFront:(NSArray<NSNumber *> *)identifiers
{
  // we don't want to use removeFromSuperview since it removes the view from the responder chain
  // instead, we just modify subviews to put the view at the end so that it will be drawn in front
  NSMutableArray *mutableSubviews = [_patchesView.subviews mutableCopy];
  for (NSNumber *identifier in identifiers) {
    if (NSView *view = [self viewForPatch:identifier.longLongValue]) {
      [mutableSubviews removeObject:view];
      [mutableSubviews addObject:view];
    }
  }
  _patchesView.subviews = [mutableSubviews copy];
}

- (NSArray<DEPatchInstance *> *)updatedPatches:(NSArray<NSNumber *> *)patchIdentifiers
                                 withAlignment:(DEGraphComponentLayoutAlignment)alignment
{
  NSMutableArray<DEPatchView *> *patchViews = [[patchIdentifiers map:^DEPatchView *(NSNumber *identifier) {
    return _patchViews[identifier.deIdentifierValue];
  }] mutableCopy];

  NSMutableSet<NSNumber *> *patchesInSelectedComments = [NSMutableSet new];
  NSMutableDictionary<NSNumber *, NSMutableArray<DEPatchView *> *> *commentsToContainedPatches =
    [NSMutableDictionary new];
  for (DEPatchView *patchView in patchViews) {
    if (DECommentPatchView *commentPatchView = DESafeCastToClass(patchView, DECommentPatchView)) {
      DEIdentifier commentIdentifier = patchView.patch.identifier;
      NSArray<NSNumber *> *patchesInComment =
        [self patchesForSelectionInRect:[self boundingRectOfPatch:commentIdentifier]];
      for (NSNumber *patch in patchesInComment) {
        if (![patch isEqualTo:@(commentIdentifier)]) {
          [patchesInSelectedComments addObject:patch];
          NSNumber *commentIdentifierNSNumber = @(commentIdentifier);
          if (commentsToContainedPatches[commentIdentifierNSNumber] == nil) {
            commentsToContainedPatches[commentIdentifierNSNumber] = [NSMutableArray new];
          }
          [commentsToContainedPatches[commentIdentifierNSNumber]
            addObject:DESafeCastToClass([self viewForPatch:patch.deIdentifierValue], DEPatchView)];
        }
      }
    }
  }

  NSMutableSet<DEPatchView *> *selectedPatchViewsInSelectedComments = [NSMutableSet new];
  for (DEPatchView *patchView in patchViews) {
    if ([patchesInSelectedComments containsObject:@(patchView.patch.identifier)]) {
      [selectedPatchViewsInSelectedComments addObject:patchView];
    }
  }

  for (DEPatchView *selectedPatchViewInSelectedComments in selectedPatchViewsInSelectedComments) {
    [patchViews removeObject:selectedPatchViewInSelectedComments];
  }

  return alignPatches(patchViews, _currentContainer, _contentOrigin, alignment, commentsToContainedPatches);
}

/**
 Pressing tab should select the next port in a patch. This finds the port to select.
 */
- (nullable DEComponentIndexPath *)nextEditingPortInPatch:(DEIdentifier)identifier
                                                     port:(DEIdentifier)port
                                       inForwardDirection:(BOOL)isForward
{
  DEPatchView *patchView = _patchViews[identifier];
  if (!patchView) {
    return nil;
  }
  return [patchView nextEditingPortInForwardDirection:isForward];
}

#pragma mark - DEPortValueObserver

- (void)portValuesManager:(DEPortValuesManager *)manager
       didChangePortValue:(DEValue *)value
        forPortIdentifier:(DEIdentifier)portId
{
  if (_commentSizePortIdToCommentId.count(portId)) {
    DEIdentifier commentId = _commentSizePortIdToCommentId[portId];
    DECommentPatchViewLayout *commentLayout = DESafeCastToClass(_patchLayouts[commentId], DECommentPatchViewLayout);
    if (commentLayout) {
      DEFloatVec2 size = [value floatVec2Value];
      [self updatePatchLayout:[commentLayout layoutWithSize:{size.x, size.y}]];
    }
  }
}

#pragma mark - DEPreferencesObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[
    kDEPreferenceConnectionStyle,
    kDEPreferenceEnablePatchGraphHighContrast,
    kDEPreferenceHighlightBackwardsConnections,
    kDEPreferencePatchGraphAppearance,
    kDEPreferenceShowPatchLoopCounts,
    kDEPreferenceShowPatchPerformance,
    kDEPreferenceShowPatchAndPortIdentifiers,
    kDEPreferenceShowHiddenPatchesAndPorts,
  ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  if ([preference isEqualToString:kDEPreferencePatchGraphAppearance]) {
    DEPatchGraphAppearanceSync(self);
    [self updateBackground];
    // NOTE: There seems to be some issues with how quickly the appearance
    // is applied to subviews, so we need to let it apply this frame and then
    // actually force reload on the next frame so that everything will use
    // the correct color modes. This bug manifested itself as port labels
    // showing the wrong colors at various zoom levels.
    auto __weak weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      [weakSelf forceReload];
    });
  } else if ([preference isEqualToString:kDEPreferenceHighlightBackwardsConnections]) {
    _overlayConnectionsView.highlightBackwardsEdges = DEPreferences.highlightBackwardsConnections;
  } else if ([preference isEqualToString:kDEPreferenceConnectionStyle]) {
    _overlayConnectionsView.connectionStyle = (DEConnectionStyle)DEPreferences.connectionStyle;
  } else if ([preference isEqualToString:kDEPreferenceEnablePatchGraphHighContrast] ||
             [preference isEqualToString:kDEPreferenceShowPatchAndPortIdentifiers] ||
             [preference isEqualToString:kDEPreferenceShowHiddenPatchesAndPorts]) {
    [self forceReload];
  } else if ([preference isEqualToString:kDEPreferenceShowPatchLoopCounts] ||
             [preference isEqualToString:kDEPreferenceShowPatchPerformance]) {
    [_patchViews enumerateObjects:^(DEIdentifier identifier, DEPatchView *_Nonnull patchView, BOOL *_Nonnull stop) {
      // Update latest loop count value when preference enabled
      if (DEPreferences.showPatchLoopCounts) {
        patchView.loopCount = [self.modelController patchLoopCount:identifier];
      }
      if ([patchView isKindOfClass:[DEDefaultPatchView class]]) {
        DEDefaultPatchView *const defaultView = DESafeCastToClass(patchView, DEDefaultPatchView);
        [defaultView updateInfoDrawerVisibility];
      }
    }];
  }
}

#pragma mark - DEAppAppearanceObserver

- (void)appAppearanceDidChange
{
  [self forceReload];
}

#pragma mark - Patch Observation

- (void)addObserver:(id<DEPatchObserver>)observer forPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiers
{
  for (NSNumber *identifier in identifiers) {
    [[self viewForPatch:identifier.deIdentifierValue] addObserver:observer];
  }
  _observedPatchIdentifiers = identifiers;
}

- (void)removePatchObservers
{
  for (NSNumber *identifier in _observedPatchIdentifiers) {
    [[self viewForPatch:identifier.deIdentifierValue] removeObservers];
  }
  _observedPatchIdentifiers = nil;
}

@end

std::map<DEIdentifier, CGPoint>
patchPositions(NSArray *patchIdentifiers, DEPatchContainer *currentContainer, DEIdentifierMap map)
{
  std::map<DEIdentifier, CGPoint> positions;
  NSSet *pIDs = [NSSet setWithArray:patchIdentifiers];
  for (DEPatchInstance *draggingPatch in currentContainer.patchGraph.patches) {
    if ([pIDs containsObject:@(draggingPatch.identifier)]) {
      // Map this identifier to be the duplicated patch if we get a valid identifier map
      DEIdentifier mapped = map != nullptr ? map(draggingPatch.identifier) : draggingPatch.identifier;
      positions[mapped] = roundPatchPosition(draggingPatch.editorData.position);
    }
  }
  return positions;
}

DEPatchContainer *applyPatchDraggingDelta(DEPatchContainer *currentContainer,
                                          std::map<DEIdentifier, CGPoint> &initialPositions,
                                          CGPoint delta)
{
  return
    [currentContainer modelWithSubpatches:[currentContainer.patchGraph.patches map:^id(DEPatchInstance *draggingPatch) {
                        auto it = initialPositions.find(draggingPatch.identifier);
                        if (it != initialPositions.end()) {
                          // Dragging this patch: update position and see if it's the same as before
                          CGPoint pt = roundPatchPosition(it->second + delta); // snap to grid

                          // Since we could snap to the same point, check before propagating the change.
                          if (!CGPointEqualToPoint(pt, draggingPatch.editorData.position)) {
                            return [draggingPatch modelWithPosition:pt];
                          }
                        }
                        return draggingPatch;
                      }]];
}
