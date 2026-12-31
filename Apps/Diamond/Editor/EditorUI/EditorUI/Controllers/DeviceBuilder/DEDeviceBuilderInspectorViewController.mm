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

#import "DEDeviceBuilderInspectorViewController.h"

#import <Common/DRCursor.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEView/DEView.h>
#import <ImageIO/ImageIO.h>
#import <Inspector/DEInspectorRow.h>
#import <Inspector/DEInspectorRowStackView.h>
#import <Inspector/DEInspectorSectionView.h>
#import <LayerHierarchyLib/DEInspectorBindingInfoModel.h>
#import <LayerHierarchyLib/DEInspectorRowControllerFactories.h>
#import <LayerHierarchyLib/DEInspectorRowControllers.h>
#import <Model/DEIdentifier.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DETypeInfo.h>
#import <Model/DEValue+DefaultValue.h>
#import <Model/DEValue.h>
#import <Model/DEValueFormatter.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <Utils/DESafeAccess.h>

#import "DECustomDeviceDraft.h"
#import "DEDeviceBuilderCanvasView.h"

#include <algorithm>
#include <cmath>

using namespace diamond;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DEColorMenuItem) {
  DEColorMenuItemChooseFrame = 1,
  DEColorMenuItemChooseOverlay,
  DEColorMenuItemOverlayIsFrame,
  DEColorMenuItemNoOverlay,
  DEColorMenuItemRemove,
};

/// The identifiers of the sections the user has collapsed.
static NSString *const kDECollapsedSectionsKey = @"DEDeviceBuilderCollapsedInspectorSections";

/// The height of one line of the inspector's rows.
static const CGFloat kDELineHeight = 20;

static NSArray<NSArray<NSString *> *> *DEDeviceTypes()
{
  return @[
    @[ NSLocalizedString(@"Phone", @"Device type"), @"phone" ],
    @[ NSLocalizedString(@"Tablet", @"Device type"), @"tablet" ],
    @[ NSLocalizedString(@"Watch", @"Device type"), @"watch" ],
    @[ NSLocalizedString(@"Computer", @"Device type"), @"computer" ],
    @[ NSLocalizedString(@"Television", @"Device type"), @"tv" ],
    @[ NSLocalizedString(@"Home", @"Device type"), @"home" ],
  ];
}

/// The platforms devices name in info.json, with the names to show for them.
static NSArray<NSArray<NSString *> *> *DEPlatforms()
{
  return @[
    @[ @"iOS", @"iOS" ],
    @[ @"Android", @"Android" ],
    @[ @"watchOS", @"watchOS" ],
    @[ @"Wear OS", @"AndroidWear" ],
    @[ @"macOS", @"OSX" ],
    @[ @"Windows", @"Windows" ],
    @[ @"tvOS", @"tvOS" ],
    @[ @"Android TV", @"AndroidTV" ],
  ];
}

static NSArray<NSArray *> *DEOrientations()
{
  return @[
    @[ NSLocalizedString(@"Portrait", nil), @(DECustomDeviceOrientationPortrait) ],
    @[ NSLocalizedString(@"Landscape Left", nil), @(DECustomDeviceOrientationLandscapeLeft) ],
    @[ NSLocalizedString(@"Landscape Right", nil), @(DECustomDeviceOrientationLandscapeRight) ],
    @[ NSLocalizedString(@"Upside Down", nil), @(DECustomDeviceOrientationPortraitUpsideDown) ],
  ];
}

static NSArray<NSArray *> *DEHandsChoices(DECustomDeviceDraft *_Nullable draft)
{
  NSArray<NSArray *> *choices = @[
    @[ NSLocalizedString(@"None", @"No hands"), @(DECustomDeviceHandsNone) ],
    @[ NSLocalizedString(@"Phone Hands", nil), @(DECustomDeviceHandsPhone) ],
    @[ NSLocalizedString(@"Tablet Hands", nil), @(DECustomDeviceHandsTablet) ],
  ];
  if (draft.hasOriginalHands) {
    choices = [choices arrayByAddingObject:@[
      NSLocalizedString(@"From the Original Device", @"Hands kept from a copied device"),
      @(DECustomDeviceHandsOriginal),
    ]];
  }
  return choices;
}

/// The index of the value in a list of [title, value] pairs, or the list's count when it is not one of them.
static NSInteger DEIndexOfValue(NSArray<NSArray *> *pairs, id _Nullable value)
{
  for (NSUInteger i = 0; i < pairs.count; i++) {
    id candidate = pairs[i][1];
    if ([candidate isEqual:value] ||
        ([candidate isKindOfClass:NSString.class] && [value isKindOfClass:NSString.class] &&
         [candidate caseInsensitiveCompare:value] == NSOrderedSame)) {
      return (NSInteger)i;
    }
  }
  return (NSInteger)pairs.count;
}

static NSArray<NSString *> *DETitles(NSArray<NSArray *> *pairs)
{
  NSMutableArray<NSString *> *titles = [NSMutableArray array];
  for (NSArray *pair in pairs) {
    [titles addObject:pair[0]];
  }
  return titles;
}

static NSFont *DERowFont()
{
  // As DEInspectorRow's labels.
  return [NSFont systemFontOfSize:11 weight:NSFontWeightRegular];
}

static NSButton *DEButton(NSString *title, id target, SEL action)
{
  NSButton *button = [NSButton buttonWithTitle:title target:target action:action];
  button.controlSize = NSControlSizeSmall;
  button.font = DERowFont();
  return button;
}

static NSStackView *DEHorizontalStack(NSArray<NSView *> *views, CGFloat spacing)
{
  NSStackView *stack = [NSStackView stackViewWithViews:views];
  stack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
  stack.spacing = spacing;
  stack.alignment = NSLayoutAttributeCenterY;
  return stack;
}

static DETypeInfo *DEFloatTypeInfo(CGFloat minimum, DEValueSubtypeFloat floatSubtype = DEValueSubtypeFloat::Generic)
{
  DEValueSubtype subtype = {};
  subtype.floatSubtype = floatSubtype;
  return [DETypeInfo typeInfoWithType:DEValueType::FLOAT
                              subtype:subtype
                         minimumValue:[DEValue valueWithFloat:minimum]
                         maximumValue:nil];
}

static DETypeInfo *DEVectorTypeInfo(DEValueType type, DEValueSubtypeFloat floatSubtype)
{
  DEValueSubtype subtype = {};
  subtype.floatSubtype = floatSubtype;
  return [DETypeInfo typeInfoWithType:type subtype:subtype];
}

static DETypeInfo *DEEnumTypeInfo()
{
  DEValueSubtype subtype = {};
  subtype.integerSubtype = DEValueSubtypeInteger::Enum;
  return [DETypeInfo typeInfoWithType:DEValueType::INTEGER subtype:subtype];
}

static DEValue *DEVec2(CGFloat x, CGFloat y)
{
  return [DEValue valueWithFloatVec2: {.x = x, .y = y}];
}

/// Safe-area insets as an Edges vector, whose components the inspector labels T, R, B and L.
static DEValue *DEEdges(NSEdgeInsets insets)
{
  return [DEValue valueWithFloatVec4: {.x = insets.top, .y = insets.right, .z = insets.bottom, .w = insets.left}];
}

static NSEdgeInsets DEInsetsFromEdges(DEValue *value)
{
  const DEFloatVec4 edges = value.floatVec4Value;
  auto points = [](DEFloat value) { return std::max((CGFloat)0, (CGFloat)value); };
  return NSEdgeInsetsMake(points(edges.x), points(edges.w), points(edges.z), points(edges.y));
}

/// A stand-in port: the row controllers edit ports, so each value of the draft gets one of the type to edit it as.
static DEPortModel *
DEPort(DEIdentifier identifier, NSString *name, DETypeInfo *typeInfo, NSArray<NSString *> *_Nullable enumOptions)
{
  DEPortEditorData *editorData = [DEPortEditorData defaultEditorData];
  if (enumOptions) {
    editorData = [editorData withEnumOptions:enumOptions];
  }
  return [[DEPortModel alloc] initWithName:name
                                identifier:identifier
                                       tag:0
                                  typeInfo:typeInfo
                              defaultValue:[DEValue defaultValueWithType:typeInfo.type hint:typeInfo.subtype]
                                editorData:editorData
                              loopBehavior:DEPortLoopBehavior::Default
                             virtualPortID:DEIdentifierInvalid];
}

static CGImageRef _Nullable DECreateThumbnail(NSURL *url) CF_RETURNS_RETAINED
{
  CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
  if (!source) {
    return nullptr;
  }
  NSDictionary *options = @{
    (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
    (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @96,
  };
  CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
  CFRelease(source);
  return thumbnail;
}

/// Each color row owns a new button. If rows change during decoding the old button can disappear safely.
static void DELoadThumbnail(NSButton *button, NSURL *_Nullable url)
{
  if (!url) {
    return;
  }
  static NSCache<NSString *, NSImage *> *cache;
  static dispatch_queue_t queue;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    cache = [NSCache new];
    queue = dispatch_queue_create("com.facebook.origami.device-builder.thumbnails", DISPATCH_QUEUE_SERIAL);
  });
  if (NSImage *cached = [cache objectForKey:url.path]) {
    button.image = cached;
    return;
  }
  __weak NSButton *weakButton = button;
  dispatch_async(queue, ^{
    if (!weakButton) {
      return;
    }
    CGImageRef thumbnail = DECreateThumbnail(url);
    if (!thumbnail) {
      return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      NSSize size = NSMakeSize(CGImageGetWidth(thumbnail) / 2.0, CGImageGetHeight(thumbnail) / 2.0);
      NSImage *image = [[NSImage alloc] initWithCGImage:thumbnail size:size];
      CGImageRelease(thumbnail);
      [cache setObject:image forKey:url.path];
      weakButton.image = image;
    });
  });
}

#pragma mark - Fields

typedef DEValue *_Nonnull (^DEDeviceBuilderRead)(DECustomDeviceDraft *draft);
typedef void (^DEDeviceBuilderWrite)(DECustomDeviceDraft *draft, DEValue *value);

/// One value of the draft, edited by the row controller the inspector uses for a port of its type.
@interface DEDeviceBuilderField : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *actionName;
@property (nonatomic, strong) DEPortModel *port;
@property (nonatomic, strong) NSResponder<DEInspectorPortRowController> *controller;
@property (nonatomic, copy) DEDeviceBuilderRead read;
@property (nonatomic, copy) DEDeviceBuilderWrite write;
/// A pop-up's items, which can depend on the draft.
@property (nullable, nonatomic, copy) NSArray<NSString *> * (^options)(DECustomDeviceDraft *draft);
/// The value the controller shows, so it is told only of changes.
@property (nullable, nonatomic, strong) DEValue *shownValue;
@end

@implementation DEDeviceBuilderField
@end

#pragma mark - Rows of the builder's own

/// A row for what no port editor shows: buttons, notes and the frame's colors. It lays out its label and value columns
/// as DEInspectorRow does, so it lines up with the rows the tool's editors make.
D_FINAL_CLASS
@interface DEDeviceBuilderRow : DEView <DEInspectorRow>

- (instancetype)initWithLabel:(nullable NSString *)label content:(NSView *)content;
/// A note that wraps in the value column, or a message with an icon across the row.
- (instancetype)initWithNote:(NSString *)note icon:(nullable NSImage *)icon tint:(nullable NSColor *)tint;

/// Content that spans the label column as well.
@property (nonatomic, assign) BOOL spansLabelColumn;
/// The width the row will be laid out at, which wrapping text needs to know its height before.
@property (nonatomic, assign) CGFloat layoutWidth;
/// The label column's width, as the inspector's rows have theirs.
@property (nonatomic, assign) CGFloat labelColumnWidth;
@property (nullable, nonatomic, readonly) NSString *label;
@property (nullable, nonatomic, readonly) NSTextField *noteField;

@end

@implementation DEDeviceBuilderRow {
  NSTextField *_Nullable _label;
  NSView *_content;
  NSImageView *_Nullable _icon;
}

- (instancetype)initWithLabel:(nullable NSString *)label content:(NSView *)content
{
  self = [super initWithFrame:NSZeroRect];
  if (!self) {
    return nil;
  }
  _labelColumnWidth = 72;
  if (label.length > 0) {
    _label = [NSTextField labelWithString:label];
    _label.font = DERowFont();
    _label.textColor = [NSColor deTextPrimary];
    _label.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_label];
  }
  _content = content;
  // AppKit can run Auto Layout before the row gets its first frame. A zero-sized stack would
  // conflict with the thumbnails' required size and the spacing between controls.
  if ([content isKindOfClass:[NSStackView class]]) {
    [content setFrameSize:content.fittingSize];
  }
  content.translatesAutoresizingMaskIntoConstraints = YES;
  [self addSubview:content];
  return self;
}

- (instancetype)initWithNote:(NSString *)note icon:(nullable NSImage *)icon tint:(nullable NSColor *)tint
{
  NSTextField *field = [NSTextField wrappingLabelWithString:note];
  field.font = DERowFont();
  field.textColor = icon ? [NSColor deTextPrimary] : [NSColor deTextSecondary];
  field.selectable = YES;
  self = [self initWithLabel:nil content:field];
  if (!self) {
    return nil;
  }
  _noteField = field;
  if (icon) {
    _icon = [NSImageView imageViewWithImage:icon];
    _icon.contentTintColor = tint;
    [self addSubview:_icon];
    _spansLabelColumn = YES;
  }
  return self;
}

- (nullable NSString *)label
{
  return _label.stringValue;
}

- (void)setLabelColumnWidth:(CGFloat)labelColumnWidth
{
  if (_labelColumnWidth != labelColumnWidth) {
    _labelColumnWidth = labelColumnWidth;
    self.needsLayout = YES;
  }
}

- (NSRect)_valueFrameForWidth:(CGFloat)width
{
  if (_spansLabelColumn) {
    const CGFloat iconSpace = _icon ? 20 : 0;
    return NSMakeRect(iconSpace, 0, std::max((CGFloat)0, width - iconSpace), 0);
  }
  // As DEInspectorRow: two points of padding on either side of the values.
  const CGFloat x = _labelColumnWidth + 2;
  return NSMakeRect(x, 0, std::max((CGFloat)0, width - x - 2), 0);
}

- (CGFloat)_contentHeightForWidth:(CGFloat)width
{
  // Before the row has a width; wrapping text in none would make it a word a line.
  if (width < 1) {
    return 0;
  }
  if (_noteField) {
    return std::ceil([_noteField.cell cellSizeForBounds:NSMakeRect(0, 0, width, CGFLOAT_MAX)].height);
  }
  return std::ceil(_content.fittingSize.height);
}

- (CGFloat)requiredHeight
{
  const CGFloat width = _layoutWidth > 0 ? _layoutWidth : NSWidth(self.bounds);
  const CGFloat height = [self _contentHeightForWidth:[self _valueFrameForWidth:width].size.width];
  return _noteField ? std::max(height, (CGFloat)14) : std::max(height, kDELineHeight);
}

- (void)layout
{
  [super layout];
  const CGFloat width = NSWidth(self.bounds);
  const CGFloat height = NSHeight(self.bounds);
  NSRect value = [self _valueFrameForWidth:width];
  value.size.height = std::min(height, [self _contentHeightForWidth:value.size.width]);
  value.origin.y = _noteField ? 0 : std::round((height - value.size.height) / 2);
  if (value.size.width > 0 && value.size.height > 0) {
    _content.frame = value;
  }

  if (_label) {
    // Beside the first line, as the inspector's labels sit beside their fields.
    const CGFloat labelHeight = _label.intrinsicContentSize.height;
    const CGFloat line = height <= kDELineHeight + 10 ? height : kDELineHeight;
    _label.frame = NSMakeRect(0, std::round((line - labelHeight) / 2), _labelColumnWidth, labelHeight);
  }
  if (_icon) {
    _icon.frame = NSMakeRect(0, 0, 16, 16);
  }
}

@end

/// The sections down a scroll view, laid out as DEInspectorView lays out the main inspector's.
D_FINAL_CLASS
@interface DEDeviceBuilderInspectorView : DEView
@property (nonatomic, copy) NSArray<DEInspectorSectionView *> *sections;
@property (nonatomic, assign) CGFloat labelColumnWidth;
@property (nonatomic, readonly) NSScrollView *scrollView;
@end

@implementation DEDeviceBuilderInspectorView {
  DEView *_documentView;
}

- (instancetype)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame:frameRect];
  if (!self) {
    return nil;
  }
  // As DEInspectorView: clear on macOS 26, where inspectors are transparent, and a light wash before.
  if (@available(macOS 26.0, *)) {
    self.backgroundColor = NSColor.clearColor;
  } else {
    self.backgroundColor = [NSColor deWashLightest];
  }
  _sections = @[];
  _scrollView = [[NSScrollView alloc] initWithFrame:frameRect];
  _scrollView.hasVerticalScroller = YES;
  _scrollView.hasHorizontalScroller = NO;
  _scrollView.autohidesScrollers = YES;
  _scrollView.drawsBackground = NO;
  _documentView = [[DEView alloc] initWithFrame:NSZeroRect];
  _documentView.backgroundColor = NSColor.clearColor;
  _scrollView.documentView = _documentView;
  [self addSubview:_scrollView];
  return self;
}

- (void)setSections:(NSArray<DEInspectorSectionView *> *)sections
{
  _sections = [sections copy];
  _documentView.subviews = _sections;
  self.needsLayout = YES;
}

- (void)setFrameSize:(NSSize)newSize
{
  [super setFrameSize:newSize];
  self.needsLayout = YES;
}

- (void)layout
{
  [super layout];
  _scrollView.frame = self.bounds;
  const CGFloat width = _scrollView.contentSize.width;
  if (width < 1) {
    return;
  }
  CGFloat y = 0;
  for (DEInspectorSectionView *section in _sections) {
    if (section.hidden) {
      continue;
    }
    const NSEdgeInsets insets = section.contentInsets;
    for (NSView<DEInspectorRow> *row in section.stackView.rows) {
      if ([row isKindOfClass:[DEDeviceBuilderRow class]]) {
        ((DEDeviceBuilderRow *)row).layoutWidth = width - insets.left - insets.right;
        ((DEDeviceBuilderRow *)row).labelColumnWidth = _labelColumnWidth;
      }
    }
    const CGFloat height = [section sizeThatFits:CGSizeZero].height;
    section.frame = NSMakeRect(0, y, width, height);
    y += height;
  }
  _documentView.frame = NSMakeRect(0, 0, width, y);
}

@end

#pragma mark -

@interface DEDeviceBuilderInspectorViewController () <DEInspectorSectionViewDelegate>
@end

@implementation DEDeviceBuilderInspectorViewController {
  DECustomDeviceDraft *_Nullable _draft;
  NSString *_Nullable _selectedColorName;
  BOOL _rowsChanged;

  inspector::RowControllerFactories _rowFactories;
  DEInspectorBindingInfoModel *_unbound;
  NSMutableArray<DEDeviceBuilderField *> *_fields;
  NSMutableDictionary<NSString *, DEDeviceBuilderField *> *_fieldsByKey;
  NSMutableDictionary<NSNumber *, DEDeviceBuilderField *> *_fieldsByPortID;
  BOOL _scrubbing;

  DEDeviceBuilderInspectorView *_inspectorView;
  DEInspectorSectionView *_issuesSection;
  DEInspectorSectionView *_deviceSection;
  DEInspectorSectionView *_screenSection;
  DEInspectorSectionView *_frameSection;
  DEInspectorSectionView *_safeAreaSection;
  DEInspectorSectionView *_orientationSection;
  DEInspectorSectionView *_handsSection;
  DEInspectorSectionView *_shadowSection;
  DEInspectorSectionView *_inputSection;

  NSArray<DECustomDeviceIssue *> *_shownIssues;
  NSURL *_shownDirectory;
  NSTextField *_pixelsLabel;
  DEDeviceBuilderRow *_pixelsRow;
  NSPopUpButton *_presetPopUp;
  DEDeviceBuilderRow *_matchRow;

  NSArray<DEDeviceBuilderRow *> *_colorRows;
  NSArray<NSTextField *> *_colorNameFields;
  NSArray<DECustomDeviceFrameVariant *> *_shownVariants;
  NSString *_Nullable _shownDefaultName;
  NSString *_Nullable _shownSelectedName;
  BOOL _renamingColor;
  DEDeviceBuilderRow *_addFrameRow;
  DEDeviceBuilderRow *_placeScreenRow;
  DEDeviceBuilderRow *_frameNoteRow;
  DEDeviceBuilderRow *_safeAreaNoteRow;
  NSButton *_fitHandsButton;
  DEDeviceBuilderRow *_fitHandsRow;
  DEDeviceBuilderRow *_handsNoteRow;
}

- (void)loadView
{
  _fields = [NSMutableArray array];
  _fieldsByKey = [NSMutableDictionary dictionary];
  _fieldsByPortID = [NSMutableDictionary dictionary];
  _colorRows = @[];
  _colorNameFields = @[];
  _shownVariants = @[];
  _rowFactories = inspector::rowControllerFactories(self, [DEValueFormatter new], nil, nil);
  _unbound = [[DEInspectorBindingInfoModel alloc] initWithBindingsByPortId:@{}
                                                             bindingsState:nil
                                                               canvasState:nil
                                                               isDelegated:NO];

  [self _makeDeviceFields];
  [self _makeScreenFields];
  [self _makeFrameFields];
  [self _makeSafeAreaFields];
  [self _makeOrientationFields];
  [self _makeHandsFields];
  [self _makeShadowFields];

  _issuesSection = [DEInspectorSectionView new];
  _issuesSection.hasHeader = NO;
  _issuesSection.expanded = YES;
  _issuesSection.hidden = YES;

  NSArray<NSString *> *collapsed = [NSUserDefaults.standardUserDefaults stringArrayForKey:kDECollapsedSectionsKey];
  auto section = ^DEInspectorSectionView *(NSString *identifier, NSString *title) {
    DEInspectorSectionView *view = [DEInspectorSectionView new];
    view.identifier = identifier;
    view.title = title;
    view.delegate = self;
    view.expanded = ![collapsed containsObject:identifier];
    return view;
  };
  _deviceSection = section(@"device", NSLocalizedString(@"Device", @"Device builder inspector section"));
  _screenSection = section(@"screen", NSLocalizedString(@"Screen", @"Device builder inspector section"));
  _frameSection = section(@"frame", NSLocalizedString(@"Frame", @"Device builder inspector section"));
  _safeAreaSection = section(@"safeArea", NSLocalizedString(@"Safe Area", @"Device builder inspector section"));
  _orientationSection = section(@"orientation", NSLocalizedString(@"Orientation", @"Device builder inspector section"));
  _handsSection = section(@"hands", NSLocalizedString(@"Hands", @"Device builder inspector section"));
  _shadowSection = section(@"shadow", NSLocalizedString(@"Shadow", @"Device builder inspector section"));
  _inputSection = section(@"input", NSLocalizedString(@"Input", @"Device builder inspector section"));

  _inspectorView = [[DEDeviceBuilderInspectorView alloc] initWithFrame:NSMakeRect(0, 0, 340, 600)];
  _inspectorView.sections = @[
    _issuesSection,
    _deviceSection,
    _screenSection,
    _frameSection,
    _safeAreaSection,
    _orientationSection,
    _handsSection,
    _shadowSection,
    _inputSection,
  ];
  [self _fitLabelColumn];
  self.view = _inspectorView;
}

/// One label column for every row, as wide as the longest label. The inspector's rows give theirs over a third of the
/// row, and keep room before each value for a publish button, which leaves vectors' fields cramped here, where
/// labels are short and nothing is published.
- (void)_fitLabelColumn
{
  NSMutableArray<NSString *> *labels = [NSMutableArray array];
  for (DEDeviceBuilderField *field in _fields) {
    DEInspectorRow *row = field.controller.row;
    [labels addObject:row.label ?: @""];
  }
  for (DEDeviceBuilderRow *row in @[ _pixelsRow, _matchRow ]) {
    [labels addObject:row.label ?: @""];
  }
  NSDictionary *attributes = @{NSFontAttributeName : DERowFont()};
  CGFloat textWidth = 0;
  for (NSString *label in labels) {
    textWidth = std::max(textWidth, std::ceil([label sizeWithAttributes:attributes].width));
  }
  // The label field's insets, and a gap before the values.
  const CGFloat width = textWidth + 10;
  for (DEDeviceBuilderField *field in _fields) {
    DEInspectorRow *row = field.controller.row;
    row.labelWidth = width;
    row.labelWidthIsFixed = YES;
    row.reservesPublishButtonSpace = NO;
  }
  _inspectorView.labelColumnWidth = width;
}

/// Makes a field edited the way the inspector edits a port of the type.
- (DEDeviceBuilderField *)_fieldWithKey:(NSString *)key
                                  label:(NSString *)label
                               typeInfo:(DETypeInfo *)typeInfo
                             actionName:(NSString *)actionName
                                   read:(DEDeviceBuilderRead)read
                                  write:(DEDeviceBuilderWrite)write
{
  DEDeviceBuilderField *field = [DEDeviceBuilderField new];
  field.key = key;
  field.actionName = actionName;
  field.read = read;
  field.write = write;
  field.port = DEPort(DEIdentifierCreate(), label, typeInfo, nil);

  // The editor of the first factory that takes the port, as DEInspectorViewController picks one.
  for (auto &kv : _rowFactories) {
    if (kv.first(field.port)) {
      field.controller = kv.second();
      break;
    }
  }
  NSAssert(field.controller != nil, @"The inspector has no editor for %@", typeInfo);

  DEInspectorRow *row = field.controller.row;
  row.label = label;
  row.supportsPublishing = NO;
  field.controller.canPublishPortBindings = NO;
  field.controller.ports = @[ field.port ];
  [field.controller onPortsChange];

  [_fields addObject:field];
  _fieldsByKey[key] = field;
  _fieldsByPortID[@(field.port.identifier)] = field;
  return field;
}

/// A pop-up of [title, value] pairs. A value not among them, as from a copied device, shows as one more item.
- (DEDeviceBuilderField *)_choiceFieldWithKey:(NSString *)key
                                        label:(NSString *)label
                                   actionName:(NSString *)actionName
                                      choices:(NSArray<NSArray *> * (^)(DECustomDeviceDraft *draft))choices
                                        value:(id _Nullable (^)(DECustomDeviceDraft *draft))value
                                     setValue:(void (^)(DECustomDeviceDraft *draft, id value))setValue
{
  DEDeviceBuilderField *field = [self _fieldWithKey:key
    label:label
    typeInfo:DEEnumTypeInfo()
    actionName:actionName
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithInteger:DEIndexOfValue(choices(draft), value(draft))];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *newValue) {
      NSArray<NSArray *> *pairs = choices(draft);
      const DEInteger index = newValue.integerValue;
      if (index >= 0 && index < (DEInteger)pairs.count) {
        setValue(draft, pairs[index][1]);
      }
    }];
  field.options = ^NSArray<NSString *> *(DECustomDeviceDraft *draft)
  {
    NSArray<NSArray *> *pairs = choices(draft);
    id current = value(draft);
    if (DEIndexOfValue(pairs, current) < (NSInteger)pairs.count) {
      return DETitles(pairs);
    }
    const BOOL named = [current isKindOfClass:NSString.class] && [current length];
    return [DETitles(pairs) arrayByAddingObject:named ? current : NSLocalizedString(@"Other", nil)];
  };
  return field;
}

/// A number field that scrubs by 0.01 a point, as a layer's Scale does. The number editor takes its step from the
/// port's type: a Character Spacing port's is that fine, though the inspector would edit one with a field that doesn't
/// scrub.
- (DEDeviceBuilderField *)_scaleFieldWithKey:(NSString *)key
                                       label:(NSString *)label
                                     minimum:(CGFloat)minimum
                                  actionName:(NSString *)actionName
                                        read:(DEDeviceBuilderRead)read
                                       write:(DEDeviceBuilderWrite)write
{
  DEDeviceBuilderField *field = [self _fieldWithKey:key
                                              label:label
                                           typeInfo:DEFloatTypeInfo(minimum)
                                         actionName:actionName
                                               read:read
                                              write:write];
  field.port =
    DEPort(field.port.identifier, label, DEFloatTypeInfo(minimum, DEValueSubtypeFloat::CharacterSpacing), nil);
  field.controller.ports = @[ field.port ];
  [field.controller onPortsChange];
  return field;
}

- (DEDeviceBuilderField *)_checkboxWithKey:(NSString *)key
                                     label:(NSString *)label
                                actionName:(NSString *)actionName
                                      read:(BOOL (^)(DECustomDeviceDraft *draft))read
                                     write:(void (^)(DECustomDeviceDraft *draft, BOOL on))write
{
  return [self _fieldWithKey:key
    label:label
    typeInfo:[DETypeInfo typeInfoWithType:DEValueType::BOOLEAN]
    actionName:actionName
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithBool:read(draft)];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      write(draft, value.boolValue);
    }];
}

- (NSView<DEInspectorRow> *)_row:(NSString *)key
{
  return _fieldsByKey[key].controller.row;
}

#pragma mark - Sections

- (void)_makeDeviceFields
{
  [self _fieldWithKey:@"name"
    label:NSLocalizedString(@"Name", nil)
    typeInfo:[DETypeInfo typeInfoWithType:DEValueType::STRING]
    actionName:NSLocalizedString(@"Rename Device", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithString:draft.displayName ?: @""];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.displayName = value.stringValue ?: @"";
    }];

  [self _choiceFieldWithKey:@"type"
    label:NSLocalizedString(@"Type", nil)
    actionName:NSLocalizedString(@"Change Type", nil)
    choices:^NSArray<NSArray *> *(DECustomDeviceDraft *draft) {
      return DEDeviceTypes();
    }
    value:^id(DECustomDeviceDraft *draft) {
      return draft.type;
    }
    setValue:^(DECustomDeviceDraft *draft, NSString *type) {
      [draft setTypeWithDefaults:type];
    }];

  [self _choiceFieldWithKey:@"platform"
    label:NSLocalizedString(@"Platform", nil)
    actionName:NSLocalizedString(@"Change Platform", nil)
    choices:^NSArray<NSArray *> *(DECustomDeviceDraft *draft) {
      return DEPlatforms();
    }
    value:^id(DECustomDeviceDraft *draft) {
      return draft.platform;
    }
    setValue:^(DECustomDeviceDraft *draft, NSString *platform) {
      draft.platform = platform;
    }];

  [self _fieldWithKey:@"modelID"
    label:NSLocalizedString(@"Model ID", nil)
    typeInfo:[DETypeInfo typeInfoWithType:DEValueType::STRING]
    actionName:NSLocalizedString(@"Change Model ID", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithString:draft.deviceIdentifier ?: @""];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.deviceIdentifier =
        [value.stringValue ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }];
  _fieldsByKey[@"modelID"].controller.row.toolTip =
    NSLocalizedString(@"The model identifier the Device Info patch reports, like iPhone17,3. Optional.", nil);
}

- (void)_makeScreenFields
{
  [self _fieldWithKey:@"screenSize"
    label:NSLocalizedString(@"Size", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC2, DEValueSubtypeFloat::Size)
    actionName:NSLocalizedString(@"Change Screen Size", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return DEVec2(draft.screenSize.width, draft.screenSize.height);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      const DEFloatVec2 size = value.floatVec2Value;
      draft.screenSize = CGSizeMake(std::max((CGFloat)size.x, (CGFloat)1), std::max((CGFloat)size.y, (CGFloat)1));
    }];
  _fieldsByKey[@"screenSize"].controller.row.toolTip =
    NSLocalizedString(@"In points, as the device is held in its default orientation.", nil);

  [self _scaleFieldWithKey:@"scale"
    label:NSLocalizedString(@"Scale", nil)
    minimum:0.1
    actionName:NSLocalizedString(@"Change Scale", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithFloat:draft.screenScale];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.screenScale = std::max((CGFloat)value.floatValue, (CGFloat)0.1);
    }];

  _pixelsLabel = [NSTextField labelWithString:@""];
  _pixelsLabel.font = DERowFont();
  _pixelsLabel.textColor = [NSColor deTextSecondary];
  _pixelsRow = [[DEDeviceBuilderRow alloc] initWithLabel:NSLocalizedString(@"Pixels", nil) content:_pixelsLabel];

  [self _fieldWithKey:@"cornerRadius"
    label:NSLocalizedString(@"Corner Radius", nil)
    typeInfo:DEFloatTypeInfo(0)
    actionName:NSLocalizedString(@"Change Corner Radius", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithFloat:draft.cornerRadius];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.cornerRadius = std::max((CGFloat)value.floatValue, (CGFloat)0);
    }];

  _presetPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
  _presetPopUp.controlSize = NSControlSizeSmall;
  _presetPopUp.font = DERowFont();
  _presetPopUp.toolTip =
    NSLocalizedString(@"Copies a built-in device's screen size, scale, corner radius and safe areas.", nil);
  [_presetPopUp addItemWithTitle:NSLocalizedString(@"A Built-In Device", @"Pull-down title in the device builder")];
  _matchRow = [[DEDeviceBuilderRow alloc] initWithLabel:NSLocalizedString(@"Match", nil)
                                                content:DEHorizontalStack(@[ _presetPopUp ], 0)];
}

- (void)_makeFrameFields
{
  NSButton *addFrame = DEButton(NSLocalizedString(@"Add Frame Image…", nil), self, @selector(_addColor:));
  addFrame.toolTip =
    NSLocalizedString(@"Choose a picture of the device. Each picture is a color frame, named after the file.", nil);
  _addFrameRow = [[DEDeviceBuilderRow alloc] initWithLabel:nil content:DEHorizontalStack(@[ addFrame ], 0)];

  [self _fieldWithKey:@"screenAt"
    label:NSLocalizedString(@"Screen At", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC2, DEValueSubtypeFloat::Position)
    actionName:NSLocalizedString(@"Move Screen", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      const CGRect rect = draft.screenRectInImage;
      return DEVec2(rect.origin.x, rect.origin.y);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      CGRect rect = draft.screenRectInImage;
      rect.origin = CGPointMake(value.floatVec2Value.x, value.floatVec2Value.y);
      [draft setScreenRectInImage:rect];
    }];
  _fieldsByKey[@"screenAt"].controller.row.toolTip =
    NSLocalizedString(@"The screen's top-left corner on the frame image, in its pixels.", nil);

  [self _fieldWithKey:@"screenOnFrame"
    label:NSLocalizedString(@"Screen Size", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC2, DEValueSubtypeFloat::Size)
    actionName:NSLocalizedString(@"Resize Screen", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      const CGRect rect = draft.screenRectInImage;
      return DEVec2(rect.size.width, rect.size.height);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      // The screen keeps its proportions and its center: a new height sets the width that goes with it.
      const CGRect rect = draft.screenRectInImage;
      const DEFloatVec2 size = value.floatVec2Value;
      CGFloat width = size.x;
      if (std::fabs(size.x - rect.size.width) < 0.001 && std::fabs(size.y - rect.size.height) >= 0.001 &&
          rect.size.height > 0) {
        width = size.y * rect.size.width / rect.size.height;
      }
      [draft setScreenRectInImage:CGRectInset(rect, (rect.size.width - std::max(width, (CGFloat)1)) / 2, 0)];
    }];
  _fieldsByKey[@"screenOnFrame"].controller.row.toolTip =
    NSLocalizedString(@"The screen's size on the frame image, in its pixels. It keeps the screen's proportions.", nil);

  NSButton *detect = DEButton(NSLocalizedString(@"Find Screen", nil), self, @selector(_detectScreen:));
  detect.toolTip =
    NSLocalizedString(@"Places the screen on the frame image's transparent opening and matches its corners.", nil);
  NSButton *center = DEButton(NSLocalizedString(@"Center", nil), self, @selector(_centerScreen:));
  center.toolTip = NSLocalizedString(@"Centers the screen on the frame image.", nil);
  _placeScreenRow = [[DEDeviceBuilderRow alloc] initWithLabel:nil content:DEHorizontalStack(@[ detect, center ], 6)];

  _frameNoteRow = [[DEDeviceBuilderRow alloc] initWithNote:@"" icon:nil tint:nil];
}

- (void)_makeSafeAreaFields
{
  [self _fieldWithKey:@"portraitSafeArea"
    label:NSLocalizedString(@"Portrait", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC4, DEValueSubtypeFloat::Edges)
    actionName:NSLocalizedString(@"Change Safe Area", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return DEEdges(draft.portraitSafeArea);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.portraitSafeArea = DEInsetsFromEdges(value);
    }];
  [self _fieldWithKey:@"landscapeSafeArea"
    label:NSLocalizedString(@"Landscape", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC4, DEValueSubtypeFloat::Edges)
    actionName:NSLocalizedString(@"Change Safe Area", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return DEEdges(draft.landscapeSafeArea);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.landscapeSafeArea = DEInsetsFromEdges(value);
    }];
  _safeAreaNoteRow = [[DEDeviceBuilderRow alloc]
    initWithNote:NSLocalizedString(@"In points, inside the screen as it is held: top, right, bottom and left.", nil)
            icon:nil
            tint:nil];
}

- (void)_makeOrientationFields
{
  for (NSArray *pair in DEOrientations()) {
    const NSInteger orientation = [pair[1] integerValue];
    [self _checkboxWithKey:[NSString stringWithFormat:@"supports%ld", (long)orientation]
      label:pair[0]
      actionName:NSLocalizedString(@"Change Orientations", nil)
      read:^BOOL(DECustomDeviceDraft *draft) {
        return (draft.supportedOrientations & (1 << orientation)) != 0;
      }
      write:^(DECustomDeviceDraft *draft, BOOL on) {
        DECustomDeviceOrientationMask mask = draft.supportedOrientations;
        mask = on ? (mask | (1 << orientation)) : (mask & ~(1 << orientation));
        draft.supportedOrientations = mask;
        // Keep the default among the supported orientations when there is one to move to.
        if (!(mask & (1 << draft.defaultOrientation)) && mask != 0) {
          // First the same one turned around, which leaves the screen as it is on the frame.
          NSInteger next = 3 - draft.defaultOrientation;
          for (NSInteger o = 0; !(mask & (1 << next)); o++) {
            next = o;
          }
          [draft selectDefaultOrientation:(DECustomDeviceOrientation)next];
        }
      }];
  }

  DEDeviceBuilderField *defaultOrientation = [self _choiceFieldWithKey:@"defaultOrientation"
    label:NSLocalizedString(@"Default", nil)
    actionName:NSLocalizedString(@"Change Default Orientation", nil)
    choices:^NSArray<NSArray *> *(DECustomDeviceDraft *draft) {
      return DEOrientations();
    }
    value:^id(DECustomDeviceDraft *draft) {
      return @(draft.defaultOrientation);
    }
    setValue:^(DECustomDeviceDraft *draft, NSNumber *orientation) {
      [draft selectDefaultOrientation:(DECustomDeviceOrientation)orientation.integerValue];
    }];
  defaultOrientation.controller.row.toolTip = NSLocalizedString(
    @"The orientation the frame images show the device in. The screen size is entered as it looks in it.", nil);
}

- (void)_makeHandsFields
{
  [self _choiceFieldWithKey:@"hands"
    label:NSLocalizedString(@"Hands", nil)
    actionName:NSLocalizedString(@"Change Hands", nil)
    choices:^NSArray<NSArray *> *(DECustomDeviceDraft *draft) {
      return DEHandsChoices(draft);
    }
    value:^id(DECustomDeviceDraft *draft) {
      return @(draft.hands);
    }
    setValue:^(DECustomDeviceDraft *draft, NSNumber *choice) {
      draft.hands = (DECustomDeviceHands)choice.integerValue;
      [draft applySuggestedHandsLayout];
    }];

  [self _scaleFieldWithKey:@"handsScale"
    label:NSLocalizedString(@"Size", nil)
    minimum:0.01
    actionName:NSLocalizedString(@"Resize Hands", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return [DEValue valueWithFloat:draft.handsScale];
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.handsScale = std::max((CGFloat)value.floatValue, (CGFloat)0.01);
    }];

  _fitHandsButton = DEButton(NSLocalizedString(@"Fit to Screen", nil), self, @selector(_suggestHands:));
  _fitHandsButton.toolTip = NSLocalizedString(@"Sizes and places the hands for this screen.", nil);
  _fitHandsRow = [[DEDeviceBuilderRow alloc] initWithLabel:nil content:DEHorizontalStack(@[ _fitHandsButton ], 0)];

  [self _fieldWithKey:@"handsOffset"
    label:NSLocalizedString(@"Offset", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC2, DEValueSubtypeFloat::Position)
    actionName:NSLocalizedString(@"Move Hands", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return DEVec2(draft.handsOffset.width, draft.handsOffset.height);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.handsOffset = CGSizeMake(value.floatVec2Value.x, value.floatVec2Value.y);
    }];

  [self _checkboxWithKey:@"handsOnTop"
    label:NSLocalizedString(@"In Front", nil)
    actionName:NSLocalizedString(@"Change Hands", nil)
    read:^BOOL(DECustomDeviceDraft *draft) {
      return draft.handsOnTop;
    }
    write:^(DECustomDeviceDraft *draft, BOOL on) {
      draft.handsOnTop = on;
    }];
  _fieldsByKey[@"handsOnTop"].controller.row.toolTip = NSLocalizedString(@"Draws the hands over the device.", nil);

  _handsNoteRow = [[DEDeviceBuilderRow alloc]
    initWithNote:NSLocalizedString(
                   @"In Preview, drag the hands to move them, or the dot at their corner to resize them.", nil)
            icon:nil
            tint:nil];
}

- (void)_makeShadowFields
{
  [self _checkboxWithKey:@"shadow"
    label:NSLocalizedString(@"Shadow", nil)
    actionName:NSLocalizedString(@"Change Shadow", nil)
    read:^BOOL(DECustomDeviceDraft *draft) {
      return draft.showsShadow;
    }
    write:^(DECustomDeviceDraft *draft, BOOL on) {
      draft.showsShadow = on;
      // A shadow needs an offset to show at all.
      if (on && draft.shadowOffset.width == 0 && draft.shadowOffset.height == 0) {
        draft.shadowOffset = CGSizeMake(0, -4.5);
      }
    }];
  _fieldsByKey[@"shadow"].controller.row.toolTip = NSLocalizedString(@"Draws a shadow under the device.", nil);

  [self _fieldWithKey:@"shadowOffset"
    label:NSLocalizedString(@"Shadow Offset", nil)
    typeInfo:DEVectorTypeInfo(DEValueType::VEC2, DEValueSubtypeFloat::Position)
    actionName:NSLocalizedString(@"Change Shadow", nil)
    read:^DEValue *(DECustomDeviceDraft *draft) {
      return DEVec2(draft.shadowOffset.width, draft.shadowOffset.height);
    }
    write:^(DECustomDeviceDraft *draft, DEValue *value) {
      draft.shadowOffset = CGSizeMake(value.floatVec2Value.x, value.floatVec2Value.y);
    }];

  [self _checkboxWithKey:@"mouseInput"
    label:NSLocalizedString(@"Pointer Input", nil)
    actionName:NSLocalizedString(@"Change Input", nil)
    read:^BOOL(DECustomDeviceDraft *draft) {
      return draft.mouseInput;
    }
    write:^(DECustomDeviceDraft *draft, BOOL on) {
      draft.mouseInput = on;
    }];
  _fieldsByKey[@"mouseInput"].controller.row.toolTip =
    NSLocalizedString(@"Prototypes on this device get a pointer instead of touches.", nil);
}

#pragma mark - Updating

- (void)setScreenPresets:(NSArray<DEDeviceInfo *> *)screenPresets
{
  // Load the view first: loading it makes the pop-up this fills.
  [self view];
  _screenPresets = [screenPresets copy];
  while (_presetPopUp.numberOfItems > 1) {
    [_presetPopUp removeItemAtIndex:1];
  }

  NSMutableDictionary<NSString *, NSMenu *> *menus = [NSMutableDictionary dictionary];
  for (DEDeviceInfo *device in _screenPresets) {
    NSString *type = device.type.lowercaseString ?: @"";
    NSMenu *menu = menus[type];
    if (!menu) {
      NSArray<NSArray *> *types = DEDeviceTypes();
      const NSInteger index = DEIndexOfValue(types, type);
      NSString *title = index < (NSInteger)types.count ? types[index][0] : type.capitalizedString;
      menu = [[NSMenu alloc] initWithTitle:title];
      menus[type] = menu;
      NSMenuItem *group = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
      group.submenu = menu;
      [_presetPopUp.menu addItem:group];
    }
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:device.displayName ?: @""
                                                  action:@selector(_presetChosen:)
                                           keyEquivalent:@""];
    item.target = self;
    item.representedObject = device;
    item.toolTip = device.toolTip;
    [menu addItem:item];
  }
}

- (void)updateWithDraft:(DECustomDeviceDraft *)draft
      selectedColorName:(nullable NSString *)selectedColorName
                 issues:(NSArray<DECustomDeviceIssue *> *)issues
{
  [self view];
  _draft = [draft copy];
  _selectedColorName = [selectedColorName copy];

  for (DEDeviceBuilderField *field in _fields) {
    [self _showValueOfField:field];
  }
  [self _updateIssues:issues];
  [self _updateColors];
  [self _updateDimensions];
  _fitHandsButton.enabled = draft.hands == DECustomDeviceHandsPhone || draft.hands == DECustomDeviceHandsTablet;
  [self _updateRows];
}

- (void)_updateDimensions
{
  DECustomDeviceDraft *draft = _draft;
  _pixelsLabel.stringValue =
    [NSString stringWithFormat:NSLocalizedString(@"%@ × %@ px", @"Device builder: screen size in pixels"),
                               DEFormatNumber(draft.screenSize.width * draft.screenScale, 1),
                               DEFormatNumber(draft.screenSize.height * draft.screenScale, 1)];
  NSString *note;
  if (draft.hasFrameImage) {
    const CGSize offset = draft.deviceImageOffset;
    const NSEdgeInsets insets = draft.deviceInsets;
    note = [NSString
      stringWithFormat:NSLocalizedString(
                         @"In the frame image's pixels. The frame is %@ × %@ px. The viewer gets image scale %@, "
                         @"offset %@, %@ and insets %@ %@ %@ %@.",
                         @"Device builder: derived device values"),
                       DEFormatNumber(draft.frameImagePixelSize.width, 0),
                       DEFormatNumber(draft.frameImagePixelSize.height, 0),
                       DEFormatNumber(draft.deviceImageScale, 4),
                       DEFormatNumber(offset.width, 1),
                       DEFormatNumber(offset.height, 1),
                       DEFormatNumber(insets.top, 1),
                       DEFormatNumber(insets.left, 1),
                       DEFormatNumber(insets.bottom, 1),
                       DEFormatNumber(insets.right, 1)];
  } else {
    note = NSLocalizedString(
      @"Add a picture of the device with a transparent opening where the screen goes, then line the screen up with it.",
      nil);
  }
  // The note wraps, so a new one can change its row's height.
  if (![_frameNoteRow.noteField.stringValue isEqualToString:note]) {
    _frameNoteRow.noteField.stringValue = note;
    _inspectorView.needsLayout = YES;
  }
}

/// Tells a field's editor the draft's value, if it changed.
- (void)_showValueOfField:(DEDeviceBuilderField *)field
{
  DECustomDeviceDraft *draft = _draft;
  if (!draft) {
    return;
  }
  if (field.options) {
    NSArray<NSString *> *options = field.options(draft);
    if (![field.port.editorData.enumOptions isEqualToArray:options]) {
      field.port = DEPort(field.port.identifier, field.port.name ?: @"", field.port.typeInfo, options);
      field.controller.ports = @[ field.port ];
      [field.controller onPortsChange];
      field.shownValue = nil;
    }
  }
  DEValue *value = field.read(draft);
  if ([value isEqual:field.shownValue]) {
    return;
  }
  field.shownValue = value;
  [field.controller onValueChange:value];
  // After the first value, as DEInspectorViewController sets it: vector rows read their values when they get it. It
  // styles the fields as unpublished.
  if (field.controller.bindingInfo != _unbound) {
    field.controller.bindingInfo = _unbound;
  }
}

/// Shows the rows that apply to the draft.
- (void)_updateRows
{
  _rowsChanged = NO;
  DECustomDeviceDraft *draft = _draft;
  const BOOL hasFrame = draft.hasFrameImage;
  const BOOL hasHands = draft.hands != DECustomDeviceHandsNone;

  [self _section:_deviceSection
         setRows:@[ [self _row:@"name"], [self _row:@"type"], [self _row:@"platform"], [self _row:@"modelID"] ]];
  [self _section:_screenSection
         setRows:@[
           [self _row:@"screenSize"],
           [self _row:@"scale"],
           _pixelsRow,
           [self _row:@"cornerRadius"],
           _matchRow,
         ]];

  NSMutableArray<NSView<DEInspectorRow> *> *frameRows = [NSMutableArray arrayWithArray:_colorRows];
  [frameRows addObject:_addFrameRow];
  if (hasFrame) {
    [frameRows addObjectsFromArray:@[ [self _row:@"screenAt"], [self _row:@"screenOnFrame"], _placeScreenRow ]];
  }
  [frameRows addObject:_frameNoteRow];
  [self _section:_frameSection setRows:frameRows];

  [self _section:_safeAreaSection
         setRows:@[ [self _row:@"portraitSafeArea"], [self _row:@"landscapeSafeArea"], _safeAreaNoteRow ]];

  NSMutableArray<NSView<DEInspectorRow> *> *orientationRows = [NSMutableArray array];
  for (NSInteger orientation : {DECustomDeviceOrientationPortrait,
                                DECustomDeviceOrientationPortraitUpsideDown,
                                DECustomDeviceOrientationLandscapeLeft,
                                DECustomDeviceOrientationLandscapeRight}) {
    [orientationRows addObject:[self _row:[NSString stringWithFormat:@"supports%ld", (long)orientation]]];
  }
  [orientationRows addObject:[self _row:@"defaultOrientation"]];
  [self _section:_orientationSection setRows:orientationRows];

  NSMutableArray<NSView<DEInspectorRow> *> *handsRows = [NSMutableArray arrayWithObject:[self _row:@"hands"]];
  if (hasHands) {
    [handsRows addObjectsFromArray:@[
      [self _row:@"handsScale"],
      _fitHandsRow,
      [self _row:@"handsOffset"],
      [self _row:@"handsOnTop"],
      _handsNoteRow,
    ]];
  }
  [self _section:_handsSection setRows:handsRows];

  NSMutableArray<NSView<DEInspectorRow> *> *shadowRows = [NSMutableArray arrayWithObject:[self _row:@"shadow"]];
  if (draft.showsShadow) {
    [shadowRows addObject:[self _row:@"shadowOffset"]];
  }
  [self _section:_shadowSection setRows:shadowRows];
  [self _section:_inputSection setRows:@[ [self _row:@"mouseInput"] ]];

  if (_rowsChanged) {
    [self _updateKeyViewLoop];
    _inspectorView.needsLayout = YES;
  }
}

- (void)_section:(DEInspectorSectionView *)section setRows:(NSArray<NSView<DEInspectorRow> *> *)rows
{
  if (![section.stackView.rows isEqualToArray:rows]) {
    [section setRows:rows];
    _rowsChanged = YES;
  }
  // Each editor's controller goes between its row and the row's superview, as DEInspectorViewController places them:
  // its fields' actions reach the controller, and the controller's reach this inspector.
  for (DEDeviceBuilderField *field in _fields) {
    NSView *row = field.controller.row;
    if (row.superview == section.stackView && row.nextResponder != field.controller) {
      field.controller.nextResponder = row.nextResponder;
      row.nextResponder = field.controller;
    }
  }
}

/// Tab goes from field to field down the open sections.
- (void)_updateKeyViewLoop
{
  NSMutableArray<NSView *> *keyViews = [NSMutableArray array];
  for (DEInspectorSectionView *section in _inspectorView.sections) {
    if (section.hidden || !section.expanded) {
      continue;
    }
    for (NSView<DEInspectorRow> *row in section.stackView.rows) {
      for (DEDeviceBuilderField *field in _fields) {
        if (field.controller.row == row) {
          [keyViews addObjectsFromArray:field.controller.keyViews];
        }
      }
    }
  }
  for (NSUInteger i = 0; i < keyViews.count; i++) {
    keyViews[i].nextKeyView = keyViews[(i + 1) % keyViews.count];
  }
}

- (void)_updateIssues:(NSArray<DECustomDeviceIssue *> *)issues
{
  if ([issues isEqualToArray:_shownIssues]) {
    return;
  }
  _shownIssues = issues;
  NSMutableArray<DEDeviceBuilderRow *> *rows = [NSMutableArray array];
  for (DECustomDeviceIssue *issue in issues) {
    const BOOL error = issue.severity == DECustomDeviceIssueSeverityError;
    NSImage *icon =
      [NSImage imageWithSystemSymbolName:error ? @"xmark.octagon.fill" : @"exclamationmark.triangle.fill"
                accessibilityDescription:error ? NSLocalizedString(@"Error", nil) : NSLocalizedString(@"Warning", nil)];
    [rows addObject:[[DEDeviceBuilderRow alloc]
                      initWithNote:issue.message
                              icon:icon
                              tint:error ? [NSColor systemRedColor] : [NSColor systemYellowColor]]];
  }
  _issuesSection.hidden = rows.count == 0;
  [self _section:_issuesSection setRows:rows];
  _inspectorView.needsLayout = YES;
}

- (void)_updateColors
{
  for (NSTextField *field in _colorNameFields) {
    if (field.currentEditor && !_renamingColor) {
      // Rebuilding the rows would end the typing.
      return;
    }
  }
  if ([_shownDirectory isEqual:_draft.workingDirectoryURL] && [_shownVariants isEqualToArray:_draft.variants] &&
      (_shownDefaultName == _draft.defaultVariantName ||
       [_shownDefaultName isEqualToString:_draft.defaultVariantName ?: @""]) &&
      (_shownSelectedName == _selectedColorName || [_shownSelectedName isEqualToString:_selectedColorName ?: @""])) {
    return;
  }
  _shownDirectory = _draft.workingDirectoryURL;
  _shownVariants = [_draft.variants copy] ?: @[];
  _shownDefaultName = [_draft.defaultVariantName copy];
  _shownSelectedName = [_selectedColorName copy];
  if (_renamingColor) {
    return; // The color's row has the new name already.
  }

  NSMutableArray<DEDeviceBuilderRow *> *rows = [NSMutableArray array];
  NSMutableArray<NSTextField *> *nameFields = [NSMutableArray array];
  for (DECustomDeviceFrameVariant *variant in _draft.variants) {
    NSString *const name = variant.name;
    const BOOL selected = [name isEqualToString:_selectedColorName ?: @""];

    NSButton *thumbnail = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"photo"
                                                              accessibilityDescription:nil]
                                             target:self
                                             action:@selector(_selectColor:)];
    DELoadThumbnail(thumbnail, [_draft URLForFileName:variant.imageFileName ?: variant.overlayFileName]);
    thumbnail.bordered = NO;
    thumbnail.imageScaling = NSImageScaleProportionallyUpOrDown;
    thumbnail.identifier = name;
    thumbnail.accessibilityLabel = name;
    thumbnail.toolTip = NSLocalizedString(@"Show this color frame on the canvas", nil);
    thumbnail.wantsLayer = YES;
    thumbnail.layer.cornerRadius = 4;
    thumbnail.layer.borderWidth = selected ? 2 : 0;
    thumbnail.layer.borderColor = [NSColor controlAccentColor].CGColor;
    [thumbnail.widthAnchor constraintEqualToConstant:30].active = YES;
    [thumbnail.heightAnchor constraintEqualToConstant:30].active = YES;

    NSTextField *nameField = [NSTextField textFieldWithString:name];
    nameField.controlSize = NSControlSizeSmall;
    nameField.font = DERowFont();
    nameField.target = self;
    nameField.action = @selector(_colorNameChanged:);
    nameField.identifier = name;
    nameField.placeholderString = NSLocalizedString(@"Color frame name", nil);
    nameField.lineBreakMode = NSLineBreakByTruncatingTail;
    nameField.cell.scrollable = YES;
    // The name takes the row's spare width.
    [nameField setContentHuggingPriority:NSLayoutPriorityDefaultLow - 1
                          forOrientation:NSLayoutConstraintOrientationHorizontal];
    [nameField setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                        forOrientation:NSLayoutConstraintOrientationHorizontal];
    [nameFields addObject:nameField];

    NSButton *isDefault =
      [NSButton radioButtonWithTitle:NSLocalizedString(@"Default", @"The color frame a device shows first")
                              target:self
                              action:@selector(_defaultColorChanged:)];
    isDefault.controlSize = NSControlSizeSmall;
    isDefault.font = DERowFont();
    isDefault.identifier = name;
    isDefault.state = [name isEqualToString:_shownDefaultName ?: @""] ? NSControlStateValueOn : NSControlStateValueOff;

    NSPopUpButton *actions = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    actions.bordered = NO;
    actions.controlSize = NSControlSizeSmall;
    [actions addItemWithTitle:@""];
    actions.itemArray.firstObject.image =
      [NSImage imageWithSystemSymbolName:@"ellipsis.circle"
                accessibilityDescription:NSLocalizedString(@"Color frame actions", nil)];
    auto add = ^(NSString *title, DEColorMenuItem tag, BOOL on) {
      [actions addItemWithTitle:title];
      actions.lastItem.tag = tag;
      actions.lastItem.representedObject = name;
      actions.lastItem.target = self;
      actions.lastItem.action = @selector(_colorAction:);
      actions.lastItem.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    };
    add(NSLocalizedString(@"Choose Frame Image…", nil), DEColorMenuItemChooseFrame, NO);
    [actions.menu addItem:[NSMenuItem separatorItem]];
    add(NSLocalizedString(@"Draw Frame Over Screen", nil),
        DEColorMenuItemOverlayIsFrame,
        variant.overlayFileName && [variant.overlayFileName isEqualToString:variant.imageFileName ?: @""]);
    add(NSLocalizedString(@"Choose Image Over Screen…", nil),
        DEColorMenuItemChooseOverlay,
        variant.overlayFileName && ![variant.overlayFileName isEqualToString:variant.imageFileName ?: @""]);
    add(NSLocalizedString(@"Nothing Over Screen", nil), DEColorMenuItemNoOverlay, variant.overlayFileName == nil);
    [actions.menu addItem:[NSMenuItem separatorItem]];
    add(NSLocalizedString(@"Remove Color Frame", nil), DEColorMenuItemRemove, NO);
    actions.toolTip = NSLocalizedString(@"Images for this color frame", nil);

    for (NSView *view in @[ isDefault, actions ]) {
      [view setContentHuggingPriority:NSLayoutPriorityDefaultHigh
                       forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    NSStackView *content = DEHorizontalStack(@[ thumbnail, nameField, isDefault, actions ], 6);
    content.distribution = NSStackViewDistributionFill;
    DEDeviceBuilderRow *row = [[DEDeviceBuilderRow alloc] initWithLabel:nil content:content];
    row.spansLabelColumn = YES;
    [rows addObject:row];
  }
  _colorRows = rows;
  _colorNameFields = nameFields;
}

#pragma mark - DEInspectorSectionViewDelegate

- (void)onArrowClickInSection:(DEInspectorSectionView *)section
{
  section.expanded = !section.expanded;
  NSMutableSet<NSString *> *collapsed =
    [NSMutableSet setWithArray:[NSUserDefaults.standardUserDefaults stringArrayForKey:kDECollapsedSectionsKey] ?: @[]];
  if (section.expanded) {
    [collapsed removeObject:section.identifier];
  } else if (section.identifier) {
    [collapsed addObject:section.identifier];
  }
  [NSUserDefaults.standardUserDefaults setObject:[collapsed.allObjects sortedArrayUsingSelector:@selector(compare:)]
                                          forKey:kDECollapsedSectionsKey];
  [self _updateKeyViewLoop];
  _inspectorView.needsLayout = YES;
}

#pragma mark - Row controller actions

// The actions the tool's row controllers send up the responder chain, which DEInspectorActionHandler takes for the main
// inspector. The value changes set the draft. The others, for publishing and clicks on published ports, have nothing
// to do here, but an action no responder takes is reported as a bug.

- (nullable DEDeviceBuilderField *)_fieldOfController:(id<DEInspectorRowController>)rowController
{
  if (![rowController conformsToProtocol:@protocol(DEInspectorPortRowController)]) {
    return nil;
  }
  DEPortModel *port = ((id<DEInspectorPortRowController>)rowController).ports.firstObject;
  return port ? _fieldsByPortID[@(port.identifier)] : nil;
}

/// Sets a field's value as one undo step. Typing and stepping with the arrow keys coalesce, as the inspector's do.
- (void)_setValue:(nullable DEValue *)value ofField:(nullable DEDeviceBuilderField *)field coalesce:(BOOL)coalesce
{
  if (!value || !field || !_draft) {
    return;
  }
  if (!coalesce) {
    [self _endEditing]; // A pop-up or a checkbox.
  }
  // Leaving a field sends its value again, which is nothing to undo.
  DEValue *const old = field.read(_draft);
  if ([value isEqual:old]) {
    return;
  }
  // Show what the draft takes, which can differ from what was entered, such as a size of 0.
  field.shownValue = nil;
  DEDeviceBuilderWrite write = field.write;
  [_delegate inspector:self
           changeDraft:^(DECustomDeviceDraft *draft) {
             write(draft, value);
           }
            actionName:field.actionName
           coalesceKey:coalesce ? field.key : nil];
  // A field being edited has an undo history of its own, which would bring back the text but not the draft: what the
  // draft took is undone with the draft.
  NSTextView *const editor = DESafeCastToClass(self.view.window.firstResponder, NSTextView);
  if (editor.undoManager != self.view.window.undoManager && ![old isEqual:field.read(_draft)]) {
    [editor breakUndoCoalescing];
    [editor.undoManager removeAllActions];
  }
}

- (void)_setComponent:(NSUInteger)index
              toValue:(nullable DEValue *)component
              ofField:(nullable DEDeviceBuilderField *)field
{
  DECustomDeviceDraft *draft = _draft;
  if (!component || !field || !draft) {
    return;
  }
  [self _setValue:[field.read(draft) valueBySettingComponent:index toValue:component] ofField:field coalesce:YES];
}

- (void)onValueChange:(DEValue *)value
        rowController:(id<DEInspectorPortRowController>)rowController
                range:(NSRange)range
{
  [self _setValue:value ofField:[self _fieldOfController:rowController] coalesce:YES];
}

- (void)onValueChange:(DEValue *)value rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _setValue:value ofField:[self _fieldOfController:rowController] coalesce:YES];
}

- (void)onValueChange:(DEValue *)value
         subportIndex:(NSUInteger)subportIndex
        rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _setComponent:subportIndex toValue:value ofField:[self _fieldOfController:rowController]];
}

- (void)onValuesChanged:(NSDictionary<NSNumber *, DEValue *> *)values
           subportIndex:(NSUInteger)subportIndex
          rowController:(id<DEInspectorPortRowController>)rowController
{
  DEDeviceBuilderField *field = [self _fieldOfController:rowController];
  [self _setComponent:subportIndex toValue:values[@(field.port.identifier)] ofField:field];
}

- (void)onValuesChanged:(NSDictionary<NSNumber *, DEValue *> *)values
          rowController:(id<DEInspectorPortRowController>)rowController
{
  DEDeviceBuilderField *field = [self _fieldOfController:rowController];
  [self _setValue:values[@(field.port.identifier)] ofField:field coalesce:YES];
}

- (void)onSizeChanged:(NSDictionary<NSNumber *, DEValue *> *)values
         subportIndex:(NSUInteger)subportIndex
        rowController:(id<DEInspectorPortRowController>)rowController
{
  [self onValuesChanged:values subportIndex:subportIndex rowController:rowController];
}

- (void)onCheckboxChange:(BOOL)selected rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _setValue:[DEValue valueWithBool:selected] ofField:[self _fieldOfController:rowController] coalesce:NO];
}

- (void)onEnumChange:(NSInteger)value rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _setValue:[DEValue valueWithInteger:value] ofField:[self _fieldOfController:rowController] coalesce:NO];
}

- (void)valueDidBeginScrubbing
{
  if (_scrubbing) {
    return;
  }
  // A scrub is one undo step, as in the inspector.
  _scrubbing = YES;
  [[DRCursor resizeLeftRightCursor] push];
  [_delegate inspectorWillBeginChange:self];
}

- (void)valueDidEndScrubbing
{
  if (!_scrubbing) {
    return;
  }
  _scrubbing = NO;
  [DRCursor pop];
  [_delegate inspectorDidEndChange:self];
}

- (void)valueDidEndEditingFromPopover
{
  [self valueDidEndScrubbing];
}

- (void)onBeginEditingForRowController:(id<DEInspectorRowController>)rowController
{
}

- (void)onEndEditingForRowController:(id<DEInspectorRowController>)rowController
{
  // The field shows what was typed; show what the draft took instead.
  if (DEDeviceBuilderField *field = [self _fieldOfController:rowController]) {
    field.shownValue = nil;
    [self _showValueOfField:field];
  }
}

- (void)onConstrainAspectRatioChange:(BOOL)constrainAspectRatio
                    forRowController:(id<DEInspectorRowController>)rowController
{
}

- (void)onPublishPortForRowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)onUnpublishPortForRowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)onPublishSubport:(NSUInteger)subportIndex rowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)onUnpublishSubport:(NSUInteger)subportIndex rowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)onLabelClickForRowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)onValueClickForRowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)onSubportClick:(NSUInteger)subportIndex rowController:(id<DEInspectorPortRowController>)rowController
{
}

- (void)didClickDisabledInspector
{
}

#pragma mark - Actions

/// Takes a value still being typed. A focused field keeps its text whatever changes, and would put it back over a change
/// made meanwhile when it loses focus.
- (void)_endEditing
{
  NSWindow *const window = self.view.window;
  if ([window.firstResponder isKindOfClass:[NSText class]]) {
    [window makeFirstResponder:nil];
  }
}

/// Ends editing, and returns the name the color frame has then: the one being typed, if it was being renamed.
- (NSString *)_nameAfterEditingOfColor:(NSString *)name
{
  const NSUInteger index = [[_draft.variants valueForKey:@"name"] indexOfObject:name];
  [self _endEditing];
  return index < _draft.variants.count ? _draft.variants[index].name : name;
}

- (void)_change:(void (^)(DECustomDeviceDraft *draft))change name:(NSString *)name
{
  [self _endEditing];
  [_delegate inspector:self changeDraft:change actionName:name coalesceKey:nil];
}

- (void)_suggestHands:(id)sender
{
  [self
    _change:^(DECustomDeviceDraft *draft) {
      [draft applySuggestedHandsLayout];
    }
       name:NSLocalizedString(@"Fit Hands", nil)];
}

- (void)_presetChosen:(NSMenuItem *)sender
{
  DEDeviceInfo *device = sender.representedObject;
  if (![device isKindOfClass:[DEDeviceInfo class]]) {
    return;
  }
  // The other device's screen held portrait, then turned as this device's default orientation holds it: matching an
  // iPad, which starts in landscape, keeps a phone upright.
  const CGSize portrait = device.defaultScreenSize;
  [self
    _change:^(DECustomDeviceDraft *draft) {
      draft.screenSize = DECustomDeviceOrientationIsLandscape(draft.defaultOrientation)
        ? CGSizeMake(portrait.height, portrait.width)
        : portrait;
      draft.screenScale = device.screenScale;
      draft.cornerRadius = device.deviceCornerRadius;
      draft.portraitSafeArea = device.portraitSafeArea;
      draft.landscapeSafeArea = device.landscapeSafeArea;
    }
       name:NSLocalizedString(@"Match Screen", nil)];
}

- (void)_addColor:(id)sender
{
  [self _endEditing];
  [_delegate inspector:self chooseImageForColorNamed:nil overlay:NO];
}

- (void)_selectColor:(NSButton *)sender
{
  [_delegate inspector:self selectColorNamed:[self _nameAfterEditingOfColor:sender.identifier]];
}

- (void)_colorNameChanged:(NSTextField *)sender
{
  NSString *oldName = sender.identifier;
  NSString *newName = [sender.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  if ([newName isEqualToString:oldName] || newName.length == 0) {
    sender.stringValue = oldName;
    [self _updateColors]; // The rows waited for the typing to end. A frame can have loaded meanwhile.
    return;
  }
  if ([[_draft.variants valueForKey:@"name"] containsObject:newName]) {
    // Another color has the name; the rows find colors by name.
    NSBeep();
    sender.stringValue = oldName;
    return;
  }
  const BOOL selected = [_selectedColorName isEqualToString:oldName];
  // The rows stay: what was clicked to end the typing can be in one of them.
  _renamingColor = YES;
  NSStackView *const row = (NSStackView *)sender.superview;
  sender.stringValue = newName;
  [row.arrangedSubviews setValue:newName forKey:@"identifier"];
  row.arrangedSubviews.firstObject.accessibilityLabel = newName;
  [[(NSPopUpButton *)row.arrangedSubviews.lastObject itemArray] setValue:newName forKey:@"representedObject"];
  // Not through _change:, which would end the editing this is the end of.
  [_delegate inspector:self
           changeDraft:^(DECustomDeviceDraft *draft) {
             if ([draft.defaultVariantName isEqualToString:oldName]) {
               draft.defaultVariantName = newName;
             }
             NSMutableArray *variants = [draft.variants mutableCopy];
             for (NSUInteger i = 0; i < variants.count; i++) {
               if ([[variants[i] name] isEqualToString:oldName]) {
                 variants[i] = [variants[i] withName:newName];
               }
             }
             draft.variants = variants;
           }
            actionName:NSLocalizedString(@"Rename Color Frame", nil)
           coalesceKey:nil];
  if (selected) {
    [_delegate inspector:self selectColorNamed:newName];
  }
  _renamingColor = NO;
}

- (void)_defaultColorChanged:(NSButton *)sender
{
  NSString *name = [self _nameAfterEditingOfColor:sender.identifier];
  [self
    _change:^(DECustomDeviceDraft *draft) {
      draft.defaultVariantName = name;
    }
       name:NSLocalizedString(@"Change Default Color Frame", nil)];
}

- (void)_colorAction:(NSMenuItem *)sender
{
  NSString *name = [self _nameAfterEditingOfColor:sender.representedObject];
  switch ((DEColorMenuItem)sender.tag) {
    case DEColorMenuItemChooseFrame:
      [_delegate inspector:self chooseImageForColorNamed:name overlay:NO];
      break;
    case DEColorMenuItemChooseOverlay:
      [_delegate inspector:self chooseImageForColorNamed:name overlay:YES];
      break;
    case DEColorMenuItemOverlayIsFrame:
    case DEColorMenuItemNoOverlay: {
      const BOOL sameAsFrame = sender.tag == DEColorMenuItemOverlayIsFrame;
      [self
        _change:^(DECustomDeviceDraft *draft) {
          NSMutableArray<DECustomDeviceFrameVariant *> *variants = [draft.variants mutableCopy];
          for (NSUInteger i = 0; i < variants.count; i++) {
            if ([variants[i].name isEqualToString:name]) {
              variants[i] = [variants[i] withOverlayFileName:sameAsFrame ? variants[i].imageFileName : nil];
            }
          }
          draft.variants = variants;
        }
           name:NSLocalizedString(@"Change Image Over Screen", nil)];
      break;
    }
    case DEColorMenuItemRemove:
      [self
        _change:^(DECustomDeviceDraft *draft) {
          draft.variants = [draft.variants
            filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(DECustomDeviceFrameVariant *v, id b) {
              return ![v.name isEqualToString:name];
            }]];
        }
           name:NSLocalizedString(@"Remove Color Frame", nil)];
      break;
  }
}

- (void)_detectScreen:(id)sender
{
  [self _endEditing];
  [_delegate inspectorDetectScreen:self];
}

- (void)_centerScreen:(id)sender
{
  [self
    _change:^(DECustomDeviceDraft *draft) {
      const CGSize imageSize = draft.frameImagePixelSize;
      CGRect rect = draft.screenRectInImage;
      rect.origin = CGPointMake((imageSize.width - rect.size.width) / 2, (imageSize.height - rect.size.height) / 2);
      [draft setScreenRectInImage:rect];
    }
       name:NSLocalizedString(@"Center Screen", nil)];
}

@end

NS_ASSUME_NONNULL_END
