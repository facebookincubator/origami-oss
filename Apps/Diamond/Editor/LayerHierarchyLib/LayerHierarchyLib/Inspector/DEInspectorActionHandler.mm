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

#import "DEInspectorActionHandler.h"

#import <Common/DPlatformFileTypes.h>
#import <Common/DRCursor.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DECanvasInterface.h>
#import <EditorLib/DEColorUsageStyleAndModel.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInspectorPortModelMatching.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPasteInfo.h>
#import <EditorLib/DEPortModel+Layout.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DEStyleLibrary.h>
#import <EditorLib/DETypeKitAnalyticsUserInfoBuilder.h>
#import <EditorModel/DEModel.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEUndoManager.h>
#import <Inspector/DEInspectorRecentFontCache.h>
#import <Inspector/DEInspectorRow.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DEColorStyleModel.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComposition.h>
#import <Model/DEInspectorLayerPortLayoutInfo.h>
#import <Model/DEInspectorSelection.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortModel.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DETextAttributesModel.h>
#import <Model/DETextStyleConfigModel.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSEvent+DAdditions.h>
#import <folly/MapUtil.h>

#import "DEInspectorRowControllers.h"
#import "DEInspectorRowModel.h"
#import "DEInspectorViewController.h"

using namespace diamond::inspector;

@implementation DEInspectorActionHandler {
  __weak id<DEEditorControllerInterface> _editorInterface;
  __weak DEInspectorViewController *_inspector;
  DEPatchContainer *_currentContainer;
  DEInspectorSelection *_selection;
  DECanvasStateModel *_canvasState;
  NSRange _selectedTextRange;
  folly::F14FastMap<DEIdentifier, DEPortBindingModel *> _bindingsByPortID;
  folly::F14FastMap<DEIdentifier, DEPatchInstance *> _patchesByPortID;
  DEStyleLibrary *_styleLibrary;
}

- (instancetype)initWithEditor:(id<DEEditorControllerInterface>)editor
                     inspector:(__weak DEInspectorViewController *)inspector
                  styleLibrary:(DEStyleLibrary *)styleLibrary
              currentContainer:(DEPatchContainer *)currentContainer
            inspectorSelection:(DEInspectorSelection *)selection
       patchesByPortIdentifier:(const folly::F14FastMap<DEIdentifier, DEPatchInstance *> &)patchesByPortIdentifier
                   canvasState:(nullable DECanvasStateModel *)canvasState
             selectedTextRange:(NSRange)selectedTextRange
              bindingsByPortID:(const folly::F14FastMap<DEIdentifier, DEPortBindingModel *> &)bindingsByPortID
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _editorInterface = editor;
  _inspector = inspector;
  _currentContainer = [currentContainer copy];
  _selection = selection;
  _patchesByPortID = patchesByPortIdentifier;
  _canvasState = canvasState;
  _selectedTextRange = selectedTextRange;
  _bindingsByPortID = bindingsByPortID;
  _styleLibrary = styleLibrary;
  return self;
}

#pragma mark - Helpers

- (nullable DEPatchInstance *)firstSelectedLayerPatch
{
  __block DEPatchInstance *layer = nil;
  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      layer = layers.firstObject;
    }
         container:nil];
  return layer;
}

- (void)_addBindingsForRowController:(id<DEInspectorPortRowController>)rowController subport:(NSUInteger)subportIndex
{
  if (rowController.ports.count > 1) {
    // Build up a map of port to patch
    NSMutableArray<DPair<DEPortModel *, DEPatchInstance *> *> *const portPatchPairs = [NSMutableArray new];
    for (DEPortModel *port in rowController.ports) {
      if (DEPatchInstance *patch = folly::get_default(_patchesByPortID, port.identifier)) {
        [portPatchPairs addObject:[DPair newWithFirst:port second:patch]];
      }
    }
    [_editorInterface addLayerBindingForPorts:portPatchPairs component:subportIndex];
  } else {
    // Single binding case
    [_editorInterface addLayerBindingForPort:rowController.ports.firstObject
                                   component:subportIndex
                                onLayerPatch:self.firstSelectedLayerPatch];
  }
}

- (void)_removeBindingsForRowController:(id<DEInspectorPortRowController>)rowController subport:(NSUInteger)subportIndex
{
  if (rowController.ports.count > 1) {
    // Build up a map of port to patch
    NSMutableArray<DPair<DEPortModel *, DEPatchInstance *> *> *const portPatchPairs = [NSMutableArray new];
    for (DEPortModel *port in rowController.ports) {
      if (DEPatchInstance *patch = folly::get_default(_patchesByPortID, port.identifier)) {
        [portPatchPairs addObject:[DPair newWithFirst:port second:patch]];
      }
    }
    [_editorInterface removeLayerBindingForPorts:portPatchPairs component:subportIndex];
  } else {
    // Single binding case
    [_editorInterface removeLayerBindingForPort:rowController.ports.firstObject
                                      component:subportIndex
                                   onLayerPatch:self.firstSelectedLayerPatch];
  }
}

#pragma mark - Actions

- (void)onPublishPortForRowController:(id<DEInspectorPortRowController>)rowController
{
  [self _addBindingsForRowController:rowController subport:NSNotFound];
}

- (void)onUnpublishPortForRowController:(id<DEInspectorPortRowController>)rowController
{
  [self _removeBindingsForRowController:rowController subport:NSNotFound];
}

- (void)onPublishSubport:(NSUInteger)subportIndex rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _addBindingsForRowController:rowController subport:subportIndex];
}

- (void)onUnpublishSubport:(NSUInteger)subportIndex rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _removeBindingsForRowController:rowController subport:subportIndex];
}

- (void)onLabelClickForRowController:(id<DEInspectorPortRowController>)rowController
{
  [self _addBindingsForRowController:rowController subport:NSNotFound];
}

- (void)onValueClickForRowController:(id<DEInspectorPortRowController>)rowController
{
  [self _addBindingsForRowController:rowController subport:NSNotFound];
}

- (void)onSubportClick:(NSUInteger)subportIndex rowController:(id<DEInspectorPortRowController>)rowController
{
  [self _addBindingsForRowController:rowController subport:subportIndex];
}

- (void)onMediaDoubleClickOfType:(DEResourceType)resourceType
                   rowController:(id<DEInspectorPortRowController>)rowController
{
  NSArray<NSNumber *> *portIds = [rowController.ports map:^id(DEPortModel *obj) {
    return @(obj.identifier);
  }];
  [_editorInterface updateResourceBySelectingMediaOfType:resourceType ports:portIds];
}

- (void)onDeleteMediaForRowController:(id<DEInspectorPortRowController>)rowController
{
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:port.defaultValue forPort:port.identifier];
  }
}

- (void)onMediaUpdatedWithURL:(NSURL *)URL
           sourceResourceInfo:(nullable DEResourceInfo *)sourceResourceInfo
                rowController:(id<DEInspectorPortRowController>)rowController
{
  NSArray<NSNumber *> *ports = [rowController.ports map:^id(DEPortModel *port) {
    return @(port.identifier);
  }];

  // Reuse existing resource if possible
  if (sourceResourceInfo) {
    DEResourceInfo *existingResource =
      [_editorInterface.modelController.resourceManager resourceInfoForOpaque:sourceResourceInfo.opaque];
    if (DEValue *resourceValue = existingResource.value) {
      for (NSNumber *portIDNumber : ports) {
        [_editorInterface setValue:resourceValue forPort:portIDNumber.deIdentifierValue];
      }
      return;
    }
  }

  // Import from URL if resource was not found
  DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:URL liveResource:NO];
  [_editorInterface updateResource:resource ports:ports];
}

- (void)onMediaUpdatedWithData:(NSData *)data
                        ofType:(NSString *)type
            sourceResourceInfo:(nullable DEResourceInfo *)sourceResourceInfo
                 rowController:(id<DEInspectorPortRowController>)rowController
{
  NSString *extension = [DEResourceManager extensionForContentType:type];
  NSString *fileName = [@"Paste" stringByAppendingPathExtension:extension];
  NSArray<NSNumber *> *ports = [rowController.ports map:^id(DEPortModel *port) {
    return @(port.identifier);
  }];
  [_editorInterface updateResourceWithData:data
                                      type:type
                                  fileName:fileName
                                     ports:ports
                        sourceResourceInfo:sourceResourceInfo];
}

- (NSArray<NSString *> *)validFileExtensionsForMediaPreviewOfType:(DEResourceType)type
{
  return [DEPasteInfo validFileExtensionsForMediaPreviewOfType:type];
}

- (NSArray<NSString *> *)validPastedDataContentTypesForMediaPreview
{
  return [_editorInterface validPastedDataContentTypes];
}

- (void)onAnchorPointChange:(const CGPoint &)point rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  DEFloatVec2 vec2 = {.x = point.x, .y = point.y};
  DEValue *value = [DEValue valueWithFloatVec2:vec2];
  for (DEPortModel *port in rowController.ports) {
    DEPatchInstance *layer = [rowController.patchInfoDelegate patchInstanceForPort:port];
    [_editorInterface setAnchorPoint:value
                           forPortID:port.identifier
                           onLayerID:layer.identifier
                      updatePosition:NSApp.currentEvent.optionIsDown];
  }

  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onColorChange:(NSColor *)color rowController:(id<DEInspectorPortRowController>)rowController
{
  DEValue *value = [DEValue valueWithColor:color];
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:value forPort:port.identifier onRange:_selectedTextRange];
  }
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)onGradientColorChange:(DEValue *)value rowController:(id<DEInspectorPortRowController>)rowController
{
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:value forPort:port.identifier onRange:_selectedTextRange];
  }
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)onCheckboxChange:(BOOL)selected rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  DEValue *value = [DEValue valueWithBool:selected];
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:value forPort:port.identifier];
  }
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onLayoutEnabledChange:(BOOL)selected rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  if (!NSApp.currentEvent.optionIsDown) {
    for (DEPortModel *port in rowController.ports) {
      DEPatchInstance *containerLayer = [rowController.patchInfoDelegate patchInstanceForPort:port];
      if (containerLayer) {
        [_editorInterface setSmartLayout:selected onGroupLayer:containerLayer];
      }
    }
  } else {
    DEValue *value = [DEValue valueWithBool:selected];
    for (DEPortModel *port in rowController.ports) {
      [_editorInterface setValue:value forPort:port.identifier];
    }
  }
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onPulse:(BOOL)selected rowController:(id<DEInspectorPortRowController>)rowController
{
  const auto value = [DEValue valueWithPulse:selected];
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:value forPort:port.identifier];
  }
}

- (void)onLayerIDChange:(id)unstructured rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  DEValue *value = [DEValue valueWithUnstructured:unstructured];
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:value forPort:port.identifier];
  }

  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onEnumChange:(NSInteger)value rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:[DEValue valueWithInteger:value] forPort:port.identifier onRange:_selectedTextRange];
  }

  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onFontNameChange:(NSString *)fontName rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  DEValue *value = [DEValue valueWithString:fontName];
  for (DEPortModel *port in rowController.ports) {
    [_editorInterface setValue:value forPort:port.identifier onRange:_selectedTextRange];
  }

  // Record this as a recent font
  [DEInspectorRecentFontCache registerRecentFont:fontName];
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

// Called by text-like rows (single value floats, etc).
- (void)onValueChange:(DEValue *)value
        rowController:(id<DEInspectorPortRowController>)rowController
                range:(NSRange)range
{
  for (DEPortModel *port in rowController.ports) {
    NSRange textRange = (port.tag == DELayerPortTag::Text) ? range : _selectedTextRange;
    [_editorInterface setValue:value forPort:port.identifier onRange:textRange];
  }
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)onValueChange:(DEValue *)value rowController:(id<DEInspectorPortRowController>)rowController
{
  // This event can be called when attempting to update a value of a port but also when tring to update a canvas metadata property

  if (rowController.canvasEditorDataProperty != DECanvasEditorPropertyNone) {
    DEInsertionModel *model = _editorInterface.currentContainerInsertionModel;
    __block DECanvasStateModel *canvasState;
    [_selection
      matchInstances:^(NSArray<DEPatchInstance *> *layers) {
        canvasState = [_editorInterface.modelController.composition
          findCanvasState:layers.firstObject.editorData.canvasEditorData.identifier];
      }
      container:^(DEPatchContainer *component) {
        canvasState = [_editorInterface.modelController.composition
          findCanvasState:component.editorData.canvasEditorData.identifier];
      }];

    if (rowController.canvasEditorDataProperty == DECanvasEditorPropertyPosition) {
      const CGPoint newPosition = {value.floatVec2Value.x, value.floatVec2Value.y};

      model = [model modelByMovingArtboard:canvasState.stateID
                                  position:newPosition
                             inComposition:_editorInterface.modelController.composition];
      model = [model insertionModelWithFocus:[DEEditorFocus canvasState:canvasState.stateID
                                                                patchID:canvasState.patchID]];
      [_editorInterface.canvasInterface setPosition:newPosition ofState:canvasState.stateID];
    } else if (rowController.canvasEditorDataProperty == DECanvasEditorPropertySize) {
      diamond::engine::FloatVec2 fixedSize = value.dimensionVec2Value.asFloatVec2();
      const CGSize newSize = {fixedSize.x, fixedSize.y};

      model = [model modelByResizingArtboard:canvasState.stateID
                                        size:newSize
                               inComposition:_editorInterface.modelController.composition];
      model = [model insertionModelWithFocus:[DEEditorFocus canvasState:canvasState.stateID
                                                                patchID:canvasState.patchID]];
    }

    [_editorInterface.editor insertInsertionModel:model];
  } else {
    for (DEPortModel *port in rowController.ports) {
      [_editorInterface setValue:value forPort:port.identifier onRange:_selectedTextRange];
    }
    [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
  }
}

// Called by custom multiple selection controllers
- (void)onValuesChanged:(NSDictionary<NSNumber *, DEValue *> *)values
          rowController:(id<DEInspectorPortRowController>)rowController
{
  for (NSNumber *portId in values) {
    if (DEValue *value = values[portId]) {
      [_editorInterface setValue:value forPort:portId.deIdentifierValue];
    }
  }
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

// Called by custom selection vector rows
- (void)onValuesChanged:(NSDictionary<NSNumber *, DEValue *> *)values
           subportIndex:(NSUInteger)subportIndex
          rowController:(id<DEInspectorPortRowController>)rowController
{
  for (NSNumber *boxedId in values) {
    if (DEValue *value = values[boxedId]) {
      [_editorInterface setValue:value component:subportIndex forPort:boxedId.deIdentifierValue];
    }
  }
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

// Called by vector rows
- (void)onValueChange:(DEValue *)value
         subportIndex:(NSUInteger)subportIndex
        rowController:(id<DEInspectorPortRowController>)rowController
{
  for (DEPortModel *port in rowController.ports) {
    const DEIdentifier portID = port.identifier;
    [_editorInterface setValue:value component:subportIndex forPort:portID];
  }
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)onDesignSystemChange:(NSString *)designSystemIdentifier
                 forPlatform:(NSString *)platform
               rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  DETypeKitAnalyticsUserInfoBuilder *analyticsUserInfoBuilder =
    [[DETypeKitAnalyticsUserInfoBuilder alloc] initWithEventTriggerType:DETypeKitEventTriggerByDesignSystemChange];
  [analyticsUserInfoBuilder setDesignSystem:designSystemIdentifier];

  DETextStyleConfigModel *defaultTextModel = nil;

  if (designSystemIdentifier.length > 0) {
    defaultTextModel = [_styleLibrary defaultTextStyleForDesignSystem:designSystemIdentifier forPlatform:platform];
    [analyticsUserInfoBuilder setTextStyle:defaultTextModel.identifier];
  }

  // Change all the design systems for all the selected ports
  for (DEPortModel *port in rowController.ports) {
    DEPatchInstance *layerPatchModel = folly::get_default(_patchesByPortID, port.identifier);
    if (designSystemIdentifier.length > 0) {
      [_styleLibrary ensureDesignSystemIsCached:designSystemIdentifier];
    }

    DEPortModel *platformPort = [layerPatchModel findInputPortWithTag:DELayerPortTag::DesignSystemPlatform];
    [_editorInterface setValue:[DEValue valueWithString:designSystemIdentifier] forPort:port.identifier];
    if (designSystemIdentifier.length) {
      [_editorInterface setValue:[DEValue valueWithString:platform] forPort:platformPort.identifier];
      if (defaultTextModel) {
        [self configureTextLayer:layerPatchModel
                   withTextStyle:defaultTextModel
                  inDesignSystem:designSystemIdentifier
                         onRange:DEMaxRange];
      }
    } else {
      [_editorInterface setValue:[DEValue valueWithString:@""] forPort:platformPort.identifier];

      NSSet<NSNumber *> *tags =
        [NSSet setWithArray:@[ @(DELayerPortTag::DesignSystemTextStyle), @(DELayerPortTag::ColorStyle) ]];
      NSDictionary<NSNumber *, DEPortModel *> *foundPorts =
        [layerPatchModel findPortsWithTags:tags portSource:DEPatchModelConnectionTypeInbound];
      NSArray<DEPortModel *> *portModels = [foundPorts allValues];
      for (DEPortModel *p in portModels) {
        [_editorInterface setValue:[DEValue valueWithString:@""] forPort:p.identifier];
      }
    }
  }
  NSDictionary *userInfo = [analyticsUserInfoBuilder build];
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.TypeKitUsed userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logTypeKitUsed:analyticsUserInfoBuilder.textStyle
                                          colorStyle:analyticsUserInfoBuilder.colorStyle
                                        designSystem:analyticsUserInfoBuilder.designSystem
                                      typekitTrigger:analyticsUserInfoBuilder.triggerName];
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onTextStyleChange:(DETextStyleConfigModel *)textStyleModel
           inDesignSystem:(NSString *)designSystem
            rowController:(id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  for (DEPortModel *port in rowController.ports) {
    DEPatchInstance *layerPatchModel = folly::get_default(_patchesByPortID, port.identifier);
    DEPortModel *platformPort = [layerPatchModel findInputPortWithTag:DELayerPortTag::DesignSystemPlatform];
    [_editorInterface setValue:[DEValue valueWithString:textStyleModel.platform] forPort:platformPort.identifier];
    [self configureTextLayer:layerPatchModel
               withTextStyle:textStyleModel
              inDesignSystem:designSystem
                     onRange:_selectedTextRange];
  }

  DETypeKitAnalyticsUserInfoBuilder *analyticsUserInfoBuilder =
    [[DETypeKitAnalyticsUserInfoBuilder alloc] initWithEventTriggerType:DETypeKitEventTriggerByTextStyleChange];
  [analyticsUserInfoBuilder setDesignSystem:designSystem];
  [analyticsUserInfoBuilder setTextStyle:textStyleModel.identifier];
  NSDictionary *userInfo = [analyticsUserInfoBuilder build];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.TypeKitUsed userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logTypeKitUsed:analyticsUserInfoBuilder.textStyle
                                          colorStyle:analyticsUserInfoBuilder.colorStyle
                                        designSystem:analyticsUserInfoBuilder.designSystem
                                      typekitTrigger:analyticsUserInfoBuilder.triggerName];
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)onColorStyleChange:(DEColorUsageStyleAndModel *)colorStyleModel
               forPlatform:(NSString *)platform
             rowController:(nonnull id<DEInspectorPortRowController>)rowController
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];

  DEPatchInstance *mainPatch = nil;
  for (DEPortModel *port in rowController.ports) {
    DEPatchInstance *layerPatchModel = folly::get_default(_patchesByPortID, port.identifier);
    if (!mainPatch) {
      mainPatch = layerPatchModel;
    }
    [self configureTextLayer:layerPatchModel withTextColor:colorStyleModel onRange:_selectedTextRange];
  }

  {
    NSString *designIdentifier = nil;

    DEPortModel *designPort = [mainPatch findInputPortWithTag:DELayerPortTag::DesignSystem];
    if (designPort) {
      DEValue *designValue = [_editorInterface valueForPort:designPort ofPatch:mainPatch];
      designIdentifier = [designValue stringValue];
    }

    NSString *textStyleIdentifier = nil;
    DEPortModel *textStylePort = [mainPatch findInputPortWithTag:DELayerPortTag::DesignSystemTextStyle];
    if (textStylePort) {
      DEValue *textStyleValue = [_editorInterface valueForPort:textStylePort ofPatch:mainPatch];
      textStyleIdentifier = [textStyleValue stringValue];
    }

    DETypeKitAnalyticsUserInfoBuilder *analyticsUserInfoBuilder =
      [[DETypeKitAnalyticsUserInfoBuilder alloc] initWithEventTriggerType:DETypeKitEventTriggerByColorStyleChange];
    [analyticsUserInfoBuilder setDesignSystem:designIdentifier];
    [analyticsUserInfoBuilder setTextStyle:textStyleIdentifier];
    [analyticsUserInfoBuilder setColorStyle:colorStyleModel.usageStyle.identifier];
    NSDictionary *userInfo = [analyticsUserInfoBuilder build];

    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.TypeKitUsed userInfo:userInfo];
    [[DEFalcoAnalytics sharedAnalytics] logTypeKitUsed:analyticsUserInfoBuilder.textStyle
                                            colorStyle:analyticsUserInfoBuilder.colorStyle
                                          designSystem:analyticsUserInfoBuilder.designSystem
                                        typekitTrigger:analyticsUserInfoBuilder.triggerName];
  }
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)configureTextLayer:(DEPatchInstance *)layerPatchModel
             withTextStyle:(DETextStyleConfigModel *)textStyleModel
            inDesignSystem:(NSString *)designSystemIdentifier
                   onRange:(NSRange)range
{
  // Get set text style port for layer patch
  DEPortModel *textStylePort = [layerPatchModel findInputPortWithTag:DELayerPortTag::DesignSystemTextStyle];
  if (!textStylePort) {
    return;
  }
  [_editorInterface setValue:[DEValue valueWithString:textStyleModel.identifier]
                     forPort:textStylePort.identifier
                     onRange:range];

  NSArray<NSNumber *> *tags = @[
    @(DELayerPortTag::FontName),
    @(DELayerPortTag::FontSize),
    @(DELayerPortTag::CharacterSpacing),
    @(DELayerPortTag::LineHeight),
    @(DELayerPortTag::ColorStyle),
  ];

  // Set font based on text style
  NSDictionary<NSNumber *, DEPortModel *> *portMap =
    [layerPatchModel findPortsWithTags:[NSSet setWithArray:tags] portSource:DEPatchModelConnectionTypeInbound];
  DEPortModel *fontPort = portMap[@(DELayerPortTag::FontName)];
  if (fontPort) {
    NSString *fontName = [NSString stringWithFormat:@"%@-%@", textStyleModel.fontName, textStyleModel.weight];
    [_editorInterface setValue:[DEValue valueWithString:fontName] forPort:fontPort.identifier onRange:range];
  }

  // Set font size on text style
  DEPortModel *fontSizePort = portMap[@(DELayerPortTag::FontSize)];
  if (fontSizePort) {
    [_editorInterface setValue:[DEValue valueWithFloat:textStyleModel.fontSize]
                       forPort:fontSizePort.identifier
                       onRange:range];
  }

  // Set character based on text style
  DEPortModel *characterSpacingPort = portMap[@(DELayerPortTag::CharacterSpacing)];
  if (characterSpacingPort) {
    [_editorInterface setValue:[DEValue valueWithFloat:textStyleModel.characterSpacing]
                       forPort:characterSpacingPort.identifier
                       onRange:range];
  }

  // Set line height based on text style
  DEPortModel *lineHeightPort = portMap[@(DELayerPortTag::LineHeight)];
  if (lineHeightPort) {
    [_editorInterface setValue:[DEValue valueWithFloat:textStyleModel.lineSpacing]
                       forPort:lineHeightPort.identifier
                       onRange:range];
  }

  // Get the default color for text style when the color style doesn't exist
  DEColorUsageStyleAndModel *colorModel = [_styleLibrary defaultColorForTextStyle:textStyleModel.identifier
                                                                  forDesignSystem:designSystemIdentifier
                                                                      forPlatform:textStyleModel.platform];
  if (colorModel) {
    // Set text color style
    [self configureTextLayer:layerPatchModel withTextColor:colorModel onRange:range];
  }
}

- (void)configureTextLayer:(DEPatchInstance *)layerPatchModel
             withTextColor:(DEColorUsageStyleAndModel *)colorModel
                   onRange:(NSRange)range
{
  // Set color style port for text layer
  DEPortModel *colorStylePort = [layerPatchModel findInputPortWithTag:DELayerPortTag::ColorStyle];
  if (!colorStylePort) {
    return;
  }
  [_editorInterface setValue:[DEValue valueWithString:colorModel.usageStyle.identifier]
                     forPort:colorStylePort.identifier
                     onRange:range];

  // Set font color of text layer
  DEPortModel *colorPort = [layerPatchModel findInputPortWithTag:DELayerPortTag::ForegroundColor];

  [_editorInterface setValue:[DEValue valueWithColorSRGBComponents:DEFloatVec4 {colorModel.styleModel.redColor,
                                                                                colorModel.styleModel.greenColor,
                                                                                colorModel.styleModel.blueColor,
                                                                                colorModel.styleModel.alpha}]
                     forPort:colorPort.identifier
                     onRange:range];

  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)valueDidBeginScrubbing
{
  [_editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierScrubbing];
  [[DRCursor resizeLeftRightCursor] push];
}

- (void)valueDidEndScrubbing
{
  [_editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierScrubbing];
  [DRCursor pop];
}

- (void)valueDidEndEditingFromPopover
{
  [DRCursor pop];
}

- (void)onBeginEditingForRowController:(id<DEInspectorRowController>)rowController
{
  // Canvas editor data properties need to be wrapped in undo groups
  if ([rowController conformsToProtocol:@protocol(DEInspectorPortRowController)]) {
    auto portRowController = (id<DEInspectorPortRowController>)rowController;
    if (portRowController.canvasEditorDataProperty != DECanvasEditorPropertyNone) {
      [_editorInterface beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasEditorData];
    }
  }
}

- (void)onEndEditingForRowController:(id<DEInspectorRowController>)rowController
{
  // Canvas editor data properties need to be wrapped in undo groups
  if ([rowController conformsToProtocol:@protocol(DEInspectorPortRowController)]) {
    auto portRowController = (id<DEInspectorPortRowController>)rowController;
    if (portRowController.canvasEditorDataProperty != DECanvasEditorPropertyNone) {
      [_editorInterface endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierCanvasEditorData];
    }
  }
}

- (void)onConstrainAspectRatioChange:(BOOL)constrainAspectRatio
                    forRowController:(id<DEInspectorRowController>)rowController
{
  DEInsertionModel *current = _editorInterface.currentContainerInsertionModel;
  __block DEPatchContainer *patch = current.patch;

  [_selection
    matchInstances:^(NSArray<DEPatchInstance *> *layers) {
      for (DEPatchInstance *oldPatch in layers) {
        DEPortModel *oldSizePort = [oldPatch findInputPortWithTag:DELayerPortTag::Size];
        DEPortModel *updatedSizePort = [oldSizePort
          modelByApplyingEditorData:[oldSizePort.editorData withAspectRatioConstrained:constrainAspectRatio]];
        DEPatchInstance *updatedPatch = [oldPatch modelByUpdatingPort:updatedSizePort];
        patch = [patch modelByReplacingPatch:oldPatch withPatch:updatedPatch];
      }
    }
         container:nil];

  [_editorInterface.editor insertInsertionModel:[current insertionModelWithPatch:patch]];
}

- (void)onSizeChanged:(NSDictionary<NSNumber *, DEValue *> *)values
         subportIndex:(NSUInteger)subportIndex
        rowController:(id<DEInspectorPortRowController>)rowController
{
  [_editorInterface setSizeValues:values component:subportIndex];
  [_editorInterface.modelController.undoManager registerCoalescedUndoWhenSomethingNewChanges];
}

- (void)alignLayersWithAlignmentOperation:(DECanvasAlignmentOperation)operation
{
  DEUndoManager *undoManager = _editorInterface.modelController.undoManager;
  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
  [_editorInterface alignLayersWithAlignmentOperation:operation];
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierDiscretePortChange];
}

- (void)didClickDisabledInspector
{
  [_editorInterface.modelController triedToEditCurrentContainerThatCannotBeEdited];
}

@end
