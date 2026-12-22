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

#import "DEMCPCloseDocumentTool.h"

#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEDocumentRegistry.h>
#import <MCPServer/DEMCPToolResult.h>
#import <Utils/DESafeAccess.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DEMCPCloseDocumentTool {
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
  return @"close_document";
}

- (NSString *)toolDescription
{
  return @"Closes one saved, unmodified document by its session id. Never saves or discards changes.";
}

- (NSDictionary<NSString *, id> *)inputSchema
{
  return @{
    @"type" : @"object",
    @"properties" : @ {
      @"document" : @ {@"type" : @"string", @"description" : @"The `document` id from list_documents."},
    },
    @"required" : @[ @"document" ],
  };
}

- (void)resultForArguments:(NSDictionary<NSString *, id> *)arguments completion:(DEMCPToolCompletion)completion
{
  DESafeCallBlock(completion, [self _closeDocumentWithIdentifier:DESafeString(arguments[@"document"])]);
}

- (DEMCPToolResult *)_closeDocumentWithIdentifier:(nullable NSString *)identifier
{
  if (!identifier.length) {
    return [DEMCPToolResult errorWithMessage:@"Missing document. Call list_documents for the open documents."];
  }
  DEDocumentRegistry *const registry = _documentController.documentRegistry;
  DEDocument *const document = DESafeCastToClass([registry documentForSessionIdentifier:identifier], DEDocument);
  if (!document || ![_documentController.documents containsObject:document]) {
    return [DEMCPToolResult
      errorWithMessage:[NSString stringWithFormat:@"Unknown document: %@. Call list_documents for the open documents.",
                                                  identifier]];
  }
  if (document.isLoading || document.isSaving) {
    return [DEMCPToolResult errorWithMessage:@"The document is loading or saving. Nothing was closed."];
  }
  if (!document.fileURL.isFileURL || document.isDraft || document.isDocumentEdited || document.hasUnautosavedChanges ||
      ![NSFileManager.defaultManager fileExistsAtPath:document.fileURL.path]) {
    return [DEMCPToolResult errorWithMessage:@"The document is untitled or has unsaved changes. Nothing was closed."];
  }
  for (NSWindowController *controller in document.windowControllers) {
    if (controller.isWindowLoaded && controller.window.attachedSheet) {
      return [DEMCPToolResult errorWithMessage:@"The document is waiting for a dialog to finish. Nothing was closed."];
    }
  }

  // The MCP server dispatches on the main thread. Do not yield between these checks and close,
  // or ask AppKit to present a save/discard prompt.
  [document close];
  if ([registry documentForSessionIdentifier:identifier] || [_documentController.documents containsObject:document]) {
    return [DEMCPToolResult errorWithMessage:@"Could not confirm that the document closed."];
  }
  return [DEMCPToolResult successWithJSONObject:@{@"document" : identifier, @"closed" : @YES}];
}

@end

NS_ASSUME_NONNULL_END
