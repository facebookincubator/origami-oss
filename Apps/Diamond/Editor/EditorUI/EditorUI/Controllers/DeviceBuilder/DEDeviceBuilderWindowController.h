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
@class DECustomDeviceStore;
@class DEDeviceInfo;

/**
 The device builder: a window for making and editing custom devices. A list of the user's devices, a canvas to line the
 screen up with a picture of the device, a live preview in the real viewer, and an inspector for every setting. Saving
 updates every open document that shows the device.
 */
D_FINAL_CLASS
@interface DEDeviceBuilderWindowController : NSWindowController

/// The builder for the app's device library.
+ (instancetype)sharedController;

- (instancetype)initWithStore:(DECustomDeviceStore *)store;

/// Shows the builder editing the device, if it is a custom device, or as it was.
- (void)showDevice:(nullable DEDeviceInfo *)device;

/// Shows the builder's page for starting a device: from a kind of device, a built-in device or a file.
- (void)showNewDevice;

/// Offered as "Use in Document" once the device is saved; the document that opened the builder sets it.
@property (nullable, nonatomic, copy) void (^useDeviceHandler)(DEDeviceInfo *device);

/// The device being edited, if any.
@property (nullable, nonatomic, readonly) DECustomDeviceDraft *draft;
/// Whether the draft has changes that are not saved.
@property (nonatomic, readonly) BOOL hasUnsavedChanges;

/// Asks on the window whether to save unsaved changes, and calls the completion with whether to go on. Without any,
/// returns NO and doesn't call it.
- (BOOL)askAboutUnsavedChanges:(void (^)(BOOL proceed))completion;

/// Starts editing the draft as a new device, without asking about unsaved changes. For tests and imports.
- (void)editNewDraft:(DECustomDeviceDraft *)draft;

/// Saves the draft. Errors are shown on the window; returns whether it saved.
- (BOOL)saveDraft;

@end

NS_ASSUME_NONNULL_END
