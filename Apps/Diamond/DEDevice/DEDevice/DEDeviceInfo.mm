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

#import "DEDeviceInfo.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Utils/DEEditorData.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>

NS_ASSUME_NONNULL_BEGIN

NSString *const kDeviceDefaultColor = @"White";
NSString *const DEDeviceSharedImageURLScheme = @"x-shared-image";

NSString *const kDEDeviceKeyDefaultDeviceOrientation = @"defaultDeviceOrientation";
NSString *const kDEDeviceKeySupportsDeviceOrientationPortrait = @"supportsDeviceOrientationPortrait";
NSString *const kDEDeviceKeySupportsDeviceOrientationLandscapeLeft = @"supportsDeviceOrientationLandscapeLeft";
NSString *const kDEDeviceKeySupportsDeviceOrientationLandscapeRight = @"supportsDeviceOrientationLandscapeRight";
NSString *const kDEDeviceKeySupportsDeviceOrientationPortraitUpsideDown =
  @"supportsDeviceOrientationPortraitUpsideDown";

NSString *const kDEDeviceOrientationPortrait = @"Portrait";
NSString *const kDEDeviceOrientationLandscapeLeft = @"LandscapeLeft";
NSString *const kDEDeviceOrientationLandscapeRight = @"LandscapeRight";
NSString *const kDEDeviceOrientationPortraitUpsideDown = @"PortraitUpsideDown";

NSString *const kDEDeviceAnyPlatformName = @"Any";

@interface DEDeviceInfo ()

- (instancetype)initWithSerializedRepresentation:(NSDictionary<NSString *, id> *)serialized
                                         baseURL:(nullable NSURL *)baseURL
                               sharedImageBundle:(nullable NSURL *)sharedImageURL NS_DESIGNATED_INITIALIZER;

@end

@implementation DEDeviceInfo {
  CGSize _defaultScreenSize;
  DEEdgeInsets _portraitSafeArea;
  DEEdgeInsets _landscapeSafeArea;
}

+ (instancetype)genericDeviceWithName:(NSString *)name
                                scale:(CGFloat)scale
                           screenSize:(CGSize)screenSize
                     deviceIdentifier:(nullable NSString *)deviceIdentifier
{
  NSMutableDictionary *serialized = [NSMutableDictionary new];
  serialized[@"key"] = [NSString stringWithFormat:@"generic.device.%@", name];
  if (deviceIdentifier.length > 0) {
    serialized[@"deviceIdentifier"] = deviceIdentifier;
  }
  serialized[@"displayName"] = name;
  serialized[@"screenSize"] = @[ @(screenSize.width), @(screenSize.height) ];
  serialized[@"screenScale"] = @(scale);
  serialized[@"platform"] = @"agnostic";
  return [[self alloc] initWithSerializedRepresentation:serialized baseURL:nil sharedImageBundle:nil];
}

+ (nullable NSURL *)sharedImageBundleURL
{
  static NSURL *sharedImageBundleURL;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    sharedImageBundleURL = [[NSBundle bundleForClass:self] URLForResource:@"SharedDeviceImages" withExtension:@""];
  });
  return sharedImageBundleURL;
}

- (nullable instancetype)initWithFileURL:(NSURL *)fileURL error:(NSError **)error
{
  NSError *readError = nil;
  NSFileWrapper *wrapper = [[NSFileWrapper alloc] initWithURL:fileURL options:0 error:&readError];
  if (!wrapper) {
    if (error) {
      *error = readError;
    }
    return nil;
  }

  NSFileWrapper *jsonWrapper = [wrapper fileWrappers][@"info.json"];
  if (!jsonWrapper) {
    if (error) {
      *error = readError;
    }
    return nil;
  }

  NSData *jsonData = [jsonWrapper regularFileContents];
  id object = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:&readError];

  if (![object isKindOfClass:[NSDictionary class]]) {
    if (error) {
      *error = readError;
    }
    return nil;
  }

  return [self initWithSerializedRepresentation:object
                                        baseURL:fileURL
                              sharedImageBundle:[DEDeviceInfo sharedImageBundleURL]];
}

+ (instancetype)deviceWithSerializedRepresentation:(NSDictionary<NSString *, id> *)serialized
                                         bundleURL:(nullable NSURL *)bundleURL
{
  return [[self alloc] initWithSerializedRepresentation:serialized
                                                baseURL:bundleURL
                                      sharedImageBundle:[DEDeviceInfo sharedImageBundleURL]];
}

/// Image names resolve relative to the bundle, which only works when the URL names a directory (ends in a slash).
static NSURL *_Nullable DEDeviceDirectoryURL(NSURL *_Nullable url)
{
  if (!url || !url.isFileURL || url.hasDirectoryPath) {
    return url;
  }
  return [NSURL fileURLWithPath:url.path isDirectory:YES];
}

+ (nullable NSURL *)interpretURLString:(NSString *)urlString
                      relativeToBundle:(nullable NSURL *)baseURL
                     sharedImageBundle:(nullable NSURL *)sharedImageURL
{
  if ([urlString isKindOfClass:[NSString class]]) {
    NSURL *url = [NSURL fileURLWithPath:urlString isDirectory:NO relativeToURL:baseURL];

    // scheme on url will be file:// so just check prefix on urlString to know if we want a shared resource
    if ([urlString hasPrefix:DEDeviceSharedImageURLScheme]) {
      if (sharedImageURL) {
        return [NSURL fileURLWithPath:url.path.lastPathComponent isDirectory:NO relativeToURL:sharedImageURL];
      }
    } else {
      return url;
    }
  }
  return nil;
}

- (instancetype)initWithSerializedRepresentation:(NSDictionary<NSString *, id> *)serialized
{
  return [self initWithSerializedRepresentation:serialized baseURL:nil sharedImageBundle:nil];
}

- (instancetype)initWithSerializedRepresentation:(NSDictionary<NSString *, id> *)serialized
                                         baseURL:(nullable NSURL *)baseURL
                               sharedImageBundle:(nullable NSURL *)sharedImageURL
{
  self = [super init];
  if (!self) {
    return nil;
  }

  baseURL = DEDeviceDirectoryURL(baseURL);
  _bundleURL = [baseURL copy];
  _key = DESafeString(serialized[@"key"]);
  _deviceIdentifier = DESafeString(serialized[@"deviceIdentifier"]);
  _displayName = DESafeString(serialized[@"displayName"]);
  _screenSize = DESizeFromJSONArray(DESafeArray(serialized[@"screenSize"]));
  _deviceInsets = DEEdgeInsetsFromJSONArray(DESafeArray(serialized[@"deviceInsets"]));
  _portraitSafeArea = DEEdgeInsetsFromJSONArray(DESafeArray(DESafeDictionary(serialized[@"safeArea"])[@"portrait"]));
  _landscapeSafeArea = DEEdgeInsetsFromJSONArray(DESafeArray(DESafeDictionary(serialized[@"safeArea"])[@"landscape"]));

  _shadowOffset = DESizeFromJSONArray(DESafeArray(serialized[@"shadowOffset"]));
  _screenScale = [DESafeNumber(serialized[@"screenScale"]) floatValue];
  _deviceCornerRadius = [DESafeNumber(serialized[@"deviceCornerRadius"]) floatValue];
  _deviceImageScale = [DESafeNumber(serialized[@"deviceImageScale"]) ?: @1.0 doubleValue];
  _deviceImageOffset =
    DESafeArray(serialized[@"deviceImageOffset"]) ? DESizeFromJSONArray(serialized[@"deviceImageOffset"]) : CGSizeZero;

  NSArray<NSString *> *handsImages = serialized[@"handsImages"];
  _handsImages = [handsImages map:^NSURL *(NSString *obj) {
    return [DEDeviceInfo interpretURLString:obj relativeToBundle:baseURL sharedImageBundle:sharedImageURL];
  }];
  _handsImageScale = [DESafeNumber(serialized[@"handsImageScale"]) floatValue];
  _handsImageOffset =
    DESafeArray(serialized[@"handsImageOffset"]) ? DESizeFromJSONArray(serialized[@"handsImageOffset"]) : CGSizeZero;
  _handsOnTop = DESafeBool(serialized[@"handsOnTop"]);

  auto deviceImageBlock = ^id(id key, id obj, BOOL *stop) {
    if ([key isKindOfClass:[NSString class]] && [obj isKindOfClass:[NSString class]]) {
      return [DEDeviceInfo interpretURLString:obj relativeToBundle:baseURL sharedImageBundle:sharedImageURL];
    } else {
      return nil;
    }
  };
  _deviceImages = [DESafeDictionary(serialized[@"deviceImages"]) mapObjects:deviceImageBlock];
  _deviceOverlayImages = [DESafeDictionary(serialized[@"deviceOverlayImages"]) mapObjects:deviceImageBlock];
  _deviceImageDefault = DESafeString(serialized[@"deviceImageDefault"]);

  NSSet<NSString *> *colors = [NSSet setWithArray:_deviceImages.allKeys];
  colors = [colors setByAddingObjectsFromArray:_deviceOverlayImages.allKeys];
  _colors = colors.allObjects;

  _viewerWindowNative = DESafeBool(serialized[@"viewerWindowNative"]);
  _mouseInput = DESafeBool(serialized[@"mouseInput"]);
  _platform = DESafeString(serialized[@"platform"]) ?: @"";
  _type = DESafeString(serialized[@"type"]) ?: @"";

  // These all default to YES if not present.
  using diamond::engine::DeviceOrientationMask;

  DeviceOrientationMask supportedDeviceOrientations = diamond::engine::DeviceOrientationNoneMask;
  id portrait = serialized[kDEDeviceKeySupportsDeviceOrientationPortrait];
  if (portrait == nil || [portrait boolValue]) {
    supportedDeviceOrientations =
      (DeviceOrientationMask)(supportedDeviceOrientations | DeviceOrientationMask::DevicePortraitMask);
  }
  id landscapeLeft = serialized[kDEDeviceKeySupportsDeviceOrientationLandscapeLeft];
  if (landscapeLeft == nil || [landscapeLeft boolValue]) {
    supportedDeviceOrientations =
      (DeviceOrientationMask)(supportedDeviceOrientations | DeviceOrientationMask::DeviceLandscapeLeftMask);
  }
  id landscapeRight = serialized[kDEDeviceKeySupportsDeviceOrientationLandscapeRight];
  if (landscapeRight == nil || [landscapeRight boolValue]) {
    supportedDeviceOrientations =
      (DeviceOrientationMask)(supportedDeviceOrientations | DeviceOrientationMask::DeviceLandscapeRightMask);
  }
  id portraitUpsideDown = serialized[kDEDeviceKeySupportsDeviceOrientationPortraitUpsideDown];
  if (portraitUpsideDown == nil || [portraitUpsideDown boolValue]) {
    supportedDeviceOrientations =
      (DeviceOrientationMask)(supportedDeviceOrientations | DeviceOrientationMask::DevicePortraitUpsideDownMask);
  }
  _supportedDeviceOrientations = supportedDeviceOrientations;

  using diamond::engine::DeviceOrientation;
  NSString *defaultDeviceOrientation = serialized[kDEDeviceKeyDefaultDeviceOrientation];
  if ([defaultDeviceOrientation isEqualToString:kDEDeviceOrientationPortrait]) {
    _defaultDeviceOrientation = DeviceOrientation::DevicePortrait;
  } else if ([defaultDeviceOrientation isEqualToString:kDEDeviceOrientationLandscapeLeft]) {
    _defaultDeviceOrientation = DeviceOrientation::DeviceLandscapeLeft;
  } else if ([defaultDeviceOrientation isEqualToString:kDEDeviceOrientationLandscapeRight]) {
    _defaultDeviceOrientation = DeviceOrientation::DeviceLandscapeRight;
  } else if ([defaultDeviceOrientation isEqualToString:kDEDeviceOrientationPortraitUpsideDown]) {
    _defaultDeviceOrientation = DeviceOrientation::DevicePortraitUpsideDown;
  } else {
    _defaultDeviceOrientation = DeviceOrientation::DevicePortrait;
  }

  // Assume that the device starts in the default orientation with the corresponding interface orientation.
  _deviceOrientation = _defaultDeviceOrientation;
  _interfaceOrientation = diamond::engine::interfaceOrientationForDeviceOrientation(_deviceOrientation);
  _defaultInterfaceOrientation = _interfaceOrientation;

  // We let people enter values based on the default orientation, so we need to the default screen
  // size to be portrait to compensate for rotation.
  if (diamond::engine::deviceOrientationIsLandscape(_defaultDeviceOrientation)) {
    _defaultScreenSize = (CGSize) {_screenSize.height, _screenSize.width};
  } else {
    _defaultScreenSize = _screenSize;
  }

  return self;
}

// Native window doesn't really have a default size, so it needs to use the current size
// everywhere that other devices would use the default size.
- (CGSize)defaultScreenSize
{
  return self.viewerWindowIsResizable ? _screenSize : _defaultScreenSize;
}

- (DEEdgeInsets)safeArea
{
  if (diamond::engine::interfaceOrientationIsLandscape(_interfaceOrientation)) {
    return _landscapeSafeArea;
  }
  return _portraitSafeArea;
}

- (BOOL)viewerWindowIsResizable
{
  return _viewerWindowNative;
}

- (CGSize)defaultInterfaceOrientationScreenSize
{
  if (diamond::engine::interfaceOrientationIsLandscape(_defaultInterfaceOrientation)) {
    return (CGSize) {_defaultScreenSize.height, _defaultScreenSize.width};
  } else {
    return _defaultScreenSize;
  }
}

- (instancetype)copyWithZone:(NSZone *)zone
{
  return self;
}

- (NSDictionary<NSString *, id> *)serialized
{
  NSString *defaultDeviceOrientation = @"";
  switch (_defaultDeviceOrientation) {
    case diamond::engine::DeviceOrientation::DevicePortrait:
      defaultDeviceOrientation = kDEDeviceOrientationPortrait;
      break;

    case diamond::engine::DeviceOrientation::DeviceLandscapeLeft:
      defaultDeviceOrientation = kDEDeviceOrientationLandscapeLeft;
      break;

    case diamond::engine::DeviceOrientation::DeviceLandscapeRight:
      defaultDeviceOrientation = kDEDeviceOrientationLandscapeRight;
      break;

    case diamond::engine::DeviceOrientation::DevicePortraitUpsideDown:
      defaultDeviceOrientation = kDEDeviceOrientationPortraitUpsideDown;
      break;

    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(diamond::engine::DeviceOrientation, _defaultDeviceOrientation);
      break;
  }

  return @{
    @"key" : _key,
    @"deviceIdentifier" : _deviceIdentifier.length > 0 ? _deviceIdentifier : @"",
    @"displayName" : _displayName,
    @"screenSize" : DEJSONArrayFromSize(_screenSize),
    @"defaultScreenSize" : DEJSONArrayFromSize(self.defaultScreenSize),
    @"defaultInterfaceOrientationScreenSize" : DEJSONArrayFromSize(self.defaultInterfaceOrientationScreenSize),
    @"deviceInsets" : DEJSONArrayFromEdgeInsets(_deviceInsets),
    @"safeArea" : DEJSONArrayFromEdgeInsets(self.safeArea),
    @"shadowOffset" : DEJSONArrayFromSize(_shadowOffset),
    @"screenScale" : @(_screenScale),
    @"deviceCornerRadius" : @(_deviceCornerRadius),
    @"deviceImageScale" : @(_deviceImageScale),
    @"deviceImageOffset" : DEJSONArrayFromSize(_deviceImageOffset),
    @"handsImages" : [_handsImages map:^id(NSURL *obj) {
      return obj.lastPathComponent;
    }]
      ?: @[],
    @"handsImageScale" : @(_handsImageScale),
    @"handsImageOffset" : DEJSONArrayFromSize(_handsImageOffset),
    @"handsOnTop" : @(_handsOnTop),
    @"viewerWindowNative" : @(_viewerWindowNative),
    @"mouseInput" : @(_mouseInput),
    @"platform" : _platform,
    @"type" : _type,
    kDEDeviceKeyDefaultDeviceOrientation : defaultDeviceOrientation,
    kDEDeviceKeySupportsDeviceOrientationPortrait :
      @((_supportedDeviceOrientations & diamond::engine::DeviceOrientationMask::DevicePortraitMask) !=
        diamond::engine::DeviceOrientationMask::NONE),
    kDEDeviceKeySupportsDeviceOrientationLandscapeLeft :
      @((_supportedDeviceOrientations & diamond::engine::DeviceOrientationMask::DeviceLandscapeLeftMask) !=
        diamond::engine::DeviceOrientationMask::NONE),
    kDEDeviceKeySupportsDeviceOrientationLandscapeRight :
      @((_supportedDeviceOrientations & diamond::engine::DeviceOrientationMask::DeviceLandscapeRightMask) !=
        diamond::engine::DeviceOrientationMask::NONE),
    kDEDeviceKeySupportsDeviceOrientationPortraitUpsideDown :
      @((_supportedDeviceOrientations & diamond::engine::DeviceOrientationMask::DevicePortraitUpsideDownMask) !=
        diamond::engine::DeviceOrientationMask::NONE),
  };
}

- (instancetype)withResizedViewer:(CGSize)size
{
  return [self withViewerScreenSize:size
                  deviceOrientation:_deviceOrientation
               interfaceOrientation:_interfaceOrientation
        defaultInterfaceOrientation:_defaultInterfaceOrientation];
}

- (instancetype)withViewerScreenSize:(CGSize)screenSize
                   deviceOrientation:(diamond::engine::DeviceOrientation)deviceOrientation
                interfaceOrientation:(diamond::engine::InterfaceOrientation)interfaceOrientation
         defaultInterfaceOrientation:(diamond::engine::InterfaceOrientation)defaultInterfaceOrientation
{
  // Make sure that the orientations are all supported by this device.
  if (![self deviceOrientationIsSupported:deviceOrientation]) {
    deviceOrientation = self.defaultDeviceOrientation;
  }
  if (![self interfaceOrientationIsSupported:defaultInterfaceOrientation]) {
    defaultInterfaceOrientation = self.defaultInterfaceOrientation;
  }
  if (![self interfaceOrientationIsSupported:interfaceOrientation]) {
    interfaceOrientation = defaultInterfaceOrientation; // Use local version
  }

  // Adjust size if landscape.
  if (diamond::engine::interfaceOrientationIsLandscape(interfaceOrientation)) {
    screenSize = (CGSize) {screenSize.height, screenSize.width};
  }

  // Return self if this is no different.
  if (CGSizeEqualToSize(_screenSize, screenSize) && _deviceOrientation == deviceOrientation &&
      _interfaceOrientation == interfaceOrientation && _defaultInterfaceOrientation == defaultInterfaceOrientation) {
    return self;
  }

  DEDeviceInfo *di = [DEDeviceInfo new];
  di->_key = _key;
  di->_deviceIdentifier = _deviceIdentifier;
  di->_displayName = _displayName;
  di->_bundleURL = _bundleURL;

  // Copy, but for this
  di->_screenSize = screenSize;
  di->_deviceOrientation = deviceOrientation;
  di->_interfaceOrientation = interfaceOrientation;
  di->_defaultInterfaceOrientation = defaultInterfaceOrientation;

  di->_deviceInsets = _deviceInsets;
  di->_portraitSafeArea = _portraitSafeArea;
  di->_landscapeSafeArea = _landscapeSafeArea;
  di->_shadowOffset = _shadowOffset;
  di->_screenScale = _screenScale;
  di->_deviceCornerRadius = _deviceCornerRadius;
  di->_deviceImages = _deviceImages;
  di->_deviceOverlayImages = _deviceOverlayImages;
  di->_deviceImageDefault = _deviceImageDefault;
  di->_colors = _colors;
  di->_deviceImageScale = _deviceImageScale;
  di->_deviceImageOffset = _deviceImageOffset;
  di->_handsImages = _handsImages;
  di->_handsImageScale = _handsImageScale;
  di->_handsImageOffset = _handsImageOffset;
  di->_handsOnTop = _handsOnTop;
  di->_viewerWindowNative = _viewerWindowNative;
  di->_mouseInput = _mouseInput;
  di->_platform = _platform;
  di->_type = _type;
  di->_defaultDeviceOrientation = _defaultDeviceOrientation;
  di->_supportedDeviceOrientations = _supportedDeviceOrientations;
  di->_defaultScreenSize = _defaultScreenSize;

  return di;
}

- (BOOL)deviceOrientationIsSupported:(diamond::engine::DeviceOrientation)deviceOrientation
{
  // If valid, it is supported if the device orientation is in the supported device orientations.
  BOOL supported = NO;
  if (deviceOrientation != diamond::engine::DeviceOrientationInvalid) {
    const auto deviceMask = diamond::engine::deviceOrientationMask(deviceOrientation);
    supported = (deviceMask & self.supportedDeviceOrientations) != diamond::engine::DeviceOrientationMask::NONE;
  }
  return supported;
}

- (BOOL)interfaceOrientationIsSupported:(diamond::engine::InterfaceOrientation)interfaceOrientation
{
  // If valid, it is supported if the corresponding device orientation is supported.
  BOOL supported = NO;
  if (interfaceOrientation != diamond::engine::InterfaceOrientationInvalid) {
    const auto deviceOrientation = diamond::engine::deviceOrientationForInterfaceOrientation(interfaceOrientation);
    supported = [self deviceOrientationIsSupported:deviceOrientation];
  }
  return supported;
}

- (BOOL)isSameBaseDevice:(DEDeviceInfo *)other
{
  if (other == self) {
    return YES;
  }

  return other && self.key != nil && other.key != nil && [other.key isEqualToString:self.key];
}

- (BOOL)isEqualToDeviceInfo:(DEDeviceInfo *)other
{
  if (other == self) {
    return YES;
  }

  return other && [other isSameBaseDevice:other] && CGSizeEqualToSize(other.screenSize, self.screenSize) &&
    other.deviceOrientation == self.deviceOrientation && other.interfaceOrientation == self.interfaceOrientation;
}

- (BOOL)isEqual:(id)object
{
  if (object == self) {
    return YES;
  }

  return [object isKindOfClass:[DEDeviceInfo class]] && [self isEqualToDeviceInfo:object];
}

static NSInteger DEDeviceTypeOrder(NSString *type)
{
  static NSDictionary<NSString *, NSNumber *> *order;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    order = @{
      @"watch" : @0,
      @"phone" : @1,
      @"tablet" : @2,
      @"computer" : @3,
      @"tv" : @4,
      @"home" : @5,
      @"window" : @6,
      @"meta" : @7,
    };
  });
  NSNumber *n = order[type.lowercaseString];
  return n ? n.integerValue : 999;
}

static NSInteger DEiOSPhoneSortOrder(NSString *key)
{
  static NSDictionary<NSString *, NSNumber *> *order;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    order = @{
      @"iphone17pro" : @0,
      @"iphone17promax" : @1,
      @"iphone17" : @2,
      @"iphoneair" : @3,
      @"iphone16" : @4,
      @"iphone16plus" : @5,
      @"iphone15pro" : @6,
      @"iphone15promax" : @7,
      @"iphone15" : @8,
      @"iphone15plus" : @9,
      @"iphone14pro" : @10,
      @"iphone14promax" : @11,
      @"iphone14" : @12,
      @"iphone14plus" : @13,
      @"iphone13pro" : @14,
      @"iphone13promax" : @15,
      @"iphone13" : @16,
      @"iphone13mini" : @17,
      // iPhone 11 series (legacy keys)
      @"iphonex" : @18, // iPhone 11 Pro
      @"iphonexs max" : @19, // iPhone 11 Pro Max
      @"iphonexr" : @20, // iPhone 11
      // iPhone 8 / SE (legacy keys)
      @"iphone6plus" : @21, // iPhone 8 Plus
      @"iphone6" : @22, // iPhone 8
      @"iphone5" : @23, // iPhone SE
    };
  });
  NSNumber *n = order[key.lowercaseString];
  return n ? n.integerValue : 9999;
}

static NSInteger DEAndroidPhoneSortOrder(NSString *key)
{
  static NSDictionary<NSString *, NSNumber *> *order;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    order = @{
      @"samsunggalaxys20+" : @0,
      @"samsunggalaxys20" : @1,
      @"samsunggalaxys10+" : @2,
      @"samsunggalaxys10" : @3,
      @"samsunggalaxys8" : @4, // displayName "Galaxy S9", key is S8 (bug, keep)
      @"googlepixelxl4" : @5,
      @"googlepixel4" : @6,
      @"googlepixelxl3" : @7,
      @"googlepixel3" : @8,
      @"galaxynote5" : @9,
      @"nexus5x" : @10,
      @"nexus5-3x" : @11,
      @"motog" : @12,
      @"motoe" : @13,
      @"galaxysduos" : @14,
      @"galaxyy" : @15,
    };
  });
  NSNumber *n = order[key.lowercaseString];
  return n ? n.integerValue : 9999;
}

- (NSComparisonResult)compare:(DEDeviceInfo *)deviceInfo
{
  // 1. Sort by device type (watch, phone, tablet, computer, tv, home, window, meta, custom)
  NSInteger selfTypeOrder = DEDeviceTypeOrder(self.type ?: @"");
  NSInteger otherTypeOrder = DEDeviceTypeOrder(deviceInfo.type ?: @"");
  if (selfTypeOrder != otherTypeOrder) {
    return selfTypeOrder < otherTypeOrder ? NSOrderedAscending : NSOrderedDescending;
  }

  // 2. Within phone type, sort by platform: iOS first, Android second, other last
  BOOL selfIsPhone = [self.type.lowercaseString isEqualToString:@"phone"];
  BOOL otherIsPhone = [deviceInfo.type.lowercaseString isEqualToString:@"phone"];
  if (selfIsPhone && otherIsPhone) {
    NSString *selfPlatform = self.platform.lowercaseString ?: @"";
    NSString *otherPlatform = deviceInfo.platform.lowercaseString ?: @"";
    NSInteger selfPlatformOrder =
      [selfPlatform isEqualToString:@"ios"] ? 0 : ([selfPlatform isEqualToString:@"android"] ? 1 : 2);
    NSInteger otherPlatformOrder =
      [otherPlatform isEqualToString:@"ios"] ? 0 : ([otherPlatform isEqualToString:@"android"] ? 1 : 2);
    if (selfPlatformOrder != otherPlatformOrder) {
      return selfPlatformOrder < otherPlatformOrder ? NSOrderedAscending : NSOrderedDescending;
    }

    // 3a. iOS phones: sort by generation / variant priority
    if (selfPlatformOrder == 0) {
      NSInteger selfOrder = DEiOSPhoneSortOrder(self.key ?: @"");
      NSInteger otherOrder = DEiOSPhoneSortOrder(deviceInfo.key ?: @"");
      if (selfOrder != otherOrder) {
        return selfOrder < otherOrder ? NSOrderedAscending : NSOrderedDescending;
      }
    }
    // 3b. Android phones: sort by recency
    else if (selfPlatformOrder == 1) {
      NSInteger selfOrder = DEAndroidPhoneSortOrder(self.key ?: @"");
      NSInteger otherOrder = DEAndroidPhoneSortOrder(deviceInfo.key ?: @"");
      if (selfOrder != otherOrder) {
        return selfOrder < otherOrder ? NSOrderedAscending : NSOrderedDescending;
      }
    }
    // Fall through to displayName compare
  }

  // Fallback: alphabetical by displayName
  if (!self.displayName && !deviceInfo.displayName) {
    return NSOrderedSame;
  }
  if (!self.displayName) {
    return NSOrderedAscending;
  }
  if (!deviceInfo.displayName) {
    return NSOrderedDescending;
  }

  return [self.displayName localizedStandardCompare:deviceInfo.displayName];
}

- (NSString *)description
{
  return [NSString stringWithFormat:@"<%@ %p %@>", self.class, self, _key];
}

- (NSString *)debugDescription
{
  return [NSString stringWithFormat:@"<%@ %p %@>", self.class, self, self.serialized];
}

+ (nullable NSString *)stringForScale:(CGFloat)scale
{
  static NSNumberFormatter *scaleFormatter = NULL;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    scaleFormatter = [NSNumberFormatter new];
    [scaleFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
    [scaleFormatter setMaximumFractionDigits:2];
  });
  return [scaleFormatter stringFromNumber:@(scale)];
}

- (BOOL)hasImageForColor:(NSString *)color
{
  return _deviceImages[color] != nil || _deviceOverlayImages[color] != nil;
}

- (NSString *)toolTip
{
  const CGSize size = _screenSize;
  NSString *const scaleString = [self.class stringForScale:self.screenScale];
  return [NSString stringWithFormat:@"%.0fx%.0f @%@x", size.width, size.height, scaleString];
}

+ (NSString *)displayNameForPlatform:(NSString *)platform
{
  if (!platform || platform.length == 0) {
    return kDEDeviceAnyPlatformName;
  }
  return platform;
}

- (NSString *)platformDisplayName
{
  return [[self class] displayNameForPlatform:self.platform];
}

- (BOOL)supportsRotation
{
  // A device supports rotation if it has more than one supported interface orientation.

  using diamond::engine::DeviceOrientationMask;
  NSInteger supportedDeviceOrientationsCount =
    (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DevicePortraitMask) ? 1 : 0) +
    (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DeviceLandscapeLeftMask) ? 1 : 0) +
    (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DeviceLandscapeRightMask) ? 1 : 0) +
    (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DevicePortraitUpsideDownMask) ? 1 : 0);
  return supportedDeviceOrientationsCount > 1;
}

- (BOOL)isOnlyLandscape
{
  using diamond::engine::DeviceOrientationMask;
  return (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DevicePortraitMask) ? NO : YES) &&
    (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DevicePortraitUpsideDownMask) ? NO : YES) &&
    ((to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DeviceLandscapeLeftMask) ? YES : NO) ||
     (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DeviceLandscapeRightMask) ? YES : NO));
}

- (BOOL)isOnlyPortrait
{
  using diamond::engine::DeviceOrientationMask;
  return (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DeviceLandscapeLeftMask) ? NO : YES) &&
    (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DeviceLandscapeRightMask) ? NO : YES) &&
    ((to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DevicePortraitMask) ? YES : NO) ||
     (to_underlying(_supportedDeviceOrientations & DeviceOrientationMask::DevicePortraitUpsideDownMask) ? YES : NO));
}

@end

NS_ASSUME_NONNULL_END
