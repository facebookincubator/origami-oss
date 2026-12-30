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

#import "DEComponentListViewController.h"
#import "DEComponentListViewController+DELayerContextMenuDelegate.h"

#import <QuartzCore/QuartzCore.h>

#import <Carbon/Carbon.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEEditorHotKeyHandler.h>
#import <EditorLib/DEEditorShortcutRouter.h>
#import <EditorLib/DEEditorState.h>
#import <EditorLib/DEInsertionModel+LocalComponents.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DESectionedViewController.h>
#import <EditorModel/DEInsertionModel.h>
#import <Model/DEComposition.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEIdentifier.h>
#import <Model/DEInstanceDiff.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DIdentifierMutableDictionary.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <ViewUtils/DEOutlineView.h>
#import <ViewUtils/NSView+BackingScaleFactor.h>

#import "DEFlattenedLayerHierarchyModel.h"
#import "DELayerListComponentRowView.h"
#import "DELayerListDragDestinationView.h"
#import "DELayerSearchManager.h"

static NSString *const kDefaultColumnIdentifier = @"main";
static NSString *const kDefaultRowIdentifier = @"row";
static NSString *const kDefaultCellIdentifier = @"mainComponentCell";

static NSString *const kComponentListComponents = @"components-list.components";

// We use a wrapper object to store the prototypes for the components displayed in the outline view because of how outline view handles strings (it doesn't use isEqualToString to compare strings stored, so it's never possible to use something like -rowForItem:@"myPrototype"
@interface DEComponentOutlineViewItem : NSObject

+ (instancetype)itemWithPrototype:(nonnull NSString *)prototype;

@property (nonnull, atomic, readonly, copy) NSString *prototype;

@end

@implementation DEComponentOutlineViewItem

+ (instancetype)itemWithPrototype:(NSString *)prototype
{
  DEComponentOutlineViewItem *item = [DEComponentOutlineViewItem new];
  item->_prototype = [prototype copy];
  return item;
}

- (NSUInteger)hash
{
  return [_prototype hash];
}

- (BOOL)isEqual:(id)object
{
  if (![object isKindOfClass:[DEComponentOutlineViewItem class]]) {
    return NO;
  }

  return [_prototype isEqualToString:[(DEComponentOutlineViewItem *)object prototype]];
}

@end

@interface DEComponentListViewController () <NSOutlineViewDataSource,
                                             DEOutlineViewDelegate,
                                             DELayerListComponentRowViewDelegate,
                                             DEEditorObserver,
                                             DELayerListComponentViewDelegate,
                                             DEEditorHotkeyHandler,
                                             DEOutlineViewMenuDataSource,
                                             DELayerSearchObserver,
                                             DEModelObserver>

@end

@implementation DEComponentListViewController {
  DELayerListDragDestinationView *_containerView;
  DEOutlineView *_outlineView;
  NSScrollView *_scrollView;
  DEEditorShortcutRouter *_shortcutRouter;
  DIdentifierMutableDictionary<NSNumber *> *_instanceCounts;

  BOOL _isSearching;
  NSArray<DEPatchContainer *> *_searchResults;
  // remember if this section was collapsed before searching to collapse after searching
  BOOL _shouldCollapseAfterSearching;
}

@synthesize searchQuery = _searchQuery;

- (instancetype)initWithEditor:(DEEditor *)editor
               editorInterface:(id<DEEditorControllerInterface>)editorInterface
                shortcutRouter:(DEEditorShortcutRouter *)shortcutRouter
      layerContextMenuDelegate:(id<DELayerContextMenuDelegate>)layerContextMenuDelegate
            layerSearchManager:(DELayerSearchManager *)layerSearchManager
{
  self = [super initWithNibName:nil bundle:nil];
  if (!self) {
    return nil;
  }

  _editor = editor;
  _editorInterface = editorInterface;
  _shortcutRouter = shortcutRouter;
  _layerContextMenuDelegate = layerContextMenuDelegate;

  _layerSearchManager = layerSearchManager;
  [_layerSearchManager addObserver:self];
  _isSearching = NO;
  _searchResults = [NSArray new];

  [_editor.modelController addModelObserver:self];

  return self;
}

- (void)loadView
{
  _outlineView = [[DEOutlineView alloc] initWithFrame:CGRectZero];
  _outlineView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  _outlineView.focusRingType = NSFocusRingTypeNone;
  _outlineView.delegate = self;
  _outlineView.dataSource = self;
  _outlineView.target = self;
  _outlineView.headerView = nil;
  _outlineView.allowsMultipleSelection = YES;
  _outlineView.autoresizesOutlineColumn = false;
  _outlineView.indentationPerLevel = 14.0;
  _outlineView.stronglyReferencesItems = YES;
  _outlineView.rowHeight = 28.0;
  _outlineView.allowsEmptySelection = true;
  _outlineView.selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;
  _outlineView.doubleAction = @selector(_doubleClickedRow:);
  _outlineView.backgroundColor = [NSColor clearColor];
  _outlineView.nextResponder = self;
  _outlineView.menuDataSource = self;
  [_outlineView registerForDraggedTypes:@[ kComponentListComponents ]];

  NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:kDefaultColumnIdentifier];
  c.resizingMask = NSTableColumnAutoresizingMask;
  c.editable = NO;
  [_outlineView addTableColumn:c];
  [_outlineView setOutlineTableColumn:c];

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

  self.title = NSLocalizedString(@"Components", nil);

  [self.editor addEditorObserver:self];

  [_shortcutRouter addHandlerForHotkeys:self];
}

- (void)viewDidLayout
{
  [super viewDidLayout];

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
  if ([self.layerSearchManager isSearching] &&
      [_outlineView.registeredDraggedTypes containsObject:kComponentListComponents]) {
    [_outlineView unregisterDraggedTypes];
  } else if (![self.layerSearchManager isSearching] &&
             ![_outlineView.registeredDraggedTypes containsObject:kComponentListComponents]) {
    [_outlineView registerForDraggedTypes:@[ kComponentListComponents ]];
  }
}

- (void)dealloc
{
  [self.editor removeEditorObserver:self];
  [self.layerSearchManager removeObserver:self];
  [self.editor.modelController removeModelObserver:self];
}

#pragma mark - DECollapsibleViewControllerProtocol

- (NSString *)collapsibleIdentifier
{
  return [[self class] splitViewItemIdentifier];
}

- (BOOL)collapsedBySearchLayers
{
  return [self.layerSearchManager isSearching] || _shouldCollapseAfterSearching;
}

+ (NSString *)splitViewItemIdentifier
{
  return @"components-list";
}

- (void)applyContentInsets:(NSEdgeInsets)contentInsets
  forCollapsibleViewController:(nonnull DECollapsibleViewController *)collapsibleViewController
{
}

- (nullable DEView<DECollapsibleViewControllerHeaderViewProtocol> *)collapsibleHeaderView
{
  return nil;
}

- (BOOL)isCollapsingEnabled
{
  return YES;
}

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
  if (notification.object == _outlineView) {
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

  self.preferredContentSize = preferredContentSize;
}

#pragma mark - NSOutlineViewDataSource

- (NSInteger)outlineView:(DEOutlineView *)outlineView numberOfChildrenOfItem:(DEComponentOutlineViewItem *)item
{
  if (item == nil) {
    // Root
    if (_isSearching) {
      return _searchResults.count;
    }
    return self.editor.currentContainer.editorData.documentComponentOrdering.count;
  }

  // Components don't have children.
  return 0;
}

- (BOOL)outlineView:(DEOutlineView *)outlineView isItemExpandable:(DEComponentOutlineViewItem *)item
{
  return NO;
}

- (DEComponentOutlineViewItem *)outlineView:(DEOutlineView *)outlineView
                                      child:(NSInteger)index
                                     ofItem:(DEComponentOutlineViewItem *)item
{
  if (item == nil) {
    if (_isSearching) {
      return [DEComponentOutlineViewItem itemWithPrototype:_searchResults[index].prototype];
    }
    NSString *componentPrototype = self.editor.currentContainer.editorData.documentComponentOrdering[index];
    return [DEComponentOutlineViewItem itemWithPrototype:componentPrototype];
  }

  return nil;
}

- (NSView *)outlineView:(DEOutlineView *)outlineView
     viewForTableColumn:(NSTableColumn *)tableColumn
                   item:(DEComponentOutlineViewItem *)item
{
  DELayerListComponentView *cell = [outlineView makeViewWithIdentifier:kDefaultCellIdentifier owner:self];
  if (!cell) {
    cell = [[DELayerListComponentView alloc] initWithFrame:NSZeroRect];
    cell.identifier = kDefaultCellIdentifier;
  }

  DEComponent *component = [self.editor.modelController.composition documentComponentWithPrototype:item.prototype];
  DEReportMustFixIfNil(
    component,
    @"If the list is showing a component (%@), it should not be nil. Number of components (%lu) does not match document component ordering count (%lu). Please investigate.",
    item.prototype,
    (unsigned long)self.editor.modelController.composition.documentComponents.count,
    (unsigned long)self.editor.currentContainer.editorData.documentComponentOrdering.count);

  cell.component = component;
  cell.delegate = self;
  cell.instanceCount = [_instanceCounts objectForIdentifier:component.identifier].unsignedIntValue;

  return cell;
}

- (NSTableRowView *)outlineView:(DEOutlineView *)outlineView rowViewForItem:(DEComponentOutlineViewItem *)item
{
  // We use a custom row view to handle selection / highlight feedback.
  DELayerListComponentRowView *rowView = [outlineView makeViewWithIdentifier:kDefaultRowIdentifier owner:self];
  if (!rowView) {
    rowView = [[DELayerListComponentRowView alloc] initWithFrame:NSZeroRect];
    rowView.identifier = kDefaultRowIdentifier;
    rowView.delegate = self;
  }

  return rowView;
}

- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)tableColumn byItem:(id)item
{
  return item;
}

#pragma mark - DELayerListComponentRowViewDelegate

- (DEEditorFocus *)currentFocus
{
  return self.editor.focus;
}

#pragma mark - DEOutlineViewMenuDataSource

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  NSInteger row = [_outlineView rowAtPoint:[_outlineView convertPoint:event.locationInWindow fromView:nil]];
  if (row < 0) {
    return nil;
  }

  /**
   Find all the components selected and ensure we're focused on them.
   Focusing ensures that you can right click and group after selecting multiple components (otherwise it would only select one).
   */
  DELayerListComponentView *componentRowView = [[_outlineView rowViewAtRow:row makeIfNecessary:NO] viewAtColumn:0];
  DEComponent *component = componentRowView.component;
  const DEIdentifier componentIdentifier = component.identifier;

  NSArray<NSNumber *> *selectedComponents = @[ @(componentIdentifier) ];
  [self.editor setFocus:[DEEditorFocus layerPatches:selectedComponents]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:selectedComponents]];

  NSMenu *contextualMenu = [DEComponentContextMenu menuForComponent:component
                                            canEditCurrentContainer:NO
                                                  isInsideComponent:NO
                                                           fromView:componentRowView
                                                           delegate:self];

  return contextualMenu;
}

#pragma mark - Patch Info

- (void)showPatchInfoForLayer
{
  DEComponent *component =
    [self.editor.modelController.composition documentComponentWithID:self.currentFocus.selectedPatch];
  if (component == nil) {
    return;
  }

  const CGRect rowRect = [_outlineView
    rectOfRow:[_outlineView rowForItem:[DEComponentOutlineViewItem itemWithPrototype:component.prototype]]];
  const CGRect presentationRect = [_outlineView convertRect:rowRect toView:self.view.window.contentView];

  [self _showPatchInfoForComponent:component
                          fromView:self.view.window.contentView
              showHiddenProperties:NSApp.currentEvent.shiftIsDown
                    relativeToRect:presentationRect];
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

- (void)contextMenuEditMainComponent:(DEComponent *)component
{
  [self.editorInterface editMainComponentAndCenterInCanvas:component];
}

- (void)contextMenuExitComponent
{
  [self.editorInterface exitComponent];
}

- (void)contextMenuAddComponentToLibrary:(DEComponent *)component
{
  [self.editorInterface addComponentToLibrary:component.prototype];
}

- (void)contextMenuAddComponentToOtherLibrary:(DEComponent *)component
{
  [self.editorInterface addComponentToOtherLibrary:component.prototype];
}

- (void)contextMenuDeleteComponent:(DEComponent *)component
{
  // For component list, we handle deletion of the component definition
  [self.editorInterface deleteSelection];
}

- (BOOL)contextMenuCanAddComponentToLibrary:(DEComponent *)component
{
  return [self.editorInterface canAddComponentToLibrary:component.prototype];
}

- (nullable NSString *)contextMenuTitleForAddComponentToLibrary:(DEComponent *)component
{
  return [self.editorInterface titleForAddComponentContainerToLibrary:component];
}

#pragma mark - DEEditorObserver

- (void)editor:(DEEditor *)editor
   didUpdateState:(DEEditorState *)editorState
             from:(DEEditorState *)oldEditorState
  compositionDiff:(DECompositionDiff *)compositionDiff
{
  if (![editor.modelController.composition isRoot:editor.currentContainer.identifier]) {
    return;
  }

  BOOL shouldReloadData = NO;

  if (_instanceCounts == nil) {
    // If we have never built instance counts, then build it now with all current counts.
    const DEComposition *const composition = editor.modelController.composition;
    NSSet<DEComponent *> *const components = composition.documentComponents;
    const auto *const newInstanceCounts = [composition countInstancesOfMainComponents:components];

    DIdentifierMutableDictionary<NSNumber *> *const instanceCounts = [DIdentifierMutableDictionary new];
    for (const DEComponent *const component in components) {
      [instanceCounts setObject:newInstanceCounts[component.prototype] forIdentifier:component.identifier];
    }
    _instanceCounts = instanceCounts;
    shouldReloadData = YES;
  } else if (editorState.currentContainerID != oldEditorState.currentContainerID) {
    // Reload data if just changing to the root.
    shouldReloadData = YES;
  }

  if (shouldReloadData) {
    [_outlineView reloadData];
  }

  if (![oldEditorState.focus isEqual:editorState.focus]) {
    [self _updateSelectionForFocus:editorState.focus];

    // If the context is to edit the title of a layer, begin editing if possible.
    if (editorState.focus.context == kDEComponentRowFocusTitleContext) {
      [self _beginEditingSelectedLayerTitleIfNeeded];
    }
  }
}

- (void)_updateSelectionForFocus:(DEEditorFocus *)focus
{
  // Update focus.

  // Get selection that corresponds to components.
  NSMutableSet<NSNumber *> *const selection = [NSMutableSet setWithArray:focus.selectedPatches];
  [selection intersectSet:self.editor.modelController.composition.documentComponentIDs];
  // Get prototypes for selected components.
  NSArray<NSString *> *const selectedPrototypes =
    [selection.allObjects map:^id _Nullable(NSNumber *_Nonnull identifierNumber) {
      return
        [self.editor.modelController.composition documentComponentWithID:identifierNumber.deIdentifierValue].prototype;
    }];

  // Expand ourselves if needed. We don't want to always do this because changing scope causes our focus to change
  // which causes the components section to keep opening itself when not required
  if (selectedPrototypes.count > 0 && self.collapsibleViewController.collapsed) {
    [self.collapsibleViewController setCollapsed:NO];
  }

  // Then select any selected items.
  NSMutableIndexSet *indexSet = [NSMutableIndexSet indexSet];
  for (NSString *selectedPrototype in selectedPrototypes) {
    const NSInteger index = [_outlineView rowForItem:[DEComponentOutlineViewItem itemWithPrototype:selectedPrototype]];
    if (index != -1) {
      [indexSet addIndex:index];
    }
  }

  [_outlineView ignoringCallbacksForSelectionChange:^{
    [self->_outlineView redrawSelectedRowIndexes];

    BOOL shouldScrollToSelectedRowIndices = ![self->_outlineView.selectedRowIndexes isEqualToIndexSet:indexSet];
    [self->_outlineView selectRowIndexes:indexSet byExtendingSelection:NO];

    // If there's a selected row, scroll it into view.
    if (shouldScrollToSelectedRowIndices && (self->_outlineView.selectedRowIndexes.count > 0)) {
      [self->_outlineView scrollRowToVisible:indexSet.firstIndex];
    }
  }];
}

#pragma mark - Interaction

- (void)_beginEditingSelectedLayerTitleIfNeeded
{
  // Editing the titles of multiple rows isn't supported.
  if (_outlineView.selectedRowIndexes.count != 1) {
    return;
  }

  const NSInteger rowToEditIndex = _outlineView.selectedRowIndexes.firstIndex;
  DELayerListComponentView *const layerView = [[_outlineView rowViewAtRow:rowToEditIndex
                                                          makeIfNecessary:NO] viewAtColumn:0];
  [layerView beginEditingTitle:_outlineView];
}

- (void)_doubleClickedRow:(DEOutlineView *)sender
{
  const NSInteger doubleClickedRow = [sender clickedRow];
  if (doubleClickedRow < 0) {
    return;
  }

  DELayerListComponentView *layerView = [[sender rowViewAtRow:doubleClickedRow makeIfNecessary:NO] viewAtColumn:0];

  // If we can enter the double clicked patch, do so. Otherwise, begin editing the title.
  NSPoint mouseLocation = [layerView convertPoint:self.view.window.mouseLocationOutsideOfEventStream fromView:nil];
  if ([layerView shouldEnterPatchGroupBasedOnMouseLocation:mouseLocation]) {
    [self.editorInterface editMainComponentAndCenterInCanvas:layerView.component];
  } else {
    [layerView beginEditingTitle:sender];
  }
}

#pragma mark - DELayerListComponentViewDelegate

- (void)layerListComponentView:(DELayerListComponentView *)layerView
                didChangeTitle:(NSString *)newTitle
                      forLayer:(DEIdentifier)componentIdentifier
{
  DEComposition *const composition = self.editor.modelController.composition;
  DEComponent *const component = [composition documentComponentWithID:componentIdentifier];

  if (!component) {
    return;
  }

  auto insertionModel = [DEInsertionModel renameLocalComponent:component inComposition:composition withName:newTitle];

  if (!insertionModel) {
    return;
  }

  [self.editor insertInsertionModel:insertionModel];
}

- (CGFloat)backingScaleFactor
{
  return self.view.de_backingScaleFactor;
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
  if (self.editor.focus.responder != DEEditorResponderLayers) {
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
    // TODO: fill this in.
  }

  NSMutableSet<NSNumber *> *selectedPatchIdentifiers = [NSMutableSet set];
  [_outlineView.selectedRowIndexes enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
    NSString *componentPrototype =
      DESafeCastToClass([self->_outlineView itemAtRow:idx], DEComponentOutlineViewItem).prototype;
    if (componentPrototype != nil) {
      [selectedPatchIdentifiers
        addObject:@([self.editor.modelController.composition documentComponentWithPrototype:componentPrototype]
                      .identifier)];
    }
  }];

  NSMutableSet<NSNumber *> *focusedPatchIdentifiers =
    [NSMutableSet setWithArray:[self.editor.focus.selectedPatches filter:^BOOL(NSNumber *identifier) {
                    return [self.editor.modelController.composition.documentComponentIDs containsObject:identifier];
                  }]];

  // If command or shift is being held down, aggregate the selected graph patches with the layer patches.
  if ([[NSApplication sharedApplication] currentEvent].commandIsDown ||
      [[NSApplication sharedApplication] currentEvent].shiftIsDown) {
    [selectedPatchIdentifiers unionSet:focusedPatchIdentifiers];
    [self.editor setFocus:[[DEEditorFocus layers] focusWithSelectedPatches:[selectedPatchIdentifiers allObjects]]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:[selectedPatchIdentifiers allObjects]]];
  } else {
    [self.editor setFocus:[DEEditorFocus layerPatches:[selectedPatchIdentifiers allObjects]]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:[selectedPatchIdentifiers allObjects]]];
  }
  // while searching user possibly selected a non-result layer
  if ([self.layerSearchManager isSearching]) {
    [self.layerSearchManager updateResultHintIndexForPatch:[selectedPatchIdentifiers allObjects]];
    [self.layerSearchManager setLastSelectedLayer:[selectedPatchIdentifiers allObjects].firstObject
                                   withObserverID:self];
  }
}

#pragma mark - Drag and Drop

- (BOOL)outlineView:(DEOutlineView *)outlineView
         writeItems:(NSArray<DEComponentOutlineViewItem *> *)items
       toPasteboard:(NSPasteboard *)pasteboard
{
  // We write the layer identifiers to the pasteboard to later be retrieved as part of the drop.
  [pasteboard setPropertyList:[items map:^NSString *(DEComponentOutlineViewItem *item) {
                return item.prototype;
              }]
                      forType:kComponentListComponents];
  return YES;
}

- (void)outlineView:(DEOutlineView *)outlineView
    draggingSession:(NSDraggingSession *)session
   willBeginAtPoint:(NSPoint)screenPoint
           forItems:(NSArray<DEComponentOutlineViewItem *> *)draggedItems
{
  // Start drag and group as a list.
  session.draggingFormation = NSDraggingFormationList;

  // Explicitly set the focus to only the items being dragged (so things like duplication work as expected).
  NSArray<NSNumber *> *componentIdentifiersToFocus = [draggedItems map:^NSNumber *(DEComponentOutlineViewItem *item) {
    return @([self.editor.modelController.composition documentComponentWithPrototype:item.prototype].identifier);
  }];

  // We're changing the focus, but we don't need to re-select any rows, so we just ignore those callbacks.
  [_outlineView ignoringCallbacksForSelectionChange:^{
    [self.editor setFocus:[DEEditorFocus layerPatches:componentIdentifiersToFocus]
      andSelectedRenderer:[self.editorInterface canvasStateForLayers:componentIdentifiersToFocus]];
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

- (BOOL)outlineView:(DEOutlineView *)outlineView
         acceptDrop:(id<NSDraggingInfo>)info
               item:(DEComponentOutlineViewItem *)parentItem
         childIndex:(NSInteger)childIndex
{
  // First, for each component prototype (item) being dragged, lookup the associated component
  NSPasteboard *pasteboard = [info draggingPasteboard];
  NSArray<NSString *> *draggedItems = [pasteboard propertyListForType:kComponentListComponents];

  // There's the possibility that the components changed or are being copied, so we manually reload the dragged items before doing any drag operations.
  NSArray<DEComponent *> *originallyDraggedComponents = [draggedItems map:^DEComponent *(NSString *componentPrototype) {
    return [self->_editor.modelController.composition documentComponentWithPrototype:componentPrototype];
  }];

  if (originallyDraggedComponents.count > 0) {
    [_outlineView beginUpdates];
    for (DEComponent *component in originallyDraggedComponents) {
      [_outlineView reloadItem:[DEComponentOutlineViewItem itemWithPrototype:component.prototype]];
    }
    [_outlineView endUpdates];
  }

  NSMutableOrderedSet<NSString *> *updatedDocumentComponentOrdering =
    [self.editor.currentContainer.editorData.documentComponentOrdering mutableCopy];

  NSInteger dropIndex = childIndex;
  for (NSString *componentPrototype in draggedItems) {
    NSInteger currentComponentIndex = [updatedDocumentComponentOrdering indexOfObject:componentPrototype];
    if (dropIndex != currentComponentIndex) {
      [updatedDocumentComponentOrdering removeObjectAtIndex:currentComponentIndex];
      if (dropIndex >= updatedDocumentComponentOrdering.count) {
        [updatedDocumentComponentOrdering addObject:componentPrototype];
      } else {
        [updatedDocumentComponentOrdering insertObject:componentPrototype atIndex:dropIndex];
      }

      dropIndex++;
    }
  }

  NSArray<NSNumber *> *draggedIdentifiers = [originallyDraggedComponents map:^NSNumber *(DEComponent *component) {
    return @(component.identifier);
  }];

  DEInsertionModel *im = [self.editor.currentContainerInsertionModel
    modelByUpdatingEditorDataWithBlock:^DEPatchEditorData *(DEPatchEditorData *editorData) {
      return [editorData withDocumentComponentOrdering:updatedDocumentComponentOrdering];
    }];
  im = [im insertionModelWithFocus:[DEEditorFocus layerPatches:draggedIdentifiers]];
  im = [im insertionModelWithUndoBehavior:DEUndoBehaviorCoalesceWithNextAction];
  [self.editor insertInsertionModel:im];

  [_outlineView reloadData];

  [self _updateSelectionForFocus:[DEEditorFocus layerPatches:draggedIdentifiers]];

  return YES;
}

- (NSDragOperation)outlineView:(DEOutlineView *)outlineView
                  validateDrop:(id<NSDraggingInfo>)info
                  proposedItem:(DEComponentOutlineViewItem *)targetItem
            proposedChildIndex:(NSInteger)childIndex
{
  [outlineView clearCachedDragAndDropFeedbackViews];

  if (childIndex == NSOutlineViewDropOnItemIndex) {
    return NSDragOperationNone;
  }

  return NSDragOperationMove;
}

#pragma mark - DELayerSearchObserver

- (BOOL)canProcessComponentsResults
{
  return YES;
}

- (BOOL)canProcessLayerSectionResults
{
  return NO;
}

- (void)processedLayerSectionResults:(NSArray<NSNumber *> *)identifiers
                            forQuery:(NSString *)query
                       withCatergory:(FilterCategory)filter
{
}

- (void)processedComponentsResults:(NSArray<DEPatchContainer *> *)results
                          forQuery:(NSString *)query
                     withCatergory:(FilterCategory)filter
{
  _isSearching = YES;
  _searchQuery = query;
  _searchResults = results;

  if (_searchResults.count > 0) {
    if ([self.collapsibleViewController collapsed] && !_shouldCollapseAfterSearching) {
      _shouldCollapseAfterSearching = YES;
    }

    // Expand ourselves if needed.
    [self.collapsibleViewController setCollapsed:NO];
  }

  if (_searchResults.count == 0) {
    [_outlineView reloadData];
  }
}

- (void)setFocusForResult:(NSNumber *)identifier
{
  [_outlineView reloadData];
  DEPatchModel *const component =
    [self.editor.modelController.composition documentComponentWithID:identifier.deIdentifierValue];

  NSMutableIndexSet *const indexSet = [NSMutableIndexSet indexSet];

  const NSInteger index = [_outlineView rowForItem:[DEComponentOutlineViewItem itemWithPrototype:component.prototype]];
  if (index != -1) {
    [indexSet addIndex:index];
  }
  // for some reason the inspector view does not reload the view unless I use this hack.
  [self.editor setFocus:[DEEditorFocus layerPatches:@[]]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:@[]]];

  [self.editor setFocus:[DEEditorFocus layerSearchWithSelectedLayerPatch:identifier.deIdentifierValue]
    andSelectedRenderer:[self.editorInterface canvasStateForLayers:@[ identifier ]]];
}

- (void)cancelSearch
{
  _searchQuery = @"";
  [self.collapsibleViewController setCollapsed:_shouldCollapseAfterSearching];
  _isSearching = NO;
  [_outlineView reloadData];
  return;
}

#pragma mark - DEModelObserver

- (void)modelController:(DEModelController *)modelController
   didUpdateComposition:(DEComposition *)updatedComposition
               withDiff:(DECompositionDiff *)diff
{
  // Use the component diff to increment/decrement counts of components in the composition.
  NSMutableSet<NSString *> *componentsWithDifferentInstanceCount = [NSMutableSet set];

  // For each changed container, update the instance counts.
  for (const NSNumber *const changedContainerID in diff.changedContainers) {
    const DEContainerDiff *const containerDiff = [diff diffForChangedContainer:changedContainerID.deIdentifierValue];
    const DEPatchGraphDiff *const patchGraphDiff = containerDiff.patchGraphDiff;

    // Increment
    for (const DEPatchInstance *const addedInstance in patchGraphDiff.insertedPatchInstances) {
      NSString *const addedInstancePrototype = addedInstance.prototype;
      if (const DEIdentifier componentID =
            [updatedComposition documentComponentWithPrototype:addedInstancePrototype].identifier) {
        if (const NSNumber *const instanceCount = _instanceCounts[componentID]; instanceCount != nil) {
          _instanceCounts[componentID] = @(instanceCount.unsignedIntegerValue + 1);
        } else {
          _instanceCounts[componentID] = @1;
        }
        [componentsWithDifferentInstanceCount addObject:addedInstancePrototype];
      }
    }

    // Changed (unlinked)
    for (DEInstanceDiff *changedPatch in patchGraphDiff.changedPatches) {
      DEPatchInstance *oldPatch = changedPatch.oldInstance;
      DEPatchInstance *updatedPatch = changedPatch.updatedInstance;
      if (oldPatch.identifier == updatedPatch.identifier) {
        if (const DEIdentifier mainComponentID =
              [updatedComposition documentComponentWithPrototype:oldPatch.prototype].identifier) {
          if (const NSNumber *const instanceCount = _instanceCounts[mainComponentID]; instanceCount != nil) {
            const NSUInteger previousInstanceCount = instanceCount.unsignedIntegerValue;
            if (previousInstanceCount) {
              _instanceCounts[mainComponentID] = @(previousInstanceCount - 1);
              [componentsWithDifferentInstanceCount addObject:oldPatch.prototype];
            } else {
              DEReportWarning(@"Removing count for instance of component (%@), but count was already zero.",
                              oldPatch.prototype);
            }
          }
        }
        if (const DEIdentifier mainComponentID =
              [updatedComposition documentComponentWithPrototype:updatedPatch.prototype].identifier) {
          if (const NSNumber *const instanceCount = _instanceCounts[mainComponentID]; instanceCount != nil) {
            _instanceCounts[mainComponentID] = @(instanceCount.unsignedIntegerValue + 1);
          } else {
            _instanceCounts[mainComponentID] = @1;
          }
          [componentsWithDifferentInstanceCount addObject:updatedPatch.prototype];
        }
      }
    }

    // Decrement
    for (const DEPatchInstance *const deletedModel in patchGraphDiff.deletedPatchInstances) {
      NSString *const deletedInstancePrototype = deletedModel.prototype;
      if (const DEIdentifier componentID = ([updatedComposition documentComponentWithPrototype:deletedInstancePrototype]
                                              ?: diff.deletedComponents[deletedInstancePrototype])
                                             .identifier) {
        if (const NSNumber *const instanceCount = _instanceCounts[componentID]; instanceCount != nil) {
          const NSUInteger previousInstanceCount = instanceCount.unsignedIntegerValue;
          if (previousInstanceCount) {
            _instanceCounts[componentID] = @(previousInstanceCount - 1);
            [componentsWithDifferentInstanceCount addObject:deletedInstancePrototype];
          } else {
            DEReportWarning(@"Removing count for instance of component (%@), but count was already zero.",
                            deletedInstancePrototype);
          }
        } else {
          DEReportWarning(@"Removing count for instance of component (%@), but count was not defined.",
                          deletedInstancePrototype);
        }
      }
    }
  }

  // If we are in the root, then also reload data when necessary.
  if ([updatedComposition isRoot:self.editor.currentContainer.identifier]) {
    if (diff.insertedComponents.count || diff.updatedComponents.count || diff.deletedComponents.count) {
      // If any components were added, removed, or updated, then just reload everything.
      [_outlineView reloadData];
    } else if (componentsWithDifferentInstanceCount.count) {
      // Otherwise, only reload rows where the instance count changed.
      for (NSString *prototype in componentsWithDifferentInstanceCount) {
        [_outlineView reloadItem:[DEComponentOutlineViewItem itemWithPrototype:prototype]];
      }
    }
  }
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

@end
