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

#import "DEInspectorRow.h"

#import <algorithm>
#import <utility>

#import <DEReportObjC/DEReportObjC.h>
#import <Inspector/DEInspectorPublishPortButton.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSArray+DAdditions.h>
#import <ViewUtils/DEGraphicsUtils.h>
#import <ViewUtils/DEMultiParameterAction.h>
#import <ViewUtils/NSTextField+DEAdditions.h>
#import <ViewUtils/NSView+BackingScaleFactor.h>

@interface _DEInspectorValueContainer : DEView <DEUIWithSizeConstraints>
- (instancetype)initWithValueView:(NSView<DEUIWithSizeConstraints> *)valueView
                 hasPublishButton:(BOOL)hasPublishButton NS_DESIGNATED_INITIALIZER;
- (nonnull instancetype)initWithFrame:(CGRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(nonnull NSCoder *)coder NS_UNAVAILABLE;
@property (nonatomic, readonly, strong) DEInspectorPublishPortButton *publishButton;
@property (nonatomic, readonly, strong) NSView<DEUIWithSizeConstraints> *valueView;
@property (nonatomic, assign) DEInspectorRowContext context;
@property (nonatomic, assign) BOOL reservesPublishButtonSpace;
@end

@implementation _DEInspectorValueContainer

- (instancetype)initWithValueView:(NSView<DEUIWithSizeConstraints> *)valueView hasPublishButton:(BOOL)hasPublishButton
{
  self = [super initWithFrame:CGRectZero];
  if (!self) {
    return nil;
  }

  _valueView = valueView;
  _reservesPublishButtonSpace = YES;
  [self addSubview:_valueView];
  if (hasPublishButton) {
    _publishButton = [[DEInspectorPublishPortButton alloc] initWithFrame:CGRectZero];
    _publishButton.hidden = YES;
    [self addSubview:_publishButton];
  }
  return self;
}

- (void)setContext:(DEInspectorRowContext)context
{
  DSetterReturnIfSameValue(_context, context);
  _context = context;
  [self setNeedsLayout];
}

- (void)setReservesPublishButtonSpace:(BOOL)reservesPublishButtonSpace
{
  DSetterReturnIfSameValue(_reservesPublishButtonSpace, reservesPublishButtonSpace);
  _reservesPublishButtonSpace = reservesPublishButtonSpace;
  [self setNeedsLayout];
}

#pragma mark - Properties

- (BOOL)wantsLayoutOnBackingScaleFactorChange
{
  return YES;
}

#pragma mark - Layout & Display

- (BOOL)_hasPublishButtonSpace
{
  return _context == DEInspectorRowContextDefault && _reservesPublishButtonSpace;
}

- (const origami::ui::core::SizeConstraints)sizeConstraints
{
  const BOOL renderPublishButtons = [self _hasPublishButtonSpace];
  origami::ui::core::SizeConstraints adjusted = _valueView.sizeConstraints;
  CGFloat adjustedMin = adjusted.width.min + ((renderPublishButtons ? kPublishButtonSize : CGSizeZero).width + 1);
  if (adjusted.width.isFixed() || adjustedMin > adjusted.width.max) {
    adjusted.width = adjustedMin;
  } else {
    adjusted.width.min = adjustedMin;
  }
  return adjusted;
}

- (void)layout
{
  [super layout];
  const CGRect bounds = self.bounds;
  const CGFloat scale = self.de_backingScaleFactor;
  const BOOL renderPublishButtons = [self _hasPublishButtonSpace];
  const CGRect publishButtonFrame = {
    .origin = {.x = CGRectGetMinX(bounds),
               .y = roundToPixelGrid(CGRectGetMidY(bounds) - (kPublishButtonSize.height / 2), scale)},
    .size = renderPublishButtons ? kPublishButtonSize : CGSizeZero};
  _publishButton.frame = publishButtonFrame;
  _valueView.frame = {.origin =
                        {
                          .x = CGRectGetMaxX(publishButtonFrame) + 1,
                          .y = CGRectGetMinY(bounds),
                        },
                      .size = {.width = CGRectGetMaxX(bounds) - (CGRectGetMaxX(publishButtonFrame) + 1),
                               .height = CGRectGetHeight(bounds)}};
}

@end

@implementation DEInspectorRow {
  NSTextField *_labelField;
  DEInspectorPublishPortButton *_rowPublishButton;
  NSTrackingArea *_publishTrackingArea;
  BOOL _canPublishSubports;
  NSArray<_DEInspectorValueContainer *> *_valueContainers;

  BOOL _mouseTracking;
  BOOL _mouseInside;
}

- (instancetype)init
{
  return [self initWithLayoutType:DEInspectorRowLayoutTypeHorizontal];
}

- (instancetype)initWithLayoutType:(DEInspectorRowLayoutType)layoutType
{
  self = [super initWithFrame:CGRectZero];
  if (!self) {
    return nil;
  }

  _rowLayout = layoutType;

  _rowPublishButton = [[DEInspectorPublishPortButton alloc] initWithFrame:CGRectZero];
  [_rowPublishButton addTarget:self
                        action:@selector(_onTogglePublishRow:)
              forControlEvents:DEControlEventMouseUpInside];
  _rowPublishButton.hidden = YES;
  [self addSubview:_rowPublishButton];

  _supportsPublishing = YES;

  _labelField = [[NSTextField alloc] initWithFrame:CGRectZero];
  _labelField.stringValue = @"";
  _labelField.editable = NO;
  _labelField.selectable = NO;
  _labelField.drawsBackground = NO;
  _labelField.bordered = NO;
  _labelField.font = [NSFont systemFontOfSize:11 weight:NSFontWeightRegular];
  _labelField.textColor = [NSColor deTextPrimary];
  _labelField.lineBreakMode = NSLineBreakByTruncatingTail;
  _labelField.allowsExpansionToolTips = YES;
  [self addSubview:_labelField];

  _labelWidth = 72;
  _reservesPublishButtonSpace = YES;

  _valueContainers = @[];
  _buttons = @[];
  _values = @[];

  [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:CGRectZero
                                                     options:(NSTrackingActiveInActiveApp | NSTrackingInVisibleRect |
                                                              NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved)
                                                       owner:self
                                                    userInfo:nil]];
  return self;
}

#pragma mark - Properties

- (BOOL)wantsLayoutOnBackingScaleFactorChange
{
  return YES;
}

- (void)setLabel:(NSString *)label
{
  _labelField.stringValue = label ?: @"";
}

- (NSString *)label
{
  return _labelField.stringValue;
}

- (void)setLabelColor:(NSColor *)labelColor
{
  _labelField.textColor = labelColor;
}

- (NSColor *)labelColor
{
  return _labelField.textColor;
}

NS_INLINE CGFloat contentLayoutPadding(const DEInspectorRowContext context)
{
  return context == DEInspectorRowContextPopover ? 12 : 2;
}

- (void)setContentLayout:(id<DEInspectorRowContentLayout>)contentLayout
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_contentLayout, contentLayout);
  _contentLayout = contentLayout;
  _contentLayout.padding = contentLayoutPadding(_context);
  [self setNeedsLayout:YES];
}

- (void)setContext:(DEInspectorRowContext)context
{
  DSetterReturnIfSameValue(_context, context);
  _context = context;
  _contentLayout.padding = contentLayoutPadding(context);
  [_valueContainers
    enumerateObjectsUsingBlock:^(_DEInspectorValueContainer *_Nonnull obj, NSUInteger idx, BOOL *_Nonnull stop) {
      obj.context = context;
    }];
  [self setNeedsLayout];
}

- (void)setLabelWidth:(CGFloat)labelWidth
{
  DSetterReturnIfSameValue(_labelWidth, labelWidth);

  _labelWidth = labelWidth;
  [self setNeedsLayout:YES];
}

- (void)setLabelWidthIsFixed:(BOOL)labelWidthIsFixed
{
  DSetterReturnIfSameValue(_labelWidthIsFixed, labelWidthIsFixed);
  _labelWidthIsFixed = labelWidthIsFixed;
  [self setNeedsLayout:YES];
}

- (void)setReservesPublishButtonSpace:(BOOL)reservesPublishButtonSpace
{
  DSetterReturnIfSameValue(_reservesPublishButtonSpace, reservesPublishButtonSpace);
  _reservesPublishButtonSpace = reservesPublishButtonSpace;
  for (_DEInspectorValueContainer *container in _valueContainers) {
    container.reservesPublishButtonSpace = reservesPublishButtonSpace;
  }
  [self setNeedsLayout:YES];
}

- (void)setValues:(NSArray<__kindof NSView<DEUIWithSizeConstraints> *> *)values
{
  [self setValues:values canPublishComponents:NO];
}

- (void)setValues:(NSArray<__kindof NSView<DEUIWithSizeConstraints> *> *)values
  canPublishComponents:(BOOL)canPublishComponents
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(
    _values, values) for (NSView *subview in _values)
  {
    [subview removeFromSuperview];
  }
  _values = values ? [values copy] : @[];
  _canPublishSubports = canPublishComponents;
  NSMutableArray *containers = [NSMutableArray new];
  for (NSView<DEUIWithSizeConstraints> *subview in _values) {
    _DEInspectorValueContainer *container = [[_DEInspectorValueContainer alloc] initWithValueView:subview
                                                                                 hasPublishButton:canPublishComponents];
    container.context = _context;
    container.reservesPublishButtonSpace = _reservesPublishButtonSpace;
    [container.publishButton addTarget:self
                                action:@selector(_onTogglePublishSubport:)
                      forControlEvents:DEControlEventMouseUpInside];
    [containers addObject:container];
    [self addSubview:container];
  }
  _valueContainers = [containers copy];
  _contentLayout.mainViews = _valueContainers;

  [self setNeedsLayout:YES];
}

- (void)setButtons:(NSArray<__kindof NSView<DEUIWithSizeConstraints> *> *)buttons
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(
    _buttons, buttons) for (NSView *subview in _buttons)
  {
    [subview removeFromSuperview];
  }
  _buttons = buttons ? [buttons copy] : @[];
  for (NSView<DEUIWithSizeConstraints> *subview in _buttons) {
    [self addSubview:subview];
  }
  _contentLayout.buttonViews = _buttons;
  [self setNeedsLayout:YES];
}

- (CGFloat)requiredHeight
{
  return _contentLayout.rowHeight;
}

- (void)setRowLayout:(DEInspectorRowLayoutType)rowLayout
{
  DSetterReturnIfSameValue(_rowLayout, rowLayout);
  _rowLayout = rowLayout;
  [self setNeedsLayout:YES];
}

#pragma mark - Layout & Display

- (CGFloat)_backingScaleFactor
{
  return self.de_backingScaleFactor;
}

- (CGRect)_publishButtonFrameForBounds:(CGRect)bounds
{
  if (_context == DEInspectorRowContextPopover || !_supportsPublishing) {
    return CGRectZero;
  }

  const CGSize size = [_rowPublishButton sizeThatFits:CGSizeZero];

  switch (_rowLayout) {
    case DEInspectorRowLayoutTypeHorizontal: {
      return {.origin = {.x = CGRectGetMinX(bounds),
                         .y = roundToPixelGrid((_contentLayout.componentHeight - size.height) / 2,
                                               [self _backingScaleFactor])},
              .size = size};
    }
    case DEInspectorRowLayoutTypeVertical: {
      return {.origin = {.x = CGRectGetMinX(bounds), .y = 0}, .size = size};
    }
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEInspectorRowLayoutType, _rowLayout);
  }
}

- (CGRect)_labelFrameForBounds:(const CGRect &)bounds publishButtonFrame:(const CGRect &)publishButtonFrame
{
  CGSize labelSize = [_labelField de_sizeThatFits:CGSizeZero];
  if (_context == DEInspectorRowContextPopover) {
    return CGRectZero;
  }

  switch (_rowLayout) {
    case DEInspectorRowLayoutTypeHorizontal: {
      // Scale label width proportionally to available space so that long labels
      // are more readable when the inspector panel is widened.
      const CGFloat availableWidth = CGRectGetWidth(bounds) - CGRectGetMaxX(publishButtonFrame);
      const CGFloat proportionalWidth = availableWidth * 0.35;
      const CGFloat kMaxLabelWidth = 200;
      labelSize.width =
        _labelWidthIsFixed ? _labelWidth : std::max(_labelWidth, std::min(proportionalWidth, kMaxLabelWidth));
      return {.origin = {.x = CGRectGetMaxX(publishButtonFrame),
                         .y = roundToPixelGrid((_contentLayout.componentHeight - labelSize.height) / 2,
                                               [self _backingScaleFactor])},
              .size = labelSize};
    }
    case DEInspectorRowLayoutTypeVertical:
      return {.origin = {.x = CGRectGetMaxX(publishButtonFrame), .y = 0}, .size = labelSize};
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEInspectorRowLayoutType, _rowLayout);
  }
}

- (CGRect)_valuesFrameForBounds:(const CGRect &)bounds labelFrame:(const CGRect &)labelFrame
{
  const CGFloat padding = _context == DEInspectorRowContextDefault ? 2 : 0;
  switch (_rowLayout) {
    case DEInspectorRowLayoutTypeHorizontal: {
      return CGRectMake(CGRectGetMaxX(labelFrame) + padding,
                        CGRectGetMinY(bounds),
                        CGRectGetWidth(bounds) - CGRectGetMaxX(labelFrame) - (2 * padding),
                        CGRectGetHeight(bounds));
    }
    case DEInspectorRowLayoutTypeVertical: {
      return CGRectMake(padding,
                        CGRectGetMinY(bounds) + CGRectGetMaxY(labelFrame) + padding,
                        CGRectGetWidth(bounds) - (2 * padding),
                        CGRectGetHeight(bounds));
    }
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEInspectorRowLayoutType, _rowLayout);
  }
}

- (void)layout
{
  [super layout];
  const CGRect bounds = self.bounds;
  const CGRect publishButtonFrame = [self _publishButtonFrameForBounds:bounds];
  _rowPublishButton.frame = publishButtonFrame;
  const CGRect labelFrame = [self _labelFrameForBounds:bounds publishButtonFrame:publishButtonFrame];
  _labelField.frame = labelFrame;
  [_contentLayout layoutOnRect:[self _valuesFrameForBounds:bounds labelFrame:labelFrame]
                         scale:[self _backingScaleFactor]];
}

#pragma mark - Publish Buttons

- (BOOL)_eventInsideLabel:(const CGPoint &)locationInWindow locationInView:(CGPoint &)location
{
  const CGPoint locationInView = location = [self convertPoint:locationInWindow fromView:nil];
  const CGRect labelRect = CGRectUnion(_labelField.frame, _rowPublishButton.frame);
  return NSMouseInRect(locationInView, labelRect, self.isFlipped);
}

- (BOOL)_eventInsideValue:(const CGPoint &)locationInWindow locationInView:(CGPoint &)location
{
  const CGPoint locationInView = location = [self convertPoint:locationInWindow fromView:nil];
  for (_DEInspectorValueContainer *valueContainer in _valueContainers) {
    const CGRect valueRect = CGRectUnion(valueContainer.frame, _rowPublishButton.frame);
    if (NSMouseInRect(locationInView, valueRect, self.isFlipped)) {
      return YES;
    }
  }

  return NO;
}

/**
 Delegate never gets called unless we actually have a candidate view we're hovering over.
 Returns YES if we hovered over the label, and the subport index we might have hovered over.
 */
- (const std::pair<BOOL, NSUInteger>)_showPublishButtons:(const CGPoint &)locationInWindow
{
  void (^unhide)(DEInspectorPublishPortButton *, BOOL, BOOL, BOOL) =
    ^(DEInspectorPublishPortButton *button, BOOL isRowButton, BOOL isPublished, BOOL isWired) {
      button.published = isPublished;
      button.wired = isWired;
      button.hidden = NO;
      if (isRowButton && !isPublished) {
        button.selected = YES;
      }
    };

  CGPoint locationInView;
  if ([self _eventInsideLabel:locationInWindow
               locationInView:locationInView]) { // Hit test first, then bother the delegate
    if ([_delegate rowShouldShowPortPublishButton:self]) {
      const BOOL isPublished = [_delegate rowIsPublished:self];
      const BOOL isWired = [_delegate rowIsPublishedWithIncomingConnection:self];
      unhide(_rowPublishButton, YES, isPublished, isWired);
      if ([_delegate
            rowCanPublishComponents:self]) { // If we can show the row button we can always show all the rest (if any).
        for (_DEInspectorValueContainer *container in _valueContainers) {
          unhide(container.publishButton, YES, isPublished, isWired);
        }
      }
    }
    return std::make_pair(YES, NSNotFound);
  }

  if ([_delegate rowCanPublishComponents:self]) {
    const NSUInteger subportIndex = [_valueContainers
      indexOfObjectPassingTest:^BOOL(_DEInspectorValueContainer *container, NSUInteger idx, BOOL *stop) {
        return NSMouseInRect(locationInView, container.frame, self.isFlipped);
      }];
    if (subportIndex != NSNotFound) {
      if ([_delegate rowShouldShowPortPublishButton:self forComponent:subportIndex]) {
        const BOOL isPublished = [_delegate rowIsPublished:self forComponent:subportIndex];
        const BOOL isWired = [_delegate rowIsPublishedWithIncomingConnection:self forComponent:subportIndex];
        unhide(_valueContainers[subportIndex].publishButton, NO, isPublished, isWired);
      }
    }
    return std::make_pair(NO, subportIndex);
  }
  return std::make_pair(NO, NSNotFound);
}

- (void)hidePublishButtons
{
  [self _hidePublishButtons:YES];
}

- (void)_hidePublishButtons:(BOOL)deselect
{
  void (^hide)(DEInspectorPublishPortButton *button) = ^(DEInspectorPublishPortButton *button) {
    button.hidden = YES;
    if (deselect) {
      button.selected = NO;
    }
  };

  hide(_rowPublishButton);
  for (_DEInspectorValueContainer *container in _valueContainers) {
    hide(container.publishButton); // publishButton non-nil for vector rows
  }
}

- (const std::pair<BOOL, NSUInteger>)updatePublishButtonVisibility:(const CGPoint &)locationInWindow
{
  const std::pair<BOOL, NSUInteger> &showResult =
    [self _showPublishButtons:locationInWindow]; // some subport index *might* have been shown
  if (!showResult
         .first) { // We weren't hovering over a label. The mouse is moving, so we might need to hide some subports
    [_rowPublishButton setHidden:YES];
    [_valueContainers enumerateObjectsUsingBlock:^(_DEInspectorValueContainer *container, NSUInteger idx, BOOL *stop) {
      if (showResult.second != idx) {
        [container.publishButton setHidden:YES];
      }
    }];
  }
  return showResult;
}

- (void)setSupportsPublishing:(BOOL)supportsPublishing
{
  DSetterReturnIfSameValue(_supportsPublishing, supportsPublishing);
  _supportsPublishing = supportsPublishing;
  [self setNeedsLayout:YES];
}

#pragma mark - Event Handling

// override hitTest so we can bounce the patch if the value or part of the value is bound and the click happens on a bound portion
// ensure we don't override hittesting for the port publish UI
- (NSView *)hitTest:(NSPoint)aPoint
{
  NSPoint pointInView = [self convertPoint:aPoint fromView:self.superview];
  if ([_delegate rowIsPublished:self]) {
    if (NSPointInRect(pointInView, self.bounds) && !NSPointInRect(pointInView, _rowPublishButton.frame)) {
      return self;
    }
  } else if ([_delegate rowIsPartiallyPublished:self]) {
    const NSUInteger subportIndex = [_valueContainers
      indexOfObjectPassingTest:^BOOL(_DEInspectorValueContainer *container, NSUInteger idx, BOOL *stop) {
        NSPoint pointInContainerView = [container convertPoint:aPoint fromView:self.superview];
        return NSPointInRect(pointInView, container.frame) &&
          !NSPointInRect(pointInContainerView, container.publishButton.frame);
      }];
    if (subportIndex != NSNotFound) {
      if ([_delegate rowShouldShowPortPublishButton:self forComponent:subportIndex]) {
        if ([_delegate rowIsPublished:self forComponent:subportIndex]) {
          return self;
        }
      }
    }
  }
  return [super hitTest:aPoint];
}

- (void)mouseEntered:(NSEvent *)event
{
  if (_mouseTracking) {
    _mouseInside = YES;
  }
  if ([_delegate rowCanPublishPortBindings:self]) {
    (void)[self _showPublishButtons:[event locationInWindow]];
  }
}

- (void)mouseMoved:(NSEvent *)event
{
  if ([_delegate rowCanPublishPortBindings:self]) {
    (void)[self updatePublishButtonVisibility:[event locationInWindow]];
  }
}

/**
 Hide all the things!
 */
- (void)mouseExited:(NSEvent *)event
{
  _mouseInside = NO;
  if ([_delegate rowCanPublishPortBindings:self]) {
    [self _hidePublishButtons:YES];
  }
}

- (void)mouseDown:(NSEvent *)event
{
  _mouseTracking = YES;
  _mouseInside = YES;
}

- (void)mouseUp:(NSEvent *)event
{
  _mouseTracking = NO;
  if (_mouseInside) {
    _mouseInside = NO;
    // if the port is published, bounce and center the patch if the user clicked the value
    if ([_delegate rowIsPublished:self] || [_delegate rowIsPartiallyPublished:self]) {
      CGPoint locationInView;
      if ([self _eventInsideValue:[event locationInWindow] locationInView:locationInView]) {
        [_delegate onValueClick:self];
      }
    }

    NSUInteger subportIndex = NSNotFound;
    if ([_delegate rowCanPublishPortBindings:self]) {
      CGPoint locationInView;
      if ([self _eventInsideLabel:[event locationInWindow] locationInView:locationInView]) {
        // If we can click on the label then call the action so we can either bind or bounce the binding.
        if ([_delegate canClickLabelOfRow:self]) {
          [_delegate onLabelClick:self];
        }
      } else if ([_delegate rowCanPublishComponents:self]) {
        subportIndex = [_valueContainers
          indexOfObjectPassingTest:^BOOL(_DEInspectorValueContainer *container, NSUInteger idx, BOOL *stop) {
            return NSMouseInRect(locationInView, container.frame, self.isFlipped);
          }];
        if (subportIndex != NSNotFound) {
          if ([_delegate canClickComponent:subportIndex ofRow:self]) {
            [_delegate onComponentClick:subportIndex ofRow:self];
          }
        }
      }
    }

    // If in external component, shake the banner only if clicking on any unbound values
    if (![_delegate canEditCurrentContainer]) {
      BOOL didTapOnPublishedComponent = NO;
      if (subportIndex != NSNotFound) {
        didTapOnPublishedComponent = [_delegate rowIsPublished:self forComponent:subportIndex];
      }

      if (![_delegate rowIsPublished:self] && !didTapOnPublishedComponent) {
        [_delegate didClickDisabledInspector];
      }
    }
  }
}

#pragma mark - Actions

/**
 Forward up the chain, but change the sender to be something useful higher up.
 The button itself remains an implementation detail.
 */
- (void)_onTogglePublishRow:(DEInspectorPublishPortButton *)button
{
  button.selected = YES;
  if (button.published) {
    [_delegate onPublishedRowClick:self];
  } else {
    button.published = YES;
    [_delegate onPublishRow:self];
  }
}

- (void)_onTogglePublishSubport:(DEInspectorPublishPortButton *)button
{
  if (!button.selected) {
    NSUInteger subportIndex = [_valueContainers
      indexOfObjectPassingTest:^BOOL(_DEInspectorValueContainer *container, NSUInteger idx, BOOL *stop) {
        return (container.publishButton == button);
      }];
    if (subportIndex != NSNotFound) {
      if (button.published) {
        [_delegate onPublishedComponentClick:subportIndex ofRow:self];
      } else {
        button.published = YES;
        [_delegate onPublishComponent:subportIndex ofRow:self];
      }
    }
  }
}

@end
