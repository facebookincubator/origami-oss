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

#import "DEJavascriptPromptEditorContentProvider.h"

#import <AIGenerationCore/DESystemPromptLibrary.h>
#import <ComponentInfoLib/DEPatchPromptEditorAnalyticsSession.h>
#import <ComponentInfoLib/DEPatchPromptRequestOutcome.h>
#import <ComponentInfoLib/DEPatchPromptState.h>
#import <DesktopUIUtils/NSMenu+DEAdditions.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorModel/DEInsertionModel.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchEditorData+Utils.h>
#import <Model/DEPatchEditorDataJavascriptPrompt.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortModel.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DEValue.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DEScriptTemplate.h>
#import <ViewUtils/DECodeEditorEvaTheme.h>
#import <ViewUtils/DECodeEditorView.h>

#import "DEJavascriptPatchRequestManager.h"

NS_ASSUME_NONNULL_BEGIN

NS_INLINE DEPatchPromptRequestOutcome *OutcomeFromJSResult(DEJavascriptPatchRequestResult *result)
{
  return [[DEPatchPromptRequestOutcome alloc] initWithPrompt:result.prompt
                                                resultSource:result.resultJS
                                                       title:result.title
                                                       error:result.error
                                               requestTarget:result.requestTarget
                                                      edited:result.edited];
}

@implementation DEJavascriptPromptEditorContentProvider {
  __weak DEEditor *_editor;
  __weak id<DEEditorControllerInterface> _editorInterface;
  void (^_openJSConsole)(void);
  // The resource URL backing the current script. Updated on each save so we keep
  // proper undo/redo without losing the script.
  NSURL *_existingResourceURL;
}

- (instancetype)initWithOpenJSConsole:(void (^)(void))openJSConsole
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _openJSConsole = [openJSConsole copy];
  return self;
}

- (void)configureWithEditor:(DEEditor *)editor editorInterface:(id<DEEditorControllerInterface>)editorInterface
{
  _editor = editor;
  _editorInterface = editorInterface;
}

#pragma mark - Code Editor

- (DECodeEditorView *)newCodeEditorView
{
  return [[DECodeEditorView alloc] initWithLanguage:DECodeEditorLanguageJavaScript theme:[DECodeEditorEvaTheme new]];
}

- (NSTimeInterval)manualEditingDebounceDelay
{
  return 1.0;
}

#pragma mark - Source

- (NSString *)loadCurrentSourceForInstance:(DEPatchInstance *)instance
{
  DEResourceInfo *const resource = [self _currentResourceInfoForInstance:instance];
  _existingResourceURL = resource.urlsForType[@(DEResourceInfoURLTypeFile)];
  // TODO(Stack): Error handling
  NSString *const fileContents = [[NSString alloc] initWithContentsOfURL:_existingResourceURL
                                                                encoding:NSUTF8StringEncoding
                                                                   error:nil];
  return fileContents ?: @"";
}

- (nullable NSString *)defaultSourceTemplate
{
  return [NSString stringWithContentsOfURL:DEScriptTemplate.scriptFileURL encoding:NSUTF8StringEncoding error:nil];
}

- (nullable NSString *)applySource:(NSString *)source forInstance:(DEPatchInstance *)instance
{
  NSData *const data = [source dataUsingEncoding:NSUTF8StringEncoding];
  // Write to a new file and re-import so undo/redo preserves the script.
  _existingResourceURL = [[[_existingResourceURL URLByDeletingLastPathComponent]
    URLByAppendingPathComponent:NSUUID.UUID.UUIDString] URLByAppendingPathExtension:@"js"];
  [data writeToURL:_existingResourceURL atomically:YES];
  DEPatchInstance *const live = [self _liveInstanceForIdentifier:instance.identifier] ?: instance;
  DEResourceInfo *const resource = [self _currentResourceInfoForInstance:live];
  [_editor.modelController.resourceManager updateScript:resource toResourceAtURL:_existingResourceURL];
  // Javascript errors surface in the JS console, not inline.
  return nil;
}

- (NSString *)decorateGeneratedSource:(NSString *)source promptState:(DEPatchPromptState *)promptState
{
  NSMutableString *const header = [NSMutableString new];
  [header appendString:@"/**\n"];
  [header appendString:@"Generated from\n"];
  [header appendFormat:@"  - Original Prompt: %@\n", promptState.originalPrompt ?: @""];
  for (NSString *const edit in promptState.additionalEdits) {
    [header appendFormat:@"  - Edit: %@\n", edit ?: @""];
  }
  [header appendString:@" */\n"];
  return [NSString stringWithFormat:@"%@\n%@", header, source];
}

#pragma mark - System Prompt

- (DESystemPromptLibrary *)systemPromptLibrary
{
  return [DESystemPromptLibrary sharedLibrary];
}

#pragma mark - Requests

- (nullable DEJavascriptPatchRequestManager *)_requestManager
{
  return _editorInterface.javascriptPatchRequestManager;
}

- (BOOL)hasActiveRequestForInstance:(DEPatchInstance *)instance
{
  return [[self _requestManager] hasActiveRequestForPatchInstance:instance];
}

- (nullable DEPatchPromptRequestOutcome *)consumePendingOutcomeForInstance:(DEPatchInstance *)instance
{
  DEJavascriptPatchRequestResult *const result = [[self _requestManager] consumeResultForPatchInstance:instance];
  return result ? OutcomeFromJSResult(result) : nil;
}

- (void)submitGenerationForInstance:(DEPatchInstance *)instance
                             prompt:(NSString *)prompt
                         completion:(DEPatchPromptOutcomeBlock)completion
{
  [[self _requestManager] submitRequestForPatchInstance:instance
                                                 prompt:prompt
                                             completion:^(DEJavascriptPatchRequestResult *result) {
                                               completion(OutcomeFromJSResult(result));
                                             }];
}

- (void)submitEditForInstance:(DEPatchInstance *)instance
                   editPrompt:(NSString *)editPrompt
                currentSource:(NSString *)currentSource
                   completion:(DEPatchPromptOutcomeBlock)completion
{
  [[self _requestManager] submitEditRequestForPatchInstance:instance
                                                 editPrompt:editPrompt
                                                  currentJS:currentSource
                                                 completion:^(DEJavascriptPatchRequestResult *result) {
                                                   completion(OutcomeFromJSResult(result));
                                                 }];
}

- (void)observeRequestForInstance:(DEPatchInstance *)instance completion:(DEPatchPromptOutcomeBlock)completion
{
  [[self _requestManager] observeRequestForPatchInstance:instance
                                              completion:^(DEJavascriptPatchRequestResult *result) {
                                                completion(OutcomeFromJSResult(result));
                                              }];
}

- (void)removeObserverForInstance:(DEPatchInstance *)instance
{
  [[self _requestManager] removeObserverForPatchInstance:instance];
}

- (void)cancelRequestForInstance:(DEPatchInstance *)instance
{
  [[self _requestManager] cancelRequestForPatchInstance:instance];
}

#pragma mark - Prompt State

- (nullable DEPatchPromptState *)loadPromptStateForInstance:(DEPatchInstance *)instance
{
  DEPatchEditorDataJavascriptPrompt *const prompt = instance.editorData.javascriptPrompt;
  if (!prompt) {
    return nil;
  }
  return [[DEPatchPromptState alloc] initWithUnsubmittedPrompt:prompt.unsubmittedPrompt ?: @""
                                                originalPrompt:prompt.originalPrompt ?: @""
                                               additionalEdits:prompt.additionalEdits ?: @[]
                                                    lastRating:prompt.lastRating
                                            codeEditorExpanded:prompt.codeEditorExpanded];
}

- (void)storePromptState:(DEPatchPromptState *)state forInstance:(DEPatchInstance *)instance
{
  DEPatchEditorDataJavascriptPrompt *const prompt =
    [[DEPatchEditorDataJavascriptPrompt alloc] initWithUnsubmittedPrompt:state.unsubmittedPrompt
                                                          originalPrompt:state.originalPrompt
                                                         additionalEdits:state.additionalEdits
                                                              lastRating:state.lastRating
                                                      codeEditorExpanded:state.codeEditorExpanded];
  [self _mutateInstanceForIdentifier:instance.identifier
                               block:^DEPatchInstance *(DEPatchInstance *current) {
                                 DEPatchEditorData *editorData =
                                   current.editorData ?: [DEPatchEditorData emptyRootEditorData];
                                 return [current modelByApplyingEditorData:[editorData withJavascriptPrompt:prompt]];
                               }];
}

#pragma mark - More Menu + Analytics

- (NSArray<NSMenuItem *> *)additionalMoreMenuItemsForInstance:(DEPatchInstance *)instance
{
  NSMenuItem *const consoleItem = [NSMenuItem new];
  consoleItem.title = NSLocalizedString(@"Open Console", @"Opens the Console if it's not already visible");
  consoleItem.target = self;
  consoleItem.action = @selector(_openJSConsole:);

  NSMenuItem *const openWithItem = [NSMenuItem new];
  openWithItem.title = NSLocalizedString(@"Open With", @"Opens a JavaScript File in an external editor");
  [openWithItem setSubmenu:[NSMenu menuOpenWithExternalAppForURL:_existingResourceURL
                                                        selector:@selector(_openWithSelectedApp:)
                                                          target:self]];
  return @[ consoleItem, openWithItem ];
}

- (nullable DEPatchPromptEditorAnalyticsSession *)makeAnalyticsSessionForInstance:(DEPatchInstance *)instance
                                                                  editorInterface:
                                                                    (id<DEEditorControllerInterface>)editorInterface
{
  NSString *documentIdentifier = editorInterface.documentIdentifier;
  if (!documentIdentifier) {
    return nil;
  }

  return
    [[DEPatchPromptEditorAnalyticsSession alloc] initWithDocumentIdentifier:documentIdentifier
                                                         previousDocumentId:editorInterface.previousDocumentIdentifier
                                                             pixelcloudCode:editorInterface.pixelcloudShortCode
                                                            patchIdentifier:instance.identifier];
}

#pragma mark - Menu Actions

- (void)_openJSConsole:(NSMenuItem *)sender
{
  DESafeCallBlock(_openJSConsole);
}

- (void)_openWithSelectedApp:(NSMenuItem *)sender
{
  NSURL *const appURL = sender.representedObject;
  [[NSWorkspace sharedWorkspace] openURLs:@[ _existingResourceURL ]
                     withApplicationAtURL:appURL
                            configuration:[NSWorkspaceOpenConfiguration configuration]
                        completionHandler:nil];
}

#pragma mark - Helpers

- (nullable DEPatchInstance *)_liveInstanceForIdentifier:(DEIdentifier)identifier
{
  return [[_editor currentContainerInsertionModel].patch.patchGraph findPatchWithIdentifier:identifier];
}

- (void)_mutateInstanceForIdentifier:(DEIdentifier)identifier
                               block:(DEPatchInstance *(NS_NOESCAPE ^)(DEPatchInstance *current))block
{
  DEInsertionModel *insertionModel = [_editor currentContainerInsertionModel];
  DEPatchInstance *const current = [self _liveInstanceForIdentifier:identifier];
  if (!current) {
    return;
  }
  DEPatchInstance *const updated = block(current);
  insertionModel = [insertionModel insertionModelWithPatch:[insertionModel.patch modelWithUpdate:updated]];
  [_editor insertInsertionModel:insertionModel];
}

- (DEResourceInfo *)_currentResourceInfoForInstance:(DEPatchInstance *)instance
{
  DEPortModel *const sourcePort = instance.inputs.firstObject;
  DEValue *const currentValue = [_editorInterface valueForPort:sourcePort ofPatch:instance component:NSNotFound];
  DEResourceManager *const resourceManager = _editorInterface.modelController.resourceManager;
  return [resourceManager resourceInfoForOpaque:currentValue.opaqueValue];
}

@end

NS_ASSUME_NONNULL_END
