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

#import "DELayerListViewController.h"

#import <unordered_map>

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import <Carbon/Carbon.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSArray+DESelection.h>
#import <DesktopUIUtils/NSImage+Color.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEEditorShortcutRouter.h>
#import <EditorLib/DEEditorState.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInteractionMenu.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DESectionedViewController.h>
#import <EditorLib/DEStyle.h>
#import <EditorLib/DESystemLookup.h>
#import <EditorLib/NSImage+LayerIcons.h>
#import <EditorLib/NSViewController+DEAnalytics.h>
#import <EditorUtils/DEConnectionDraggingTarget.h>
#import <EditorUtils/DEDragTypes.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComposition.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEIdentifier.h>
#import <Model/DEInstanceDiff.h>
#import <Model/DELayer.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DELayerHierarchyEdit.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Enumerate.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortModel.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <Renderer/DRRenderer.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <ViewUtils/DEDragDestinationView.h>
#import <ViewUtils/DEMultiparameterAction.h>
#import <ViewUtils/DEOutlineRowView.h>
#import <ViewUtils/DEOutlineView.h>
#import <ViewUtils/DEPopover.h>
#import <ViewUtils/NSMenu+DelayedPopUp.h>
#import <ViewUtils/NSView+BackingScaleFactor.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Set.h>

#import "DEFlattenedLayerHierarchyModel.h"
#import "DELayerListDragDestinationView.h"
#import "DELayerListLayerRowView.h"
#import "DELayerListManipulationController.h"
#import "DELayerNavigationBar.h"
#import "DELayerNavigationItem.h"
#import "DELayerSearchManager.h"

static NSString *const kDefaultColumnIdentifier = @"main";
static NSString *const kDefaultRowIdentifier = @"row";
static NSString *const kDefaultCellIdentifier = @"cell";
static NSTimeInterval const kExternalFileDragExpansionDelay = 0.75;

struct DELayerListDropLocation {
  DEIdentifier parentLayerIdentifier;
  NSUInteger childIndex;
};

static NSArray<NSPasteboardType> *draggedTypes()
{
  static NSArray<NSPasteboardType> *types = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    types = @[
      DEDragTypeLayers,
      NSFilenamesPboardType,
      NSPasteboardTypeFileURL,
      UTTypeImage.identifier,
      (id)kPasteboardTypeFileURLPromise,
    ];
  });
  return types;
}

static BOOL isExternalFileDrag(NSPasteboard *pasteboard)
{
  return [pasteboard availableTypeFromArray:@[
           NSFilenamesPboardType,
           NSPasteboardTypeFileURL,
           (id)kPasteboardTypeFileURLPromise,
         ]] != nil;
}

@interface DELayerListViewController () <NSOutlineViewDataSource,
                                         DEOutlineViewDelegate,
                                         DEOutlineViewMenuDataSource,
                                         DELayerListLayerViewDelegate,
                                         DEPortValueObserver,
                                         DEComponentContextMenuDelegate,
                                         DELayerContextMenuDelegate,
                                         DELayerEditorSurfaceSupportsPatchInfo,
                                         DEEditorHotkeyHandler,
                                         DEEditorObserver,
                                         DEPatchBackStackObserver,
                                         DELayerNavigationBarDelegate,
                                         DEPreferencesObserver,
                                         DELayerListLayerRowViewDelegate,
                                         DELayerSearchObserver>

- (void)_cancelExternalFileDragExpansion;

@end

@implementation DELayerListViewController {
  DELayerListManipulationController *_manipulationController;

  std::unordered_map<DEIdentifier, DEIdentifier> _observedPortToLayerIdentifierMap;

  DELayerListDragDestinationView *_containerView;
  NSScrollView *_scrollView;
  DEOutlineView *_outlineView;
  NSHashTable<DEOutlineRowView *> *_rowViews;

  NSMutableSet<NSNumber *> *_expandedItems;

  DEPatchContainer *_containerBeingDisplayed;
  DEFlattenedLayerHierarchyModel *_flattenedHierarchy;

  DELayerNavigationBar *_navigationBar;
  BOOL _wantsNavigationBar;

  NSArray<DEPatchInstance *> *_selectedLayerPatches;

  __weak id<DEEditorControllerInterface> _editorInterface;

  BOOL _ignoringUpdates;
  BOOL _needsFullReload;
  BOOL _finishingLayout;

  NSTrackingArea *_hoverTrackingArea;
  NSTimer *_hoverTimer;
  std::optional<std::pair<DEIdentifier, NSInteger>> _hoveredLayerIDAndRowIndex;

  NSTimer *_externalFileDragExpansionTimer;
  DEIdentifier _externalFileDragExpansionLayerIdentifier;

  NSArray<NSNumber *> *_searchResults;
  BOOL _isSearching;

  // remember if this section was collapsed before searching to collapse after searching
  BOOL _isCollapsedBeforeSearching;
}

@dynamic view;
@synthesize collapsibleIdentifier;
@synthesize searchQuery = _searchQuery;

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

  _editorInterface = editorInterface;
  _rowViews = [NSHashTable weakObjectsHashTable];

  _manipulationController =
    [[DELayerListManipulationController alloc] initWithEditor:editor
                                            portValuesManager:portValuesManager
                                            bindingDataSource:modelController.bindingDataSource];

  [editor addEditorObserver:self];

  // TODO: Remove in favor of ModelController transactions
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(updatesStopped:)
                                               name:DEEditorSurfaceDispatcherStoppedUpdatesNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(updatesResumed:)
                                               name:DEEditorSurfaceDispatcherResumedUpdatesNotificaton
                                             object:nil];

  [[DEPreferencesObservationManager sharedInstance] addObserver:self];

  [layerSearchManager addObserver:self];
  _isSearching = NO;

  return self;
}

// TODO: Remove in favor of ModelController transactions
- (void)updatesStopped:(NSNotification *)notification
{
  NSSet<NSNumber *> *surfaceTypesToIgnore = notification.userInfo[DEEditorSurfaceDispatcherSurfaceTypesKey];
  if ([surfaceTypesToIgnore containsObject:@(self.surfaceType)]) {
    _ignoringUpdates = YES;
    _needsFullReload = YES;
  }
}

// TODO: Remove in favor of ModelController transactions
- (void)updatesResumed:(NSNotification *)notification
{
  _ignoringUpdates = NO;
}

- (void)loadView
{
  _navigationBar = [[DELayerNavigationBar alloc] initWithFrame:NSZeroRect];
  _navigationBar.delegate = self;

  _outlineView = [[DEOutlineView alloc] initWithFrame:CGRectZero];
  _outlineView.selectsRowsOnMouseDown = YES;
  _outlineView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _outlineView.focusRingType = NSFocusRingTypeNone;
  _outlineView.delegate = self;
  _outlineView.dataSource = self;
  _outlineView.menuDataSource = self;
  _outlineView.target = self;
  _outlineView.headerView = nil;
  _outlineView.allowsMultipleSelection = YES;
  _outlineView.autoresizesOutlineColumn = false;
  _outlineView.indentationPerLevel = 14.0;
  _outlineView.stronglyReferencesItems = NO;
  _outlineView.rowHeight = 28.0;
  _outlineView.allowsEmptySelection = true;
  _outlineView.selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;
  _outlineView.doubleAction = @selector(_doubleClickedRow:);
  _outlineView.backgroundColor = [NSColor clearColor];
  _outlineView.nextResponder = self;
  auto __weak weakSelf = self;
  _outlineView.draggingExitedBlock = ^{
    [weakSelf _cancelExternalFileDragExpansion];
  };
  [_outlineView registerForDraggedTypes:draggedTypes()];

  NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:kDefaultColumnIdentifier];
  c.resizingMask = NSTableColumnAutoresizingMask;
  c.editable = NO;
  [_outlineView addTableColumn:c];
  [_outlineView setOutlineTableColumn:c];

  _wantsNavigationBar = NO;

  _scrollView = [[NSScrollView alloc] initWithFrame:CGRectZero];
  _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _scrollView.documentView = _outlineView;
  _scrollView.hasVerticalScroller = YES;
  _scrollView.hasHorizontalScroller = YES;
  _scrollView.drawsBackground = NO;
  _scrollView.borderType = NSNoBorder;
  _scrollView.contentInsets = NSEdgeInsetsMake(0, 4.0, 4.0, 4.0);
  _scrollView.automaticallyAdjustsContentInsets = NO;

  _containerView = [[DELayerListDragDestinationView alloc] initWithEditor:self.editorInterface frame:CGRectZero];
  _containerView.backgroundColor = [NSColor clearColor];
  [_containerView addSubview:_scrollView];

  self.view = [[DEView alloc] initWithFrame:CGRectZero];
  self.view.backgroundColor = [NSColor clearColor];
  [self.view addSubview:_containerView];

  self.title = NSLocalizedString(@"Prototype", nil);
}

- (void)viewDidLoad
{
  [super viewDidLoad];

  [self.shortcutRouter addHandlerForHotkeys:self];

  [self.editorInterface.connectionManager registerConnectionTarget:self];
}

- (void)viewDidLayout
{
  [super viewDidLayout];
  _finishingLayout = YES;

  const CGRect bounds = self.view.bounds;

  // HACK: When setting a frame of a table/outline or its container. AppKit scrolls to the top
  // In order to prevent this weird behavior we set this global to prevent the scrolling to happen.
  [CATransaction begin];
  [CATransaction setValue:@YES forKey:kIgnoreScrollViewContentOffsetAdjustmentsDuringLayoutSubviews];

  _containerView.frame = CGRectMake(0.0, 0.0, bounds.size.width, bounds.size.height);
  _scrollView.frame = CGRectMake(0.0, 0.0, bounds.size.width, bounds.size.height);

  if (_scrollView.superview == nil) {
    // There's a bug with NSOutlineView where for some reason if the frame isn't queried before setting, it doesn't update correctly (the drag + drop indicator gets clipped).
    // I have no idea why this works.
    [_outlineView frame];
    [_outlineView setBoundsOrigin:CGPointMake(0, 10)];
    _outlineView.frame = CGRectMake(0.0, 0.0, bounds.size.width, bounds.size.height);
  }
  [CATransaction commit];

  // disable dragging while searching
  if ([self.layerSearchManager isSearching] && [_outlineView.registeredDraggedTypes containsObject:DEDragTypeLayers]) {
    [_outlineView unregisterDraggedTypes];
  } else if (![self.layerSearchManager isSearching] &&
             ![_outlineView.registeredDraggedTypes containsObject:DEDragTypeLayers]) {
    [_outlineView registerForDraggedTypes:draggedTypes()];
  }
  // disable dragging while in external components
  if (self.currentContainer && ![self.editorInterface canEditCurrentContainer]) {
    [_outlineView unregisterDraggedTypes];
  } else {
    [_outlineView registerForDraggedTypes:draggedTypes()];
  }

  // Build the hover tracking area if not created or bounds changed.
  if (!_hoverTrackingArea || !CGRectEqualToRect(_hoverTrackingArea.rect, bounds)) {
    if (_hoverTrackingArea) {
      [self.view removeTrackingArea:_hoverTrackingArea];
    }
    _hoverTrackingArea = [[NSTrackingArea alloc]
      initWithRect:bounds
           options:(NSTrackingActiveInActiveApp | NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited)
             owner:self
          userInfo:nil];
    [self.view addTrackingArea:_hoverTrackingArea];
  }

  _finishingLayout = NO;
}

- (void)documentIsReadyForInteraction
{
  [super documentIsReadyForInteraction];

  // Observe patch back stack and sync current items.
  [self.patchBackStack addObserver:self];
  [self _updatePatchBackStackItems:self.patchBackStack.identifiers];

  _manipulationController.rendererInspector = _editorInterface.rendererInspector;

  [self _updateExpandedLayerGroups:self.currentContainer.editorData.expandedLayerGroups];
}

- (void)documentWillClose
{
  [super documentWillClose];
  [self _cancelExternalFileDragExpansion];
  [self.patchBackStack removeObserver:self];
  [self.layerSearchManager removeObserver:self];
}

- (void)systemLookupDidChange:(DESystemLookup *)systemLookup from:(DESystemLookup *)oldValue
{
  NSSet<NSString *> *deltaIconKeys = [systemLookup keysOfDifferentSystemIconsThan:oldValue];
  if (deltaIconKeys.count) {
    // Need to update all the layer list icons
    NSArray<DEFlattenedLayerHierarchyLayer *> *layersThatNeedReload =
      [_flattenedHierarchy layersWithPrototypes:deltaIconKeys];
    for (DEFlattenedLayerHierarchyLayer *layer in layersThatNeedReload) {
      [_outlineView reloadItem:layer];
    }
  }
}

#pragma mark - DESplitViewContainedController

+ (NSString *)splitViewItemIdentifier
{
  return @"layer-list";
}

#pragma mark - DECollapsibleViewControllerProtocol

- (void)configureForCollapsibility:(DECollapsibleViewController *)collapsibleViewController
{
  // For the collapsible view controller we remove ourselves from the scrollView because we will be in a different scrollView
  if (_scrollView.documentView) { // Only run this once, so we aren't added as an observer multiple times
    [_scrollView removeFromSuperview];
    _scrollView.documentView = nil;
    [_containerView addSubview:_outlineView];

    auto __weak weakSelf = self;
    _outlineView.layoutChangedBlock = ^{
      [weakSelf updatePreferredContentSize];
    };

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(outlineViewFrameChanged:)
                                                 name:NSViewFrameDidChangeNotification
                                               object:_outlineView];
  }
}

- (void)outlineViewFrameChanged:(NSNotification *)notification
{
  if (notification.object == _outlineView && !_finishingLayout) {
    [self.view setNeedsLayout:YES];
  }
}

- (void)updatePreferredContentSize
{
  CGSize preferredContentSize = _outlineView.intrinsicContentSize;
  preferredContentSize.height += 4.0; // Account for the drag + drop indicator line.
  if (_outlineView.numberOfRows == 0) {
    preferredContentSize.height = 0.0;
  } else {
    preferredContentSize.height -= 10.0;
  }
  [_navigationBar updateWidth:self.view.bounds.size.width + 8.0];

  self.preferredContentSize = preferredContentSize;
}

- (void)applyContentInsets:(NSEdgeInsets)contentInsets
  forCollapsibleViewController:(DECollapsibleViewController *)collapsibleViewController
{
}

- (nullable DEView<DECollapsibleViewControllerHeaderViewProtocol> *)collapsibleHeaderView
{
  return (_wantsNavigationBar ? _navigationBar : nil);
}

- (BOOL)isCollapsingEnabled
{
  return NO;
}

- (void)collapseContents:(DECollapsibleViewController *)collapsibleViewController
{
  [_outlineView collapseItem:nil collapseChildren:YES];
}

- (NSString *)collapsibleIdentifier
{
  return @"layer-list";
}

- (BOOL)collapsedBySearchLayers
{
  return [self.layerSearchManager isSearching] || _isCollapsedBeforeSearching;
}

- (void)closeAllLayers
{
  // Close all top sublayers, and set it to close its children recursively.
  for (DEFlattenedLayerHierarchyLayer *item in _flattenedHierarchy.layer.sublayers) {
    if (item.canContainChildLayers) {
      [_outlineView collapseItem:item collapseChildren:YES];
    }
  }
}

- (void)_reloadDataByPreservingSelection
{
  [_outlineView reloadData];
  NSMutableIndexSet *selectedIndexSet = [NSMutableIndexSet indexSet];
  for (NSNumber *patchID in self.focus.selectedPatches) {
    auto *layer = [_flattenedHierarchy layerWithIdentifier:patchID];
    NSInteger idx = [_outlineView rowForItem:layer];
    if (idx >= 0) {
      [selectedIndexSet addIndex:idx];
    }
  }
  [_outlineView selectRowIndexes:selectedIndexSet byExtendingSelection:NO];
}

#pragma mark - Events

- (void)_reloadWithPatch:(DEPatchContainer *)currentContainer
{
  id<DEMainLookup> mainLookup = self.modelController.mainLookup;
  DELayerHierarchy *layerHierarchy = currentContainer.layerHierarchy;
  _containerBeingDisplayed = currentContainer;
  _flattenedHierarchy = mainLookup && layerHierarchy
    ? [[DEFlattenedLayerHierarchyModel alloc]
        initWithLayerHierarchyModel:layerHierarchy
                         patchGraph:currentContainer.patchGraph
                       lockedLayers:currentContainer.editorData.lockedLayers ?: [NSSet set]
                         mainLookup:mainLookup]
    : [DEFlattenedLayerHierarchyModel empty];

  [self _reloadDataByPreservingSelection];

  [self _updateHeaderIfNeeded];

  [self _updateExpandedLayerGroups:currentContainer.editorData.expandedLayerGroups];
  [self.editorInterface setHoveredLayer:DEIdentifierInvalid];

  _needsFullReload = NO;
}

- (void)_reloadIncrementallyWithPatch:(DEPatchContainer *)currentContainer diff:(DEContainerDiff *)diff
{
  id<DEMainLookup> mainLookup = self.modelController.mainLookup;
  if (!mainLookup) {
    [self _reloadWithPatch:currentContainer];
    return;
  }
  _containerBeingDisplayed = currentContainer;
  // Reload items if they were locked/unlocked
  // The diffing out the locked layers should be part of the diffing code
  DEPatchGraphDiff *patchDiff = diff.patchGraphDiff;
  NSSet<NSNumber *> *previousLockedLayers = patchDiff.oldPatch.editorData.lockedLayers ?: [NSSet set];
  NSSet<NSNumber *> *mostRecentLockedLayers = currentContainer.editorData.lockedLayers ?: [NSSet set];
  NSMutableSet<NSNumber *> *newlyLockedLayers = [mostRecentLockedLayers mutableCopy];
  [newlyLockedLayers minusSet:previousLockedLayers];
  NSMutableSet<NSNumber *> *newlyUnlockedLayers = [previousLockedLayers mutableCopy];
  [newlyUnlockedLayers minusSet:mostRecentLockedLayers];

  if (_flattenedHierarchy == nil) {
    DEReportMustFix(
      @"flattenedHierarchy should not be nil, this is likely because _reloadWithPatch was not called, probably some wrong order of initialization");
    // If this is nil, then all of the next operations fail, to "recover" for this problem at least we initialize and empty object.
    _flattenedHierarchy = [DEFlattenedLayerHierarchyModel empty];
  }

  for (NSNumber *lockedLayer in newlyLockedLayers) {
    DEFlattenedLayerHierarchyLayer *layer;

    if ([self.layerSearchManager isSearching]) {
      // update the search hierarchy appearance.
      layer = [[self.layerSearchManager searchFlattenedHierarchy] layerWithIdentifier:lockedLayer];
      layer.locked = YES;
      [_outlineView reloadItem:layer];
    }

    layer = [_flattenedHierarchy layerWithIdentifier:lockedLayer];
    layer.locked = YES;
    [_outlineView reloadItem:layer];
  }
  for (NSNumber *unlockedLayer in newlyUnlockedLayers) {
    DEFlattenedLayerHierarchyLayer *layer;

    if ([self.layerSearchManager isSearching]) {
      // update the search hierarchy appearance.
      layer = [[self.layerSearchManager searchFlattenedHierarchy] layerWithIdentifier:unlockedLayer];
      layer.locked = NO;
      [_outlineView reloadItem:layer];
    }

    layer = [_flattenedHierarchy layerWithIdentifier:unlockedLayer];
    layer.locked = NO;
    [_outlineView reloadItem:layer];
  }

  // Reload items that were changed, for instance, renamed
  for (DEInstanceDiff *change in patchDiff.changedPatches) {
    // Find the instance from the container instead of using the model directly from the
    // diff because we need the DEPatchInstance.
    DEPatchInstance *updated = [currentContainer.patchGraph findPatchWithIdentifier:change.updatedInstance.identifier];
    DEFlattenedLayerHierarchyLayer *layer;

    if ([self.layerSearchManager isSearching]) {
      // update the search hierarchy appearance.
      layer = [[self.layerSearchManager searchFlattenedHierarchy] layerWithIdentifier:@(updated.identifier)];
      layer.patch = updated;
      [_outlineView reloadItem:layer];
    }

    layer = [_flattenedHierarchy layerWithIdentifier:@(updated.identifier)];
    if (layer) {
      layer.patch = updated;
      [_outlineView reloadItem:layer];
    }
  }

  NSArray<DELayerHierarchyEdit *> *editScript = diff.layerHierarchyEditScript;

  __block BOOL editScriptWhileSearching = NO;

  __block NSMutableArray<DEFlattenedLayerHierarchyLayer *> *toReload = [NSMutableArray array];

  [self->_outlineView ignoringCallbacksForSelectionChange:^{
    // Insert, Delete and Move items in the OutlineView

    // Begin disabling animation
    [NSAnimationContext beginGrouping];
    [NSAnimationContext currentContext].duration = 0;

    [self->_outlineView beginUpdates];

    if ([self.layerSearchManager isSearching]) {
      editScriptWhileSearching = YES;
    }

    // apply edits to main hierarchy
    [self->_flattenedHierarchy
           applyEditScript:editScript
      withCurrentContainer:currentContainer
                mainLookup:mainLookup
                      each:^(DELayerHierarchyEdit *_Nonnull edit) {
                        [edit
                          matchInsert:^(DELayer *_Nonnull node,
                                        DEIdentifier intoParent,
                                        NSUInteger atIndex,
                                        BOOL intoMaskedLayers) {
                            DEFlattenedLayerHierarchyLayer *parent =
                              [self _itemWithIdentifierFromMainHierarchy:intoParent];
                            [self->_outlineView insertItemsAtIndexes:[NSIndexSet indexSetWithIndex:atIndex]
                                                            inParent:parent
                                                       withAnimation:NSTableViewAnimationSlideLeft];
                            if (self.layerSearchManager.isSearching) {
                              [[DEFalcoAnalytics sharedAnalytics]
                                logActionTakenFromLayerSearch:kDELayerSearchInsertedLayer];
                            }
                          }
                          update:^(DEIdentifier node, DEIdentifier inParent, NSUInteger atIndex, BOOL inMaskedLayers) {
                            DEFlattenedLayerHierarchyLayer *updating = [self _itemWithIdentifierFromMainHierarchy:node];
                            [self->_outlineView reloadItem:updating];
                            if (self.layerSearchManager.isSearching) {
                              [[DEFalcoAnalytics sharedAnalytics]
                                logActionTakenFromLayerSearch:kDELayerSearchUpdatedLayer];
                            }
                          }
                          delete:^(
                            DEIdentifier node, DEIdentifier fromParent, NSUInteger fromIndex, BOOL fromMaskedLayers) {
                            DEFlattenedLayerHierarchyLayer *parent =
                              [self _itemWithIdentifierFromMainHierarchy:fromParent];
                            [self->_outlineView removeItemsAtIndexes:[NSIndexSet indexSetWithIndex:fromIndex]
                                                            inParent:parent
                                                       withAnimation:NSTableViewAnimationSlideLeft];
                            if (self.layerSearchManager.isSearching) {
                              [[DEFalcoAnalytics sharedAnalytics]
                                logActionTakenFromLayerSearch:kDELayerSearchDeletedLayer];
                            }
                          }
                          move:^(DEIdentifier node,
                                 DEIdentifier fromParent,
                                 NSUInteger fromIndex,
                                 BOOL fromMaskedLayers,
                                 DEIdentifier toParent,
                                 NSUInteger toIndex,
                                 BOOL toMaskedLayers) {
                            DEFlattenedLayerHierarchyLayer *from =
                              [self _itemWithIdentifierFromMainHierarchy:fromParent];
                            DEFlattenedLayerHierarchyLayer *to = [self _itemWithIdentifierFromMainHierarchy:toParent];

                            [self->_outlineView moveItemAtIndex:fromIndex inParent:from toIndex:toIndex inParent:to];

                            DEFlattenedLayerHierarchyLayer *moving =
                              [self->_flattenedHierarchy layerWithIdentifier:@(node)];
                            [toReload addObject:moving];
                          }];
                      }];

    [self->_outlineView endUpdates];

    // End disabling animation
    [NSAnimationContext endGrouping];
  }];

  for (DEFlattenedLayerHierarchyLayer *r in toReload) {
    [_outlineView reloadItem:r];
  }

  if (self.layerSearchManager && editScriptWhileSearching) {
    [self.layerSearchManager searchWithNewContainerWithoutFocus];
    [self.layerSearchManager updateResultHintIndexForPatch:@[ @(self.focus.selectedPatch) ]];
  } else {
    [self _updateSelectionForFocus:self.focus];
  }

  [self _updateExpandedLayerGroups:currentContainer.editorData.expandedLayerGroups];
  [self _updateSelectionForFocus:self.focus];

  [self _updateNavigationBarForLayerNameChangeIfNeeded:diff];

  [self.editorInterface setHoveredLayer:DEIdentifierInvalid];
}

- (nullable DEFlattenedLayerHierarchyLayer *)_itemWithIdentifierFromMainHierarchy:(DEIdentifier)identifier
{
  DEFlattenedLayerHierarchyLayer *item = [_flattenedHierarchy layerWithIdentifier:@(identifier)];
  if (item == _flattenedHierarchy.layer) {
    item = nil;
  }
  return item;
}

- (void)_updateSelectionForFocus:(DEEditorFocus *)focus
{
  // If the focus is nil,
  // the selected patch is the current container,
  // or it's explicitly specifying no layers to select, then we select nothing.

  void (^clearSelection)() = ^{
    self->_selectedLayerPatches = nil;
    [CATransaction begin];
    [CATransaction setValue:@YES forKey:kIgnoreDelegateCallbacksForSelectionChange];
    [self->_outlineView selectRowIndexes:[NSIndexSet indexSet] byExtendingSelection:NO];
    [self->_outlineView redrawSelectedRowIndexes];
    [CATransaction commit];
  };

  if ((focus == nil) || (focus.selectedPatch == self.currentContainer.identifier) ||
      ((focus.responder == DEEditorResponderLayers) && (focus.selectedPatches.count == 0))) {
    clearSelection();
    return;
  }

  NSSet<NSNumber *> *focusedPatches = [NSSet setWithArray:focus.selectedPatches];
  NSSet<NSNumber *> *mainComponents = self.editor.modelController.composition.documentComponentIDs;
  const BOOL focusContainsMainComponents = [mainComponents intersectsSet:focusedPatches];
  if (focusContainsMainComponents) {
    clearSelection();
    return;
  }

  // Othwerwise, we scan through the current container and reduce the layer selection down to patches that exist.
  NSArray<DEPatchInstance *> *selectedLayerPatches =
    [self.currentContainer findPatchesWithIdentifiers:focus.selectedPatches];
  selectedLayerPatches = [selectedLayerPatches filter:^BOOL(DEPatchInstance *patch) {
    return (patch.type == DEPatchTypeLayer);
  }];

  // If we cannot find any of the current selection in the currentContainer, then we should see if any
  // of the previously selected patches are in what will be the currentContainer and use those.
  if ((selectedLayerPatches.count == 0) && (_selectedLayerPatches.count > 0)) {
    NSArray<NSNumber *> *previouslySelectedLayerPatchIDs = [_selectedLayerPatches map:^(DEPatchInstance *patch) {
      return @(patch.identifier);
    }];
    selectedLayerPatches = [self.currentContainer findPatchesWithIdentifiers:previouslySelectedLayerPatchIDs];
  }

  _selectedLayerPatches = selectedLayerPatches;

  // Expand ourselves if needed.
  [self.collapsibleViewController setCollapsed:NO];

  // Then select any selected items.
  NSMutableIndexSet *indexSet = [NSMutableIndexSet indexSet];
  for (DEPatchInstance *layerPatch in selectedLayerPatches) {
    DEFlattenedLayerHierarchyLayer *item;
    if ([self.layerSearchManager isSearching]) {
      item = [[self.layerSearchManager searchFlattenedHierarchy] layerWithIdentifier:@(layerPatch.identifier)];
    } else {
      item = [_flattenedHierarchy layerWithIdentifier:@(layerPatch.identifier)];
    }

    [_outlineView expandItem:item.parent
      expandingParentsRecursively:YES
                      parentBlock:^id _Nullable(id item_) {
                        return [(DEFlattenedLayerHierarchyLayer *)item_ parent];
                      }];

    const NSInteger index = [_outlineView rowForItem:item];
    if (index != -1) {
      [indexSet addIndex:index];
    }
  }

  BOOL shouldScrollToSelectedRowIndices = ![self->_outlineView.selectedRowIndexes isEqualToIndexSet:indexSet];

  [_outlineView ignoringCallbacksForSelectionChange:^{
    [self->_outlineView redrawSelectedRowIndexes];

    [self->_outlineView selectRowIndexes:indexSet byExtendingSelection:NO];
  }];

  // If there's a selected row, scroll it into view.
  // scrollRowToVisible: is unreliable after a reloadData, so do this in the next run loop
  auto __weak weakSelf = self;
  [DRunLoopObserver performOnNextRunloop:^{
    if (auto strongSelf = weakSelf) {
      if (shouldScrollToSelectedRowIndices && (strongSelf->_outlineView.selectedRowIndexes.count > 0)) {
        [strongSelf->_outlineView scrollRowToVisible:indexSet.firstIndex];
      }
    }
  }];
}

- (void)_updateExpandedLayerGroups:(NSSet<NSNumber *> *)expandedLayerGroups
{
  _expandedItems = expandedLayerGroups.count > 0 ? [expandedLayerGroups mutableCopy] : [NSMutableSet set];

  for (NSNumber *layerIdentifier in expandedLayerGroups) {
    DEFlattenedLayerHierarchyLayer *item = [_flattenedHierarchy layerWithIdentifier:layerIdentifier];

    if (![_outlineView isItemExpanded:item]) {
      [_outlineView expandItem:item
        expandingParentsRecursively:YES
                        parentBlock:^id _Nullable(id item_) {
                          return [(DEFlattenedLayerHierarchyLayer *)item_ parent];
                        }];
    }
  }
}

#pragma mark - Patch Info

- (void)showPatchInfoForLayer
{
  DEFlattenedLayerHierarchyLayer *layer = [_flattenedHierarchy layerWithIdentifier:@(self.focus.selectedPatch)];
  DEPatchInstance *layerPatch = layer.patch;
  if (layerPatch == nil) {
    return;
  }

  const CGRect rowRect = [_outlineView rectOfRow:[_outlineView rowForItem:layer]];
  const CGRect presentationRect = [_outlineView convertRect:rowRect toView:self.view.window.contentView];

  [self _showPatchInfoForLayerInstance:layerPatch
                              fromView:self.view.window.contentView
                  showHiddenProperties:NSApp.currentEvent.shiftIsDown
                        relativeToRect:presentationRect];
}

- (void)_showPatchInfoForLayerInstance:(DEPatchInstance *)layer
                              fromView:(NSView *)fromView
                  showHiddenProperties:(BOOL)showHiddenProperties
                        relativeToRect:(CGRect)presentationRect
{
  [self.editorInterface showPatchInfoPopoverForPatchInstance:layer
                                                    fromView:fromView
                                        showHiddenProperties:showHiddenProperties
                                                        rect:presentationRect
                                               preferredEdge:NSRectEdgeMaxX];
}

- (void)_showPatchInfoForComponent:(DEComponent *)component
                          fromView:(NSView *)fromView
              showHiddenProperties:(BOOL)showHiddenProperties
                    relativeToRect:(CGRect)presentationRect
{
  [self.editorInterface showPatchInfoPopoverForComponent:component
                                                fromView:fromView
                                    showHiddenProperties:showHiddenProperties
                                                    rect:presentationRect
                                           preferredEdge:NSRectEdgeMaxX];
}

#pragma mark - DELayerContextMenuDelegate

// Note: The rest of the delegate methods are implemented in by the superclass DELayerEditorSurfaceController
// But this method needed to be different for the derived classes.
// Show info uses a different view/anchor rect for each derived class.
- (void)contextMenuShowInfoForLayer:(DEPatchInstance *)layer
                           fromView:(NSView *)fromView
               showHiddenProperties:(BOOL)showHiddenProperties
{
  const CGRect presentationRect = [fromView.superview convertRect:fromView.frame toView:self.view.window.contentView];
  [self _showPatchInfoForLayerInstance:layer
                              fromView:self.view.window.contentView
                  showHiddenProperties:showHiddenProperties
                        relativeToRect:presentationRect];
}

- (BOOL)componentUpdatesAvailable:(nullable DEPatchInstance *)layerModel
{
  return [_upgradeController prototypeUpdatesAvailable:layerModel.prototype];
}

- (void)enterComponentUpdateFlow
{
  return [self.editorInterface showUpgradeSheet:DEUpgradeEntrypointLayerList];
}

- (NSArray<DEPatchInstance *> *)selectedPatchesForContextMenu
{
  return _selectedLayerPatches;
}

#pragma mark - DEComponentContextMenuDelegate
- (void)contextMenuShowInfoForComponent:(DEComponent *)component
                               fromView:(NSView *)fromView
                   showHiddenProperties:(BOOL)showHiddenProperties
{
  const CGRect presentationRect = [fromView.superview convertRect:fromView.frame toView:self.view.window.contentView];
  [self _showPatchInfoForComponent:component
                          fromView:self.view.window.contentView
              showHiddenProperties:showHiddenProperties
                    relativeToRect:presentationRect];
}

#pragma mark - DEEditorConnectionTarget

- (DEConnectionDragTargetResult)connectionManager:(DEEditorConnectionManager *)manager
                draggingTargetForLocationInWindow:(CGPoint)locationInWindow
                                 lastTargetResult:(nullable DEConnectionDraggingTarget *)lastTargetResult
{
  const CGPoint pointInside = [_outlineView convertPoint:locationInWindow fromView:nil];
  if (!CGRectContainsPoint(_outlineView.bounds, pointInside)) {
    return {nil};
  }

  NSInteger row = [_outlineView rowAtPoint:pointInside];
  if (row == -1) {
    return {nil};
  }

  DEFlattenedLayerHierarchyLayer *layer = [_outlineView itemAtRow:row];
  if (!layer) {
    return {nil};
  }
  return
  {
    [DEConnectionDraggingTarget targetWithResponder:DEEditorResponderLayers
                                              ports:@[]
                                              patch:layer.identifier.deIdentifierValue
                                          component:0]
  };
}

#pragma mark - DEOutlineViewDataSource

- (NSInteger)outlineView:(DEOutlineView *)outlineView numberOfChildrenOfItem:(DEFlattenedLayerHierarchyLayer *)item
{
  // TODO: Support masking
  if (item == nil) {
    // Root
    item = _flattenedHierarchy.layer;
    if (_isSearching) {
      item = [self.layerSearchManager searchFlattenedHierarchy].layer;
    }
  }

  const NSUInteger numberOfLayersAndMasks = item.sublayers.count;

  return numberOfLayersAndMasks;
}

- (BOOL)outlineView:(DEOutlineView *)outlineView isItemExpandable:(DEFlattenedLayerHierarchyLayer *)item
{
  if (item == nil) {
    // Root
    item = _flattenedHierarchy.layer;
    if (_isSearching) {
      item = [self.layerSearchManager searchFlattenedHierarchy].layer;
    }
  }

  return item.canContainChildLayers || item.shouldContainVirtualSublayer;
}

- (DEFlattenedLayerHierarchyLayer *)outlineView:(DEOutlineView *)outlineView
                                          child:(NSInteger)index
                                         ofItem:(DEFlattenedLayerHierarchyLayer *)item
{
  // TODO: Make this faster by using a flattened tree with layers + masks.
  if (item == nil) {
    item = _flattenedHierarchy.layer;
    if (_isSearching) {
      item = [self.layerSearchManager searchFlattenedHierarchy].layer;
    }
  }

  return item.sublayers.count > index ? item.sublayers[index] : _flattenedHierarchy.layer.sublayers[index];
}

- (NSView *)outlineView:(DEOutlineView *)outlineView
     viewForTableColumn:(NSTableColumn *)tableColumn
                   item:(DEFlattenedLayerHierarchyLayer *)item
{
  DELayerListLayerView *cell = [outlineView makeViewWithIdentifier:kDefaultCellIdentifier owner:self];
  if (!cell) {
    cell = [[DELayerListLayerView alloc] initWithFrame:NSZeroRect];
    cell.identifier = kDefaultCellIdentifier;
  }
  const DEIdentifier itemIdentifier = item.identifier.deIdentifierValue;

  cell.delegate = self;
  cell.flattenedLayer = item;
  cell.layerEnabled = [_manipulationController isLayerEnabled:itemIdentifier];

  if (DEPreferences.showPatchLoopCounts) {
    cell.layerLoopCount = [self.modelController layerLoopCount:itemIdentifier];
  }

  const DEIdentifier enabledPortIdentifier =
    [cell.flattenedLayer.patch findInputPortWithTag:DELayerPortTag::Enable].identifier;

  // If we aren't
  if (_observedPortToLayerIdentifierMap.find(enabledPortIdentifier) == _observedPortToLayerIdentifierMap.end()) {
    [self.portValuesManager addObserver:self forPort:enabledPortIdentifier];
    _observedPortToLayerIdentifierMap[enabledPortIdentifier] = itemIdentifier;
  }

  // Make sure to create with hover state if hovered.
  if (_hoveredLayerIDAndRowIndex.has_value() && _hoveredLayerIDAndRowIndex->first == itemIdentifier) {
    [cell updateIconVisibilityForMouseInside:YES];
  }

  return cell;
}

- (NSTableRowView *)outlineView:(DEOutlineView *)outlineView rowViewForItem:(DEFlattenedLayerHierarchyLayer *)item
{
  // We use a custom row view to handle selection / highlight feedback.
  DELayerListLayerRowView *rowView = [outlineView makeViewWithIdentifier:kDefaultRowIdentifier owner:self];
  if (!rowView) {
    rowView = [[DELayerListLayerRowView alloc] initWithFrame:NSZeroRect];
    rowView.identifier = kDefaultRowIdentifier;
    rowView.delegate = self;
  }
  [_rowViews addObject:rowView];
  return rowView;
}

- (DEEditorSurfaceType)surfaceType
{
  return DEEditorSurfaceTypeLayerList;
}

#pragma mark - DEOutlineViewMenuDataSource

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  NSInteger row = [_outlineView rowAtPoint:[_outlineView convertPoint:event.locationInWindow fromView:nil]];
  if (row < 0) {
    return nil;
  }

  /**
   Find all the layers selected and ensure we're focused on them.
   Focusing ensures that you can right click and group after selecting multiple layers (otherwise it would only select one).
   */
  DELayerListLayerView *const layerView = [self _layerListLayerViewAtRowIndex:row];
  DEPatchInstance *const layerPatch = layerView.flattenedLayer.patch;
  const DEIdentifier layerIdentifier = layerPatch.identifier;

  // Using the same behavior as Sketch.
  // If the current selection has the right clicked patch then the commands apply to the whole selection.
  // Otherwise only the right clicked object gets selected.
  __block NSMutableSet<NSNumber *> *selectedLayerIdentifiers =
    [NSMutableSet setWithArray:self.focus.selectedPatches ?: @[]];
  [_outlineView.selectedRowIndexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
    DEFlattenedLayerHierarchyLayer *layer = [self->_outlineView itemAtRow:index];
    if (layer != nil) {
      [selectedLayerIdentifiers addObject:layer.identifier];
    }
  }];
  if (![selectedLayerIdentifiers containsObject:@(layerIdentifier)]) {
    selectedLayerIdentifiers = [NSMutableSet setWithObject:@(layerIdentifier)];
  }

  NSArray<NSNumber *> *allSelectedLayerIdentifiers = [selectedLayerIdentifiers allObjects];
  [self.editor setFocus:[DEEditorFocus layerPatches:allSelectedLayerIdentifiers]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:allSelectedLayerIdentifiers]];

  BOOL canEditCurrentContainer = [self.editorInterface canEditCurrentContainer];
  DEDeviceInfo *device = self.editorInterface.device;
  if (!device) {
    return nil;
  }
  NSMenu *contextualMenu = [DELayerContextMenu menuForLayerInstance:layerPatch
                                            canEditCurrentContainer:canEditCurrentContainer
                                                           fromView:layerView
                                                           renderer:nil
                                                         deviceInfo:device
                                                           delegate:self];

  return contextualMenu;
}

#pragma mark - DEOutlineViewDelegate

- (void)outlineViewSelectionDidChange:(NSNotification *)notification
{
  // Anytime the selection changes, we need to update the rows so that they can update their appearance to look grouped.
  [_outlineView.selectedRowIndexes enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
    [[self->_outlineView rowViewAtRow:idx makeIfNecessary:NO] setNeedsDisplay:YES];
  }];

  // Anytime the layer list's selection changes, we update the focus accordingly.
  // However, if the selection was changed as a result of a previous focus update, we ignore it to prevent recursion.
  if ([[CATransaction valueForKey:kIgnoreDelegateCallbacksForSelectionChange] boolValue]) {
    return;
  }

  // If no items were selected, we just clear the selection and previously selected items explicitly.
  if (_outlineView.selectedRowIndexes.count == 0) {
    [self _updateSelectionForFocus:nil];
  }

  NSMutableArray<NSNumber *> *selectedLayerIDs = [NSMutableArray array];
  [_outlineView.selectedRowIndexes enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
    NSNumber *layerIdentifier = [(DEFlattenedLayerHierarchyLayer *)[self->_outlineView itemAtRow:idx] identifier];
    if (layerIdentifier != nil) {
      [selectedLayerIDs addObject:layerIdentifier];
    }
  }];

  NSArray<DEPatchInstance *> *selectedInstances =
    [self.currentContainer findPatchesWithIdentifiers:self.editor.focus.selectedPatches] ?: @[];
  NSMutableSet<NSNumber *> *selectedPatches =
    [NSMutableSet setWithArray:[[selectedInstances filter:^BOOL(DEPatchInstance *obj) {
                    return (obj.type != DEPatchTypeLayer);
                  }] map:^NSNumber *(DEPatchInstance *patch) {
                    return @(patch.identifier);
                  }]];

  // If command or shift is being held down, aggregate the selected graph patches with the layer patches.
  if ([[NSApplication sharedApplication] currentEvent].commandIsDown ||
      [[NSApplication sharedApplication] currentEvent].shiftIsDown) {
    [selectedPatches unionSet:[NSSet setWithArray:selectedLayerIDs]];
    [self.editor setFocus:[[DEEditorFocus layers] focusWithSelectedPatches:[selectedPatches allObjects]]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:[selectedPatches allObjects]]];
  } else {
    [self.editor setFocus:[DEEditorFocus layerPatches:selectedLayerIDs]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:selectedLayerIDs]];
  }
  if ([self.layerSearchManager isSearching]) {
    // this means that while searching, the user selected a non-result layer
    [self.layerSearchManager updateResultHintIndexForPatch:selectedLayerIDs];
    [self.layerSearchManager setLastSelectedLayer:selectedLayerIDs.firstObject withObserverID:self];
    self.layerSearchManager.closestPrevResultID =
      [self getClosestPrevResultLayerForLayer:[NSSet setWithArray:selectedLayerIDs]];
  }
}

- (NSNumber *)getClosestPrevResultLayerForLayer:(NSSet<NSNumber *> *)selectedLayerIDs
{
  return @([self.layerSearchManager.searchFlattenedHierarchy.layerHierarchy
             findPrevResultAfterSelectingLayers:selectedLayerIDs
                              usingTheseResults:[NSSet setWithArray:_searchResults]]
             .identifier);
}

- (void)outlineViewItemDidExpand:(NSNotification *)notification
{
  DEFlattenedLayerHierarchyLayer *item = notification.userInfo[@"NSObject"];

  // No need update anything if nothing changed.
  if ([_expandedItems containsObject:item.identifier]) {
    return;
  }

  [_expandedItems addObject:item.identifier];

  /**
   Since this method can be called during a -layoutSubviews pass, we need to ensure that we don't modify
   expanded / closed groups during this same -layoutSubviews pass. To avoid this, we dispatch to the next runloop.
   */
  dispatch_async(dispatch_get_main_queue(), ^{
    [self.editor updateExpandedLayerGroups:self->_expandedItems];
  });
}

- (void)outlineViewItemWillCollapse:(NSNotification *)notification
{
  DEFlattenedLayerHierarchyLayer *item = notification.userInfo[@"NSObject"];

  /**
   When a group is closed, we need to ensure that any selected layers inside the closed group are removed from the selected layers.
   If we don't do this, we end up with a bug where the app gets stuck trying to select layers in a group that was just closed.
   The app gets stuck with something like: close group (parent), focus changes, select layers in focus (by expanding parents),
   parent that is being closed is told to open immediately as it's being closed (to select child) **crash**
   */
  NSArray<NSNumber *> *selectedPatches = [self.editor.focus.selectedPatches filter:^BOOL(NSNumber *obj) {
    if ([obj isEqualToNumber:item.identifier]) {
      return YES;
    }

    DEFlattenedLayerHierarchyLayer *parent;
    if (_isSearching) {
      parent = [[[self.layerSearchManager searchFlattenedHierarchy] layerWithIdentifier:obj] parent];
    } else {
      parent = [[self->_flattenedHierarchy layerWithIdentifier:obj] parent];
    }
    while (parent != nil) {
      if ([parent.identifier isEqualToNumber:item.identifier]) {
        return NO;
      }
      parent = [parent parent];
    }

    return YES;
  }];

  [_outlineView ignoringCallbacksForSelectionChange:^{
    [self.editor setFocus:[DEEditorFocus layerPatches:selectedPatches]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:selectedPatches]];
  }];
}

- (void)outlineViewItemDidCollapse:(NSNotification *)notification
{
  DEFlattenedLayerHierarchyLayer *item = notification.userInfo[@"NSObject"];

  // No need update anything if nothing changed.
  if (![_expandedItems containsObject:item.identifier]) {
    return;
  }

  [_expandedItems removeObject:item.identifier];

  /**
   Since this method can be called during a -layoutSubviews pass, we need to ensure that we don't modify
   expanded / closed groups during this same -layoutSubviews pass. To avoid this, we dispatch to the next runloop.
   */
  dispatch_async(dispatch_get_main_queue(), ^{
    [self.editor updateExpandedLayerGroups:self->_expandedItems];
  });
}

- (void)outlineView:(DEOutlineView *)outlineView didSelectRowAtIndex:(NSInteger)index
{
  // Anytime something in the layer list is selected, we switch the editor focus to the layer list.
  if (self.editor.focus.responder != DEEditorResponderLayers) {
    self.editor.focus = [DEEditorFocus layerPatches:self.editor.focus.selectedPatches];
  }
}

#pragma mark - DELayerListLayerViewDelegate

- (void)layerListLayerView:(DELayerListLayerView *)layerView
            didChangeTitle:(NSString *)newTitle
                  forLayer:(DEIdentifier)layerIdentifier
            nextEditAction:(DELayerListNextEditAction)nextEditAction
{
  [_manipulationController renameLayer:layerIdentifier toTitle:newTitle];

  if (nextEditAction == DELayerListNextEditActionEditForward ||
      nextEditAction == DELayerListNextEditActionEditBackward) {
    // Find the layer to edit next, wrapping around if necessary.
    const auto rowIndex = [_outlineView rowForItem:layerView.flattenedLayer];
    const auto rowCount = [_outlineView numberOfRows];
    auto desiredRowIndex = rowIndex + (nextEditAction == DELayerListNextEditActionEditForward ? 1 : -1);
    if (desiredRowIndex < 0) {
      desiredRowIndex = rowCount - 1;
    } else if (desiredRowIndex >= rowCount) {
      desiredRowIndex = 0;
    }
    DELayerListLayerView *const desiredLayerView = [[_outlineView rowViewAtRow:desiredRowIndex
                                                               makeIfNecessary:NO] viewAtColumn:0];
    if (desiredLayerView) {
      // Update the layer that we will select.
      layerIdentifier = desiredLayerView.flattenedLayer.identifier.deIdentifierValue;

      // We have to begin editing on the next frame to let the end editing happen
      // for some reason.
      auto __weak weakSelf = self;
      dispatch_async(dispatch_get_main_queue(), ^{
        if (auto strongSelf = weakSelf) {
          [desiredLayerView beginEditingTitle:strongSelf->_outlineView];
        }
      });
    }
  }

  [self.editor setFocus:[DEEditorFocus layerPatch:layerIdentifier]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:@[ @(layerIdentifier) ]]];
}

- (void)layerListLayerView:(DELayerListLayerView *)layerView
              didSetLocked:(BOOL)locked
                  forLayer:(DEIdentifier)layerIdentifier
{
  [_manipulationController setLayer:layerIdentifier locked:locked];

  [self.editor setFocus:[DEEditorFocus layerPatch:layerIdentifier]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:@[ @(layerIdentifier) ]]];
}

- (void)layerListLayerView:(DELayerListLayerView *)layerView
             didSetEnabled:(BOOL)enabled
                  forLayer:(DEIdentifier)layerIdentifier
{
  [_manipulationController setLayer:layerIdentifier enabled:enabled];

  [self.editor setFocus:[DEEditorFocus layerPatch:layerIdentifier]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:@[ @(layerIdentifier) ]]];
}

- (void)layerListLayerViewDidClickTouchMenu:(DELayerListLayerView *)layerView
                                   forLayer:(DEIdentifier)layerIdentifier
                       touchMenuButtonFrame:(CGRect)touchMenuButtonFrame
{
  DEPatchInstance *layerPatch = layerView.flattenedLayer.patch;
  DEInteractionMenu *interactionMenu = [[DEInteractionMenu alloc] initWithEditorInterface:self.editorInterface
                                                                            patchInstance:layerPatch
                                                                               deviceInfo:self.device];
  [interactionMenu
    de_popUpMenuPositioningItem:[interactionMenu.itemArray firstObject]
                     atLocation:CGPointMake(CGRectGetMidX(touchMenuButtonFrame), CGRectGetMidY(touchMenuButtonFrame))
                         inView:layerView];
}

- (void)mouseEntered:(NSEvent *)event
{
  [self _handleLayerHoverWithMouseEvent:event];
}

- (void)mouseExited:(NSEvent *)event
{
  [self _handleLayerHoverWithMouseEvent:event];
}

- (void)mouseMoved:(NSEvent *)event
{
  [self _handleLayerHoverWithMouseEvent:event];
}

- (void)_handleLayerHoverWithMouseEvent:(NSEvent *)event
{
  const CGPoint outlineViewPoint = [_outlineView convertPoint:event.locationInWindow fromView:nil];
  NSInteger hoveredRowIndex = [_outlineView rowAtPoint:outlineViewPoint];
  // rowAtPoint: returns -1 when outside, so map this to NSNotFound to be more sane.
  if (hoveredRowIndex == -1) {
    hoveredRowIndex = NSNotFound;
  }

  // Determine if our hover has changed, returning if it has not.
  DEIdentifier hoveredLayerID = DEIdentifierInvalid;
  if (hoveredRowIndex != NSNotFound) {
    if (auto *const layerView = [self _layerListLayerViewAtRowIndex:hoveredRowIndex]) {
      hoveredLayerID = layerView.flattenedLayer.identifier.deIdentifierValue;
    }
  }
  std::optional<std::pair<DEIdentifier, NSInteger>> hoveredLayerIDAndRowIndex = std::nullopt;
  if (hoveredRowIndex != NSNotFound && hoveredLayerID != DEIdentifierInvalid) {
    hoveredLayerIDAndRowIndex = std::make_pair(hoveredLayerID, hoveredRowIndex);
  }
  DSetterReturnIfSameValue(_hoveredLayerIDAndRowIndex, hoveredLayerIDAndRowIndex);

  // Hover has changed, so if we did have a hover, immediately clear it.
  if (auto *const layerView = [self _layerListLayerViewForHoveredLayerIDAndRowIndex:_hoveredLayerIDAndRowIndex]) {
    [layerView updateIconVisibilityForMouseInside:NO];
  }

  _hoveredLayerIDAndRowIndex = hoveredLayerIDAndRowIndex;

  // If we are now hovered over something, make sure to immediately hover it.
  if (auto *const layerView = [self _layerListLayerViewForHoveredLayerIDAndRowIndex:_hoveredLayerIDAndRowIndex]) {
    [layerView updateIconVisibilityForMouseInside:YES];
  }

  // We use a timer to set the hovered layer for two reasons to throttle updates to this
  // because we tell the renderer to show this layer as hovered and changing that rapidly
  // can take a couple frames and cause these changes to stack and become slow.
  [_hoverTimer invalidate];
  auto __weak weakSelf = self;
  _hoverTimer = [NSTimer timerWithTimeInterval:0.080
                                       repeats:NO
                                         block:^(NSTimer *timer) {
                                           [weakSelf _sendHoveredLayerToEditor];
                                         }];
  [NSRunLoop.mainRunLoop addTimer:_hoverTimer forMode:NSRunLoopCommonModes];
}

- (void)_sendHoveredLayerToEditor
{
  [_hoverTimer invalidate];
  _hoverTimer = nil;

  // Set or clear hovered layer.
  if (_hoveredLayerIDAndRowIndex.has_value()) {
    [self.editorInterface setHoveredLayer:_hoveredLayerIDAndRowIndex->first];
  } else {
    [self.editorInterface setHoveredLayer:DEIdentifierInvalid];
  }
}

- (void)_updateNavigationBarForLayerNameChangeIfNeeded:(DEContainerDiff *)containerDiff
{
  _navigationBar.currentItem = [self _navigationItemForContainer:containerDiff.updatedContainer];
}

- (CGFloat)backingScaleFactor
{
  return self.view.de_backingScaleFactor;
}

- (BOOL)isCurrentContainerExternalComponent
{
  return !self.currentContainer.isLocalComponent && !self.currentContainer.isRoot;
}

#pragma mark - Interaction

- (void)_doubleClickedRow:(DEOutlineView *)sender
{
  const NSInteger doubleClickedRow = [sender clickedRow];
  if (doubleClickedRow < 0) {
    return;
  }

  DELayerListLayerView *layerView = [[sender rowViewAtRow:doubleClickedRow makeIfNecessary:NO] viewAtColumn:0];

  // If we can enter the double clicked patch, do so. Otherwise, begin editing the title.
  DEPatchInstance *layerPatch = DESafeCastToClass(layerView.flattenedLayer.patch, DEPatchInstance);

  NSPoint mouseLocation = [layerView convertPoint:self.view.window.mouseLocationOutsideOfEventStream fromView:nil];
  if ([self.editorInterface canEnterPatchGroupInstance:layerPatch] &&
      [layerView shouldEnterPatchGroupBasedOnMouseLocation:mouseLocation]) {
    [self.editorInterface inspectComponentInstanceAndCenterInCanvas:layerPatch];
  } else {
    [layerView beginEditingTitle:sender];
  }
}

- (void)_updateHeaderIfNeeded
{
  const BOOL wantsNavigationBar = ![self.modelController.composition isRoot:self.currentContainer.identifier];

  DSetterReturnIfSameValue(_wantsNavigationBar, wantsNavigationBar);
  _wantsNavigationBar = wantsNavigationBar;

  [self.collapsibleViewController invalidate];
}

#pragma mark - Drag and Drop

- (BOOL)outlineView:(DEOutlineView *)outlineView
         writeItems:(NSArray<DEFlattenedLayerHierarchyLayer *> *)items
       toPasteboard:(NSPasteboard *)pasteboard
{
  // We write the layer identifiers to the pasteboard to later be retrieved as part of the drop.
  [pasteboard setPropertyList:[items map:^id(DEFlattenedLayerHierarchyLayer *obj) {
                return obj.identifier;
              }]
                      forType:DEDragTypeLayers];
  return YES;
}

- (void)outlineView:(DEOutlineView *)outlineView
    draggingSession:(NSDraggingSession *)session
   willBeginAtPoint:(NSPoint)screenPoint
           forItems:(NSArray<DEFlattenedLayerHierarchyLayer *> *)draggedItems
{
  // Start drag and group as a list.
  session.draggingFormation = NSDraggingFormationList;

  // Explicitly set the focus to only the items being dragged (so things like duplication work as expected).
  NSArray<NSNumber *> *layerIdentifiersToFocus = [draggedItems map:^NSNumber *(DEFlattenedLayerHierarchyLayer *layer) {
    return layer.identifier;
  }];

  // We're changing the focus, but we don't need to re-select any rows, so we just ignore those callbacks.
  [_outlineView ignoringCallbacksForSelectionChange:^{
    [self.editor setFocus:[DEEditorFocus layerPatches:layerIdentifiersToFocus]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:layerIdentifiersToFocus]];
  }];
}

- (void)outlineView:(DEOutlineView *)outlineView
    draggingSession:(NSDraggingSession *)session
       endedAtPoint:(NSPoint)screenPoint
          operation:(NSDragOperation)operation
{
  // End drag

  // Reselect any previously selected rows (in case a drag + drop was cancelled).
  NSIndexSet *selectedIndices = outlineView.selectedRowIndexes;
  [outlineView selectRowIndexes:[NSIndexSet indexSet] byExtendingSelection:NO];
  [outlineView selectRowIndexes:selectedIndices byExtendingSelection:NO];
}

- (DELayerListDropLocation)_dropLocationForParentItem:(DEFlattenedLayerHierarchyLayer *)parentItem
                                           childIndex:(NSInteger)childIndex
                                          outlineView:(DEOutlineView *)outlineView
{
  DEIdentifier parentLayerIdentifier =
    (parentItem.identifier ?: _flattenedHierarchy.layer.identifier).deIdentifierValue;

  if (parentItem.canContainChildLayers) {
    if (childIndex == NSOutlineViewDropOnItemIndex) {
      childIndex = 0;
      parentLayerIdentifier = parentItem.identifier.deIdentifierValue;
    } else if (![outlineView isItemExpanded:parentItem] && parentItem.parent) {
      childIndex = [parentItem.parent.sublayers indexOfObject:parentItem] + 1;
      parentLayerIdentifier = parentItem.parent.identifier.deIdentifierValue;
    }
  }

  if (childIndex == NSOutlineViewDropOnItemIndex) {
    childIndex = 0;
  }

  return {
    .parentLayerIdentifier = parentLayerIdentifier,
    .childIndex = static_cast<NSUInteger>(childIndex),
  };
}

- (void)_expandLayerWithIdentifier:(DEIdentifier)layerIdentifier
{
  DEFlattenedLayerHierarchyLayer *layer = [_flattenedHierarchy layerWithIdentifier:@(layerIdentifier)];
  if (layer) {
    [_outlineView expandItem:layer];
  }
}

- (void)_cancelExternalFileDragExpansion
{
  [_externalFileDragExpansionTimer invalidate];
  _externalFileDragExpansionTimer = nil;
  _externalFileDragExpansionLayerIdentifier = DEIdentifierInvalid;
}

- (void)_externalFileDragExpansionTimerDidFire:(NSTimer *)timer
{
  const DEIdentifier layerIdentifier = _externalFileDragExpansionLayerIdentifier;
  [self _cancelExternalFileDragExpansion];
  [self _expandLayerWithIdentifier:layerIdentifier];
  [_outlineView suppressSelectionHighlightForDrag];
}

- (void)_updateExternalFileDragExpansionForTarget:(DEFlattenedLayerHierarchyLayer *)targetItem
                                       childIndex:(NSInteger)childIndex
                                      outlineView:(DEOutlineView *)outlineView
                                         fileDrag:(BOOL)fileDrag
{
  const BOOL shouldExpand = fileDrag && childIndex == NSOutlineViewDropOnItemIndex &&
    targetItem.canContainChildLayers && ![outlineView isItemExpanded:targetItem];
  const DEIdentifier targetIdentifier = targetItem.identifier.deIdentifierValue;
  if (!shouldExpand) {
    [self _cancelExternalFileDragExpansion];
    return;
  }

  if (_externalFileDragExpansionTimer.isValid && _externalFileDragExpansionLayerIdentifier == targetIdentifier) {
    return;
  }

  [self _cancelExternalFileDragExpansion];
  _externalFileDragExpansionLayerIdentifier = targetIdentifier;
  _externalFileDragExpansionTimer = [NSTimer timerWithTimeInterval:kExternalFileDragExpansionDelay
                                                            target:self
                                                          selector:@selector(_externalFileDragExpansionTimerDidFire:)
                                                          userInfo:nil
                                                           repeats:NO];
  [[NSRunLoop mainRunLoop] addTimer:_externalFileDragExpansionTimer forMode:NSRunLoopCommonModes];
}

- (BOOL)outlineView:(DEOutlineView *)outlineView
         acceptDrop:(id<NSDraggingInfo>)info
               item:(DEFlattenedLayerHierarchyLayer *)parentItem
         childIndex:(NSInteger)childIndex
{
  [self _cancelExternalFileDragExpansion];

  // Don't allow dropping into the sublayer container:
  if (parentItem.patch.isSublayerContainer) {
    return NO;
  }

  if (isExternalFileDrag(info.draggingPasteboard)) {
    const BOOL droppedOnGroup = childIndex == NSOutlineViewDropOnItemIndex && parentItem.canContainChildLayers;
    const DEIdentifier groupIdentifier = parentItem.identifier.deIdentifierValue;
    const DELayerListDropLocation dropLocation = [self _dropLocationForParentItem:parentItem
                                                                       childIndex:childIndex
                                                                      outlineView:outlineView];
    const BOOL accepted = [_containerView performDragOperation:info
                                         parentLayerIdentifier:dropLocation.parentLayerIdentifier
                                                    childIndex:dropLocation.childIndex];
    if (accepted && droppedOnGroup) {
      auto __weak weakSelf = self;
      [DRunLoopObserver performOnNextRunloop:^{
        [weakSelf _expandLayerWithIdentifier:groupIdentifier];
      }];
    }
    return accepted;
  }

  // First, for each layer identifier (item) being dragged, lookup the associated layer hierarchy.
  NSArray<NSNumber *> *draggedItems = [[info draggingPasteboard] propertyListForType:DEDragTypeLayers];

  // There's the possibility that layers changed or are being copied, so we manually reload the dragged items before doing any drag operations.
  NSArray<DEFlattenedLayerHierarchyLayer *> *originallyDraggedLayers =
    [draggedItems map:^DEFlattenedLayerHierarchyLayer *(NSNumber *layerIdentifier) {
      return [self->_flattenedHierarchy layerWithIdentifier:layerIdentifier];
    }];

  if (![self _canLayersBeDragged:originallyDraggedLayers]) {
    return NO;
  }

  if (originallyDraggedLayers.count > 0) {
    [_outlineView beginUpdates];
    for (DEFlattenedLayerHierarchyLayer *layer in originallyDraggedLayers) {
      [_outlineView reloadItem:layer];
    }
    [_outlineView endUpdates];
  }

  // If we're duplicating layers, we need to do some special logic to ensure they end up at the right spot.
  // We find the layer that the dropped layers will be inserted beneath (aboveLayer), copy the layers, and then offset the copied layers by the amount the aboveLayer moved.
  if (info.draggingSourceOperationMask == NSDragOperationCopy) {
    // First find the layer that the copies will be inserted below.
    DEFlattenedLayerHierarchyLayer *aboveLayer = nil;
    if ((childIndex >= 0) && (childIndex < parentItem.sublayers.count)) {
      aboveLayer = parentItem.sublayers[childIndex];
    }

    // If there's no layer above, we're most likely appending the dropped layer to the bottom of a list.
    // We offset the dropped index by 1 (since there's no layer at droppedIndex + 1).
    BOOL appendingToBottom = NO;
    if (aboveLayer == nil) {
      NSInteger bottomChildIndex = childIndex - 1;
      if ((bottomChildIndex >= 0) && (bottomChildIndex < parentItem.sublayers.count)) {
        aboveLayer = parentItem.sublayers[bottomChildIndex];
        appendingToBottom = YES;
      }
    }

    // Duplicate
    const BOOL duplicated = [self.editorInterface duplicateSelection];

    // If the duplicate operation failed, we need to bail.
    if (!duplicated) {
      return NO;
    }

    draggedItems = self.focus.selectedPatches;

    // Finally, offset the drop index by the amount the aboveLayer moved (and restore the index if it was used to append to a layer hierarchy).
    if (aboveLayer != nil) {
      childIndex = [parentItem.sublayers indexOfObject:aboveLayer];
      if (appendingToBottom) {
        childIndex++;
      }
    }
  }

  const DELayerListDropLocation dropLocation = [self _dropLocationForParentItem:parentItem
                                                                     childIndex:childIndex
                                                                    outlineView:outlineView];

  [_manipulationController moveLayers:draggedItems
                        toParentLayer:@(dropLocation.parentLayerIdentifier)
                              atIndex:dropLocation.childIndex
                   flattenedHierarchy:_flattenedHierarchy];

  [self.editor setFocus:[DEEditorFocus layerPatches:draggedItems]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:draggedItems]];

  return YES;
}

- (BOOL)_validateDropTarget:(DEFlattenedLayerHierarchyLayer *)targetItem
                 childIndex:(NSInteger)childIndex
                outlineView:(DEOutlineView *)outlineView
{
  if (targetItem == nil) {
    return childIndex == NSOutlineViewDropOnItemIndex || childIndex <= _flattenedHierarchy.layer.sublayers.count;
  }

  if (childIndex == NSOutlineViewDropOnItemIndex && !targetItem.canContainChildLayers) {
    return NO;
  }

  NSInteger targetRow = [outlineView rowForItem:targetItem];
  if (targetRow > -1) {
    NSTableRowView *targetRowView = [outlineView rowViewAtRow:targetRow makeIfNecessary:NO];
    [targetRowView setTargetForDropOperation:YES];
    [outlineView setDropItem:targetItem dropChildIndex:childIndex];
  }
  return YES;
}

- (BOOL)_canDropLayers:(NSArray<NSNumber *> *)draggedLayerIdentifiers
              onTarget:(DEFlattenedLayerHierarchyLayer *)targetItem
            childIndex:(NSInteger)childIndex
{
  if (targetItem == nil) {
    return YES;
  }

  DEFlattenedLayerHierarchyLayer *draggedItem =
    [_flattenedHierarchy layerWithIdentifier:draggedLayerIdentifiers.firstObject];
  DEFlattenedLayerHierarchyLayer *parentItem = targetItem.parent;

  // Can't drop onto itself
  if (draggedItem.identifier.deIdentifierValue == parentItem.identifier.deIdentifierValue ||
      draggedItem.identifier.deIdentifierValue == targetItem.identifier.deIdentifierValue) {
    return NO;
  }

  // Can't mask itself
  if (childIndex > 0 && childIndex < targetItem.sublayers.count) {
    DEFlattenedLayerHierarchyLayer *itemAbove = targetItem.sublayers[childIndex - 1];
    if (itemAbove.hasMask && [draggedLayerIdentifiers containsObject:itemAbove.maskingLayer.identifier]) {
      return NO;
    }
  }

  // Can't drop inside itself
  for (DEFlattenedLayerHierarchyLayer *ancestor = parentItem; ancestor != nil;
       ancestor = ancestor.parent ?: ancestor.maskingLayer) {
    if ([draggedLayerIdentifiers containsObject:ancestor.identifier]) {
      return NO;
    }
  }

  return YES;
}

- (NSDragOperation)outlineView:(DEOutlineView *)outlineView
                  validateDrop:(id<NSDraggingInfo>)info
                  proposedItem:(DEFlattenedLayerHierarchyLayer *)targetItem
            proposedChildIndex:(NSInteger)childIndex
{
  [outlineView clearCachedDragAndDropFeedbackViews];

  NSPasteboard *pasteboard = [info draggingPasteboard];
  BOOL isFileDrag = isExternalFileDrag(pasteboard);
  NSArray<NSNumber *> *draggedLayerIdentifiers = isFileDrag ? nil : [pasteboard propertyListForType:DEDragTypeLayers];

  if (!isFileDrag && ![self _canDropLayers:draggedLayerIdentifiers onTarget:targetItem childIndex:childIndex]) {
    [self _cancelExternalFileDragExpansion];
    return NSDragOperationNone;
  }

  if (![self _validateDropTarget:targetItem childIndex:childIndex outlineView:outlineView]) {
    [self _cancelExternalFileDragExpansion];
    return NSDragOperationNone;
  }

  [self _updateExternalFileDragExpansionForTarget:targetItem
                                       childIndex:childIndex
                                      outlineView:outlineView
                                         fileDrag:isFileDrag];

  return isFileDrag
    ? NSDragOperationCopy
    : ([[NSApplication sharedApplication] currentEvent].optionIsDown ? NSDragOperationCopy : NSDragOperationMove);
}

- (BOOL)_canLayersBeDragged:(NSArray<DEFlattenedLayerHierarchyLayer *> *)draggedLayers
{
  // Check if one of the dragged layers is a virtual sublayer and prevent action.
  // If the virtual sublayer is dragged together with its sublayer container parent, it should be ok.
  for (const DEFlattenedLayerHierarchyLayer *layer in draggedLayers) {
    if (layer.patch.isVirtualLayer) {
      DEFlattenedLayerHierarchyLayer *parent = layer.parent;
      auto parentFoundInDraggedLayers = [draggedLayers
        de_firstObjectPassingTest:^BOOL(DEFlattenedLayerHierarchyLayer *_Nonnull object, NSUInteger idx, BOOL *stop) {
          return [object.identifier isEqualTo:parent.identifier];
        }];
      if (!parentFoundInDraggedLayers) {
        return NO;
      }
    }
  }
  return YES;
}

#pragma mark - Port Observation

- (void)portValuesManager:(DEPortValuesManager *)manager
       didChangePortValue:(DEValue *)value
        forPortIdentifier:(DEIdentifier)portIdentifier
{
  DEIdentifier layerIdentifier =
    folly::get_default(_observedPortToLayerIdentifierMap, portIdentifier, DEIdentifierInvalid);
  DEReportMustFixIf(layerIdentifier == DEIdentifierInvalid,
                    @"Couldn't find the layer for port %llu. Reloading whole Layer List",
                    portIdentifier);

  DEFlattenedLayerHierarchyLayer *itemToReload;
  if ([self.layerSearchManager isSearching]) {
    itemToReload = [self.layerSearchManager.searchFlattenedHierarchy layerWithIdentifier:@(layerIdentifier)];
  } else {
    itemToReload = [_flattenedHierarchy layerWithIdentifier:@(layerIdentifier)];
  }

  if ([itemToReload.patch.prototype isEqualToString:DEPatchPrototypeTextLayer] &&
      portIdentifier != value.sourcePortID) {
    // Don't update the layer name for dynamic values.
    return;
  }

  // Reload the item if a wanted value was changed.
  [_outlineView reloadItem:itemToReload reloadChildren:NO];
}

#pragma mark - DEEditorHotkeyHandler

- (BOOL)handleHotkey:(NSString *)hotkey withEvent:(NSEvent *)event
{
  return NO;
}

- (BOOL)handleReleaseSpecialHotkeyWithEvent:(NSEvent *)event
{
  return NO;
}

- (BOOL)handleSpecialHotkeyWithEvent:(NSEvent *)event
{
  if (self.focus.responder != DEEditorResponderLayers) {
    return NO;
  }

  if (_outlineView.selectedRowIndexes.count == 0) {
    return NO;
  }

  NSEventModifierFlags filterModifier = [DEKeyboardHelper filterToSpecialModifiers:event.modifierFlags];
  if ((filterModifier == NSEventModifierFlagShift) && (event.keyCode == kVK_Return)) {
    [self _beginEditingSelectedLayerTitleIfNeeded];
    return YES;
  }

  return NO;
}

- (void)_beginEditingSelectedLayerTitleIfNeeded
{
  // Editing the titles of multiple rows isn't supported.
  if (_outlineView.selectedRowIndexes.count != 1) {
    return;
  }

  const NSInteger rowToEditIndex = _outlineView.selectedRowIndexes.firstIndex;
  auto *const layerView = [self _layerListLayerViewAtRowIndex:rowToEditIndex];
  [layerView beginEditingTitle:_outlineView];
}

#pragma mark - DEEditorObserver

- (void)editor:(DEEditor *)editor
   didUpdateState:(DEEditorState *)editorState
             from:(DEEditorState *)oldEditorState
  compositionDiff:(nullable DECompositionDiff *)compositionDiff
{
  if (editorState.currentContainerID != oldEditorState.currentContainerID) {
    // When changing containers entirely the diff isn't relevant
    [self _reloadWithPatch:editor.currentContainer];
    if (_isSearching) {
      [self.layerSearchManager searchWithNewContainer];
    }
    auto currentContainer = editor.currentContainer;
    if (currentContainer) {
      _navigationBar.currentItem = [self _navigationItemForContainer:currentContainer];
    } else {
      _navigationBar.currentItem = nil;
    }
  } else if (compositionDiff) {
    if (!_ignoringUpdates) { // _ignoringUpdates only applies to changes within the same container
      DEPatchContainer *currentContainer = editor.currentContainer;

      BOOL shouldReloadEverything = YES;
      DEContainerDiff *containerDiff = nil;
      if (_needsFullReload) {
        containerDiff = [DEContainerDiff diffChangesFromContainer:_containerBeingDisplayed
                                                      toContainer:currentContainer];
      } else {
        containerDiff = [compositionDiff diffForChangedContainer:currentContainer.identifier];
      }
      if (containerDiff || containerDiff.layerHierarchyEditScript) {
        shouldReloadEverything = NO;
        [self _reloadIncrementallyWithPatch:currentContainer diff:containerDiff];
      }
      if (shouldReloadEverything) {
        [self _reloadWithPatch:currentContainer];
      }
    }
  }

  if (editorState.focus != oldEditorState.focus) {
    if (![[CATransaction valueForKey:kIgnoreDelegateCallbacksForSelectionChange] boolValue]) {
      [self _updateSelectionForFocus:editorState.focus];

      // If the context is to edit the title of a layer, begin editing if possible.
      if (editorState.focus.context == kDELayerRowFocusTitleContext) {
        [self _beginEditingSelectedLayerTitleIfNeeded];
      }
    }
  }
}

#pragma mark - DEPatchBackStackObserver

- (void)patchBackStackUpdated:(DEPatchBackStack *)stack
{
  [self _updatePatchBackStackItems:stack.identifiers];
}

- (void)_updatePatchBackStackItems:(NSArray<NSNumber *> *)items
{
  // Expand ourselves if needed.
  [self.collapsibleViewController setCollapsed:NO];

  _navigationBar.backItems = [items map:^id(NSNumber *obj) {
    auto container = [self.modelController.editor findContainerInCurrentPatchStackWithID:obj.deIdentifierValue];
    if (container) {
      return [self _navigationItemForContainer:container];
    }
    return nil;
  }];
}

- (nullable DELayerNavigationItem *)_navigationItemForContainer:(DEPatchContainer *)container
{
  if (container == nil) {
    DECReportMustFix(@"A bad container was passed to layer list");
    return nil;
  }
  auto icon = [NSImage de_imageForPatchContainer:container
                                    systemLookup:self.systemLookup
                                       inContext:DEPreviewContextMenuItem
                                           scale:self.view.de_backingScaleFactor];
  [icon setTemplate:NO];
  if (container.isLocalComponent) {
    icon = [icon replaceWithColor:[NSColor fbeLocalComponentIconColor]];
  } else {
    icon = [icon replaceWithColor:[NSColor fbeSidebarIconPreviewTintColor]];
  }

  return [[DELayerNavigationItem alloc] initWithTitle:container.name image:icon patchIdentifier:container.identifier];
}

#pragma mark - DELayerNavigationBarDelegate

- (void)layerNavigationBar:(DELayerNavigationBar *)navigationBar didNavigateToItem:(DELayerNavigationItem *)item
{
  [self.editor popCurrentContainerToIdentifier:item.patchIdentifier];
  [[DEFalcoAnalytics sharedAnalytics] logPatchGroupExitWithContainerType:self.currentContainer.containerType];
}

- (void)layerNavigationBar:(DELayerNavigationBar *)navigationBar
        didShowInfoForItem:(DELayerNavigationItem *)item
                  fromView:(NSView *)fromView
{
  const auto layer = [self.modelController.composition findContainer:item.patchIdentifier];
  if (layer == nil) {
    return;
  }

  BOOL canEditCurrentContainer = [self.editorInterface canEditCurrentContainer];
  const auto contextMenu = [DEComponentContextMenu menuForComponent:layer
                                            canEditCurrentContainer:canEditCurrentContainer
                                                  isInsideComponent:YES
                                                           fromView:fromView
                                                           delegate:self];
  if (contextMenu) {
    const auto infoButtonCenter =
      [navigationBar convertPoint:CGPointMake(CGRectGetMidX(fromView.bounds), CGRectGetMidY(fromView.bounds))
                         fromView:fromView];
    [contextMenu de_popUpMenuPositioningItem:nil atLocation:infoButtonCenter inView:navigationBar];
  }
}

- (void)layerNavigationBar:(DELayerNavigationBar *)navigationBar didClickTitleView:(NSView *)fromView
{
  if (navigationBar.backItems.count > 0) {
    const auto backContainers = [navigationBar.backItems map:^id(DELayerNavigationItem *item) {
      return [self.modelController.editor findContainerInCurrentPatchStackWithID:item.patchIdentifier];
    }];

    const auto contextMenu =
      [DELayerContextMenu navigationMenuForLayerModels:backContainers
                                        rootIdentifier:self.modelController.composition.root.identifier
                                              fromView:fromView
                                              delegate:self];
    const auto infoButtonCenter =
      [navigationBar convertPoint:CGPointMake(CGRectGetMinX(fromView.bounds), CGRectGetMidY(fromView.bounds))
                         fromView:fromView];
    [contextMenu de_popUpMenuPositioningItem:nil atLocation:infoButtonCenter inView:navigationBar];
  }
}

#pragma mark - Getters / Setters

- (NSArray<NSNumber *> *)selectedLayerPatchIDs
{
  if (_selectedLayerPatches.count == 0) {
    return @[];
  } else {
    return [_selectedLayerPatches map:^NSNumber *(DEPatchInstance *layerPatch) {
      return @(layerPatch.identifier);
    }];
  }
}

- (nullable DELayerListLayerView *)_layerListLayerViewAtRowIndex:(NSUInteger)rowIndex
{
  if (rowIndex < _outlineView.numberOfRows) {
    return [[_outlineView rowViewAtRow:rowIndex makeIfNecessary:NO] viewAtColumn:0];
  }
  return nil;
}

- (nullable DELayerListLayerView *)_layerListLayerViewWithLayerID:(DEIdentifier)layerID
{
  const NSInteger rowCount = _outlineView.numberOfRows;
  for (NSInteger rowIndex = 0; rowIndex < rowCount; ++rowIndex) {
    if (auto *const layerView = [self _layerListLayerViewAtRowIndex:rowIndex]) {
      if (layerView.flattenedLayer.identifier.deIdentifierValue == layerID) {
        return layerView;
      }
    }
  }
  return nil;
}

- (nullable DELayerListLayerView *)_layerListLayerViewForHoveredLayerIDAndRowIndex:
  (const std::optional<std::pair<DEIdentifier, NSInteger>> &)hoveredLayerIDAndRowIndex
{
  // If no value, then no layer.
  if (!hoveredLayerIDAndRowIndex.has_value()) {
    return nil;
  }
  // First try to match by rowIndex which is faster, then fallback to layerID.
  auto *layerView = [self _layerListLayerViewWithLayerID:_hoveredLayerIDAndRowIndex->first];
  if (layerView.flattenedLayer.identifier.deIdentifierValue == _hoveredLayerIDAndRowIndex->first) {
    return layerView;
  }

  // Did not find by rowIndex (or layer at rowIndex did not match layerID), so try by layerID.
  return [self _layerListLayerViewWithLayerID:_hoveredLayerIDAndRowIndex->first];
}

#pragma mark - DEPreferencesObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[
    kDEPreferenceShowPatchAndPortIdentifiers,
    kDEPreferenceShowPatchLoopCounts,
    kDEPreferenceShowPatchPerformance,
  ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  if ([preference isEqualToString:kDEPreferenceShowPatchAndPortIdentifiers]) {
    [self _reloadWithPatch:self.currentContainer];
    [self _updateSelectionForFocus:self.focus];
  } else if ([preference isEqualToString:kDEPreferenceShowPatchLoopCounts]) {
    [self enumerateLayerViews:^(DELayerListLayerView *const layerView) {
      if (DEPreferences.showPatchLoopCounts) {
        // Preference turned on, so get current loop count from model controller.
        layerView.layerLoopCount =
          [self.modelController layerLoopCount:[layerView.flattenedLayer.identifier deIdentifierValue]];
      } else {
        // Preference turned off, so reset to not looped.
        layerView.layerLoopCount = 1;
      }
    }];
  } else if ([preference isEqualToString:kDEPreferenceShowPatchPerformance]) {
    // Clear evaluation times if turned off.
    if (!DEPreferences.showPatchPerformance) {
      [self _updateEvaluationTimes:[DIdentifierDictionary dictionary]];
    }
  }
}

- (void)_clearLayerLoopCounts
{
  const NSInteger rowCount = _outlineView.numberOfRows;
  for (NSInteger rowIndex = 0; rowIndex < rowCount; ++rowIndex) {
    if (auto *const layerView = [self _layerListLayerViewAtRowIndex:rowIndex]) {
      layerView.layerLoopCount = 1;
    }
  }
}

#pragma mark - DELayerListLayerRowViewDelegate

- (DEEditorFocus *)currentFocus
{
  return self.editor.focus;
}

- (void)evaluationTimesDidChange:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
                            from:(DIdentifierDictionary<NSNumber *> *)oldValue
{
  [self _updateEvaluationTimes:evaluationTimes];
}

- (void)_updateEvaluationTimes:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
{
  const CGFloat containerEvaluationTime = [evaluationTimes[@(self.currentContainer.identifier)] doubleValue];

  [self enumerateLayerViews:^(DELayerListLayerView *const layerView) {
    if (containerEvaluationTime > 0.) {
      // Container evaluation time so set on layers as a percent of total time.
      const CGFloat patchEvaluationTime = [evaluationTimes[layerView.flattenedLayer.identifier] doubleValue];
      layerView.evaluationPercent = patchEvaluationTime / containerEvaluationTime;
    } else {
      // No container evaluation time, so clear all evaluation times.
      layerView.evaluationPercent = std::nullopt;
    }
  }];
}

- (void)updateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
{
  if (!DEPreferences.showPatchLoopCounts) {
    return;
  }

  // We do not have a good lookup, so we have to look through all the rows and find if an update applies.
  [self enumerateLayerViews:^(DELayerListLayerView *const layerView) {
    if (NSNumber *layerLoopCount = layerLoopCounts[layerView.flattenedLayer.identifier]; layerLoopCount != nil) {
      layerView.layerLoopCount = layerLoopCount.unsignedIntValue;
    }
  }];
}

- (void)enumerateLayerViews:(void (^)(DELayerListLayerView *const layerView))eachFn
{
  for (NSUInteger row = 0; row < _outlineView.numberOfRows; ++row) {
    if (DELayerListLayerView *const layerView = [_outlineView viewAtColumn:0 row:row makeIfNecessary:NO]) {
      eachFn(layerView);
    }
  }
}

#pragma mark - DELayerSearchObserver

- (BOOL)canProcessComponentsResults
{
  return NO;
}

- (BOOL)canProcessLayerSectionResults
{
  return YES;
}

- (void)processedComponentsResults:(NSArray<DEPatchContainer *> *)results
                          forQuery:(NSString *)query
                     withCatergory:(FilterCategory)filter
{
}

- (void)processedLayerSectionResults:(NSArray<NSNumber *> *)identifiers
                            forQuery:(NSString *)query
                       withCatergory:(FilterCategory)filter
{
  _isSearching = YES;
  _searchQuery = query;
  _searchResults = identifiers;

  if (_searchResults.count > 0) {
    _isCollapsedBeforeSearching = NO;
    if ([self.collapsibleViewController collapsed]) {
      _isCollapsedBeforeSearching = YES;
    }

    [self.collapsibleViewController setCollapsed:NO];
  }

  [_outlineView reloadData];

  [_outlineView expandItem:nil expandChildren:YES];
}

#pragma mark - Layer Search Helpers

- (instancetype)copyWithZone:(NSZone *)zone
{
  return self;
}

- (void)setFocusForResult:(NSNumber *)identifier
{
  [_outlineView reloadData];

  DEFlattenedLayerHierarchyLayer *layer =
    [[self.layerSearchManager searchFlattenedHierarchy] layerWithIdentifier:identifier];
  if (![self.layerSearchManager isSearching]) {
    // this means we have cancelled search, but want to keep the last selected layer selected.
    layer = [_flattenedHierarchy layerWithIdentifier:identifier];
  }

  NSMutableIndexSet *indexSet = [NSMutableIndexSet indexSet];
  const NSInteger index = [_outlineView rowForItem:layer];
  if (index != -1) {
    [indexSet addIndex:index];
  }

  // scroll to item
  [_outlineView scrollRowToVisible:indexSet.firstIndex];

  // focus item
  [self.editor setFocus:[DEEditorFocus layerSearchWithSelectedLayerPatch:identifier.deIdentifierValue]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:@[ identifier ]]];

  [self _updateSelectionForFocus:self.editor.focus];
}

- (void)cancelSearch
{
  _searchQuery = @"";
  [self.collapsibleViewController setCollapsed:_isCollapsedBeforeSearching];
  _isSearching = NO;
  [_outlineView reloadData];
  return;
}

#pragma mark - DELayerEditorSurfaceController

- (CGSize)computedSizeOfLayerID:(const DEIdentifier)layerID inState:(const DEIdentifier)stateID
{
  auto *const rendererInspector = self.editorInterface.rendererInspector;
  return [rendererInspector boundingRectForLayerPatch:layerID loopIndex:0 /*We don't support looping*/].size;
}

@end
