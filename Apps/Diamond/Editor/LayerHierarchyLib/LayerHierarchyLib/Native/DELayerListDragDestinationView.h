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

#import <Model/DEIdentifier.h>
#import <Utils/DDefines.h>
#import <ViewUtils/DEDragDestinationView.h>

@protocol DEEditorControllerInterface;

NS_ASSUME_NONNULL_BEGIN

@interface DELayerListDragDestinationView : DEDragDestinationView

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (instancetype)initWithFrame:(CGRect)frame NS_UNAVAILABLE;

- (instancetype)initWithEditor:(nullable id<DEEditorControllerInterface>)editor
                         frame:(CGRect)frame NS_DESIGNATED_INITIALIZER;

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
       parentLayerIdentifier:(DEIdentifier)parentLayerIdentifier
                  childIndex:(NSUInteger)childIndex;

@end

NS_ASSUME_NONNULL_END
