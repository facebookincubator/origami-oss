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

#import <AppKit/AppKit.h>

#import <EditorAnalytics/DEFalcoAnalyticsTypes.h>
#import <Model/DEPatchModel+Classifications.h>

NS_ASSUME_NONNULL_BEGIN

static NSString *const kDELayerSearchInsertedLayer = @"Inserted Layer";
static NSString *const kDELayerSearchUpdatedLayer = @"Updated Layer";
static NSString *const kDELayerSearchDeletedLayer = @"Deleted Layer";
static NSString *const kDELayerSearchUpdatedInspectorPorts = @"Updated Inspector Ports";

/**
 Analytics events fired from the client. A no-op in this build; the name is kept so call sites compile.

 The structure of the event logging methods is to have each event (outlined in DEAnalyticsEvents.m) be its own method;
 any information specific to that event will be passed in as a parameter.
 */
@interface DEFalcoAnalytics : NSObject

@property (class, nonatomic, readonly, strong) DEFalcoAnalytics *sharedAnalytics;
@property (nonnull, nonatomic, readwrite, retain) NSString *documentIdentifier;
@property (nullable, nonatomic, readwrite, retain) NSString *previousDocumentIdentifier;
@property (nullable, nonatomic, readwrite, retain) NSString *pixelcloudCode;

+ (void)setUserID:(NSUInteger)userID;

// Viewer events
- (void)logRemoteViewerAttached:(NSString *)connectedDeviceModel
            connectedDeviceSize:(DEAnalyticsSize *)connectedDeviceSize
         connectedDeviceDensity:(NSNumber *)connectedDeviceDensity;
- (void)logRemoteViewerUnattached:(NSString *)connectedDeviceModel
              connectedDeviceSize:(DEAnalyticsSize *)connectedDeviceSize
           connectedDeviceDensity:(NSNumber *)connectedDeviceDensity;
- (void)logSimulatedViewerDeviceChanged:(NSString *)fromDevice toDevice:(NSString *)toDevice;

// Composition events
- (void)logCompositionCreated:(NSString *)virtualDeviceName
                   documentId:(NSString *)documentId
           previousDocumentId:(nullable NSString *)previousDocumentId
               pixelcloudCode:(nullable NSString *)pixelcloudCode;

- (void)logCompositionOpened:(NSString *)virtualDeviceName
                       documentId:(NSString *)documentId
               previousDocumentId:(nullable NSString *)previousDocumentId
                   pixelcloudCode:(nullable NSString *)pixelcloudCode
  dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
        systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
         otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
     localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
     localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
         localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
         localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                   numberOfLayers:(nullable NSNumber *)numberOfLayers
             numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
         numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches;

- (void)logCompositionClosed:(NSString *)virtualDeviceName
                  documentId:(NSString *)documentId
          previousDocumentId:(nullable NSString *)previousDocumentId
              pixelcloudCode:(nullable NSString *)pixelcloudCode;

- (void)logCompositionSaved:(NSString *)virtualDeviceName
                       documentId:(NSString *)documentId
               previousDocumentId:(nullable NSString *)previousDocumentId
                   pixelcloudCode:(nullable NSString *)pixelcloudCode
  dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
        systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
         otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
     localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
     localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
         localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
         localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                   numberOfLayers:(nullable NSNumber *)numberOfLayers
             numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
         numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches;

- (void)logCompositionSavedAs:(NSString *)virtualDeviceName
                             documentId:(NSString *)documentId
                     previousDocumentId:(nullable NSString *)previousDocumentId
                         pixelcloudCode:(nullable NSString *)pixelcloudCode
        dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
              systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
               otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
           localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
           localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
               localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
               localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                         numberOfLayers:(nullable NSNumber *)numberOfLayers
                   numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
               numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches
  previousPrototypeTotalActiveTimeSpent:(float)previousPrototypeTotalActiveTimeSpent;

- (void)logCompositionDuplicated:(NSString *)virtualDeviceName
                            prototypeId:(NSString *)documentId
                    previousPrototypeId:(nullable NSString *)previousDocumentId
                         pixelcloudCode:(nullable NSString *)pixelcloudCode
  previousPrototypeTotalActiveTimeSpent:(float)previousPrototypeTotalActiveTimeSpent;

- (void)logCompositionDetectDupedOrDownloaded:(NSString *)documentId
                          previousPrototypeId:(nullable NSString *)previousDocumentId
                               pixelcloudCode:(nullable NSString *)pixelcloudCode;

- (void)logCompositionRestoration:(NSString *)documentId
              previousPrototypeId:(nullable NSString *)previousDocumentId
                   pixelcloudCode:(nullable NSString *)pixelcloudCode;

- (void)logDocumentUndo:(NSString *)documentId
    previousPrototypeId:(nullable NSString *)previousDocumentId
         pixelcloudCode:(nullable NSString *)pixelcloudCode;

- (void)logDocumentRedo:(NSString *)documentId
    previousPrototypeId:(nullable NSString *)previousDocumentId
         pixelcloudCode:(nullable NSString *)pixelcloudCode;

- (void)logCompositionMadeInvalidByEdit;

- (void)logCompositionActive:(NSString *)virtualDeviceName
                  documentId:(NSString *)documentId
          previousDocumentId:(nullable NSString *)previousDocumentId
              pixelcloudCode:(nullable NSString *)pixelcloudCode
  prototypeInactiveTimeSpent:(float)prototypeInactiveTimeSpent;

- (void)logCompositionInactive:(NSString *)virtualDeviceName
                    documentId:(NSString *)documentId
            previousDocumentId:(nullable NSString *)previousDocumentId
                pixelcloudCode:(nullable NSString *)pixelcloudCode
      prototypeActiveTimeSpent:(float)prototypeActiveTimeSpent;

// Layer events
- (void)logLayerInsertionPopoverOpened:(NSString *)source;

- (void)logLayerInserted:(NSString *)prototype
              identifier:(DEIdentifier)identifier
                    name:(NSString *)name
                    type:(NSString *)type
       unlinkedPrototype:(NSString *)unlinkedPrototype
                  source:(NSString *)source
              documentId:(NSString *)documentId
      previousDocumentId:(nullable NSString *)previousDocumentId
          pixelcloudCode:(nullable NSString *)pixelcloudCode
          localComponent:(BOOL)localComponent
              systemName:(nullable NSString *)systemName
        systemIdentifier:(nullable NSString *)systemIdentifier
            designSystem:(nullable NSString *)designSystem
               generated:(BOOL)generated
        generationSource:(nullable NSString *)generationSource
            generationId:(nullable NSString *)generationId;

- (void)logLayerDeleted:(NSString *)prototype
             identifier:(DEIdentifier)identifier
                   name:(NSString *)name
                   type:(NSString *)type
      unlinkedPrototype:(NSString *)unlinkedPrototype
            isConnected:(BOOL)isConnected
              generated:(BOOL)generated
       generationSource:(nullable NSString *)generationSource
           generationId:(nullable NSString *)generationId
                 source:(NSString *)source;

- (void)logLayerGrouped:(nullable NSNumber *)numberOfLayers
            identifiers:(NSArray<NSNumber *> *)identifiers
             prototypes:(NSArray<NSString *> *)prototypes
        numberOfPatches:(nullable NSNumber *)numberOfPatches
    numberOfConnections:(nullable NSNumber *)numberOfConnections
             documentId:(NSString *)documentId
     previousDocumentId:(nullable NSString *)previousDocumentId
         pixelcloudCode:(nullable NSString *)pixelcloudCode
         areAllSiblings:(BOOL)areAllSiblings;

- (void)logLayerBindingCreated:(NSString *)portName
                     wholePort:(BOOL)wholePort
                  portSelected:(BOOL)portSelected
                        method:(NSString *)method;

- (void)logLayerUsedAsMask:(NSString *)prototype
                      name:(NSString *)name
                      type:(NSString *)type
         unlinkedPrototype:(NSString *)unlinkedPrototype;

- (void)logLayerAddedToMask:(NSString *)prototype
                       name:(NSString *)name
                       type:(NSString *)type
          unlinkedPrototype:(NSString *)unlinkedPrototype;

// Component events
- (void)logComponentCreated:(BOOL)localComponent
             numberOfLayers:(nullable NSNumber *)numberOfLayers
            numberOfPatches:(nullable NSNumber *)numberOfPatches
        numberOfConnections:(nullable NSNumber *)numberOfConnections;

- (void)logComponentUnlink:(NSString *)prototype
                      name:(NSString *)name
                      type:(NSString *)type
             containerType:(DEPatchContainerType)containerType
         unlinkedPrototype:(NSString *)unlinkedPrototype
                documentId:(NSString *)documentId
        previousDocumentId:(nullable NSString *)previousDocumentId
            pixelcloudCode:(nullable NSString *)pixelcloudCode
            localComponent:(BOOL)localComponent;

- (void)logComponentRelink:(NSString *)prototype
                      name:(NSString *)name
                      type:(NSString *)type
         unlinkedPrototype:(NSString *)unlinkedPrototype
                documentId:(NSString *)documentId
        previousDocumentId:(nullable NSString *)previousDocumentId
            pixelcloudCode:(nullable NSString *)pixelcloudCode
            localComponent:(BOOL)localComponent;

// Patch events
- (void)logPatchPopoverOpened:(NSString *)source;

- (void)logPatchInserted:(NSString *)prototype
              identifier:(DEIdentifier)identifier
                    name:(NSString *)name
                    type:(NSString *)type
       unlinkedPrototype:(NSString *)unlinkedPrototype
                  source:(NSString *)source
              documentId:(NSString *)documentId
      previousDocumentId:(nullable NSString *)previousDocumentId
          pixelcloudCode:(nullable NSString *)pixelcloudCode
          localComponent:(BOOL)localComponent
              systemName:(nullable NSString *)systemName
        systemIdentifier:(nullable NSString *)systemIdentifier
            designSystem:(nullable NSString *)designSystem
               generated:(BOOL)generated
        generationSource:(nullable NSString *)generationSource
            generationId:(nullable NSString *)generationId;

- (void)logPatchDeleted:(NSString *)prototype
             identifier:(DEIdentifier)identifier
                   name:(NSString *)name
                   type:(NSString *)type
      unlinkedPrototype:(NSString *)unlinkedPrototype
            isConnected:(BOOL)isConnected
              generated:(BOOL)generated
       generationSource:(nullable NSString *)generationSource
           generationId:(nullable NSString *)generationId
                 source:(NSString *)source;

- (void)logPatchGrouped:(BOOL)localComponent
            identifiers:(NSArray<NSNumber *> *)identifiers
             prototypes:(NSArray<NSString *> *)prototypes
         numberOfLayers:(nullable NSNumber *)numberOfLayers
        numberOfPatches:(nullable NSNumber *)numberOfPatches
    numberOfConnections:(nullable NSNumber *)numberOfConnections;

- (void)logPatchUngrouped:(BOOL)localComponent
                     name:(NSString *)name
           numberOfLayers:(nullable NSNumber *)numberOfLayers
          numberOfPatches:(nullable NSNumber *)numberOfPatches
      numberOfConnections:(nullable NSNumber *)numberOfConnections;

- (void)logPatchInfoOpened:(NSString *)prototype
                      name:(NSString *)name
                      type:(NSString *)type
         unlinkedPrototype:(NSString *)unlinkedPrototype
                  editable:(BOOL)editable;

- (void)logPatchGroupEntered:(NSString *)prototype
                        name:(NSString *)name
                        type:(NSString *)type
               containerType:(DEPatchContainerType)containerType
           unlinkedPrototype:(NSString *)unlinkedPrototype;

- (void)logPatchGroupExitWithContainerType:(DEPatchContainerType)containerType;

- (void)logPatchAddedToLibrary:(NSString *)prototype
                          name:(NSString *)name
                          type:(NSString *)type
             unlinkedPrototype:(NSString *)unlinkedPrototype
                numberOfInputs:(nullable NSNumber *)numberOfInputs
               numberOfOutputs:(nullable NSNumber *)numberOfOutputs;

- (void)logPatchFolderOpened;

- (void)logPatchPortsReorderedUsingShortcut:(BOOL)shiftPressed;

// Connection events
- (void)logConnectionCreatedFromPatch:(DEIdentifier)fromPatch toPatch:(DEIdentifier)toPatch;
- (void)logConnectionCreatedWithMethod:(NSString *)method;
- (void)logConnectionDestroyedFromPatch:(DEIdentifier)fromPatch toPatch:(DEIdentifier)toPatch;
// Connections deleted with this event will also log an event from -logConnectionDestroyedFromPatch
- (void)logConnectionDestroyedDueToEditingFromPatch:(DEIdentifier)fromPatch toPatch:(DEIdentifier)toPatch;

// Resource insertion events
- (void)logVideoInserted:(NSString *)fileSize fileType:(NSString *)fileType duration:(NSString *)duration;

- (void)logImageInserted:(NSString *)fileSize fileType:(NSString *)fileType dimensions:(DEAnalyticsSize *)dimensions;

- (void)logSoundInserted:(NSString *)fileSize fileType:(NSString *)fileType duration:(NSString *)duration;

- (void)logKeyframesInserted:(NSString *)fileSize
                    fileType:(NSString *)fileType
                  dimensions:(DEAnalyticsSize *)dimensions
                    duration:(NSString *)duration;

- (void)logJavascriptInserted:(NSString *)fileSize fileType:(NSString *)fileType;

- (void)logLottieAnimationInserted:(NSString *)fileSize
                          fileType:(NSString *)fileType
                        dimensions:(DEAnalyticsSize *)dimensions
                          duration:(NSString *)duration;

- (void)logJSONInserted:(NSString *)fileSize fileType:(NSString *)fileType;

// Share events
- (void)logShareServiceMenuShown;
- (void)logShareServiceSelected:(NSString *)serviceName;
- (void)logShareServiceSucceeded:(NSString *)serviceName
                      documentId:(NSString *)documentId
              previousDocumentId:(nullable NSString *)previousDocumentId
                  pixelcloudCode:(nullable NSString *)pixelcloudCode;
- (void)logShareServiceCancelled:(NSString *)serviceName;
- (void)logShareServiceFailed:(NSString *)serviceName;

// Pixelcloud uploader events
- (void)logPixelcloudUploaderNewPostSucceeded:(NSString *)url
                                   documentId:(NSString *)documentId
                           previousDocumentId:(nullable NSString *)previousDocumentId
                               pixelcloudCode:(nullable NSString *)pixelcloudCode
              dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
                    systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
                     otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
                 localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
                 localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
                     localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
                     localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                               numberOfLayers:(nullable NSNumber *)numberOfLayers
                         numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
                     numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches
                            numberOfArtboards:(nullable NSNumber *)numberOfArtboards
                         pixelcloudUploadType:(FBPXAnalyticsUploadType)uploadType
                                   totalBytes:(nullable NSNumber *)totalBytes
                                    timeSpent:(nullable NSNumber *)timeSpent;

- (void)logPixelcloudUploaderRevisePostSucceeded:(NSString *)url
                                      documentId:(NSString *)documentId
                              previousDocumentId:(nullable NSString *)previousDocumentId
                                  pixelcloudCode:(nullable NSString *)pixelcloudCode
                 dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
                       systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
                        otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
                    localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
                    localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
                        localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
                        localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                                  numberOfLayers:(nullable NSNumber *)numberOfLayers
                            numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
                        numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches
                               numberOfArtboards:(nullable NSNumber *)numberOfArtboards
                            pixelcloudUploadType:(FBPXAnalyticsUploadType)uploadType
                                      totalBytes:(nullable NSNumber *)totalBytes
                                       timeSpent:(nullable NSNumber *)timeSpent;

// Recording events
- (void)logRecordingWindowOpened:(NSString *)documentId
               previousDocumentId:(nullable NSString *)previousDocumentId
                   pixelcloudCode:(nullable NSString *)pixelcloudCode
  dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
        systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
         otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
     localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
     localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
         localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
         localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                   numberOfLayers:(nullable NSNumber *)numberOfLayers
             numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
         numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches;
- (void)logRecordingRecordSucceeded:(NSString *)source
                         documentId:(NSString *)documentId
                 previousDocumentId:(nullable NSString *)previousDocumentId
                     pixelcloudCode:(nullable NSString *)pixelcloudCode
    dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
          systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
           otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
       localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
       localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
           localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
           localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                     numberOfLayers:(nullable NSNumber *)numberOfLayers
               numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
           numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches;
- (void)logRecordingRecordFailed:(NSString *)source;
- (void)logRecordingTrimSucceeded;
- (void)logRecordingTrimFailed;
- (void)logRecordingTrimCancelled;
- (void)logRecordingSaveToFileSucceeded:(NSString *)documentId
                     previousDocumentId:(nullable NSString *)previousDocumentId
                         pixelcloudCode:(nullable NSString *)pixelcloudCode
        dataPatchOutputConnectionsCount:(nullable NSNumber *)dataPatchOutputConnectionsCount
              systemComponentsInstances:(nullable NSNumber *)systemComponentsInstances
               otherComponentsInstances:(nullable NSNumber *)otherComponentsInstances
           localLayerComponentInstances:(nullable NSNumber *)localLayerComponentInstances
           localPatchComponentInstances:(nullable NSNumber *)localPatchComponentInstances
               localMainLayerComponents:(nullable NSNumber *)localMainLayerComponents
               localMainPatchComponents:(nullable NSNumber *)localMainPatchComponents
                         numberOfLayers:(nullable NSNumber *)numberOfLayers
                   numberOfLogicPatches:(nullable NSNumber *)numberOfLogicPatches
               numberOfDeviceApiPatches:(nullable NSNumber *)numberOfDeviceApiPatches;
- (void)logRecordingSaveToFileFailed;
- (void)logRecordingSaveToFileCancelled;

// Canvas operation events
- (void)logToolSelected:(NSString *)toolName;
- (void)logToolUsed:(NSString *)toolName localComponent:(BOOL)localComponent;
- (void)logArtboardCreated:(NSNumber *)numberOfArtboards causeType:(NSString *)causeType;
- (void)logArtboardDeleted:(NSNumber *)numberOfArtboards;
- (void)logResizedLayer;
- (void)logRotatedLayer;
- (void)logMovedLayer;

// Switch canvas/editor events
- (void)logSwitchedToCanvas;
- (void)logSwitchedToPatchEditor;

// Toggle hit target event
- (void)logToggledAllHitTargets;

// Loop builder inspector opened event
- (void)logLoopBuilderInspectorOpened:(NSString *)closeReason;

// Click on the blue port in inspector to jump to patch in graph
- (void)logClickOnBluePortWithLabel:(NSString *)label containerType:(DEPatchContainerType)containerType;

// Visual layout events
- (void)logVisualLayoutOperationSetValue:(nullable NSNumber *)operation
                          numberOfLayers:(nullable NSNumber *)numberOfLayers
                                    port:(nullable NSString *)port;
- (void)logVisualLayoutOperationForReorder:(nullable NSNumber *)operation
                            numberOfLayers:(nullable NSNumber *)numberOfLayers
                                      port:(nullable NSString *)port;
- (void)logVisualLayoutOperationCommit:(nullable NSNumber *)operation
                        numberOfLayers:(nullable NSNumber *)numberOfLayers
                                  port:(nullable NSString *)port;
- (void)logVisualLayoutOperationCancel:(nullable NSNumber *)operation
                        numberOfLayers:(nullable NSNumber *)numberOfLayers
                                  port:(nullable NSString *)port;

// Component Store
- (void)logManualCheckComponentUpdates;
- (void)logManualCheckLocalComponentNotFound;
- (void)logManualCheckExternalComponentNotFound;
- (void)logManualCheckLocalComponentFound:(NSUInteger)count;
- (void)logManualCheckExternalComponentFound:(NSUInteger)count;

// Typekit events
- (void)logTypeKitUsed:(NSString *)textStyle
            colorStyle:(NSString *)colorStyle
          designSystem:(NSString *)designSystem
        typekitTrigger:(NSString *)typekitTrigger;
- (void)logPaste:(NSString *)pasteSource versionNumberString:(nullable NSString *)versionNumberString;

// Upgrade events
- (void)logUpgradePrompt:(NSString *)interactionResult;
- (void)logUpgradeFlowResult:(NSString *)entryPoint
           interactionResult:(NSString *)interactionResult
           componentsUpdated:(nullable NSNumber *)componentsUpdated
            updatesAvailable:(nullable NSNumber *)updatesAvailable;

// Welcome window events
- (void)logWelcomeWindowFilter:(NSString *)welcomeWindowSection
            welcomeWindowTitle:(NSString *)welcomeWindowTitle
                           url:(nullable NSString *)url;
- (void)logWelcomeWindowSelected:(NSString *)welcomeWindowSection
              welcomeWindowTitle:(NSString *)welcomeWindowTitle
                             url:(nullable NSString *)url
                       libraryID:(nullable NSString *)libraryID;

// Component system publishing events
- (void)logComponentSystemPublishingComponentChoice:(NSString *)interactionResult
                                 componentsSelected:(nullable NSNumber *)componentsSelected
                                  componentsUpdated:(nullable NSNumber *)componentsUpdated
                                        isNewSystem:(BOOL)isNewSystem
                                editedComponentInfo:(BOOL)editedComponentInfo;
- (void)logComponentSystemPublishingSystemMetadata:(NSString *)interactionResult
                                descriptionEntered:(BOOL)descriptionEntered
                     customSystemIdentifierEntered:(BOOL)customSystemIdentifierEntered
                              customVersionEntered:(BOOL)customVersionEntered
                                      iconIncluded:(BOOL)iconIncluded
                                textStylesIncluded:(BOOL)textStylesIncluded
                                    colorsIncluded:(BOOL)colorsIncluded
                                      dataIncluded:(BOOL)dataIncluded
                                       isNewSystem:(BOOL)isNewSystem;
- (void)logComponentSystemPublishingExport:(NSString *)interactionResult
                                entrypoint:(NSString *)entrypoint
                                 succeeded:(BOOL)succeeded;

// Patch auto layout event
- (void)logPatchAutoLayout:(nullable NSNumber *)patchesSelected
              connectionsCount:(nullable NSNumber *)connectionsCount
      beforeOverlappingPatches:(nullable NSNumber *)beforeOverlappingPatches
     beforeCrossingConnections:(nullable NSNumber *)beforeCrossingConnections
  beforeRightToLeftConnections:(nullable NSNumber *)beforeRightToLeftConnections
       afterOverlappingPatches:(nullable NSNumber *)afterOverlappingPatches
      afterCrossingConnections:(nullable NSNumber *)afterCrossingConnections
   afterRightToLeftConnections:(nullable NSNumber *)afterRightToLeftConnections;

// Patch replacement/modification events
- (void)logMovedPatchesToMakeRoom;
- (void)logDragOverConnectionInsertion;
- (void)logPatchReplacedWithPatchFromLibrary:(NSString *)patchReplaceFrom
                              patchReplaceTo:(NSString *)patchReplaceTo
               patchReplaceBrokenConnections:(BOOL)brokeAnyConnections
                            patchReplaceType:(NSString *)patchReplaceType;
- (void)logPatchReplacedWithVariant:(NSString *)patchReplaceFrom
                     patchReplaceTo:(NSString *)patchReplaceTo
      patchReplaceBrokenConnections:(BOOL)brokeAnyConnections
                   patchReplaceType:(NSString *)patchReplaceType;
- (void)logChangedPatchScope:(NSString *)scope prototype:(NSString *)prototype;

// Layout events
- (void)logLayoutSizeGrow:(NSNumber *)portId;
- (void)logLayoutSizePercentage:(NSNumber *)portId;
- (void)logLayoutSizeFixed:(NSNumber *)portId;
- (void)logLayoutSizeAuto:(NSNumber *)portId;

// Asset manager events
- (void)logOpenedAssetManager:(NSString *)assetManagerSource startingFileSize:(NSNumber *)startingFileSize;
- (void)logOpenedAssetManagerQuickLook:(NSNumber *)assetManagerQuickLookCount;
- (void)logReplaceAsset:(NSNumber *)replaceAssetType
         replaceAssetNewSize:(NSNumber *)replaceAssetNewSize
  replaceAssetSizeDifference:(NSNumber *)replaceAssetSizeDifference
     replaceAssetInitialSize:(NSNumber *)replaceAssetInitialSize;

// Layer Search events
- (void)logSearchWithFilter:(NSString *)filter
                  andString:(BOOL)stringPresent
         andNumberOfResults:(NSNumber *)resultsCount;
- (void)logLayerCountBeforeSearch:(NSUInteger)countBefore andCountAfter:(NSUInteger)countAfter;
- (void)logActionTakenFromLayerSearch:(NSString *)action;

// Patch graph Search events
- (void)logEnteredPatchGraphSearchWithEntrypoint:(DEPatchGraphSearchEntryPoint)entrypoint;
- (void)logExitedPatchGraphSearch;
- (void)logCycledThroughPatchGraphSearchResult:(NSString *)searchResult;

// Component Store events
- (void)logOpenedComponentStore;
- (void)logComponentPublishingClosedAtStep:(NSString *)step;
- (void)logComponentPublishingOpened;
- (void)logComponentPublishingWizardDidPublishLocally:(BOOL)uploadedLocally
                                    didPublishToStore:(BOOL)publishedToStore
                                    libraryIdentifier:(NSString *)libraryIdentifier;
- (void)logComponentPublishingWizardDidFailOperationWithClassName:(NSString *)operationClassName
                                       didAttemptToPublishLocally:(BOOL)uploadedLocally
                                       didAttemptToPublishToStore:(BOOL)publishedToStore
                                                libraryIdentifier:(NSString *)libraryIdentifier;
- (void)logComponentStoreWifiToastAction:(NSString *)action;

// Preferences
- (void)logPreferenceSnapshot:(NSDictionary<NSString *, NSString *> *)preferenceSnapshot;

// copy/paste events
- (void)logCopyWithEventData:(NSDictionary<NSString *, id> *)copyData;
- (void)logPasteWithEventData:(NSDictionary<NSString *, id> *)pasteData withEventSource:(NSString *)source;
- (void)logPasteFromFigmaPreparedWithDuration:(nullable NSNumber *)duration
                               numberOfLayers:(nullable NSNumber *)layerCount
                               numberOfImages:(nullable NSNumber *)imageCount
                                         tool:(nullable NSString *)tool;

#pragma mark - AI JS Code Generation Events

- (void)logJSEditorOpened:(NSString *)documentId
       previousDocumentId:(nullable NSString *)previousDocumentId
           pixelcloudCode:(nullable NSString *)pixelcloudCode
          patchIdentifier:(DEIdentifier)patchIdentifier
                    state:(NSString *)state
           originalPrompt:(nullable NSString *)originalPrompt
              promptEdits:(nullable NSArray<NSString *> *)promptEdits;

- (void)logJSEditorClosed:(NSString *)documentId
       previousDocumentId:(nullable NSString *)previousDocumentId
           pixelcloudCode:(nullable NSString *)pixelcloudCode
          patchIdentifier:(DEIdentifier)patchIdentifier
                    state:(NSString *)state
           originalPrompt:(nullable NSString *)originalPrompt
              promptEdits:(nullable NSArray<NSString *> *)promptEdits;

- (void)logJSCodeEditorExpanded:(NSString *)documentId
             previousDocumentId:(nullable NSString *)previousDocumentId
                 pixelcloudCode:(nullable NSString *)pixelcloudCode
                patchIdentifier:(DEIdentifier)patchIdentifier;

- (void)logJSCodeEditorCollapsed:(NSString *)documentId
              previousDocumentId:(nullable NSString *)previousDocumentId
                  pixelcloudCode:(nullable NSString *)pixelcloudCode
                 patchIdentifier:(DEIdentifier)patchIdentifier;

- (void)logJSCodeEditorRequestCancelled:(NSString *)documentId
                     previousDocumentId:(nullable NSString *)previousDocumentId
                         pixelcloudCode:(nullable NSString *)pixelcloudCode
                            requestType:(NSString *)type
                        patchIdentifier:(DEIdentifier)patchIdentifier;

- (void)logJSCodeEditorRequestPrompt:(NSString *)documentId
                  previousDocumentId:(nullable NSString *)previousDocumentId
                      pixelcloudCode:(nullable NSString *)pixelcloudCode
                     patchIdentifier:(DEIdentifier)patchIdentifier
                      originalPrompt:(nullable NSString *)originalPrompt
                         promptEdits:(nullable NSArray<NSString *> *)promptEdits;

- (void)logJSCodeEditorRequestPromptEdit:(NSString *)documentId
                      previousDocumentId:(nullable NSString *)previousDocumentId
                          pixelcloudCode:(nullable NSString *)pixelcloudCode
                         patchIdentifier:(DEIdentifier)patchIdentifier
                          originalPrompt:(nullable NSString *)originalPrompt
                             promptEdits:(nullable NSArray<NSString *> *)promptEdits;

- (void)logJSCodeEditorRequestPromptRefresh:(NSString *)documentId
                         previousDocumentId:(nullable NSString *)previousDocumentId
                             pixelcloudCode:(nullable NSString *)pixelcloudCode
                            patchIdentifier:(DEIdentifier)patchIdentifier
                             originalPrompt:(nullable NSString *)originalPrompt
                                promptEdits:(nullable NSArray<NSString *> *)promptEdits;

- (void)logJSCodeEditorRequestFinished:(NSString *)documentId
                    previousDocumentId:(nullable NSString *)previousDocumentId
                        pixelcloudCode:(nullable NSString *)pixelcloudCode
                       patchIdentifier:(DEIdentifier)patchIdentifier
                        originalPrompt:(nullable NSString *)originalPrompt
                           promptEdits:(nullable NSArray<NSString *> *)promptEdits
                          codeResponse:(nullable NSString *)codeResponse
                         responseError:(nullable NSString *)responseError
                           requestType:(NSString *)type;

#pragma mark - AI Search

#pragma mark-- AI Access

@end

NS_ASSUME_NONNULL_END
