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

#import "DEMCPSetDeviceTool.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEDocumentRegistry.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEModelController.h>
#import <EditorMCP/DEMCPDeviceJSON.h>
#import <EditorUtils/DEUndoManager.h>
#import <MCPServer/DEMCPToolResult.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>

NS_ASSUME_NONNULL_BEGIN

static NSString *const kDEMCPSetDeviceUndoGroup = @"DEMCPSetDevice";
static const NSUInteger kDEMCPDeviceSettleChecks = 10;
static const NSTimeInterval kDEMCPDeviceSettleInterval = 0.1;

/// Every device the picker offers, by type, for an agent that named one Origami does not have.
static NSString *_deviceList(NSArray<DEDeviceInfo *> *devices)
{
  NSDictionary<NSString *, NSArray<DEDeviceInfo *> *> *const byType =
    [devices groupBy:^id _Nullable(DEDeviceInfo *device) {
      return device.type.length > 0 ? device.type : @"other";
    }];
  NSArray<NSString *> *const groups =
    [[byType.allKeys sortedArrayUsingSelector:@selector(compare:)] map:^id(NSString *type) {
      NSArray<NSString *> *const names = [byType[type] map:^id(DEDeviceInfo *device) {
        return device.displayName ?: device.key ?: @"";
      }];
      return [NSString stringWithFormat:@"%@: %@", type, [names componentsJoinedByString:@", "]];
    }];
  return [groups componentsJoinedByString:@"; "];
}

@implementation DEMCPSetDeviceTool {
  DEDocumentController *_documentController;
}

- (instancetype)initWithDocumentController:(DEDocumentController *)documentController
{
  self = [super init];
  if (self) {
    _documentController = documentController;
  }
  return self;
}

- (NSString *)name
{
  return @"set_device";
}

- (NSString *)toolDescription
{
  return @"Sets the device a document is designed for and shown on. The Viewer, the canvas and Screen-sized layers follow it. It saves with the document and the user can undo it, but it doesn't make earlier reads stale.";
}

- (NSDictionary<NSString *, id> *)inputSchema
{
  return @{
    @"type" : @"object",
    @"properties" : @ {
      @"document" : @ {@"type" : @"string", @"description" : @"The `document` id from list_documents."},
      @"device" : @ {
        @"type" : @"string",
        @"description" :
          @R"(A device name as the device picker lists it ("iPhone 17"), or its key. editor_state shows the current one.)"
      },
      @"color" : @ {
        @"type" : @"string",
        @"description" :
          @"One of the device's `colors`. Without it, the current color stays when the new device has it."
      },
    },
    @"required" : @[ @"document", @"device" ],
  };
}

- (void)resultForArguments:(NSDictionary<NSString *, id> *)arguments completion:(DEMCPToolCompletion)completion
{
  NSString *const problem = [self _pickDeviceForArguments:arguments];
  if (problem) {
    DESafeCallBlock(completion, [DEMCPToolResult errorWithMessage:problem]);
    return;
  }
  NSString *const sessionIdentifier = DESafeString(arguments[@"document"]) ?: @"";
  DEDocument *const document = DESafeCastToClass(
    [_documentController.documentRegistry documentForSessionIdentifier:sessionIdentifier], DEDocument);
  _answerOnceSettled(document.modelController, sessionIdentifier, nil, kDEMCPDeviceSettleChecks, completion);
}

/// The Viewer resizes for the new device (its orientation and screen size) after the pick, so the answer waits until the
/// device stops changing between two checks.
static void _answerOnceSettled(DEModelController *_Nullable modelController,
                               NSString *sessionIdentifier,
                               DEDeviceInfo *_Nullable previous,
                               NSUInteger checksLeft,
                               DEMCPToolCompletion completion)
{
  DEDeviceInfo *const device = modelController.device;
  if (!modelController || !device) {
    DESafeCallBlock(completion, [DEMCPToolResult errorWithMessage:@"The document closed."]);
    return;
  }
  DEDeviceInfo *const earlier = previous;
  if ((earlier && [device isEqualToDeviceInfo:earlier]) || checksLeft == 0) {
    DESafeCallBlock(completion, [DEMCPToolResult successWithJSONObject:@{
                      @"document" : sessionIdentifier,
                      @"revision" : @(modelController.revision),
                      @"device" : DEMCPDeviceJSON(device, modelController.deviceColor),
                    }]);
    return;
  }
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(kDEMCPDeviceSettleInterval * NSEC_PER_SEC)),
                 dispatch_get_main_queue(),
                 ^{
                   _answerOnceSettled(modelController, sessionIdentifier, device, checksLeft - 1, completion);
                 });
}

/// Picks the device, or says why not.
- (nullable NSString *)_pickDeviceForArguments:(NSDictionary<NSString *, id> *)arguments
{
  NSString *const sessionIdentifier = DESafeString(arguments[@"document"]);
  DEDocument *const document = sessionIdentifier
    ? DESafeCastToClass([_documentController.documentRegistry documentForSessionIdentifier:sessionIdentifier],
                        DEDocument)
    : nil;
  if (!document) {
    return [NSString stringWithFormat:@"Unknown document: %@. Call list_documents for the open documents.",
                                      sessionIdentifier ?: @"(missing)"];
  }
  DEModelController *const modelController = document.modelController;
  id<DEEditorControllerInterface> const window =
    DESafeCastToProtocol(modelController.editor.delegate, DEEditorControllerInterface);
  if (!window) {
    return [NSString stringWithFormat:@"Document %@ has no editor window yet.", sessionIdentifier];
  }
  NSString *const requested = DESafeString(arguments[@"device"]) ?: @"";
  DEDeviceLibrary *const library = [DEDeviceLibrary sharedLibrary];
  // The shown device comes first: another can have the same key or name.
  DEDeviceInfo *const shown = modelController.device;
  NSArray<DEDeviceInfo *> *const devices = [@[ shown ] arrayByAddingObjectsFromArray:library.devices];
  DEDeviceInfo *const device = [shown.key isEqualToString:requested] ? shown : [library deviceWithKey:requested]
    ?: [devices de_firstObjectPassingTest:^BOOL(DEDeviceInfo *candidate, NSUInteger idx, BOOL *stop) {
        return [candidate.displayName.lowercaseString isEqualToString:requested.lowercaseString];
      }];
  if (!device) {
    return [NSString stringWithFormat:@"Origami has no device named %@. Devices by type: %@.",
                                      requested,
                                      _deviceList(library.devices)];
  }
  NSString *const color = DESafeString(arguments[@"color"]);
  if (color && ![device.colors containsObject:color]) {
    return [NSString
      stringWithFormat:@"%@ comes in %@, not %@.",
                       device.displayName,
                       device.colors.count > 0 ? [device.colors componentsJoinedByString:@", "] : @"one color",
                       color];
  }
  // As edit: an explicit top-level group rather than an automatic per-event one, which an agent's call would leave open
  // until the app next goes idle.
  DEUndoManager *const undoManager = modelController.undoManager;
  if (undoManager.groupingLevel > 0) {
    return @"Origami is in the middle of another change. Nothing was changed: try again.";
  }
  const BOOL groupsByEvent = undoManager.groupsByEvent;
  undoManager.groupsByEvent = NO;
  [undoManager beginUndoGroupingWithIdentifier:kDEMCPSetDeviceUndoGroup];
  [window pickSimulatedDevice:device color:color];
  [undoManager setActionName:NSLocalizedString(@"Change Device", @"Undo name for an agent picking a device")];
  [undoManager endUndoGroupingWithIdentifier:kDEMCPSetDeviceUndoGroup];
  undoManager.groupsByEvent = groupsByEvent;
  return nil;
}

@end

NS_ASSUME_NONNULL_END
