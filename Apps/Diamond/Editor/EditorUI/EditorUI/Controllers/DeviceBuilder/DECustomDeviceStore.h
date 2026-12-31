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

#import <Foundation/Foundation.h>

#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@class DECustomDeviceDraft;
@class DEDeviceInfo;
@class DEDeviceLibrary;

/// Saves custom devices to the user's device folder and keeps the device library, and so every open document, in step.
D_FINAL_CLASS
@interface DECustomDeviceStore : NSObject

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithLibrary:(DEDeviceLibrary *)library NS_DESIGNATED_INITIALIZER;

@property (nonatomic, readonly, strong) DEDeviceLibrary *library;

/// Whether bundles that are deleted, or left behind by a rename, go to the Trash (the default) or are removed outright.
@property (nonatomic, assign) BOOL removesToTrash;

/// The devices the builder can edit, by name.
- (NSArray<DEDeviceInfo *> *)customDevices;

/// Built-in devices a new device can start from: those with a frame, not the resizable window.
- (NSArray<DEDeviceInfo *> *)templateDevices;

/**
 Writes the draft to the user's device folder and registers it, which updates documents showing the device. The bundle
 is named after the device; when a saved device is renamed, its bundle is renamed too. On success the draft's
 sourceBundleURL is the saved bundle.
 */
- (nullable DEDeviceInfo *)saveDraft:(DECustomDeviceDraft *)draft error:(NSError **)error;

/// Moves the device's bundle to the Trash and removes it from the library.
- (BOOL)deleteDevice:(DEDeviceInfo *)device error:(NSError **)error;

/// Makes a draft of a bundle from elsewhere save as a new device: a new bundle, and a new key if its key is taken.
- (void)prepareImportedDraft:(DECustomDeviceDraft *)draft;

@end

NS_ASSUME_NONNULL_END
