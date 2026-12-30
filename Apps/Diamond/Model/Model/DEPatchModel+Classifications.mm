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

#import "DEPatchModel+Classifications.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <Model/DECommonPorts.h>
#import <Model/DEConnectionModel.h>
#import <Model/DELayer.h>
#import <Model/DELayer+Utils.h>
#import <Model/DEMainLookup.h>
#import <Model/DEPatchEditorData.h>
#import <Model/DEPatchEditorDataLibraryInfo.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/DDefines.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <diamond/foundation/builtins.h>
#import <diamond/foundation/types.h>

#import "DECommonPatches.h"
#import "DEWirelessBroadcastState.h"

static BOOL DEPatchPrototypeIsScreen(NSString *prototype)
{
  return [DEPatchPrototypeScreens() containsObject:prototype];
}

@implementation DEPatchInstance (Classifications)

#pragma mark - public methods

- (BOOL)isCopyable
{
  // Group inputs and outputs should not be copied. Once we have logic to
  // duplicate the ports, we can stop blocking this.
  if (self.isGroupInputOrOutput) {
    return NO;
  }

  // It doesn't make sense to copy wireless broadcasters because the broadcaster's
  // name would be the same, which is confusing.
  if (self.isWirelessBroadcaster) {
    return NO;
  }

  // Ephemeral patches should not be copied.
  if (self.isPatchEphemeral) {
    return NO;
  }

  return YES;
}

- (BOOL)isVirtualLayer
{
  return DEPatchPrototypeIsVirtualSublayer(self.prototype);
}

- (BOOL)canContainChildLayers:(nullable id<DEMainLookup>)mainLookup
{
  if ([self.prototype isEqualToString:DEPatchPrototypeLayerGroup] ||
      [self.prototype isEqualToString:DEPatchPrototypeYogaGroup] ||
      [self.prototype isEqualToString:DEPatchPrototypeSublayerContainer] ||
      [self.prototype isEqualToString:DEPatchPrototypePerspectiveGroup] ||
      [self.prototype isEqualToString:DEPatchPrototypeView3DLayer] ||
      [self.prototype isEqualToString:DEPatchPrototypeGroup3DLayer] ||
      [self.prototype isEqualToString:DEPatchPrototypeShaderLayer] ||
      [self.prototype isEqualToString:DEPatchPrototypeReflectiveContainer] ||
      [self.prototype isEqualToString:DEPatchPrototypeReflectiveElement]) {
    return YES;
  }
  DEComponentInstance *componentInstance = DESafeCastToClass(self, DEComponentInstance);
  DEComponent *main = DESafeCastToClass(self, DEComponent);
  if (componentInstance) {
    main = [mainLookup componentForInstance:componentInstance];
  }
  return main.type == DEPatchTypeLayer && ([main findSublayerContainer] != nil);
}

- (BOOL)isLayerBinding
{
  return DEPatchPrototypeIsLayerBinding(self.prototype);
}

- (BOOL)isCombiner
{
  return DEPatchPrototypeIsCombiner(self.prototype);
}

- (BOOL)isLayerBindingOrCombiner
{
  return [self isLayerBinding] || [self isCombiner];
}

- (BOOL)shouldShowSubtitleInPatch
{
  static NSSet<NSString *> *subtitleBlocklist = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    subtitleBlocklist = [NSSet setWithObjects:DEPatchPrototypeSplitter,
                                              DEPatchPrototypeGroupInput,
                                              DEPatchPrototypeGroupOutput,
                                              DEPatchPrototypeWirelessBroadcaster,
                                              DEPatchPrototypeWirelessReceiver,
                                              DEPatchPrototypeSound,
                                              DEPatchPrototypeVideo,
                                              DEPatchPrototypeLottieAnimation,
                                              DEPatchPrototypeImage,
                                              nil];
  });

  if ([self isLayerBindingOrCombiner] || [subtitleBlocklist containsObject:self.prototype]) {
    return NO;
  }
  return YES;
}

- (BOOL)isLayerOutput
{
  return [self.prototype isEqualToString:DEPatchPrototypeLayerOutput];
}

- (BOOL)isLayer
{
  return diamond::engine::isLayerBuiltin((diamond::engine::Builtin)self.builtin);
}

- (DEPortModel *)wirelessBroadcasterPort
{
  if ([self.prototype isEqualToString:DEPatchPrototypeWirelessBroadcaster]) {
    return [self findOutputPortWithTag:DEWirelessPortTagResult];
  }

  // Default to the first output
  return self.outputs.firstObject;
}

- (BOOL)isSublayerContainer
{
  return [self.prototype isEqualToString:DEPatchPrototypeSublayerContainer];
}

- (BOOL)shouldContainVirtualSublayer
{
  return [self isSublayerContainer];
}

- (BOOL)isHiddenVecBindingPatch
{
  return (
    [self.prototype isEqualToString:DEPatchPrototypeVec4] || [self.prototype isEqualToString:DEPatchPrototypePoint3D] ||
    [self.prototype isEqualToString:DEPatchPrototypePoint] || [self.prototype isEqualToString:DEPatchPrototypeSpacing]);
}

- (BOOL)isLocalWirelessBroadcaster
{
  return [self isWirelessBroadcaster] && self.editorData.variableScope == DEPatchEditorDataVariableScope::Local;
}

- (BOOL)isLocalWirelessReceiver
{
  return [self isWirelessReceiver] && self.editorData.variableScope == DEPatchEditorDataVariableScope::Local;
}

- (BOOL)isGlobalWirelessReceiver
{
  return [self isWirelessReceiver] && self.editorData.variableScope == DEPatchEditorDataVariableScope::Global;
}

- (BOOL)isGlobalWirelessBroadcaster
{
  return [self isWirelessBroadcaster] && self.editorData.variableScope == DEPatchEditorDataVariableScope::Global;
}

- (BOOL)isWirelessReceiver
{
  return [self.prototype isEqualToString:DEPatchPrototypeWirelessReceiver];
}

- (BOOL)isWirelessBroadcaster
{
  // Add more prototype checks here if you want other patches to be able to vend values wirelessly
  return [self.prototype isEqualToString:DEPatchPrototypeWirelessBroadcaster];
}

- (BOOL)isGroupInputOrOutput
{
  return self.isGroupInput || self.isGroupOutput;
}

- (BOOL)isGroupInput
{
  return [self.prototype isEqualToString:DEPatchPrototypeGroupInput];
}

- (BOOL)isGroupOutput
{
  return [self.prototype isEqualToString:DEPatchPrototypeGroupOutput];
}

- (BOOL)isComment
{
  return [self.prototype isEqualToString:DEPatchPrototypeComment];
}

- (BOOL)isGroup
{
  return [self.prototype isEqualToString:DEPatchPrototypeLayerGroup];
}

- (BOOL)is3DSceneGroup
{
  return [self.prototype isEqualToString:DEPatchPrototypePerspectiveGroup];
}

- (BOOL)isReflectiveContainer
{
  return [self.prototype isEqualToString:DEPatchPrototypeReflectiveContainer];
}

- (BOOL)isReflectiveElement
{
  return [self.prototype isEqualToString:DEPatchPrototypeReflectiveElement];
}

- (BOOL)isReusableComponentContainer
{
  // Reusable as root when creating a component from a single grouped layer.
  // Keep in sync with canContainChildLayers: for container types that have
  // explicit visual grouping semantics. YogaGroup is intentionally omitted here
  // - it's deprecated (builtin.layer.yoga) and upgraded to LayerGroup via
  // DEPatchUpgradeUtils, so it never appears in new docs.
  return [self.prototype isEqualToString:DEPatchPrototypeLayerGroup] ||
    [self.prototype isEqualToString:DEPatchPrototypePerspectiveGroup] ||
    [self.prototype isEqualToString:DEPatchPrototypeView3DLayer] ||
    [self.prototype isEqualToString:DEPatchPrototypeGroup3DLayer] ||
    [self.prototype isEqualToString:DEPatchPrototypeReflectiveContainer] ||
    [self.prototype isEqualToString:DEPatchPrototypeReflectiveElement];
}

- (BOOL)supportsAspectRatioConstraining
{
  static NSSet<NSString *> *supportsAspectRatioConstraining = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    supportsAspectRatioConstraining = [NSSet setWithObjects:DEPatchPrototypeLayerGroup,
                                                            DEPatchPrototypeRectangleLayer,
                                                            DEPatchPrototypeEllipse,
                                                            DEPatchPrototypeHitArea,
                                                            DEPatchPrototypeImageLayer,
                                                            DEPatchPrototypeVideoLayer,
                                                            DEPatchPrototypeKeyframes1Layer,
                                                            DEPatchPrototypeKeyframesLayer,
                                                            DEPatchPrototypeViewfinderLayer,
                                                            DEPatchPrototypeParticleLayer,
                                                            DEPatchPrototypeStaticMapLayer,
                                                            DEPatchPrototypeMapViewLayer,
                                                            DEPatchPrototypeLottieLayer,
                                                            nil];
  });

  return [supportsAspectRatioConstraining containsObject:self.prototype];
}

- (BOOL)isMediaPatch
{
  return ([self.prototype isEqualToString:DEPatchPrototypeImage] ||
          [self.prototype isEqualToString:DEPatchPrototypeVideo] ||
          [self.prototype isEqualToString:DEPatchPrototypeSound] ||
          [self.prototype isEqualToString:DEPatchPrototypeKeyframes] ||
          [self.prototype isEqualToString:DEPatchPrototypeLottieAnimation] ||
          [self.prototype isEqualToString:DEPatchPrototypeSparkEffect] ||
          [self.prototype isEqualToString:DEPatchPrototypeModel3D]);
}

- (BOOL)isProducer
{
  if ([self.prototype isEqualToString:DEPatchPrototypeInteraction] ||
      [self.prototype isEqualToString:DEPatchPrototypeGesture] ||
      [self.prototype isEqualToString:DEPatchPrototypePopSwitch] ||
      [self.prototype isEqualToString:DEPatchPrototypeScroll] ||
      [self.prototype isEqualToString:DEPatchPrototypeNewScroll] ||
      [self.prototype isEqualToString:DEPatchPrototypeCamera] ||
      [self.prototype isEqualToString:DEPatchPrototypeMicrophone] ||
      [self.prototype isEqualToString:DEPatchPrototypeKeyboard] ||
      [self.prototype isEqualToString:DEPatchPrototypeHover] ||
      [self.prototype isEqualToString:DEPatchPrototypeLayerOutput] ||
      [self.prototype isEqualToString:DEPatchPrototypeDrag] ||
      [self.prototype isEqualToString:DEPatchPrototypeDeviceMotion] ||
      [self.prototype isEqualToString:DEPatchPrototypeWebSocketReceive]) {
    return YES;
  }
  return self.visibleInputs.count == 0 && self.visibleOutputs.count != 0;
}

- (BOOL)isConsumer
{
  if ([self.prototype isEqualToString:DEPatchPrototypeLayerBinding] ||
      [self.prototype isEqualToString:DEPatchPrototypeCombiner]) {
    return YES;
  }
  return self.visibleInputs.count != 0 && self.visibleOutputs.count == 0;
}

- (BOOL)isLoopPatch
{
  return [self.prototype hasPrefix:DEPatchPrototypeLoopOldPrefix] ||
    [self.prototype hasPrefix:DEPatchPrototypeLoopNewPrefix];
}

- (BOOL)isDataKitOrGraphQL
{
  return [self.prototype hasPrefix:DEPatchPrototypeDataKit] || [self.prototype isEqualToString:DEPatchPrototypeGraphQL];
}

- (BOOL)isDataPatch
{
  return [self.prototype isEqualToString:DEPatchPrototypeNetworkRequest] ||
    [self.prototype isEqualToString:DEPatchPrototypeGraphQL] ||
    [self.prototype isEqualToString:DEPatchPrototypeSettingsJSON] ||
    [self.prototype hasPrefix:DEPatchPrototypeStructuredPrefix] ||
    [self.prototype hasPrefix:DEPatchPrototypeDataPrefix] ||
    [self.prototype hasPrefix:DEPatchPrototypeWebSocketConnect]
    // This is a subset of specific patches around a certain feature but they
    // should be included in our larger set here
    || [self isDataKitOrGraphQL];
}

- (BOOL)shouldBeInsertedWithParentSize
{
  // Groups should auto size to parents
  return [self.prototype isEqualToString:DEPatchPrototypeLayerGroup] ||
    [self.prototype isEqualToString:DEPatchPrototypeYogaGroup] ||
    [self.prototype isEqualToString:DEPatchPrototypeViewfinderLayer];
}

- (BOOL)isStylableWithDesignSystem
{
  return [self.prototype isEqualToString:DEPatchPrototypeTextLayer];
}

- (BOOL)isInteraction
{
  // We use this when we query to graph for interaction information. Eventually we may have multiple types of patches to consider as interaction so this will future proof that
  return [self.prototype isEqualToString:DEPatchPrototypeInteraction] ||
    [self.prototype isEqualToString:DEPatchPrototypeGesture] ||
    [self.prototype isEqualToString:DEPatchPrototypeNewScroll] ||
    [self.prototype isEqualToString:DEPatchPrototypeHover] || [self.prototype isEqualToString:DEPatchPrototypeDrag] ||
    [self.prototype isEqualToString:DEPatchPrototypeDoubleTap] ||
    [self.prototype isEqualToString:DEPatchPrototypeLongPress] ||
    [self.prototype isEqualToString:DEPatchPrototypePopSwitch];
}

- (BOOL)isLocalComponent
{
  return DEPatchPrototypeLocalComponent(self.prototype);
}

- (BOOL)isUnlinkedFromLibrary
{
  // Unlinked if we have a reference to an unlinked prototype AND our current prototype does not match.
  return self.editorData.unlinkedPrototype.length > 0 &&
    ![self.prototype isEqualToString:self.editorData.unlinkedPrototype];
}

- (BOOL)isText
{
  return [self.prototype isEqualToString:DEPatchPrototypeTextLayer] ||
    [self.prototype isEqualToString:DEPatchPrototypeTextInputLayer];
}

- (BOOL)isJavaScript
{
  return [self.prototype isEqualToString:DEPatchPrototypeJavascript] ||
    [self.prototype isEqualToString:DEPatchPrototypeJavascriptExpression];
}

- (BOOL)patchHasEditor
{
#if ORIGAMI_TARGET_STUDIO && TARGET_OS_OSX
  return [self.prototype isEqualToString:DEPatchPrototypeJavascriptExpression] ||
    [self.prototype isEqualToString:DEPatchPrototypeShaderLayer] || [self isPatchBuilder];
#endif
  return NO;
}

- (BOOL)isPatchBuilder
{
  // Studio macOS builds should treat builtin.javascript as the Patch Builder in both internal and external builds.
#if ORIGAMI_TARGET_STUDIO && TARGET_OS_OSX
  return [self.prototype isEqualToString:DEPatchPrototypeJavascript];
#endif
  return NO;
}

- (BOOL)supportsAutosizingWithLayoutEnabled:(BOOL)layoutEnabled
{
  return [self _canAutoSizeAlways] || (layoutEnabled && [self canAutoSizeOnlyWhenLayoutIsEnabled]);
}

- (BOOL)canAutoSizeOnlyWhenLayoutIsEnabled
{
  static NSSet<NSString *> *canAutoSize = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    canAutoSize = [NSSet setWithObjects:DEPatchPrototypeLayerGroup, DEPatchPrototypeSublayerContainer, nil];
  });

  return [canAutoSize containsObject:self.prototype];
}

- (BOOL)isArtboard
{
  return DEPatchPrototypeIsScreen(self.prototype) || DEPatchPrototypeIsScreen(self.editorData.unlinkedPrototype);
}

- (BOOL)isComponent
{
  DEReportMustFix(@"This must be overridden in subclasses.");
  return NO;
}

- (BOOL)isHidden
{
  return (self.editorData && self.editorData.hidden);
}

- (BOOL)isVisibleGraphPatch
{
  return (self.type == DEPatchTypeNormal && !self.isHidden);
}

- (BOOL)isDeviceAPIBuiltin
{
  return NO;
}

- (BOOL)isBoringBuiltin
{
  return NO;
}

- (BOOL)isLayerInfo
{
  return NO;
}

- (BOOL)isOptionEquals
{
  return NO;
}

- (BOOL)hasFixedFirstPort
{
  return NO;
}

- (BOOL)isLayoutSystemContainer:(id<DEMainLookup>)mainLookup
{
  // Anything that can have children and has a port to enable layout can be considered a layout container
  return
    [self canContainChildLayers:mainLookup] && [self findInputPortWithTag:DELayerPortTag::FlexLayoutEnabled] != nil;
}

#pragma mark - private methods

- (BOOL)_canAutoSizeAlways
{
  static NSSet<NSString *> *canAutoSize = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    canAutoSize = [NSSet setWithObjects:DEPatchPrototypeTextLayer,
                                        DEPatchPrototypeImageLayer,
                                        DEPatchPrototypeVideoLayer,
                                        DEPatchPrototypeHLSLayer,
                                        DEPatchPrototypeKeyframes1Layer,
                                        DEPatchPrototypeKeyframesLayer,
                                        DEPatchPrototypeParticleLayer,
                                        DEPatchPrototypeShapeLayer,
                                        DEPatchPrototypeStaticMapLayer,
                                        DEPatchPrototypeMapViewLayer,
                                        DEPatchPrototypeLottieLayer,
                                        nil];
  });
  return [canAutoSize containsObject:self.prototype];
}

@end

@implementation DEBuiltinInstance (Classifications)

- (BOOL)isComponent
{
  return NO;
}

- (BOOL)isDeviceAPIBuiltin
{
  const diamond::engine::Builtin patchBuiltin = static_cast<diamond::engine::Builtin>(self.builtin);
  D_NON_EXHAUSTIVE_SWITCH_BEGIN
  switch (patchBuiltin) {
    case diamond::engine::Builtin::CAMERA:
    case diamond::engine::Builtin::MICROPHONE:
    case diamond::engine::Builtin::MOTION:
    case diamond::engine::Builtin::GAME_CONTROLLER:
    case diamond::engine::Builtin::DEVICE_BUTTON:
    case diamond::engine::Builtin::FACE_DETECTION:
    case diamond::engine::Builtin::SOUND_PLAYER:
    case diamond::engine::Builtin::VIDEO_LAYER:
    case diamond::engine::Builtin::PARTICLE_LAYER:
    case diamond::engine::Builtin::STATIC_MAP_LAYER:
    case diamond::engine::Builtin::MAP_VIEW_LAYER:
    case diamond::engine::Builtin::HAPTIC_PLAYER:
    case diamond::engine::Builtin::NETWORK_REQUEST:
    case diamond::engine::Builtin::PHOTO_LIBRARY:
    case diamond::engine::Builtin::PHOTO_ALBUMS:
    case diamond::engine::Builtin::AUDIO_METERING:
    case diamond::engine::Builtin::GPS:
    case diamond::engine::Builtin::MOUSE_CURSOR:
    case diamond::engine::Builtin::QR_DETECTION:
    case diamond::engine::Builtin::OPEN_URL:
    case diamond::engine::Builtin::WEBSOCKET_CONNECT:
    case diamond::engine::Builtin::WEBSOCKET_SEND:
    case diamond::engine::Builtin::WEBSOCKET_RECEIVE:
    case diamond::engine::Builtin::BLUETOOTH_MANAGER:
    case diamond::engine::Builtin::BLUETOOTH_DEVICE:
    case diamond::engine::Builtin::BLUETOOTH_SEND:
    case diamond::engine::Builtin::BLUETOOTH_RECEIVE:
      return YES;
    default:
      return NO;
  }
  D_NON_EXHAUSTIVE_SWITCH_END
}

- (BOOL)isBoringBuiltin
{
  const diamond::engine::Builtin patchBuiltin = static_cast<diamond::engine::Builtin>(self.builtin);
  D_NON_EXHAUSTIVE_SWITCH_BEGIN
  switch (patchBuiltin) {
    case diamond::engine::Builtin::SPLITTER:
    case diamond::engine::Builtin::COMMENT:
    case diamond::engine::Builtin::DO_NOTHING:
    case diamond::engine::Builtin::MAKE_VEC2:
    case diamond::engine::Builtin::MAKE_VEC3:
    case diamond::engine::Builtin::MAKE_VEC4:
    case diamond::engine::Builtin::GET_VEC2:
    case diamond::engine::Builtin::GET_VEC3:
    case diamond::engine::Builtin::GET_VEC4:
      return YES;
    default:
      return NO;
  }
  D_NON_EXHAUSTIVE_SWITCH_END
}

- (BOOL)isLayerInfo
{
  return [self.prototype isEqualToString:DEPatchPrototypeLayerInfo];
}

- (BOOL)isOptionEquals
{
  return [self.prototype isEqualToString:DEPatchPrototypeOptionEquals] ||
    [self.prototype isEqualToString:DEPatchPrototypeOptionEquals2];
}

- (BOOL)hasFixedFirstPort
{
  return self.isOptionEquals || [self.prototype isEqualToString:DEPatchPrototypeOptionPicker];
}

@end

@implementation DEBuiltin (Classifications)

- (BOOL)isComponent
{
  return NO;
}

@end

@implementation DEComponentInstance (Classifications)

- (BOOL)isComponent
{
  return YES;
}

@end

@implementation DEPatchContainer (Classifications)

- (BOOL)isVirtualLayer
{
  return DEPatchPrototypeIsVirtualSublayer(self.prototype);
}

- (BOOL)isLayer
{
  return diamond::engine::isLayerBuiltin((diamond::engine::Builtin)self.builtin);
}

- (BOOL)isLocalComponent
{
  return DEPatchPrototypeLocalComponent(self.prototype);
}

- (BOOL)isArtboard
{
  return DEPatchPrototypeIsScreen(self.prototype) || DEPatchPrototypeIsScreen(self.editorData.unlinkedPrototype);
}

- (BOOL)supportsCanvasActions
{
  DEReportMustFix(@"Method supportsCanvasActions should be overridden in subclass.");
  return NO;
}

- (DEPatchContainerType)containerType
{
  if (self.isRoot) {
    return DEPatchContainerTypeRoot;
  } else if (self.isLocalComponent) {
    return DEPatchContainerTypeLocalComponent;
  } else {
    return DEPatchContainerTypeExternalComponent;
  }
}

@end

@implementation DERoot (Classifications)

- (BOOL)supportsCanvasActions
{
  return YES;
}

@end

@implementation DEComponent (Classifications)

- (BOOL)isComponent
{
  return YES;
}

- (BOOL)supportsCanvasActions
{
  return self.isLayer; // Only layer components support canvas actions.
}

@end
