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

#import <utility>

#import <DEView/DEView.h>
#import <Inspector/DEInspectorRowContentDefaultLayout.h>
#import <Inspector/DEInspectorRowProtocol.h>
#import <OrigamiUICore/DEUIWithSizeConstraints.h>
#import <Utils/DDefines.h>

@protocol DEInspectorRowDelegate;

typedef NS_ENUM(NSInteger, DEInspectorRowLayoutType) {
  DEInspectorRowLayoutTypeHorizontal,
  DEInspectorRowLayoutTypeVertical,
};

typedef NS_ENUM(NSInteger, DEInspectorRowContext) {
  // Renders controls as designed for the inspector view
  DEInspectorRowContextDefault,
  // Renders controls as just the value field, no publishing buttons, no labels and no left margin
  DEInspectorRowContextPopover,
};

NS_ASSUME_NONNULL_BEGIN

D_FINAL_CLASS
@interface DEInspectorRow : DEView <DEInspectorRow>

D_INIT_AND_NEW_UNAVAILABLE

D_INIT_WITH_CODER_UNAVAILABLE

D_INIT_WITH_FRAME_UNAVAILABLE

- (instancetype)initWithLayoutType:(DEInspectorRowLayoutType)layoutType NS_DESIGNATED_INITIALIZER;

@property (nonatomic, assign) DEInspectorRowLayoutType rowLayout;

@property (nonatomic, assign) DEInspectorRowContext context;

@property (nonatomic, copy) NSString *label;

@property (nonatomic, copy) NSColor *labelColor;

@property (nonatomic, copy) NSArray<__kindof NSView<DEUIWithSizeConstraints> *> *values;

- (void)setValues:(NSArray<__kindof NSView<DEUIWithSizeConstraints> *> *)values
  canPublishComponents:(BOOL)canPublishComponents;

@property (nonatomic, copy) NSArray<__kindof NSView<DEUIWithSizeConstraints> *> *buttons;

/// The label column's least width; it grows with the row unless labelWidthIsFixed.
@property (nonatomic, assign) CGFloat labelWidth;
@property (nonatomic, assign) BOOL labelWidthIsFixed;
/// Whether values keep room for a publish button so they line up across rows. YES by default.
@property (nonatomic, assign) BOOL reservesPublishButtonSpace;

@property (nonatomic, weak) id<DEInspectorRowDelegate> delegate;

@property (nonatomic, strong) id<DEInspectorRowContentLayout> contentLayout;

- (const std::pair<BOOL, NSUInteger>)updatePublishButtonVisibility:(const CGPoint &)locationInWindow;

- (void)hidePublishButtons;

// When set to NO, this removes the publish buttons from the view and layout (rather than just changing their opacity temporarily).
// This is useful for views that don't show the port publishing buttons.
@property (nonatomic, assign) BOOL supportsPublishing;

@end

@protocol DEInspectorRowDelegate <NSObject>

// Whether this row supports port publishing at all. Defaults to YES, override implementation to
// return NO if port publishing is never supported for your row.
- (BOOL)rowSupportsPortPublishing:(DEInspectorRow *)row;

// Whether this row can currently publish port bindings, which could depend on the context. Depends
// on rowSupportsPortPublishing: and the current context.
- (BOOL)rowCanPublishPortBindings:(DEInspectorRow *)row;

// Whether the row should show the publish port button for the entire row.
- (BOOL)rowShouldShowPortPublishButton:(DEInspectorRow *)row;

// Is the whole row published
- (BOOL)rowIsPublished:(DEInspectorRow *)row;

// Is any part of the row published
- (BOOL)rowIsPartiallyPublished:(DEInspectorRow *)row;

// Is the row actually wired up to anything even if its in the patch graph
- (BOOL)rowIsPublishedWithIncomingConnection:(DEInspectorRow *)row;

// Whether you can click on the label for the port, generally to publish it.
- (BOOL)canClickLabelOfRow:(DEInspectorRow *)row;

- (BOOL)rowCanPublishComponents:(DEInspectorRow *)row;
- (BOOL)rowShouldShowPortPublishButton:(DEInspectorRow *)row forComponent:(NSUInteger)component;
- (BOOL)rowIsPublished:(DEInspectorRow *)row forComponent:(NSUInteger)component;
- (BOOL)rowIsPublishedWithIncomingConnection:(DEInspectorRow *)row forComponent:(NSUInteger)component;
- (BOOL)canClickComponent:(NSUInteger)component ofRow:(DEInspectorRow *)row;

- (void)onPublishRow:(DEInspectorRow *)row;
- (void)onPublishedRowClick:(DEInspectorRow *)row;
- (void)onPublishComponent:(NSUInteger)component ofRow:(DEInspectorRow *)row;
- (void)onPublishedComponentClick:(NSUInteger)component ofRow:(DEInspectorRow *)row;
- (void)onLabelClick:(DEInspectorRow *)row;
- (void)onValueClick:(DEInspectorRow *)row;
- (void)onComponentClick:(NSUInteger)component ofRow:(DEInspectorRow *)row;

- (BOOL)canEditCurrentContainer;
- (void)didClickDisabledInspector;

@end

NS_ASSUME_NONNULL_END
