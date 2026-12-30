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

#import <Foundation/Foundation.h>

#import <Model/DEComponentUnlinkInfo.h>
#import <Model/DEIdentifier.h>
#import <Model/DEIdentifierMap.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Utils/DDefines.h>
#import <Utils/DPair.h>

@class DDocumentColors;
@class DEComposition;
@class DECompositionDiff;
@class DEEditorFocus;
@class DEExternalComponent;
@class DEEditorState;
@class DEInsertionModel;
@class DEModelController;
@class DEPastePatchInfo;
@class DEPatchBackStack;
@class DEPatchContainer;
@class DEPatchGraph;
@class DEPatchGraphSearchQuery;
@class DEPatchInstance;
@class DEPatchToImagesPerContainer;
@class DEPortBindingsState;
@class DEPortValuesManager;
@class DEUndoManager;
@class DEValue;
@class DEValueObservingRenderer;
@class DEWirelessBroadcastState;
@class DRDisplayLink;
@class DRRenderer;

@protocol DECanvasPropertyValuesInterface;
@protocol DEEditorDelegate;
@protocol DEEditorObserver;
@protocol DEPatchLayoutCoordinator;

NS_ASSUME_NONNULL_BEGIN

/**
 The DEEditor is meant to encapsulate enough viewModel state to be a testable editor. The goal is that eventually DEEditorViewController just has view
 bindings which call DEEditor methods most of the time.
 A lot of the logic lives inside other helper classes, such as DEModelController. The guidance for where logic should live:
 - If it is only about the DEComposition, then it should probably be in DEModelController.
 - If it relies on view state such as the editingContainerID, the editorFocus, patchBackStack, etc. then it should live in DEEditor.
 */

D_FINAL_CLASS
@interface DEEditor : NSObject

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithModelController:(DEModelController *)modelController NS_DESIGNATED_INITIALIZER;

// For some reason I cannot get this to be declared weak and nullable, so using a method.
- (DEModelController *)modelController;

@property (nonatomic, readonly, strong) DEUndoManager *undoManager;

/**
 This displayLink is used to observe values with each frame. It defaults to the global display link, but can be overridden
 in cases that the frame stepping needs to be controlled more (like in a testing environment).
 */
@property (nonatomic, strong) DRDisplayLink *displayLink;

#pragma mark - Focus and SelectedRenderer

@property (atomic, copy) DEEditorFocus *focus; // Prefer to set with  setFocus:andSelectedRenderer: if both are changing
@property (atomic, assign) DEIdentifier
  selectedRenderer; // Also known by the deprecated name canvasState. Prefer to set with  setFocus:andSelectedRenderer: if both are changing

/**
 Setting both at the same time ensures that observers get one notification, which helps them update more efficiently.
 Really, editorFocus and selectedRenderer should probably be combined...
 */
- (void)setFocus:(DEEditorFocus *)focus andSelectedRenderer:(DEIdentifier)selectedRenderer;

/**
 Determines the reference layer for insertion and finds the parent (if any) to determine if is a sublayer container.
 */
- (BOOL)isReferenceLayerInsideASublayerContainer;

#pragma mark - Current Container

/**
 This is a convenience for getting / setting the currentContainer without worrying about observing an instance.
 */
@property (nonatomic, assign) DEIdentifier currentContainerID;

/**
 Searches DEComposition for the container corresponding to currentContainerID. This is just a convenience,
 not a source-of-truth.
 */
@property (nullable, nonatomic, readonly) DEPatchContainer *currentContainer;

/**
 Returns an instance ID if currentContainerID is a main component and we are observing an instance of it.
 Returns DEIdentifierInvalid if currentContainerID is root or if we are observing a main component's default values.
 */
@property (nullable, nonatomic, readonly, strong) DEPatchIndexPathModel *instanceToObserveValuesOf;

@property (nullable, nonatomic, readonly, strong) DEValueObservingRenderer *valueObservingRenderer;

@property (nonatomic, assign) BOOL valueObservingPaused;

/**
 Method to enter either a main component or get back to root by passing the selected patch selected in Canvas.
 This does not keep the current patch back stack. Instead, it will discard all of them so that the patch back
 stack is root -> this new main component
 */
- (void)selectAndEnterContainer:(DEPatchContainer *)container
                      withFocus:(DEEditorFocus *)focus
               selectedRenderer:(DEIdentifier)selectedRenderer;

- (void)editMainComponentAndPushOnStack:(DEPatchContainer *)mainComponent
                      observingInstance:(DEIdentifier)observingInstance;

/**
 Shows `patches` of `container` to the user: selects them (patches and layers, in any mix) and frames them. Enters the
 container through the component instances of `instancePath`, from the root, so the editor shows that instance's values;
 with no path it opens the root or the main component (default values). The part of the current back stack that matches
 the path is kept. The keyboard goes to the patch editor when any of `patches` is not a layer, else to the layer list.

 A loop index other than 0 needs the instance's loop count, which the engine reports only for the container being shown.
 When it is not known, navigation stops in the container that holds that instance and this returns the instance; showing
 the same path again after the engine has evaluated finishes the navigation. Returns DEIdentifierInvalid when the whole
 path was entered and `patches` were selected.
 */
- (DEIdentifier)showPatches:(NSArray<NSNumber *> *)patches
                inContainer:(DEPatchContainer *)container
               instancePath:(nullable DEPatchIndexPathModel *)instancePath;

/**
Adds to a collection of DEExternalContainer when we enter a container. Similar to a DEPatchBackStack, but for DEExternalContainer's.
 */
- (void)didEnterPatch:(DEIdentifier)patch externalComponent:(DEExternalComponent *)externalComponent;

/**
Finds an external component for a prototype, using a collection of the external component containers the user has entered.

@param prototype is a patch identifier to look for.
@return a external component.
*/
- (nullable DEExternalComponent *)findExternalComponentInCurrentPatchStackWithPrototype:(NSString *)prototype;

/**
 Finds an container for a ID. First uses the composition, then checks our back stack of components.

 @param identifier is a patch container to look for.
 @return a patch container.
 */
- (nullable DEPatchContainer *)findContainerInCurrentPatchStackWithID:(DEIdentifier)identifier;

- (NSArray<DEComponentUnlinkInfo *> *)getItemsToUnlink;

/// This generally shouldn't be used directly and instead if you are in an editor surface you can use -[self canEditCurrentContainer] directly.
/// This property only checks the model, but there are cases where editing is prevented due to UI actions as well
- (BOOL)canEditModelInCurrentContainer;

- (void)popCurrentContainerToIdentifier:(DEIdentifier)identifier;

- (BOOL)canExitCurrentContainerGroup;

- (void)exitComponent;

@property (nonatomic, readonly) DEPatchBackStack *patchBackStack;

- (void)countPatchesAndLayersForIds:(NSArray<NSNumber *> *)patches
                     numberOfLayers:(NSUInteger *)numberOfLayers
                    numberOfPatches:(NSUInteger *)numberOfPatches;
- (void)countPatchesAndLayersForInstances:(NSArray<DEPatchInstance *> *)patches
                           numberOfLayers:(NSUInteger *)numberOfLayers
                          numberOfPatches:(NSUInteger *)numberOfPatches;

/// This operation does not modify any state, it only queries if the desired port change can be done as specified.
/// For example: A variant patch with 4 inputs that wants to be reduced to 2, but this patch might return 3 because that's either the minimum ports the patch needs to work or because there's a connection in the port #3
/// - Parameters:
/// - instance: The Patch that would be changing its port count.
/// - desiredPorts: the number of ports we want to update the patch to.
- (NSInteger)allowedPortCountChangeOnPatch:(DEPatchInstance *)instance desiredPortChange:(NSInteger)desiredPorts;

#pragma mark - Value Observing

// Adds the loop port to the set of ports the editor is inspecting.
- (void)setVisibleLoopPorts:(NSSet<NSNumber *> *)ports;

// Set which index of the loop we are inspecting in the patch editor
@property (nonatomic, assign) NSUInteger visibleLoopIndex;

#pragma mark - Insertion Models

/**
 Call to process and insert an insertion model.

 @param insertionModel The insertion model to process and insert.
 @param priorityRenderer If present, the pipeline will be optimized to get to show the edit in this renderer, possibly discarding the previous frame to do so.
 @param error when present and if an error occurs such as a failed validation, it will be reported here.
 @return True if the insertion model was successfully applied
 */
- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
            priorityRenderer:(nullable DRRenderer *)priorityRenderer
                       error:(NSError **_Nullable)outError;

/**
 Convenience method for inserting an insertion model with a nil priorityRenderer and nil outError.
 */
- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel;

/**
 Convenience method for inserting an insertion model with a nil outError.
 */
- (BOOL)insertInsertionModel:(nullable DEInsertionModel *)insertionModel
            priorityRenderer:(nullable DRRenderer *)priorityRenderer;

/**
 Convenience method for inserting an insertion modelby toggling Smart Layout.
 In case the properties for the layout properties group layer are not the default,
 the model might not be inserted but instead will just set the values in the portValuesManager referenced.

 @param smartLayout Tells if smart layout is active or not.
 @param groupLayer The Group layer we are applying the layout to.
 @param portValuesManager A ports value manager passed by reference in case it needs to be modified.
 @param propertyValuesInterface A set of property values that conforms to DEPatchLayoutCoordinator.
 @param bindingsState Current bindings state
*/
- (void)setSmartLayout:(BOOL)enabled
             onGroupLayer:(DEPatchInstance *)groupLayer
        portValuesManager:(DEPortValuesManager *_Nonnull __strong *_Nonnull)portValuesManager
  propertyValuesInterface:(id<DECanvasPropertyValuesInterface>)propertyValuesInterface
            bindingsState:(DEPortBindingsState *)bindingsState;

/// Takes a layer and all its children in the hierarchy, serialize them and replaces it with an image layer.
///
/// @param patchToImagesPerContainer All root layers of each hierarchy we want to replace along with its image content  per container.
/// @param avoidCheck This method can perform some safety checks, but if the caller has already done that, it can be skipped, when unsure always pass NO.
/// @param propertyValuesInterface this parameter is needed in case we need to get the position/size values from the renderer.
/// @param bindingsState we need to know if there are bindings within the layer hierarchy, to warn the user. As those would not be preserved.
- (void)replaceLayersWithProspectiveImages:(NSArray<DEPatchToImagesPerContainer *> *)patchToImagesPerContainer
             avoidCheckingIfReplaceIsValid:(BOOL)avoidCheck
                   propertyValuesInterface:(id<DECanvasPropertyValuesInterface>)propertyValuesInterface
                             bindingsState:(DEPortBindingsState *)bindingsState;

/// If an image has a layer hierarchy serialized in its editor data, we can convert it back to layers with this method.
- (void)revertRasterizedImageToLayers:(DEPatchInstance *)layer bindingsState:(DEPortBindingsState *)bindingsState;
/**
 This is used to layout patches when processing an insertionModel. It is just PatchEditorView in disguise. Everything will
 run fine in a testing environment without this, the patches just might not auto-layout.
 */
@property (nullable, nonatomic, weak) id<DEPatchLayoutCoordinator> patchLayoutCoordinator;

- (nullable DEInsertionModel *)rootInsertionModel;

- (nullable DEInsertionModel *)currentContainerInsertionModel;

#pragma mark - Observers

- (void)addEditorObserver:(id<DEEditorObserver>)obs;

- (void)removeEditorObserver:(id<DEEditorObserver>)obs;

/**
 This is the EditorViewController. We should try to make sure all calls to this really are view related, such as first responder.
 */
@property (nullable, nonatomic, weak) id<DEEditorDelegate> delegate;

#pragma mark - Copy & Paste

/**
 This is the main method to copy patches in Origami.

 @param identifiers an array of patch ids to be copied.
 @return an object with patches and values that can be pasted.
 */
- (nullable DEPastePatchInfo *)copy:(NSArray<NSNumber *> *)identifiers;

/// This is the main method to paste patches in Origami.
/// @param pasteInfo contains the information to be pasted
/// @param isDuplicating informs the editor if the paste is the result of a duplication action to rename duplicated top layers
/// @param patchEditorDataApplicator use this block to adjust the editor position of non-layer patches when pasted.
/// @param editorMutationApplicator use this block to collect changes from other surfaces on Editor like Canvas, layer list, etc.
/// @param error when present and if an error occurs such as a failed validation, it will be reported here.
/// @return whether the paste operation was successful.
- (BOOL)paste:(DEPastePatchInfo *)pasteInfo
              isDuplicating:(const BOOL)isDuplicating
     insertInsideIfPossible:(const BOOL)insertInsideIfPossible
  patchEditorDataApplicator:(DEPatchGraph *(NS_NOESCAPE ^ _Nullable)(DEPatchGraph *))patchEditorDataApplicator
   editorMutationApplicator:
     (DEInsertionModel *(NS_NOESCAPE ^ _Nullable)(DEInsertionModel *, NSArray<DEPatchInstance *> *))
       editorMutationApplicator
                      error:(NSError **_Nullable)error;

/// Validates if a pasteInfo can be pasted in the current state of editor:
/// It validates the patches can be inserted in the current patch (avoid circular dependencies)
/// verifies the current focus has the correct responder depending on what is being pasted.
- (BOOL)canBePasted:(DEPastePatchInfo *)pasteInfo;

#pragma mark - Layer visibility and lock

/// enables/disables a layer by identifier.
- (void)layer:(DEIdentifier)layerIdentifier setEnabled:(BOOL)enabled;

/// locks/unlocks a layer by identifier.
- (void)layer:(DEIdentifier)layerIdentifier setLocked:(BOOL)locked;

#pragma mark - Layer Sections State

/// Keeps track of the expanded sections which allow us to track editor state when entering/leaving components. Pass null to clear out value
- (void)setExpandedSectionIdentifiers:(nullable NSSet<NSString *> *const)expandedSectionIdentifiers
                         forContainer:(const DEPatchContainer *const)container;

- (nullable NSSet<NSString *> *)expandedSectionIdentifiersForContainer:(const DEPatchContainer *const)currentContainer;

#pragma mark - Wireless Broadcast State

- (nullable DEWirelessBroadcastState *)wirelessBroadcastStateForCurrentContainer:
  (const DEPatchContainer *const)currentContainer;

#pragma mark - Unlinking

- (void)unlinkPatch:(DEIdentifier)patch withPatchName:(NSString *)patchName;

- (void)removeItemsFromUnlinkInfoCollectionAfterContainer:(DEPatchContainer *)container;

- (DEComponentInstance *)findInstanceToUnlinkWithIdentifier:(DEIdentifier)identifier;

#pragma mark - Misc Actions

/**
 This returns the set of deleted patch IDs from creating the insertion model.
 */
- (nullable NSSet<NSNumber *> *)deleteSelectionWithPriorityRenderer:(nullable DRRenderer *)priorityRenderer;

- (nullable NSSet<NSNumber *> *)deleteMainComponentsWithIdentifiers:(NSSet<NSNumber *> *)componentIdentifiers
                                                   priorityRenderer:(nullable DRRenderer *)priorityRenderer;

/// Operation to update the layer list with the expanded/collapsed layers.
- (BOOL)updateExpandedLayerGroups:(NSSet<NSNumber *> *)expandedLayerGroups;

/// Collapses all layers in the current container. But if any layers are selected that is inside a group/container component
/// It leaves the path open to keep them visually selected.
- (BOOL)collapseAllLayersInCurrentContainerPreservingPathOfLayers:(NSArray<NSNumber *> *)patches;

/// Resets the values of the instances to their default values.
- (void)resetPatchInstancesToDefaultValues:(NSArray<DEPatchInstance *> *)instances
                         portValuesManager:(DEPortValuesManager *)portValuesManager;

#pragma mark - Document Colors

/// Returns the array of document gradients for display in the swatch grid.
- (NSArray<DEValue *> *)documentGradients;

/// Saves a gradient to document swatches.
- (void)saveDocumentGradient:(DEValue *)gradientValue;

/// Deletes a gradient from document swatches at the given index.
- (void)deleteDocumentGradientAtIndex:(NSUInteger)index;

/// Returns the array of document solid colors for display in the swatch grid.
- (NSArray<DEValue *> *)documentColors;

/// Saves a solid color to document swatches.
- (void)saveDocumentColor:(DEValue *)colorValue;

/// Deletes a solid color from document swatches at the given index.
- (void)deleteDocumentColorAtIndex:(NSUInteger)index;

@end

@protocol DEEditorObserver <NSObject>

/**
 This will be called any time that any field in editorState changes, or if a ModelController update happens and there is a compositionDiff.
 If all changes are from a single insertionModel then this will happen as a single callback.
 DEEditorState should only contain state that isn't derived from something else. It aims to be the smallest base source-of-truth as possible.
 For example, this only contains DEContainerID, not a DEPatchContainer because that is derived state.
 **/
- (void)editor:(DEEditor *)editor
   didUpdateState:(DEEditorState *)editorState
             from:(DEEditorState *)oldEditorState
  compositionDiff:(nullable DECompositionDiff *)compositionDiff;

@end

@protocol DEEditorDelegate <DEEditorObserver>

/**
 This gives the editorVC a chance to prevent focus updates during graph mutations. The main use here is to
 prevent text fields from resigning first responder if a mutation as a result of the field change causes a focus change

 @param editor The current DEEditor
 @param focus The focus that is being set
 @return YES or NO depending on if this focus should be applied
 */
- (BOOL)editor:(DEEditor *)editor shouldChangeFocusAfterMutations:(DEEditorFocus *)focus;

- (void)editorChangedContainerLoopIndexOrCount:(DEEditor *)editor;

- (void)editorChangedPatchGraphSearchQuery:(DEEditor *)editor;

- (void)presentRecoverableErrorModally:(NSError *)error;

- (void)didPopBackToContainer:(DEPatchContainer *)container;

- (void)trackComponentUnlinkAnalytic:(DEPatchInstance *)patch;

- (DEPatchGraphSearchQuery *)patchGraphSearchQuery;

- (BOOL)editorCanEditCurrentContainer:(DEEditor *)editor;

/// Frames `patches` (any mix of patches and layers) after -showPatches:inContainer:instancePath: selected them.
- (void)editor:(DEEditor *)editor revealPatches:(NSArray<NSNumber *> *)patches;

#pragma mark - Document Gradients

/// Returns the array of document gradients for display in the swatch grid.
- (NSArray<DEValue *> *)documentGradientsForEditor:(DEEditor *)editor;

/// Called when user saves a gradient to document swatches.
- (void)editor:(DEEditor *)editor didSaveDocumentGradient:(DEValue *)gradientValue;

/// Called when user deletes a gradient from document swatches at the given index.
- (void)editor:(DEEditor *)editor didDeleteDocumentGradientAtIndex:(NSUInteger)index;

/// Called when document colors need to be restored (e.g., during undo/redo).
- (void)editor:(DEEditor *)editor restoreDocumentColors:(DDocumentColors *)documentColors;

#pragma mark - Document Colors

/// Returns the array of document solid colors for display in the swatch grid.
- (NSArray<DEValue *> *)documentColorsForEditor:(DEEditor *)editor;

/// Called when user saves a solid color to document swatches.
- (void)editor:(DEEditor *)editor didSaveDocumentColor:(DEValue *)colorValue;

/// Called when user deletes a solid color from document swatches at the given index.
- (void)editor:(DEEditor *)editor didDeleteDocumentColorAtIndex:(NSUInteger)index;

@end
@protocol DECurrentContainerProvider <NSObject>

@property (nullable, nonatomic, readonly, strong) DEPatchContainer *currentContainer;
@property (nullable, nonatomic, readonly, strong) DEComposition *composition;

@end

NS_ASSUME_NONNULL_END
