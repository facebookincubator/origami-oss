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

#import "DESinglePatchInsertionController.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEInsertionModel+ConnectionMutations.h>
#import <EditorLib/DEInsertionModel+LayerGroupingMutations.h>
#import <EditorLib/DEInsertionModel+LayerToggleMutations.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInsertionModel+Resources.h>
#import <EditorLib/DEInsertionModel+WirelessMutations.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchPickerSectionSelectionState.h>
#import <EditorLib/DEPatchViewLayout.h>
#import <EditorLib/DEPatchViewLayout+Utils.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEStyle.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchPrototypeNameLookup.h>

@implementation DESinglePatchInsertionController {
  DEInsertionModel *_Nullable _beforeInsertionModel;
  DELibraryInstance _libraryInstance;
  DEPortModel *_connectedToPort;
  DEIdentifier _replacingPatchIdentifier;
  NSNumber *_connectToInsertedPortTag;
  BOOL _suggested;

  DEPatchInsertionState *_currentState;
  __weak id<DEPatchEditorInsertionInterface> _insertionInterface;
}

- (instancetype)initWithPatchToInsert:(DELibraryInstance)instance
                      connectedToPort:(nullable DEPortModel *)port
           connectedToInsertedPortTag:(nullable NSNumber *)connectedToInsertedPortTag
                     isSuggestedPatch:(BOOL)isSuggestedPatch
                  replacingIdentifier:(DEIdentifier)identifier
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _libraryInstance = instance;
  _connectedToPort = port;
  _connectToInsertedPortTag = connectedToInsertedPortTag;
  _suggested = isSuggestedPatch;
  _replacingPatchIdentifier = identifier;
  return self;
}

- (DEPatchInsertionBehavior)insertionBehavior
{
  return DEPatchInsertionBehaviorEditorDriven;
}

- (DEPatchInsertionPosition)insertionPosition
{
  return DEPatchInsertionPositionAtMousePosition;
}

- (void)prepareForInsertionWithPatchEditorInterface:(id<DEPatchEditorInsertionInterface>)patchEditorInterface
{
  _insertionInterface = patchEditorInterface;
  _beforeInsertionModel = patchEditorInterface.currentContainerInsertionModel;
  _currentState = nil;
}

- (nullable DEPatchInsertionState *)currentInsertionState:(id<DEPatchEditorInsertionInterface>)patchEditorInterface
                                        insertionPosition:(CGPoint)insertionPoint
{
  DEInsertionModel *const beforeInsertionModel = _beforeInsertionModel;
  if (!beforeInsertionModel) {
    return nil;
  }

  if (!_currentState) {
    if (!_libraryInstance.instance) {
      // Just return our before insertion model if this happens
      return [[DEPatchInsertionState alloc] initWithInsertionModel:beforeInsertionModel
                                                  isSuggestedPatch:NO
                                         autolayoutInsertedPatches:NO
                                          insertedPatchIdentifiers:@[]];
    }

    DEPatchEditorInsertionContext *const context = patchEditorInterface.insertionContext;
    if (!context) {
      return nil;
    }

    DEInsertionModel *finalInsertionModel = beforeInsertionModel;
    // Ensure this patch is positioned at the right point
    if (_replacingPatchIdentifier != DEIdentifierInvalid) {
      // Replace case, use the replace APIs for an accurate preview
      DEPatchInstance *const instance =
        [finalInsertionModel.patch.patchGraph findPatchWithIdentifier:_replacingPatchIdentifier];
      _libraryInstance.instance = [_libraryInstance.instance modelWithPosition:instance.editorData.position];
      DEPatchContainer *container = _beforeInsertionModel.patch;
      container = [container modelByReplacingPatch:instance withPatch:_libraryInstance.instance];
      finalInsertionModel = [finalInsertionModel insertionModelWithPatch:container];
      // Update this too so next time we can find it from the before insertion model
      _replacingPatchIdentifier = _libraryInstance.instance.identifier;
    } else {
      // Adjust position based on the left edge of the existing patch and the width of the patch being inserted when connecting to an input port
      CGPoint adjustedInsertionPoint = insertionPoint;
      if (_connectedToPort) {
        __block BOOL isInputPort = NO;
        [_beforeInsertionModel.patch
          findPortIdentifier:_connectedToPort.identifier
                   withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                     isInputPort = isInput;
                   }];

        if (isInputPort) {
          // Get the existing patch that owns the port
          __block DEPatchInstance *existingPatch = nil;
          [_beforeInsertionModel.patch
            findPortIdentifier:_connectedToPort.identifier
                     withBlock:^(DEPortModel *port, DEPatchInstance *owner, BOOL isInput, NSUInteger idx) {
                       existingPatch = owner;
                     }];

          // Calculate the width of the patch being inserted
          Class layoutClass = [DEPatchViewLayout layoutForPatch:_libraryInstance.instance];
          DEPatchViewLayout *insertedPatchLayout =
            [[layoutClass alloc] initWithPatch:_libraryInstance.instance
                                        origin:CGPointZero
                                          size:CGSizeZero
                                         title:nil
                                      subtitle:nil
                                      typeName:nil
                                 prototypeName:_libraryInstance.instance.prototype
                                layoutDelegate:nil];

          CGFloat insertedPatchWidthInGrid = insertedPatchLayout.frame.size.width / deGrid;

          if (existingPatch) {
            CGFloat existingPatchLeftEdge = existingPatch.editorData.position.x;
            adjustedInsertionPoint.x =
              existingPatchLeftEdge - insertedPatchWidthInGrid - [DEStyle patchEditorXGridOffset];
          }
        }
      }

      _libraryInstance.instance = [_libraryInstance.instance modelWithPosition:adjustedInsertionPoint];
      // Insertion case
      finalInsertionModel =
        [finalInsertionModel insertPatchFromLibrary:_libraryInstance
                                       patchLibrary:context.patchLibrary
                            connectedToExistingPort:_connectedToPort
                         connectedToInsertedPortTag:_connectToInsertedPortTag
          preventInsertionBetweenExistingConnection:context.preventInsertionBetweenExistingConnection
                               baseStaticPortValues:context.portValuesManager.staticPortValues
                             wirelessBroadcastState:context.wirelessBroadcastState
                                    parentHierarchy:nil
                                              focus:_beforeInsertionModel.focus
                                     mutationSource:DEMutationSourceUnknown
                                         mainLookup:context.modelController.mainLookup];
    }

    // Update the name of wireless broadcasters.
    if ([_libraryInstance.instance.prototype isEqualToString:DEPatchPrototypeWirelessBroadcaster]) {
      finalInsertionModel =
        [finalInsertionModel customNamedBroadcasterForPatch:_libraryInstance.instance
                                                 nameLookup:context.modelController.prototypeNameLookup
                                                       port:_connectedToPort];
    }
    _currentState = [[DEPatchInsertionState alloc] initWithInsertionModel:finalInsertionModel
                                                         isSuggestedPatch:_suggested
                                                autolayoutInsertedPatches:NO /* Not necessary for a single patch */
                                                 insertedPatchIdentifiers:@[ @(_libraryInstance.instance.identifier) ]];
  }
  return _currentState;
}

- (void)commitInsertionWithState:(DEPatchInsertionState *)state
              insertionInterface:(id<DEPatchInsertionInterface>)insertionInterface
{
  // check if Patch Model is Wireless Broadcaster to auto-focus the name
  DEInsertionModel *insertionModel = state.insertionModel;
  BOOL isWirelessBroadcaster = [_libraryInstance.instance isWirelessBroadcaster];
  if (isWirelessBroadcaster) {
    insertionModel =
      [insertionModel insertionModelWithFocus:[DEEditorFocus graphPatchTitle:_libraryInstance.instance.identifier]];
  }
  // Perform the actual insertion
  [insertionInterface insertPatch:_libraryInstance.instance withInsertionModel:insertionModel priorityRenderer:nil];
}

- (void)_invalidateCurrentState
{
  _currentState = nil;
  // Notify that our insertion state has changed
  [_insertionInterface updateInsertionModel];
}

- (void)updateSelectionState:(id<DEPatchPickerSectionSelectionState>)selectionState
{
  // no-op for this API right now, it's handled directly by the call below
}

- (void)updateInsertionLibraryInstance:(DELibraryInstance)instance
            connectedToInsertedPortTag:(nullable NSNumber *)connectedToInsertedPortTag
                      isSuggestedPatch:(BOOL)suggestedPatch
                   replacingIdentifier:(DEIdentifier)identifier
{
  _libraryInstance = instance;
  _suggested = suggestedPatch;
  _connectToInsertedPortTag = connectedToInsertedPortTag;
  _replacingPatchIdentifier = identifier;
  [self _invalidateCurrentState];
}

- (void)stopPreviewingInsertion
{
  _libraryInstance = {};
  _suggested = NO;
  _connectToInsertedPortTag = nil;
  _replacingPatchIdentifier = DEIdentifierInvalid;
  [self _invalidateCurrentState];
}

- (void)insertionWillBeCommitted
{
  // no-op
}

- (void)insertionWasCancelled
{
  // no-op
}

- (void)insertionFinished
{
  // no-op
}

@end
