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

#ifndef DE_DEAllConnectionsView_h
#define DE_DEAllConnectionsView_h

#include <map>

#import <DEView/DEView.h>
#import <Model/DEIdentifier.h>
#import <Utils/DDefines.h>
#import <ViewUtils/DEConnectionView.h>

#import "DEPatchEditorView.h"

NS_ASSUME_NONNULL_BEGIN

@class DEConnectionModel;

@interface DEAllConnectionsView : DEView

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithFrame:(NSRect)frameRect NS_DESIGNATED_INITIALIZER;
D_INIT_WITH_CODER_UNAVAILABLE

@property (nonatomic, copy) NSArray<NSNumber *> *selectedPatches;

// Array of DEConnectionModels
@property (nonatomic, copy) NSArray<DEConnectionModel *> *connections;
@property (nonatomic, copy) NSArray<DEConnectionModel *> *backwardsEdges;
@property (nonatomic, copy) NSArray<NSNumber *> *errorPatches;
@property (nonatomic, copy) NSArray<NSNumber *> *insertedPatches;
@property (nonatomic, assign) BOOL hideInsertedConnections;
@property (nonatomic, assign) BOOL highlightBackwardsEdges;
@property (nonatomic, assign) DEConnectionStyle connectionStyle;
@property (nonatomic, copy) NSSet<NSNumber *> *loopedPorts;
@property (nonatomic) BOOL considerLastClickedPoint;
@property (nullable, nonatomic, copy) DEConnectionModel *highlightedConnection;
@property (nullable, nonatomic, copy) DEConnectionModel *highlightedConnectionForRectIntersection;

// Used so that we can show the popover and so that we can observe
// port location changes and also get the port locations
@property (nonatomic, weak) DEPatchEditorView *patchEditorView;

- (void)selectCableAtPoint:(NSPoint)point;
- (void)highlightCableIfIntersectsRectangle:(CGRect)patchRect;
- (void)updateWithFocus:(nullable DEEditorFocus *)focus;
- (void)prepareForLayoutAnimation;
- (void)animatePreparedLayoutWithDuration:(NSTimeInterval)duration;
- (void)cancelPreparedLayoutAnimation;

@end

NS_ASSUME_NONNULL_END
#endif // DE_DEAllConnectionsView_h
