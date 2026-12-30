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

#import "DEPatchEditorData+Mutations.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECommonPatches.h>
#import <Model/DEPatchEditorData+Utils.h>
#import <Model/DEPatchEditorDataBuilder.h>
#import <Model/DEPatchEditorDataJavascriptPrompt.h>
#import <Model/DEPatchEditorDataShaderPrompt.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSSet+DAdditions.h>

@implementation DEPatchEditorData (Mutations)

+ (instancetype)editorDataWithPosition:(DEPatchPosition)position
{
  return [[self emptyRootEditorData] withPosition:position];
}

- (instancetype)withPosition:(DEPatchPosition)position
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withPosition:position] build];
}

- (instancetype)withLayerId:(DEIdentifier)layerId
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withLayerId:layerId] build];
}

- (instancetype)withHidden:(BOOL)hidden
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withHidden:hidden] build];
}

- (instancetype)withExpandedLayerGroups:(NSSet<NSNumber *> *)groups
{
  return
    [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withExpandedLayerGroups:groups] build];
}

- (instancetype)withExpandedDataSections:(NSSet<NSString *> *)expandedDataSections
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withExpandedDataSections:expandedDataSections] build];
}

- (instancetype)withSelectedDevice:(DESelectedDevice *)selectedDevice
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withSelectedDevice:selectedDevice]
    build];
}

- (instancetype)withSelectedDeviceColor:(nullable NSString *)selectedDeviceColor
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withSelectedDeviceColor:selectedDeviceColor] build];
}

- (instancetype)withCanvasEditorData:(DECanvasEditorData *)canvasEditorData
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withCanvasEditorData:canvasEditorData] build];
}

- (instancetype)withDeleteWith:(NSSet<NSNumber *> *)deleteWith
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withDeleteWith:deleteWith] build];
}

- (instancetype)modelWithLibraryInfo:(nonnull DEPatchEditorDataLibraryInfo *)libraryInfo
{
  return
    [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withLibraryInfo:libraryInfo] build];
}

- (instancetype)withUnlinkedCleared
{
  return [[[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withUnlinkedPrototype:nil]
    withUnlinkedComponentReferences:nil] build];
}

- (instancetype)withUnlinkedPrototype:(nonnull NSString *)unlinkedPrototype
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withUnlinkedPrototype:unlinkedPrototype] build];
}

- (instancetype)withUnlinkedComponentReference:(nonnull DComponentReference *)componentReference
{
  if (!componentReference.isValidComponentMainReference) {
    DEReportMustFix(@"You must provide a valid component reference for a component main to unlink.");
    return self;
  }

  // Put into an array and put existing unlinked component references on end, if any.
  NSArray<DComponentReference *> *componentReferences = @[ componentReference ];
  if (self.unlinkedComponentReferences.count) {
    componentReferences = [componentReferences arrayByAddingObjectsFromArray:self.unlinkedComponentReferences];
  }

  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withUnlinkedComponentReferences:componentReferences] build];
}

- (instancetype)modelWithJavascriptExpression:(NSString *)expression
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withJavascriptExpression:expression] build];
}

- (instancetype)withLockedLayers:(NSSet<NSNumber *> *)lockedLayers
{
  return
    [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withLockedLayers:lockedLayers] build];
}

- (instancetype)withDocumentComponentOrdering:(NSOrderedSet<NSString *> *)documentComponentOrdering
{
  if ([documentComponentOrdering isEqualToOrderedSet:self.documentComponentOrdering]) {
    return self;
  }

  // The Virtual sublayer is technically a component but we don't want it to show in the component list.
  NSMutableSet<NSString *> *const componentsToHide = [NSMutableSet new];
  for (NSString *const prototype in documentComponentOrdering) {
    if (DEPatchPrototypeIsVirtualSublayer(prototype)) {
      [componentsToHide addObject:prototype];
    }
  }
  if (componentsToHide.count) {
    NSMutableOrderedSet<NSString *> *const set = [documentComponentOrdering mutableCopy];
    [set minusSet:componentsToHide];
    documentComponentOrdering = [set copy];
  }

  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withDocumentComponentOrdering:documentComponentOrdering] build];
}

- (instancetype)withComponentId:(NSString *)componentId
{
  return
    [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withComponentId:componentId] build];
}

- (instancetype)modelWithVariableScope:(DEPatchEditorDataVariableScope)variableScopeInfo
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withVariableScope:variableScopeInfo] build];
}

- (instancetype)withRasterizedHierarchy:(DERasterizedInfo *)rasterizedInfo
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withRasterizedHierarchy:rasterizedInfo] build];
}

- (instancetype)withNeedsAutoLayout:(BOOL)needsAutoLayout
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self]
    withNeedsAutoLayout:needsAutoLayout] build];
}

- (instancetype)withInputCountMin:(NSInteger)inputCountMin
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withInputCountMin:inputCountMin]
    build];
}

- (instancetype)withInputCountMax:(NSInteger)inputCountMax
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withInputCountMax:inputCountMax]
    build];
}

- (instancetype)withOutputCountMin:(NSInteger)outputCountMin
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withOutputCountMin:outputCountMin]
    build];
}

- (instancetype)withOutputCountMax:(NSInteger)outputCountMax
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withOutputCountMax:outputCountMax]
    build];
}

- (instancetype)withScriptingMetadata:(nullable JSONObj *)metadata
{
  return
    [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withScriptingMetadata:metadata] build];
}

- (instancetype)withJavascriptPrompt:(DEPatchEditorDataJavascriptPrompt *)prompt
{
  return
    [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withJavascriptPrompt:prompt] build];
}

- (instancetype)withShaderPrompt:(DEPatchEditorDataShaderPrompt *)prompt
{
  return [[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withShaderPrompt:prompt] build];
}

- (instancetype)byExpandingLayerPatch:(DEIdentifier)ident
{
  DEReportMustFixIf(ident == DEIdentifierInvalid, @"Should not expand invalid layer identifier.");
  NSSet *expandedExpandedSet =
    self.expandedLayerGroups ? [self.expandedLayerGroups setByAddingObject:@(ident)] : [NSSet setWithObject:@(ident)];
  return [self withExpandedLayerGroups:expandedExpandedSet];
}

- (instancetype)withGenerated:(BOOL)generated
             generationSource:(NSString *)generationSource
         generationIdentifier:(NSString *)generationIdentifier
{
  return [[[[[DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self] withIsGenerated:generated]
    withGenerationSource:generationSource] withGenerationIdentifier:generationIdentifier] build];
}

#pragma mark - DECopyingByRemappingIdentifiers

- (instancetype)copyByApplyingIdentifierMap:(DEIdentifierMap)map
{
  NSNumber * (^mapBlock)(NSNumber *) = ^(NSNumber *identifier) {
    return @(map(identifier.deIdentifierValue));
  };

  auto *builder = [DEPatchEditorDataBuilder patchEditorDataFromExistingPatchEditorData:self];

  builder = [builder withDeleteWith:[self.deleteWith map:mapBlock]];
  if (self.layerId != DEIdentifierInvalid) {
    builder = [builder withLayerId:map(self.layerId)];
  }
  builder = [builder withExpandedLayerGroups:[self.expandedLayerGroups map:mapBlock]];
  builder = [builder withLockedLayers:[self.lockedLayers map:mapBlock]];
  if (auto *const ced = self.canvasEditorData) {
    builder = [builder withCanvasEditorData:[[DECanvasEditorData alloc] initWithIdentifier:map(ced.identifier)
                                                                                  position:ced.position
                                                                             resizableSize:ced.resizableSize]];
  }

  return [builder build];
}

@end
