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

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSMenu (DEAdditions)

// The optional configure block can update the existing item (e.g. its shortcut) and must return an item.
- (void)prependItem:(NSMenuItem *)item
  beforeItemWithAction:(SEL)action
             configure:(NSMenuItem *_Nonnull (^_Nullable)(NSMenuItem *_Nonnull before))configure;

/// Returns a NSMenu with the list of apps that can open for edit an URL
/// Each NSMenuItem has the representedObject set to the URL of each app, the action and target passed are set to each of these individual menu items.
+ (NSMenu *)menuOpenWithExternalAppForURL:(NSURL *)fileURL selector:(SEL)action target:(id)target;

@end

NS_ASSUME_NONNULL_END
