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
#import <Utils/DDefines.h>

@class DEPatchInstance;
@class DEPortModel;
@class DEValue;
@protocol DEInspectorLayerPortLayoutInfoProvider;
@protocol DEMainLookup;

NS_ASSUME_NONNULL_BEGIN

@interface DEInspectorLayerPortLayoutInfo : NSObject

D_INIT_AND_NEW_UNAVAILABLE

@property (nonatomic, readonly) BOOL layoutEnabled;
@property (nonatomic, readonly) BOOL supportsAutosizing;

/// Returns an object with layout information about the layer port.
- (instancetype)initWithPatchInstance:(DEPatchInstance *)patchInstance
                              forPort:(DEPortModel *)portModel
                             provider:(id<DEInspectorLayerPortLayoutInfoProvider>)provider;
@end

@protocol DEInspectorLayerPortLayoutInfoProvider <NSObject>

- (DEPatchInstance *)patchInstanceForPort:(DEPortModel *)portModel;
- (DEPatchInstance *)patchInstanceForPortIdentifier:(DEIdentifier)portIdentifier;

- (DEValue *)valueForPort:(DEPortModel *)portModel;
- (DEValue *)valueForPort:(DEPortModel *)portModel component:(NSUInteger)component;

- (nullable id<DEMainLookup>)mainLookup;
@end

NS_ASSUME_NONNULL_END
