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

#import <unordered_set>

#import <Foundation/Foundation.h>

#import <EditorLib/DEPortValuesManager.h>
#import <EditorModel/DEComponentConflictBehavior.h>
#import <Model/DEGlobalBroadcasterToReceiversState.h>
#import <Model/DEIdentifier.h>
#import <Model/DEMainLookup.h>
#import <Model/DEModelObserver.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPatchModel.h>
#import <Model/DEWirelessReceiver.h>
#import <Model/DIdentifierMutableDictionary.h>
#import <Utils/DDefines.h>

@class DECommentMembership;
@class DEPatchViewLayout;
@class DECompactIdentifierRegistry;
@class DEComponentAndValues;
@class DEComponentPublishingSystemInfoModel;
@class DEComposition;
@class DECompositionChangeLog;
@class DEConnectionModel;
@class DEDeviceInfo;
@class DEEditor;
@class DEEditorFocus;
@class DEEngineBridge;
@class DEExternalComponent;
@class DEFileMetadata;
@class DEInsertionModel;
@class DELogHistory;
@class DELogMessage;
@class DEPatchContainer;
@class DEPatchInstance;
@class DEPatchLibrary;
@class DEPatchPrototypeNameLookup;
@class DEPatchTypeVarianceManager;
@class DEProspectiveResource;
@class DEResourceManager;
@class DEStyleLibrary;
@class DEUndoManager;
@class DEValue;
@class DRRenderer;

NS_ASSUME_NONNULL_BEGIN

extern NSString *const DEModelControllerErrorDomain;

typedef NS_ENUM(NSUInteger, DEModelControllerErrorCode) {
  DEModelControllerErrorCodeUnknown = 0,

  /// It's not allowed to mutate directly an instance of a component.
  DEModelControllerErrorCodeInvalidInstanceMutation,

  /// If the patch container on the insertion model doesn't exist.
  DEModelControllerErrorCodeNonExistentContainer,

  /// When the Insertion model doesn't produce any changes.
  DEModelControllerErrorCodeNoOpInsertionModel,

  /// If the produced output has validation errors, such as repeated identifiers, etc.
  DEModelControllerErrorCodeNotValidInsertionModel,

  /// The insertion model was trying to insert new component mains that already exist in the composition
  /// but they are not equal. This error is recoverable by asking the user for an option other than "Fail"
  /// and setting it in InsertionModel.componentConflictBehavior and resubmitting the Insertion Model.
  /// @see DEComponentConflictBehavior
  DEModelControllerErrorCodeConflictingComponentsInInsertionModel,

  /// The insertion model was cancelled by the user
  DEModelControllerErrorCodeCancelledByTheUser,
};

@protocol DEModelControllerBindingDataSource <DEPortValuesManagerDataSource>
@end

@protocol DEModelControllerDelegate;

/// Where a log message's path leads in the document.
D_FINAL_CLASS
@interface DELogPatchLocation : NSObject
D_INIT_AND_NEW_UNAVAILABLE
- (instancetype)initWithPatch:(DEPatchInstance *)patch
                    container:(DEPatchContainer *)container
                     fromRoot:(BOOL)fromRoot NS_DESIGNATED_INITIALIZER;
@property (nonatomic, readonly, strong) DEPatchInstance *patch;
@property (nonatomic, readonly, strong) DEPatchContainer *container;
/// Whether the path starts at the root, entering component instances on the way, rather than inside a main component
/// on the canvas.
@property (nonatomic, readonly, assign) BOOL fromRoot;
@end

@interface DEModelController : NSObject {
  DEPortValuesManager *_portValuesManager;
}

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithEngineBridge:(DEEngineBridge *)engineBridge
                         undoManager:(DEUndoManager *)undoManager
                       initialDevice:(nullable DEDeviceInfo *)device
                     resourceManager:(DEResourceManager *)resourceManager
                        patchLibrary:(DEPatchLibrary *)patchLibrary NS_DESIGNATED_INITIALIZER;

- (void)loadFromComposition:(DEComposition *)composition andValues:(NSDictionary<NSNumber *, DEValue *> *)values;

/// Calls completion on the main queue. Metadata is nil if loading fails.
- (void)loadFromSerializedRepresentation:(nullable NSDictionary<NSString *, id> *)serialized
                            documentType:(nullable NSString *)documentType
                             instanceKey:(int32_t)instanceKey
                          withCompletion:(void (^)(DEFileMetadata *_Nullable fileMetadata,
                                                   NSArray<NSError *> *_Nullable warnings,
                                                   NSError *_Nullable error))completion;

- (void)loadSystemInfoModel:(nullable DEComponentPublishingSystemInfoModel *)systemInfoModel
             withComponents:(nullable NSSet<NSNumber *> *)selectedComponentIdentifiers;

/// Nil until a composition is loaded successfully. Main thread only.
@property (nonatomic, readonly, nullable) DEComposition *composition;

/**
 Increases by one with every edit of the composition or of static port values, including undo and redo, so a client that
 read the document at a given revision can tell whether it is still current. An edit that changes both the composition
 and port values counts once, and the revision increases when the edit completes, after observers are notified. Values
 computed by the engine while the prototype runs do not change it. In memory only, it starts at 0 for every model
 controller. Main thread only.
 */
@property (nonatomic, readonly) uint64_t revision;

/// The most recent edits, the source of the revision.
@property (nonatomic, readonly) DECompositionChangeLog *changeLog;

/// Clears the componentSourceUUID on the composition so that we will generate one when this finishes loading.
- (void)clearComponentSourceUUIDForDuplication;

/// Generates a new or determines the correct componentSourceUUID to use for this composition, if empty.
- (void)generateOrDetermineComponentSourceUUIDIfEmpty;

/// Allows overriding the component source UUID for this document.
/// This should rarely be used, only when you need a document to manually become an existing system.
- (void)overrideComponentSourceUUID:(DComponentReferenceSourceUUID *)componentSourceUUID;

@property (nonatomic, readonly) DEPatchLibrary *patchLibrary;
@property (nonatomic, readonly) DEPatchTypeVarianceManager *typeVarianceManager;

@property (nonatomic, readonly) DEEngineBridge *engineBridge;

/**
 We need to forward some information to the port values manager about bindings so this protocol helps us expose via the model controller
 */
@property (nonatomic, weak, nullable) id<DEModelControllerBindingDataSource> bindingDataSource;

// Many model-related things actually depend on the UI state. One day it may make sense to have many editors and one modelController. In that
// case, we'd need to figure out a few different UI edge cases. Until then, DEModelController and DEEditor are in a 1:1 relationship.
@property (nonatomic, weak, nullable) DEEditor *editor;

@property (nonatomic, weak, nullable) id<DEModelControllerDelegate> delegate;

/// Nil before the composition is loaded. Pass nil focus to leave the selection unchanged.
- (nullable DEInsertionModel *)insertionModelForRootWithCurrentFocus:(nullable DEEditorFocus *)currentFocus;

/// Nil if there is no attached editor or the container is not in its current patch stack.
- (nullable DEInsertionModel *)insertionModelForContainer:(DEIdentifier)containerId
                                             currentFocus:(nullable DEEditorFocus *)currentFocus;

/**
 Call to process and insert an insertion model.

 Most params are just from insertionModel (we don't take parts of the insertionModel which are irrelevant for DEModelController, such as focus)
 @param priorityRenderer If present, the pipeline will be optimized to get to show the edit in this renderer, possibly discarding the previous frame to do so.
 @param error when present and if an error occurs such as a failed validation, it will be reported here.
 @return true if this was successfully applied
 */
- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
            priorityRenderer:(nullable DRRenderer *)priorityRenderer
                       error:(NSError *_Nullable *_Nullable)outError;

/**
 This is used when the user chooses to change the type of a global variable broadcaster and wants the change to propagate down to all of the broadcaster's associated receivers. We update each receiver and include the updated containers in the new composition.
 @param broadcasterToReceiverState The object which represents the state of all global broadcasters mapped to their associated variable receivers and global proxy ports.
 @param patchModel The global broadcaster whose type is being changed.
 @param newTypeInfo The correct type for all of the global variable receivers.
 @param newName The correct name for all of the global variable receivers.
 @param patchLibrary Needed to perform the type/name update.
 */
- (void)updateGlobalReceiversType:(DEGlobalBroadcasterToReceiversState *)broadcasterToReceiverState
               toMatchBroadcaster:(__kindof DEPatchInstance *)patchModel
                         withType:(DETypeInfo *)newTypeInfo
                          andName:(NSString *)newName
                     patchLibrary:(DEPatchLibrary *)patchLibrary;

/**
 This is used when a document component is exported to a library. We delete the main component from the document and update all instances to be instances
 of the new library main component.
 @param newMainComponentNormalized The newly-created library main component
 @param mainComponentToDelete The prototype of the document main component which will be deleted. Instances will become instances of the library component.
 */
- (void)deleteMainComponentByReplacingInstancesWithNewComponent:(DEExternalComponent *)newMainComponentNormalized
                                          mainComponentToDelete:(NSString *)mainComponentToDelete;

/// Nil if no initial or saved device was available. Assigning nil leaves the current device unchanged.
@property (nonatomic, strong, nullable) DEDeviceInfo *device;

/// Nil when no device color is selected.
@property (nonatomic, strong, nullable) NSString *deviceColor;

@property (atomic, readonly, strong) DEPortValuesManager *portValuesManager;

- (nullable DEComponentAndValues *)documentComponentAndValuesForPrototype:(NSString *)prototype;

- (id<DEMainLookup>)mainLookup;

@property (atomic, readonly, copy) NSDictionary<NSNumber *, DEValue *> *portValues;
@property (atomic, readonly, copy) DEStyleLibrary *styleLibrary;

// These may be read on any thread. They are immutable and protected by an atomic property.
// Nil until the corresponding execution result has been received.
@property (atomic, readonly, copy, nullable)
  NSArray<DEConnectionModel *> *backwardsEdges; // Connections that are detected as "delayed" or "backwards"
@property (atomic, readonly, copy, nullable) NSArray<NSNumber *> *errorPatches;
@property (atomic, readonly, copy, nullable) NSSet<NSNumber *> *loopedPorts;
@property (atomic, readonly, copy, nullable) NSDictionary<NSNumber *, NSArray<DEValue *> *> *fullLoopValues;
@property (atomic, readonly, copy, nullable) DIdentifierDictionary<NSNumber *> *evaluationTimes;

- (NSUInteger)patchLoopCount:(DEIdentifier)patchID;
- (NSUInteger)layerLoopCount:(DEIdentifier)patchID;

/// The document's recent log lines in order (patch logs, Viewer clicks and Origami's own messages) and the latest value of
/// each Watch log.
@property (nonatomic, readonly, strong) DELogHistory *logHistory;

/// Where a log message's path leads, walking component instances from the root or from a main component on the canvas,
/// or nil if the patch is gone.
- (nullable DELogPatchLocation *)locationOfPatchAtLogPath:(DEPatchIndexPathModel *)patchPath;

- (void)startCoalescingMutations;

- (void)triedToEditCurrentContainerThatCannotBeEdited;

@property (nonatomic, readonly, strong) DEResourceManager *resourceManager;

- (void)addModelObserver:(id<DEModelObserver>)obs;
- (void)removeModelObserver:(id<DEModelObserver>)obs;

- (void)invalidate;

/*
 Style systems are cached in the document when they are used. Running this will find cached ones
 that are no longer used and can be discarded. We should have already notified the styleLibrary
 of any newly-used style systems, but this method will also find those if there was a failure to
 notify earlier.
 */
- (void)ensureCorrectDesignSystemsAreCached;

/**
 Inserting a component onto itself or any of the ancestors would create a cycle.
 This method validates that a patch can be inserted inside a particular container.

 @param patch the proposed patch to be inserted.
 @param container the receiver of the patch, or nil if the current container is no longer available.
 @param pasted a boolean value to determine the origin of the caller.
 @param error if validation fails, will fill the error with appropriate information that can be forwarded to the UI.
 @return wether the validation passes of fails.
 */
- (BOOL)canInsertPatch:(DEPatchInstance *)patch
           inContainer:(nullable DEPatchContainer *)container
                pasted:(BOOL)pasted
                 error:(NSError *_Nullable *_Nullable)error;

/// Nil for ordinary documents that are not also systems.
@property (nonatomic, strong, nullable) DEComponentPublishingSystemInfoModel *systemInfoModel;

/**
 Update resource values on the provided ports.

 @param resource the prospective resource to update, or nil if it could not be created.
 @param portIdentifiers the array of port identifiers (as NSNumbers) where the value should be updated.
 @param completion receives the new resource identifier and name, or DEOpaqueInvalid and nil on failure.
 */
- (void)updateResource:(nullable DEProspectiveResource *)resource
                 ports:(NSArray<NSNumber *> *)portIdentifiers
            completion:(void (^)(DEIdentifier, NSString *_Nullable))completion;

/**
 Replace a resource by another updating the values on the provided ports and updating the media patches
 where that resource name is referrenced.

 @param resourceID the opaque for the Resource to be replaced.
 @param resourceURL the local URL where the Resource can be found.
 @param ports an array with the ports ids (as NSNumbers) where the value needs to be updated.
 @param patchesToRename an unordered set of patch identifiers that require a name update using the new resource.
 @param completion a block receiving a BOOL with success or failure and DEIdentifier for Analytics
 */
- (void)replaceResourceWithId:(DEIdentifier)resourceID
          withResourceFromURL:(NSURL *)resourceURL
                     forPorts:(NSArray<NSNumber *> *)ports
              patchesToRename:(std::unordered_set<DEIdentifier>)patchesToRename
                   completion:(void (^)(BOOL, DEIdentifier))completion;

- (DEPatchPrototypeNameLookup *)prototypeNameLookup;

#pragma mark - Compact Identifiers

/**
 Returns the registry of compact identifiers for the patches and ports inside the given root or component.
 Registries are immutable snapshots built lazily and cached until the container changes. Main thread only.
 */
- (DECompactIdentifierRegistry *)compactIdentifierRegistryForContainer:(DEPatchContainer *)container;

/**
 Same as compactIdentifierRegistryForContainer: looking the container up in the composition first and then in the
 editor's patch stack (e.g. dependencies of external components). Returns nil if the container is not found.
 */
- (nullable DECompactIdentifierRegistry *)compactIdentifierRegistryForContainerID:(DEIdentifier)containerID;

/**
 Returns the registry of compact identifiers (e.g. "r2d44b") for every resource referenced by a static port value since
 the document was loaded, including resources that are no longer referenced. It is an immutable snapshot, cached until a
 value references a new resource. Main thread only.
 */
- (DECompactIdentifierRegistry *)compactIdentifierRegistryForResources;

/**
 The resource registry as it was at an earlier revision: the resources known then, so the handles an agent read then.
 Not cached. Main thread only.
 */
- (DECompactIdentifierRegistry *)compactIdentifierRegistryForResourcesAtRevision:(uint64_t)revision;

#pragma mark - Containers

/**
 The static port values of the patches inside the given root or component: the document's values, or for an external
 component (and its dependencies) the values it was added with. Main thread only.
 */
- (NSDictionary<NSNumber *, DEValue *> *)staticPortValuesForContainer:(DEPatchContainer *)container;

/// Same as staticPortValuesForContainer: for any version of the document, such as one at an earlier revision.
+ (NSDictionary<NSNumber *, DEValue *> *)staticPortValuesForContainer:(DEPatchContainer *)container
                                                          composition:(DEComposition *)composition
                                                       documentValues:
                                                         (NSDictionary<NSNumber *, DEValue *> *)documentValues;

#pragma mark - Comments

/**
 Returns which comment each patch of the given root or component belongs to, as the patch editor lays it out
 (DEContainerPatchLayouts, DECommentMembership), whether or not the container is shown. Cached until the document
 changes. Returns nil until a composition is loaded. Main thread only.
 */
- (nullable DECommentMembership *)commentMembershipForContainer:(DEPatchContainer *)container;

/// The frames the patch editor gives the container's patches (DEContainerPatchLayouts, graph coordinates), whether or not the
/// container is shown: what commentMembershipForContainer: measures. Nil until loaded. Main thread only.
- (nullable DIdentifierDictionary<DEPatchViewLayout *> *)patchLayoutsForContainer:(DEPatchContainer *)container;

/// Same as commentMembershipForContainer: for any version of the document, such as one at an earlier revision. Not cached.
- (DECommentMembership *)commentMembershipForContainer:(DEPatchContainer *)container
                                           composition:(DEComposition *)composition
                                            portValues:(NSDictionary<NSNumber *, DEValue *> *)portValues;

#pragma mark - Undo

/**
 This is called to perform an undo. This is invoked by the DEUndoManager delegate (which is DEEditor).
 If composition is nil, then the undo just deals with port values.
 @return false if the undo was not applied (likely because the composition failed validation)
 */
- (BOOL)performUndoBackTo:(nullable DEComposition *)composition
          portValuesToAdd:(NSDictionary<NSNumber *, DEValue *> *)portValuesToAdd
       portValuesToRemove:(NSSet<NSNumber *> *)portValuesToRemove;

@property (nonatomic, readonly, strong) DEUndoManager *undoManager;

- (void)observedEvaluatorDidExecuteWithPortValues:(DIdentifierDictionary<DEValue *> *)enginePortValues
                                    removedValues:(NSArray<NSNumber *> *)removedValues
                                    loopedPortIDs:(NSSet<NSNumber *> *)engineLoopedPortIDs
                                   fullLoopValues:(DIdentifierDictionary<NSArray<DEValue *> *> *)engineFullLoopValues
                                  patchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
                                  layerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
                                     forContainer:(DEIdentifier)observedContainer
                                   backwardsEdges:(NSArray<DEConnectionModel *> *)engineBackwardsEdges
                                     errorPatches:(NSArray<NSNumber *> *)engineErrorPatches
                                      logMessages:(NSArray<DELogMessage *> *)logMessages
                                  evaluationTimes:(DIdentifierDictionary<NSNumber *> *)evaluationTimes
                                       completion:(void (^_Nullable)(void))completion;

@end

@protocol DEModelControllerDelegate <DEModelObserver>

/**
 Presents the given NSError to the user, modally, presenting the options in error.userInfo[NSLocalizedRecoveryOptionsErrorKey]

 It returns the index of the option selected by the user
 */
- (NSUInteger)presentRecoverableErrorModally:(NSError *)error;

- (void)modelController:(DEModelController *)modelController
  didFinishLoadingInitialComposition:(DEComposition *)composition;

@end

NS_ASSUME_NONNULL_END
