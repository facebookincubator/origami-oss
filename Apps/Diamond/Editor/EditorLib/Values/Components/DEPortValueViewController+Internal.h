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

#import <EditorLib/DEPortValueViewController.h>
#import <EditorModel/DEModel.h>

@class DEExtendableTextField;

NS_ASSUME_NONNULL_BEGIN

@interface DEPortValueViewController (Internal)

/// Whether the location is in a patch.
@property (nonatomic, readonly, assign) BOOL locationIsPatch;

/// Called when isExtended is set in order to call the next method if desired.
- (void)didSetIsExtended:(BOOL)isExtended withStyle:(const DEPortValueComponentStylingAttributes &)style;

/// Sets colors for the text field based on whether the port value view is extended.
/// The text field may not have been loaded yet.
- (void)setStyleForExtendableTextField:(nullable DEExtendableTextField *)valueTextField
                            isExtended:(BOOL)isExtended
                             baseStyle:(const DEPortValueComponentStylingAttributes &)baseStyle;

/// Whether this type supports custom sizing or always uses the default size. Defaults to NO.
+ (BOOL)supportsCustomSize;

/// Override this in your class if you need to apply style to your view.
- (void)applyStyle:(const DEPortValueComponentStylingAttributes &)style NS_REQUIRES_SUPER;

/// Override this in your class if you need to resize anything based on the view size.
- (void)viewSizeDidUpdate:(CGSize)viewSize withStyle:(const DEPortValueComponentStylingAttributes &)style;

/// Common default sizing used by multiple subclasses.
+ (CGSize)defaultSizeSingleTextFieldForPort:(DEPortModel *)port location:(DEPortValueLocation)location;
/// Common default sizing used by multiple subclasses.
+ (CGSize)defaultSizeVectorTextFieldForPort:(DEPortModel *)port location:(DEPortValueLocation)location;

/// Returns the custom size for child vector components. Basically divides the non-label space.
+ (std::optional<CGSize>)vectorChildCustomSizeForCustomSize:(std::optional<CGSize>)customSize
                                                       port:(DEPortModel *)port
                                                   location:(DEPortValueLocation)location
                                                 components:(NSUInteger)components;

/// Override in your class if you need to respond to value changes in a custom way.
- (void)valueDidUpdate;

@end

NS_ASSUME_NONNULL_END
