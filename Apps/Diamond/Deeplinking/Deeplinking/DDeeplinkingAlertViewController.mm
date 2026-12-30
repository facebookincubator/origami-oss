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

#import "DDeeplinkingAlertViewController.h"

#import <Foundation/Foundation.h>

#import <Utils/DESafeAccess.h>

@interface DDeeplinkingAlertViewController ()

@end

NS_ASSUME_NONNULL_BEGIN

@implementation DDeeplinkingAlertViewController

- (void)showAlertWithTitle:(NSString *)messageTitle
                   message:(NSString *)messageText
                completion:(void (^_Nullable)())completion
{
  NSString *okButtonTitle = NSLocalizedString(@"Ok", nil);
  NSAlert *alert = [NSAlert new];
  alert.messageText = messageTitle;
  alert.informativeText = messageText;
  [alert addButtonWithTitle:okButtonTitle];
  [alert runModal];
  DESafeCallBlock(completion);
}

- (void)showDownloadProgressAlertWithDownloadTaskCancellation:(void (^)())downloadTaskCancel
                                                   completion:(void (^)(NSProgressIndicator *, NSAlert *))callback
{
  NSString *messageText = NSLocalizedString(@"Loading file...", nil);
  NSString *cancelButtonTitle = NSLocalizedString(@"Cancel", nil);

  NSAlert *alert = [NSAlert new];
  alert.messageText = messageText;

  NSProgressIndicator *progressIndicator = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 275, 15)];
  progressIndicator.maxValue = 1.0;
  progressIndicator.minValue = 0.0;
  progressIndicator.doubleValue = 0.0;
  alert.accessoryView = progressIndicator;

  [alert addButtonWithTitle:cancelButtonTitle];
  NSWindow *keyWindow = [[NSApplication sharedApplication] keyWindow];
  if (!keyWindow) {
    CGSize screenSize = [NSScreen mainScreen].frame.size;
    keyWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(screenSize.width / 2, screenSize.height / 2, 0, 0)
                                            styleMask:NSWindowStyleMaskUtilityWindow
                                              backing:NSBackingStoreBuffered
                                                defer:NO
                                               screen:[NSScreen mainScreen]];

    keyWindow.identifier = @"temp";
  }

  [alert beginSheetModalForWindow:(NSWindow *)keyWindow
                completionHandler:^(NSModalResponse returnCode) {
                  if (returnCode == NSAlertFirstButtonReturn) {
                    // not possible to resume right now
                    downloadTaskCancel();
                  }

                  if ([keyWindow.identifier isEqualToString:@"temp"]) {
                    [keyWindow performClose:nil];
                  }
                }];
  callback(progressIndicator, alert);
}

- (void)showAuthenticationErrorAlert
{
  NSString *messageTitle = NSLocalizedString(@"Unable to log in", @"cannot log in title");
  NSString *messageText =
    NSLocalizedString(@"You must be authenticated with your Facebook account to download this file. Please try again.",
                      @"must log into Facebook message");
  [self showAlertWithTitle:messageTitle message:messageText completion:nil];
}

- (void)showAlertWithError:(NSError *_Nullable)error completion:(void (^_Nullable)())completion
{
  if (NSError *const alertError = error) {
    [[NSAlert alertWithError:alertError] runModal];
  }
  DESafeCallBlock(completion);
}

- (void)confirmUserIntentThenPerformAction:(void (^)())callback
{
  NSString *messageTitle = NSLocalizedString(@"Open File?", @"open file question title");
  NSString *messageText = NSLocalizedString(
    @"You are about to open a file which was downloaded from the internet. This has potential security risks. Only open the file if you trust its source.",
    @"warning security risks of opening file from internet");
  NSString *confirmButtonTitle = @"Open";
  NSString *rejectButtonTitle = @"Cancel";
  void (^_completionHandler)() = [callback copy];
  NSAlert *alert = [NSAlert new];
  alert.messageText = messageTitle;
  alert.informativeText = messageText;
  [alert addButtonWithTitle:confirmButtonTitle];
  [alert addButtonWithTitle:rejectButtonTitle];
  NSModalResponse response = [alert runModal];
  if (response == NSAlertFirstButtonReturn) {
    _completionHandler();
  }
}

@end

NS_ASSUME_NONNULL_END
