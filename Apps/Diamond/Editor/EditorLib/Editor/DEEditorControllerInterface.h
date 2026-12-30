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

#import <EditorLib/DECanvasAlignmentOperations.h>
#import <EditorLib/DEComponentNameDialogController.h>
#import <EditorLib/DEConnectionsOverlaySurface.h>
#import <EditorLib/DEEditorConnectionManager.h>
#import <EditorLib/DEEditorControllerToolbarInterface.h>
#import <EditorLib/DEEditorFeatureBindings.h>
#import <EditorLib/DEEditorFeatureDebug.h>
#import <EditorLib/DEEditorFeaturePlugins.h>
#import <EditorLib/DEEditorFeatureVariables.h>
#import <EditorLib/DEEditorSplitState.h>
#import <EditorLib/DEPatchInsertionSource.h>
#import <EditorLib/DERendererInspector+Utils.h>
#import <EditorLib/DEViewerWindowInfoProvider.h>
#import <EditorUtils/DEDrawingToolReceiverProtocol.h>
#import <EditorUtils/DEEditorDefines.h>
#import <EditorUtils/DEPatchInsertionInterface.h>
#import <Model/DEIdentifier.h>
#import <Model/DEMutationSource.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEResourceSource.h>
#import <Model/DEResourceType.h>
#import <Model/DEValueType.h>

NS_ASSUME_NONNULL_BEGIN

@protocol DECanvasInterface;
@class DEAnalyticsWithPatchStatistics;
@class DEDeviceInfo;
@class DEDocumentEditorState;
@class DEEditor;
@class DEEditorStatusHostView;
@class DEInsertionModel;
@class DEJavascriptPatchRequestManager;
@class DEShaderPatchRequestManager;
@class DEModelController;
@class DEPatchInstance;
@class DEPatchModel;
@class DEPortModel;
@class DEProspectiveResource;
@class DEResourceInfo;
@class DESemaphoreWriter;
@class DEValue;
@class DEValueFormatter;
@class DRImage;
@class DRRenderer;

typedef NS_ENUM(NSUInteger, DEUpgradeEntrypoint);

/// How an agent overrides pausing a prototype while its document is in the background.
typedef NS_ENUM(NSUInteger, DEPrototypePauseOverride) {
  /// Pause background documents and recording decide.
  DEPrototypePauseOverrideNone,
  /// Keeps running in the background.
  DEPrototypePauseOverrideRunning,
  /// Paused until resumed or the user returns to the document.
  DEPrototypePauseOverridePaused,
};

typedef NSMutableDictionary<NSString *, NSArray<NSString *> *> DETypeToFilePathsMutableMap;
typedef NSDictionary<NSString *, NSArray<NSString *> *> DETypeToFilePathsMap;

// TODO: Remove in favor of ModelController transactions
static NSString *const DEEditorSurfaceDispatcherStoppedUpdatesNotification = @"DEEditorSurfaceDispatcherStoppedUpdates";
static NSString *const DEEditorSurfaceDispatcherSurfaceTypesKey = @"DEEditorSurfaceDispatcherSurfaceTypes";
static NSString *const DEEditorSurfaceDispatcherResumedUpdatesNotificaton = @"DEEditorSurfaceDispatcherResumedUpdates";

@protocol DEEditorControllerInterface <DEComponentNameDialogDelegate,
                                       DEDrawingToolReceiverProtocol,
                                       DEEditorControllerToolbarInterface,
                                       DEEditorFeatureBindings,
                                       DEEditorFeatureDebug,
                                       DEEditorFeaturePlugins,
                                       DEEditorFeatureVariables,
                                       DEPatchInsertionInterface,
                                       DEViewerWindowInfoProvider,
                                       NSObject>

- (nullable NSString *)documentTitle;

/// May be unavailable after the document is released.
- (nullable NSString *)documentIdentifier;

- (nullable NSURL *)documentFileURL;

/// Returns NO for a missing URL. Pass NULL if the underlying file error is not needed.
- (BOOL)updatePreviewVideoURL:(nullable NSURL *)previewVideoURL error:(NSError *_Nullable *_Nullable)error;

- (nullable NSString *)previousDocumentIdentifier;

- (nullable NSString *)pixelcloudShortCode;

- (DEDocumentEditorState *)documentEditorState;

- (void)dismissPopovers;

- (void)showUpgradeSheet:(DEUpgradeEntrypoint)entrypoint;

// TODO: Remove in favor of ModelController transactions
- (void)stopUpdatesForSurfaces:(nullable NSSet<NSNumber *> *)surfaceTypes
                 portsToIgnore:(nullable NSSet<NSNumber *> *)portsToIgnore;
// TODO: Remove in favor of ModelController transactions
- (void)resumeUpdatesToSurfaces;

/**
 Allows surfaces access to the overlay connections surface.

 @return The overlay surface, where connections can be displayed above everything in the editor.
 */
/// Unavailable before the editor window has been loaded.
- (nullable DEConnectionsOverlaySurface *)overlayConnectionsSurface;

@property (nullable, nonatomic, readonly) DEAnalyticsWithPatchStatistics *analyticsWithPatchStatistics;

// Requests are cancelled and their managers are cleared when the document closes.
@property (nullable, nonatomic, readonly) DEJavascriptPatchRequestManager *javascriptPatchRequestManager;
@property (nullable, nonatomic, readonly) DEShaderPatchRequestManager *shaderPatchRequestManager;

#pragma mark - Values
@property (nonatomic, readonly, strong) DEValueFormatter *valueFormatter;
// These methods will get forwarded to our current value applicator
- (void)setValue:(DEValue *)value forPort:(DEIdentifier)port;
- (void)setValue:(DEValue *)value component:(NSUInteger)component forPort:(DEIdentifier)port;
- (void)setValue:(DEValue *)value forPort:(DEIdentifier)port onRange:(NSRange)range;

/// Reads a port value if one is available. Without a patch, patch-specific context is unavailable.
- (nullable DEValue *)valueForPort:(DEPortModel *)port ofPatch:(nullable DEPatchInstance *)patch;
- (nullable DEValue *)valueForPort:(DEPortModel *)port ofPatch:(DEPatchInstance *)patch component:(NSUInteger)component;

- (void)setAnchorPoint:(DEValue *)value
             forPortID:(DEIdentifier)portID
             onLayerID:(DEIdentifier)layerID
        updatePosition:(BOOL)shouldUpdatePosition;
- (void)setSizeValues:(NSDictionary<NSNumber *, DEValue *> *)values component:(NSUInteger)component;
- (void)setSmartLayout:(BOOL)enabled onGroupLayer:(DEPatchInstance *)groupLayer;

#pragma mark - Viewer

// For updating resizable windows or when changing device orientation.
- (void)updateViewerScreenSize:(CGSize)viewerScreenSize;
- (void)updateViewerDeviceOrientation:(NSNumber *)viewerDeviceOrientation;
- (void)updateViewerInterfaceOrientation:(NSNumber *)viewerInterfaceOrientation;
- (void)updateViewerDefaultInterfaceOrientation:(NSNumber *)viewerDefaultInterfaceOrientation;

// Calling this causes the floating viewer (if docked) to reposition based on updated bounds
- (void)invalidateFloatingViewerContainerBounds;

// Inserts a device orientation patch so that rotation can be enabled.
- (void)updateCompositionToEnableDeviceRotation;

// Refreshes the viewer - useful after programmatic changes like Copilot operations
- (void)refreshViewer;

/// Whether the Viewer is paused, in the background or by an agent.
@property (nonatomic, readonly) BOOL viewerPaused;

@property (nonatomic, readonly) DEPrototypePauseOverride prototypePauseOverride;

/// If supplied, `completion` runs on the main queue once the engine applied the override.
- (void)overridePrototypePausing:(DEPrototypePauseOverride)pauseOverride
                      completion:(nullable dispatch_block_t)completion;

@property (nonatomic, readonly, strong) DEDeviceInfo *device;

/// Picks a simulated device, and optionally one of its colors, as the device picker does (one undo step).
- (void)pickSimulatedDevice:(DEDeviceInfo *)device color:(nullable NSString *)color;

// Exposes screenScale where we cannot access device due to swift/Objc++ incompatiblity.
- (CGFloat)deviceScreenScale;

#pragma mark - Layer Hierarchy

// Insertion of layer properties (interactions, outputs etc)
- (BOOL)canInsertLayersInPatch:(DEPatchModel *)patch;
- (void)insertFromLibrary:(DEPatchLibraryMain *)main
                    source:(DEPatchInsertionSource)source
  analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields;
- (void)replaceWithMainFromLibrary:(DEPatchLibraryMain *)main
                            source:(DEPatchInsertionSource)source
          analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields;

// This can be triggered from other surfaces but needs to know where to present the popover
- (void)showPatchInfo;

// Layer visibility
- (void)toggleLockedLayer:(DEIdentifier)layerIdentifier;

// Will propogate to both canvas and viewer
- (void)setHoveredLayer:(DEIdentifier)hoveredLayer;

#pragma mark - Canvas

// Provides access to canvas information and helpers when the canvas is enabled.
- (nullable id<DECanvasInterface>)canvasInterface;

// Alignments
- (void)alignLayersWithAlignmentOperation:(DECanvasAlignmentOperation)operation;

// Get the size of the artboard, if the id is not an artboard or doesn't exist, return zero size.
- (CGSize)artboardSizeFromIdentifier:(DEIdentifier)artboardId;

/// Determines the Canvas State a set of layers belong to
- (DEIdentifier)canvasStateForLayers:(NSArray<NSNumber *> *)patchIdentifiers;

#pragma mark - Editor Focus

// Focus the Canvas/Layers
- (void)focusFirstArtboardIfNoPatchesSelected;

// Return YES if the patch CAN be renamed.
- (BOOL)canPatchBeRenamed:(DEIdentifier)patchIdentifier;

// Shows the patch graph.
- (void)showPatchEditor;

// Shows canvas.
- (void)showCanvas;

// Shows both patch editor and canvas.
- (void)showPatchEditorAndCanvas;

// Show patch editor in split screen if it's not already visible.
- (void)showPatchEditorIfNeeded;

/// Pass nil to search without a layer filter.
- (void)openPatchGraphSearchWithLayer:(nullable DEPatchInstance *)layer;

#pragma mark - Undo/Redo

// Programatically allow Studio to undo/redo
- (void)undo;
- (void)redo;

- (void)beginUndoGroupingWithIdentifier:(NSString *)groupIdentifier;
- (void)endUndoGroupingWithIdentifier:(NSString *)groupIdentifier;

#pragma mark - Renderer Bridge

- (nullable DERendererInspector *)rendererInspector;

- (nullable DRRenderer *)viewerRenderer;

#pragma mark - Patch Manipulation

// We take in the current state to allow us to copy the values from that state, applying any animations
// Otherwise our layer would jump or change when option dragging
- (BOOL)duplicatePatches:(NSArray<NSNumber *> *)patches;

// These may be cleared during document teardown.
@property (nullable, nonatomic, readonly) DEEditor *editor;
@property (nullable, nonatomic, readonly, weak) DEModelController *modelController;

/// Unavailable if there is no current container to edit.
@property (nullable, nonatomic, readonly) DEInsertionModel *currentContainerInsertionModel;

/**
 This can be called to reload this canvas state as part of the current container.
 If this is the selected state (by identifier) then surfaces will be notified of this change

 @param canvasState The updated canvas state - the updated state should have already been inserted via an insertion model
 */
- (void)canvasStateDidUpdate:(DECanvasStateModel *)canvasState;

// Can be used to open the patch picker programatically. Uses the current editor focus as the patch picker context
- (void)presentPatchPickerForCurrentFocus;

// Patch info popover for instance
- (void)showPatchInfoPopoverForPatchInstance:(DEPatchInstance *)instance
                                    fromView:(NSView *)view
                        showHiddenProperties:(BOOL)showHiddenProperties
                                        rect:(CGRect)rect
                               preferredEdge:(NSRectEdge)edge;

- (void)showPatchEditorPopoverForPatchInstance:(DEPatchInstance *)instance
                                      fromView:(NSView *)view
                          showHiddenProperties:(BOOL)showHiddenProperties
                                          rect:(CGRect)rect
                                 preferredEdge:(NSRectEdge)edge;

// Patch info popover for component
- (void)showPatchInfoPopoverForComponent:(DEComponent *)component
                                fromView:(NSView *)view
                    showHiddenProperties:(BOOL)showHiddenProperties
                                    rect:(CGRect)rect
                           preferredEdge:(NSRectEdge)edge;

// This will close either the editor or the patch info
- (void)dismissPatchInfoPopover;

/// `completion`, if supplied, receives nil when cancelled or when there is no window for the sheet.
- (void)showMediaPickerForType:(DEResourceType)type
                        window:(nullable NSWindow *)window
                    completion:(void (^_Nullable)(NSURL *_Nullable pickedURL))completion;

- (BOOL)canEnterPatchGroupInstance:(DEPatchInstance *)patch;
- (BOOL)canEnterPatchGroupContainer:(DEPatchContainer *)patch;
- (BOOL)canUnlinkPatch:(DEPatchInstance *)patch;
- (BOOL)canRelinkPatch:(DEPatchInstance *)patch;
- (BOOL)canInsertLayersInCurrentContainer;
- (BOOL)currentContainerIsRoot;
- (void)editMainComponentInstanceAndCenterInCanvas:(DEPatchInstance *)patch;
- (void)editMainComponentAndCenterInCanvas:(DEPatchContainer *)patch;
- (void)inspectComponentInstanceAndCenterInCanvas:(DEPatchInstance *)patch;
- (void)exitComponent;
- (BOOL)canEditCurrentContainer;

// The default implementation of this will delete any selected patches (layer or normal) as well as any patches marked as deleteWith
- (void)deleteSelection;

- (BOOL)duplicateSelection;

- (void)createComponent:(nullable id)sender;
- (void)detachComponent:(nullable id)sender;

- (void)deleteMainComponents:(NSSet<DEComponent *> *)components
            withConfirmation:(BOOL)withConfirmation
       withConfirmationBlock:(nullable dispatch_block_t)onConfirm
            priorityRenderer:(nullable DRRenderer *)priorityRenderer;

- (BOOL)hasAssociatedPatchesWithLayer:(DEPatchInstance *)layer;

#pragma mark - Connections

@property (nonatomic, readonly, strong) DEEditorConnectionManager *connectionManager;

- (void)showBrokenConnectionsAlert:(DEPatchType)patchType;

#pragma mark Copy Paste

- (void)pasteFromPasteboard:(NSPasteboard *)p
                   position:(const CGPoint)position
                usePosition:(const BOOL)usePosition
     insertInsideIfPossible:(const BOOL)insertInsideIfPossible;
- (void)pasteAlternateFromPasteboard:(NSPasteboard *)p position:(CGPoint)position usePosition:(BOOL)usePosition;

// Returns a semaphore writer with all the information needed to export semaphore.
- (void)semaphoreWriter:(void (^)(DESemaphoreWriter *writer))callback;

#pragma mark - Resources
- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
                         type:(DEValueType)type
      asLayerWithContentPoint:(CGPoint)contentPoint;

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
                         type:(DEValueType)type
      asLayerWithContentPoint:(CGPoint)contentPoint
               mutationSource:(DEMutationSource)mutationSource;

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
                         type:(DEValueType)type
      asLayerWithContentPoint:(CGPoint)contentPoint
        parentLayerIdentifier:(DEIdentifier)parentLayerIdentifier
                   childIndex:(NSUInteger)childIndex
               mutationSource:(DEMutationSource)mutationSource;

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
               resourceSource:(DEResourceSource)source
          asPatchAtGraphPoint:(CGPoint)graphPoint;

- (void)addResourcesFromFiles:(DETypeToFilePathsMap *)filePathsForTypes asLoopPatchAtGraphPoint:(CGPoint)graphPoint;

/// An unresolved resource can have no info or value.
- (void)resolveProspectiveResource:(DEProspectiveResource *)resource
                        completion:(void (^)(DEResourceInfo *_Nullable info, DEValue *_Nullable value))completion;

- (NSArray *)validPastedDataContentTypes;
- (void)updateResource:(nullable DEProspectiveResource *)resource ports:(NSArray<NSNumber *> *)portIdentifiers;
- (void)updateResourceWithData:(NSData *)data
                          type:(NSString *)type
                      fileName:(NSString *)fileName
                         ports:(NSArray<NSNumber *> *)portIdentifiers
            sourceResourceInfo:(nullable DEResourceInfo *)sourceResourceInfo;
- (void)updateResourceBySelectingMediaOfType:(DEResourceType)type ports:(NSArray<NSNumber *> *)portIdentifiers;

#pragma mark - Helper Functions
// This allows us to ensure the editor window becomes key again if a user performs a shortcut while the floating viewer window is key
- (void)ensureEditorWindowIsKey;

- (nullable NSWindow *)mainEditorWindow;

- (void)cleanUpPatchGraph:(nullable id)sender;

#pragma mark - Patch Library

- (void)addComponentToLibrary:(NSString *)componentPrototype;
- (void)addComponentToOtherLibrary:(NSString *)componentPrototype;
- (BOOL)canAddComponentToLibrary:(NSString *)componentPrototype;
- (NSString *)titleForAddComponentToLibrary:(DEPatchInstance *)patch;
- (NSString *)titleForAddComponentContainerToLibrary:(DEComponent *)patch;
- (NSString *)titleForUnlinkComponent:(DEPatchInstance *)patch;
- (NSString *)titleForRelinkComponent:(DEPatchInstance *)patch;
- (IBAction)unlinkPatchInstance:(DEPatchInstance *)patchInstance;
- (IBAction)relinkPatchWithModel:(DEPatchInstance *)patchModel;
- (void)convertLayerToImage:(DEPatchInstance *)patchModel;
- (void)revertRasterizedImageToLayers:(DEPatchInstance *)patchModel;
- (BOOL)canConvertLayerToImage:(DEPatchInstance *)patchModel;
- (void)resetToDefaults:(DEPatchInstance *)patch;

#pragma mark - Image Export

/**
 Returns an Image from the selected layer using the active renderer.

 @param layer Identifier of the layer.
 @param scale use 2.0 for retina.
 @return The generated image, or nil if the layer cannot be rendered.
 */
- (nullable DRImage *)imageFromLayer:(DEIdentifier)layer scale:(CGFloat)scale canvasStateID:(DEIdentifier)canvasStateID;

#pragma mark - Sharing

/**
 Gets an array of tags that should be used when sharing this document to sources like PX. The tags may be different
 based on the document setup

 @return An array of string tags used to identify document features and traits
 */
- (NSArray<NSString *> *)tagsForSharing;

/// On success the callback gets a zip URL; on failure it gets an error and no URL.
- (void)zipDocumentWithCallback:(void (^)(NSURL *_Nullable zipURL, NSError *_Nullable zipError))callback;

#pragma mark - Inspector

- (void)portsDidBeginUpdateOnInspector:(NSArray<DEPortModel *> *)ports;
- (void)portsDidEndUpdateOnInspector:(NSArray<DEPortModel *> *)ports;

#pragma mark - Editor Status

- (void)showEditorStatus:(DEEditorStatusHostView *)editorStatus;
- (void)hideEditorStatus:(nullable DEEditorStatusHostView *)editorStatus;

#pragma mark - Split state

@property (nonatomic, readonly, assign) DEEditorSplitState splitState;

@end

NS_ASSUME_NONNULL_END
