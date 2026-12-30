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

#import "NSViewController+DEAnalytics.h"

#import <ComponentLibraryModel/DESystemInfoModel.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryInfo.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DESystemLookup.h>
#import <Model/DEConnectionModel.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchModel.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchPasteboard.h>
#import <Model/DEPatchType.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <PatchLibraryCore/DEPatchLibrarySource.h>
#import <PixelcloudPreferences/DEPixelcloudPreferences.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <diamond/foundation/resource_file.h>

#import "DEPastePatchInfo.h"

static NSString *const _Nonnull kDEAnalyticsExtraDataFieldsKey = @"extra_data_fields";

NS_INLINE NSString *_Nullable DENavigationEventNameFromDestination(DENavigationDestination destination)
{
  switch (destination) {
    case DENavigationDestinationCanvas:
      return DEAnalyticsEvent.SwitchedToCanvas;
    case DENavigationDestinationPatchEditor:
      return DEAnalyticsEvent.SwitchedToPatchEditor;
    default:
      return nil;
  }
}

NS_INLINE NSString *_Nonnull DEUpgradePromptInteractionNameFromResult(
  DEUpgradePromptInteractionResult interactionResult)
{
  switch (interactionResult) {
    case DEUpgradePromptInteractionResultPressedReview:
      return @"pressed_review";
    case DEUpgradePromptInteractionResultPressedDismiss:
      return @"pressed_dismiss";
    case DEUpgradePromptInteractionResultOtherwiseDismissed:
      return @"otherwise_dismissed";
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEUpgradePromptInteractionResult, interactionResult);
  }
}

NS_INLINE NSString *_Nonnull DEUpgradeEntrypointNameFromEntrypoint(DEUpgradeEntrypoint entrypoint)
{
  switch (entrypoint) {
    case DEUpgradeEntrypointPrompt:
      return @"prompt";
    case DEUpgradeEntrypointLayerList:
      return @"layer_list";
    case DEUpgradeEntrypointPatchPicker:
      return @"patch_picker";
    case DEUpgradeEntrypointComponentMenu:
      return @"component_menu";
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEUpgradeEntrypoint, entrypoint);
  }
}

NS_INLINE NSString *_Nonnull DEUpgradeSheetInteractionNameFromResult(DEUpgradeSheetInteractionResult interactionResult)
{
  switch (interactionResult) {
    case DEUpgradeSheetInteractionResultPressedUpdate:
      return @"pressed_update";
    case DEUpgradeSheetInteractionResultPressedCancel:
      return @"pressed_cancel";
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEUpgradeSheetInteractionResult, interactionResult);
  }
}

NS_INLINE NSString *_Nonnull DEComponentSystemPublishingInteractionNameFromResult(
  DEComponentSystemPublishingInteractionResult interactionResult)
{
  switch (interactionResult) {
    case DEComponentSystemPublishingInteractionResultPressedContinue:
      return @"pressed_continue";
    case DEComponentSystemPublishingInteractionResultPressedCancel:
      return @"pressed_cancel";
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT_AND_ABORT(DEComponentSystemPublishingInteractionResult, interactionResult);
  }
}

@implementation NSViewController (DEAnalytics)

// Should be an internal property of whatever NSViewController this is being used from (if it's editor or a surface controller we are good)
@dynamic device;

- (void)trackInsertionEventForPatch:(DEPatchInstance *)patch
                       patchLibrary:(DEPatchLibraryMain *)main
                             source:(DEPatchInsertionSource)source
                    extraDataFields:(NSDictionary<NSString *, id> *)extraDataFields
{
  NSMutableDictionary<NSString *, id> *info = [[patch analyticsInfoWithInsertionSource:source] mutableCopy];
  [info addEntriesFromDictionary:[self infoWithDocumentInfo:info]];
  DEPatchLibrary *patchLibrary = [DEPatchLibrary sharedLibrary];

  DESystemInfoModel *systemModelInfo = [patchLibrary.systemLookup systemInfoForComponentPrototype:patch.prototype];
  BOOL localComponent = NO;
  NSString *systemName;
  NSString *systemIdentifier;
  NSString *designSystem;
  if (systemModelInfo) {
    localComponent = NO;
    if (main.libraryInfo.source.type == DEPatchLibrarySourceTypeShared) {
      systemName = @"published_user_library"; // comes from a publishing a local library through wizard
    } else {
      systemName = systemModelInfo.name;
    }
    systemIdentifier = systemModelInfo.systemID;
    designSystem = systemModelInfo.packageName;
  } else if (main && ![main.main isKindOfClass:[DEBuiltin class]]) {
    // order matters: DEExternalComponent is also DEComponentAndValues
    if ([main.main isKindOfClass:[DEExternalComponent class]]) {
      localComponent = YES;
      systemName = @"user_library"; // comes from user library
    } else if ([main.main isKindOfClass:[DEComponentAndValues class]]) {
      localComponent = YES;
      systemName = @"document"; // a document component
    }
  }

  if (extraDataFields.count > 0) {
    info[kDEAnalyticsExtraDataFieldsKey] = extraDataFields;
  }

  if (patch.type == DEPatchTypeLayer) {
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.LayerInserted userInfo:info];
    [[DEFalcoAnalytics sharedAnalytics] logLayerInserted:patch.analyticsPatchInstancePrototype
                                              identifier:patch.analyticsIdentifier
                                                    name:patch.analyticsPatchInstanceName
                                                    type:patch.analyticsPatchInstanceType
                                       unlinkedPrototype:patch.analyticsPatchInstanceUnlinkedPrototype
                                                  source:[patch analyticsPatchInstanceInsertionSource:source]
                                              documentId:[self _documentId]
                                      previousDocumentId:[self _previousDocumentId]
                                          pixelcloudCode:[self _pixelcloudeCode]
                                          localComponent:localComponent
                                              systemName:systemName
                                        systemIdentifier:systemIdentifier
                                            designSystem:designSystem
                                               generated:patch.editorData.isGenerated
                                        generationSource:patch.editorData.generationSource
                                            generationId:patch.editorData.generationIdentifier];
  } else {
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchInserted userInfo:info];
    [[DEFalcoAnalytics sharedAnalytics] logPatchInserted:patch.analyticsPatchInstancePrototype
                                              identifier:patch.analyticsIdentifier
                                                    name:patch.analyticsPatchInstanceName
                                                    type:patch.analyticsPatchInstanceType
                                       unlinkedPrototype:patch.analyticsPatchInstanceUnlinkedPrototype
                                                  source:[patch analyticsPatchInstanceInsertionSource:source]
                                              documentId:[self _documentId]
                                      previousDocumentId:[self _previousDocumentId]
                                          pixelcloudCode:[self _pixelcloudeCode]
                                          localComponent:localComponent
                                              systemName:systemName
                                        systemIdentifier:systemIdentifier
                                            designSystem:designSystem
                                               generated:patch.editorData.isGenerated
                                        generationSource:patch.editorData.generationSource
                                            generationId:patch.editorData.generationIdentifier];
  }
}

- (NSDictionary<NSString *, id> *)infoWithDocumentInfo:(NSDictionary<NSString *, id> *)dict
{
  NSMutableDictionary<NSString *, id> *result = [dict mutableCopy];

  NSString *documentId = [self _documentId];
  if (documentId) {
    result[@"document_id"] = documentId;
  }

  NSString *previousId = [self _previousDocumentId];
  if (previousId) {
    result[@"previous_document_id"] = previousId;
  }

  return [result copy];
}

- (nonnull NSString *)_documentId
{
  DEDocument *document = self.view.window.windowController.document;
  NSString *identifier = [document isKindOfClass:[DEDocument class]] ? document.identifier : nil;
  DEReportMustFixIfNot(identifier, @"Document Identifier is missing");
  // Preserve an informative value in analytics when the document has no valid identifier.
  return identifier ?: @"Invalid document ID";
}

- (nullable NSString *)_previousDocumentId
{
  if (DEDocument *document = DESafeCastToClass(self.view.window.windowController.document, DEDocument)) {
    return document.previousIdentifier;
  }

  return nil;
}

- (nullable NSString *)_pixelcloudeCode
{
  return [DEPixelcloudPreferences shortCodeForFileIdentifier:[self _documentId]];
}

- (void)trackMergePasteEvent:(DEPastePatchInfo *)info optionDragging:(BOOL)optionDragging
{
  for (DEPatchInstance *subpatch in info.patchPasteboard.graph.patches) {
    [self trackInsertionEventForPatch:subpatch
                         patchLibrary:nil
                               source:optionDragging ? DEPatchInsertionSourceDuplicate : DEPatchInsertionSourcePaste
                      extraDataFields:nil];
  }
}

- (BOOL)patch:(DEPatchInstance *)patch hasConnectionsInPatch:(DEPatchContainer *)root
{
  return
    [root.patchGraph.connections de_firstObjectPassingTest:^BOOL(DEConnectionModel *obj, NSUInteger idx, BOOL *stop) {
      return obj.fromPatch == patch.identifier || obj.toPatch == patch.identifier;
    }] != nil;
}

- (NSDictionary<NSString *, id> *)analyticsInfoForDeletedPatch:(DEPatchInstance *)patch root:(DEPatchContainer *)root
{
  NSMutableDictionary<NSString *, id> *analyticsInfo = [patch.analyticsInfo mutableCopy];
  analyticsInfo[@"is_connected"] = @([self patch:patch hasConnectionsInPatch:root]);
  return [analyticsInfo copy];
}

- (void)trackDeletionEventForPatches:(NSArray<DEPatchInstance *> *)patches
                             inPatch:(DEPatchContainer *)currentContainer
                       bindingsState:(DEPortBindingsState *)bindingsState
                              source:(DEPatchDeletionSource)source
{
  for (DEPatchInstance *deleted in patches) {
    if (deleted.type == DEPatchTypeLayer) {
      NSDictionary *userInfo = [deleted analyticsInfoWithBindingsState:bindingsState];

      [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.LayerDeleted userInfo:userInfo];
      [[DEFalcoAnalytics sharedAnalytics] logLayerDeleted:deleted.analyticsPatchInstancePrototype
                                               identifier:deleted.analyticsIdentifier
                                                     name:deleted.analyticsPatchInstanceName
                                                     type:deleted.analyticsPatchInstanceType
                                        unlinkedPrototype:deleted.analyticsPatchInstanceUnlinkedPrototype
                                              isConnected:[deleted analyticsPatchInstanceIsConnected:bindingsState]
                                                generated:deleted.editorData.isGenerated
                                         generationSource:deleted.editorData.generationSource
                                             generationId:deleted.editorData.generationIdentifier
                                                   source:[deleted analyticsPatchInstanceDeletionSource:source]];
    } else {
      NSDictionary *userInfo = [self analyticsInfoForDeletedPatch:deleted root:currentContainer];
      [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchDeleted userInfo:userInfo];
      [[DEFalcoAnalytics sharedAnalytics] logPatchDeleted:deleted.analyticsPatchInstancePrototype
                                               identifier:deleted.analyticsIdentifier
                                                     name:deleted.analyticsPatchInstanceName
                                                     type:deleted.analyticsPatchInstanceType
                                        unlinkedPrototype:deleted.analyticsPatchInstanceUnlinkedPrototype
                                              isConnected:[self patch:deleted hasConnectionsInPatch:currentContainer]
                                                generated:deleted.editorData.isGenerated
                                         generationSource:deleted.editorData.generationSource
                                             generationId:deleted.editorData.generationIdentifier
                                                   source:[deleted analyticsPatchInstanceDeletionSource:source]];
    }
  }
}

- (NSDictionary *)userInfoForGroupOperation:(NSArray *)patches layers:(BOOL)layers
{
  NSUInteger numberOfLayers = layers ? patches.count : 0;
  NSUInteger numberOfPatches = layers ? 0 : patches.count;
  return [self userInfoForGroupOperationWithNumberOfLayers:numberOfLayers numberOfPatches:numberOfPatches];
}

- (NSDictionary<NSString *, id> *)userInfoForGroupOperationWithNumberOfLayers:(NSUInteger)numberOfLayers
                                                              numberOfPatches:(NSUInteger)numberOfPatches
{
  return [self userInfoForGroupOperationWithNumberOfLayers:numberOfLayers
                                           numberOfPatches:(NSUInteger)numberOfPatches
                                       numberOfConnections:0];
}

- (NSDictionary<NSString *, id> *)userInfoForGroupOperationWithNumberOfLayers:(NSUInteger)numberOfLayers
                                                              numberOfPatches:(NSUInteger)numberOfPatches
                                                          numberOfConnections:(NSUInteger)numberOfConnections
{
  NSMutableDictionary<NSString *, id> *userInfo = [NSMutableDictionary dictionary];
  if (numberOfLayers > 0) {
    userInfo[@"number_of_layers"] = @(numberOfLayers);
  }

  if (numberOfPatches > 0) {
    userInfo[@"number_of_patches"] = @(numberOfPatches);
  }

  if (numberOfConnections > 0) {
    userInfo[@"number_of_connections"] = @(numberOfConnections);
  }

  return [self infoWithDocumentInfo:userInfo];
}

- (void)trackGroupingOfLayers:(NSArray<NSNumber *> *)layers inPatchContainer:(DEPatchContainer *)currentContainer
{
  // We want to see if they all share the same parent
  NSMutableSet *parentLayersForLayersBeingGrouped = [NSMutableSet set];
  for (NSNumber *identifier in layers) {
    DELayer *m = [currentContainer.layerHierarchy findParentOfLayerWithIdentifier:identifier.deIdentifierValue];
    if (!m) {
      continue;
    }
    [parentLayersForLayersBeingGrouped addObject:@(m.identifier)];
  }
  NSArray<NSString *> *const prototypesBeingGrouped =
    [[currentContainer findPatchesWithIdentifiers:layers] map:^NSString *_Nullable(DEPatchInstance *_Nonnull obj) {
      return obj.prototype;
    }];

  BOOL areAllSiblings = parentLayersForLayersBeingGrouped.count == 1;
  NSMutableDictionary *info = [[self userInfoForGroupOperation:layers layers:YES] mutableCopy];
  info[@"are_all_siblings"] = @(areAllSiblings);
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.LayerGrouped userInfo:info];
  [[DEFalcoAnalytics sharedAnalytics] logLayerGrouped:@(layers.count)
                                          identifiers:layers
                                           prototypes:prototypesBeingGrouped
                                      numberOfPatches:@(0)
                                  numberOfConnections:@(0)
                                           documentId:[self _documentId]
                                   previousDocumentId:[self _previousDocumentId]
                                       pixelcloudCode:[self _pixelcloudeCode]
                                       areAllSiblings:areAllSiblings];
}

- (void)trackCreateComponent:(NSUInteger)numberOfLayers numberOfPatches:(NSUInteger)numberOfPatches
{
  NSMutableDictionary<NSString *, id> *userInfo = [@{@"local_component" : @YES} mutableCopy];
  [userInfo addEntriesFromDictionary:[self userInfoForGroupOperationWithNumberOfLayers:numberOfLayers
                                                                       numberOfPatches:numberOfPatches]];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ComponentCreated userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logComponentCreated:YES
                                           numberOfLayers:@(numberOfLayers)
                                          numberOfPatches:@(numberOfPatches)
                                      numberOfConnections:@(0)];
}

- (void)trackGroupingOfPatches:(NSArray<NSNumber *> *)patches inPatchContainer:(DEPatchContainer *)currentContainer
{
  NSMutableDictionary<NSString *, id> *userInfo = [@{@"local_component" : @YES} mutableCopy];
  [userInfo addEntriesFromDictionary:[self userInfoForGroupOperation:patches layers:NO]];
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchGrouped userInfo:userInfo];
  NSArray<NSString *> *const prototypesBeingGrouped =
    [[currentContainer findPatchesWithIdentifiers:patches] map:^NSString *_Nullable(DEPatchInstance *_Nonnull obj) {
      return obj.prototype;
    }];
  [[DEFalcoAnalytics sharedAnalytics] logPatchGrouped:YES
                                          identifiers:patches
                                           prototypes:prototypesBeingGrouped
                                       numberOfLayers:@(0)
                                      numberOfPatches:@(patches.count)
                                  numberOfConnections:@(0)];
}

- (void)trackUngroupingOfPatches:(NSArray<NSNumber *> *)patches inPatchContainer:(DEPatchContainer *)currentContainer
{
  for (NSNumber *identifier in patches) {
    DEPatchInstance *patchInstance = [currentContainer findPatchWithIdentifier:identifier.deIdentifierValue];
    if (!patchInstance) {
      continue;
    }
    [self trackUngroupingOfPatch:patchInstance];
  }
}

- (void)trackUngroupingOfPatch:(DEPatchInstance *)patch
{
  NSString *patchName = patch.name ?: @"";
  NSMutableDictionary *info = [[self userInfoForGroupOperation:patch.patchGraph.patches layers:NO] mutableCopy];
  info[@"name"] = patchName;
  info[@"local_component"] = @YES;
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchUngrouped userInfo:info];
  [[DEFalcoAnalytics sharedAnalytics] logPatchUngrouped:YES
                                                   name:patchName
                                         numberOfLayers:@(0)
                                        numberOfPatches:@(patch.patchGraph.patches.count)
                                    numberOfConnections:@(0)];
}

- (void)trackUnlinkComponent:(DEPatchInstance *)patch containerType:(DEPatchContainerType)containerType
{
  NSMutableDictionary<NSString *, id> *userInfo = [[patch analyticsInfo] mutableCopy];
  userInfo = [[self infoWithDocumentInfo:userInfo] mutableCopy];
  userInfo[@"local_component"] = @YES;
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ComponentUnlink userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logComponentUnlink:patch.analyticsPatchInstancePrototype
                                                    name:patch.analyticsPatchInstanceName
                                                    type:patch.analyticsPatchInstanceType
                                           containerType:containerType
                                       unlinkedPrototype:patch.analyticsPatchInstanceUnlinkedPrototype
                                              documentId:[self _documentId]
                                      previousDocumentId:[self _previousDocumentId]
                                          pixelcloudCode:[self _pixelcloudeCode]
                                          localComponent:YES];
}

- (void)trackRelinkComponent:(DEPatchInstance *)patch
{
  NSMutableDictionary<NSString *, id> *userInfo = [[patch analyticsInfo] mutableCopy];
  userInfo = [[self infoWithDocumentInfo:userInfo] mutableCopy];
  userInfo[@"local_component"] = @YES;
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ComponentRelink userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logComponentRelink:patch.analyticsPatchInstancePrototype
                                                    name:patch.analyticsPatchInstanceName
                                                    type:patch.analyticsPatchInstanceType
                                       unlinkedPrototype:patch.analyticsPatchInstanceUnlinkedPrototype
                                              documentId:[self _documentId]
                                      previousDocumentId:[self _previousDocumentId]
                                          pixelcloudCode:[self _pixelcloudeCode]
                                          localComponent:YES];
}

- (void)trackAddPatchToLibrary:(DEPatchContainer *)patch
{
  NSMutableDictionary<NSString *, id> *analyticsInfo = [patch.analyticsInfo mutableCopy];
  analyticsInfo[@"number_of_inputs"] = @(patch.inputs.count);
  analyticsInfo[@"number_of_outputs"] = @(patch.outputs.count);
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchAddedToLibrary userInfo:analyticsInfo];
  [[DEFalcoAnalytics sharedAnalytics] logPatchAddedToLibrary:patch.analyticsPatchContainerPrototype
                                                        name:patch.analyticsPatchContainerName
                                                        type:patch.analyticsPatchContainerType
                                           unlinkedPrototype:patch.analyticsPatchContainerUnlinkedPrototype
                                              numberOfInputs:@(patch.inputs.count)
                                             numberOfOutputs:@(patch.outputs.count)];
}

#pragma mark - Resources

static DEAnalyticsSize *_Nonnull dimensionsForResource(DEResourceInfo *const _Nonnull info)
{
  return DEAnalyticsSizeFromArray(@[ @(info.size.width), @(info.size.height) ]);
}

static NSString *_Nonnull durationForResource(DEResourceInfo *const _Nonnull info)
{
  return [NSString stringWithFormat:@"%.02fs", info.duration] ?: @"";
}

static NSString *_Nonnull fileSizeForResource(DEResourceInfo *const _Nonnull info)
{
  NSURL *URL = [info URLForType:DEResourceInfoURLTypeFile];
  if (!URL) {
    return @"Unknown";
  }
  NSNumber *size = nil;
  [URL getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
  return [NSString stringWithFormat:@"%.02fmb", size.doubleValue / 1024.0 / 1024.0] ?: @"";
}

static NSString *_Nonnull fileTypeForMedia(DEResourceInfo *const _Nonnull info)
{
  std::string cString;
  if (info.type == DEResourceTypeImage) {
    cString = diamond::engine::extensionForImageFormat((diamond::engine::ImageFormat)info.containerType);
  } else {
    cString = diamond::engine::extensionForMediaContainer((diamond::engine::MediaContainer)info.containerType);
  }
  return [NSString stringWithCString:cString.c_str() encoding:NSUTF8StringEncoding] ?: @"";
}

- (void)trackInsertionOfResource:(DEResourceInfo *)info
{
  NSString *fileSize = fileSizeForResource(info);
  DEAnalyticsSize *dimensions;
  NSString *duration;
  NSString *fileType;

  NSMutableDictionary<NSString *, id> *userInfo = [NSMutableDictionary new];
  userInfo[@"file_size"] = fileSizeForResource(info);

  NSString *eventName;
  switch (info.type) {
    case DEResourceTypeImage:
      dimensions = dimensionsForResource(info);
      fileType = fileTypeForMedia(info);
      eventName = DEAnalyticsEvent.ImageInserted;
      userInfo[@"dimensions"] = dimensions;
      userInfo[@"file_type"] = fileType;

      [[DEFalcoAnalytics sharedAnalytics] logImageInserted:fileSize fileType:fileType dimensions:dimensions];
      break;

    case DEResourceTypeVideo:
      duration = durationForResource(info);
      fileType = fileTypeForMedia(info);
      eventName = DEAnalyticsEvent.VideoInserted;
      userInfo[@"duration"] = duration;
      userInfo[@"file_type"] = fileType;
      [[DEFalcoAnalytics sharedAnalytics] logVideoInserted:fileSize fileType:fileType duration:duration];
      break;

    case DEResourceTypeSound:
      duration = durationForResource(info);
      fileType = fileTypeForMedia(info);
      eventName = DEAnalyticsEvent.SoundInserted;
      userInfo[@"duration"] = duration;
      userInfo[@"file_type"] = fileType;
      [[DEFalcoAnalytics sharedAnalytics] logSoundInserted:fileSize fileType:fileType duration:duration];
      break;

    case DEResourceTypeKeyframes:
      dimensions = dimensionsForResource(info);
      duration = durationForResource(info);
      fileType = @"kf";
      eventName = DEAnalyticsEvent.KeyframesInserted;
      userInfo[@"dimensions"] = dimensions;
      userInfo[@"duration"] = duration;
      userInfo[@"file_type"] = fileType;
      [[DEFalcoAnalytics sharedAnalytics] logKeyframesInserted:fileSize
                                                      fileType:fileType
                                                    dimensions:dimensions
                                                      duration:duration];
      break;

    case DEResourceTypeScript:
      fileType = @"javascript";
      eventName = DEAnalyticsEvent.JavascriptInserted;
      userInfo[@"file_type"] = fileType;
      [[DEFalcoAnalytics sharedAnalytics] logJavascriptInserted:fileSize fileType:fileType];
      break;
    case DEResourceTypeLottieAnimation:
      dimensions = dimensionsForResource(info);
      duration = durationForResource(info);
      fileType = @"lotie";
      eventName = DEAnalyticsEvent.LottieInserted;
      userInfo[@"dimensions"] = dimensions;
      userInfo[@"duration"] = duration;
      userInfo[@"file_type"] = fileType;
      [[DEFalcoAnalytics sharedAnalytics] logLottieAnimationInserted:fileSize
                                                            fileType:fileType
                                                          dimensions:dimensions
                                                            duration:duration];
      break;
    case DEResourceTypeDataFile:
      fileType = @"json";
      eventName = DEAnalyticsEvent.JSONInserted;
      userInfo[@"file_type"] = fileType;
      [[DEFalcoAnalytics sharedAnalytics] logJSONInserted:fileSize fileType:fileType];
      break;
    case DEResourceTypeModel3D:
      // TODO (stack)
      break;
    case DEResourceTypeSparkEffect:
      break;
    case DEResourceTypeUnknown:
    default:
      DEReportMustFix(@"We want to track all the resource types, please add analytics for %lu",
                      (unsigned long)info.type);
      break;
  }

  // Don't track other resources for now
  if (!userInfo || eventName.length == 0) {
    return;
  }
  [[DEAnalytics sharedAnalytics] trackEventWithName:eventName userInfo:userInfo];
}

- (void)trackNavigationToDestination:(DENavigationDestination)destination
{
  NSString *eventName = DENavigationEventNameFromDestination(destination);
  if (eventName) {
    [[DEAnalytics sharedAnalytics] trackEventWithName:eventName userInfo:@{}];
  }
  if (destination == DENavigationDestinationCanvas) {
    [[DEFalcoAnalytics sharedAnalytics] logSwitchedToCanvas];
  } else {
    [[DEFalcoAnalytics sharedAnalytics] logSwitchedToPatchEditor];
  }
}

- (void)trackPaste:(NSString *)pasteSource
  versionNumberString:(nullable NSString *)versionNumberString
            withStats:(NSDictionary *)stats
{
  if (NSString *source = pasteSource) {
    NSString *customVersionEntered = versionNumberString;
    if (!customVersionEntered) {
      customVersionEntered = @"";
    }
    [[DEAnalytics sharedAnalytics]
      trackEventWithName:DEAnalyticsEvent.Paste
                userInfo:@{@"paste_source" : source, @"custom_version_entered" : customVersionEntered}];
    [[DEFalcoAnalytics sharedAnalytics] logPaste:source versionNumberString:versionNumberString];
    if (stats) {
      [[DEFalcoAnalytics sharedAnalytics] logPasteFromFigmaPreparedWithDuration:stats[@"duration"]
                                                                 numberOfLayers:stats[@"number_of_layers"]
                                                                 numberOfImages:stats[@"number_of_images"]
                                                                           tool:stats[@"tool"]];
    }
  }
}

- (void)trackPaste:(NSString *)pasteSource versionNumberString:(nullable NSString *)versionNumberString
{
  [self trackPaste:pasteSource versionNumberString:versionNumberString withStats:nil];
}

- (void)trackUpgradePrompt:(DEUpgradePromptInteractionResult)interactionResult
{
  NSMutableDictionary<NSString *, id> *userInfo = [NSMutableDictionary new];
  userInfo[@"interaction_result"] = DEUpgradePromptInteractionNameFromResult(interactionResult);

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.UpgradePrompt userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logUpgradePrompt:DEUpgradePromptInteractionNameFromResult(interactionResult)];
}

- (void)trackUpgradeFlowResult:(DEUpgradeEntrypoint)entrypoint
                        result:(DEUpgradeSheetInteractionResult)interactionResult
             componentsUpdated:(NSUInteger)componentsUpdated
              updatesAvailable:(NSUInteger)updatesAvailable
{
  NSMutableDictionary<NSString *, id> *userInfo = [NSMutableDictionary new];
  userInfo[@"entrypoint"] = DEUpgradeEntrypointNameFromEntrypoint(entrypoint);
  userInfo[@"interaction_result"] = DEUpgradeSheetInteractionNameFromResult(interactionResult);
  userInfo[@"components_updated"] = @(componentsUpdated);
  userInfo[@"updates_available"] = @(updatesAvailable);

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.UpgradeFlowResult userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics] logUpgradeFlowResult:DEUpgradeEntrypointNameFromEntrypoint(entrypoint)
                                         interactionResult:DEUpgradeSheetInteractionNameFromResult(interactionResult)
                                         componentsUpdated:@(componentsUpdated)
                                          updatesAvailable:@(updatesAvailable)];
}

- (void)trackComponentSystemPublishingComponentSelection:(DEComponentSystemPublishingInteractionResult)interactionResult
                                      componentsSelected:(NSUInteger)componentsSelected
                                     componentsAvailable:(NSUInteger)componentsAvailable
                                             isNewSystem:(BOOL)isNewSystem
                                     editedComponentInfo:(BOOL)editedComponentInfo
{
  NSMutableDictionary<NSString *, id> *userInfo = [NSMutableDictionary new];
  userInfo[@"interaction_result"] = DEComponentSystemPublishingInteractionNameFromResult(interactionResult);
  userInfo[@"components_selected"] = @(componentsSelected);
  userInfo[@"components_available"] = @(componentsAvailable);
  userInfo[@"is_new_system"] = @(isNewSystem);
  userInfo[@"edited_component_info"] = @(editedComponentInfo);

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ComponentSystemPublishingComponentChoice
                                           userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics]
    logComponentSystemPublishingComponentChoice:DEComponentSystemPublishingInteractionNameFromResult(interactionResult)
                             componentsSelected:@(componentsSelected)
                              componentsUpdated:@(componentsAvailable)
                                    isNewSystem:isNewSystem
                            editedComponentInfo:editedComponentInfo];
}

- (void)trackComponentSystemPublishingMetadataEntry:(DEComponentSystemPublishingInteractionResult)interactionResult
                                 descriptionEntered:(BOOL)descriptionEntered
                      customSystemIdentifierEntered:(BOOL)customSystemIdentifierEntered
                               customVersionEntered:(BOOL)customVersionEntered
                                       iconIncluded:(BOOL)iconIncluded
                                 textStylesIncluded:(BOOL)textStylesIncluded
                                     colorsIncluded:(BOOL)colorsIncluded
                                       dataIncluded:(BOOL)dataIncluded
                                        isNewSystem:(BOOL)isNewSystem
{
  NSMutableDictionary<NSString *, id> *userInfo = [NSMutableDictionary new];
  userInfo[@"interaction_result"] = DEComponentSystemPublishingInteractionNameFromResult(interactionResult);
  userInfo[@"description_entered"] = @(descriptionEntered);
  userInfo[@"custom_system_identifier_entered"] = @(customSystemIdentifierEntered);
  userInfo[@"custom_version_entered"] = @(customVersionEntered);
  userInfo[@"icon_included"] = @(iconIncluded);
  userInfo[@"text_styles_included"] = @(textStylesIncluded);
  userInfo[@"colors_included"] = @(colorsIncluded);
  userInfo[@"data_included"] = @(dataIncluded);
  userInfo[@"is_new_system"] = @(isNewSystem);

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ComponentSystemPublishingSystemMetadata
                                           userInfo:userInfo];
  [[DEFalcoAnalytics sharedAnalytics]
    logComponentSystemPublishingSystemMetadata:DEComponentSystemPublishingInteractionNameFromResult(interactionResult)
                            descriptionEntered:descriptionEntered
                 customSystemIdentifierEntered:customSystemIdentifierEntered
                          customVersionEntered:customVersionEntered
                                  iconIncluded:iconIncluded
                            textStylesIncluded:textStylesIncluded
                                colorsIncluded:colorsIncluded
                                  dataIncluded:dataIncluded
                                   isNewSystem:isNewSystem];
}

@end
