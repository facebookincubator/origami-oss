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

#import <Model/DEIdentifier.h>
#import <Model/DEValue.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

D_EXTERN NSString *const kDEUndoGroupIdentifierCanvasAlignLayers;
D_EXTERN NSString *const kDEUndoGroupIdentifierCanvasArtboardDragging;
D_EXTERN NSString *const kDEUndoGroupIdentifierCanvasEditorData;
D_EXTERN NSString *const kDEUndoGroupIdentifierCanvasManipulation;
D_EXTERN NSString *const kDEUndoGroupIdentifierCanvasStateResize;
D_EXTERN NSString *const kDEUndoGroupIdentifierCanvasTool;
D_EXTERN NSString *const kDEUndoGroupIdentifierConnectionDragging;
D_EXTERN NSString *const kDEUndoGroupIdentifierDiscretePortChange;
D_EXTERN NSString *const kDEUndoGroupIdentifierInsertInsertionModel;
D_EXTERN NSString *const kDEUndoGroupIdentifierLogicInsertion;
D_EXTERN NSString *const kDEUndoGroupIdentifierPasteLayerStyle;
D_EXTERN NSString *const kDEUndoGroupIdentifierPatchDragging;
D_EXTERN NSString *const kDEUndoGroupIdentifierPatchPortCountChange;
D_EXTERN NSString *const kDEUndoGroupIdentifierScrubbing;
D_EXTERN NSString *const kDEUndoGroupIdentifierToggleHitAreaSetupMode;
D_EXTERN NSString *const kDEUndoGroupIdentifierUpgrade;
D_EXTERN NSString *const kDEUndoGroupInternalJSUpdate;

@class DDocumentColors;
@class DECoalescedUndoInfo;
@class DEComposition;
@class DEEditorFocus;
@protocol DEUndoManagerObserver;
@protocol DEUndoManagerCoalescedEditDelegate;

/*
 * Custom undo manager subclass to get around the fact that NSUndoManager throws an exception if
 * undo is called while there is an open undo group. The NSUndoManagerWillUndoChangeNotification doesn't
 * fire before this exception is thrown so this class intercepts and allows the delegate to handle these situations
 */
@interface DEUndoManager : NSUndoManager

// Mark these as unavailable so that if we try to call it directly, it will give a warning. The system or other
// libraries may still call this. Use the methods with identifiers below instead!
- (void)beginUndoGroup NS_UNAVAILABLE;
- (void)endUndogroup NS_UNAVAILABLE;

- (void)beginUndoGroupingWithIdentifier:(NSString *)groupIdentifier;
- (void)endUndoGroupingWithIdentifier:(NSString *)groupIdentifier;

// This can be used to undo an action (such as cancelling the effects of a gesture) and make sure that pressing "redo" doesn't redo the action
- (void)undoWithoutAllowingRedoRegistration;

/// Adds observer for undo events.
- (void)addObserver:(id<DEUndoManagerObserver>)observer;

/// Removes observer for undo events.
- (void)removeObserver:(id<DEUndoManagerObserver>)observer;

#pragma mark - Port Undo

// Call whenever wanting to register an undo value for a given port (and optional source port).
// The undo manager will use the portValueDelegate to actually register the undo when desired.
// It will determine whether to accumulate the value as part of port value coalescing or
// register the undo immediately.
- (void)registerUndoValue:(DEValue *)undoValue
                forPortID:(DEIdentifier)portID
     editingPortComponent:(NSUInteger)editingPortComponent;

/*
 This registers the current composition, focus, and canvas state for undo. Call this right
 before actually changing these values.

 This method will automatically coalesce changes into one single undo operation. When
 undo is called that single undo operation will be sent to the coalescedEditDelegate.
 */
- (void)registerUndoComposition:(DEComposition *)currentComposition;

/*
 Registers the current document colors for undo. Call this right before changing document colors
 (e.g., adding or deleting gradients). Works with the coalesced undo system.
 */
- (void)registerUndoDocumentColors:(DDocumentColors *)currentColors;

/*
 This is a somewhat odd API that is an alternate to undo groups. It can be prefered because
 it doesn't need matching begin / end calls. After calling this, changes which have already
 been coalesced will continue to be coalesced. When a new port changes, the existing coalesced
 undo will be registered and the new port changes will be in a separate undo.

 It works like this:

 1. Modify port values, such as Color and Size. They will be coalesced.
 2. Call this method to signal that only the Color and Size port changes should be coalesced.
 3. Continue to modify the Color and Size ports. They will be coalesced.
 4. The user decides they are finished editing Color and Size. There is no need to call
    any methods that say the editing has ended. This is the advantage of this API.
 5. Another action causes a different port to be modified, such as Position. Instead of
    coalescing the Position in with the same actions the Color/Size changes will be
    registered as a separate undo.
*/
- (void)registerCoalescedUndoWhenSomethingNewChanges;

/// The delegate responsible for performing undo for coalesced changes
@property (nonatomic, weak) id<DEUndoManagerCoalescedEditDelegate> coalescedEditDelegate;

@end

@protocol DEUndoManagerObserver <NSObject>
- (void)undoManagerWillUndo:(DEUndoManager *)undoManager;
- (void)undoManagerDidUndo:(DEUndoManager *)undoManager;
- (void)undoManagerWillRedo:(DEUndoManager *)undoManager;
- (void)undoManagerDidRedo:(DEUndoManager *)undoManager;
- (void)undoManagerWillRegisterUndo:(DEUndoManager *)undoManager undoDescription:(NSString *)undoDescription;
- (void)undoManager:(DEUndoManager *)undoManager didBeginUndoGroupWithIdentifier:(NSString *)identifier;
- (void)undoManager:(DEUndoManager *)undoManager didEndUndoGroupWithIdentifier:(NSString *)identifier;
- (void)undoManager:(DEUndoManager *)undoManager didBeginCoalescingChanges:(DECoalescedUndoInfo *)undoInfo;
- (void)undoManager:(DEUndoManager *)undoManager
  willRegisterCoalescedChangesWhenSomethingNewChanges:(DECoalescedUndoInfo *)undoInfo;
@end

@protocol DEUndoManagerCoalescedEditDelegate <NSObject>

@property (nullable, nonatomic, readonly)
  DEEditorFocus *focus; // Will be called to save this as part of coalesced undo when another action is saved
@property (nonatomic, readonly)
  DEIdentifier selectedRenderer; // Will be called to save this as part of coalesced undo when another action is saved

- (void)undoManager:(DEUndoManager *)undoManager performCoalescedUndo:(nonnull DECoalescedUndoInfo *)undoInfo;
@end

NS_ASSUME_NONNULL_END
