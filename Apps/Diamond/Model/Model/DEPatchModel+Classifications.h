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

#import <Model/DEPatchModel.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, DEPatchContainerType) {
  DEPatchContainerTypeRoot,
  DEPatchContainerTypeLocalComponent,
  DEPatchContainerTypeExternalComponent,
};

@protocol DEMainLookup;

@interface DEPatchInstance (Classifications)

/// Whether the patch can be copied.
- (BOOL)isCopyable;

- (BOOL)isVirtualLayer;

- (BOOL)canContainChildLayers:(nullable id<DEMainLookup>)mainLookup;

- (BOOL)shouldShowSubtitleInPatch;

- (BOOL)isLayerBinding;

- (BOOL)isCombiner;

- (BOOL)isLayerBindingOrCombiner;

- (BOOL)isLayerOutput;

- (BOOL)isLayer;

- (DEPortModel *)wirelessBroadcasterPort;

- (BOOL)isSublayerContainer;

- (BOOL)shouldContainVirtualSublayer;

- (BOOL)isHiddenVecBindingPatch;

- (BOOL)isLocalWirelessBroadcaster;

- (BOOL)isLocalWirelessReceiver;

- (BOOL)isGlobalWirelessReceiver;

- (BOOL)isGlobalWirelessBroadcaster;

- (BOOL)isWirelessReceiver;

- (BOOL)isWirelessBroadcaster;

- (BOOL)isGroupInputOrOutput;

- (BOOL)isGroupOutput;

- (BOOL)isGroupInput;

- (BOOL)isComment;

- (BOOL)isGroup;

- (BOOL)is3DSceneGroup;

- (BOOL)isReflectiveContainer;

- (BOOL)isReflectiveElement;

/// Whether this patch is a container that can be reused as the root of a layer
/// component (Group, 3D Scene Group, Reflective Container/Element). If the
/// component being created has a single such container as its only child we
/// reuse it instead of wrapping it in a new Group. YogaGroup is deprecated
/// (builtin.layer.yoga) and upgraded to LayerGroup, so excluded.
- (BOOL)isReusableComponentContainer;

- (BOOL)supportsAspectRatioConstraining;

- (BOOL)isMediaPatch;

- (BOOL)isProducer;

- (BOOL)isConsumer;

- (BOOL)isLoopPatch;

/// These patches are part of the original concept of DataKit, which includes
/// the DataKit patch itself and the GraphQL patches
- (BOOL)isDataKitOrGraphQL;

- (BOOL)isDataPatch;

- (BOOL)shouldBeInsertedWithParentSize;

- (BOOL)isStylableWithDesignSystem;

- (BOOL)isInteraction;

- (BOOL)isLocalComponent;

/// Whether this patch was unlinked from a previous prototype.
- (BOOL)isUnlinkedFromLibrary;

- (BOOL)isText;

- (BOOL)isJavaScript;

- (BOOL)patchHasEditor;

- (BOOL)isPatchBuilder;

// The inspector now shows Auto as an autocomplete option for certain layers, so
// include them here if they understand the concept of an intrinsic content size
// (e.g. Images/Videos/Text)
- (BOOL)supportsAutosizingWithLayoutEnabled:(BOOL)layoutEnabled;

- (BOOL)canAutoSizeOnlyWhenLayoutIsEnabled;

- (BOOL)isArtboard;

- (BOOL)isComponent;

- (BOOL)isHidden;

// If the patch is visible in the graph patch and not hidden
- (BOOL)isVisibleGraphPatch;

- (BOOL)isDeviceAPIBuiltin;

// A Boring builtin is a patch which have no effect on execution or that is
// created automatically when making bindings for example.
- (BOOL)isBoringBuiltin;

- (BOOL)isLayerInfo;

- (BOOL)isLayoutSystemContainer:(id<DEMainLookup>)mainLookup;

- (BOOL)isOptionEquals;

- (BOOL)hasFixedFirstPort;

@end

@interface DEBuiltinInstance (Classifications)

- (BOOL)isComponent;
- (BOOL)isDeviceAPIBuiltin;
- (BOOL)isBoringBuiltin;
- (BOOL)isLayerInfo;
- (BOOL)isOptionEquals;
/// Certain patches have a fixed first port even when they are variant count.
- (BOOL)hasFixedFirstPort;
@end

@interface DEBuiltin (Classifications)
- (BOOL)isComponent;
@end

@interface DEComponentInstance (Classifications)
- (BOOL)isComponent;
@end

@interface DEPatchContainer (Classifications)

- (BOOL)isVirtualLayer;

- (BOOL)isLayer;

- (BOOL)isLocalComponent;

/// Whether the container can be used in canvas.
- (BOOL)supportsCanvasActions;

- (DEPatchContainerType)containerType;

- (BOOL)isArtboard;

@end

@interface DERoot (Classifications)
- (BOOL)supportsCanvasActions;
@end

@interface DEComponent (Classifications)
- (BOOL)isComponent;
- (BOOL)supportsCanvasActions;
@end

NS_ASSUME_NONNULL_END
