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

#import "DEPortValueViewController.h"

#import <DEReportObjC/DEReportObjC.h>
#import <DesktopUIUtils/NSView+DEAdditions.h>
#import <EditorLib/DEAnchorValueViewController.h>
#import <EditorLib/DEAutocompleteValueViewController.h>
#import <EditorLib/DEAutocompleteVectorValueViewController.h>
#import <EditorLib/DECheckmarkValueViewController.h>
#import <EditorLib/DEColorValueViewController.h>
#import <EditorLib/DEConnectionValueViewController.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEnumValueViewController.h>
#import <EditorLib/DEFontValueViewController.h>
#import <EditorLib/DEInspectorPortModelMatching.h>
#import <EditorLib/DEJSONValueViewController.h>
#import <EditorLib/DELayerIDValueViewController.h>
#import <EditorLib/DEMediaValueViewController.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPortValueComponentResponder.h>
#import <EditorLib/DEPortValueViewController+Internal.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEPulseValueViewController.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DEStyle.h>
#import <EditorLib/DETextFieldValueViewController.h>
#import <EditorLib/DEVecValueViewController.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DEComponentIndexPath.h>
#import <Model/DEComposition.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortModel.h>
#import <Model/DEValueFormatter.h>
#import <OrigamiStyles/DEColor.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DSetterDefines.h>

#define ENABLE_PORT_VALUE_LOGGING 0

#if ENABLE_PORT_VALUE_LOGGING
#define DEPortValueLog(...) NSLog(__VA_ARGS__)
#else
#define DEPortValueLog(...)
#endif

@interface DEPortValueViewController () <DEPortValueObserver>
@end

@implementation DEPortValueViewController {
  BOOL _hasSetCustomSize;
  DEPortValueComponentStylingAttributes _style;
}

+ (Class)valueTypeClass:(DEPortModel *)model
{
  if (diamond::inspector::pulse(model)) {
    return [DEPulseValueViewController class];
  } else if (diamond::inspector::checkbox(model)) {
    return [DECheckmarkValueViewController class];
  } else if (model.typeInfo.type == DEValueType::VEC2 &&
             model.typeInfo.subtype.floatSubtype == DEValueSubtypeFloat::Anchor) {
    return [DEAnchorValueViewController class];
  } else if (diamond::inspector::color(model)) {
    return [DEColorValueViewController class];
  } else if (model.typeInfo.type == DEValueType::UNSTRUCTURED &&
             model.typeInfo.subtype.unstructuredSubtype == DEValueSubtypeUnstructured::Font) {
    // Font ports are UNSTRUCTURED(Font); route to the font picker, not the generic JSON editor.
    return [DEFontValueViewController class];
  } else if (model.typeInfo.type == DEValueType::UNSTRUCTURED &&
             model.typeInfo.subtype.unstructuredSubtype != DEValueSubtypeUnstructured::LayerID) {
    return [DEJSONValueViewController class];
  } else if (model.typeInfo.type == DEValueType::IMAGE || model.typeInfo.type == DEValueType::VIDEO ||
             model.typeInfo.type == DEValueType::SOUND || model.typeInfo.type == DEValueType::MODEL_3D) {
    return [DEMediaValueViewController class];
  } else if (model.typeInfo.type == DEValueType::STRING &&
             model.typeInfo.subtype.stringSubtype == DEValueSubtypeString::Font) {
    return [DEFontValueViewController class];
  } else if ((model.typeInfo.type == DEValueType::INTEGER &&
              model.typeInfo.subtype.integerSubtype == DEValueSubtypeInteger::Enum) ||
             (model.typeInfo.type == DEValueType::INTEGER &&
              model.typeInfo.subtype.integerSubtype == DEValueSubtypeInteger::PositionTypeEnum)) {
    return [DEEnumValueViewController class];
  } else if (model.typeInfo.type == DEValueType::UNSTRUCTURED &&
             model.typeInfo.subtype.unstructuredSubtype == DEValueSubtypeUnstructured::LayerID) {
    return [DELayerIDValueViewController class];
  } else if (model.typeInfo.type == DEValueType::VEC2 || model.typeInfo.type == DEValueType::VEC3 ||
             model.typeInfo.type == DEValueType::VEC4) {
    return [DEVecValueViewController class];
  } else if ((model.typeInfo.type == DEValueType::FLOAT
              // Make sure we don't match enum subtypes here
              || (model.typeInfo.type == DEValueType::INTEGER &&
                  model.typeInfo.subtype.integerSubtype != DEValueSubtypeInteger::Enum) ||
              model.typeInfo.type == DEValueType::STRING || model.typeInfo.type == DEValueType::BOOLEAN)) {
    return [DETextFieldValueViewController class];
  } else if (model.typeInfo.type == DEValueType::DIMENSION || model.typeInfo.type == DEValueType::SPACING) {
    return [DEAutocompleteValueViewController class];
  } else if (model.typeInfo.type == DEValueType::DIMENSION_VEC2 || model.typeInfo.type == DEValueType::SPACING_VEC2) {
    return [DEAutocompleteVectorValueViewController class];
  } else if (diamond::inspector::connection(model)) {
    return [DEConnectionValueViewController class];
  }

  return nil;
}

- (instancetype)initWithPort:(DEPortModel *)modelOrNil
                  identifier:(DEIdentifier)identifier
                     isInput:(BOOL)isInput
                    location:(DEPortValueLocation)location
                  customSize:(std::optional<CGSize>)customSize
                bindingModel:(DEPortBindingModel *)bindingModel
                       style:(const DEPortValueComponentStylingAttributes &)style
                   component:(NSUInteger)component
                     editing:(BOOL)editing
              editingSubport:(NSUInteger)editingSubport
          currentContainerID:(DEIdentifier)currentContainerID
             modelController:(DEModelController *)modelController
                        path:(DEComponentIndexPath *)path
             resourceManager:(DEResourceManager *)resourceManager
              valueFormatter:(DEValueFormatter *)valueFormatter
         overrideHiddenValue:(BOOL)overrideHiddenValue
         shouldOverrideValue:(BOOL)shouldOverrideValue
               overrideValue:(DEValue *)overrideValue
{
  DEPortModel *const model = modelOrNil;
  if (!model || (model.editorData.hiddenValue && !overrideHiddenValue)) {
    return nil;
  }

  self = [super initWithNibName:nil bundle:nil];
  if (!self) {
    return nil;
  }

  _modelController = modelController;
  _path = path;
  _port = model;

  _isInput = isInput;
  _isBound = [bindingModel isBoundToEntirePort];
  _location = location;
  _style = style;
  _typeInfo = model.typeInfo;

  DEPortValuesManager *manager = modelController.portValuesManager;
  DEValue *value = shouldOverrideValue ? overrideValue : manager.portValues[@(model.identifier)] ?: model.defaultValue;
  self.value = value;

  // Use custom size if supported or fallback to the default size.
  self.customSize = customSize;

  // If the location is the value inspector or a subport, it will handle recreating this view controller
  // so we don't need to listen to the port value manager to update the value here and if we were
  // to observe, we would write the currently observed loop index instead of the desired one!
  if (location == DEPortValueLocationPatch || location == DEPortValueLocationExtendedSubport) {
    [modelController.portValuesManager addObserver:self forPort:model.identifier];
  }

  return self;
}

- (void)dealloc
{
  [_modelController.portValuesManager removeObserver:self forPort:_port.identifier];
}

- (void)loadView
{
  const CGRect frame = (CGRect) {
    .origin = CGPointZero,
    .size = self.viewSize,
  };
  self.view = [[NSView alloc] initWithFrame:frame];
  self.view.wantsLayer = YES;
  [self subclassConfigureLoadedView];
}

- (void)subclassConfigureLoadedView
{
}

+ (BOOL)supportsSimplifiedStyling
{
  return YES;
}

- (void)viewDidLoad
{
  [super viewDidLoad];
  [self applyStyle:_style];
}

- (void)setPortValueViewControllerDelegate:(id<DEPortValueViewControllerDelegate>)portValueViewControllerDelegate
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(
    _portValueViewControllerDelegate, portValueViewControllerDelegate);
  _portValueViewControllerDelegate = portValueViewControllerDelegate;
}

- (BOOL)isEnabled
{
  BOOL hasDelegate = _portValueViewControllerDelegate != nil;
  BOOL canEdit = (!hasDelegate || (hasDelegate && [_portValueViewControllerDelegate canEditCurrentContainer]));
  return _isInput && !_isBound && canEdit;
}

- (void)portValuesManager:(DEPortValuesManager *)manager
       didChangePortValue:(DEValue *)value
        forPortIdentifier:(DEIdentifier)portId
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_value, value);

  DEReportMustFixIf(value && ![value isKindOfClass:[DEValue class]],
                    @"Invalid value set. %@ is not a valid DEValue",
                    value); // We've seen NSNull end up in this ivar and would like to catch it in the act
  DEReportMustFixIfNot(portId == self.port.identifier, @"Received update for port we shouldn't be subscribed to");

  [self setValue:value ?: self.port.defaultValue];
}

- (void)setValue:(DEValue *)value
{
  _value = value;

  [self valueDidUpdate];
  [self layoutDisplayValue];
}

- (void)updateStyle:(const DEPortValueComponentStylingAttributes &)style
{
  _style = style;
  [self applyStyle:_style];
}

- (void)setIsExtended:(BOOL)isExtended
{
  DSetterReturnIfSameValue(_isExtended, isExtended);
  _isExtended = isExtended;
  [self didSetIsExtended:isExtended withStyle:_style];
}

- (void)layoutDisplayValue
{
  DEReportMustFix(
    @"Must override %@ in your %@ subclass", NSStringFromSelector(_cmd), [DEPortValueViewController class]);
}

- (NSArray<DEComponentIndexPath *> *)selectablePortPaths
{
  NSMutableArray<DEComponentIndexPath *> *selectablePorts = [NSMutableArray array];

  if (auto valueViewController = DESafeCastToClass(self, DEVecValueViewController)) {
    NSUInteger subports = [valueViewController vectorCount];
    for (NSUInteger idx = 0; idx < subports; idx++) {
      [selectablePorts addObject:[DEComponentIndexPath responder:self.path.responder
                                                           patch:self.path.patch
                                                            port:self.path.port
                                                         subport:idx
                                                         isInput:self.isInput]];
    }
  } else if (DESafeCastToClass(self, DEAnchorValueViewController)) {
    // Anchor has 2 subports: X (0) and Y (1)
    for (NSUInteger idx = 0; idx < 2; idx++) {
      [selectablePorts addObject:[DEComponentIndexPath responder:self.path.responder
                                                           patch:self.path.patch
                                                            port:self.path.port
                                                         subport:idx
                                                         isInput:self.isInput]];
    }
  } else if (auto autocompleteValueViewController = DESafeCastToClass(self, DEAutocompleteVectorValueViewController)) {
    NSUInteger subports = [autocompleteValueViewController vectorCount];
    for (NSUInteger idx = 0; idx < subports; idx++) {
      [selectablePorts addObject:[DEComponentIndexPath responder:self.path.responder
                                                           patch:self.path.patch
                                                            port:self.path.port
                                                         subport:idx
                                                         isInput:self.isInput]];
    }
  } else {
    if ([self isTabbable]) {
      [selectablePorts addObject:self.path];
    }
  }

  return selectablePorts;
}

- (DEPortValueComponentStylingAttributes)extendedStyle
{
  DEPortValueComponentStylingAttributes result = _style;
  if (!deColorEnabled()) {
    result.parentBackground = [NSColor clearColor];
    result.fieldColor = [NSColor whiteColor];
    result.hoverForeground = [NSColor whiteColor];
  }
  result.textTruncationShadowColor = self.extendedViewBackgroundColor;
  return result;
}

- (void)setEditing:(BOOL)isEditing withSubport:(NSUInteger)subport
{
}

- (BOOL)isTabbable
{
  return NO;
}

- (NSUInteger)componentIndexOfComponentView:(NSView *)view
{
  return NSNotFound;
}

- (DEPortValueViewController *)getPortValueViewControllerForComponentIndex:(NSUInteger)componentIndex
{
  return nil;
}

- (BOOL)isExtendable
{
  // Subclasses should override where needed
  return NO;
}

- (BOOL)isBordered
{
  // Subclasses should override where needed.
  return NO;
}

- (void)updateViewOrigin:(CGPoint)origin
{
  CGRect frame = self.view.frame;
  frame.origin = origin;
  self.view.frame = frame;

  [self.view setNeedsLayout];
}

static inline BOOL optionalSizesAreEqual(const std::optional<CGSize> &a, const std::optional<CGSize> &b)
{
  if (!a.has_value()) {
    // If "a" does not have a value, then only equal if "b" also does not have a value.
    return !b.has_value();
  } else if (!b.has_value()) {
    // If "a" does have a value and "b" does not have a value, then they are not equal.
    return NO;
  } else {
    // Both "a" and "b" have a value, so compare the underlying value.
    return CGSizeEqualToSize(*a, *b);
  }
}

- (void)setCustomSize:(std::optional<CGSize>)customSize
{
  // Bail if setting custom size to the same value.
  if (_hasSetCustomSize && optionalSizesAreEqual(_customSize, customSize)) {
    return;
  }

  _customSize = customSize;
  _hasSetCustomSize = YES;

  // Determine whether to use custom size or default size.
  BOOL useCustomSize = YES;
  if (!_customSize.has_value() || ![self.class supportsCustomSize]) {
    // No custom size or this controller does not support it.
    useCustomSize = NO;
  } else if (_location == DEPortValueLocationExtendedSubport) {
    // If an extended controller, then only use if bigger than the extended size.
    const CGSize defaultSize = [self.class defaultSizeForPort:_port location:_location];
    useCustomSize = _customSize->width > defaultSize.width;
  }

  // Use the custom or default size.
  if (useCustomSize) {
    _viewSize = *_customSize;
  } else {
    _viewSize = [self.class defaultSizeForPort:_port location:_location];
  }

  if (self.isViewLoaded) {
    // Update the size of the view frame.
    CGRect frame = self.view.frame;
    frame.size = _viewSize;
    self.view.frame = frame;
    [self.view setNeedsLayout];

    // Let subclasses respond to view size changes.
    [self viewSizeDidUpdate:_viewSize withStyle:_style];

    [self layoutDisplayValue];
  }
}

+ (CGSize)defaultSizeForPort:(DEPortModel *)port location:(DEPortValueLocation)location
{
  // Subclasses should override where needed.
  DEReportMustFix(@"%@ must override the defaultSize method.", self.className);
  return {
    .height = 2 * deGrid,
    .width = 2 * deGrid,
  };
}

- (void)mouseUp:(NSEvent *)event
{
  // when currentcontainer is external component, shake unlink banner
  if (![_portValueViewControllerDelegate canEditCurrentContainer]) {
    [_modelController triedToEditCurrentContainerThatCannotBeEdited];
  }
}

- (DEPortValueViewController *)copyForExtendedWithResourceManager:(DEResourceManager *)resourceManager
                                                   valueFormatter:(DEValueFormatter *)valueFormatter
                                               currentContainerID:(DEIdentifier)currentContainerID
                                                  modelController:(DEModelController *)modelController
                                                   componentIndex:(NSUInteger)componentIndex
{
  Class portValueClass = [self class];
  DEPortValueViewController *const extendedValueViewController =
    [[portValueClass alloc] initWithPort:self.port
                              identifier:self.port.identifier
                                 isInput:self.isInput
                                location:DEPortValueLocationExtendedSubport
                              customSize:self.customSize
                            bindingModel:nil
                                   style:_style
                               component:componentIndex
                                 editing:NO
                          editingSubport:componentIndex
                      currentContainerID:currentContainerID
                         modelController:modelController
                                    path:self.path
                         resourceManager:resourceManager
                          valueFormatter:valueFormatter
                     overrideHiddenValue:NO
                     shouldOverrideValue:NO
                           overrideValue:nil];
  extendedValueViewController.isExtended = YES;
  extendedValueViewController.portValueViewControllerDelegate = self.portValueViewControllerDelegate;
  extendedValueViewController.extendedViewBackgroundColor = self.extendedViewBackgroundColor;
  return extendedValueViewController;
}

@end
