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

#import "DECanvasPropertyValues.h"

#import <DEDevice/DEDeviceInfo.h>
#import <EditorLib/DERendererInspector+Utils.h>
#import <EditorUtils/DECanvasProperty.h>
#import <Model/DEPatchGraph.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEPortModel.h>
#import <Model/DEValue.h>

#import "DECanvasLayerModel.h"

NS_ASSUME_NONNULL_BEGIN

@implementation DECanvasPropertyValues {
  DEPatchContainer *_Nullable _patch;
  NSDictionary<NSNumber *, DEValue *> *_portValues;
  DEPortBindingsState *_bindingState;
  DERendererInspector *_Nullable _rendererInspector;
  DEDeviceInfo *_device;
  id<DEMainLookup> _mainLookup;
}

- (instancetype)initWithPatch:(nullable DEPatchContainer *)patch
                   portValues:(NSDictionary<NSNumber *, DEValue *> *)portValues
                 bindingState:(nullable DEPortBindingsState *)bindingState
            rendererInspector:(nullable DERendererInspector *)rendererInspector
                       device:(DEDeviceInfo *const)device
                   mainLookup:(id<DEMainLookup>)mainLookup
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _patch = patch;
  _portValues = portValues;
  _bindingState = bindingState;
  _rendererInspector = rendererInspector;
  _device = device;
  _mainLookup = mainLookup;
  return self;
}

- (nullable DEPatchContainer *)currentContainer
{
  return _patch;
}

- (nullable DECanvasLayerModel *)canvasLayerModelForIdentifier:(DEIdentifier)identifier
{
  DEPatchInstance *patch = [self.currentContainer.patchGraph findPatchWithIdentifier:identifier];
  if (!patch) {
    return nil;
  }
  return [DECanvasLayerModel modelWithLayerPatch:patch bindingsState:nil];
}

- (DEValue *)valueFromProperty:(DECanvasProperty *)property
{
  return _portValues[@(property.layerPort.identifier)] ?: property.layerPort.defaultValue;
}

- (nullable DREditingLayerInfo *)layerInfoForEditingForLayerPatch:(DEIdentifier)patch loopIndex:(NSUInteger)loopIndex
{
  return [_rendererInspector layerInfoForEditingForLayerPatch:patch loopIndex:loopIndex];
}

- (nullable DEValue *)valueForPort:(DEPortModel *)port ofPatch:(nullable DEPatchInstance *)patch
{
  return _portValues[@(port.identifier)];
}

- (CGFloat)deviceScreenScale
{
  return _device.screenScale;
}

- (CGSize)deviceScreenSize
{
  return _device.screenSize;
}

- (nullable id<DEMainLookup>)mainLookup
{
  return _mainLookup;
}

@end

NS_ASSUME_NONNULL_END
