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

#import "DEInspectorLayerPortLayoutInfo.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Model/DECommonPorts.h>
#import <Model/DEMainLookup.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortModel.h>
#import <Model/DEValue.h>
#import <Utils/DESafeAccess.h>
#import <diamond/core/didentifier_component_mapping.h>

@implementation DEInspectorLayerPortLayoutInfo

- (instancetype)initWithPatchInstance:(DEPatchInstance *)patchInstance
                              forPort:(DEPortModel *)port
                             provider:(id<DEInspectorLayerPortLayoutInfoProvider>)provider
{
  self = [super init];
  if (!self) {
    return nil;
  }

  BOOL layoutEnabled = YES;
  DEPortModel *layoutPort = [patchInstance findInputPortWithTag:DELayerPortTag::FlexLayoutEnabled];
  DEPatchInstance *inspectingPatch = patchInstance;

  // TODO: isLayer should always be true for this, so this should be only
  // checking whether it is a component, but I am not 100% confident in that.
  if (patchInstance.isComponent && patchInstance.isLayer) {
    if (DEComponentInstance *componentInstance = DESafeCastToClass(patchInstance, DEComponentInstance)) {
      id<DEMainLookup> mainLookup = provider.mainLookup;
      if (DEComponentAndValues *componentMain = [mainLookup componentAndValuesForInstance:componentInstance]) {
        const DEIdentifier mainInputPortID =
          DIdentifierComponentMapFromInstance(patchInstance.identifier, componentMain.identifier, port.identifier);
        if (DEPatchInstance *boundedLayerToProperty =
              [componentMain.component findBoundedLayerForComponentInputPort:mainInputPortID]) {
          inspectingPatch = boundedLayerToProperty;
          if ([inspectingPatch canAutoSizeOnlyWhenLayoutIsEnabled] && !layoutPort) {
            layoutPort = [inspectingPatch findInputPortWithTag:DELayerPortTag::FlexLayoutEnabled];
            if (layoutPort == nil) {
              // Oh No, this means this is a very old component that has a group without layout options.
              _layoutEnabled = NO;
              _supportsAutosizing = [inspectingPatch supportsAutosizingWithLayoutEnabled:_layoutEnabled];
              return self;
            }
            // First check the static values:
            DEValue *value = componentMain.staticValues[layoutPort.identifier];
            // Otherwise try to get it from the provider and finally use the default value if all fails.
            if (!value) {
              value = [provider valueForPort:layoutPort] ?: layoutPort.defaultValue;
            }

            _layoutEnabled = value.boolValue;
            _supportsAutosizing = [inspectingPatch supportsAutosizingWithLayoutEnabled:_layoutEnabled];
            return self;
          }
        }
      } else if (mainLookup) {
        DEReportMustFix(@"Unable to find a main for the component instance.");
      }
    } else {
      DEReportMustFix(@"Expected a component instance.");
    }
  }

  if ([inspectingPatch canAutoSizeOnlyWhenLayoutIsEnabled]) {
    if (layoutPort) {
      DEValue *value = [provider valueForPort:layoutPort] ?: layoutPort.defaultValue;
      layoutEnabled = value.boolValue;
    } else {
      layoutEnabled = NO;
    }
  }

  _layoutEnabled = layoutEnabled;
  _supportsAutosizing = [inspectingPatch supportsAutosizingWithLayoutEnabled:layoutEnabled];
  return self;
}

@end
