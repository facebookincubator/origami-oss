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

#import "NSMenu+DEAdditions.h"

#import <DesktopUIUtils/NSImage+Cache.h>
#import <DesktopUIUtils/NSImage+Transformations.h>

NS_ASSUME_NONNULL_BEGIN

@implementation NSMenu (DEAdditions)

- (void)prependItem:(NSMenuItem *)item
  beforeItemWithAction:(SEL)action
             configure:(NSMenuItem *_Nonnull (^_Nullable)(NSMenuItem *_Nonnull))configure
{
  NSArray *items = [self.itemArray copy];
  [self removeAllItems];
  for (NSUInteger i = 0; i < items.count; i++) {
    NSMenuItem *existing = items[i];

    if (existing.action == action) {
      // Insert before if not already inserted
      NSMenuItem *previous = i > 0 ? items[i - 1] : nil;
      if (previous == nil || previous.action != item.action) {
        [self addItem:item];
      }

      // Add back this item
      [self addItem:configure ? configure(existing) : existing];
    } else {
      // Add back this item
      [self addItem:existing];
    }
  }
}

+ (NSMenu *)menuOpenWithExternalAppForURL:(NSURL *)fileURL selector:(SEL)action target:(id)target
{
  // Get the list of all apps that can open this file as an Editor.
  NSArray<NSURL *> *listOfApps =
    CFBridgingRelease(LSCopyApplicationURLsForURL((__bridge CFURLRef)fileURL, kLSRolesEditor));
  NSMenu *menu = [NSMenu new];
  for (NSURL *url in listOfApps) {
    NSString *path = url.path;
    NSString *title = url.URLByDeletingPathExtension.lastPathComponent;
    if (!path || !title) {
      continue;
    }

    // First search the image in the cache.
    NSImage *img = [NSImage cachedImageWithKey:path];
    // If it's not in the cache query the icon from the app and update the cache.
    if (nil == img) {
      // Get the image and resize it.
      img = [[NSWorkspace sharedWorkspace] iconForFile:path];
      // Make sure the image is scaled to the proper size.
      img = [img scaleProportionally:16.];
      [img cacheWithKey:path];
    }
    if (img) {
      NSMenuItem *menuItem = [NSMenuItem new];
      menuItem.title = title;
      menuItem.image = img;
      menuItem.target = target;
      menuItem.action = action;
      menuItem.representedObject = url;
      [menu addItem:menuItem];
    }
  }
  return menu;
}

@end

NS_ASSUME_NONNULL_END
