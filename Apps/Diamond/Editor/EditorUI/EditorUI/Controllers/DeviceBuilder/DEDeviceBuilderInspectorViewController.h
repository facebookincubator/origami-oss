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

#pragma once

#import <AppKit/AppKit.h>

#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@class DECustomDeviceDraft;
@class DECustomDeviceIssue;
@class DEDeviceInfo;
@protocol DEDeviceBuilderInspectorDelegate;

/// The device builder's inspector: every value of a draft, in the tool's collapsible inspector sections and edited with
/// its inspector's own row controllers, as if each value were a port. It shows a draft and reports edits; the delegate
/// applies them.
D_FINAL_CLASS
@interface DEDeviceBuilderInspectorViewController : NSViewController

@property (nullable, nonatomic, weak) id<DEDeviceBuilderInspectorDelegate> delegate;

/// Devices whose screen the "Match" menu offers.
@property (nonatomic, copy) NSArray<DEDeviceInfo *> *screenPresets;

- (void)updateWithDraft:(DECustomDeviceDraft *)draft
      selectedColorName:(nullable NSString *)selectedColorName
                 issues:(NSArray<DECustomDeviceIssue *> *)issues;

@end

@protocol DEDeviceBuilderInspectorDelegate <NSObject>

/// Applies an edit as one undo step. Edits with the same coalescing key in quick succession, such as a slider's, make
/// a single step.
- (void)inspector:(DEDeviceBuilderInspectorViewController *)inspector
      changeDraft:(void (^)(DECustomDeviceDraft *draft))change
       actionName:(NSString *)actionName
      coalesceKey:(nullable NSString *)coalesceKey;

/// Asks for an image for a color (nil for a new color), drawn behind the screen or over it.
- (void)inspector:(DEDeviceBuilderInspectorViewController *)inspector
  chooseImageForColorNamed:(nullable NSString *)colorName
                   overlay:(BOOL)overlay;

- (void)inspector:(DEDeviceBuilderInspectorViewController *)inspector selectColorNamed:(NSString *)colorName;
- (void)inspectorDetectScreen:(DEDeviceBuilderInspectorViewController *)inspector;

/// A value is being scrubbed: the changes until it ends are one undo step.
- (void)inspectorWillBeginChange:(DEDeviceBuilderInspectorViewController *)inspector;
- (void)inspectorDidEndChange:(DEDeviceBuilderInspectorViewController *)inspector;

@end

NS_ASSUME_NONNULL_END
