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

#import "NSWindow+DEAdditions.h"

NS_ASSUME_NONNULL_BEGIN

@implementation NSWindow (DEAdditions)

- (CGFloat)de_toolbarHeight
{
  NSToolbar *toolbar = self.toolbar;
  if (!toolbar || !toolbar.visible) {
    return 0;
  }

  CGRect contentViewFrame = self.contentView.frame;
  return self.frame.size.height - contentViewFrame.size.height;
}

- (nullable NSView *)titleBarView
{
  return [[self standardWindowButton:NSWindowMiniaturizeButton] superview];
}

- (void)setTitleBarHidden:(BOOL)hidden
{
  self.titleBarView.hidden = hidden;
}

- (BOOL)eventOccursInTitleBar:(NSEvent *)event
{
  NSView *titleBarView = self.titleBarView;
  if (!titleBarView || self.isTitleBarHidden) {
    return NO;
  }
  CGPoint inFrame = [titleBarView convertPoint:event.locationInWindow fromView:nil];
  return CGRectContainsPoint(titleBarView.bounds, inFrame);
}

- (BOOL)isTitleBarHidden
{
  return self.titleBarView.hidden;
}

- (BOOL)isFullscreen
{
  return ((self.styleMask & NSWindowStyleMaskFullScreen) == NSWindowStyleMaskFullScreen);
}

- (void)setFullscreenAllowed:(BOOL)fullscreenAllowed
{
  if (fullscreenAllowed) {
    self.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
  } else {
    self.collectionBehavior &= ~NSWindowCollectionBehaviorFullScreenPrimary;
  }
}

- (BOOL)fullscreenAllowed
{
  return (self.collectionBehavior & NSWindowCollectionBehaviorFullScreenPrimary) != 0;
}

@end

NS_ASSUME_NONNULL_END
