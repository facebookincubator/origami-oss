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

#import "DEAboutWindowController.h"

#import "DEAboutWindowViewController.h"

NS_ASSUME_NONNULL_BEGIN

@interface DEAboutWindowController ()

@end

@implementation DEAboutWindowController

- (instancetype)init
{
  return [super initWithWindow:nil];
}

- (void)loadWindow
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:CGRectZero
                                                 styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  window.backgroundColor = [NSColor whiteColor];
  [window standardWindowButton:NSWindowZoomButton].hidden = YES;
  [window standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;

  window.contentViewController = [DEAboutWindowViewController new];
  self.window = window;
}

@end

NS_ASSUME_NONNULL_END
