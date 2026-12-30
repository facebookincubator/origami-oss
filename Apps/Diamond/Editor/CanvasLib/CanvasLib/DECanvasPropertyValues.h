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

#ifndef DE_DECanvasPropertyValues_h
#define DE_DECanvasPropertyValues_h

#import <Foundation/Foundation.h>

#import <EditorUtils/DECanvasPropertyValuesInterface.h>
#import <Utils/DDefines.h>

@class DEDeviceInfo;
@class DEPortBindingsState;
@class DERendererInspector;
@class DEValue;

NS_ASSUME_NONNULL_BEGIN

D_FINAL_CLASS
@interface DECanvasPropertyValues : NSObject <DECanvasPropertyValuesInterface>

D_INIT_AND_NEW_UNAVAILABLE
- (instancetype)initWithPatch:(nullable DEPatchContainer *)patch
                   portValues:(NSDictionary<NSNumber *, DEValue *> *)portValues
                 bindingState:(nullable DEPortBindingsState *)bindingState
            rendererInspector:(nullable DERendererInspector *)rendererInspector
                       device:(DEDeviceInfo *const)device
                   mainLookup:(id<DEMainLookup>)mainLookup NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END

#endif // DE_DECanvasPropertyValues_h
