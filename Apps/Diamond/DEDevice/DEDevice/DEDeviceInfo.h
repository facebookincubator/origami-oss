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

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#import <Common/DPlatformDefines.h>
#import <Utils/DDefines.h>
#import <diamond/foundation/device_orientation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kDeviceDefaultColor;
extern NSString *const kDEDeviceAnyPlatformName;

@interface DEDeviceInfo : NSObject

D_INIT_AND_NEW_UNAVAILABLE

+ (instancetype)genericDeviceWithName:(NSString *)name
                                scale:(CGFloat)scale
                           screenSize:(CGSize)screenSize
                     deviceIdentifier:(nullable NSString *)deviceIdentifier;

- (nullable instancetype)initWithFileURL:(NSURL *)fileURL error:(NSError **)error;

/// Creates a device from an info.json's contents; image names resolve against bundleURL.
+ (instancetype)deviceWithSerializedRepresentation:(NSDictionary<NSString *, id> *)serialized
                                         bundleURL:(nullable NSURL *)bundleURL;

- (instancetype)withResizedViewer:(CGSize)size;

- (instancetype)withViewerScreenSize:(CGSize)screenSize
                   deviceOrientation:(diamond::engine::DeviceOrientation)deviceOrientation
                interfaceOrientation:(diamond::engine::InterfaceOrientation)interfaceOrientation
         defaultInterfaceOrientation:(diamond::engine::InterfaceOrientation)defaultInterfaceOrientation;

// For testing only
- (instancetype)initWithSerializedRepresentation:(NSDictionary<NSString *, id> *)serialized;

@property (nullable, nonatomic, readonly, copy) NSString *key;
/// This is the raw device identifier that Apple uses to identify specific models.
@property (nullable, nonatomic, readonly, copy) NSString *deviceIdentifier;
@property (nullable, nonatomic, readonly, copy) NSString *displayName;

/// The .origamidevice bundle the device was read from, or nil for a device made in code.
@property (nullable, nonatomic, readonly, copy) NSURL *bundleURL;

/*
 Basic info for renderer
 */
@property (nonatomic, readonly) CGSize screenSize; // Adjusted for orientation
@property (nonatomic, readonly) CGFloat screenScale;
@property (nonatomic, readonly) CGFloat deviceCornerRadius; // Adjust screen corner when device shown

/*
 Advanced renderer features
 */
@property (nonatomic, readonly) BOOL viewerWindowNative;
@property (nonatomic, readonly) BOOL mouseInput;

/*
 Insets along the border of the device
 */
@property (nonatomic, readonly) DEEdgeInsets deviceInsets;

@property (nonatomic, readonly) DEEdgeInsets safeArea;
/// The safe area in each orientation.
@property (nonatomic, readonly) DEEdgeInsets portraitSafeArea;
@property (nonatomic, readonly) DEEdgeInsets landscapeSafeArea;

/*
 Shadow
 */
@property (nonatomic, readonly) CGSize shadowOffset;

/*
 Device images
 Display order will be alphabetical
 {
   "White" : "Device-White.png",
   "Gray" : "Device-LightGray.png",
 }
 */
@property (nullable, nonatomic, readonly, copy) NSDictionary<NSString *, NSURL *> *deviceImages;
@property (nullable, nonatomic, readonly, copy) NSDictionary<NSString *, NSURL *> *deviceOverlayImages;
@property (nonatomic, readonly) CGFloat deviceImageScale;
@property (nonatomic, readonly) CGSize deviceImageOffset;
@property (nullable, nonatomic, readonly, copy) NSString *deviceImageDefault;

@property (nullable, nonatomic, readonly, copy) NSArray<NSString *> *colors;
- (BOOL)hasImageForColor:(NSString *)color;

/*
 Hands images
 */
@property (nonatomic, readonly) CGSize handsImageOffset;
@property (nonatomic, readonly) CGFloat handsImageScale;
@property (nonatomic, readonly) BOOL handsOnTop;
// If this device wants customized hands images, it can provide them here
// Otherwise it will use the builtin Phone hand
@property (nullable, nonatomic, readonly, copy) NSArray<NSURL *> *handsImages;

// Device Orientation Config
@property (nonatomic, readonly, assign) diamond::engine::DeviceOrientationMask supportedDeviceOrientations;
@property (nonatomic, readonly, assign) diamond::engine::DeviceOrientation defaultDeviceOrientation;
@property (nonatomic, readonly, assign) CGSize defaultScreenSize; // Based on default orientation

// Device Orientation State
@property (nonatomic, readonly, assign) diamond::engine::DeviceOrientation deviceOrientation;
@property (nonatomic, readonly, assign) diamond::engine::InterfaceOrientation interfaceOrientation;
@property (nonatomic, readonly, assign) diamond::engine::InterfaceOrientation defaultInterfaceOrientation;
@property (nonatomic, readonly, assign)
  CGSize defaultInterfaceOrientationScreenSize; // Based on defaultInterfaceOrientation

/*
 * One of Android, iOS, tvOS, WatchOS, OSX, etc.
 */
@property (nonatomic, readonly, copy) NSString *platform;

/*
 * One of Watch, Phone, Tablet, Computer, TV, etc.
 */
@property (nonatomic, readonly, copy) NSString *type;

// Tooltip for showing in the picker.
@property (nonatomic, readonly, copy) NSString *toolTip;

// Formats the scale with the minimum amount of decimal places.
+ (nullable NSString *)stringForScale:(CGFloat)scale;

- (NSDictionary<NSString *, id> *)serialized;

// True if they have the same device key.
- (BOOL)isSameBaseDevice:(DEDeviceInfo *)device;

// True if similar base device and same screen size and orientations.
- (BOOL)isEqualToDeviceInfo:(DEDeviceInfo *)device;

- (NSComparisonResult)compare:(DEDeviceInfo *)device;

- (NSString *)platformDisplayName;

// Get display name for platform
+ (NSString *)displayNameForPlatform:(NSString *)platform;

- (BOOL)viewerWindowIsResizable;

/// Returns YES if a device supports multiple orientations.
- (BOOL)supportsRotation;

/// Returns YES if a device only supports landscape mode (landscape left, right or both but none of the portrait modes)
- (BOOL)isOnlyLandscape;

/// Returns YES if a device only supports portrait mode (portrait, upside down or both but none of the landscape modes)
- (BOOL)isOnlyPortrait;

@end

NS_ASSUME_NONNULL_END
