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

#ifndef DE_DEGraphComponentResponder_h
#define DE_DEGraphComponentResponder_h

#import <EditorLib/DEMediaPreviewComponentResponder.h>
#import <EditorLib/DEPortValueComponentResponder.h>
#import <Model/DEIdentifier.h>
#import <perflogger/c_api/qpl.h>

@class DEPatchInstance;

NS_ASSUME_NONNULL_BEGIN

@protocol DEGraphPortDotEvents <NSObject>

- (void)draggedPortDot:(NSGestureRecognizer *)gesture
              withView:(NSView *)portView
           gestureTime:(QPLTimestamp)gestureTime
                  port:(DEIdentifier)port
                 patch:(DEIdentifier)patch
                 point:(CGPoint)point
               isInput:(BOOL)isInput;

- (void)mouseDownOnPortDot:(NSView *)portDot port:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput;

- (void)singleClickedPortDot:(NSView *)portDot port:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput;

- (void)doubleClickedPortDot:(NSView *)portDot port:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput;

- (nullable NSMenu *)menuForPortDot:(DEIdentifier)port patch:(DEIdentifier)patch isInput:(BOOL)isInput;

@end

@protocol DEGraphPatchEvents <NSObject>

- (void)doubleClicked:(NSGestureRecognizer *)gesture patch:(DEIdentifier)patch;

- (nullable NSMenu *)menuForPatch:(DEIdentifier)patch;

- (void)mouseDownOnPatch:(NSGestureRecognizer *)gesture patch:(DEIdentifier)patch;

- (void)draggedPatch:(NSGestureRecognizer *)gesture patch:(DEIdentifier)patch;

@end

@protocol DEGraphPatchTitleEvents <NSObject>

- (void)patchTitleBeganEditing:(DEIdentifier)patch;

- (void)patchTitleEndedEditing:(DEIdentifier)patch withText:(NSString *)text;

@end

@protocol DEGraphWirelessEvents <NSObject>

- (void)wirelessReceiver:(DEIdentifier)receiver shouldConnectToBroadcaster:(DEIdentifier)broadcaster;
- (void)wirelessReceiver:(DEIdentifier)receiver shouldFocusBroadcaster:(DEIdentifier)broadcaster;
- (void)wirelessReceiverShouldConnectToGlobalBroadcasterWithType:(DETypeInfo *)broadcasterTypeInfo
                                                         andName:(NSString *)broadcasterName
                                                        forPatch:(DEIdentifier)patchIdentifier;
- (void)globalWirelessReceiverRemoveConnection:(DEIdentifier)patchIdentifier;

@end

@protocol DEGraphPatchMovement <NSObject>

- (void)repositionPatchWithDelta:(CGPoint)delta forPatch:(DEPatchInstance *)patch;

@end

NS_ASSUME_NONNULL_END

#endif // DE_DEGraphComponentResponder_h
