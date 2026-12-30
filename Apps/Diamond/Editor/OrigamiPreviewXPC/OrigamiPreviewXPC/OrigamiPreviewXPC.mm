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

#import "OrigamiPreviewXPC.h"

#import <DEDevice/DEDeviceInfo.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DEComposition.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchPasteboard+Serialization.h>
#import <Renderer/DRPreview.h>
#import <Renderer/DeviceClientFactoryImpl.h>
#import <RendererBase/DRImage.h>

@implementation OrigamiPreviewService

- (instancetype)init
{
  self = [super init];
  if (self) {
    diamond::client::apple::DeviceClientFactoryImpl::registerFactory();
  }
  return self;
}

- (void)previewFromSerializedComposition:(NSData *)compData
                        serializedDevice:(NSDictionary *)serializedDevice
                          replyImageData:(void (^)(NSData *_Nullable))reply
{
  // The deserializer requires a resource destination even when there are no resources.
  NSURL *const resourceDestination = [NSURL URLWithString:@"/"];
  if (resourceDestination == nil) {
    reply(nil);
    return;
  }

  DEPatchPasteboard *const info = [DEPatchPasteboard patchPasteboardWithData:compData
                                                         resourceDestination:resourceDestination];
  if (info == nil) {
    reply(nil);
    return;
  }

  // Create a fake root with our graph and hierarchy.
  auto fakeRoot = [DERoot rootWithIdentifier:DEIdentifierInvalid patchGraph:info.graph layerHierarchy:info.hierarchy];

  NSMutableDictionary<NSString *, DEComponent *> *mutableComponents =
    [NSMutableDictionary dictionaryWithCapacity:info.documentComponents.count];
  [info.documentComponents
    enumerateKeysAndObjectsUsingBlock:^(NSString *key, DEComponentAndValues *value, __unused BOOL *stop) {
      if (value.component) {
        mutableComponents[key] = value.component;
      }
    }];
  NSDictionary<NSString *, DEComponent *> *components = [mutableComponents copy];

  auto *const composition = [[DEComposition alloc] initWithRoot:fakeRoot
                                       legacyDocumentComponents:components
                                       legacyExternalComponents:info.externalComponents ?: @{}
                                            componentSourceUUID:[DComponentReferenceSourceUUID empty]];

  DEDeviceInfo *const device = [[DEDeviceInfo alloc] initWithSerializedRepresentation:serializedDevice];
  if (device == nil) {
    reply(nil);
    return;
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    [DRPreview previewRootOfComposition:composition
      values:info.values ?: @{}
      resources:info.resources
      device:device
      completion:^(DRImage *_Nullable image) {
        if (!image) {
          reply(nil);
        } else {
          reply([image dataRepresentation]);
        }
      }];
  });
}

- (void)queryStatus:(nonnull void (^)(NSNumber *_Nonnull))reply
{
  reply(@YES);
}

@end
