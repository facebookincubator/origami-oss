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

#import "DEWelcomeWindowController.h"

#import "DEWelcomeWindow.h"
#import "DEWelcomeWindowComponentResponder.h"
#import "DEWelcomeWindowViewController.h"

NS_ASSUME_NONNULL_BEGIN

@interface DEWelcomeWindowController () <DEWelcomeWindowComponentResponder>
@end

@implementation DEWelcomeWindowController

- (nullable instancetype)initWithDelegate:(id<DEWelcomeWindowDelegate>)delegate
{
  self = [super initWithWindow:nil];

  if (!self) {
    return nil;
  }

  _delegate = delegate;

  return self;
}

- (void)loadWindow
{
  DEWelcomeWindow *window = [DEWelcomeWindow welcomeWindow];
  const auto controller = [DEWelcomeWindowViewController new];
  controller.delegate = self;
  window.contentViewController = controller;
  [window center];
  self.window = window;
}

#pragma mark - DEWelcomeWindowComponentResponder

- (void)welcomeWindowDidCreateTemplateWithDeviceKey:(NSString *)deviceKey
{
  [self.delegate welcomeWindow:self.window didCreateNewDocumentWithDeviceKey:deviceKey];
}

- (void)welcomeWindowDidOpenRecentURL:(NSURL *)URL
{
  [self.delegate welcomeWindow:self.window didOpenRecentURL:URL];
}

- (void)welcomeWindowDidOpenOtherDocument
{
  [self.delegate welcomeWindowDidOpenOtherDocument:self.window];
}

- (void)welcomeWindowDidCreateTemplateWithURL:(NSURL *)URL
{
  [self.delegate welcomeWindow:self.window didCreateNewDocumentTemplateWithURL:URL];
}

- (void)welcomeWindowOpenComponentsPreferencesWithLocalLibraries:(BOOL)openLocalLibraries
{
  [self.delegate welcomeWindowOpenComponentsPreferencesWithLocalLibraries:openLocalLibraries];
}

- (void)welcomeWindowDidOpenLayerPickerForItem:(DEWelcomeWindowItem *)item
{
  [self.delegate welcomeWindow:self.window didOpenLayerPickerForItem:item];
}

@end

NS_ASSUME_NONNULL_END
