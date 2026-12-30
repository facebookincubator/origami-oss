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

#import <Cocoa/Cocoa.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEEditorControllerInterface.h>
#import <EditorLib/DEEditorFocus+Selection.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

typedef NSDictionary<NSNumber *, NSArray<DEValue *> *> LoopValues;

@class DECanvasStateModel;
@class DEDeviceInfo;
@class DEEditor;
@class DEEditorBannerContainerViewController;
@class DEEditorFocus;
@class DEEditorShortcutRouter;
@class DELayerSearchManager;
@class DELayerToPatchesState;
@class DEModelController;
@class DEPatchBackStack;
@class DEPatchContainer;
@class DEPatchLibrary;
@class DEPatchModel;
@class DEPatchPrototypeNameLookup;
@class DEPortBindingsState;
@class DEPortValuesManager;
@class DEResourceManager;
@class DEStyleLibrary;
@class DESystemLookup;
@class DEUndoManager;
@class DEValue;
@class DEValueFormatter;

// This enum is used to identify the type of surface
// this identifier is only at runtime, so we never store any of this values.
// it's safe to add/remove/reorder elements in this enum.
typedef NS_ENUM(NSUInteger, DEEditorSurfaceType) {
  DEEditorSurfaceTypeNone = 0,
  DEEditorSurfaceTypePatch,
  DEEditorSurfaceTypeInspector,
  DEEditorSurfaceTypeLayerList,
  DEEditorSurfaceTypeFloatingView,
  DEEditorSurfaceTypeCanvas,
  DEEditorSurfaceTypeVariablesInspector,
};

// Base class that any editor surface (e.g. Graph/Canvas/Layer Hierarchy) should inherit from this.
// This common class has some responsibilities:
// 1: It should be really quick to create a new editor surface, just subclass this and instantiate inside of DEEditorViewController
// 2: Code that's shared between surfaces should exist here. Specific code to say patches or layers should be in their respective subclasses
@interface DEEditorSurfaceViewController : NSViewController <NSUserInterfaceValidations>

D_INIT_AND_NEW_UNAVAILABLE

D_INIT_WITH_CODER_UNAVAILABLE

D_INIT_WITH_NIB_NAME_UNAVAILABLE

- (instancetype)initWithEditorInterface:(id<DEEditorControllerInterface>)editorInterface
                                 editor:(DEEditor *)editor
                               document:(DEDocument *)document
                           patchLibrary:(DEPatchLibrary *)patchLibrary
                           styleLibrary:(DEStyleLibrary *)styleLibrary
                        resourceManager:(DEResourceManager *)resourceManager
                         valueFormatter:(DEValueFormatter *)valueFormatter
                         patchBackStack:(DEPatchBackStack *)patchBackStack
                         shortcutRouter:(DEEditorShortcutRouter *)shortcutRouter
                      portValuesManager:(DEPortValuesManager *)portValuesManager
                        modelController:(DEModelController *)modelController
                     layerSearchManager:(DELayerSearchManager *)layerSearchManager
          bannerContainerViewController:(DEEditorBannerContainerViewController *)bannerContainerViewController
  NS_DESIGNATED_INITIALIZER;

#pragma mark - Editor Properties

// The weak references can disappear when the owning editor or document is torn down.
@property (nullable, nonatomic, readonly, weak) id<DEEditorControllerInterface> editorInterface;
@property (nullable, nonatomic, readonly, weak) DEDocument *document;
@property (nullable, nonatomic, readonly, weak) DEModelController *modelController;

@property (nonatomic, readonly, strong) DEEditor *editor;
@property (nonatomic, readonly, strong) DEPatchLibrary *patchLibrary;
@property (nonatomic, readonly, strong) DEStyleLibrary *styleLibrary;
@property (nonatomic, readonly, strong) DEResourceManager *resourceManager;
@property (nonatomic, readonly, strong) DEValueFormatter *valueFormatter;
@property (nonatomic, readonly, strong) DEPatchBackStack *patchBackStack;
@property (nonatomic, readonly, strong) DEEditorShortcutRouter *shortcutRouter;
@property (nonatomic, readonly, strong) DEPortValuesManager *portValuesManager;
@property (nonatomic, readonly, strong) DELayerSearchManager *layerSearchManager;
@property (nonatomic, readonly, strong) DEEditorBannerContainerViewController *bannerViewController;

- (DEEditorSurfaceType)surfaceType;

#pragma mark - Document lifecycle callbacks

// Called by the editor when we are ready for the person to interact with Studio
// This waits for document loading and patch loading
- (void)documentIsReadyForInteraction;

// Called by the editor whenever we are closing the document (or exiting).
// This method should clean up any observers etc so we don't leak memory
- (void)documentWillClose;

// Optional insertion model callbacks so that surfaces can inject additional mutations based on events
- (DEInsertionModel *)insertionModel:(DEInsertionModel *)model afterInsertingPatch:(DEPatchModel *)patch;
- (DEInsertionModel *)insertionModel:(DEInsertionModel *)model
                 afterPastingPatches:(NSArray<DEPatchInstance *> *)patches;

#pragma mark - Updates

// The root editor publishes these snapshots after construction. The old value in an object
// callback is nil on the first update, and a snapshot may be absent while loading or when cleared.
@property (nullable, nonatomic, readonly, copy) DEPatchContainer *currentContainer;
@property (nullable, nonatomic, readonly, copy) DEEditorFocus *focus;
@property (nullable, nonatomic, readonly, copy) DEWirelessBroadcastState *wirelessBroadcastState;
@property (nullable, nonatomic, readonly, copy) DEPortBindingsState *bindingsState;
@property (nullable, nonatomic, readonly, copy) DELayerToPatchesState *layerToPatchesState;
@property (nullable, nonatomic, readonly, copy) DECanvasStateModel *canvasState;
@property (nullable, nonatomic, readonly, copy) DEDeviceInfo *device;
@property (nullable, nonatomic, readonly, copy) NSString *deviceColor;
@property (nullable, nonatomic, readonly, copy) DESystemLookup *systemLookup;
@property (nullable, nonatomic, readonly, copy) DEPatchPrototypeNameLookup *prototypeNameLookup;
@property (nonatomic, readonly, assign) BOOL interfaceHidden;
@property (nullable, nonatomic, readonly, copy) DIdentifierDictionary<NSNumber *> *evaluationTimes;
@property (nullable, nonatomic, readonly, copy) LoopValues *observedLoopValues;

- (void)setCurrentContainer:(nullable DEPatchContainer *)currentContainer;
- (void)currentContainerDidChange:(nullable DEPatchContainer *)currentContainer
                             from:(nullable DEPatchContainer *)oldValue;
- (void)focusDidChange:(nullable DEEditorFocus *)focus from:(nullable DEEditorFocus *)oldValue;
- (void)bindingsStateDidChange:(nullable DEPortBindingsState *)bindingsState
                          from:(nullable DEPortBindingsState *)oldValue;
- (void)wirelessBroadcastStateDidChange:(nullable DEWirelessBroadcastState *)wirelessBroadcastState
                                   from:(nullable DEWirelessBroadcastState *)oldValue;
- (void)layerToPatchesStateDidChange:(nullable DELayerToPatchesState *)layerToPatchesState
                                from:(nullable DELayerToPatchesState *)oldValue;
- (void)canvasStateDidChange:(nullable DECanvasStateModel *)canvasState from:(nullable DECanvasStateModel *)oldValue;
- (void)deviceDidChange:(nullable DEDeviceInfo *)device from:(nullable DEDeviceInfo *)oldValue;
- (void)deviceColorDidChange:(nullable NSString *)deviceColor from:(nullable NSString *)oldValue;
- (void)systemLookupDidChange:(nullable DESystemLookup *)systemLookup from:(nullable DESystemLookup *)oldValue;
- (void)prototypeNameLookupDidChange:(nullable DEPatchPrototypeNameLookup *)prototypeNameLookup
                                from:(nullable DEPatchPrototypeNameLookup *)oldValue;
- (void)interfaceHiddenDidChange:(BOOL)interfaceHidden from:(BOOL)oldValue;
- (void)evaluationTimesDidChange:(nullable DIdentifierDictionary<NSNumber *> *)evaluationTimes
                            from:(nullable DIdentifierDictionary<NSNumber *> *)oldValue;
- (void)observedLoopValuesDidChange:(nullable LoopValues *)observedLoopValues from:(nullable LoopValues *)oldValue;

- (void)setHoveredLayers:(nullable NSArray<NSNumber *> *)hoveredLayers;

- (void)updatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts;
- (void)updateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts;
- (void)updateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts;
- (void)updateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges;
- (void)updateErrorPatches:(NSArray<NSNumber *> *)errorPatches;
- (void)updateContainerLoopIndex:(NSUInteger)loopIndex loopCount:(NSUInteger)loopCount;

#pragma mark - Selection

// Surfaces get a chance to override this to handle deletion logic
// The root editor will just delete any selected patches (layer or normal) as well as any patches marked as deleteWith
// Subclasses should call [super deleteSelection] unless they handle ALL custom deletion logic
- (void)deleteSelection;

// Surfaces get a chance to override this to handle cmd+d duplication logic
// The root editor will duplicate any selected patches + layers
// Subclasses should call [super duplicateSelection] if they don't provide custom logic
- (void)duplicateSelection;

// Surfaces get a chance to perform additional logic or update their state based on patches being inserted.
- (void)didInsertPatches:(NSSet<DEPatchInstance *> *)patchInstances
              portValues:(NSDictionary<NSNumber *, DEValue *> *)portValues;

// Surfaces get a chance to perform additional logic or update their state based on patches being deleted.
- (void)didDeletePatches:(NSSet<DEPatchInstance *> *)patchInstances;

- (DEPatchSelectionType)currentSelectionType;

#pragma mark - Scrolling

- (void)undoManagerWillUndo:(DEUndoManager *)undoManager;
- (void)undoManagerDidUndo:(DEUndoManager *)undoManager;

- (void)undoManagerWillRedo:(DEUndoManager *)undoManager;
- (void)undoManagerDidRedo:(DEUndoManager *)undoManager;

@end

NS_ASSUME_NONNULL_END
