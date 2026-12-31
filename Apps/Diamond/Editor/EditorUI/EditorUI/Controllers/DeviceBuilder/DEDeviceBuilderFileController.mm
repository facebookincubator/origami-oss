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

#import "DEDeviceBuilderFileController.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "DECustomDeviceDraft.h"
#import "DEDeviceBuilderFramePlacement.h"

NS_ASSUME_NONNULL_BEGIN

static NSString *const kDEDeviceBundleType = @"com.facebook.origami.device";

@interface DEDeviceBuilderFileController () <NSOpenSavePanelDelegate>
@end

@implementation DEDeviceBuilderFileController {
  dispatch_queue_t _queue;
}

- (instancetype)init
{
  self = [super init];
  if (self) {
    // Serialize the choice of new file names in a shared working directory.
    _queue = dispatch_queue_create(
      "com.facebook.origami.device-builder.files",
      dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
  }
  return self;
}

- (void)openDeviceInWindow:(NSWindow *)window completion:(DEBuilderDraftCompletion)completion
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  UTType *type = [UTType typeWithIdentifier:kDEDeviceBundleType];
  if (type) {
    panel.allowedContentTypes = @[ type ];
  }
  // A .origamidevice from a zip or a repository may not be known as a package yet: let folders with the extension in.
  panel.canChooseDirectories = YES;
  panel.treatsFilePackagesAsDirectories = NO;
  panel.delegate = self;
  panel.message = NSLocalizedString(@"Choose a .origamidevice file to add to your devices.", nil);
  [panel beginSheetModalForWindow:window
                completionHandler:^(NSModalResponse response) {
                  if (response != NSModalResponseOK || !panel.URL) {
                    return;
                  }
                  [self loadBundleAtURL:panel.URL asCopy:NO completion:completion];
                }];
}

- (BOOL)panel:(id)sender shouldEnableURL:(NSURL *)url
{
  NSNumber *isDirectory;
  [url getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:nil];
  return isDirectory.boolValue || [url.pathExtension.lowercaseString isEqualToString:@"origamidevice"];
}

- (void)loadBundleAtURL:(NSURL *)url asCopy:(BOOL)asCopy completion:(DEBuilderDraftCompletion)completion
{
  dispatch_async(_queue, ^{
    NSError *error;
    DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:url asCopy:asCopy error:&error];
    dispatch_async(dispatch_get_main_queue(), ^{
      completion(draft, error);
    });
  });
}

- (void)exportDraft:(DECustomDeviceDraft *)draft inWindow:(NSWindow *)window onError:(void (^)(NSError *))onError
{
  NSSavePanel *panel = [NSSavePanel savePanel];
  UTType *type = [UTType typeWithIdentifier:kDEDeviceBundleType];
  if (type) {
    panel.allowedContentTypes = @[ type ];
  }
  panel.nameFieldStringValue = [DECustomDeviceDraft bundleFileNameForDisplayName:draft.displayName];
  panel.message = NSLocalizedString(@"Anyone with Origami can open the file to add the device.", nil);
  DECustomDeviceDraft *snapshot = [draft copy];
  [panel beginSheetModalForWindow:window
                completionHandler:^(NSModalResponse response) {
                  if (response != NSModalResponseOK || !panel.URL) {
                    return;
                  }
                  NSURL *url = panel.URL;
                  dispatch_async(self->_queue, ^{
                    NSError *error;
                    if (![snapshot writeBundleToURL:url error:&error]) {
                      dispatch_async(dispatch_get_main_queue(), ^{
                        onError(error);
                      });
                    }
                  });
                }];
}

- (void)chooseImageInWindow:(NSWindow *)window overlay:(BOOL)overlay completion:(void (^)(NSURL *))completion
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  panel.allowedContentTypes = @[ UTTypePNG, UTTypeImage ];
  panel.message = overlay
    ? NSLocalizedString(@"Choose an image to draw over the screen, such as a notch or glare.", nil)
    : NSLocalizedString(@"Choose a picture of the device with a transparent screen.", nil);
  [panel beginSheetModalForWindow:window
                completionHandler:^(NSModalResponse response) {
                  if (response == NSModalResponseOK && panel.URL) {
                    completion(panel.URL);
                  }
                }];
}

- (void)importImageAtURL:(NSURL *)url
                   draft:(DECustomDeviceDraft *)draft
               colorName:(nullable NSString *)colorName
                 overlay:(BOOL)overlay
              completion:(DEBuilderFrameCompletion)completion
{
  DECustomDeviceDraft *snapshot = [draft copy];
  dispatch_async(_queue, ^{
    NSError *error;
    DEDeviceBuilderFramePlacement *placement = [DEDeviceBuilderFramePlacement importURL:url
                                                                                  draft:snapshot
                                                                              colorName:colorName
                                                                                overlay:overlay
                                                                                  error:&error];
    dispatch_async(dispatch_get_main_queue(), ^{
      completion(placement, error);
    });
  });
}

- (void)detectOpeningAtURL:(NSURL *)url completion:(DEBuilderFrameCompletion)completion
{
  dispatch_async(_queue, ^{
    DEDeviceBuilderFramePlacement *placement = [DEDeviceBuilderFramePlacement detectOpeningAtURL:url];
    dispatch_async(dispatch_get_main_queue(), ^{
      completion(placement, nil);
    });
  });
}

@end

NS_ASSUME_NONNULL_END
