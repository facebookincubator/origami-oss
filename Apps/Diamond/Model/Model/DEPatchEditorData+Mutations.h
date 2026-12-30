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

#import <Model/DEIdentifierMap.h>
#import <Model/DEPatchEditorData.h>

@class DComponentReference;
@class DEPatchEditorDataJavascriptPrompt;
@class DEPatchEditorDataShaderPrompt;

@interface DEPatchEditorData (Mutations) <DECopyingByRemappingIdentifiers>

+ (instancetype)editorDataWithPosition:(DEPatchPosition)position;

- (instancetype)withPosition:(DEPatchPosition)position;

- (instancetype)withLayerId:(DEIdentifier)layerId;

- (instancetype)withHidden:(BOOL)hidden;

- (instancetype)byExpandingLayerPatch:(DEIdentifier)ident;

- (instancetype)withExpandedLayerGroups:(NSSet<NSNumber *> *)groups;

- (instancetype)withLockedLayers:(NSSet<NSNumber *> *)lockedLayers;

- (instancetype)withDocumentComponentOrdering:(NSOrderedSet<NSString *> *)documentComponentOrdering;

- (instancetype)withSelectedDevice:(DESelectedDevice *)device;

- (instancetype)withSelectedDeviceColor:(nullable NSString *)deviceColor;

- (instancetype)withCanvasEditorData:(DECanvasEditorData *)canvasEditorData;

- (instancetype)withDeleteWith:(NSSet<NSNumber *> *)deleteWith;

- (instancetype)modelWithLibraryInfo:(nonnull DEPatchEditorDataLibraryInfo *)libraryInfo;

/// Clears the unlinked prototype.
- (instancetype)withUnlinkedCleared;

- (instancetype)withUnlinkedPrototype:(nonnull NSString *)unlinkedPrototype;

/// Component references act like a stack, so we push on new ones as we get them.
/// Note: Eventually this should be done with withUnlinkedPrototype or replace it.
- (instancetype)withUnlinkedComponentReference:(nonnull DComponentReference *)componentReference;

- (instancetype)modelWithJavascriptExpression:(NSString *)expression;

- (instancetype)withComponentId:(NSString *)componentId;

- (instancetype)modelWithVariableScope:(DEPatchEditorDataVariableScope)variableScopeInfo;

- (instancetype)withExpandedDataSections:(NSSet<NSString *> *)expandedDataSections;

- (instancetype)withRasterizedHierarchy:(DERasterizedInfo *)rasterizedInfo;

- (instancetype)withNeedsAutoLayout:(BOOL)needsAutoLayout;

- (instancetype)withInputCountMin:(NSInteger)inputCountMin;

- (instancetype)withInputCountMax:(NSInteger)inputCountMax;

- (instancetype)withOutputCountMin:(NSInteger)outputCountMin;

- (instancetype)withOutputCountMax:(NSInteger)outputCountMax;

- (instancetype)withScriptingMetadata:(nullable JSONObj *)metadata;

- (instancetype)withJavascriptPrompt:(DEPatchEditorDataJavascriptPrompt *)prompt;

- (instancetype)withShaderPrompt:(DEPatchEditorDataShaderPrompt *)prompt;

// If the patch was generated not by a user action (e.g. AI generated) we can track that with these fields
- (instancetype)withGenerated:(BOOL)generated
             generationSource:(NSString *)generationSource
         generationIdentifier:(NSString *)generationIdentifier;

@end
