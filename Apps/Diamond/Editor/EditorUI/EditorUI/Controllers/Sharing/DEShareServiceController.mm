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

#import "DEShareServiceController.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEDocument.h>
#import <EditorUI/DEEditorViewController.h>
#import <PixelcloudCore/DEPixelcloud.h>
#import <PixelcloudCore/DEPixelcloudProvider.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <ViewUtils/NSToolbar+Utils.h>

#import "DEEditorPixelcloudShareHost.h"
#import "DEShareController.h"

NS_ASSUME_NONNULL_BEGIN

@interface DEShareServiceController () <NSSharingServicePickerDelegate, NSSharingServiceDelegate>

@property (nonatomic, readonly, copy) NSArray *items;
@property (nonatomic, readonly, copy) NSArray<NSString *> *builtinServiceNames;
@end

@implementation DEShareServiceController {
  __weak DEEditorViewController *_editorController;
  DEEditorPixelcloudShareHost *_pixelcloudShareHost;
}

- (instancetype)initWithEditorController:(DEEditorViewController *)editorController
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _editorController = editorController;
  _pixelcloudShareHost = [[DEEditorPixelcloudShareHost alloc] initWithEditorController:editorController
                                                                shareServiceController:self];

  return self;
}

- (void)chooseFromSharingServicePicker:(id)sender
{
  if ([sender isKindOfClass:NSMenuItem.class]) {
    __weak NSMenuItem *menuItem = DESafeCastToClass(sender, NSMenuItem);
    __weak NSToolbarItem *toolbarItem = DESafeCastToClass([menuItem target], NSToolbarItem);
    sender = [toolbarItem.toolbar lastVisibleItemView];
  }
  if (sender) {
    NSView *__weak view = sender;
    auto __weak weakSelf = self;
    [self prepareCompositionWithCompletion:^(NSURL *_Nullable compositionURL) {
      DECReportMustFixIfNotMainThread();
      if (compositionURL) {
        [weakSelf _showSharingServiceForURL:compositionURL relativeToRect:view.bounds ofView:view];
      }
    }];
  } else {
    DEReportMustFix(@"Sender should be an NSButton or at least a view. Instead found type: %@",
                    NSStringFromClass([sender class]));
  }
}

- (void)_showSharingServiceForURL:(NSURL *)compositionURL relativeToRect:(CGRect)rect ofView:(NSView *)view
{
  NSItemProvider *p = [[NSItemProvider alloc] initWithContentsOfURL:compositionURL];
  NSSharingServicePicker *picker = [[NSSharingServicePicker alloc] initWithItems:@[ p ]];
  picker.delegate = self;
  [picker showRelativeToRect:rect ofView:view preferredEdge:NSRectEdgeMinY];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ShareServiceMenuShown];
  [[DEFalcoAnalytics sharedAnalytics] logShareServiceMenuShown];
}

#pragma mark - Pixelcloud

- (void)pixelcloudSharingServiceChosen
{
  [DEPixelcloud.provider shareDocumentWithHost:_pixelcloudShareHost];
}

#pragma mark - NSSharingServicePickerDelegate

- (NSArray<NSSharingService *> *)sharingServicePicker:(NSSharingServicePicker *)sharingServicePicker
                              sharingServicesForItems:(NSArray *)items
                              proposedSharingServices:(NSArray<NSSharingService *> *)proposedServices
{
  // Builtin Services, in preferred order
  return [self.builtinServiceNames map:^id(NSString *name) {
    return [NSSharingService sharingServiceNamed:name];
  }];
}

- (nullable id<NSSharingServiceDelegate>)sharingServicePicker:(NSSharingServicePicker *)sharingServicePicker
                                    delegateForSharingService:(NSSharingService *)sharingService
{
  return self;
}

- (void)prepareCompositionWithCompletion:(void (^)(NSURL *_Nullable compositionURL))completion
{
  DEReportMustFixIfNotMainThread();

  auto __weak weakSelf = self;
  [_editorController zipDocumentWithCallback:^(NSURL *_Nullable zipURL, NSError *_Nullable zipError) {
    [weakSelf _didZipDocumentAtURL:zipURL error:zipError completion:completion];
  }];
}

- (void)_didZipDocumentAtURL:(nullable NSURL *)zipURL
                       error:(nullable NSError *)zipError
                  completion:(void (^)(NSURL *_Nullable compositionURL))completion
{
  DECReportMustFixIfNotMainThread();

  [self.shareController completeShareOperation];

  if (zipError) {
    [_editorController.view.window presentError:zipError];
    completion(nil);
  } else {
    completion(zipURL);
  }
}

#pragma mark - NSSharingServiceDelegate

- (NSRect)sharingService:(NSSharingService *)sharingService sourceFrameOnScreenForShareItem:(id)item
{
  return _editorController.view.window.frame;
}

- (nullable NSWindow *)sharingService:(NSSharingService *)sharingService
            sourceWindowForShareItems:(NSArray *)items
                  sharingContentScope:(NSSharingContentScope *)sharingContentScope
{
  return _editorController.view.window;
}

- (void)sharingService:(NSSharingService *)sharingService willShareItems:(NSArray *)items
{
  NSString *sharingServiceName = [self sharingServiceNameFromSharingService:sharingService];
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ShareServiceSelected
                                           userInfo:@{
                                             @"service_name" : sharingServiceName,
                                           }];
  [[DEFalcoAnalytics sharedAnalytics] logShareServiceSelected:sharingServiceName];
}

- (void)sharingService:(NSSharingService *)sharingService didShareItems:(NSArray *)items
{
  NSString *sharingServiceName = [self sharingServiceNameFromSharingService:sharingService];
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ShareServiceSucceeded
                                           userInfo:@{
                                             @"service_name" : sharingServiceName,
                                           }];

  const auto d = _editorController.document;
  [[DEFalcoAnalytics sharedAnalytics] logShareServiceSucceeded:sharingServiceName
                                                    documentId:d.identifier
                                            previousDocumentId:d.previousIdentifier
                                                pixelcloudCode:d.pixelcloudCode];
}

- (void)sharingService:(NSSharingService *)sharingService didFailToShareItems:(NSArray *)items error:(NSError *)error
{
  NSString *sharingServiceName = [self sharingServiceNameFromSharingService:sharingService];
  if (sharingServiceName) {
    NSString *event =
      error.code == NSUserCancelledError ? DEAnalyticsEvent.ShareServiceCancelled : DEAnalyticsEvent.ShareServiceFailed;

    [[DEAnalytics sharedAnalytics] trackEventWithName:event
                                             userInfo:@{
                                               @"service_name" : sharingServiceName,
                                             }];

    if (error.code == NSUserCancelledError) {
      [[DEFalcoAnalytics sharedAnalytics] logShareServiceCancelled:sharingServiceName];
    } else {
      [[DEFalcoAnalytics sharedAnalytics] logShareServiceFailed:sharingServiceName];
    }
  }
}

#pragma mark - Misc

- (NSArray<NSString *> *)builtinServiceNames
{
  return @[
    NSSharingServiceNameSendViaAirDrop,
    NSSharingServiceNameComposeMessage,
    NSSharingServiceNameComposeEmail,
  ];
}

- (NSString *)sharingServiceNameFromSharingService:(NSSharingService *)sharingService
{
  // You cannot get the sharing service name off the sharing service, so you have to load them all
  // and compare to find the one that matches.
  __block NSString *sharingServiceName = nil;
  [self.builtinServiceNames enumerateObjectsUsingBlock:^(NSString *builtinServiceName, NSUInteger idx, BOOL *stop) {
    NSSharingService *builtinService = [NSSharingService sharingServiceNamed:builtinServiceName];
    if ([builtinService isEqual:sharingService]) {
      sharingServiceName = builtinServiceName;
      *stop = YES;
    }
  }];
  return sharingServiceName ?: @"";
}

@end

NS_ASSUME_NONNULL_END
