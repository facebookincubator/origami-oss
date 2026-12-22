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

#import "DEMCPOpenDocumentTool.h"

#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEDocumentRegistry.h>
#import <EditorMCP/DEMCPOrigamiFile.h>
#import <MCPServer/DEMCPToolResult.h>
#import <Utils/DESafeAccess.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEMCPOpenDocumentTool () <DEDocumentControllerDocumentObserver>
@end

@implementation DEMCPOpenDocumentTool {
  DEDocumentController *_documentController;
  // Calls waiting for a document to finish loading or close.
  NSMapTable<DEDocument *, NSMutableArray<DEMCPToolCompletion> *> *_waitingCompletions;
}

- (instancetype)initWithDocumentController:(DEDocumentController *)documentController
{
  self = [super init];
  if (self) {
    _documentController = documentController;
    _waitingCompletions = [NSMapTable strongToStrongObjectsMapTable];
    [documentController addDocumentObserver:self];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(_documentDidFinishLoading:)
                                               name:DEDocumentDidFinishLoadingNotification
                                             object:nil];
  }
  return self;
}

- (NSString *)name
{
  return @"open_document";
}

- (NSString *)toolDescription
{
  return @"Opens a .origami file in a window and returns its `document` id.";
}

- (NSDictionary<NSString *, id> *)inputSchema
{
  return @{
    @"type" : @"object",
    @"properties" : @ {
      @"path" : @ {@"type" : @"string", @"description" : @"The absolute path to a .origami file."},
      @"add_to_recents" : @ {
        @"type" : @"boolean",
        @"default" : @YES,
        @"description" : @"Set to false for a scratch file. The opened instance stays out of Open Recent, even after "
                         @"Save As. Does not change the policy of a document that is already open."
      },
    },
    @"required" : @[ @"path" ],
  };
}

- (void)resultForArguments:(NSDictionary<NSString *, id> *)arguments completion:(DEMCPToolCompletion)completion
{
  NSString *const path = DESafeString(arguments[@"path"]);
  NSURL *const url = DEMCPOrigamiFileURL(path);
  if (!url) {
    DESafeCallBlock(completion, [DEMCPToolResult errorWithMessage:DEMCPOrigamiFileError(path)]);
    return;
  }
  NSNumber *const addToRecents = DESafeCastToClass(arguments[@"add_to_recents"], NSNumber);
  if (arguments[@"add_to_recents"] &&
      (!addToRecents || CFGetTypeID((__bridge CFTypeRef)addToRecents) != CFBooleanGetTypeID())) {
    DESafeCallBlock(completion, [DEMCPToolResult errorWithMessage:@"add_to_recents must be a Boolean."]);
    return;
  }
  void (^didOpen)(NSDocument *_Nullable, BOOL, NSError *_Nullable) =
    ^(NSDocument *_Nullable opened, BOOL alreadyOpen, NSError *_Nullable error) {
      [self _didOpenDocument:DESafeCastToClass(opened, DEDocument) path:path completion:completion];
    };
  if (addToRecents && !addToRecents.boolValue) {
    [_documentController openScratchDocumentWithContentsOfURL:url completionHandler:didOpen];
  } else {
    [_documentController openDocumentWithContentsOfURL:url display:YES completionHandler:didOpen];
  }
}

- (void)_didOpenDocument:(nullable DEDocument *)opened path:(NSString *)path completion:(DEMCPToolCompletion)completion
{
  if (!opened) {
    DESafeCallBlock(completion, [DEMCPToolResult errorWithMessage:DEMCPOrigamiFileError(path)]);
    return;
  }
  DEDocument *const document = opened;
  if (!document.isLoading) {
    DESafeCallBlock(completion, [self _resultForDocument:document]);
    return;
  }
  NSMutableArray<DEMCPToolCompletion> *waiting = [_waitingCompletions objectForKey:document];
  if (!waiting) {
    waiting = [NSMutableArray array];
    [_waitingCompletions setObject:waiting forKey:document];
  }
  [waiting addObject:[completion copy]];
}

- (void)_documentDidFinishLoading:(NSNotification *)notification
{
  [self _answerCallsWaitingForDocument:DESafeCastToClass(notification.object, DEDocument)];
}

- (void)documentController:(DEDocumentController *)controller didAddDocument:(NSDocument *)document
{
}

- (void)documentController:(DEDocumentController *)controller didRemoveDocument:(NSDocument *)document
{
  // A document closed while loading never finishes; its calls get the closed error.
  [self _answerCallsWaitingForDocument:DESafeCastToClass(document, DEDocument)];
}

- (void)_answerCallsWaitingForDocument:(nullable DEDocument *)maybeDocument
{
  if (!maybeDocument) {
    return;
  }
  DEDocument *const document = maybeDocument;
  NSArray<DEMCPToolCompletion> *const waiting = [_waitingCompletions objectForKey:document];
  if (!waiting) {
    return;
  }
  [_waitingCompletions removeObjectForKey:document];
  DEMCPToolResult *const result = [self _resultForDocument:document];
  for (DEMCPToolCompletion completion in waiting) {
    DESafeCallBlock(completion, result);
  }
}

- (DEMCPToolResult *)_resultForDocument:(DEDocument *)document
{
  NSString *const identifier = [_documentController.documentRegistry sessionIdentifierForDocument:document];
  if (!identifier) {
    return [DEMCPToolResult
      errorWithMessage:[NSString stringWithFormat:@"%@ was closed before it finished opening.", document.displayName]];
  }
  return [DEMCPToolResult successWithJSONObject:@{@"document" : identifier, @"path" : document.fileURL.path ?: @""}];
}

@end

NS_ASSUME_NONNULL_END
