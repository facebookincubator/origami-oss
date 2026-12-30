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

#import <optional>

#import <AppKit/AppKit.h>
#import <EditorLib/DEComponentPortController.h>
#import <EditorLib/DEPortValueComponentStylingAttributes.h>
#import <Model/DEIdentifier.h>
#import <Utils/DDefines.h>

@class DEComponentIndexPath;
@class DEModelController;
@class DEPortBindingModel;
@class DEPortModel;
@class DEResourceManager;
@class DETypeInfo;
@class DEValue;
@class DEValueFormatter;

NS_ASSUME_NONNULL_BEGIN

@protocol DEPortValueViewControllerDelegate <NSObject>

- (void)closeExtendedValueView;
- (BOOL)canEditCurrentContainer;

@end

@interface DEPortValueViewController : NSViewController

D_INIT_AND_NEW_UNAVAILABLE
D_INIT_WITH_CODER_UNAVAILABLE
D_INIT_WITH_NIB_NAME_UNAVAILABLE

+ (nullable Class)valueTypeClass:(DEPortModel *)model;

// Returns nil if there is no port model or its value is hidden and overrideHiddenValue is NO.
// TODO: Remove style and add in port view layouts to init
- (nullable instancetype)initWithPort:(nullable DEPortModel *)model
                           identifier:(DEIdentifier)identifier
                              isInput:(BOOL)isInput
                             location:(DEPortValueLocation)location
                           customSize:(std::optional<CGSize>)customSize // Pass in size if known or custom
                         bindingModel:(nullable DEPortBindingModel *)bindingModel
                                style:(const DEPortValueComponentStylingAttributes &)style
                            component:(NSUInteger)component
                              editing:(BOOL)editing
                       editingSubport:(NSUInteger)editingSubport
                   currentContainerID:(DEIdentifier)currentContainerID
                      modelController:(nullable DEModelController *)modelController
                                 path:(DEComponentIndexPath *)path
                      resourceManager:(nullable DEResourceManager *)resourceManager
                       valueFormatter:(nullable DEValueFormatter *)valueFormatter
                  overrideHiddenValue:(BOOL)overrideHiddenValue
                  shouldOverrideValue:(BOOL)shouldOverrideValue
                        overrideValue:(nullable DEValue *)overrideValue NS_DESIGNATED_INITIALIZER;

@property (nonatomic, weak, nullable) id<DEPortValueViewControllerDelegate> portValueViewControllerDelegate;

@property (nonatomic, strong, nullable) DEValue *value;
@property (nonatomic, assign) BOOL isEditing;
@property (nonatomic, assign) BOOL isExtended;
@property (nonatomic, strong, nullable) NSColor *extendedViewBackgroundColor;

@property (nonatomic, readonly, strong) DEPortModel *port;
@property (nonatomic, readonly, strong) DEComponentIndexPath *path;
@property (nonatomic, readonly, weak, nullable) DEModelController *modelController;
@property (nonatomic, readonly, assign) BOOL isInput;
@property (nonatomic, readonly, assign) BOOL isBound;
@property (nonatomic, readonly, assign) DEPortValueLocation location;
@property (nonatomic, readonly, assign) BOOL isEnabled;
@property (nonatomic, readonly, assign) DEPortValueComponentStylingAttributes extendedStyle;
@property (nonatomic, readonly, strong) DETypeInfo *typeInfo;
/// The size to use for the containing view.
@property (nonatomic, readonly, assign) CGSize viewSize;

- (void)layoutDisplayValue;
- (NSArray<DEComponentIndexPath *> *)selectablePortPaths;
- (void)setEditing:(BOOL)isEditing withSubport:(NSUInteger)subport;
- (BOOL)isTabbable;
- (BOOL)isExtendable;

/// Whether to draw a border around the value view.
- (BOOL)isBordered;

/// Override in subclasses to configure the view when loaded.
- (void)subclassConfigureLoadedView;

/// Whether this supports simplified styling, used for example in the patch popover.
/// If so, then getStyling() will strip away many colors when in some contexts.
/// This defaults to YES and must be overridden in subclasses if unsupported.
+ (BOOL)supportsSimplifiedStyling;

/// Updates style
- (void)updateStyle:(const DEPortValueComponentStylingAttributes &)style;

/// A custom sizing for the port, if it is meant to size differently than the default sizing.
/// Override in subclass to adjust the contents of your view to viewSize after calling super.
@property (nonatomic, assign) std::optional<CGSize> customSize;

/// Updates the origin for the view.
- (void)updateViewOrigin:(CGPoint)origin;

/// The default size for a port model in the given location.
+ (CGSize)defaultSizeForPort:(DEPortModel *)port location:(DEPortValueLocation)location;

- (NSUInteger)componentIndexOfComponentView:(nullable NSView *)view;
- (nullable DEPortValueViewController *)getPortValueViewControllerForComponentIndex:(NSUInteger)componentIndex;

- (nullable DEPortValueViewController *)copyForExtendedWithResourceManager:(nullable DEResourceManager *)resourceManager
                                                            valueFormatter:(nullable DEValueFormatter *)valueFormatter
                                                        currentContainerID:(DEIdentifier)currentContainerID
                                                           modelController:(nullable DEModelController *)modelController
                                                            componentIndex:(NSUInteger)componentIndex;

@end

NS_ASSUME_NONNULL_END
