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

#import <AppKit/AppKit.h>
#import <Model/DEIdentifier.h>

@class DEComponent;

NS_ASSUME_NONNULL_BEGIN

@protocol DEComponentContextMenuDelegate

/**
 Shows info for the specified component.
 @param component The component for which to show info.
 @param fromView Optional view relative to which to show popover.
 @param withHiddenProperties Show non-essential switches that could add noise if shown normally.
 */
- (void)contextMenuShowInfoForComponent:(DEComponent *)component
                               fromView:(nullable NSView *)fromView
                   showHiddenProperties:(BOOL)showHiddenProperties;
- (void)contextMenuEditMainComponent:(DEComponent *)component;
- (void)contextMenuExitComponent;
- (void)contextMenuAddComponentToLibrary:(DEComponent *)component;
- (void)contextMenuAddComponentToOtherLibrary:(DEComponent *)component;
- (void)contextMenuDeleteComponent:(DEComponent *)component;
- (BOOL)contextMenuCanAddComponentToLibrary:(DEComponent *)component;
- (nullable NSString *)contextMenuTitleForAddComponentToLibrary:(DEComponent *)component;

@end

@interface DEComponentContextMenu : NSObject

+ (NSMenu *)menuForComponent:(DEComponent *)component
     canEditCurrentContainer:(BOOL)canEditCurrentContainer
           isInsideComponent:(BOOL)isInsideComponent
                    fromView:(NSView *)view
                    delegate:(id<DEComponentContextMenuDelegate>)delegate;
@end

NS_ASSUME_NONNULL_END
