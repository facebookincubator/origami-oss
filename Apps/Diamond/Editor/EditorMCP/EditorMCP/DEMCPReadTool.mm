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

#import "DEMCPReadTool.h"

#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEDocumentRegistry.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorMCP/DEMCPContainerRead.h>
#import <EditorMCP/DEMCPDocumentComponent.h>
#import <EditorMCP/DEMCPReadDocument.h>
#import <MCPServer/DEMCPToolResult.h>
#import <Model/DECompactIdentifierRegistry.h>
#import <Model/DEComposition.h>
#import <Utils/DESafeAccess.h>

NS_ASSUME_NONNULL_BEGIN

@implementation DEMCPReadTool {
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
  return @"read";
}

- (NSString *)toolDescription
{
  return @"Reads the patches, layers and comments of the root or one component.\n"
         @"\n"
         @"- path: reads a closed .origami file without opening it. Origami's example patterns are in Origami Studio.app/Contents/Resources/WelcomeWindowExternal.\n"
         @"\n"
         @"Reading the result:\n"
         @"- Use ids to identify patches and layers; names can repeat and cause conflicts.\n"
         @"- An input not listed is at its default.\n"
         @"- In a component, each port is the patch whose `publishes` names it. Repeated port names read as `Name#n`, and edit takes them that way.\n"
         @"- Patch-driven layer properties are binding patches (`builtin.layer.binding`) in `patches`, not on the layer.\n"
         @"- A masked layer is listed in its mask's `masked` but lays out in the mask's parent. The mask is never drawn.\n"
         @"- `virtualSublayer` stands for the children passed into a component; its `protocol` matches ports to child properties by `tag`. `controlledBy` marks a property the parent component sets.\n"
         @"- A Global receiver reads the nearest global broadcaster with its name and type: its container, then enclosing components, then the root.\n"
         @"- `loopBehavior`: `Pass into Component` brings a loop inside as a loop; `Loop the Component` runs the component once per item.\n"
         @"- Value formats: describe `types: true`.";
}

- (NSDictionary<NSString *, id> *)inputSchema
{
  return @{
    @"type" : @"object",
    @"properties" : @ {
      @"document" :
        @ {@"type" : @"string", @"description" : @"The `document` id from list_documents. Pass this or `path`."},
      @"path" :
        @ {@"type" : @"string", @"description" : @"The absolute path to a .origami file, instead of `document`."},
      @"component" : @ {
        @"type" : @"string",
        @"description" :
          @"A component prototype from list_components. Omit for the root. An instance's internals are in its component."
      },
    },
  };
}

- (void)resultForArguments:(NSDictionary<NSString *, id> *)arguments completion:(DEMCPToolCompletion)completion
{
  DEMCPReadDocument(arguments, _documentController, ^(DEDocument *document, NSString *error) {
    DESafeCallBlock(completion,
                    error ? [DEMCPToolResult errorWithMessage:error]
                          : [self _resultForArguments:arguments document:document]);
  });
}

- (DEMCPToolResult *)_resultForArguments:(NSDictionary<NSString *, id> *)arguments document:(DEDocument *)document
{
  DEModelController *const modelController = document.modelController;
  NSString *const prototype = DESafeString(arguments[@"component"]);
  DEComposition *const composition = modelController.composition;
  if (!composition) {
    return [DEMCPToolResult errorWithMessage:@"Document has not loaded a composition."];
  }
  DEPatchContainer *container = composition.root;
  DEMCPDocumentComponent *documentComponent = nil;
  if (prototype && ![prototype isEqualToString:@"root"]) {
    documentComponent = [DEMCPDocumentComponent componentWithPrototype:prototype composition:composition];
    if (!documentComponent) {
      return [DEMCPToolResult
        errorWithMessage:[NSString stringWithFormat:@"Unknown component: %@. Call list_components for the components.",
                                                    prototype]];
    }
    container = documentComponent.component;
  }

  NSMutableDictionary<NSString *, id> *const result = [NSMutableDictionary dictionary];
  if (NSString *const path = DESafeString(arguments[@"path"])) {
    result[@"path"] = path;
    result[@"editable"] = @NO;
  } else {
    result[@"document"] = arguments[@"document"];
    result[@"revision"] = @(modelController.revision);
  }
  [result addEntriesFromDictionary:DEMCPReadContainer(container,
                                                      documentComponent.external,
                                                      [modelController compactIdentifierRegistryForContainer:container],
                                                      [modelController staticPortValuesForContainer:container],
                                                      [modelController commentMembershipForContainer:container],
                                                      modelController)];
  return [DEMCPToolResult successWithJSONObject:result];
}

@end

NS_ASSUME_NONNULL_END
