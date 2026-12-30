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

#import "DELicensesWindowController.h"

NS_ASSUME_NONNULL_BEGIN

@interface DELicensesWindowController ()

@end

@implementation DELicensesWindowController

- (instancetype)init
{
  return [super initWithWindow:nil];
}

- (void)loadWindow
{
  CGSize windowSize = CGSizeMake(800, 600);
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect:(CGRect) {.size = windowSize}
              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                backing:NSBackingStoreBuffered
                  defer:NO];
  window.title = NSLocalizedString(@"Origami Studio Licenses", nil);

  NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:window.contentView.bounds];
  scrollView.hasVerticalScroller = YES;
  scrollView.scrollerStyle = NSScrollerStyleOverlay;

  NSTextView *textView = [[NSTextView alloc] initWithFrame:window.contentView.bounds];
  textView.editable = NO;
  textView.selectable = YES;
  textView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

  NSURL *const licensesURL = [[NSBundle mainBundle] URLForResource:@"Licenses" withExtension:@"rtf"];
  if (licensesURL == nil) {
    return;
  }
  NSAttributedString *licenses = [[NSAttributedString alloc] initWithURL:licensesURL
                                                                 options:@{}
                                                      documentAttributes:nil
                                                                   error:nil];
  if (!licenses) {
    // Keep the window as nil instead of showing an empty window if this happens
    return;
  }

  textView.usesAdaptiveColorMappingForDarkAppearance = YES;
  [textView.textStorage setAttributedString:licenses];
  [textView sizeToFit];

  [scrollView setDocumentView:textView];
  [window.contentView addSubview:scrollView];
  [window center];

  self.window = window;
}

@end

NS_ASSUME_NONNULL_END
