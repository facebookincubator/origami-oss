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

#import <EditorLib/DEEditorSurfaceViewController.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEEditorSurfaceViewController (Internal)

// These are readwrite here so only the root editor publishes updates.
@property (nullable, nonatomic, readwrite, copy) DEPatchContainer *currentContainer;
@property (nullable, nonatomic, readwrite, copy) DEEditorFocus *focus;
@property (nullable, nonatomic, readwrite, copy) DEWirelessBroadcastState *wirelessBroadcastState;
@property (nullable, nonatomic, readwrite, copy) DEPortBindingsState *bindingsState;
@property (nullable, nonatomic, readwrite, copy) DELayerToPatchesState *layerToPatchesState;
@property (nullable, nonatomic, readwrite, copy) DECanvasStateModel *canvasState;
@property (nullable, nonatomic, readwrite, copy) DEDeviceInfo *device;
@property (nullable, nonatomic, readwrite, copy) NSString *deviceColor;
@property (nullable, nonatomic, readwrite, copy) DESystemLookup *systemLookup;
@property (nullable, nonatomic, readwrite, copy) DEPatchPrototypeNameLookup *prototypeNameLookup;
@property (nullable, nonatomic, readwrite, copy) LoopValues *observedLoopValues;
@property (nonatomic, readwrite, assign) BOOL interfaceHidden;
@property (nullable, nonatomic, readwrite, copy) DIdentifierDictionary<NSNumber *> *evaluationTimes;

@end

NS_ASSUME_NONNULL_END
