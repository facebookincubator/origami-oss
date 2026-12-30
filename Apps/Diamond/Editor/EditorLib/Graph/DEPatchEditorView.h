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

#ifndef DE_DEPatchEditorView_h
#define DE_DEPatchEditorView_h

#import <unordered_map>

#import <AppKit/AppKit.h>
#import <DEView/DEView.h>
#import <EditorLib/DEGraphComponentLayoutQueries.h>
#import <EditorLib/DEPatchGraphNavigationBarView.h>
#import <EditorLib/DEValueInspectorViewController.h>
#import <EditorUtils/DEEditorDefines.h>
#import <EditorUtils/DEPatchLayoutCoordinator.h>
#import <Model/DEIdentifier.h>
#import <Model/DEIdentifierMap.h>
#import <Model/DIdentifierMutableDictionary.h>
#import <Utils/DDefines.h>
#import <ViewUtils/DEDragDestinationView.h>

#import "DEPatchConnectionContextMenu.h"

@class DEConnectionDraggingTarget;
@class DEConnectionModel;
@class DEEditorFocus;
@class DELayerToPatchesState;
@class DEPatchContainer;
@class DEPatchGraphSearchQuery;
@class DEPatchInstance;
@class DEPatchLayoutManager;
@class DEPatchLibrary;
@class DEPatchPrototypeNameLookup;
@class DEPatchViewLayout;
@class DEPortValuesManager;
@class DEResourceManager;
@class DESystemLookup;
@class DEValue;
@class DEValueFormatter;
@class DEWirelessBroadcastState;
@protocol DEEditorControllerInterface;
@protocol DEPatchEditorConnectionInterface;
@protocol DEPatchEditorViewInterface;
@protocol DEPatchObserver;
@protocol DEPatchViewDelegate;

struct DEHitPortResult;

NS_ASSUME_NONNULL_BEGIN

@protocol DEPortPositionObserver <NSObject>

- (void)portPositionsChanged;

@end

NS_ASSUME_NONNULL_END

typedef NS_ENUM(NSUInteger, DEValueInspectorCloseReason) {
  DEValueInspectorCloseUserClickCloseButton,
  DEValueInspectorAutomaticCloseByDraggingPatch,
  DEValueInspectorAutomaticCloseOpenAnotherLoop,
  DEValueInspectorAutomaticCloseNoLongerLoop,
  DEValueInspectorAutomaticCloseOpenAnotherPopover,
  DEValueInspectorAutomaticCloseScrollingOutOfVisibility,
  DEValueInspectorAutomaticCloseInsertingPatch,
  DEValueInspectorAutomaticCloseByViewer,
  DEValueInspectorAutomaticCloseUnknown,
  DEValueInspectorAutomaticCloseNoLongerPort,
  DEValueInspectorAutomaticCloseDetachedWindow,
  DEValueInspectorAutomaticCloseByDraggingPort,
};

static const CGFloat kDEPaddingForClickableSpace = 1;

@interface DEPatchEditorView : DEDragDestinationView <DEPatchConnectionContextMenuDelegate,
                                                      DEValueInspectorViewControllerDelegate,
                                                      DEPatchGraphNavigationBarDelegate,
                                                      NSPopoverDelegate>

D_INIT_AND_NEW_UNAVAILABLE
D_INIT_WITH_CODER_UNAVAILABLE
D_INIT_WITH_FRAME_UNAVAILABLE

- (instancetype)initWithViewInterface:(id<DEPatchEditorViewInterface>)viewInterface
                      editorInterface:(id<DEEditorControllerInterface>)editorInterface
                  connectionInterface:(id<DEPatchEditorConnectionInterface>)connectionInterface
                      resourceManager:(DEResourceManager *)resourceManager
                       valueFormatter:(DEValueFormatter *)valueFormatter
                         patchLibrary:(DEPatchLibrary *)patchLibrary
                    portValuesManager:(DEPortValuesManager *)portValuesManager NS_DESIGNATED_INITIALIZER;

@property (nonatomic, weak) id<DEEditorControllerInterface> editorInterface;

/// This returns the inner view where patches are actually rendered. Sometimes we have a need to add views here
@property (nonatomic, readonly) DEView *patchesContainerView;

// Set the patches we should be displaying (can be either the true patch or speculatively with an insertion applied)
@property (nonatomic, copy) DEPatchContainer *currentContainer;

// Properties that will be passed down by our controller
@property (nonatomic, copy) NSDictionary<NSNumber *, NSArray<DEValue *> *> *fullLoopValues;
@property (nonatomic, copy) DESystemLookup *systemLookup;
@property (nonatomic, copy) DEPatchPrototypeNameLookup *prototypeNameLookup;
@property (nonatomic, copy) DIdentifierDictionary<NSNumber *> *evaluationTimes;

@property (nonatomic, readonly) NSView *scrollViewDocument;
@property (nonatomic, readonly) DEPatchLayoutManager *patchLayoutManager; // Patch layout manager

// Main graph interface
@property (nonatomic, assign) CGFloat magnification;

@property (nonatomic, readwrite, assign) BOOL invertedZoomDirection;

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Inputs

@property (nonatomic, strong) NSArray<NSNumber *> *insertionPatchIDs;

@property (nonatomic, readonly, assign) CGRect boundingRectOfInsertionPatches;
// This is true or false for ALL patches being inserted
@property (nonatomic, assign) BOOL insertionPatchIsSuggested;
@property (nonatomic, assign) BOOL insertedPatchesAreHidden;
@property (nullable, nonatomic, strong) NSView *customInsertionView;
@property (nullable, nonatomic, strong) DEEditorFocus *focus;
@property (nonatomic, copy) NSSet<NSNumber *> *loopedPorts;
@property (nonatomic, copy) NSArray<DEConnectionModel *> *backwardsEdges;
@property (nonatomic, copy) NSArray<NSNumber *> *errorPatches;
@property (nullable, nonatomic, copy) DEWirelessBroadcastState *wirelessBroadcastState;
@property (nonatomic, copy) DELayerToPatchesState *layerToPatchesState;
- (void)setContainerLoopIndex:(NSUInteger)loopIndex loopCount:(NSUInteger)loopCount;
/**
 If non-nil it means we are searching. Contains the search results (or empty). If it is nil then we are not searching.
 */
@property (nullable, nonatomic, copy) NSArray<NSNumber *> *searchResults;
@property (nonatomic, assign) NSUInteger selectedSearchResultIndex;
@property (nonatomic, weak) id<DEPatchViewDelegate> patchViewDelegate;

NS_ASSUME_NONNULL_END

- (DEPatchGraphSearchQuery *)patchGraphSearchQuery;

- (void)patchGraphSearchRefreshSearchResults;

- (void)openPatchGraphSearchWithLayer:(nullable DEPatchInstance *)layer;

- (void)restorePatchGraphSearchQuery:(DEPatchGraphSearchQuery *)searchQuery;

- (void)closeValueInspector:(DEValueInspectorCloseReason)reason;

// Can be called in other methods to make this first responder again, as appropriate
// In the future setting the editor focus should automatically make things key/first responder
- (void)resetFirstResponderToSelf;

- (void)readyForInteraction;

- (CGPoint)mousePositionForInsertion;
- (CGPoint)convertGlobalPositionForInsertion:(CGPoint)point;
- (CGPoint)centerInsertionPoint;

- (DEPatchInstance *)patchInstanceForGraphPoint:(CGPoint)point;

/// We can support snapping to close targets. In these cases, this API should return a new point in view coordinates for where the target actually is
/// so upstream we can visually adjust where the connection will render.
- (DEConnectionDraggingTarget *)draggingTargetAtPoint:(CGPoint)point updatedPoint:(CGPoint *)updatedPoint;

/// Determines whether there is an existing expanded port value view in the patch grah for the specified patch
- (BOOL)isShowingExtendedValueViewForPatch:(DEIdentifier)identifier;

/*
 * Shortcuts
 */
- (BOOL)handleKeyboardShortcut:(NSString *)shortcut
              withModifierMask:(NSEventModifierFlags)modifierMask
                    graphPoint:(CGPoint)graphPoint;

/*
 * Insertion
 */

@property (nonatomic, readonly, assign) BOOL inserting;
@property (nonatomic, readonly, assign) CGPoint insertionPoint;

- (CGRect)insertionFrameForPoint:(CGPoint)point;
// Begins insertion based on current editor focus
- (void)beginInsertion;
// Begins insertion at a specific point in the patch graph
- (void)beginInsertionAtPoint:(CGPoint)point;
// Cleans up any insertion state and resets ready for more insertion
// Will throw if self.inserting == NO
- (void)endInsertion;
// Call this if there's a customInsertionView set. This allows the patch editor the ability to position the view and update internal state.
// This method will also try to center the patches being inserted inside the custom view. If you want this behavior
// without showing any UI you can use a custom view without any background set and size it to the bounds of the patches.
// After centering, the patches can then be adjusted by additionalPatchOffset which some custom views need to provide for showing UI.
- (void)layoutCustomInsertionViewWithSize:(CGSize)size
                       centerHorizontally:(BOOL)centerX
                               vertically:(BOOL)centerY
                    additionalPatchOffset:(CGPoint)additionalPatchOffset;

// Helper method to resolve if insertion should occur for a specific port.
// outInsertionPoint will return the insertion point that should be used for inserting.
// If no port is found this will return nil and outInsertionPoint will be either the mouse position or centeredInsertionPoint
- (DEPortModel *)portModelAndPositionForInsertion:(CGPoint *)outInsertionPoint;

// This view is used to position the insertion popover at the correct graph position
- (NSView *)insertionTargetView;

/*
 * Visibility:
 * Scroll this to be visible
 */

- (void)ensurePortIsVisible:(DEIdentifier)port;
- (void)ensureRectIsVisible:(CGRect)targetRect;
- (void)ensureRectIsVisibleAndCenter:(CGRect)targetRect;
- (void)ensurePatchIsVisibleAndCenter:(DEIdentifier)patch;

- (void)bouncePatchWithIdentifier:(DEIdentifier)patch;
- (void)bounceAndCenterPatchWithIdentifier:(DEIdentifier)patch;
- (void)centerAllPatchesInDisplayOfSize:(CGSize)displaySize;

/*
 * Coordinates
 */

- (CGPoint)convertPointToGraph:(CGPoint)point fromView:(NSView *)view;
- (CGPoint)convertPointFromGraph:(CGPoint)point toView:(NSView *)view;
- (CGPoint)insertionPointForOutputPort:(DEIdentifier)portId;
- (CGPoint)insertionPointForInputPort:(DEIdentifier)portId;

/*
 * Communication with DEAllConnectionsView
 */
- (void)showValueInspectorForConnection:(DEConnectionModel *)connection atPoint:(NSPoint)point;
- (void)closeValueInspectorIfOpenWhileDraggingPatch;

/*
 * Layout queries: Output from current components' layout
 */

- (CGPoint)suggestPatchPosition:(CGPoint)point;
- (void)commentAroundPatches:(NSArray<NSNumber *> *)patches;
- (void)commentAroundPatches:(NSArray<NSNumber *> *)patches withComment:(NSString *)comment;

- (void)closeDetachedPopoversForPorts:(NSArray<NSNumber *> *)ports;

- (void)autoLayoutComment:(DEIdentifier)commentIdentifier;

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Overlays

- (void)addViewToOverlay:(__kindof NSView *)view;
- (NSView *)overlayView;
/// If you know a position in the patch editor, this can convert it to the overlay view
- (CGPoint)convertPositionFromDocumentToOverlay:(CGPoint)point;

#pragma mark - Layout Queries

/// This returns the _scrollView documentVisibleRect which can be used to anchor elements in the scroll view area
- (CGRect)documentVisibleRect;

// Convert a point in scrollView.document view coordinates (graphNode coordinates) to center-origin graph content coordinates (patch.logicalPosition)
- (CGPoint)convertToContentPoint:(CGPoint)p;

// opposite conversion
- (CGPoint)convertFromContentPoint:(CGPoint)p;

- (CGRect)convertToContentRect:(CGRect)rect;

/**
 Returns the model positions of the patches with the given identifiers. If an identifier isn't found, it will be skipped
 */
- (NSDictionary<NSNumber *, NSValue * /* CGPoint */> *)positionsOfPatchesWithIdentifiers:
  (NSArray<NSNumber *> *)identifiers;

/**
 Get the location on screen (in document view coordinates) of a given port identifier.
 If the port is NOT found this will return CGPointZero

 @param identifier The port identifier to find the location of
 @return Either a position or CGPointZero if the port is not found
 */
- (CGPoint)positionOfPortWithIdentifier:(DEIdentifier)identifier;

/**
 Returns the port locations in our coordinate system.
 */
- (std::unordered_map<DEIdentifier, CGPoint> &)portLocationsInPatchEditor;

/**
 Returns the calculated bounding box of a patch with the given identifier

 @param identifier The patch identifier
 @return A bounding rect or CGRectZero if no bounding rect has been calculated for this patch
 */
- (CGRect)boundingRectOfPatch:(DEIdentifier)identifier;

/**
 Returns the bounds of all patches in the identifier array
 */
- (CGRect)boundingRectOfPatches:(id<NSFastEnumeration>)identifiers;

/**
 Returns all comment patches, if any, that contain the given patch.
 @param patchID The identifier of the patch to find all comments that contain it.
 @return Array of identifiers for the comment patches that contain the specified patch.
 */
- (NSArray<NSNumber *> *)commentPatchesAroundPatchID:(DEIdentifier)patchID;

/**
 Returns the identifiers for all patches in a given rect. Comment patches are excluded.
 @param rect A rect in this view's coordinate system
 @return an array of DEIdentifiers for the patches to select
 */
- (NSArray<NSNumber *> *)patchesForSelectionInRect:(CGRect)rect;

/**
Returns the identifiers for all patches that have more than half their area in a given rect. Comment patches are excluded.
@param rect A rect in this view's coordinate system
@return an array of DEIdentifiers for the patches to select
*/
- (NSArray<NSNumber *> *)patchesForSelectionInCommentRect:(CGRect)selectionRect;

/**
 Returns the patch at a given location.
 @param point A point in this view's coordinate system
 @return a patch, if present, at that point
 */
- (nullable DEPatchInstance *)patchAtPoint:(CGPoint)point;

/**
 Get the concrete NSView representing this patch, or nil if no patch view is on screen for this patch

 @param identifier The patch to find
 @return Either an NSView instance or nil if the patch is not found
 */
- (nullable DEPatchView *)viewForPatch:(DEIdentifier)identifier;

/**
 @return all the cached patch layouts.
 */
- (DIdentifierDictionary<DEPatchViewLayout *> *)patchLayouts;

/**
 Get the concrete NSView representing this patch, or nil if no patch view is on screen for this patch

 @param identifier The patch to find
 @return Either an NSView instance or nil if the patch is not found
 */
- (nullable DEPatchViewLayout *)layoutForPatch:(DEIdentifier)identifier;

/**
 Align patches by returning an array of updated DEPatchInstance.
 */
- (NSArray<DEPatchInstance *> *)updatedPatches:(NSArray<NSNumber *> *)patchIdentifiers
                                 withAlignment:(DEGraphComponentLayoutAlignment)alignment;

/**
 Have things start with the old target.
 */
- (void)connectionStartedFromOldTarget:(DEConnectionDraggingTarget *)target;

/**
 Finalize port variance state after dragging completed.
 */
- (void)connectionCompletedForTarget:(DEConnectionDraggingTarget *)target;

/**
 An observer is told any time any port position changes. Often this happens during layout.
 */
- (void)addPortPositionObserver:(id<DEPortPositionObserver>)observer;

/**
 Removes the observer.
 */
- (void)removePortPositionObserver:(id<DEPortPositionObserver>)observer;

#pragma mark - Mutations

- (void)forceReload;

#pragma mark - Loop Counts

- (void)updatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts;

#pragma mark - Patch Observation

- (void)addObserver:(id<DEPatchObserver>)observer forPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiers;

- (void)removePatchObservers;

NS_ASSUME_NONNULL_END

@end

/**
 Gets patch positions in graph coordinates
 */
std::map<DEIdentifier, CGPoint>
patchPositions(NSArray *patchIdentifiers, DEPatchContainer *currentContainer, DEIdentifierMap map);

/**
 Applies delta to the positions of patches contained in initialPositions
 */
DEPatchContainer *applyPatchDraggingDelta(DEPatchContainer *currentContainer,
                                          std::map<DEIdentifier, CGPoint> &initialPositions,
                                          CGPoint delta);
#endif // DE_DEPatchEditorView_h
