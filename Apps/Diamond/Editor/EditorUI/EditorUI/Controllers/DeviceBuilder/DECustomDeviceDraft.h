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

@class DEDeviceInfo;
@class DECustomDevicePreparedImage;

/// Orientations as info.json names them. Landscape left is the device turned counterclockwise.
typedef NS_ENUM(NSInteger, DECustomDeviceOrientation) {
  DECustomDeviceOrientationPortrait = 0,
  DECustomDeviceOrientationLandscapeLeft,
  DECustomDeviceOrientationLandscapeRight,
  DECustomDeviceOrientationPortraitUpsideDown,
};

typedef NS_OPTIONS(NSUInteger, DECustomDeviceOrientationMask) {
  DECustomDeviceOrientationMaskPortrait = 1 << DECustomDeviceOrientationPortrait,
  DECustomDeviceOrientationMaskLandscapeLeft = 1 << DECustomDeviceOrientationLandscapeLeft,
  DECustomDeviceOrientationMaskLandscapeRight = 1 << DECustomDeviceOrientationLandscapeRight,
  DECustomDeviceOrientationMaskPortraitUpsideDown = 1 << DECustomDeviceOrientationPortraitUpsideDown,
  DECustomDeviceOrientationMaskAll = 0xF,
};

D_EXTERN BOOL DECustomDeviceOrientationIsLandscape(DECustomDeviceOrientation orientation);

typedef NS_ENUM(NSInteger, DECustomDeviceHands) {
  DECustomDeviceHandsNone = 0,
  /// The app's phone hands, in several skin tones.
  DECustomDeviceHandsPhone,
  /// The app's tablet hands.
  DECustomDeviceHandsTablet,
  /// The hand images of the device the draft was made from (a stand, for example), kept as they are.
  DECustomDeviceHandsOriginal,
};

/// The starting points the builder offers for a new device.
typedef NS_ENUM(NSInteger, DECustomDeviceKind) {
  DECustomDeviceKindPhone = 0,
  DECustomDeviceKindTablet,
  DECustomDeviceKindWatch,
  DECustomDeviceKindComputer,
  DECustomDeviceKindTV,
};

/// One color of the device: the frame image drawn behind the screen, and optionally one drawn over it.
D_FINAL_CLASS
@interface DECustomDeviceFrameVariant : NSObject <NSCopying>

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithName:(NSString *)name
               imageFileName:(nullable NSString *)imageFileName
             overlayFileName:(nullable NSString *)overlayFileName NS_DESIGNATED_INITIALIZER;

/// The color name shown in the device picker, such as "Black".
@property (nonatomic, readonly, copy) NSString *name;
/// File in the draft's working folder drawn behind the screen.
@property (nullable, nonatomic, readonly, copy) NSString *imageFileName;
/// File drawn over the screen, for a notch, a camera cutout or a bezel that rounds the screen's corners. Often the same
/// file as imageFileName: its transparent opening shows the screen.
@property (nullable, nonatomic, readonly, copy) NSString *overlayFileName;

- (instancetype)withName:(NSString *)name;
- (instancetype)withOverlayFileName:(nullable NSString *)overlayFileName;

@end

typedef NS_ENUM(NSInteger, DECustomDeviceIssueSeverity) {
  /// Saving works, but the device may not look right.
  DECustomDeviceIssueSeverityWarning = 0,
  /// The device cannot be saved until this is fixed.
  DECustomDeviceIssueSeverityError,
};

D_FINAL_CLASS
@interface DECustomDeviceIssue : NSObject

D_INIT_AND_NEW_UNAVAILABLE

@property (nonatomic, readonly) DECustomDeviceIssueSeverity severity;
@property (nonatomic, readonly, copy) NSString *message;

@end

/**
 Everything the device builder edits about one device, and the .origamidevice bundle it saves.

 The frame images, all the same size, share one placement of the screen: screenCenterInImage and screenWidthInImage,
 in image pixels. The info.json values DEViewerView uses (deviceImageScale, deviceImageOffset and deviceInsets) are
 derived from that placement, so editing the placement on a picture of the frame is all it takes to line up a device.

 Files live in a working folder of their own, a temporary copy of the bundle. Imported images get new names and are
 never overwritten, so copies of a draft (for undo) stay valid.
 */
D_FINAL_CLASS
@interface DECustomDeviceDraft : NSObject <NSCopying>

D_INIT_AND_NEW_UNAVAILABLE

/// A new device of this kind with no frame image, with a new key.
+ (nullable instancetype)draftWithKind:(DECustomDeviceKind)kind error:(NSError **)error;

/// A draft of the bundle at the URL. With asCopy, the draft gets a new key and its name says it is a copy, so saving
/// makes a new device; otherwise saving replaces the bundle.
+ (nullable instancetype)draftFromBundleAtURL:(NSURL *)bundleURL asCopy:(BOOL)asCopy error:(NSError **)error;

/// An independent device with a new key. The immutable working files are shared like undo snapshots.
- (instancetype)duplicate;

/// The folder that holds the draft's files.
@property (nonatomic, readonly, copy) NSURL *workingDirectoryURL;

/// The bundle that saving this draft replaces, or nil for a new device.
@property (nullable, nonatomic, copy) NSURL *sourceBundleURL;

#pragma mark - Identity

@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *displayName;
/// Optional model identifier, such as "iPhone17,3", reported by the Device Info patch.
@property (nonatomic, copy) NSString *deviceIdentifier;
/// iOS, Android, watchOS, OSX, Windows, AndroidTV, and so on.
@property (nonatomic, copy) NSString *platform;
/// phone, tablet, watch, computer, tv or home: the group the device picker lists it in.
@property (nonatomic, copy) NSString *type;
/// Sets the type, and the platform, pointer input, shadow and hands that go with it, as the built-in devices of the
/// type have them. A setting changed from the old type's keeps the change.
- (void)setTypeWithDefaults:(NSString *)type;

#pragma mark - Screen

/// In points, as the screen is seen in the default orientation.
@property (nonatomic, assign) CGSize screenSize;
/// Setting it keeps the hands' size, which is relative to it.
@property (nonatomic, assign) CGFloat screenScale;
/// In points.
@property (nonatomic, assign) CGFloat cornerRadius;
/// In points, relative to the screen in a portrait interface.
@property (nonatomic, assign) NSEdgeInsets portraitSafeArea;
/// In points, relative to the screen in a landscape interface.
@property (nonatomic, assign) NSEdgeInsets landscapeSafeArea;

#pragma mark - Frame

@property (nonatomic, copy) NSArray<DECustomDeviceFrameVariant *> *variants;
/// The color picked when someone switches to the device. The first one, unless it is set to another.
@property (nullable, nonatomic, copy) NSString *defaultVariantName;

/// Size in pixels of the default color's frame image, or zero when there is none.
@property (nonatomic, readonly) CGSize frameImagePixelSize;
- (BOOL)hasFrameImage;
/// Cached dimensions of an image in the working folder, or zero if absent.
- (CGSize)pixelSizeForFileName:(nullable NSString *)fileName;

/// The screen's center on the frame images, in pixels from the top left.
@property (nonatomic, assign) CGPoint screenCenterInImage;
/// The screen's width on the frame images, in pixels. Its height follows from the screen's aspect ratio.
@property (nonatomic, assign) CGFloat screenWidthInImage;

/// The screen's rectangle on the frame images, in pixels, from the center, the width and the screen's aspect ratio.
- (CGRect)screenRectInImage;
/// Places the screen at the rectangle's center and width. The height is ignored: it follows from the aspect ratio.
- (void)setScreenRectInImage:(CGRect)rect;

/// Frame image pixels per screen point.
- (CGFloat)pixelsPerPoint;

/// Puts the screen in the middle of the frame image, as large as fits with a margin.
- (void)centerScreenInFrame;

#pragma mark - Orientation

@property (nonatomic, assign) DECustomDeviceOrientationMask supportedOrientations;
@property (nonatomic, assign) DECustomDeviceOrientation defaultOrientation;
/// Selects a supported default while preserving the physical dimensions when the axes change.
- (void)selectDefaultOrientation:(DECustomDeviceOrientation)orientation;

#pragma mark - Hands

@property (nonatomic, assign) DECustomDeviceHands hands;
/// Larger makes the hands larger.
@property (nonatomic, assign) CGFloat handsScale;
/// In points from the device's center.
@property (nonatomic, assign) CGSize handsOffset;
@property (nonatomic, assign) BOOL handsOnTop;
/// Whether the device came with hand images of its own, which DECustomDeviceHandsOriginal keeps.
@property (nonatomic, readonly) BOOL hasOriginalHands;

/// Sets handsScale and handsOffset to fit the screen size and the chosen hands, or as they were for the original ones.
- (void)applySuggestedHandsLayout;

#pragma mark - Shadow and input

@property (nonatomic, assign) BOOL showsShadow;
/// In points.
@property (nonatomic, assign) CGSize shadowOffset;
/// Shows a pointer instead of a touch point in the viewer.
@property (nonatomic, assign) BOOL mouseInput;

#pragma mark - Output

/// The info.json values derived from the screen placement.
- (CGFloat)deviceImageScale;
- (CGSize)deviceImageOffset;
- (NSEdgeInsets)deviceInsets;

/// The contents of info.json. Keys the builder does not edit are kept from the bundle the draft was made from.
- (NSDictionary<NSString *, id> *)infoDictionary;

/// A device made from the draft, with its images read from the working folder.
- (DEDeviceInfo *)previewDevice;

- (NSArray<DECustomDeviceIssue *> *)issues;
/// No issue is an error.
- (BOOL)canSave;

#pragma mark - Files

/// A file name for a bundle of a device with this name, such as "My Phone.origamidevice".
+ (NSString *)bundleFileNameForDisplayName:(NSString *)displayName;

/// Copies an image into the working folder, under a name made from the suggestion that no other file has, and
/// returns that name. The copy is a PNG at 72 dpi, so that DEViewerView, which sizes frames by NSImage.size, sees
/// one point per pixel.
- (nullable NSString *)importImageAtURL:(NSURL *)url suggestedName:(NSString *)suggestedName error:(NSError **)error;
- (nullable NSString *)writePreparedImage:(DECustomDevicePreparedImage *)image
                            suggestedName:(NSString *)suggestedName
                                    error:(NSError **)error;

/// The working-folder URL of a file name the draft uses.
- (nullable NSURL *)URLForFileName:(nullable NSString *)fileName;

/// Writes info.json, the images the draft uses and the bundle's other files (such as a license) to the URL,
/// replacing whatever is there.
- (BOOL)writeBundleToURL:(NSURL *)url error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
