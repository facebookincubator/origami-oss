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

#import "DEDeviceBuilderWindowController.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DiamondPreferences/DEPreferences.h>
#import <EditorLib/DEToolbarDisplayMode.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <Utils/DESafeAccess.h>

#import "DECustomDeviceDraft.h"
#import "DECustomDeviceStore.h"
#import "DEDeviceBuilderCanvasView.h"
#import "DEDeviceBuilderFileController.h"
#import "DEDeviceBuilderFramePlacement.h"
#import "DEDeviceBuilderInspectorViewController.h"
#import "DEDeviceBuilderPreviewView.h"

#include <algorithm>
#include <cmath>

NS_ASSUME_NONNULL_BEGIN

static NSString *const kDEDeviceCellIdentifier = @"DEDeviceBuilderDeviceCell";
static const NSTimeInterval kDECoalesceInterval = 1.0;

typedef NS_ENUM(NSInteger, DEBuilderMode) {
  DEBuilderModeLayout = 0,
  DEBuilderModePreview,
};

static NSArray<NSArray *> *DEDeviceKinds()
{
  return @[
    @[ NSLocalizedString(@"Phone", @"Kind of device to make"), @(DECustomDeviceKindPhone), @"iphone" ],
    @[ NSLocalizedString(@"Tablet", @"Kind of device to make"), @(DECustomDeviceKindTablet), @"ipad" ],
    @[ NSLocalizedString(@"Watch", @"Kind of device to make"), @(DECustomDeviceKindWatch), @"applewatch" ],
    @[ NSLocalizedString(@"Computer", @"Kind of device to make"), @(DECustomDeviceKindComputer), @"laptopcomputer" ],
    @[ NSLocalizedString(@"TV", @"Kind of device to make"), @(DECustomDeviceKindTV), @"tv" ],
  ];
}

static NSArray *_Nullable DEKindForType(NSString *_Nullable type)
{
  for (NSArray *kind in DEDeviceKinds()) {
    if (type && [kind[0] caseInsensitiveCompare:type] == NSOrderedSame) {
      return kind;
    }
  }
  return nil;
}

static NSImage *_Nullable DESymbol(NSString *name, NSString *description)
{
  return [NSImage imageWithSystemSymbolName:name accessibilityDescription:description];
}

/// A toolbar button that stays on while its option is, on at first.
static NSButton *DEToolbarToggle(NSString *symbol, NSString *toolTip, id target, SEL action)
{
  NSButton *button = [NSButton buttonWithImage:DESymbol(symbol, toolTip) ?: [NSImage new] target:target action:action];
  button.buttonType = NSButtonTypePushOnPushOff;
  button.bezelStyle = NSBezelStyleTexturedRounded;
  button.state = NSControlStateValueOn;
  button.toolTip = toolTip;
  return button;
}

static NSToolbarItemIdentifier const kDEBuilderItemMode = @"DEDeviceBuilder.Mode";
static NSToolbarItemIdentifier const kDEBuilderItemSafeArea = @"DEDeviceBuilder.SafeArea";
static NSToolbarItemIdentifier const kDEBuilderItemOrientation = @"DEDeviceBuilder.Orientation";
static NSToolbarItemIdentifier const kDEBuilderItemOverlay = @"DEDeviceBuilder.Overlay";
static NSToolbarItemIdentifier const kDEBuilderItemZoom = @"DEDeviceBuilder.Zoom";
static NSToolbarItemIdentifier const kDEBuilderItemColor = @"DEDeviceBuilder.Color";
static NSToolbarItemIdentifier const kDEBuilderItemRotate = @"DEDeviceBuilder.Rotate";
static NSToolbarItemIdentifier const kDEBuilderItemHands = @"DEDeviceBuilder.Hands";
static NSToolbarItemIdentifier const kDEBuilderItemInspectorSeparator = @"DEDeviceBuilder.InspectorSeparator";

/// The separator over the inspector's divider, as the editor window's toolbar has.
static NSToolbarItemIdentifier DEInspectorSeparatorIdentifier()
{
  if (@available(macOS 14.0, *)) {
    return NSToolbarInspectorTrackingSeparatorItemIdentifier;
  }
  return kDEBuilderItemInspectorSeparator;
}

static NSViewController *DEViewControllerWithView(NSView *view)
{
  NSViewController *controller = [NSViewController new];
  controller.view = view;
  return controller;
}

/// A small borderless button under the device list. One with a menu shows it when clicked.
static NSButton *DEListButton(NSString *symbol, NSString *label, id target, SEL action)
{
  NSButton *button = [NSButton buttonWithImage:DESymbol(symbol, label) ?: [NSImage new] target:target action:action];
  button.bordered = NO;
  button.imagePosition = NSImageOnly;
  button.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
  button.toolTip = label;
  [button.widthAnchor constraintEqualToConstant:26].active = YES;
  [button.heightAnchor constraintEqualToConstant:22].active = YES;
  return button;
}

static NSString *DEScreenSummary(DEDeviceInfo *device)
{
  const CGSize size = device.defaultScreenSize;
  return [NSString stringWithFormat:@"%@ × %@ pt @%@x",
                                    [DEDeviceInfo stringForScale:size.width],
                                    [DEDeviceInfo stringForScale:size.height],
                                    [DEDeviceInfo stringForScale:device.screenScale]];
}

/// A tile on the start page: a symbol centered over its label. NSButton's own image-above layout puts symbols of
/// different shapes at different heights, so the tile lays out its own.
@interface DEDeviceBuilderKindTile : NSButton
- (instancetype)initWithTitle:(NSString *)title symbol:(nullable NSImage *)symbol target:(id)target action:(SEL)action;
@end

@implementation DEDeviceBuilderKindTile

- (instancetype)initWithTitle:(NSString *)title symbol:(nullable NSImage *)symbol target:(id)target action:(SEL)action
{
  self = [super initWithFrame:NSMakeRect(0, 0, 96, 100)];
  if (!self) {
    return nil;
  }
  self.bezelStyle = NSBezelStyleRegularSquare;
  self.title = @"";
  self.target = target;
  self.action = action;
  self.accessibilityLabel = title;

  NSImageView *icon = [NSImageView imageViewWithImage:symbol ?: [NSImage new]];
  icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:28 weight:NSFontWeightLight];
  icon.contentTintColor = [NSColor labelColor];
  // A box the size of the largest symbol, so every tile's label sits at the same height.
  [icon.widthAnchor constraintEqualToConstant:44].active = YES;
  [icon.heightAnchor constraintEqualToConstant:36].active = YES;
  icon.imageScaling = NSImageScaleNone;

  NSTextField *label = [NSTextField labelWithString:title];
  label.alignment = NSTextAlignmentCenter;

  NSStackView *stack = [NSStackView stackViewWithViews:@[ icon, label ]];
  stack.orientation = NSUserInterfaceLayoutOrientationVertical;
  stack.alignment = NSLayoutAttributeCenterX;
  stack.spacing = 10;
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  [self addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[
    [self.widthAnchor constraintEqualToConstant:96],
    [self.heightAnchor constraintEqualToConstant:100],
    [stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
    [stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
  ]];
  return self;
}

- (nullable NSView *)hitTest:(NSPoint)point
{
  // Clicks on the symbol or the label press the tile.
  return NSPointInRect([self convertPoint:point fromView:self.superview], self.bounds) ? self : nil;
}

@end

@interface DEDeviceBuilderWindowController () <NSWindowDelegate,
                                               NSTableViewDataSource,
                                               NSTableViewDelegate,
                                               NSMenuItemValidation,
                                               DEDeviceBuilderCanvasViewDelegate,
                                               DEDeviceBuilderPreviewViewDelegate,
                                               DEDeviceBuilderInspectorDelegate,
                                               DEDeviceLibraryObserver,
                                               DEPreferencesObserver,
                                               NSToolbarDelegate>
- (void)_showListButtonMenu:(NSButton *)sender;
@end

@implementation DEDeviceBuilderWindowController {
  DECustomDeviceStore *_store;
  NSUndoManager *_undoManager;
  // A drag, or a burst of edits to one field, is one undo step.
  BOOL _changingContinuously;
  BOOL _recordedDrag;
  NSString *_Nullable _coalesceKey;
  NSTimeInterval _coalesceTime;
  DEDeviceBuilderFileController *_files;
  NSUInteger _fileRequest;

  DECustomDeviceDraft *_Nullable _draft;
  /// The draft as it was saved, or created: what "unsaved changes" compare with.
  NSDictionary<NSString *, id> *_Nullable _baselineInfo;
  /// Counts edits and saves, so a device that finishes loading after either doesn't replace the draft.
  NSUInteger _revision;
  // Worked out once per change, for the views that show them.
  NSArray<DECustomDeviceIssue *> *_issues;
  BOOL _dirty;
  BOOL _isNew;
  NSString *_Nullable _selectedColorName;
  NSArray<DEDeviceInfo *> *_devices;

  BOOL _changingSelection;
  /// Whether the canvas shows the safe area of the orientation other than the default.
  BOOL _editingOtherOrientation;
  DEBuilderMode _mode;

  NSCache<NSString *, NSImage *> *_images;

  NSTableView *_tableView;
  NSButton *_removeButton;
  NSButton *_actionButton;

  NSView *_editorArea;
  NSView *_startPage;
  NSView *_canvasPane;
  DEDeviceBuilderCanvasView *_canvas;
  DEDeviceBuilderPreviewView *_preview;
  DEDeviceBuilderInspectorViewController *_inspector;
  NSSplitViewController *_splitViewController;

  NSSegmentedControl *_modeControl;
  NSStackView *_zoomTools;
  NSSegmentedControl *_orientationControl;
  NSButton *_overlayToggle;
  NSButton *_safeAreaToggle;
  NSTextField *_zoomLabel;
  NSPopUpButton *_previewColorPopUp;
  NSButton *_rotateButton;
  NSButton *_handsToggle;

  NSTextField *_statusLabel;
  NSButton *_revertButton;
  NSButton *_useButton;
  NSButton *_saveButton;
}

+ (instancetype)sharedController
{
  static DEDeviceBuilderWindowController *shared;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    shared = [[DEDeviceBuilderWindowController alloc]
      initWithStore:[[DECustomDeviceStore alloc] initWithLibrary:[DEDeviceLibrary sharedLibrary]]];
  });
  return shared;
}

- (instancetype)initWithStore:(DECustomDeviceStore *)store
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect:NSMakeRect(0, 0, 1240, 780)
              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
              NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                backing:NSBackingStoreBuffered
                  defer:YES];
  window.title = NSLocalizedString(@"Device Builder", @"Window title");
  window.minSize = NSMakeSize(980, 560);
  window.releasedWhenClosed = NO;
  window.titlebarAppearsTransparent = NO;
  window.tabbingMode = NSWindowTabbingModeDisallowed;
  self = [super initWithWindow:window];
  if (!self) {
    return nil;
  }
  _store = store;
  _files = [DEDeviceBuilderFileController new];
  _undoManager = [NSUndoManager new];
  _images = [NSCache new];
  _devices = @[];
  window.delegate = self;
  [self _buildWindow];
  // A toolbar joined to the title bar, as the editor window's.
  window.toolbarStyle = NSWindowToolbarStyleUnified;
  window.toolbar = [self _buildToolbar];
  [window center];
  window.frameAutosaveName = @"DEDeviceBuilderWindow";
  [_store.library addObserver:self];
  [[DEPreferencesObservationManager sharedInstance] addObserver:self];
  [self _updateBackgroundColor];
  [self _reloadDevices];
  [self _showDraft:nil isNew:NO];
  return self;
}

- (void)dealloc
{
  [_store.library removeObserver:self];
  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];
}

#pragma mark - DEPreferencesObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[ kDEPreferenceViewerBackgroundColor, kDEPreferenceToolbarDisplayMode ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  if ([preference isEqualToString:kDEPreferenceViewerBackgroundColor]) {
    [self _updateBackgroundColor];
  } else if ([preference isEqualToString:kDEPreferenceToolbarDisplayMode]) {
    self.window.toolbar.displayMode = toolbarDisplayModeToNS(DEPreferences.toolbarDisplayMode);
  }
}

/// View > Toolbar View Style, as in the editor window.
- (IBAction)changeToolbarIconStyle:(id)sender
{
  NSMenuItem *menuItem = [sender isKindOfClass:NSMenuItem.class] ? sender : nil;
  if (menuItem.tag != DEToolbarDisplayModeIconAndLabel && menuItem.tag != DEToolbarDisplayModeIconOnly) {
    return;
  }
  DEPreferences.toolbarDisplayMode = (DEToolbarDisplayMode)menuItem.tag;
  self.window.toolbar.displayMode = toolbarDisplayModeToNS(DEPreferences.toolbarDisplayMode);
}

- (void)_updateBackgroundColor
{
  // The device sits on the viewer window's wash color, in Layout as in Preview.
  NSColor *color = DEPreferences.viewerBackgroundColor ?: NSColor.whiteColor;
  _canvas.backgroundColor = color;
  _preview.backgroundColor = color;
}

#pragma mark - Building the window

- (void)_buildWindow
{
  NSView *content = self.window.contentView;

  // Sidebar: the user's devices.
  _tableView = [NSTableView new];
  _tableView.headerView = nil;
  _tableView.rowHeight = 40;
  _tableView.style = NSTableViewStyleSourceList;
  _tableView.dataSource = self;
  _tableView.delegate = self;
  _tableView.allowsEmptySelection = YES;
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"device"];
  column.resizingMask = NSTableColumnAutoresizingMask;
  [_tableView addTableColumn:column];
  _tableView.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;

  NSScrollView *listScroll = [NSScrollView new];
  listScroll.documentView = _tableView;
  listScroll.hasVerticalScroller = YES;
  listScroll.drawsBackground = NO;
  listScroll.translatesAutoresizingMaskIntoConstraints = NO;

  NSTextField *listTitle = [NSTextField labelWithString:NSLocalizedString(@"My Devices", @"Device builder sidebar")];
  listTitle.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
  listTitle.textColor = [NSColor secondaryLabelColor];
  listTitle.translatesAutoresizingMaskIntoConstraints = NO;

  // Alike, as in the Finder's and System Settings' lists: + and ⋯ open menus, − deletes.
  NSButton *addButton =
    DEListButton(@"plus", NSLocalizedString(@"Make or import a device", nil), self, @selector(_showListButtonMenu:));
  addButton.menu = [self _newDeviceMenu];
  _removeButton = DEListButton(@"minus", NSLocalizedString(@"Delete the device", nil), self, @selector(_deleteDevice:));
  _actionButton =
    DEListButton(@"ellipsis.circle", NSLocalizedString(@"Device actions", nil), self, @selector(_showListButtonMenu:));
  _actionButton.menu = [self _deviceActionsMenu];

  NSStackView *listButtons = [NSStackView stackViewWithViews:@[ addButton, _removeButton, _actionButton ]];
  listButtons.spacing = 0;
  listButtons.translatesAutoresizingMaskIntoConstraints = NO;

  NSBox *listDivider = [NSBox new];
  listDivider.boxType = NSBoxSeparator;
  listDivider.translatesAutoresizingMaskIntoConstraints = NO;

  // The split view's sidebar item gives it the sidebar's material.
  NSView *sidebar = [NSView new];
  [sidebar addSubview:listTitle];
  [sidebar addSubview:listScroll];
  [sidebar addSubview:listButtons];
  [sidebar addSubview:listDivider];
  NSLayoutGuide *safe = sidebar.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [listTitle.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
    [listTitle.leadingAnchor constraintEqualToAnchor:sidebar.leadingAnchor constant:18],
    [listScroll.topAnchor constraintEqualToAnchor:listTitle.bottomAnchor constant:4],
    [listScroll.leadingAnchor constraintEqualToAnchor:sidebar.leadingAnchor],
    [listScroll.trailingAnchor constraintEqualToAnchor:sidebar.trailingAnchor],
    [listScroll.bottomAnchor constraintEqualToAnchor:listDivider.topAnchor],
    [listDivider.leadingAnchor constraintEqualToAnchor:sidebar.leadingAnchor],
    [listDivider.trailingAnchor constraintEqualToAnchor:sidebar.trailingAnchor],
    [listDivider.bottomAnchor constraintEqualToAnchor:listButtons.topAnchor constant:-4],
    [listButtons.leadingAnchor constraintEqualToAnchor:sidebar.leadingAnchor constant:6],
    [listButtons.bottomAnchor constraintEqualToAnchor:sidebar.bottomAnchor constant:-4],
  ]];

  // Editor: the canvas or the preview, with a bar of tools over it and the start page in its place when there is
  // nothing to edit.
  _canvas = [[DEDeviceBuilderCanvasView alloc] initWithFrame:NSMakeRect(0, 0, 600, 600)];
  _canvas.delegate = self;
  _canvas.showsSafeArea = YES;
  _canvas.showsOverlay = YES;
  _preview = [[DEDeviceBuilderPreviewView alloc] initWithFrame:NSMakeRect(0, 0, 600, 600)];
  _preview.delegate = self;
  _preview.hidden = YES;

  [self _buildToolbarControls];
  NSView *bottomBar = [self _buildBottomBar];

  _canvasPane = [NSView new];
  for (NSView *view in @[ _canvas, _preview, bottomBar ]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [_canvasPane addSubview:view];
  }
  [NSLayoutConstraint activateConstraints:@[
    [bottomBar.leadingAnchor constraintEqualToAnchor:_canvasPane.leadingAnchor],
    [bottomBar.trailingAnchor constraintEqualToAnchor:_canvasPane.trailingAnchor],
    [bottomBar.bottomAnchor constraintEqualToAnchor:_canvasPane.bottomAnchor],
    [bottomBar.heightAnchor constraintEqualToConstant:44],
  ]];
  for (NSView *view in @[ _canvas, _preview ]) {
    [NSLayoutConstraint activateConstraints:@[
      [view.topAnchor constraintEqualToAnchor:_canvasPane.safeAreaLayoutGuide.topAnchor],
      [view.leadingAnchor constraintEqualToAnchor:_canvasPane.leadingAnchor],
      [view.trailingAnchor constraintEqualToAnchor:_canvasPane.trailingAnchor],
      [view.bottomAnchor constraintEqualToAnchor:bottomBar.topAnchor],
    ]];
  }

  _startPage = [self _buildStartPage];
  _editorArea = [NSView new];
  for (NSView *view in @[ _canvasPane, _startPage ]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [_editorArea addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
      [view.topAnchor constraintEqualToAnchor:_editorArea.topAnchor],
      [view.leadingAnchor constraintEqualToAnchor:_editorArea.leadingAnchor],
      [view.trailingAnchor constraintEqualToAnchor:_editorArea.trailingAnchor],
      [view.bottomAnchor constraintEqualToAnchor:_editorArea.bottomAnchor],
    ]];
  }

  // Inspector.
  _inspector = [DEDeviceBuilderInspectorViewController new];
  _inspector.delegate = self;
  _inspector.screenPresets = [self _screenPresets];
  NSView *inspectorView = _inspector.view;
  NSView *inspectorPane = [NSView new];
  inspectorView.translatesAutoresizingMaskIntoConstraints = NO;
  [inspectorPane addSubview:inspectorView];
  [NSLayoutConstraint activateConstraints:@[
    [inspectorView.topAnchor constraintEqualToAnchor:inspectorPane.safeAreaLayoutGuide.topAnchor],
    [inspectorView.leadingAnchor constraintEqualToAnchor:inspectorPane.leadingAnchor],
    [inspectorView.trailingAnchor constraintEqualToAnchor:inspectorPane.trailingAnchor],
    [inspectorView.bottomAnchor constraintEqualToAnchor:inspectorPane.bottomAnchor],
  ]];

  // A sidebar, the editor and an inspector, as the editor window's split view controller has them, so the toolbar
  // and the title bar treat them as such.
  NSSplitViewItem *sidebarItem = [NSSplitViewItem sidebarWithViewController:DEViewControllerWithView(sidebar)];
  sidebarItem.minimumThickness = 180;
  sidebarItem.maximumThickness = 320;
  sidebarItem.canCollapse = NO;
  sidebarItem.holdingPriority = NSLayoutPriorityDefaultLow + 10;

  NSSplitViewItem *editorItem = [NSSplitViewItem splitViewItemWithViewController:DEViewControllerWithView(_editorArea)];
  editorItem.minimumThickness = 380;
  editorItem.canCollapse = NO;
  editorItem.holdingPriority = NSLayoutPriorityDefaultLow - 10;

  NSViewController *inspectorController = DEViewControllerWithView(inspectorPane);
  NSSplitViewItem *inspectorItem;
  if (@available(macOS 14.0, *)) {
    inspectorItem = [NSSplitViewItem inspectorWithViewController:inspectorController];
    inspectorItem.allowsFullHeightLayout = YES;
  } else {
    inspectorItem = [NSSplitViewItem splitViewItemWithViewController:inspectorController];
  }
  // Wide enough for four fields of a safe area side by side, with a scroll bar beside them.
  inspectorItem.minimumThickness = 350;
  inspectorItem.maximumThickness = 480;
  inspectorItem.canCollapse = NO;
  inspectorItem.holdingPriority = NSLayoutPriorityDefaultLow + 10;

  _splitViewController = [NSSplitViewController new];
  _splitViewController.splitView.autosaveName = @"DEDeviceBuilderSplitView";
  _splitViewController.splitViewItems = @[ sidebarItem, editorItem, inspectorItem ];
  _splitViewController.view.frame = content.bounds;
  self.window.contentViewController = _splitViewController;
  // Roomier than the least widths, until people move the dividers and the split view remembers where.
  if (![NSUserDefaults.standardUserDefaults objectForKey:@"NSSplitView Subview Frames DEDeviceBuilderSplitView"]) {
    NSSplitView *splitView = _splitViewController.splitView;
    [splitView layoutSubtreeIfNeeded];
    [splitView setPosition:220 ofDividerAtIndex:0];
    [splitView setPosition:splitView.bounds.size.width - 360 ofDividerAtIndex:1];
  }
}

/// The controls the toolbar's items show.
- (void)_buildToolbarControls
{
  _modeControl = [NSSegmentedControl
    segmentedControlWithLabels:@[ NSLocalizedString(@"Layout", nil), NSLocalizedString(@"Preview", nil) ]
                  trackingMode:NSSegmentSwitchTrackingSelectOne
                        target:self
                        action:@selector(_modeChanged:)];
  _modeControl.selectedSegment = DEBuilderModeLayout;
  [_modeControl setToolTip:NSLocalizedString(@"Line the screen up with the frame", nil) forSegment:0];
  [_modeControl setToolTip:NSLocalizedString(@"See the device in the viewer, as documents will", nil) forSegment:1];

  _safeAreaToggle = DEToolbarToggle(
    @"rectangle.inset.filled", NSLocalizedString(@"Show the safe area", nil), self, @selector(_safeAreaToggled:));

  // Layout tools.
  _orientationControl = [NSSegmentedControl segmentedControlWithImages:@[
    DESymbol(@"rectangle.portrait", NSLocalizedString(@"Default orientation", nil)),
    DESymbol(@"rectangle", NSLocalizedString(@"Other orientation", nil)),
  ]
                                                          trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                target:self
                                                                action:@selector(_orientationChanged:)];
  _orientationControl.selectedSegment = 0;

  _overlayToggle = DEToolbarToggle(@"square.2.layers.3d.top.filled",
                                   NSLocalizedString(@"Draw the image that goes over the screen", nil),
                                   self,
                                   @selector(_overlayToggled:));

  _zoomLabel = [NSTextField labelWithString:@"100%"];
  _zoomLabel.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
  _zoomLabel.textColor = [NSColor secondaryLabelColor];
  _zoomLabel.alignment = NSTextAlignmentRight;
  [_zoomLabel.widthAnchor constraintEqualToConstant:40].active = YES;

  NSSegmentedControl *zoomControl = [NSSegmentedControl segmentedControlWithImages:@[
    DESymbol(@"minus.magnifyingglass", NSLocalizedString(@"Zoom Out", nil)),
    DESymbol(@"arrow.up.left.and.down.right.magnifyingglass", NSLocalizedString(@"Zoom to Fit", nil)),
    DESymbol(@"plus.magnifyingglass", NSLocalizedString(@"Zoom In", nil)),
  ]
                                                                      trackingMode:NSSegmentSwitchTrackingMomentary
                                                                            target:self
                                                                            action:@selector(_zoomClicked:)];
  [zoomControl setToolTip:NSLocalizedString(@"Zoom Out (⌘-)", nil) forSegment:0];
  [zoomControl setToolTip:NSLocalizedString(@"Zoom to Fit", nil) forSegment:1];
  [zoomControl setToolTip:NSLocalizedString(@"Zoom In (⌘+)", nil) forSegment:2];
  _zoomTools = [NSStackView stackViewWithViews:@[ _zoomLabel, zoomControl ]];
  _zoomTools.spacing = 6;

  // Preview tools.
  _previewColorPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
  _previewColorPopUp.bezelStyle = NSBezelStyleTexturedRounded;
  _previewColorPopUp.target = self;
  _previewColorPopUp.action = @selector(_previewColorChanged:);
  _previewColorPopUp.toolTip = NSLocalizedString(@"Color frame", @"Device builder: the color frame Preview shows");

  _rotateButton = [NSButton buttonWithImage:DESymbol(@"rotate.left", NSLocalizedString(@"Rotate", nil))
                                     target:self
                                     action:@selector(_rotatePreview:)];
  _rotateButton.bezelStyle = NSBezelStyleTexturedRounded;
  _rotateButton.toolTip = NSLocalizedString(@"Rotate to the next supported orientation", nil);

  _handsToggle = DEToolbarToggle(
    @"hand.raised",
    NSLocalizedString(
      @"Show hands, as the viewer does in the default orientation. Drag them to move them, or their corner to resize them.",
      nil),
    self,
    @selector(_handsToggled:));
}

- (NSToolbar *)_buildToolbar
{
  NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"DEDeviceBuilderToolbar"];
  toolbar.delegate = self;
  toolbar.allowsUserCustomization = NO;
  toolbar.displayMode = toolbarDisplayModeToNS(DEPreferences.toolbarDisplayMode);
  return toolbar;
}

/// The items for what is showing. Over the editor: the mode's tools, against the inspector. Over the inspector, where
/// the editor window has its inspector button: the switch between Layout and Preview, so it stays put as the tools
/// change. Without a device, only the separators over the dividers.
- (NSArray<NSToolbarItemIdentifier> *)_toolbarItemIdentifiers
{
  NSMutableArray<NSToolbarItemIdentifier> *items =
    [NSMutableArray arrayWithObject:NSToolbarSidebarTrackingSeparatorItemIdentifier];
  if (_draft) {
    [items addObjectsFromArray:@[ NSToolbarFlexibleSpaceItemIdentifier, kDEBuilderItemSafeArea ]];
    if (_mode == DEBuilderModePreview) {
      if (_draft.variants.count > 1) {
        [items addObject:kDEBuilderItemColor];
      }
      [items addObjectsFromArray:@[ kDEBuilderItemRotate, kDEBuilderItemHands ]];
    } else {
      [items addObjectsFromArray:@[ kDEBuilderItemOrientation, kDEBuilderItemOverlay, kDEBuilderItemZoom ]];
    }
  }
  [items addObject:DEInspectorSeparatorIdentifier()];
  if (_draft) {
    [items addObjectsFromArray:@[ NSToolbarFlexibleSpaceItemIdentifier, kDEBuilderItemMode ]];
  }
  return items;
}

- (void)_updateToolbarItems
{
  NSToolbar *toolbar = self.window.toolbar;
  NSArray<NSToolbarItemIdentifier> *wanted = [self _toolbarItemIdentifiers];
  // Keep the items in place that stay, so they do not move: take away the ones not wanted further on, and put the
  // missing ones in.
  NSUInteger i = 0;
  while (i < wanted.count || i < toolbar.items.count) {
    NSToolbarItemIdentifier have = i < toolbar.items.count ? toolbar.items[i].itemIdentifier : nil;
    NSToolbarItemIdentifier want = i < wanted.count ? wanted[i] : nil;
    if (have && want && [have isEqualToString:want]) {
      i++;
    } else if (have && (!want || ![[wanted subarrayWithRange:NSMakeRange(i, wanted.count - i)] containsObject:have])) {
      [toolbar removeItemAtIndex:(NSInteger)i];
    } else {
      [toolbar insertItemWithItemIdentifier:want atIndex:(NSInteger)i];
      i++;
    }
  }
}

#pragma mark - NSToolbarDelegate

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  return [self _toolbarItemIdentifiers];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  return @[
    NSToolbarSidebarTrackingSeparatorItemIdentifier,
    kDEBuilderItemMode,
    NSToolbarFlexibleSpaceItemIdentifier,
    kDEBuilderItemSafeArea,
    kDEBuilderItemOrientation,
    kDEBuilderItemOverlay,
    kDEBuilderItemZoom,
    kDEBuilderItemColor,
    kDEBuilderItemRotate,
    kDEBuilderItemHands,
    DEInspectorSeparatorIdentifier(),
  ];
}

- (nullable NSToolbarItem *)toolbar:(NSToolbar *)toolbar
              itemForItemIdentifier:(NSToolbarItemIdentifier)identifier
          willBeInsertedIntoToolbar:(BOOL)flag
{
  // Before macOS 14 the inspector's separator follows the divider itself; AppKit makes the sidebar's.
  if ([identifier isEqualToString:kDEBuilderItemInspectorSeparator]) {
    return [NSTrackingSeparatorToolbarItem trackingSeparatorToolbarItemWithIdentifier:identifier
                                                                            splitView:_splitViewController.splitView
                                                                         dividerIndex:1];
  }
  NSArray *const viewAndLabel = @{
    kDEBuilderItemMode : @[ _modeControl, NSLocalizedString(@"View", @"Device builder toolbar: Layout or Preview") ],
    kDEBuilderItemSafeArea : @[ _safeAreaToggle, NSLocalizedString(@"Safe Area", @"Device builder toolbar") ],
    kDEBuilderItemOrientation : @[ _orientationControl, NSLocalizedString(@"Orientation", @"Device builder toolbar") ],
    kDEBuilderItemOverlay : @[ _overlayToggle, NSLocalizedString(@"Overlay", @"Device builder toolbar") ],
    kDEBuilderItemZoom : @[ _zoomTools, NSLocalizedString(@"Zoom", @"Device builder toolbar") ],
    kDEBuilderItemColor : @[ _previewColorPopUp, NSLocalizedString(@"Color Frame", @"Device builder toolbar") ],
    kDEBuilderItemRotate : @[ _rotateButton, NSLocalizedString(@"Rotate", @"Device builder toolbar") ],
    kDEBuilderItemHands : @[ _handsToggle, NSLocalizedString(@"Hands", @"Device builder toolbar") ],
  }[identifier];
  NSView *view = viewAndLabel.firstObject;
  NSString *label = viewAndLabel.lastObject;
  if (!view) {
    return nil;
  }
  NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
  item.view = view;
  item.label = label;
  item.paletteLabel = label;
  item.toolTip = view.toolTip;
  return item;
}

- (NSView *)_buildBottomBar
{
  _statusLabel = [NSTextField labelWithString:@""];
  _statusLabel.font = [NSFont systemFontOfSize:11];
  _statusLabel.textColor = [NSColor secondaryLabelColor];
  _statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
  [_statusLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                         forOrientation:NSLayoutConstraintOrientationHorizontal];

  _revertButton = [NSButton buttonWithTitle:NSLocalizedString(@"Revert", nil) target:self action:@selector(revert:)];
  _revertButton.toolTip = NSLocalizedString(@"Go back to the saved device", nil);
  _useButton = [NSButton buttonWithTitle:NSLocalizedString(@"Use in Document", nil)
                                  target:self
                                  action:@selector(_useInDocument:)];
  _useButton.toolTip = NSLocalizedString(@"Save, and show the document that opened the builder on this device", nil);
  _saveButton = [NSButton buttonWithTitle:NSLocalizedString(@"Save", nil) target:self action:@selector(saveDocument:)];
  _saveButton.keyEquivalent = @"s";
  _saveButton.keyEquivalentModifierMask = NSEventModifierFlagCommand;
  _saveButton.toolTip = NSLocalizedString(@"Save the device (⌘S)", nil);
  _saveButton.bezelColor = [NSColor controlAccentColor];

  NSStackView *row = [NSStackView stackViewWithViews:@[ _statusLabel, _revertButton, _useButton, _saveButton ]];
  row.spacing = 8;
  row.edgeInsets = NSEdgeInsetsMake(0, 14, 0, 14);
  row.translatesAutoresizingMaskIntoConstraints = NO;

  NSVisualEffectView *bar = [NSVisualEffectView new];
  bar.material = NSVisualEffectMaterialHeaderView;
  bar.blendingMode = NSVisualEffectBlendingModeWithinWindow;
  [bar addSubview:row];
  NSBox *line = [NSBox new];
  line.boxType = NSBoxSeparator;
  line.translatesAutoresizingMaskIntoConstraints = NO;
  [bar addSubview:line];
  [NSLayoutConstraint activateConstraints:@[
    [row.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
    [row.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
    [row.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
    [line.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
    [line.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
    [line.topAnchor constraintEqualToAnchor:bar.topAnchor],
  ]];
  return bar;
}

- (NSView *)_buildStartPage
{
  NSTextField *title = [NSTextField labelWithString:NSLocalizedString(@"Make a Device", @"Device builder start page")];
  title.font = [NSFont systemFontOfSize:22 weight:NSFontWeightSemibold];
  NSTextField *subtitle = [NSTextField
    wrappingLabelWithString:NSLocalizedString(
                              @"Start with a kind of device and add a picture of it, start from one of Origami's "
                              @"devices, or open a .origamidevice file.",
                              nil)];
  subtitle.textColor = [NSColor secondaryLabelColor];
  subtitle.alignment = NSTextAlignmentCenter;
  [subtitle.widthAnchor constraintLessThanOrEqualToConstant:420].active = YES;

  NSStackView *kinds = [NSStackView new];
  kinds.spacing = 12;
  for (NSArray *kind in DEDeviceKinds()) {
    DEDeviceBuilderKindTile *tile = [[DEDeviceBuilderKindTile alloc] initWithTitle:kind[0]
                                                                            symbol:DESymbol(kind[2], kind[0])
                                                                            target:self
                                                                            action:@selector(_newDeviceOfKind:)];
    tile.tag = [kind[1] integerValue];
    [kinds addArrangedSubview:tile];
  }

  NSPopUpButton *templatePopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
  NSMenu *templateMenu = [self _templateMenu];
  [templateMenu insertItemWithTitle:NSLocalizedString(@"Start From an Origami Device", nil)
                             action:nil
                      keyEquivalent:@""
                            atIndex:0];
  templatePopUp.menu = templateMenu;

  NSButton *import = [NSButton buttonWithTitle:NSLocalizedString(@"Open a Device File…", nil)
                                        target:self
                                        action:@selector(_importDevice:)];

  NSStackView *others = [NSStackView stackViewWithViews:@[ templatePopUp, import ]];
  others.spacing = 12;

  NSStackView *stack = [NSStackView stackViewWithViews:@[ title, subtitle, kinds, others ]];
  stack.orientation = NSUserInterfaceLayoutOrientationVertical;
  stack.spacing = 18;
  [stack setCustomSpacing:8 afterView:title];
  [stack setCustomSpacing:28 afterView:subtitle];
  stack.translatesAutoresizingMaskIntoConstraints = NO;

  NSView *page = [NSView new];
  [page addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[
    [stack.centerXAnchor constraintEqualToAnchor:page.centerXAnchor],
    [stack.centerYAnchor constraintEqualToAnchor:page.centerYAnchor],
    [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:page.leadingAnchor constant:20],
  ]];
  return page;
}

#pragma mark - Menus

- (NSArray<DEDeviceInfo *> *)_screenPresets
{
  return [[_store.library.devices
    filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(DEDeviceInfo *device, id bindings) {
      return ![self->_store.library isUserDevice:device] && !device.viewerWindowNative && device.screenSize.width > 0;
    }]] copy];
}

- (NSMenu *)_templateMenu
{
  NSMenu *menu = [NSMenu new];
  NSMutableDictionary<NSString *, NSMenu *> *groups = [NSMutableDictionary dictionary];
  for (DEDeviceInfo *device in _store.templateDevices) {
    NSString *type = device.type.length ? device.type.lowercaseString : @"other";
    NSMenu *group = groups[type];
    if (!group) {
      NSString *title = DEKindForType(type)[0] ?: type.capitalizedString;
      group = [[NSMenu alloc] initWithTitle:title];
      groups[type] = group;
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
      item.submenu = group;
      [menu addItem:item];
    }
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:device.displayName ?: device.key ?: @""
                                                  action:@selector(_newDeviceFromTemplate:)
                                           keyEquivalent:@""];
    item.target = self;
    item.representedObject = device;
    item.toolTip = device.toolTip;
    [group addItem:item];
  }
  return menu;
}

- (NSMenu *)_newDeviceMenu
{
  NSMenu *menu = [NSMenu new];
  for (NSArray *kind in DEDeviceKinds()) {
    NSMenuItem *item = [[NSMenuItem alloc]
      initWithTitle:[NSString stringWithFormat:NSLocalizedString(@"New %@", @"Menu item: New Phone"), kind[0]]
             action:@selector(_newDeviceOfKind:)
      keyEquivalent:@""];
    item.target = self;
    item.tag = [kind[1] integerValue];
    item.image = DESymbol(kind[2], kind[0]);
    [menu addItem:item];
  }
  [menu addItem:[NSMenuItem separatorItem]];
  NSMenuItem *templates = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"New From Origami Device", nil)
                                                     action:nil
                                              keyEquivalent:@""];
  templates.submenu = [self _templateMenu];
  [menu addItem:templates];
  [menu addItem:[NSMenuItem separatorItem]];
  NSMenuItem *import = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Open Device File…", nil)
                                                  action:@selector(_importDevice:)
                                           keyEquivalent:@""];
  import.target = self;
  [menu addItem:import];
  return menu;
}

- (NSMenu *)_deviceActionsMenu
{
  NSMenu *menu = [NSMenu new];
  auto add = ^(NSString *title, SEL action) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    [menu addItem:item];
  };
  add(NSLocalizedString(@"Duplicate", nil), @selector(_duplicateDevice:));
  add(NSLocalizedString(@"Export…", nil), @selector(_exportDevice:));
  add(NSLocalizedString(@"Show in Finder", nil), @selector(_revealDevice:));
  [menu addItem:[NSMenuItem separatorItem]];
  add(NSLocalizedString(@"Delete…", nil), @selector(_deleteDevice:));
  return menu;
}

#pragma mark - Showing

- (BOOL)hasUnsavedChanges
{
  // A new device counts even untouched: leaving it would lose it.
  return _draft && (_isNew || ![_baselineInfo isEqualToDictionary:_draft.infoDictionary]);
}

- (void)showDevice:(nullable DEDeviceInfo *)device
{
  [self showWindow:nil];
  if (!device || ![_store.library isUserDevice:device]) {
    return;
  }
  if ([device.bundleURL isEqual:_draft.sourceBundleURL]) {
    [self _newFileRequest];
    return;
  }
  [self _continueAfterUnsavedChanges:^{
    [self _editDevice:device];
  }];
}

- (void)showNewDevice
{
  [self showWindow:nil];
  [self _continueAfterUnsavedChanges:^{
    [self _showDraft:nil isNew:NO];
  }];
}

- (void)editNewDraft:(DECustomDeviceDraft *)draft
{
  [self _showDraft:draft isNew:YES];
}

/// Drops a load under way. The list goes back to the device being edited.
- (NSUInteger)_newFileRequest
{
  [self _updateSelection];
  return ++_fileRequest;
}

- (void)_editDevice:(DEDeviceInfo *)device
{
  NSURL *url = device.bundleURL;
  if (!url) {
    [self _updateSelection];
    return;
  }

  // A bundle can contain large images that need resolution conversion. Keep the current draft
  // usable until loading succeeds, and never replace edits made while the load was in flight.
  const NSUInteger request = ++_fileRequest;
  const NSUInteger revision = _revision;
  [_files loadBundleAtURL:url
                   asCopy:NO
               completion:^(DECustomDeviceDraft *draft, NSError *error) {
                 if (request != self->_fileRequest) {
                   return;
                 }
                 if (![url isEqual:self->_draft.sourceBundleURL]) {
                   [self _commitEditing]; // An edit too, unless this reverts them.
                 }
                 if (revision != self->_revision || ![self->_store.library hasDevice:device]) {
                   [self _updateSelection];
                   return;
                 }
                 if (!draft) {
                   [self _presentError:error];
                   [self _updateSelection];
                   return;
                 }
                 [self _showDraft:draft isNew:NO];
               }];
}

- (void)_showDraft:(nullable DECustomDeviceDraft *)draft isNew:(BOOL)isNew
{
  [self _commitEditing]; // To the draft it was typed for, not the next one.
  ++_fileRequest;
  _draft = draft;
  _isNew = draft != nil && isNew;
  _baselineInfo = draft.infoDictionary;
  [self _refreshState];
  _selectedColorName = draft.defaultVariantName;
  _editingOtherOrientation = NO;
  _orientationControl.selectedSegment = 0;
  [self _endContinuousChange];
  [_undoManager removeAllActions];
  [_images removeAllObjects];

  _canvasPane.hidden = draft == nil;
  _startPage.hidden = draft != nil;
  _inspector.view.hidden = draft == nil;
  [self _updateToolbarItems];
  if (draft) {
    [self _updateEditor];
    [_canvas zoomToFit];
    [self _updateZoomLabel];
  } else {
    [self _updateStatus];
  }
  [self _updateSelection];
  [self _updateWindowTitle];
}

- (void)_updateWindowTitle
{
  // The device under the window's name, as a title bar with a toolbar has room for: the toolbar's tools follow it.
  self.window.title = NSLocalizedString(@"Device Builder", @"Window title");
  self.window.subtitle =
    _draft ? (_draft.displayName.length ? _draft.displayName : NSLocalizedString(@"Untitled", nil)) : @"";
  self.window.documentEdited = _dirty;
  self.window.representedURL = _isNew ? nil : _draft.sourceBundleURL;
}

#pragma mark - The device list

- (void)_reloadDevices
{
  _devices = [_store customDevices];
  [self _updateSelection];
}

/// The row of the device being edited, or -1. A new device has a row of its own at the top.
- (NSInteger)_rowOfDraft
{
  if (!_draft) {
    return -1;
  }
  if (_isNew) {
    return 0;
  }
  // Not by key: a copied bundle has its original's.
  for (NSUInteger i = 0; i < _devices.count; i++) {
    if ([_devices[i].bundleURL isEqual:_draft.sourceBundleURL]) {
      return (NSInteger)i;
    }
  }
  return -1;
}

- (NSInteger)_firstDeviceRow
{
  return _isNew ? 1 : 0;
}

- (void)_updateSelection
{
  _changingSelection = YES;
  [_tableView reloadData];
  const NSInteger row = self._rowOfDraft;
  if (row >= 0) {
    [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [_tableView scrollRowToVisible:row];
  } else {
    [_tableView deselectAll:nil];
  }
  _changingSelection = NO;
  _removeButton.enabled = _draft != nil;
  _actionButton.enabled = _draft != nil;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  return (NSInteger)_devices.count + self._firstDeviceRow;
}

- (nullable NSView *)tableView:(NSTableView *)tableView
            viewForTableColumn:(nullable NSTableColumn *)tableColumn
                           row:(NSInteger)row
{
  NSTableCellView *cell = [tableView makeViewWithIdentifier:kDEDeviceCellIdentifier owner:self];
  if (!cell) {
    cell = [NSTableCellView new];
    cell.identifier = kDEDeviceCellIdentifier;
    NSImageView *icon = [NSImageView new];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightRegular];
    NSTextField *name = [NSTextField labelWithString:@""];
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    name.font = [NSFont systemFontOfSize:13];
    NSTextField *detail = [NSTextField labelWithString:@""];
    detail.font = [NSFont systemFontOfSize:11];
    detail.textColor = [NSColor secondaryLabelColor];
    detail.lineBreakMode = NSLineBreakByTruncatingTail;
    detail.tag = 1;
    for (NSView *view in @[ icon, name, detail ]) {
      view.translatesAutoresizingMaskIntoConstraints = NO;
      [cell addSubview:view];
    }
    [name setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                   forOrientation:NSLayoutConstraintOrientationHorizontal];
    [detail setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                     forOrientation:NSLayoutConstraintOrientationHorizontal];
    [NSLayoutConstraint activateConstraints:@[
      [icon.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:4],
      [icon.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
      [icon.widthAnchor constraintEqualToConstant:22],
      [name.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:8],
      [name.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4],
      [name.bottomAnchor constraintEqualToAnchor:cell.centerYAnchor constant:1],
      [detail.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
      [detail.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4],
      [detail.topAnchor constraintEqualToAnchor:cell.centerYAnchor constant:1],
    ]];
    cell.imageView = icon;
    cell.textField = name;
  }

  NSTextField *detail = [cell viewWithTag:1];
  NSString *type = nil;
  if (_isNew && row == 0) {
    cell.textField.stringValue = _draft.displayName.length ? _draft.displayName : NSLocalizedString(@"Untitled", nil);
    detail.stringValue = NSLocalizedString(@"Not saved", @"A new device in the device builder's list");
    type = _draft.type;
  } else {
    DEDeviceInfo *device = _devices[(NSUInteger)(row - self._firstDeviceRow)];
    // The device being edited shows its name as edited.
    const BOOL editing = row == self._rowOfDraft;
    cell.textField.stringValue = editing && _draft.displayName.length ? _draft.displayName : device.displayName ?: @"";
    detail.stringValue = editing && _dirty
      ? [NSString stringWithFormat:NSLocalizedString(@"%@ · Edited", nil), DEScreenSummary(device)]
      : DEScreenSummary(device);
    type = editing ? _draft.type : device.type;
  }
  cell.imageView.image = DESymbol(DEKindForType(type)[2] ?: @"iphone", type ?: @"");
  return cell;
}

- (NSIndexSet *)tableView:(NSTableView *)tableView
  selectionIndexesForProposedSelection:(NSIndexSet *)proposedSelectionIndexes
{
  if (_changingSelection || !self.hasUnsavedChanges ||
      [proposedSelectionIndexes isEqualToIndexSet:tableView.selectedRowIndexes]) {
    return proposedSelectionIndexes;
  }
  // Ask first, then change the selection ourselves. Saving can reorder the list, so remember the device.
  DEDeviceInfo *target = [self _deviceAtRow:(NSInteger)proposedSelectionIndexes.firstIndex];
  if (target) {
    [self _continueAfterUnsavedChanges:^{
      if ([self->_devices containsObject:target]) {
        [self _editDevice:target];
      } else {
        [self _updateSelection];
      }
    }];
  }
  return tableView.selectedRowIndexes;
}

- (nullable DEDeviceInfo *)_deviceAtRow:(NSInteger)row
{
  const NSInteger index = row - self._firstDeviceRow;
  return index >= 0 && index < (NSInteger)_devices.count ? _devices[(NSUInteger)index] : nil;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  if (_changingSelection) {
    return;
  }
  [self _selectRow:_tableView.selectedRow];
}

- (void)_selectRow:(NSInteger)row
{
  if (row < 0) {
    [self _showDraft:nil isNew:NO];
    return;
  }
  DEDeviceInfo *device = [self _deviceAtRow:row];
  if (device) {
    [self _editDevice:device];
  }
}

#pragma mark - Unsaved changes

/// Takes a value still being typed.
- (void)_commitEditing
{
  if ([self.window.firstResponder isKindOfClass:[NSText class]]) {
    [self.window makeFirstResponder:nil];
  }
}

- (void)_continueAfterUnsavedChanges:(void (^)(void))proceed
{
  const BOOL asking = [self askAboutUnsavedChanges:^(BOOL shouldProceed) {
    if (shouldProceed) {
      proceed();
    }
  }];
  if (!asking) {
    proceed();
  }
}

- (BOOL)askAboutUnsavedChanges:(void (^)(BOOL proceed))completion
{
  [self _commitEditing];
  if (!self.hasUnsavedChanges) {
    return NO;
  }
  [self showWindow:nil];
  NSString *name = _draft.displayName.length ? _draft.displayName : NSLocalizedString(@"Untitled", nil);
  NSAlert *alert = [NSAlert new];
  if (_isNew) {
    alert.messageText = [NSString stringWithFormat:NSLocalizedString(@"Save “%@”?", nil), name];
    alert.informativeText = NSLocalizedString(@"It’s a new device. It’s lost if you don’t save it.", nil);
  } else {
    alert.messageText = [NSString stringWithFormat:NSLocalizedString(@"Save the changes to “%@”?", nil), name];
    alert.informativeText = NSLocalizedString(@"Your changes are lost if you don’t save them.", nil);
  }
  [alert addButtonWithTitle:NSLocalizedString(@"Save", nil)];
  [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
  NSButton *discard = [alert addButtonWithTitle:NSLocalizedString(@"Don’t Save", nil)];
  discard.hasDestructiveAction = YES;
  alert.buttons[0].enabled = _draft.canSave;
  [alert beginSheetModalForWindow:self.window
                completionHandler:^(NSModalResponse response) {
                  completion(response == NSAlertThirdButtonReturn ||
                             (response == NSAlertFirstButtonReturn && [self saveDraft]));
                }];
  return YES;
}

- (BOOL)windowShouldClose:(NSWindow *)sender
{
  return ![self askAboutUnsavedChanges:^(BOOL proceed) {
    if (proceed) {
      [self _showDraft:nil isNew:NO];
      [self.window close];
    }
  }];
}

- (void)windowWillClose:(NSNotification *)notification
{
  [self _newFileRequest];
  // Start afresh next time, with the device that was being edited if it was saved.
  if (_isNew) {
    [self _showDraft:nil isNew:NO];
  } else if (_draft && self.hasUnsavedChanges) {
    [self revert:nil];
  }
  self.useDeviceHandler = nil;
}

- (nullable NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window
{
  return _undoManager;
}

#pragma mark - Editing

/// Every change goes through here: one undo step that brings the whole draft back.
- (void)_changeDraft:(void (^)(DECustomDeviceDraft *draft))change
          actionName:(NSString *)actionName
         coalesceKey:(nullable NSString *)coalesceKey
{
  if (!_draft) {
    return;
  }
  DECustomDeviceDraft *const previous = [_draft copy];
  NSString *const previousColor = _selectedColorName;
  change(_draft);
  // A color without images isn't in the info.
  if ([_draft.infoDictionary isEqual:previous.infoDictionary] && [_draft.variants isEqual:previous.variants]) {
    [self _updateEditor]; // Nothing to undo, but a field can show what the draft didn't take.
    return;
  }
  const NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
  BOOL coalesce;
  if (_changingContinuously) {
    coalesce = _recordedDrag;
    _recordedDrag = YES;
  } else {
    coalesce = coalesceKey && [coalesceKey isEqualToString:_coalesceKey] && now - _coalesceTime < kDECoalesceInterval &&
      _undoManager.canUndo;
    _coalesceKey = [coalesceKey copy];
    _coalesceTime = now;
  }
  if (!coalesce) {
    [self _registerUndoTo:previous color:previousColor name:actionName];
  }
  [self _draftDidChange];
}

- (void)_registerUndoTo:(DECustomDeviceDraft *)previous color:(nullable NSString *)color name:(NSString *)name
{
  // Where the bundle is belongs to the session, not the snapshot: saving or renaming moves it.
  previous.sourceBundleURL = nil;
  [_undoManager registerUndoWithTarget:self
                               handler:^(DEDeviceBuilderWindowController *target) {
                                 // A field being edited would keep its text: leave it, and come back to it after.
                                 NSText *const editor = DESafeCastToClass(target.window.firstResponder, NSText);
                                 NSTextField *const field = DESafeCastToClass(editor.delegate, NSTextField);
                                 [target _commitEditing];
                                 [target _endContinuousChange];
                                 [target _registerUndoTo:[target->_draft copy]
                                                   color:target->_selectedColorName
                                                    name:name];
                                 [target _newFileRequest];
                                 previous.sourceBundleURL = target->_draft.sourceBundleURL;
                                 target->_draft = previous;
                                 target->_selectedColorName = color;
                                 [target _draftDidChange];
                                 if (field.canBecomeKeyView) {
                                   [target.window makeFirstResponder:field];
                                 }
                               }];
  [_undoManager setActionName:name];
}

- (void)_beginContinuousChange
{
  [self _commitEditing]; // Or the field would put its text back over the change when it loses focus.
  _changingContinuously = YES;
  _recordedDrag = NO;
  _coalesceKey = nil;
}

- (void)_endContinuousChange
{
  _changingContinuously = NO;
  _coalesceKey = nil;
}

- (void)_draftDidChange
{
  ++_revision;
  const BOOL wasDirty = _dirty;
  [self _refreshState];
  NSArray<NSString *> *names = [_draft.variants valueForKey:@"name"];
  if (![names containsObject:_selectedColorName ?: @""]) {
    _selectedColorName = _draft.defaultVariantName;
  }
  [self _updateEditor];
  [self _updateWindowTitle];
  // A drag changes neither the name nor the type the list shows.
  const NSInteger row = self._rowOfDraft;
  if ((!_changingContinuously || _dirty != wasDirty) && row >= 0 && row < _tableView.numberOfRows) {
    [_tableView reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
                          columnIndexes:[NSIndexSet indexSetWithIndex:0]];
  }
}

- (nullable NSImage *)_imageNamed:(nullable NSString *)fileName
{
  NSURL *url = [_draft URLForFileName:fileName];
  if (!url) {
    return nil;
  }
  NSImage *image = [_images objectForKey:url.path];
  if (!image) {
    image = [[NSImage alloc] initWithContentsOfURL:url];
    if (!image) {
      return nil;
    }
    const CGSize pixels = [_draft pixelSizeForFileName:fileName];
    if (pixels.width > 0) {
      image.size = pixels;
    }
    [_images setObject:image forKey:url.path];
  }
  return image;
}

- (nullable DECustomDeviceFrameVariant *)_selectedVariant
{
  for (DECustomDeviceFrameVariant *variant in _draft.variants) {
    if ([variant.name isEqualToString:_selectedColorName ?: @""]) {
      return variant;
    }
  }
  return _draft.variants.firstObject;
}

/// Where the canvas draws the screen when there is no frame image: at its pixel size, with a bezel around it.
- (CGFloat)_bezelPadding
{
  const CGSize size = _draft.screenSize;
  const CGFloat scale = _draft.screenScale > 0 ? _draft.screenScale : 1;
  return std::max((CGFloat)24, std::min(size.width, size.height) * scale * (CGFloat)0.06);
}

- (CGRect)_canvasScreenRect
{
  if (_draft.hasFrameImage) {
    return _draft.screenRectInImage;
  }
  const CGFloat scale = _draft.screenScale > 0 ? _draft.screenScale : 1;
  const CGFloat padding = self._bezelPadding;
  return CGRectMake(padding, padding, _draft.screenSize.width * scale, _draft.screenSize.height * scale);
}

/// The safe area the canvas edits: that of the orientation it shows.
- (BOOL)_canvasEditsLandscapeSafeArea
{
  return DECustomDeviceOrientationIsLandscape(_draft.defaultOrientation) != _editingOtherOrientation;
}

/// After the draft, its baseline or whether it's new changes.
- (void)_refreshState
{
  _issues = _draft.issues ?: @[];
  _dirty = self.hasUnsavedChanges;
}

- (void)_updateEditor
{
  if (!_draft) {
    return;
  }
  DECustomDeviceFrameVariant *variant = self._selectedVariant;
  NSImage *frame = [self _imageNamed:variant.imageFileName];
  NSImage *overlay = [variant.overlayFileName isEqualToString:variant.imageFileName ?: @""]
    ? nil
    : [self _imageNamed:variant.overlayFileName];
  const BOOL hasFrame = _draft.hasFrameImage;

  _canvas.frameImage = hasFrame ? (frame ?: overlay) : nil;
  _canvas.overlayImage = hasFrame && frame ? overlay : nil;
  const CGRect screenRect = self._canvasScreenRect;
  const CGFloat pixelsPerPoint = _draft.pixelsPerPoint;
  if (hasFrame) {
    _canvas.contentSize = _draft.frameImagePixelSize;
  } else {
    const CGFloat padding = self._bezelPadding;
    _canvas.contentSize = CGSizeMake(screenRect.size.width + padding * 2, screenRect.size.height + padding * 2);
  }
  _canvas.screenAspectRatio = _draft.screenSize.width > 0 ? _draft.screenSize.height / _draft.screenSize.width : 1;
  _canvas.screenRect = screenRect;
  _canvas.cornerRadius = _draft.cornerRadius * pixelsPerPoint;
  _canvas.pointsPerPixel = pixelsPerPoint > 0 ? 1 / pixelsPerPoint : 1;
  // The other orientation is a turn counterclockwise, except back from Landscape Left to Portrait.
  _canvas.quarterTurn = !_editingOtherOrientation                         ? 0
    : _draft.defaultOrientation == DECustomDeviceOrientationLandscapeLeft ? -1
                                                                          : 1;
  const NSEdgeInsets safeArea = self._canvasEditsLandscapeSafeArea ? _draft.landscapeSafeArea : _draft.portraitSafeArea;
  _canvas.safeArea = NSEdgeInsetsMake(safeArea.top * pixelsPerPoint,
                                      safeArea.left * pixelsPerPoint,
                                      safeArea.bottom * pixelsPerPoint,
                                      safeArea.right * pixelsPerPoint);

  const BOOL defaultIsLandscape = DECustomDeviceOrientationIsLandscape(_draft.defaultOrientation);
  [_orientationControl setImage:DESymbol(defaultIsLandscape ? @"rectangle" : @"rectangle.portrait",
                                         NSLocalizedString(@"Default orientation", nil))
                     forSegment:0];
  [_orientationControl setImage:DESymbol(defaultIsLandscape ? @"rectangle.portrait" : @"rectangle",
                                         NSLocalizedString(@"Other orientation", nil))
                     forSegment:1];
  [_orientationControl setToolTip:defaultIsLandscape ? NSLocalizedString(@"Landscape safe area", nil)
                                                     : NSLocalizedString(@"Portrait safe area", nil)
                       forSegment:0];
  [_orientationControl setToolTip:defaultIsLandscape ? NSLocalizedString(@"Portrait safe area", nil)
                                                     : NSLocalizedString(@"Landscape safe area", nil)
                       forSegment:1];
  _overlayToggle.enabled = variant.overlayFileName != nil;

  [_inspector updateWithDraft:_draft selectedColorName:_selectedColorName issues:_issues];
  if (_mode == DEBuilderModePreview) {
    [self _updatePreview];
  }
  [self _updateStatus];
}

- (void)_updatePreview
{
  NSArray<NSString *> *names = [_draft.variants valueForKey:@"name"] ?: @[];
  if (![_previewColorPopUp.itemTitles isEqualToArray:names]) {
    [_previewColorPopUp removeAllItems];
    [_previewColorPopUp addItemsWithTitles:names];
  }
  if (_selectedColorName) {
    [_previewColorPopUp selectItemWithTitle:_selectedColorName];
  }
  [self _updateToolbarItems];
  [_preview updateWithDraft:_draft colorName:_selectedColorName];
  _rotateButton.enabled = _preview.canRotate;
  _handsToggle.enabled = _draft.hands != DECustomDeviceHandsNone;
}

- (void)_updateStatus
{
  const BOOL dirty = _dirty;
  BOOL hasErrors = NO;
  NSString *first;
  for (DECustomDeviceIssue *issue in _issues) {
    if (issue.severity == DECustomDeviceIssueSeverityError) {
      if (!hasErrors) {
        first = issue.message;
      }
      hasErrors = YES;
    } else {
      first = first ?: issue.message;
    }
  }
  if (!_draft) {
    _statusLabel.stringValue = @"";
  } else if (first) {
    _statusLabel.stringValue = first;
    _statusLabel.textColor = hasErrors ? [NSColor systemRedColor] : [NSColor secondaryLabelColor];
  } else if (dirty) {
    _statusLabel.stringValue = _isNew ? NSLocalizedString(@"Not saved yet.", nil) : NSLocalizedString(@"Edited.", nil);
    _statusLabel.textColor = [NSColor secondaryLabelColor];
  } else {
    _statusLabel.stringValue = NSLocalizedString(@"Saved. Pick it from any document’s device menu.", nil);
    _statusLabel.textColor = [NSColor secondaryLabelColor];
  }
  const BOOL canSave = _draft && !hasErrors;
  _saveButton.enabled = canSave && dirty;
  _revertButton.enabled = _draft && !_isNew && dirty;
  _revertButton.hidden = _isNew;
  _useButton.hidden = _useDeviceHandler == nil;
  _useButton.enabled = canSave;
}

- (void)setUseDeviceHandler:(nullable void (^)(DEDeviceInfo *))useDeviceHandler
{
  _useDeviceHandler = [useDeviceHandler copy];
  [self _updateStatus];
}

- (void)_updateZoomLabel
{
  _zoomLabel.stringValue = [NSString stringWithFormat:@"%.0f%%", _canvas.zoom * 100];
}

#pragma mark - Saving

- (IBAction)saveDocument:(nullable id)sender
{
  [self saveDraft];
}

- (BOOL)saveDraft
{
  if (!_draft) {
    return NO;
  }
  [self _commitEditing];
  if (!_draft.canSave) {
    NSBeep();
    return NO;
  }
  if (!self.hasUnsavedChanges) {
    return YES;
  }
  NSError *error;
  DEDeviceInfo *saved = [_store saveDraft:_draft error:&error];
  if (!saved) {
    [self _presentError:error];
    return NO;
  }
  _isNew = NO;
  _baselineInfo = _draft.infoDictionary;
  ++_revision;
  [self _refreshState];
  [self _endContinuousChange];
  [self _reloadDevices];
  [self _updateEditor];
  [self _updateWindowTitle];
  return YES;
}

- (IBAction)revert:(nullable id)sender
{
  DEDeviceInfo *device = [self _deviceAtRow:self._rowOfDraft];
  if (device) {
    [self _editDevice:device];
  }
}

- (void)_useInDocument:(id)sender
{
  [self _commitEditing];
  if (self.hasUnsavedChanges && ![self saveDraft]) {
    return;
  }
  DEDeviceInfo *device = [self _deviceAtRow:self._rowOfDraft];
  if (device && _useDeviceHandler) {
    _useDeviceHandler(device);
  }
}

- (void)_presentError:(nullable NSError *)error
{
  if (!error) {
    return;
  }
  if (self.window.visible) {
    [self.window presentError:error modalForWindow:self.window delegate:nil didPresentSelector:nil contextInfo:nil];
  } else {
    [NSApp presentError:error];
  }
}

#pragma mark - Device actions

- (void)_newDeviceOfKind:(id)sender
{
  const DECustomDeviceKind kind = (DECustomDeviceKind)[sender tag];
  [self _continueAfterUnsavedChanges:^{
    NSError *error;
    DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:kind error:&error];
    if (!draft) {
      [self _presentError:error];
      return;
    }
    [self _showDraft:draft isNew:YES];
  }];
}

- (void)_newDeviceFromTemplate:(NSMenuItem *)sender
{
  DEDeviceInfo *device = sender.representedObject;
  if (![device isKindOfClass:[DEDeviceInfo class]] || !device.bundleURL) {
    return;
  }
  [_files loadBundleAtURL:device.bundleURL asCopy:YES completion:[self _openCompletionForImport:NO]];
}

- (DEBuilderDraftCompletion)_openCompletionForImport:(BOOL)importing
{
  const NSUInteger request = [self _newFileRequest];
  return ^(DECustomDeviceDraft *draft, NSError *error) {
    if (request != self->_fileRequest) {
      return;
    }
    if (!draft) {
      [self _presentError:error];
      return;
    }
    // Ask after loading so edits made while the file was being read are also protected.
    [self _continueAfterUnsavedChanges:^{
      if (importing) {
        [self->_store prepareImportedDraft:draft];
      }
      [self _showDraft:draft isNew:YES];
      if (importing) {
        [self saveDraft];
      }
    }];
  };
}

- (void)_duplicateDevice:(id)sender
{
  if (!_draft) {
    return;
  }
  // The copy starts from the device as it is now, unsaved changes and all.
  [self _commitEditing];
  DECustomDeviceDraft *copy = [_draft duplicate];
  [self _continueAfterUnsavedChanges:^{
    // Like duplicating a file, the copy is there at once. A copy that cannot be saved yet shows why.
    [self _showDraft:copy isNew:YES];
    [self saveDraft];
  }];
}

- (void)_exportDevice:(id)sender
{
  if (!_draft) {
    return;
  }
  [self _commitEditing];
  if (!_draft.canSave) {
    NSBeep();
    return;
  }
  [_files exportDraft:_draft
             inWindow:self.window
              onError:^(NSError *error) {
                [self _presentError:error];
              }];
}

- (void)_revealDevice:(id)sender
{
  NSURL *url = _isNew ? nil : _draft.sourceBundleURL;
  if (url) {
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[ url ]];
  }
}

- (void)_showListButtonMenu:(NSButton *)sender
{
  // Opens under the button, as a pull-down would.
  [sender.menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(sender.bounds) + 4) inView:sender];
}

- (void)_deleteDevice:(id)sender
{
  if (!_draft) {
    return;
  }
  if (_isNew) {
    [self _confirm:[NSString stringWithFormat:NSLocalizedString(@"Discard “%@”?", nil), _draft.displayName ?: @""]
       information:NSLocalizedString(@"It hasn’t been saved.", nil)
            button:NSLocalizedString(@"Discard", nil)
              then:^{
                [self _showDraft:nil isNew:NO];
                [self _reloadDevices];
              }];
    return;
  }
  DEDeviceInfo *device = [self _deviceAtRow:self._rowOfDraft];
  if (!device) {
    return;
  }
  [self _confirm:[NSString stringWithFormat:NSLocalizedString(@"Delete “%@”?", nil), device.displayName ?: @""]
     information:NSLocalizedString(@"Its files go to the Trash. Documents that use it show the default device instead.",
                                   nil)
          button:NSLocalizedString(@"Delete", nil)
            then:^{
              NSError *error;
              const NSInteger row = self._rowOfDraft;
              if (![self->_store deleteDevice:device error:&error]) {
                [self _presentError:error];
                return;
              }
              [self _showDraft:nil isNew:NO];
              [self _reloadDevices];
              // Move on to the device that took its place.
              if (self->_devices.count > 0) {
                [self _editDevice:self->_devices[(NSUInteger)std::min<NSInteger>(std::max<NSInteger>(row, 0),
                                                                                 (NSInteger)self->_devices.count - 1)]];
              }
            }];
}

/// Asks before a step that can't be undone, as a sheet with a destructive button and Cancel.
- (void)_confirm:(NSString *)message
     information:(NSString *)information
          button:(NSString *)button
            then:(void (^)(void))then
{
  NSAlert *alert = [NSAlert new];
  alert.messageText = message;
  alert.informativeText = information;
  [alert addButtonWithTitle:button].hasDestructiveAction = YES;
  [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
  [alert beginSheetModalForWindow:self.window
                completionHandler:^(NSModalResponse response) {
                  if (response == NSAlertFirstButtonReturn) {
                    then();
                  }
                }];
}

- (void)_importDevice:(id)sender
{
  [_files openDeviceInWindow:self.window completion:[self _openCompletionForImport:YES]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem
{
  const SEL action = menuItem.action;
  if (action == @selector(changeToolbarIconStyle:)) {
    menuItem.state = (NSInteger)menuItem.tag == (NSInteger)toolbarDisplayModeToDE(self.window.toolbar.displayMode)
      ? NSControlStateValueOn
      : NSControlStateValueOff;
    return YES;
  }
  if (action == @selector(_duplicateDevice:) || action == @selector(_exportDevice:) ||
      action == @selector(_deleteDevice:)) {
    return _draft != nil;
  }
  if (action == @selector(_revealDevice:)) {
    return _draft != nil && !_isNew && _draft.sourceBundleURL != nil;
  }
  if (action == @selector(saveDocument:)) {
    // Text being typed may be a change too: saving takes it.
    return _saveButton.enabled || (_draft && [self.window.firstResponder isKindOfClass:[NSText class]]);
  }
  if (action == @selector(revert:) || action == @selector(revertDocumentToSaved:)) {
    return _revertButton.enabled;
  }
  if (action == @selector(zoomIn:) || action == @selector(zoomOut:) || action == @selector(zoom100:)) {
    return _draft != nil && _mode == DEBuilderModeLayout;
  }
  return YES;
}

- (IBAction)revertDocumentToSaved:(nullable id)sender
{
  [self revert:sender];
}

#pragma mark - Tools

- (void)_modeChanged:(NSSegmentedControl *)sender
{
  _mode = (DEBuilderMode)sender.selectedSegment;
  const BOOL preview = _mode == DEBuilderModePreview;
  _canvas.hidden = preview;
  _preview.hidden = !preview;
  if (preview) {
    [self.window makeFirstResponder:nil];
    [self _updatePreview];
  } else {
    [self _updateToolbarItems];
    [self.window makeFirstResponder:_canvas];
  }
}

- (void)_orientationChanged:(NSSegmentedControl *)sender
{
  _editingOtherOrientation = sender.selectedSegment == 1;
  [self _updateEditor];
  [_canvas zoomToFit];
}

- (void)_overlayToggled:(NSButton *)sender
{
  _canvas.showsOverlay = sender.state == NSControlStateValueOn;
}

- (void)_safeAreaToggled:(NSButton *)sender
{
  const BOOL on = sender.state == NSControlStateValueOn;
  _canvas.showsSafeArea = on;
  _preview.showsSafeArea = on;
}

- (void)_zoomClicked:(NSSegmentedControl *)sender
{
  switch (sender.selectedSegment) {
    case 0:
      [_canvas zoomOut];
      break;
    case 1:
      [_canvas zoomToFit];
      break;
    default:
      [_canvas zoomIn];
      break;
  }
}

- (IBAction)zoomIn:(nullable id)sender
{
  [_canvas zoomIn];
}

- (IBAction)zoomOut:(nullable id)sender
{
  [_canvas zoomOut];
}

/// View > 100%.
- (IBAction)zoom100:(nullable id)sender
{
  [_canvas zoomToActualSize];
}

- (void)_previewColorChanged:(NSPopUpButton *)sender
{
  _selectedColorName = sender.titleOfSelectedItem;
  [self _updateEditor];
}

- (void)_rotatePreview:(id)sender
{
  [_preview rotateCounterclockwise];
}

- (void)_handsToggled:(NSButton *)sender
{
  _preview.showsHands = sender.state == NSControlStateValueOn;
}

#pragma mark - Frame images

- (void)_chooseImageForColor:(nullable NSString *)colorName overlay:(BOOL)overlay
{
  NSString *key = _draft.key;
  [_files chooseImageInWindow:self.window
                      overlay:overlay
                   completion:^(NSURL *url) {
                     // A document can open another device behind the panel.
                     if ([self->_draft.key isEqualToString:key]) {
                       [self _useImageAtURL:url forColor:colorName overlay:overlay];
                     }
                   }];
}

- (void)_useImageAtURL:(NSURL *)url forColor:(nullable NSString *)colorName overlay:(BOOL)overlay
{
  if (!_draft) {
    return;
  }
  NSString *action =
    colorName ? NSLocalizedString(@"Change Frame Image", nil) : NSLocalizedString(@"Add Frame Image", nil);
  [_files importImageAtURL:url
                     draft:_draft
                 colorName:colorName
                   overlay:overlay
                completion:[self _frameCompletionWithActionName:action findingScreenInColor:nil]];
}

- (DEBuilderFrameCompletion)_frameCompletionWithActionName:(NSString *)action
                                      findingScreenInColor:(nullable NSString *)color
{
  const NSUInteger request = [self _newFileRequest];
  const NSUInteger revision = _revision;
  NSArray *variants = _draft.variants;
  BOOL (^isCurrent)(void) = ^BOOL {
    if (request != self->_fileRequest || ![variants isEqualToArray:self->_draft.variants]) {
      return NO;
    }
    // Find Screen belongs to the selected color. A rename still being typed hasn't advanced the revision yet.
    return !color ||
      (revision == self->_revision && [color isEqualToString:self->_selectedColorName ?: @""] &&
       ![self.window.firstResponder isKindOfClass:[NSText class]]);
  };
  return ^(DEDeviceBuilderFramePlacement *placement, NSError *error) {
    if (!isCurrent()) {
      return;
    }
    if (error) {
      [self _presentError:error];
      return;
    }
    if (!placement) {
      NSAlert *alert = [NSAlert new];
      alert.messageText = NSLocalizedString(@"The screen couldn’t be found on the frame.", nil);
      alert.informativeText = NSLocalizedString(
        @"Finding it needs a transparent opening, or one solid color, in the middle of the image. Drag the screen into "
        @"place instead.",
        nil);
      [alert beginSheetModalForWindow:self.window completionHandler:nil];
      return;
    }
    const CGSize screenSize = self->_draft.screenSize;
    [placement chooseFitForSize:screenSize
                       inWindow:self.window
                     completion:^(BOOL fill) {
                       // The choice can arrive later, after the fit sheet closes.
                       if (!isCurrent()) {
                         return;
                       }
                       [self
                         _changeDraft:^(DECustomDeviceDraft *draft) {
                           [placement applyToDraft:draft
                                       fillOpening:fill && CGSizeEqualToSize(screenSize, draft.screenSize)];
                           if (placement.colorName) {
                             self->_selectedColorName = placement.colorName;
                           }
                         }
                           actionName:action
                          coalesceKey:nil];
                       if (placement.firstFrame) {
                         [self->_canvas zoomToFit];
                         if (!placement.foundOpening) {
                           self->_statusLabel.stringValue =
                             NSLocalizedString(@"Couldn’t find the screen’s opening. Drag the screen into place.", nil);
                         }
                       }
                     }];
  };
}

#pragma mark - DEDeviceBuilderInspectorDelegate

- (void)inspector:(DEDeviceBuilderInspectorViewController *)inspector
      changeDraft:(void (^)(DECustomDeviceDraft *draft))change
       actionName:(NSString *)actionName
      coalesceKey:(nullable NSString *)coalesceKey
{
  const BOOL hadFrame = _draft.hasFrameImage;
  const CGRect oldScreen = self._canvasScreenRect;
  [self _changeDraft:change actionName:actionName coalesceKey:coalesceKey];
  // The canvas's size changes with the screen's when there is no frame.
  if (!hadFrame && !_draft.hasFrameImage && !CGSizeEqualToSize(oldScreen.size, self._canvasScreenRect.size)) {
    [_canvas zoomToFit];
  }
}

- (void)inspector:(DEDeviceBuilderInspectorViewController *)inspector
  chooseImageForColorNamed:(nullable NSString *)colorName
                   overlay:(BOOL)overlay
{
  [self _chooseImageForColor:colorName overlay:overlay];
}

- (void)inspector:(DEDeviceBuilderInspectorViewController *)inspector selectColorNamed:(NSString *)colorName
{
  _selectedColorName = [colorName copy];
  [self _updateEditor];
}

- (void)inspectorDetectScreen:(DEDeviceBuilderInspectorViewController *)inspector
{
  DECustomDeviceFrameVariant *variant = self._selectedVariant;
  NSURL *url = [_draft URLForFileName:variant.imageFileName ?: variant.overlayFileName];
  if (!url) {
    return;
  }
  [_files detectOpeningAtURL:url
                  completion:[self _frameCompletionWithActionName:NSLocalizedString(@"Find Screen", nil)
                                             findingScreenInColor:variant.name]];
}

- (void)inspectorWillBeginChange:(DEDeviceBuilderInspectorViewController *)inspector
{
  [self _beginContinuousChange];
}

- (void)inspectorDidEndChange:(DEDeviceBuilderInspectorViewController *)inspector
{
  [self _endContinuousChange];
}

#pragma mark - DEDeviceBuilderCanvasViewDelegate

- (void)canvasChooseFrameImage:(DEDeviceBuilderCanvasView *)canvas
{
  [self _chooseImageForColor:nil overlay:NO];
}

- (void)canvasWillBeginChange:(DEDeviceBuilderCanvasView *)canvas
{
  [self _beginContinuousChange];
}

- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didChangeScreenRect:(CGRect)screenRect
{
  if (!_draft.hasFrameImage) {
    return;
  }
  [self
    _changeDraft:^(DECustomDeviceDraft *draft) {
      [draft setScreenRectInImage:screenRect];
    }
      actionName:NSLocalizedString(@"Move Screen", nil)
     coalesceKey:nil];
}

- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didChangeCornerRadius:(CGFloat)cornerRadius
{
  const CGFloat pixelsPerPoint = _draft.pixelsPerPoint;
  [self
    _changeDraft:^(DECustomDeviceDraft *draft) {
      draft.cornerRadius = std::round(cornerRadius / pixelsPerPoint * 2) / 2;
    }
      actionName:NSLocalizedString(@"Change Corner Radius", nil)
     coalesceKey:nil];
}

- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didChangeSafeArea:(NSEdgeInsets)safeArea
{
  const CGFloat pixelsPerPoint = _draft.pixelsPerPoint;
  const BOOL landscape = self._canvasEditsLandscapeSafeArea;
  const NSEdgeInsets old = landscape ? _draft.landscapeSafeArea : _draft.portraitSafeArea;
  // Whole points for the edge that was dragged. The others stay as they are.
  auto points = [&](CGFloat pixels, CGFloat was) {
    const CGFloat value = pixels / pixelsPerPoint;
    return std::fabs(value - was) < 0.001 ? was : std::max((CGFloat)0, std::round(value));
  };
  const NSEdgeInsets insets = NSEdgeInsetsMake(points(safeArea.top, old.top),
                                               points(safeArea.left, old.left),
                                               points(safeArea.bottom, old.bottom),
                                               points(safeArea.right, old.right));
  [self
    _changeDraft:^(DECustomDeviceDraft *draft) {
      if (landscape) {
        draft.landscapeSafeArea = insets;
      } else {
        draft.portraitSafeArea = insets;
      }
    }
      actionName:NSLocalizedString(@"Change Safe Area", nil)
     coalesceKey:nil];
}

- (void)canvasDidEndChange:(DEDeviceBuilderCanvasView *)canvas
{
  [self _endContinuousChange];
}

#pragma mark - DEDeviceBuilderPreviewViewDelegate

- (void)previewWillBeginChange:(DEDeviceBuilderPreviewView *)preview
{
  [self _beginContinuousChange];
}

- (void)preview:(DEDeviceBuilderPreviewView *)preview didChangeHandsOffset:(CGSize)offset scale:(CGFloat)scale
{
  const BOOL resized = scale != _draft.handsScale;
  [self
    _changeDraft:^(DECustomDeviceDraft *draft) {
      draft.handsOffset = offset;
      draft.handsScale = scale;
    }
      actionName:resized ? NSLocalizedString(@"Resize Hands", nil) : NSLocalizedString(@"Move Hands", nil)
     coalesceKey:nil];
}

- (void)previewDidEndChange:(DEDeviceBuilderPreviewView *)preview
{
  [self _endContinuousChange];
}

#pragma mark - Canvas drops

- (void)canvas:(DEDeviceBuilderCanvasView *)canvas didReceiveImageAtURL:(NSURL *)url
{
  // Dropping onto a device with a frame replaces the selected color's image; onto one without, adds the first.
  [self _useImageAtURL:url forColor:_draft.hasFrameImage ? _selectedColorName : nil overlay:NO];
}

- (void)canvasDidChangeZoom:(DEDeviceBuilderCanvasView *)canvas
{
  [self _updateZoomLabel];
}

#pragma mark - DEDeviceLibraryObserver

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary addedDevice:(DEDeviceInfo *)device
{
  [self _reloadDevices];
  // Replaced by another version of it, such as one opened from the Finder: show that one.
  DEDeviceInfo *const shown = [self _deviceAtRow:self._rowOfDraft];
  if ([device.key isEqualToString:_draft.key] && (!shown || shown == device) && !self.hasUnsavedChanges) {
    [self _editDevice:device];
  }
}

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary removedDevice:(DEDeviceInfo *)device
{
  // Deleted elsewhere, such as from another window: stop editing it, keeping the edits as a new device.
  if (_draft && !_isNew && [_draft.sourceBundleURL isEqual:device.bundleURL]) {
    _isNew = YES;
    _draft.sourceBundleURL = nil;
    [self _draftDidChange];
  }
  [self _reloadDevices];
}

@end

NS_ASSUME_NONNULL_END
