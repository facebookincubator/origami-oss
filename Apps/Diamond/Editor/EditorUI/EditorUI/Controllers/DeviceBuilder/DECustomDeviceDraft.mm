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

#import "DECustomDeviceDraft.h"

#import <DEDevice/DEDeviceInfo.h>
#import <Utils/DEEditorData.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>

#import "DECustomDeviceImageAnalysis.h"

#include <cmath>

NS_ASSUME_NONNULL_BEGIN

static NSString *const kDEInfoFileName = @"info.json";
static NSString *const kDECustomDeviceDraftErrorDomain = @"DECustomDeviceDraft";
static NSString *const kDEWorkingDirectoryParentName = @"OrigamiDeviceBuilder";

static NSString *const _Nonnull kDEOrientationNames[] = {
  @"Portrait",
  @"LandscapeLeft",
  @"LandscapeRight",
  @"PortraitUpsideDown",
};

static NSString *const _Nonnull kDEOrientationSupportKeys[] = {
  @"supportsDeviceOrientationPortrait",
  @"supportsDeviceOrientationLandscapeLeft",
  @"supportsDeviceOrientationLandscapeRight",
  @"supportsDeviceOrientationPortraitUpsideDown",
};

BOOL DECustomDeviceOrientationIsLandscape(DECustomDeviceOrientation orientation)
{
  return orientation == DECustomDeviceOrientationLandscapeLeft ||
    orientation == DECustomDeviceOrientationLandscapeRight;
}

static NSArray<NSString *> *DEPhoneHandImages()
{
  return @[
    @"x-shared-image:///iPhoneHands.png",
    @"x-shared-image:///iPhoneHands2.png",
    @"x-shared-image:///iPhoneHands3.png",
    @"x-shared-image:///iPhoneHands4.png",
  ];
}

static NSArray<NSString *> *DETabletHandImages()
{
  return @[ @"x-shared-image:///iPadHands.png" ];
}

/// The info.json keys the builder writes. Any other key in a bundle is kept as it is.
static NSSet<NSString *> *DEBuilderKeys()
{
  static NSSet<NSString *> *keys;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    keys = [NSSet setWithArray:@[
      @"key",
      @"displayName",
      @"deviceIdentifier",
      @"platform",
      @"type",
      @"screenSize",
      @"screenScale",
      @"deviceCornerRadius",
      @"safeArea",
      @"deviceInsets",
      @"deviceImageScale",
      @"deviceImageOffset",
      @"deviceImages",
      @"deviceOverlayImages",
      @"deviceImageDefault",
      @"handsImages",
      @"handsImageScale",
      @"handsImageOffset",
      @"handsOnTop",
      @"hasDiverseHands",
      @"shadowOffset",
      @"mouseInput",
      @"defaultDeviceOrientation",
      @"defaultInterfaceOrientation",
      kDEOrientationSupportKeys[0],
      kDEOrientationSupportKeys[1],
      kDEOrientationSupportKeys[2],
      kDEOrientationSupportKeys[3],
    ]];
  });
  return keys;
}

static NSSet<NSString *> *DEImageExtensions()
{
  static NSSet<NSString *> *extensions;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    extensions = [NSSet setWithArray:@[ @"png", @"jpg", @"jpeg", @"heic", @"tif", @"tiff", @"gif", @"bmp" ]];
  });
  return extensions;
}

/// Keeps info.json readable: values derived from pixel positions do not need fifteen digits.
static CGFloat DERound(CGFloat value, int places)
{
  const double factor = std::pow(10.0, places);
  const double rounded = std::round(value * factor) / factor;
  // No "-0" in the file, and no infinity, which JSON cannot hold.
  return rounded == 0 || !std::isfinite(rounded) ? 0 : rounded;
}

static NSNumber *DENumber(CGFloat value, int places)
{
  return @(DERound(value, places));
}

static NSArray<NSNumber *> *DESizeArray(CGSize size, int places)
{
  return @[ DENumber(size.width, places), DENumber(size.height, places) ];
}

static NSArray<NSNumber *> *DEInsetsArray(NSEdgeInsets insets, int places)
{
  return @[
    DENumber(insets.top, places),
    DENumber(insets.left, places),
    DENumber(insets.bottom, places),
    DENumber(insets.right, places),
  ];
}

static NSError *DEDraftError(NSString *description, NSString *_Nullable suggestion, NSError *_Nullable underlying)
{
  NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
  userInfo[NSLocalizedDescriptionKey] = description;
  userInfo[NSLocalizedRecoverySuggestionErrorKey] = suggestion ?: underlying.localizedDescription;
  userInfo[NSUnderlyingErrorKey] = underlying;
  return [NSError errorWithDomain:kDECustomDeviceDraftErrorDomain code:1 userInfo:userInfo];
}

/// What goes with a type, as the built-in devices of the type have it.
struct DETypeDefaults {
  NSArray<NSString *> *platforms; // The first is the default.
  BOOL mouseInput;
  CGSize shadowOffset; // Zero for no shadow.
  DECustomDeviceHands hands;
};

static BOOL DEGetTypeDefaults(NSString *type, DETypeDefaults *defaults)
{
  NSString *const t = type.lowercaseString;
  if ([t isEqualToString:@"phone"]) {
    *defaults = { @[ @"iOS", @"Android" ], NO, {0, -4.5}, DECustomDeviceHandsPhone };
  } else if ([t isEqualToString:@"tablet"]) {
    *defaults = { @[ @"iOS", @"Android" ], NO, {1, -5}, DECustomDeviceHandsTablet };
  } else if ([t isEqualToString:@"watch"]) {
    *defaults = { @[ @"watchOS", @"AndroidWear" ], NO, CGSizeZero, DECustomDeviceHandsNone };
  } else if ([t isEqualToString:@"computer"]) {
    *defaults = { @[ @"OSX", @"Windows" ], YES, CGSizeZero, DECustomDeviceHandsNone };
  } else if ([t isEqualToString:@"tv"]) {
    *defaults = { @[ @"tvOS", @"AndroidTV" ], YES, CGSizeZero, DECustomDeviceHandsNone };
  } else {
    return NO;
  }
  return YES;
}

static NSString *DENewDeviceKey()
{
  return [@"custom." stringByAppendingString:[NSUUID UUID].UUIDString.lowercaseString];
}

/// A name usable as a file name: letters, digits, spaces, dashes and underscores.
static NSString *DESanitizedFileName(NSString *name, NSString *fallback)
{
  NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
  [allowed addCharactersInString:@" -_"];
  NSMutableString *result = [NSMutableString string];
  [name enumerateSubstringsInRange:NSMakeRange(0, name.length)
                           options:NSStringEnumerationByComposedCharacterSequences
                        usingBlock:^(NSString *substring, NSRange r, NSRange er, BOOL *stop) {
                          const BOOL ok =
                            [substring rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
                          [result appendString:ok ? substring : @"-"];
                        }];
  NSString *trimmed = [result stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  return trimmed.length > 0 ? trimmed : fallback;
}

#pragma mark - Working folders

static NSURL *DEWorkingDirectoryParent()
{
  return [[NSURL fileURLWithPath:NSTemporaryDirectory()
                     isDirectory:YES] URLByAppendingPathComponent:kDEWorkingDirectoryParentName isDirectory:YES];
}

/// Folders from earlier sessions are of no use, so the first new folder of a session removes those a day old.
static void DERemoveStaleWorkingDirectories()
{
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSURL *> *children = [fm contentsOfDirectoryAtURL:DEWorkingDirectoryParent()
                                   includingPropertiesForKeys:@[ NSURLContentModificationDateKey ]
                                                      options:0
                                                        error:nil];
    NSDate *cutoff = [NSDate dateWithTimeIntervalSinceNow:-24 * 60 * 60];
    for (NSURL *child in children) {
      NSDate *modified = nil;
      [child getResourceValue:&modified forKey:NSURLContentModificationDateKey error:nil];
      if (modified && [modified compare:cutoff] == NSOrderedAscending) {
        [fm removeItemAtURL:child error:nil];
      }
    }
  });
}

static NSURL *_Nullable DENewWorkingDirectory(NSError **error)
{
  DERemoveStaleWorkingDirectories();
  NSURL *url = [DEWorkingDirectoryParent() URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
  NSError *createError;
  if (![[NSFileManager defaultManager] createDirectoryAtURL:url
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:&createError]) {
    if (error) {
      *error =
        DEDraftError(NSLocalizedString(@"The device builder could not make a working folder.", nil), nil, createError);
    }
    return nil;
  }
  return url;
}

/// Frame image sizes, by path. Files in a working folder are never rewritten, so a size never goes stale.
static NSCache<NSString *, NSValue *> *DEPixelSizeCache()
{
  static NSCache<NSString *, NSValue *> *cache;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    cache = [NSCache new];
  });
  return cache;
}

#pragma mark - DECustomDeviceFrameVariant

@implementation DECustomDeviceFrameVariant

- (instancetype)initWithName:(NSString *)name
               imageFileName:(nullable NSString *)imageFileName
             overlayFileName:(nullable NSString *)overlayFileName
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _name = [name copy];
  _imageFileName = [imageFileName copy];
  _overlayFileName = [overlayFileName copy];
  return self;
}

- (id)copyWithZone:(nullable NSZone *)zone
{
  return self; // Immutable.
}

- (instancetype)withName:(NSString *)name
{
  return [[DECustomDeviceFrameVariant alloc] initWithName:name
                                            imageFileName:_imageFileName
                                          overlayFileName:_overlayFileName];
}

- (instancetype)withOverlayFileName:(nullable NSString *)overlayFileName
{
  return [[DECustomDeviceFrameVariant alloc] initWithName:_name
                                            imageFileName:_imageFileName
                                          overlayFileName:overlayFileName];
}

- (BOOL)isEqual:(id)object
{
  if (object == self) {
    return YES;
  }
  if (![object isKindOfClass:[DECustomDeviceFrameVariant class]]) {
    return NO;
  }
  DECustomDeviceFrameVariant *other = object;
  return [_name isEqualToString:other->_name] &&
    (_imageFileName == other->_imageFileName || [_imageFileName isEqualToString:other->_imageFileName]) &&
    (_overlayFileName == other->_overlayFileName || [_overlayFileName isEqualToString:other->_overlayFileName]);
}

- (NSUInteger)hash
{
  return _name.hash ^ _imageFileName.hash;
}

@end

#pragma mark - DECustomDeviceIssue

@implementation DECustomDeviceIssue

- (instancetype)initWithSeverity:(DECustomDeviceIssueSeverity)severity message:(NSString *)message
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _severity = severity;
  _message = [message copy];
  return self;
}

+ (instancetype)error:(NSString *)message
{
  return [[self alloc] initWithSeverity:DECustomDeviceIssueSeverityError message:message];
}

+ (instancetype)warning:(NSString *)message
{
  return [[self alloc] initWithSeverity:DECustomDeviceIssueSeverityWarning message:message];
}

- (BOOL)isEqual:(id)object
{
  if (![object isKindOfClass:[DECustomDeviceIssue class]]) {
    return NO;
  }
  DECustomDeviceIssue *other = object;
  return _severity == other.severity && [_message isEqualToString:other.message];
}

- (NSUInteger)hash
{
  return _message.hash ^ (NSUInteger)_severity;
}

@end

#pragma mark - DECustomDeviceDraft

@implementation DECustomDeviceDraft {
  /// Keys of the source info.json that the builder does not edit.
  NSDictionary<NSString *, id> *_extraInfo;
  /// The source's hand images, and the info.json that places them, for DECustomDeviceHandsOriginal.
  NSArray<NSString *> *_originalHandsImages;
  NSDictionary<NSString *, id> *_originalInfo;
}

- (instancetype)initWithWorkingDirectoryURL:(NSURL *)workingDirectoryURL
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _workingDirectoryURL = [workingDirectoryURL copy];
  _key = DENewDeviceKey();
  _displayName = @"";
  _deviceIdentifier = @"";
  _platform = @"iOS";
  _type = @"phone";
  _screenSize = CGSizeMake(393, 852);
  _screenScale = 3;
  _variants = @[];
  _supportedOrientations = DECustomDeviceOrientationMaskAll;
  _defaultOrientation = DECustomDeviceOrientationPortrait;
  _extraInfo = @{};
  _originalHandsImages = @[];
  return self;
}

+ (nullable instancetype)draftWithKind:(DECustomDeviceKind)kind error:(NSError **)error
{
  NSURL *workingDirectoryURL = DENewWorkingDirectory(error);
  if (!workingDirectoryURL) {
    return nil;
  }
  DECustomDeviceDraft *draft = [[self alloc] initWithWorkingDirectoryURL:workingDirectoryURL];
  switch (kind) {
    case DECustomDeviceKindPhone:
      draft.displayName = NSLocalizedString(@"My Phone", @"Name of a new custom phone in the device builder");
      [draft _adoptType:@"phone"];
      draft.screenSize = CGSizeMake(393, 852);
      draft.screenScale = 3;
      draft.cornerRadius = 55;
      draft.portraitSafeArea = NSEdgeInsetsMake(59, 0, 34, 0);
      draft.landscapeSafeArea = NSEdgeInsetsMake(0, 59, 21, 59);
      break;
    case DECustomDeviceKindTablet:
      draft.displayName = NSLocalizedString(@"My Tablet", @"Name of a new custom tablet in the device builder");
      [draft _adoptType:@"tablet"];
      draft.screenSize = CGSizeMake(820, 1180);
      draft.screenScale = 2;
      draft.cornerRadius = 18;
      draft.portraitSafeArea = NSEdgeInsetsMake(24, 0, 20, 0);
      draft.landscapeSafeArea = NSEdgeInsetsMake(24, 0, 20, 0);
      break;
    case DECustomDeviceKindWatch:
      draft.displayName = NSLocalizedString(@"My Watch", @"Name of a new custom watch in the device builder");
      [draft _adoptType:@"watch"];
      draft.screenSize = CGSizeMake(184, 224);
      draft.screenScale = 2;
      draft.cornerRadius = 36;
      draft.supportedOrientations = DECustomDeviceOrientationMaskPortrait;
      break;
    case DECustomDeviceKindComputer:
      draft.displayName = NSLocalizedString(@"My Computer", @"Name of a new custom computer in the device builder");
      [draft _adoptType:@"computer"];
      draft.screenSize = CGSizeMake(1440, 900);
      draft.screenScale = 2;
      draft.defaultOrientation = DECustomDeviceOrientationLandscapeLeft;
      draft.supportedOrientations = DECustomDeviceOrientationMaskLandscapeLeft;
      break;
    case DECustomDeviceKindTV:
      draft.displayName = NSLocalizedString(@"My TV", @"Name of a new custom television in the device builder");
      [draft _adoptType:@"tv"];
      draft.screenSize = CGSizeMake(1920, 1080);
      draft.screenScale = 1;
      draft.defaultOrientation = DECustomDeviceOrientationLandscapeLeft;
      draft.supportedOrientations = DECustomDeviceOrientationMaskLandscapeLeft;
      break;
  }
  [draft applySuggestedHandsLayout];
  return draft;
}

+ (nullable instancetype)draftFromBundleAtURL:(NSURL *)bundleURL asCopy:(BOOL)asCopy error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *const bundleName = bundleURL.lastPathComponent ?: @"";

  NSError *readError;
  NSData *data = [NSData dataWithContentsOfURL:[bundleURL URLByAppendingPathComponent:kDEInfoFileName]
                                       options:0
                                         error:&readError];
  id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&readError] : nil;
  NSDictionary<NSString *, id> *info = DESafeDictionary(object);
  if (!info) {
    if (error) {
      *error = DEDraftError(
        [NSString stringWithFormat:NSLocalizedString(@"“%@” is not a device the builder can open.", nil), bundleName],
        NSLocalizedString(@"A device is a .origamidevice folder with an info.json file in it.", nil),
        readError);
    }
    return nil;
  }

  NSURL *workingDirectoryURL = DENewWorkingDirectory(error);
  if (!workingDirectoryURL) {
    return nil;
  }
  for (NSURL *child in [fm contentsOfDirectoryAtURL:bundleURL
                         includingPropertiesForKeys:nil
                                            options:NSDirectoryEnumerationSkipsHiddenFiles
                                              error:nil]) {
    NSError *copyError;
    if (![fm copyItemAtURL:child
                     toURL:[workingDirectoryURL URLByAppendingPathComponent:child.lastPathComponent]
                     error:&copyError]) {
      if (error) {
        *error = DEDraftError(
          [NSString stringWithFormat:NSLocalizedString(@"“%@” could not be copied.", nil), bundleName], nil, copyError);
      }
      return nil;
    }
  }

  DECustomDeviceDraft *draft = [[self alloc] initWithWorkingDirectoryURL:workingDirectoryURL];
  [draft _loadInfo:info];
  if (asCopy) {
    return [draft duplicate];
  }
  draft.sourceBundleURL = bundleURL;
  return draft;
}

- (instancetype)duplicate
{
  DECustomDeviceDraft *copy = [self copy];
  copy.sourceBundleURL = nil;
  copy.key = DENewDeviceKey();
  copy.displayName = [NSString
    stringWithFormat:NSLocalizedString(@"%@ Copy", @"Name of a device copied in the device builder"), _displayName];
  return copy;
}

- (void)_loadInfo:(NSDictionary<NSString *, id> *)info
{
  NSMutableDictionary *extra = [info mutableCopy];
  [extra removeObjectsForKeys:DEBuilderKeys().allObjects];
  _extraInfo = [extra copy];

  _key = DESafeString(info[@"key"]) ?: DENewDeviceKey();
  _displayName = DESafeString(info[@"displayName"]) ?: @"";
  _deviceIdentifier = DESafeString(info[@"deviceIdentifier"]) ?: @"";
  _platform = DESafeString(info[@"platform"]) ?: @"";
  _type = DESafeString(info[@"type"]) ?: @"";

  self.screenSize = DESizeFromJSONArray(DESafeArray(info[@"screenSize"]));
  self.screenScale = [DESafeNumber(info[@"screenScale"]) ?: @1 doubleValue];
  _cornerRadius = [DESafeNumber(info[@"deviceCornerRadius"]) doubleValue];
  NSDictionary *safeArea = DESafeDictionary(info[@"safeArea"]);
  _portraitSafeArea = DEEdgeInsetsFromJSONArray(DESafeArray(safeArea[@"portrait"]));
  _landscapeSafeArea = DEEdgeInsetsFromJSONArray(DESafeArray(safeArea[@"landscape"]));

  // Colors: each name in either image dictionary.
  NSDictionary *images = DESafeDictionary(info[@"deviceImages"]) ?: @{};
  NSDictionary *overlays = DESafeDictionary(info[@"deviceOverlayImages"]) ?: @{};
  NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
  for (id name in [images.allKeys arrayByAddingObjectsFromArray:overlays.allKeys]) {
    if ([name isKindOfClass:[NSString class]]) {
      [names addObject:name];
    }
  }
  [names sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
    return [a localizedStandardCompare:b];
  }];
  NSMutableDictionary<NSString *, NSString *> *normalizedNames = [NSMutableDictionary dictionary];
  NSMutableArray<DECustomDeviceFrameVariant *> *variants = [NSMutableArray array];
  for (NSString *name in names) {
    NSString *image = [self _normalizedImageFileName:DESafeString(images[name]) cache:normalizedNames];
    NSString *overlay = [self _normalizedImageFileName:DESafeString(overlays[name]) cache:normalizedNames];
    [variants addObject:[[DECustomDeviceFrameVariant alloc] initWithName:name
                                                           imageFileName:image
                                                         overlayFileName:overlay]];
  }
  _variants = [variants copy];
  _defaultVariantName = DESafeString(info[@"deviceImageDefault"]);
  if (![names containsObject:_defaultVariantName ?: @""] && [names containsObject:kDeviceDefaultColor]) {
    _defaultVariantName = kDeviceDefaultColor; // As DEViewerView picks one.
  }

  // Screen placement, from how DEViewerView places the frame: the screen is centered on the frame image's bounds,
  // which are the image's size less deviceImageOffset, pinned to the image's bottom right corner.
  const CGSize imageSize = self.frameImagePixelSize;
  if (imageSize.width > 0 && _screenSize.width > 0) {
    const CGFloat imageScale = [DESafeNumber(info[@"deviceImageScale"]) ?: @1 doubleValue];
    const CGSize offset = DESizeFromJSONArray(DESafeArray(info[@"deviceImageOffset"]));
    // DEViewerView sizes a frame by its resolution, which normalizing it to 72 dpi above took away.
    NSString *const frame =
      DESafeString(images[self.defaultVariantName]) ?: DESafeString(overlays[self.defaultVariantName]);
    const CGFloat resolution = DECustomDeviceImageDPI([self URLForFileName:frame]) / 72;
    _screenWidthInImage = _screenSize.width * _screenScale * imageScale * resolution;
    _screenCenterInImage = CGPointMake((imageSize.width + offset.width) / 2, (imageSize.height + offset.height) / 2);
  }

  // Hands
  NSArray<NSString *> *hands = [DESafeArray(info[@"handsImages"]) filter:^BOOL(id obj) {
    return [obj isKindOfClass:[NSString class]];
  }];
  _originalHandsImages = hands ?: @[];
  if (hands.count == 0) {
    _hands = DECustomDeviceHandsNone;
  } else if ([hands isEqualToArray:DEPhoneHandImages()] || [hands isEqualToArray:@[ DEPhoneHandImages()[0] ]]) {
    _hands = DECustomDeviceHandsPhone;
  } else if ([hands isEqualToArray:DETabletHandImages()]) {
    _hands = DECustomDeviceHandsTablet;
  } else {
    _hands = DECustomDeviceHandsOriginal;
  }
  _originalInfo = info;
  [self _applyOriginalHandsLayout];

  _shadowOffset = DESizeFromJSONArray(DESafeArray(info[@"shadowOffset"]));
  _showsShadow = _shadowOffset.width != 0 || _shadowOffset.height != 0;
  _mouseInput = DESafeBool(info[@"mouseInput"]);

  // Orientations default to supported when the key is missing, as in DEDeviceInfo.
  DECustomDeviceOrientationMask supported = 0;
  for (NSInteger o = 0; o < 4; o++) {
    id value = info[kDEOrientationSupportKeys[o]];
    if (value == nil || [DESafeNumber(value) boolValue]) {
      supported |= (1 << o);
    }
  }
  _supportedOrientations = supported;
  _defaultOrientation = DECustomDeviceOrientationPortrait;
  NSString *defaultOrientation = DESafeString(info[@"defaultDeviceOrientation"]);
  for (NSInteger o = 0; o < 4; o++) {
    if ([defaultOrientation isEqualToString:kDEOrientationNames[o]]) {
      _defaultOrientation = (DECustomDeviceOrientation)o;
    }
  }
}

/// Images that are not 72 dpi are rewritten as 72 dpi PNGs, which DEViewerView sizes by their pixels.
- (nullable NSString *)_normalizedImageFileName:(nullable NSString *)fileName
                                          cache:(NSMutableDictionary<NSString *, NSString *> *)cache
{
  if (fileName.length == 0) {
    return nil;
  }
  if (NSString *done = cache[fileName]) {
    return done;
  }
  NSURL *url = [self URLForFileName:fileName];
  NSString *result = fileName;
  if (url && [[NSFileManager defaultManager] fileExistsAtPath:url.path] && DECustomDeviceImageDPI(url) != 72) {
    result = [self importImageAtURL:url suggestedName:fileName.stringByDeletingPathExtension error:nil] ?: fileName;
  }
  // Read dimensions on the loading queue for later validation and drawing.
  [self pixelSizeForFileName:result];
  cache[fileName] = result;
  return result;
}

- (id)copyWithZone:(nullable NSZone *)zone
{
  DECustomDeviceDraft *copy = [[DECustomDeviceDraft alloc] initWithWorkingDirectoryURL:_workingDirectoryURL];
  copy->_sourceBundleURL = _sourceBundleURL;
  copy->_key = _key;
  copy->_displayName = _displayName;
  copy->_deviceIdentifier = _deviceIdentifier;
  copy->_platform = _platform;
  copy->_type = _type;
  copy->_screenSize = _screenSize;
  copy->_screenScale = _screenScale;
  copy->_cornerRadius = _cornerRadius;
  copy->_portraitSafeArea = _portraitSafeArea;
  copy->_landscapeSafeArea = _landscapeSafeArea;
  copy->_variants = _variants;
  copy->_defaultVariantName = _defaultVariantName;
  copy->_screenCenterInImage = _screenCenterInImage;
  copy->_screenWidthInImage = _screenWidthInImage;
  copy->_supportedOrientations = _supportedOrientations;
  copy->_defaultOrientation = _defaultOrientation;
  copy->_hands = _hands;
  copy->_handsScale = _handsScale;
  copy->_handsOffset = _handsOffset;
  copy->_handsOnTop = _handsOnTop;
  copy->_showsShadow = _showsShadow;
  copy->_shadowOffset = _shadowOffset;
  copy->_mouseInput = _mouseInput;
  copy->_extraInfo = _extraInfo;
  copy->_originalHandsImages = _originalHandsImages;
  copy->_originalInfo = _originalInfo;
  return copy;
}

#pragma mark - Frame

- (CGSize)pixelSizeForFileName:(nullable NSString *)fileName
{
  NSURL *url = [self URLForFileName:fileName];
  if (!url) {
    return CGSizeZero;
  }
  NSString *const path = url.path;
  if (NSValue *cached = [DEPixelSizeCache() objectForKey:path]) {
    return cached.sizeValue;
  }
  const CGSize size = DECustomDeviceImagePixelSize(url);
  if (size.width > 0) {
    [DEPixelSizeCache() setObject:[NSValue valueWithSize:size] forKey:path];
  }
  return size;
}

- (nullable NSString *)defaultVariantName
{
  NSArray<NSString *> *const names = [_variants valueForKey:@"name"];
  return [names containsObject:_defaultVariantName ?: @""] ? _defaultVariantName : names.firstObject;
}

- (CGSize)frameImagePixelSize
{
  // The default color's, if it has an image: the sizes can differ, and the colors' order isn't saved.
  NSString *const defaultName = self.defaultVariantName;
  CGSize found = CGSizeZero;
  for (DECustomDeviceFrameVariant *variant in _variants) {
    const CGSize size = [self pixelSizeForFileName:variant.imageFileName ?: variant.overlayFileName];
    if (size.width > 0 && size.height > 0 && (found.width <= 0 || [variant.name isEqualToString:defaultName])) {
      found = size;
    }
  }
  return found;
}

- (BOOL)hasFrameImage
{
  return self.frameImagePixelSize.width > 0;
}

- (CGFloat)_screenAspectRatio
{
  return _screenSize.width > 0 && _screenSize.height > 0 ? _screenSize.height / _screenSize.width : 1;
}

- (CGRect)screenRectInImage
{
  const CGFloat width = _screenWidthInImage;
  const CGFloat height = width * self._screenAspectRatio;
  return CGRectMake(_screenCenterInImage.x - width / 2, _screenCenterInImage.y - height / 2, width, height);
}

- (void)setScreenRectInImage:(CGRect)rect
{
  _screenCenterInImage = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
  _screenWidthInImage = MAX(1, rect.size.width);
}

- (CGFloat)pixelsPerPoint
{
  if (self.hasFrameImage && _screenWidthInImage > 0 && _screenSize.width > 0) {
    return _screenWidthInImage / _screenSize.width;
  }
  return _screenScale > 0 ? _screenScale : 1;
}

- (void)centerScreenInFrame
{
  const CGSize imageSize = self.frameImagePixelSize;
  if (imageSize.width <= 0) {
    return;
  }
  const CGFloat fill = 0.84;
  _screenWidthInImage = MIN(imageSize.width * fill, imageSize.height * fill / self._screenAspectRatio);
  _screenCenterInImage = CGPointMake(imageSize.width / 2, imageSize.height / 2);
}

- (void)selectDefaultOrientation:(DECustomDeviceOrientation)orientation
{
  if (DECustomDeviceOrientationIsLandscape(_defaultOrientation) != DECustomDeviceOrientationIsLandscape(orientation)) {
    _screenWidthInImage *= self._screenAspectRatio; // The height becomes the width, at the same scale.
    _screenSize = CGSizeMake(_screenSize.height, _screenSize.width);
  }
  _defaultOrientation = orientation;
  _supportedOrientations |= 1 << orientation;
}

#pragma mark - Hands

/// Sets the type and everything that goes with it.
- (void)_adoptType:(NSString *)type
{
  _type = [type copy];
  DETypeDefaults defaults;
  if (DEGetTypeDefaults(type, &defaults)) {
    _platform = defaults.platforms.firstObject;
    _mouseInput = defaults.mouseInput;
    _showsShadow = !CGSizeEqualToSize(defaults.shadowOffset, CGSizeZero);
    _shadowOffset = defaults.shadowOffset;
    _hands = defaults.hands;
  }
}

- (void)setTypeWithDefaults:(NSString *)type
{
  DETypeDefaults old = {}, now = {};
  const BOOL hadDefaults = DEGetTypeDefaults(_type, &old);
  _type = [type copy];
  if (!DEGetTypeDefaults(type, &now)) {
    return;
  }
  if (![now.platforms containsObject:_platform]) {
    _platform = now.platforms.firstObject;
  }
  if (hadDefaults && _mouseInput == old.mouseInput) {
    _mouseInput = now.mouseInput;
  }
  const BOOL oldShadow = !CGSizeEqualToSize(old.shadowOffset, CGSizeZero);
  if (hadDefaults && _showsShadow == oldShadow && (!oldShadow || CGSizeEqualToSize(_shadowOffset, old.shadowOffset))) {
    _showsShadow = !CGSizeEqualToSize(now.shadowOffset, CGSizeZero);
    _shadowOffset = now.shadowOffset;
  }
  if (hadDefaults && _hands == old.hands && _hands != now.hands) {
    _hands = now.hands;
    [self applySuggestedHandsLayout];
  }
}

- (BOOL)hasOriginalHands
{
  return _originalHandsImages.count > 0 && ![_originalHandsImages isEqualToArray:DEPhoneHandImages()] &&
    ![_originalHandsImages isEqualToArray:DETabletHandImages()];
}

/// As it is saved, which the frame's scale depends on.
- (void)setScreenSize:(CGSize)screenSize
{
  _screenSize = CGSizeMake(DERound(screenSize.width, 2), DERound(screenSize.height, 2));
}

- (void)setScreenScale:(CGFloat)screenScale
{
  screenScale = DERound(screenScale, 3);
  if (_screenScale > 0) {
    _handsScale *= screenScale / _screenScale;
  }
  _screenScale = screenScale;
}

- (void)_applyOriginalHandsLayout
{
  const CGFloat screenScale = [DESafeNumber(_originalInfo[@"screenScale"]) ?: @1 doubleValue];
  _handsScale = [DESafeNumber(_originalInfo[@"handsImageScale"]) doubleValue];
  if (screenScale > 0) {
    _handsScale *= _screenScale / screenScale;
  }
  _handsOffset = DESizeFromJSONArray(DESafeArray(_originalInfo[@"handsImageOffset"]));
  _handsOnTop = DESafeBool(_originalInfo[@"handsOnTop"]);
}

- (void)applySuggestedHandsLayout
{
  // Hands look right when their size follows the device's width in points. These factors match the built-in iPhone
  // and iPad devices.
  const CGFloat narrowSide = MIN(_screenSize.width, _screenSize.height);
  switch (_hands) {
    case DECustomDeviceHandsPhone:
      _handsScale = std::round(0.00127 * narrowSide * _screenScale * 1000) / 1000;
      _handsOffset = CGSizeMake(0, -14);
      _handsOnTop = NO;
      break;
    case DECustomDeviceHandsTablet:
      _handsScale = std::round(0.00054 * narrowSide * _screenScale * 1000) / 1000;
      _handsOffset = CGSizeZero;
      _handsOnTop = YES;
      break;
    case DECustomDeviceHandsOriginal:
      [self _applyOriginalHandsLayout];
      break;
    case DECustomDeviceHandsNone:
      break;
  }
}

#pragma mark - Output

- (CGFloat)deviceImageScale
{
  return _screenScale > 0 ? DERound(self.pixelsPerPoint / _screenScale, 6) : 1;
}

- (CGSize)deviceImageOffset
{
  const CGSize imageSize = self.frameImagePixelSize;
  if (imageSize.width <= 0) {
    return CGSizeZero;
  }
  return CGSizeMake(DERound(2 * _screenCenterInImage.x - imageSize.width, 2),
                    DERound(2 * _screenCenterInImage.y - imageSize.height, 2));
}

- (NSEdgeInsets)deviceInsets
{
  const CGSize imageSize = self.frameImagePixelSize;
  if (imageSize.width <= 0) {
    return NSEdgeInsetsZero;
  }
  // From the rounded scale and offset, so that a device read back has the same insets.
  const CGSize offset = self.deviceImageOffset;
  const CGFloat width = _screenSize.width * _screenScale * self.deviceImageScale;
  const CGFloat height = width * self._screenAspectRatio;
  return NSEdgeInsetsMake(MAX(0, (imageSize.height + offset.height - height) / 2),
                          MAX(0, (imageSize.width + offset.width - width) / 2),
                          MAX(0, (imageSize.height - offset.height - height) / 2),
                          MAX(0, (imageSize.width - offset.width - width) / 2));
}

- (NSDictionary<NSString *, id> *)infoDictionary
{
  NSMutableDictionary<NSString *, id> *info = [_extraInfo mutableCopy] ?: [NSMutableDictionary dictionary];

  info[@"key"] = _key;
  info[@"displayName"] = _displayName;
  if (_deviceIdentifier.length > 0) {
    info[@"deviceIdentifier"] = _deviceIdentifier;
  }
  info[@"platform"] = _platform;
  info[@"type"] = _type;

  info[@"screenSize"] = DESizeArray(_screenSize, 2);
  info[@"screenScale"] = DENumber(_screenScale, 3);
  info[@"deviceCornerRadius"] = DENumber(_cornerRadius, 2);
  info[@"safeArea"] = @{
    @"portrait" : DEInsetsArray(_portraitSafeArea, 2),
    @"landscape" : DEInsetsArray(_landscapeSafeArea, 2),
  };

  if (self.hasFrameImage) {
    NSMutableDictionary<NSString *, NSString *> *images = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *overlays = [NSMutableDictionary dictionary];
    for (DECustomDeviceFrameVariant *variant in _variants) {
      images[variant.name] = variant.imageFileName;
      overlays[variant.name] = variant.overlayFileName;
    }
    if (images.count > 0) {
      info[@"deviceImages"] = images;
    }
    if (overlays.count > 0) {
      info[@"deviceOverlayImages"] = overlays;
    }
    info[@"deviceImageDefault"] = self.defaultVariantName;
    info[@"deviceImageScale"] = @(self.deviceImageScale);
    info[@"deviceImageOffset"] = DESizeArray(self.deviceImageOffset, 2);
    info[@"deviceInsets"] = DEInsetsArray(self.deviceInsets, 2);
  }

  NSArray<NSString *> *hands = nil;
  switch (_hands) {
    case DECustomDeviceHandsPhone:
      hands = DEPhoneHandImages();
      info[@"hasDiverseHands"] = @YES;
      break;
    case DECustomDeviceHandsTablet:
      hands = DETabletHandImages();
      break;
    case DECustomDeviceHandsOriginal:
      hands = _originalHandsImages.count > 0 ? _originalHandsImages : nil;
      break;
    case DECustomDeviceHandsNone:
      break;
  }
  if (hands) {
    info[@"handsImages"] = hands;
    info[@"handsImageScale"] = DENumber(_handsScale, 4);
    info[@"handsImageOffset"] = DESizeArray(_handsOffset, 2);
    if (_handsOnTop) {
      info[@"handsOnTop"] = @YES;
    }
  }

  if (_showsShadow && (_shadowOffset.width != 0 || _shadowOffset.height != 0)) {
    info[@"shadowOffset"] = DESizeArray(_shadowOffset, 2);
  }
  info[@"mouseInput"] = @(_mouseInput);

  info[@"defaultDeviceOrientation"] = kDEOrientationNames[_defaultOrientation];
  for (NSInteger o = 0; o < 4; o++) {
    info[kDEOrientationSupportKeys[o]] = @((_supportedOrientations & (1 << o)) != 0);
  }

  return info;
}

- (DEDeviceInfo *)previewDevice
{
  return [DEDeviceInfo deviceWithSerializedRepresentation:self.infoDictionary bundleURL:_workingDirectoryURL];
}

- (NSArray<DECustomDeviceIssue *> *)issues
{
  NSMutableArray<DECustomDeviceIssue *> *issues = [NSMutableArray array];

  NSString *const name = [_displayName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  if (name.length == 0) {
    [issues addObject:[DECustomDeviceIssue error:NSLocalizedString(@"Give the device a name.", nil)]];
  }
  if (MIN(_screenSize.width, _screenSize.height) < 1 || MAX(_screenSize.width, _screenSize.height) > 100000) {
    [issues addObject:[DECustomDeviceIssue
                        error:NSLocalizedString(@"The screen’s width and height must be from 1 to 100,000.", nil)]];
  }
  if (_screenScale <= 0 || _screenScale > 100) {
    [issues addObject:[DECustomDeviceIssue
                        error:NSLocalizedString(@"The screen scale must be more than 0, and 100 at most.", nil)]];
  }
  if ((_supportedOrientations & DECustomDeviceOrientationMaskAll) == 0) {
    [issues addObject:[DECustomDeviceIssue error:NSLocalizedString(@"Turn on at least one orientation.", nil)]];
  } else if ((_supportedOrientations & (1 << _defaultOrientation)) == 0) {
    [issues
      addObject:[DECustomDeviceIssue
                  error:NSLocalizedString(@"The default orientation must be one of the supported orientations.", nil)]];
  }

  NSMutableSet<NSString *> *seenNames = [NSMutableSet set];
  NSMutableSet<NSString *> *checkedFiles = [NSMutableSet set];
  CGSize firstSize = CGSizeZero;
  BOOL mixedSizes = NO;
  for (DECustomDeviceFrameVariant *variant in _variants) {
    NSString *const variantName =
      [variant.name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (variantName.length == 0) {
      [issues addObject:[DECustomDeviceIssue error:NSLocalizedString(@"Every color frame needs a name.", nil)]];
    } else if ([seenNames containsObject:variantName]) {
      [issues addObject:[DECustomDeviceIssue
                          error:[NSString stringWithFormat:NSLocalizedString(@"Two color frames are named “%@”.", nil),
                                                           variantName]]];
    }
    [seenNames addObject:variantName];

    if (!variant.imageFileName && !variant.overlayFileName) {
      [issues addObject:[DECustomDeviceIssue
                          error:[NSString stringWithFormat:NSLocalizedString(@"“%@” has no frame image.", nil),
                                                           variantName.length ? variantName : @"?"]]];
    }
    for (NSString *fileName in @[ variant.imageFileName ?: @"", variant.overlayFileName ?: @"" ]) {
      if (fileName.length == 0 || [checkedFiles containsObject:fileName]) {
        continue;
      }
      [checkedFiles addObject:fileName];
      const CGSize size = [self pixelSizeForFileName:fileName];
      if (size.width <= 0) {
        [issues
          addObject:[DECustomDeviceIssue
                      error:[NSString stringWithFormat:NSLocalizedString(@"“%@” could not be read.", nil), fileName]]];
      } else if (firstSize.width <= 0) {
        firstSize = size;
      } else if (!CGSizeEqualToSize(size, firstSize)) {
        mixedSizes = YES;
      }
    }
  }
  if (mixedSizes) {
    [issues
      addObject:[DECustomDeviceIssue
                  warning:NSLocalizedString(
                            @"The frame images are different sizes, so the screen lines up with only some of them.",
                            nil)]];
  }

  if (self.hasFrameImage) {
    const CGSize imageSize = self.frameImagePixelSize;
    const CGRect bounds = CGRectMake(0, 0, imageSize.width, imageSize.height);
    if (!CGRectContainsRect(CGRectInset(bounds, -0.5, -0.5), self.screenRectInImage)) {
      [issues addObject:[DECustomDeviceIssue
                          warning:NSLocalizedString(@"The screen goes past the edge of the frame image.", nil)]];
    }
  }
  if (_cornerRadius > MIN(_screenSize.width, _screenSize.height) / 2 + 0.01) {
    [issues addObject:[DECustomDeviceIssue
                        warning:NSLocalizedString(@"The corner radius is more than half the screen's width.", nil)]];
  }
  for (NSValue *value in @[
         [NSValue valueWithEdgeInsets:_portraitSafeArea],
         [NSValue valueWithEdgeInsets:_landscapeSafeArea],
       ]) {
    const NSEdgeInsets insets = value.edgeInsetsValue;
    const BOOL negative = insets.top < 0 || insets.left < 0 || insets.bottom < 0 || insets.right < 0;
    if (negative) {
      [issues addObject:[DECustomDeviceIssue error:NSLocalizedString(@"Safe areas cannot be negative.", nil)]];
      break;
    }
  }
  return issues;
}

- (BOOL)canSave
{
  for (DECustomDeviceIssue *issue in self.issues) {
    if (issue.severity == DECustomDeviceIssueSeverityError) {
      return NO;
    }
  }
  return YES;
}

#pragma mark - Files

+ (NSString *)bundleFileNameForDisplayName:(NSString *)displayName
{
  return [DESanitizedFileName(displayName, @"Device") stringByAppendingPathExtension:@"origamidevice"];
}

- (nullable NSURL *)URLForFileName:(nullable NSString *)fileName
{
  // Only files in the bundle: a name from an imported info.json mustn't reach outside it.
  if (fileName.length == 0 || [fileName containsString:@":"] || [fileName.pathComponents containsObject:@".."] ||
      fileName.isAbsolutePath) {
    return nil;
  }
  return [_workingDirectoryURL URLByAppendingPathComponent:fileName isDirectory:NO];
}

- (nullable NSString *)importImageAtURL:(NSURL *)url suggestedName:(NSString *)suggestedName error:(NSError **)error
{
  DECustomDevicePreparedImage *image = [DECustomDevicePreparedImage imageAtURL:url detectScreen:NO error:error];
  return image ? [self writePreparedImage:image suggestedName:suggestedName error:error] : nil;
}

- (nullable NSString *)writePreparedImage:(DECustomDevicePreparedImage *)image
                            suggestedName:(NSString *)suggestedName
                                    error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *const base = DESanitizedFileName(suggestedName, @"Frame");
  NSString *fileName = [base stringByAppendingPathExtension:@"png"];
  for (NSInteger n = 2; [fm fileExistsAtPath:[self URLForFileName:fileName].path]; n++) {
    fileName = [[NSString stringWithFormat:@"%@ %ld", base, (long)n] stringByAppendingPathExtension:@"png"];
  }

  NSError *writeError;
  NSURL *destination = [self URLForFileName:fileName];
  if (![image.pngData writeToURL:destination options:NSDataWritingAtomic error:&writeError]) {
    if (error) {
      *error = DEDraftError(NSLocalizedString(@"The image could not be added to the device.", nil), nil, writeError);
    }
    return nil;
  }
  [DEPixelSizeCache() setObject:[NSValue valueWithSize:image.pixelSize] forKey:destination.path];
  return fileName;
}

/// The files a saved bundle needs besides info.json.
- (NSSet<NSString *> *)_filesToWrite
{
  NSMutableSet<NSString *> *files = [NSMutableSet set];
  for (DECustomDeviceFrameVariant *variant in _variants) {
    if (variant.imageFileName) {
      [files addObject:variant.imageFileName];
    }
    if (variant.overlayFileName) {
      [files addObject:variant.overlayFileName];
    }
  }
  if (_hands == DECustomDeviceHandsOriginal) {
    for (NSString *hand in _originalHandsImages) {
      if ([self URLForFileName:hand]) {
        [files addObject:hand];
      }
    }
  }
  // Other files that came with the bundle, such as a license, but not images it no longer uses.
  // Copy leaves only. Adding both a directory and a referenced file inside it would copy that file twice.
  NSDirectoryEnumerator<NSURL *> *enumerator =
    [[NSFileManager defaultManager] enumeratorAtURL:_workingDirectoryURL
                         includingPropertiesForKeys:@[ NSURLIsRegularFileKey ]
                                            options:NSDirectoryEnumerationSkipsHiddenFiles
                                       errorHandler:nil];
  for (NSURL *child in enumerator) {
    NSNumber *regular;
    [child getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil];
    if (regular.boolValue && ![DEImageExtensions() containsObject:child.pathExtension.lowercaseString]) {
      NSArray<NSString *> *parts = child.pathComponents;
      NSRange relative = NSMakeRange(parts.count - enumerator.level, enumerator.level);
      NSString *name = [NSString pathWithComponents:[parts subarrayWithRange:relative]];
      if (![name isEqualToString:kDEInfoFileName]) {
        [files addObject:name];
      }
    }
  }
  return files;
}

- (BOOL)writeBundleToURL:(NSURL *)url error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *const failure = [NSString
    stringWithFormat:NSLocalizedString(@"“%@” could not be saved.", nil), _displayName.length ? _displayName : @"?"];

  // Write next to the destination, then swap it in, so a failure leaves the old bundle alone.
  NSURL *parent = url.URLByDeletingLastPathComponent;
  NSURL *staging = [parent
    URLByAppendingPathComponent:[NSString stringWithFormat:@".%@.%@", url.lastPathComponent, [NSUUID UUID].UUIDString]
                    isDirectory:YES];
  NSError *stepError;
  BOOL ok = [fm createDirectoryAtURL:staging withIntermediateDirectories:YES attributes:nil error:&stepError];

  if (ok) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:self.infoDictionary
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                     error:&stepError];
    ok = json &&
      [json writeToURL:[staging URLByAppendingPathComponent:kDEInfoFileName]
               options:NSDataWritingAtomic
                 error:&stepError];
  }
  for (NSString *fileName in self._filesToWrite) {
    if (!ok) {
      break;
    }
    NSURL *source = [self URLForFileName:fileName];
    if (!source) {
      continue;
    }
    NSURL *destination = [staging URLByAppendingPathComponent:fileName];
    [fm createDirectoryAtURL:destination.URLByDeletingLastPathComponent
      withIntermediateDirectories:YES
                       attributes:nil
                            error:nil];
    ok = [fm copyItemAtURL:source toURL:destination error:&stepError];
  }
  if (ok) {
    if ([fm fileExistsAtPath:url.path]) {
      ok = [fm replaceItemAtURL:url
                  withItemAtURL:staging
                 backupItemName:nil
                        options:0
               resultingItemURL:nil
                          error:&stepError];
    } else {
      ok = [fm moveItemAtURL:staging toURL:url error:&stepError];
    }
  }

  if (!ok) {
    [fm removeItemAtURL:staging error:nil];
    if (error) {
      *error = DEDraftError(failure, nil, stepError);
    }
  }
  return ok;
}

@end

NS_ASSUME_NONNULL_END
