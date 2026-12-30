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

#import "DEShaderPromptEditorContentProvider.h"

#import <AIGenerationCore/DESystemPromptLibrary.h>
#import <ComponentInfoLib/DEPatchPromptRequestOutcome.h>
#import <ComponentInfoLib/DEPatchPromptState.h>
#import <ComponentInfoLib/DESKSLShaderPatchEditor.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEShaderPatchRequestManager.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchEditorDataShaderPrompt.h>
#import <Model/DEPatchModel.h>
#import <ViewUtils/DECodeEditorEvaTheme.h>
#import <ViewUtils/DECodeEditorSKSLLanguageService.h>
#import <ViewUtils/DECodeEditorView.h>

NS_ASSUME_NONNULL_BEGIN

// Matches the debounce used by the standalone shader editor before it was unified.
static const NSTimeInterval kDEShaderManualEditingDebounceDelay = 0.75;

NS_INLINE DEPatchPromptRequestOutcome *OutcomeFromShaderResult(DEShaderPatchRequestResult *result)
{
  return [[DEPatchPromptRequestOutcome alloc] initWithPrompt:result.prompt
                                                resultSource:result.resultSource
                                                       title:result.title
                                                       error:result.error
                                               requestTarget:result.requestTarget
                                                      edited:result.edited];
}

@implementation DEShaderPromptEditorContentProvider {
  __weak DEEditor *_editor;
  __weak id<DEEditorControllerInterface> _editorInterface;
  // Captured when the source is loaded so -defaultSourceTemplate can return it.
  NSString *_defaultSource;
}

- (void)configureWithEditor:(DEEditor *)editor editorInterface:(id<DEEditorControllerInterface>)editorInterface
{
  _editor = editor;
  _editorInterface = editorInterface;
}

#pragma mark - Code Editor

- (DECodeEditorView *)newCodeEditorView
{
  return [[DECodeEditorView alloc] initWithLanguageService:[DECodeEditorSKSLLanguageService new]
                                                     theme:[DECodeEditorEvaTheme new]];
}

- (NSTimeInterval)manualEditingDebounceDelay
{
  return kDEShaderManualEditingDebounceDelay;
}

#pragma mark - Source

- (NSString *)loadCurrentSourceForInstance:(DEPatchInstance *)instance
{
  _defaultSource = [DESKSLShaderPatchEditor defaultShaderSourceForPatchIdentifier:instance.identifier editor:_editor];
  return [DESKSLShaderPatchEditor loadShaderSourceForPatchIdentifier:instance.identifier
                                                              editor:_editor
                                                     editorInterface:_editorInterface];
}

- (nullable NSString *)defaultSourceTemplate
{
  return _defaultSource;
}

- (nullable NSString *)applySource:(NSString *)source forInstance:(DEPatchInstance *)instance
{
  DESKSLCompilationResult *const result = [DESKSLShaderPatchEditor compileAndApplySource:source
                                                                       toPatchIdentifier:instance.identifier
                                                                                  editor:_editor];
  if (result.success) {
    return nil;
  }
  NSMutableString *const message = [NSMutableString new];
  for (DESKSLCompilationError *const error in result.errors) {
    [message appendFormat:@"Line %ld: %@\n", (long)error.line, error.message];
  }
  return message;
}

- (NSString *)decorateGeneratedSource:(NSString *)source promptState:(DEPatchPromptState *)promptState
{
  // The generated SKSL is used as-is; prompt history lives in editor data.
  return source;
}

#pragma mark - System Prompt

- (DESystemPromptLibrary *)systemPromptLibrary
{
  return [DESystemPromptLibrary sharedShaderLibrary];
}

#pragma mark - Requests

- (nullable DEShaderPatchRequestManager *)_requestManager
{
  return _editorInterface.shaderPatchRequestManager;
}

- (BOOL)hasActiveRequestForInstance:(DEPatchInstance *)instance
{
  return [[self _requestManager] hasActiveRequestForPatchInstance:instance];
}

- (nullable DEPatchPromptRequestOutcome *)consumePendingOutcomeForInstance:(DEPatchInstance *)instance
{
  DEShaderPatchRequestResult *const result = [[self _requestManager] consumeResultForPatchInstance:instance];
  return result ? OutcomeFromShaderResult(result) : nil;
}

- (void)submitGenerationForInstance:(DEPatchInstance *)instance
                             prompt:(NSString *)prompt
                         completion:(DEPatchPromptOutcomeBlock)completion
{
  [[self _requestManager] submitRequestForPatchInstance:instance
                                                 prompt:prompt
                                             completion:^(DEShaderPatchRequestResult *result) {
                                               completion(OutcomeFromShaderResult(result));
                                             }];
}

- (void)submitEditForInstance:(DEPatchInstance *)instance
                   editPrompt:(NSString *)editPrompt
                currentSource:(NSString *)currentSource
                   completion:(DEPatchPromptOutcomeBlock)completion
{
  [[self _requestManager] submitEditRequestForPatchInstance:instance
                                                 editPrompt:editPrompt
                                              currentSource:currentSource
                                                 completion:^(DEShaderPatchRequestResult *result) {
                                                   completion(OutcomeFromShaderResult(result));
                                                 }];
}

- (void)observeRequestForInstance:(DEPatchInstance *)instance completion:(DEPatchPromptOutcomeBlock)completion
{
  [[self _requestManager] observeRequestForPatchInstance:instance
                                              completion:^(DEShaderPatchRequestResult *result) {
                                                completion(OutcomeFromShaderResult(result));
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
  DEPatchEditorDataShaderPrompt *const prompt = instance.editorData.shaderPrompt;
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
  DEPatchEditorDataShaderPrompt *const prompt =
    [[DEPatchEditorDataShaderPrompt alloc] initWithUnsubmittedPrompt:state.unsubmittedPrompt
                                                      originalPrompt:state.originalPrompt
                                                     additionalEdits:state.additionalEdits
                                                          lastRating:state.lastRating
                                                  codeEditorExpanded:state.codeEditorExpanded];
  [DESKSLShaderPatchEditor storeShaderPrompt:prompt forPatchIdentifier:instance.identifier editor:_editor];
}

#pragma mark - More Menu + Analytics

- (NSArray<NSMenuItem *> *)additionalMoreMenuItemsForInstance:(DEPatchInstance *)instance
{
  return @[];
}

- (nullable DEPatchPromptEditorAnalyticsSession *)makeAnalyticsSessionForInstance:(DEPatchInstance *)instance
                                                                  editorInterface:
                                                                    (id<DEEditorControllerInterface>)editorInterface
{
  return nil;
}

@end

NS_ASSUME_NONNULL_END
