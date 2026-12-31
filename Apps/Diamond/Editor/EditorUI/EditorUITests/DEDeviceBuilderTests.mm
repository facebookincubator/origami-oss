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

#import <XCTest/XCTest.h>

#include <algorithm>
#include <cmath>
#include <vector>

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DiamondPreferences/DEPreferences.h>
#import <ImageIO/ImageIO.h>
#import <EditorUI/DECustomDeviceDraft.h>
#import <Inspector/DEInspectorRow.h>
#import <Inspector/DEInspectorRowStackView.h>
#import <Inspector/DEInspectorSectionView.h>
#import <Inspector/DEInspectorTextField.h>
#import <EditorLib/DEPortValueComponentResponder.h>
#import <EditorUtils/DEScrubbing.h>
#import <LayerHierarchyLib/DEInspectorRowControllers.h>
#import <LayerHierarchyLib/DEInspectorTextRowControllers.h>
#import <Model/DEPortModel.h>
#import <Model/DEValue.h>
#import <ViewUtils/DEMultiParameterAction.h>
#import <EditorUI/DECustomDeviceImageAnalysis.h>
#import <EditorUI/DECustomDeviceStore.h>
#import <EditorUI/DEDeviceBuilderCanvasView.h>
#import <EditorUI/DEDeviceBuilderFileController.h>
#import <EditorUI/DEDeviceBuilderFramePlacement.h>
#import <EditorUI/DEDeviceBuilderInspectorViewController.h>
#import <EditorUI/DEDeviceBuilderPreviewView.h>
#import <EditorUI/DEDeviceBuilderWindowController.h>
#import <ViewerEditorLib/DEViewerView.h>
// After DEViewerView.h, which it extends.
#import <ViewerEditorLib/DEViewerView+Private.h>

NS_ASSUME_NONNULL_BEGIN

/// The built-in devices in the source tree.
static NSURL *DEBuiltinDevicesURL()
{
  NSURL *thisFile = [NSURL fileURLWithPath:@__FILE__];
  NSURL *editor = thisFile.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
  return [editor URLByAppendingPathComponent:@"ViewerEditorLib/ViewerEditorLib/Devices" isDirectory:YES];
}

static NSURL *DEBuiltinDeviceURL(NSString *name)
{
  return [DEBuiltinDevicesURL() URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"origamidevice"]
                                                isDirectory:YES];
}

static DECustomDeviceDraft *DEiPhone16Copy()
{
  NSError *error;
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(@"iPhone 16")
                                                                  asCopy:YES
                                                                   error:&error];
  XCTAssertNotNil(draft, @"%@", error);
  return draft;
}

static NSWindow *DEWindowWithContent(NSView *view)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:view.frame
                                                 styleMask:NSWindowStyleMaskBorderless
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  window.releasedWhenClosed = NO;
  window.contentView = view;
  return window;
}

/// A frame image: opaque red with a transparent rounded opening, written as a PNG.
static void DEWriteFrameImage(NSURL *url, CGSize size, CGRect opening, CGFloat radius, CGFloat dpi)
{
  CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(
    NULL, (size_t)size.width, (size_t)size.height, 8, 0, colorSpace, kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(colorSpace);
  CGContextSetRGBFillColor(context, 1, 0, 0, 1);
  CGContextFillRect(context, CGRectMake(0, 0, size.width, size.height));
  // Bitmap contexts are y-up; the opening is given from the top left.
  CGRect flipped = opening;
  flipped.origin.y = size.height - CGRectGetMaxY(opening);
  CGPathRef path = CGPathCreateWithRoundedRect(flipped, radius, radius, NULL);
  CGContextAddPath(context, path);
  CGContextSetBlendMode(context, kCGBlendModeClear);
  CGContextFillPath(context);
  CGPathRelease(path);
  CGImageRef image = CGBitmapContextCreateImage(context);
  CGContextRelease(context);

  CGImageDestinationRef destination =
    CGImageDestinationCreateWithURL((__bridge CFURLRef)url, CFSTR("public.png"), 1, NULL);
  NSDictionary *properties = @{
    (__bridge NSString *)kCGImagePropertyDPIWidth : @(dpi),
    (__bridge NSString *)kCGImagePropertyDPIHeight : @(dpi),
  };
  CGImageDestinationAddImage(destination, image, (__bridge CFDictionaryRef)properties);
  CGImageDestinationFinalize(destination);
  CFRelease(destination);
  CGImageRelease(image);
}

@interface DECustomDeviceLibraryRecorder : NSObject <DEDeviceLibraryObserver>
@property (nonatomic, strong) NSMutableArray<NSString *> *events;
@end

@implementation DECustomDeviceLibraryRecorder

- (instancetype)init
{
  self = [super init];
  _events = [NSMutableArray array];
  return self;
}

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary addedDevice:(DEDeviceInfo *)device
{
  [_events addObject:[@"added " stringByAppendingString:device.key]];
}

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary removedDevice:(DEDeviceInfo *)device
{
  [_events addObject:[@"removed " stringByAppendingString:device.key]];
}

@end

@interface DECustomDeviceDraftTests : XCTestCase
@end

@implementation DECustomDeviceDraftTests {
  NSURL *_temporaryURL;
}

- (void)setUp
{
  [super setUp];
  _temporaryURL = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
    URLByAppendingPathComponent:[@"DECustomDeviceDraftTests-" stringByAppendingString:[NSUUID UUID].UUIDString]
                    isDirectory:YES];
  [[NSFileManager defaultManager] createDirectoryAtURL:_temporaryURL
                           withIntermediateDirectories:YES
                                            attributes:nil
                                                 error:nil];
}

- (void)tearDown
{
  [[NSFileManager defaultManager] removeItemAtURL:_temporaryURL error:nil];
  [super tearDown];
}

- (DECustomDeviceDraft *)_draftWithFrameSize:(CGSize)size opening:(CGRect)opening radius:(CGFloat)radius
{
  NSURL *imageURL = [_temporaryURL URLByAppendingPathComponent:@"frame.png"];
  DEWriteFrameImage(imageURL, size, opening, radius, 72);

  NSError *error;
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:&error];
  XCTAssertNotNil(draft, @"%@", error);
  NSString *fileName = [draft importImageAtURL:imageURL suggestedName:@"Red" error:&error];
  XCTAssertNotNil(fileName, @"%@", error);
  draft.variants = @[ [[DECustomDeviceFrameVariant alloc] initWithName:@"Red"
                                                         imageFileName:fileName
                                                       overlayFileName:fileName] ];
  return draft;
}

#pragma mark - Reading built-in devices

- (void)testReadsTheScreenPlacementOfABuiltInDevice
{
  NSError *error;
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(@"iPhone 16")
                                                                  asCopy:NO
                                                                   error:&error];
  XCTAssertNotNil(draft, @"%@", error);

  // 1313 x 2674 pixel frame; 393 x 852 points at 3x, centered.
  XCTAssertTrue(CGSizeEqualToSize(draft.frameImagePixelSize, CGSizeMake(1313, 2674)));
  const CGRect screen = draft.screenRectInImage;
  XCTAssertEqualWithAccuracy(screen.origin.x, 67, 0.01);
  XCTAssertEqualWithAccuracy(screen.origin.y, 59, 0.01);
  XCTAssertEqualWithAccuracy(screen.size.width, 1179, 0.01);
  XCTAssertEqualWithAccuracy(screen.size.height, 2556, 0.01);

  NSDictionary *info = draft.infoDictionary;
  XCTAssertEqualObjects(info[@"key"], @"iPhone16");
  XCTAssertEqualObjects(info[@"deviceImageScale"], @1);
  XCTAssertEqualObjects(info[@"deviceImageOffset"], (@[ @0, @0 ]));
  XCTAssertEqualObjects(info[@"deviceInsets"], (@[ @59, @67, @59, @67 ]));
  XCTAssertEqualObjects(info[@"deviceImageDefault"], @"Black");
  XCTAssertEqual([info[@"deviceImages"] count], 5u);
  XCTAssertEqualObjects(info[@"hasDiverseHands"], @YES);
  XCTAssertEqual(draft.hands, DECustomDeviceHandsPhone);
  XCTAssertEqualWithAccuracy(draft.cornerRadius, 55, 0.001);
  XCTAssertEqualWithAccuracy(draft.portraitSafeArea.top, 59, 0.001);
  XCTAssertEqual(draft.issues.count, 0u, @"%@", draft.issues);
}

- (void)testKeepsTheOffsetsOfDevicesWhoseScreenIsOffCenter
{
  // A monitor on a stand, landscape by default, with a scaled image: the derived values must come back unchanged.
  for (NSString *name in @[ @"Apple iMac Pro", @"GooglePixel3", @"Apple Watch 44mm" ]) {
    NSURL *url = DEBuiltinDeviceURL(name);
    NSDictionary *original = [NSJSONSerialization
      JSONObjectWithData:[NSData dataWithContentsOfURL:[url URLByAppendingPathComponent:@"info.json"]]
                 options:0
                   error:nil];
    DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:url asCopy:NO error:nil];
    NSDictionary *info = draft.infoDictionary;

    NSArray *offset = original[@"deviceImageOffset"] ?: @[ @0, @0 ];
    XCTAssertEqualWithAccuracy([info[@"deviceImageOffset"][0] doubleValue], [offset[0] doubleValue], 0.01, @"%@", name);
    XCTAssertEqualWithAccuracy([info[@"deviceImageOffset"][1] doubleValue], [offset[1] doubleValue], 0.01, @"%@", name);
    XCTAssertEqualWithAccuracy(
      [info[@"deviceImageScale"] doubleValue], [original[@"deviceImageScale"] ?: @1 doubleValue], 0.0001, @"%@", name);
    XCTAssertEqualObjects(
      info[@"defaultDeviceOrientation"], original[@"defaultDeviceOrientation"] ?: @"Portrait", @"%@", name);
  }
}

- (void)testCopiesGetANewKeyAndName
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  XCTAssertNotEqualObjects(draft.key, @"iPhone16");
  XCTAssertTrue([draft.key hasPrefix:@"custom."]);
  XCTAssertEqualObjects(draft.displayName, @"iPhone 16 Copy");
  XCTAssertNil(draft.sourceBundleURL);
}

- (void)testTheDefaultColorIsTheOneTheViewerPicks
{
  // It names none, for which the viewer shows White.
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(@"iPhone 11")
                                                                  asCopy:YES
                                                                   error:nil];
  XCTAssertEqualObjects(draft.defaultVariantName, @"White");
  XCTAssertEqualObjects(draft.infoDictionary[@"deviceImageDefault"], @"White");
}

- (void)testNumbersTooLargeForJSONDoNotReachIt
{
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  draft.cornerRadius = 1e307;
  XCTAssertTrue([NSJSONSerialization isValidJSONObject:draft.infoDictionary]);
  draft.screenSize = CGSizeMake(1e307, 1e307);
  XCTAssertFalse(draft.canSave);
}

#pragma mark - Placement

- (void)testDerivesOffsetScaleAndInsetsFromThePlacement
{
  // A 600 x 1100 frame with its screen left of center and low: 400 x 700 pixels at (60, 300).
  DECustomDeviceDraft *draft = [self _draftWithFrameSize:CGSizeMake(600, 1100)
                                                 opening:CGRectMake(60, 300, 400, 700)
                                                  radius:0];
  draft.screenSize = CGSizeMake(200, 350);
  draft.screenScale = 2;
  [draft setScreenRectInImage:CGRectMake(60, 300, 400, 700)];

  XCTAssertEqualWithAccuracy(draft.pixelsPerPoint, 2, 0.0001);
  XCTAssertEqualWithAccuracy(draft.deviceImageScale, 1, 0.0001);
  // Center (260, 650): offset = 2 * center - size.
  XCTAssertEqualWithAccuracy(draft.deviceImageOffset.width, -80, 0.0001);
  XCTAssertEqualWithAccuracy(draft.deviceImageOffset.height, 200, 0.0001);
  const NSEdgeInsets insets = draft.deviceInsets;
  XCTAssertEqualWithAccuracy(insets.top, 300, 0.0001);
  XCTAssertEqualWithAccuracy(insets.left, 60, 0.0001);
  XCTAssertEqualWithAccuracy(insets.bottom, 100, 0.0001);
  XCTAssertEqualWithAccuracy(insets.right, 140, 0.0001);

  // Doubling the placement's width halves the pixels per point at 2x: a deviceImageScale of 2.
  [draft setScreenRectInImage:CGRectMake(0, 0, 800, 1400)];
  XCTAssertEqualWithAccuracy(draft.deviceImageScale, 2, 0.0001);
}

- (void)testFramesOfOtherResolutionsKeepTheirPlacement
{
  const CGSize size = CGSizeMake(600, 1100);
  const CGRect opening = CGRectMake(60, 300, 400, 700);
  DECustomDeviceDraft *draft = [self _draftWithFrameSize:size opening:opening radius:0];
  draft.screenSize = CGSizeMake(200, 350);
  draft.screenScale = 2;
  [draft setScreenRectInImage:opening];
  NSURL *bundle = [_temporaryURL URLByAppendingPathComponent:@"Retina.origamidevice" isDirectory:YES];
  XCTAssertTrue([draft writeBundleToURL:bundle error:nil]);

  // At 144 dpi the viewer draws the frame half as large, so the screen covers twice the pixels about the same center.
  DEWriteFrameImage(
    [bundle URLByAppendingPathComponent:draft.variants.firstObject.imageFileName], size, opening, 0, 144);
  for (NSUInteger pass = 0; pass < 2; pass++) {
    DECustomDeviceDraft *read = [DECustomDeviceDraft draftFromBundleAtURL:bundle asCopy:NO error:nil];
    XCTAssertTrue(CGRectEqualToRect(read.screenRectInImage, CGRectMake(-140, -50, 800, 1400)),
                  @"%@",
                  NSStringFromRect(read.screenRectInImage));
    // Saving makes the frame 72 dpi, and changes nothing else.
    XCTAssertTrue([read writeBundleToURL:bundle error:nil]);
  }
}

- (void)testFramesOfDifferentSizesKeepTheirPlacement
{
  const CGRect opening = CGRectMake(60, 300, 400, 700);
  DECustomDeviceDraft *draft = [self _draftWithFrameSize:CGSizeMake(600, 1100) opening:opening radius:0];
  NSURL *image = [_temporaryURL URLByAppendingPathComponent:@"larger.png"];
  DEWriteFrameImage(image, CGSizeMake(700, 1300), opening, 0, 72);
  NSString *larger = [draft importImageAtURL:image suggestedName:@"A" error:nil];
  // Listed last here, and first once it is read back.
  draft.defaultVariantName = draft.variants.firstObject.name;
  draft.variants = [draft.variants arrayByAddingObject:[[DECustomDeviceFrameVariant alloc] initWithName:@"A"
                                                                                          imageFileName:larger
                                                                                        overlayFileName:nil]];
  [draft setScreenRectInImage:opening];
  NSURL *bundle = [_temporaryURL URLByAppendingPathComponent:@"Sizes.origamidevice" isDirectory:YES];
  XCTAssertTrue([draft writeBundleToURL:bundle error:nil]);
  DECustomDeviceDraft *read = [DECustomDeviceDraft draftFromBundleAtURL:bundle asCopy:NO error:nil];
  XCTAssertEqualObjects(read.variants.firstObject.name, @"A");
  XCTAssertTrue(CGSizeEqualToSize(read.frameImagePixelSize, CGSizeMake(600, 1100)));
  XCTAssertEqualWithAccuracy(CGRectGetMidX(read.screenRectInImage), CGRectGetMidX(opening), 0.01);
  XCTAssertEqualWithAccuracy(CGRectGetMidY(read.screenRectInImage), CGRectGetMidY(opening), 0.01);
}

- (void)testReadingADeviceBackChangesNothing
{
  const CGRect opening = CGRectMake(60, 300, 400, 700);
  DECustomDeviceDraft *draft = [self _draftWithFrameSize:CGSizeMake(600, 1100) opening:opening radius:0];
  NSURL *bundle = [_temporaryURL URLByAppendingPathComponent:@"Rounding.origamidevice" isDirectory:YES];
  for (NSUInteger i = 1; i <= 60; i++) {
    draft.screenSize = CGSizeMake(200 + i / 7.0, 350 + i / 3.0);
    draft.screenScale = 1 + i / 11.0;
    [draft setScreenRectInImage:CGRectOffset(opening, i / 13.0, -(i / 17.0))];
    XCTAssertTrue([draft writeBundleToURL:bundle error:nil]);
    DECustomDeviceDraft *read = [DECustomDeviceDraft draftFromBundleAtURL:bundle asCopy:NO error:nil];
    XCTAssertEqualObjects(read.infoDictionary, draft.infoDictionary);
  }
}

- (void)testChangingTheDefaultOrientationKeepsTheFramesScale
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  const CGFloat pixelsPerPoint = draft.pixelsPerPoint;
  [draft selectDefaultOrientation:DECustomDeviceOrientationLandscapeLeft];
  XCTAssertTrue(CGSizeEqualToSize(draft.screenSize, CGSizeMake(852, 393)));
  XCTAssertEqualWithAccuracy(draft.pixelsPerPoint, pixelsPerPoint, 0.0001);
}

/// The placement math must agree with DEViewerView: render the viewer and check that its screen fills the opening.
- (void)testViewerShowsTheScreenInTheFramesOpening
{
  const CGSize frameSize = CGSizeMake(600, 1100);
  const CGRect opening = CGRectMake(60, 300, 400, 700);
  DECustomDeviceDraft *draft = [self _draftWithFrameSize:frameSize opening:opening radius:0];
  draft.variants = @[ [draft.variants.firstObject withOverlayFileName:nil] ];
  draft.screenSize = CGSizeMake(200, 350);
  draft.screenScale = 2;
  draft.cornerRadius = 0;
  draft.showsShadow = NO;
  draft.hands = DECustomDeviceHandsNone;
  [draft setScreenRectInImage:opening];

  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 900)
                                                 styleMask:NSWindowStyleMaskBorderless
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  DEViewerView *viewer = [[DEViewerView alloc] initWithFrame:NSMakeRect(0, 0, 900, 900)];
  window.contentView = viewer;
  viewer.backgroundColor = [NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1];
  viewer.showHand = NO;
  viewer.device = draft.previewDevice;
  viewer.deviceColor = @"Red";
  viewer.showDevice = YES;
  viewer.showDeviceProgress = 1;
  viewer.expandProgress = 1;
  viewer.showHandProgress = 0;
  [viewer layout];

  // Render the layer tree (cacheDisplayInRect: draws views, not the viewer's own layers).
  const size_t width = 900, height = 900;
  std::vector<uint8_t> pixels(width * height * 4, 0);
  CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(
    pixels.data(), width, height, 8, width * 4, colorSpace, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(colorSpace);
  [viewer.layer renderInContext:context];
  CGContextRelease(context);

  auto isRed = [&](size_t i) { return pixels[i * 4] > 200 && pixels[i * 4 + 1] < 60 && pixels[i * 4 + 2] < 60; };
  auto isBlue = [&](size_t i) { return pixels[i * 4] < 60 && pixels[i * 4 + 1] < 60 && pixels[i * 4 + 2] > 200; };

  size_t minX = SIZE_MAX, maxX = 0, minY = SIZE_MAX, maxY = 0;
  for (size_t y = 0; y < height; y++) {
    for (size_t x = 0; x < width; x++) {
      if (isRed(y * width + x)) {
        minX = std::min(minX, x);
        maxX = std::max(maxX, x);
        minY = std::min(minY, y);
        maxY = std::max(maxY, y);
      }
    }
  }
  XCTAssertLessThan(minX, maxX, @"The frame was not drawn.");
  if (minX >= maxX) {
    return;
  }
  const double scale = (double)(maxX - minX + 1) / frameSize.width;
  XCTAssertEqualWithAccuracy((maxY - minY + 1) / scale, frameSize.height, 3, @"The frame keeps its proportions.");

  // Whichever way up the render is: inside the frame the background must not show through the opening (the screen
  // covers it), and the screen must not cover the frame (red stays red).
  size_t red = 0, blue = 0;
  for (size_t y = minY; y <= maxY; y++) {
    for (size_t x = minX; x <= maxX; x++) {
      red += isRed(y * width + x);
      blue += isBlue(y * width + x);
    }
  }
  const double openingArea = opening.size.width * opening.size.height * scale * scale;
  const double frameArea = frameSize.width * frameSize.height * scale * scale - openingArea;
  const double edgeTolerance = 2 * (opening.size.width + opening.size.height) * scale * 2; // Two pixels around it.
  XCTAssertLessThan(blue, edgeTolerance, @"The background shows through the opening: the screen is misplaced.");
  XCTAssertEqualWithAccuracy((double)red, frameArea, edgeTolerance, @"The screen covers part of the frame.");
}

- (void)testViewerSurvivesAFrameScaledToNothing
{
  DECustomDeviceDraft *draft = [self _draftWithFrameSize:CGSizeMake(600, 1100)
                                                 opening:CGRectMake(100, 200, 400, 700)
                                                  radius:0];
  // Centered, so the offset is 0, which times infinity isn't a number.
  [draft setScreenRectInImage:CGRectMake(100, 200, 400, 700)];
  draft.screenSize = CGSizeMake(1e10, 1e10); // Mistyped, and shown before it can be corrected.
  DEViewerView *viewer = [[DEViewerView alloc] initWithFrame:NSMakeRect(0, 0, 900, 900)];
  viewer.showDevice = YES;
  viewer.showDeviceProgress = 1;
  XCTAssertNoThrow(viewer.device = draft.previewDevice);
  XCTAssertNoThrow([viewer layout]);
}

#pragma mark - Images

- (void)testDetectsTheScreenOpening
{
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"detect.png"];
  const CGRect opening = CGRectMake(70, 90, 660, 1400);
  DEWriteFrameImage(url, CGSizeMake(800, 1600), opening, 80, 72);

  DECustomDevicePreparedImage *image = [DECustomDevicePreparedImage imageAtURL:url detectScreen:YES error:nil];
  XCTAssertEqualObjects(image.pngData, [NSData dataWithContentsOfURL:url], @"A standard PNG is used as it is.");
  const DECustomDeviceScreenDetection detection = image.detection;
  XCTAssertEqualWithAccuracy(detection.screenRect.origin.x, opening.origin.x, 1.5);
  XCTAssertEqualWithAccuracy(detection.screenRect.origin.y, opening.origin.y, 1.5);
  XCTAssertEqualWithAccuracy(detection.screenRect.size.width, opening.size.width, 2);
  XCTAssertEqualWithAccuracy(detection.screenRect.size.height, opening.size.height, 2);
  XCTAssertEqualWithAccuracy(detection.cornerRadius, 80, 6);
}

- (void)testScreenDetectionFollowsBothSidesOfACutoutButIgnoresDisconnectedPixels
{
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(NULL, 100, 100, 8, 0, space, kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(space);
  CGContextSetRGBFillColor(context, 1, 1, 1, 1);
  CGContextFillRect(context, CGRectMake(0, 0, 100, 100));
  // Two unequal arms, joined below the cutout, and an unrelated hole touching the edge.
  CGContextClearRect(context, CGRectMake(10, 10, 80, 50));
  CGContextClearRect(context, CGRectMake(10, 60, 20, 15));
  CGContextClearRect(context, CGRectMake(70, 60, 20, 30));
  CGContextClearRect(context, CGRectMake(45, 75, 10, 25));
  CGImageRef image = CGBitmapContextCreateImage(context);
  CGContextRelease(context);
  DECustomDeviceScreenDetection result = {};
  XCTAssertTrue(DECustomDeviceDetectScreen(image, &result));
  XCTAssertTrue(CGRectEqualToRect(result.screenRect, CGRectMake(10, 10, 80, 80)));
  CGImageRelease(image);
}

- (void)testDoesNotDetectAScreenWhenTheCenterIsOutsideTheDevice
{
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"open.png"];
  // The "opening" runs off the bottom of the image.
  DEWriteFrameImage(url, CGSizeMake(400, 400), CGRectMake(50, 50, 300, 400), 0, 72);
  DECustomDevicePreparedImage *image = [DECustomDevicePreparedImage imageAtURL:url detectScreen:YES error:nil];
  XCTAssertNotNil(image);
  XCTAssertTrue(CGRectIsNull(image.detection.screenRect));
}

- (void)testImportedImagesAre72DPI
{
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"retina.png"];
  DEWriteFrameImage(url, CGSizeMake(300, 500), CGRectMake(20, 20, 260, 460), 0, 144);
  XCTAssertEqualWithAccuracy(DECustomDeviceImageDPI(url), 144, 0.1);

  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  NSString *fileName = [draft importImageAtURL:url suggestedName:@"Space/Gray" error:nil];
  XCTAssertEqualObjects(fileName, @"Space-Gray.png");
  NSURL *imported = [draft URLForFileName:fileName];
  XCTAssertEqual(DECustomDeviceImageDPI(imported), 72);
  XCTAssertTrue(CGSizeEqualToSize(DECustomDeviceImagePixelSize(imported), CGSizeMake(300, 500)));
  XCTAssertTrue(CGSizeEqualToSize([[NSImage alloc] initWithContentsOfURL:imported].size, CGSizeMake(300, 500)));

  // A second import never overwrites the first, so earlier copies of the draft stay valid.
  XCTAssertEqualObjects([draft importImageAtURL:url suggestedName:@"Space/Gray" error:nil], @"Space-Gray 2.png");
}

- (void)testPhotosAreImportedTheRightWayUp
{
  NSURL *upright = [_temporaryURL URLByAppendingPathComponent:@"upright.png"];
  NSURL *photo = [_temporaryURL URLByAppendingPathComponent:@"photo.jpg"];
  DEWriteFrameImage(upright, CGSizeMake(300, 500), CGRectMake(20, 30, 260, 400), 0, 72);
  CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)upright, NULL);
  CGImageDestinationRef destination =
    CGImageDestinationCreateWithURL((__bridge CFURLRef)photo, CFSTR("public.jpeg"), 1, NULL);
  // Shown turned a quarter clockwise.
  NSDictionary *turned = @{(__bridge NSString *)kCGImagePropertyOrientation : @(kCGImagePropertyOrientationRight)};
  CGImageDestinationAddImageFromSource(destination, source, 0, (__bridge CFDictionaryRef)turned);
  XCTAssertTrue(CGImageDestinationFinalize(destination));
  CFRelease(destination);
  CFRelease(source);

  DECustomDevicePreparedImage *image = [DECustomDevicePreparedImage imageAtURL:photo detectScreen:YES error:nil];
  XCTAssertTrue(CGSizeEqualToSize(image.pixelSize, CGSizeMake(500, 300)), @"%@", NSStringFromSize(image.pixelSize));
  const CGRect screen = image.detection.screenRect;
  XCTAssertEqualWithAccuracy(screen.origin.x, 70, 4);
  XCTAssertEqualWithAccuracy(screen.origin.y, 20, 4);
  XCTAssertEqualWithAccuracy(screen.size.width, 400, 8);
  XCTAssertEqualWithAccuracy(screen.size.height, 260, 8);
}

- (void)testReplacingAFrameKeepsItsSharedOverlayAndPlacement
{
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Blue.png"];
  DEWriteFrameImage(url, CGSizeMake(300, 500), CGRectMake(20, 20, 260, 460), 0, 72);
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  NSString *file = [draft importImageAtURL:url suggestedName:@"Blue" error:nil];
  draft.variants = @[ [[DECustomDeviceFrameVariant alloc] initWithName:@"Blue"
                                                         imageFileName:file
                                                       overlayFileName:file] ];
  draft.screenCenterInImage = CGPointMake(130, 220);
  draft.screenWidthInImage = 200;
  DECustomDeviceDraft *copy = [draft duplicate];
  DEDeviceBuilderFramePlacement *placement = [DEDeviceBuilderFramePlacement importURL:url
                                                                                draft:copy
                                                                            colorName:@"Blue"
                                                                              overlay:NO
                                                                                error:nil];
  XCTAssertNotNil(placement);
  XCTAssertFalse(placement.firstFrame);
  [placement applyToDraft:copy fillOpening:NO];
  DECustomDeviceFrameVariant *updated = copy.variants.firstObject;
  XCTAssertNotEqualObjects(file, updated.imageFileName);
  XCTAssertEqualObjects(updated.imageFileName, updated.overlayFileName);
  XCTAssertTrue(CGRectEqualToRect(copy.screenRectInImage, draft.screenRectInImage));
  XCTAssertEqualObjects(draft.variants.firstObject.imageFileName, file);
}

- (void)testASquareOpeningGivesTheScreenSquareCorners
{
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Square.png"];
  DEWriteFrameImage(url, CGSizeMake(300, 500), CGRectMake(20, 20, 260, 460), 0, 72);
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  XCTAssertGreaterThan(draft.cornerRadius, 0);
  [[DEDeviceBuilderFramePlacement importURL:url draft:draft colorName:nil overlay:NO
                                      error:nil] applyToDraft:draft fillOpening:NO];
  XCTAssertEqual(draft.cornerRadius, 0);
}

- (void)testTheScreenScaleAndTryingOtherHandsKeepTheOriginalHands
{
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(@"Apple Pro Display XDR")
                                                                  asCopy:YES
                                                                   error:nil];
  XCTAssertEqual(draft.hands, DECustomDeviceHandsOriginal);
  const CGFloat size = draft.handsScale / draft.screenScale;
  const CGSize offset = draft.handsOffset;
  draft.hands = DECustomDeviceHandsPhone;
  [draft applySuggestedHandsLayout];
  XCTAssertNotEqualWithAccuracy(draft.handsScale / draft.screenScale, size, 0.0001);
  draft.screenScale *= 1.5;
  draft.hands = DECustomDeviceHandsOriginal;
  [draft applySuggestedHandsLayout];
  XCTAssertEqualWithAccuracy(draft.handsScale / draft.screenScale, size, 0.0001);
  XCTAssertTrue(CGSizeEqualToSize(draft.handsOffset, offset));
  draft.screenScale *= 2;
  XCTAssertEqualWithAccuracy(draft.handsScale / draft.screenScale, size, 0.0001);

  // Without a screen scale, a device is read as having one of 1.
  NSURL *bundle = [_temporaryURL URLByAppendingPathComponent:@"NoScale.origamidevice" isDirectory:YES];
  [NSFileManager.defaultManager copyItemAtURL:DEBuiltinDeviceURL(@"Apple Pro Display XDR") toURL:bundle error:nil];
  NSURL *infoURL = [bundle URLByAppendingPathComponent:@"info.json"];
  NSMutableDictionary *info = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:infoURL]
                                                              options:NSJSONReadingMutableContainers
                                                                error:nil];
  info[@"screenScale"] = nil;
  [[NSJSONSerialization dataWithJSONObject:info options:0 error:nil] writeToURL:infoURL atomically:YES];
  draft = [DECustomDeviceDraft draftFromBundleAtURL:bundle asCopy:YES error:nil];
  const CGFloat unscaled = draft.handsScale;
  draft.screenScale = 2;
  [draft applySuggestedHandsLayout];
  XCTAssertEqualWithAccuracy(draft.handsScale, unscaled * 2, 0.0001);
}

#pragma mark - Issues

- (void)testReportsWhatPreventsSaving
{
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  XCTAssertTrue(draft.canSave, @"%@", draft.issues);

  draft.displayName = @"  ";
  XCTAssertFalse(draft.canSave);

  draft.displayName = @"Phone";
  draft.supportedOrientations = DECustomDeviceOrientationMaskLandscapeLeft;
  XCTAssertFalse(draft.canSave, @"The default orientation, portrait, is not supported.");

  draft.defaultOrientation = DECustomDeviceOrientationLandscapeLeft;
  XCTAssertTrue(draft.canSave);

  draft.screenScale = 1000000;
  XCTAssertFalse(draft.canSave, @"The frame's scale would be saved as 0.");
  draft.screenScale = 3;

  draft.variants = @[ [[DECustomDeviceFrameVariant alloc] initWithName:@"Blue" imageFileName:nil overlayFileName:nil] ];
  XCTAssertFalse(draft.canSave, @"A color without an image.");
}

#pragma mark - Saving

- (void)testSavesRenamesAndDeletesDevices
{
  NSURL *userDirectory = [_temporaryURL URLByAppendingPathComponent:@"Devices" isDirectory:YES];
  DEDeviceLibrary *library = [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:nil
                                                                 userDeviceDirectory:userDirectory];
  DECustomDeviceLibraryRecorder *recorder = [DECustomDeviceLibraryRecorder new];
  [library addObserver:recorder];
  DECustomDeviceStore *store = [[DECustomDeviceStore alloc] initWithLibrary:library];
  store.removesToTrash = NO;

  DECustomDeviceDraft *draft = [self _draftWithFrameSize:CGSizeMake(600, 1100)
                                                 opening:CGRectMake(60, 300, 400, 700)
                                                  radius:0];
  draft.displayName = @"Test Phone";
  [draft centerScreenInFrame];

  NSError *error;
  DEDeviceInfo *saved = [store saveDraft:draft error:&error];
  XCTAssertNotNil(saved, @"%@", error);
  XCTAssertEqualObjects(saved.bundleURL.lastPathComponent, @"Test Phone.origamidevice");
  XCTAssertTrue([library isUserDevice:saved]);
  XCTAssertEqualObjects(store.customDevices.firstObject.key, draft.key);
  XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:saved.deviceImages[@"Red"].path],
                @"The frame image resolves inside the saved bundle: %@",
                saved.deviceImages[@"Red"]);
  XCTAssertEqualObjects(recorder.events, (@[ [@"added " stringByAppendingString:draft.key] ]));

  // Renaming moves the bundle.
  draft.displayName = @"Renamed Phone";
  DEDeviceInfo *renamed = [store saveDraft:draft error:&error];
  XCTAssertEqualObjects(renamed.bundleURL.lastPathComponent, @"Renamed Phone.origamidevice");
  XCTAssertFalse([[NSFileManager defaultManager]
    fileExistsAtPath:[userDirectory URLByAppendingPathComponent:@"Test Phone.origamidevice"].path]);
  XCTAssertEqual(library.devices.count, 1u);

  // Changing only the case of the name keeps the bundle, on disks that ignore case too.
  draft.displayName = @"RENAMED PHONE";
  XCTAssertEqualObjects([store saveDraft:draft error:&error].bundleURL.lastPathComponent,
                        @"Renamed Phone.origamidevice");
  XCTAssertEqual([[NSFileManager defaultManager] contentsOfDirectoryAtPath:userDirectory.path error:nil].count, 1u);
  draft.displayName = @"Renamed Phone";
  renamed = [store saveDraft:draft error:&error];

  // A second device with the same name gets a bundle of its own.
  DECustomDeviceDraft *other = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindWatch error:nil];
  other.displayName = @"Renamed Phone";
  DEDeviceInfo *otherSaved = [store saveDraft:other error:&error];
  XCTAssertEqualObjects(otherSaved.bundleURL.lastPathComponent, @"Renamed Phone 2.origamidevice");

  // A new library finds both on disk.
  DEDeviceLibrary *reloaded = [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:nil
                                                                  userDeviceDirectory:userDirectory];
  XCTAssertEqual(reloaded.userDevices.count, 2u);
  XCTAssertEqualObjects([reloaded deviceWithKey:draft.key].displayName, @"Renamed Phone");

  // Deleting removes the bundle and tells observers.
  XCTAssertTrue([store deleteDevice:renamed error:&error], @"%@", error);
  XCTAssertNil([library deviceWithKey:draft.key]);
  XCTAssertEqualObjects(recorder.events.lastObject, [@"removed " stringByAppendingString:draft.key]);
  XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:renamed.bundleURL.path]);
}

- (void)testBuiltInDevicesCannotBeDeleted
{
  DEDeviceLibrary *library =
    [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:DEBuiltinDevicesURL()
                                        userDeviceDirectory:[_temporaryURL URLByAppendingPathComponent:@"Devices"]];
  DECustomDeviceStore *store = [[DECustomDeviceStore alloc] initWithLibrary:library];
  store.removesToTrash = NO;
  DEDeviceInfo *builtin = [library deviceWithKey:@"iPhone16"];
  XCTAssertNotNil(builtin);
  XCTAssertFalse([library isUserDevice:builtin]);
  XCTAssertFalse([store deleteDevice:builtin error:nil]);
  XCTAssertNotNil([library deviceWithKey:@"iPhone16"]);
  XCTAssertTrue([store.templateDevices containsObject:builtin]);
  XCTAssertEqual(store.customDevices.count, 0u);
}

- (void)testImportingADeviceWhoseKeyIsTakenGivesItANewKey
{
  DEDeviceLibrary *library =
    [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:DEBuiltinDevicesURL()
                                        userDeviceDirectory:[_temporaryURL URLByAppendingPathComponent:@"Devices"]];
  DECustomDeviceStore *store = [[DECustomDeviceStore alloc] initWithLibrary:library];
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(@"iPhone 16")
                                                                  asCopy:NO
                                                                   error:nil];
  [store prepareImportedDraft:draft];
  XCTAssertNotEqualObjects(draft.key, @"iPhone16");
  XCTAssertEqualObjects(draft.displayName, @"iPhone 16");
}

- (void)testReimportingAnInstalledBundleLeavesTheOriginalIntact
{
  NSURL *folder = [_temporaryURL URLByAppendingPathComponent:@"Devices" isDirectory:YES];
  DEDeviceLibrary *library = [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:nil userDeviceDirectory:folder];
  DECustomDeviceStore *store = [[DECustomDeviceStore alloc] initWithLibrary:library];
  store.removesToTrash = NO;
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  DEDeviceInfo *original = [store saveDraft:draft error:nil];
  DECustomDeviceDraft *imported = [DECustomDeviceDraft draftFromBundleAtURL:original.bundleURL asCopy:NO error:nil];
  [store prepareImportedDraft:imported];
  XCTAssertNil(imported.sourceBundleURL);
  XCTAssertNotEqualObjects(imported.key, original.key);
  DEDeviceInfo *second = [store saveDraft:imported error:nil];
  XCTAssertNotEqualObjects(original.bundleURL, second.bundleURL);
  imported.cornerRadius = 10;
  XCTAssertEqualObjects([store saveDraft:imported error:nil].bundleURL, second.bundleURL);

  DEDeviceLibrary *reloaded = [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:nil userDeviceDirectory:folder];
  XCTAssertEqual(reloaded.userDevices.count, 2u);
  XCTAssertEqual([reloaded deviceWithKey:original.key].deviceCornerRadius, draft.cornerRadius);
  XCTAssertEqual([reloaded deviceWithKey:imported.key].deviceCornerRadius, 10);
}

- (void)testBundlesWithTheSameKeyDoNotHideEachOther
{
  NSURL *folder = [_temporaryURL URLByAppendingPathComponent:@"Twins" isDirectory:YES];
  DEDeviceLibrary *library = [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:DEBuiltinDevicesURL()
                                                                 userDeviceDirectory:folder];
  DECustomDeviceStore *store = [[DECustomDeviceStore alloc] initWithLibrary:library];
  store.removesToTrash = NO;
  NSError *error;
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  draft.displayName = @"First";
  DEDeviceInfo *first = [store saveDraft:draft error:&error];
  NSURL *copyURL = [folder URLByAppendingPathComponent:@"Copy.origamidevice" isDirectory:YES];
  XCTAssertTrue(
    [[NSFileManager defaultManager] copyItemAtURL:first.bundleURL toURL:copyURL error:&error], @"%@", error);
  DEDeviceInfo *copy = [[DEDeviceInfo alloc] initWithFileURL:copyURL error:&error];
  [library registerDevice:copy];
  XCTAssertTrue([library hasDevice:first] && [library hasDevice:copy]);

  // Renaming one moves its bundle and leaves the other.
  DECustomDeviceDraft *second = [DECustomDeviceDraft draftFromBundleAtURL:copyURL asCopy:NO error:&error];
  second.displayName = @"Second";
  copy = [store saveDraft:second error:&error];
  XCTAssertEqualObjects(copy.bundleURL.lastPathComponent, @"Second.origamidevice");
  second.cornerRadius = 7;
  copy = [store saveDraft:second error:&error];
  NSArray *names = @[ @"First", @"Second" ];
  XCTAssertEqualObjects([store.customDevices valueForKey:@"displayName"], names);
  XCTAssertTrue([library hasDevice:first] && [library hasDevice:copy]);

  XCTAssertTrue([store deleteDevice:copy error:&error], @"%@", error);
  XCTAssertEqualObjects(store.customDevices, @[ first ]);

  // Nor a built-in device, which would be missing once the user's is deleted.
  draft.key = @"iPhone16";
  DEDeviceInfo *const builtin = [library deviceWithKey:@"iPhone16"];
  DEDeviceInfo *own = [store saveDraft:draft error:&error];
  XCTAssertTrue([library hasDevice:builtin] && [library hasDevice:own]);
  XCTAssertTrue([store deleteDevice:own error:&error], @"%@", error);
  XCTAssertEqual([library deviceWithKey:@"iPhone16"], builtin);
}

- (void)testNestedAssetsAreWrittenOnceAlongsideTheirLicense
{
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  NSURL *images = [draft.workingDirectoryURL URLByAppendingPathComponent:@"Assets/Images" isDirectory:YES];
  XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtURL:images
                                         withIntermediateDirectories:YES
                                                          attributes:nil
                                                               error:nil]);
  NSString *name = @"Assets/Images/Blue.png";
  DEWriteFrameImage([draft URLForFileName:name], CGSizeMake(400, 900), CGRectMake(10, 20, 380, 860), 0, 72);
  NSString *license = @"Assets/Images/LICENSE.txt";
  XCTAssertTrue([@"License" writeToURL:[draft URLForFileName:license]
                            atomically:YES
                              encoding:NSUTF8StringEncoding
                                 error:nil]);
  draft.variants = @[ [[DECustomDeviceFrameVariant alloc] initWithName:@"Blue"
                                                         imageFileName:name
                                                       overlayFileName:name] ];
  [draft centerScreenInFrame];
  NSURL *destination = [_temporaryURL URLByAppendingPathComponent:@"Nested.origamidevice" isDirectory:YES];
  NSError *error;
  XCTAssertTrue([draft writeBundleToURL:destination error:&error], @"%@", error);
  DECustomDeviceDraft *reloaded = [DECustomDeviceDraft draftFromBundleAtURL:destination asCopy:NO error:&error];
  XCTAssertTrue(reloaded.canSave, @"%@", error);
  XCTAssertEqualObjects(reloaded.variants.firstObject.imageFileName, name);
  XCTAssertEqualObjects([NSString stringWithContentsOfURL:[reloaded URLForFileName:license]
                                                 encoding:NSUTF8StringEncoding
                                                    error:nil],
                        @"License");
}

- (void)testKeepsWhatTheBuilderDoesNotEdit
{
  NSError *error;
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(@"Window")
                                                                  asCopy:YES
                                                                   error:&error];
  XCTAssertNotNil(draft, @"%@", error);
  XCTAssertEqualObjects(draft.infoDictionary[@"viewerWindowNative"], @YES);
  // Files stay inside the bundle, whatever an imported info.json names.
  XCTAssertNil([draft URLForFileName:@"../outside.png"]);
  XCTAssertNil([draft URLForFileName:@"/tmp/outside.png"]);
  XCTAssertNotNil([draft URLForFileName:@"inside.png"]);
}

- (void)testChangingTheTypeBringsWhatGoesWithIt
{
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:nil];
  XCTAssertEqual(draft.hands, DECustomDeviceHandsPhone);
  XCTAssertTrue(draft.showsShadow);
  XCTAssertFalse(draft.mouseInput);

  [draft setTypeWithDefaults:@"computer"];
  XCTAssertEqualObjects(draft.platform, @"OSX");
  XCTAssertTrue(draft.mouseInput);
  XCTAssertFalse(draft.showsShadow);
  XCTAssertEqual(draft.hands, DECustomDeviceHandsNone);

  [draft setTypeWithDefaults:@"phone"];
  XCTAssertEqualObjects(draft.platform, @"iOS");
  XCTAssertFalse(draft.mouseInput);
  XCTAssertTrue(draft.showsShadow);
  XCTAssertEqual(draft.hands, DECustomDeviceHandsPhone);
  XCTAssertGreaterThan(draft.handsScale, 0);

  // What was changed from the old type's defaults stays, as does a platform that goes with the new type.
  draft.mouseInput = YES;
  draft.platform = @"Android";
  draft.shadowOffset = CGSizeMake(0, -9);
  [draft setTypeWithDefaults:@"tablet"];
  XCTAssertTrue(draft.mouseInput);
  XCTAssertEqualObjects(draft.platform, @"Android");
  XCTAssertEqual(draft.shadowOffset.height, -9);
  XCTAssertEqual(draft.hands, DECustomDeviceHandsTablet);
}

@end

#pragma mark - The builder window

/// Ends the undo group that the run loop would end after an event.
static void DEEndEvent()
{
  [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}

@interface DEDeviceBuilderWindowControllerTests : XCTestCase
@end

@interface DEDeviceBuilderWindowController (Testing)
- (void)_useImageAtURL:(NSURL *)url forColor:(nullable NSString *)colorName overlay:(BOOL)overlay;
- (void)_updateEditor;
@end

@interface DEDeviceBuilderCanvasView (Testing)
- (CGRect)_screenViewRect;
@end

static void DEDrag(NSView *view, CGPoint from, CGPoint to, NSEventModifierFlags flags)
{
  auto event = ^(NSEventType type, CGPoint point) {
    return [NSEvent mouseEventWithType:type
                              location:[view convertPoint:point toView:nil]
                         modifierFlags:flags
                             timestamp:0
                          windowNumber:view.window.windowNumber
                               context:nil
                           eventNumber:0
                            clickCount:1
                              pressure:1];
  };
  [view mouseDown:event(NSEventTypeLeftMouseDown, from)];
  [view mouseDragged:event(NSEventTypeLeftMouseDragged, to)];
  [view mouseUp:event(NSEventTypeLeftMouseUp, to)];
}

static NSWindow *_Nullable DEAttachedSheet(NSWindow *window)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
  while (!window.attachedSheet && deadline.timeIntervalSinceNow > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  return window.attachedSheet;
}

static void DECollectSubviews(NSView *view, Class viewClass, NSMutableArray *found)
{
  if ([view isKindOfClass:viewClass]) {
    [found addObject:view];
  }
  for (NSView *subview in view.subviews) {
    DECollectSubviews(subview, viewClass, found);
  }
}

@implementation DEDeviceBuilderWindowControllerTests {
  NSURL *_temporaryURL;
  DEDeviceLibrary *_library;
  DECustomDeviceStore *_store;
  DEDeviceBuilderWindowController *_builder;
}

- (void)setUp
{
  [super setUp];
  _temporaryURL = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
    URLByAppendingPathComponent:[@"DEDeviceBuilderWindowControllerTests-"
                                  stringByAppendingString:[NSUUID UUID].UUIDString]
                    isDirectory:YES];
  [[NSFileManager defaultManager] createDirectoryAtURL:_temporaryURL
                           withIntermediateDirectories:YES
                                            attributes:nil
                                                 error:nil];
  _library = [[DEDeviceLibrary alloc]
    initWithBuiltinDeviceDirectory:DEBuiltinDevicesURL()
               userDeviceDirectory:[_temporaryURL URLByAppendingPathComponent:@"Devices" isDirectory:YES]];
  _store = [[DECustomDeviceStore alloc] initWithLibrary:_library];
  _store.removesToTrash = NO;
  _builder = [[DEDeviceBuilderWindowController alloc] initWithStore:_store];
}

- (void)tearDown
{
  [_builder close];
  // Closing with unsaved edits reverts them in the background. Let that finish before the next test's window: windows
  // whose toolbars share an identifier keep their items in step.
  [self _waitForFileJobs];
  _builder = nil;
  [[NSFileManager defaultManager] removeItemAtURL:_temporaryURL error:nil];
  [super tearDown];
}

- (DECustomDeviceDraft *)_newPhone
{
  NSError *error;
  DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:DECustomDeviceKindPhone error:&error];
  XCTAssertNotNil(draft, @"%@", error);
  [_builder editNewDraft:draft];
  return draft;
}

- (id<DEDeviceBuilderCanvasViewDelegate>)_canvasDelegate
{
  return (id<DEDeviceBuilderCanvasViewDelegate>)_builder;
}

- (id<DEDeviceBuilderInspectorDelegate>)_inspectorDelegate
{
  return (id<DEDeviceBuilderInspectorDelegate>)_builder;
}

- (void)_changeCornerRadius
{
  [self._inspectorDelegate inspector:[_builder valueForKey:@"_inspector"]
                         changeDraft:^(DECustomDeviceDraft *draft) {
                           draft.cornerRadius += 1;
                         }
                          actionName:@"Change Corner Radius"
                         coalesceKey:nil];
  DEEndEvent();
}

- (void)testSavesANewDeviceToTheLibrary
{
  [self _newPhone];
  XCTAssertTrue(_builder.hasUnsavedChanges, @"A new device is not saved until it is.");
  [_builder.window layoutIfNeeded];

  XCTAssertTrue([_builder saveDraft]);
  XCTAssertFalse(_builder.hasUnsavedChanges);
  XCTAssertEqual(_library.userDevices.count, 1u);
  XCTAssertEqualObjects(_library.userDevices.firstObject.key, _builder.draft.key);
  XCTAssertEqualObjects(_store.customDevices.firstObject.displayName, @"My Phone");
}

- (void)testUndoAndRedoAcrossFirstSaveAndRenameKeepOneBundle
{
  DECustomDeviceDraft *draft = [self _newPhone];
  NSString *key = draft.key;
  NSUndoManager *undo = _builder.window.undoManager;
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didChangeCornerRadius:42 * draft.pixelsPerPoint];
  DEEndEvent();
  XCTAssertTrue([_builder saveDraft]);
  NSURL *firstURL = _builder.draft.sourceBundleURL;
  [undo undo];
  XCTAssertEqualObjects(_builder.draft.sourceBundleURL, firstURL);
  XCTAssertTrue([_builder saveDraft]);
  [undo redo];
  XCTAssertEqual(_builder.draft.cornerRadius, 42);
  XCTAssertEqualObjects(_builder.draft.sourceBundleURL, firstURL);

  [self._inspectorDelegate inspector:[DEDeviceBuilderInspectorViewController new]
                         changeDraft:^(DECustomDeviceDraft *edited) {
                           edited.displayName = @"Renamed";
                         }
                          actionName:@"Rename"
                         coalesceKey:nil];
  DEEndEvent();
  XCTAssertTrue([_builder saveDraft]);
  NSURL *renamed = _builder.draft.sourceBundleURL;
  XCTAssertNotEqualObjects(renamed, firstURL);
  [undo undo];
  XCTAssertEqualObjects(_builder.draft.sourceBundleURL, renamed);
  XCTAssertTrue([_builder saveDraft]);
  DEDeviceLibrary *reloaded =
    [[DEDeviceLibrary alloc] initWithBuiltinDeviceDirectory:nil
                                        userDeviceDirectory:firstURL.URLByDeletingLastPathComponent];
  XCTAssertEqual(reloaded.userDevices.count, 1u);
  XCTAssertEqualObjects(reloaded.userDevices.firstObject.key, key);
  XCTAssertEqualObjects(reloaded.userDevices.firstObject.displayName, @"My Phone");
}

- (void)testEditingWhileAnotherDeviceLoadsKeepsTheNewChange
{
  NSString *otherKey = [self _newPhone].key;
  XCTAssertTrue([_builder saveDraft]);
  // Saved, so opening another device doesn't ask about it first.
  DECustomDeviceDraft *current = [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  DEDeviceInfo *other = [_library deviceWithKey:otherKey];
  [_builder showDevice:other];
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didChangeCornerRadius:23 * current.pixelsPerPoint];

  // A second job on the same queue is a deterministic barrier for the first completion.
  DEDeviceBuilderFileController *files = [_builder valueForKey:@"_files"];
  XCTestExpectation *done = [self expectationWithDescription:@"Read device"];
  [files loadBundleAtURL:other.bundleURL
                  asCopy:YES
              completion:^(DECustomDeviceDraft *draft, NSError *error) {
                XCTAssertTrue(NSThread.isMainThread);
                XCTAssertNotNil(draft);
                XCTAssertNil(error);
                XCTAssertNil(draft.sourceBundleURL);
                [done fulfill];
              }];
  [self waitForExpectationsWithTimeout:5 handler:nil];
  XCTAssertEqual(_builder.draft, current);
  XCTAssertEqual(_builder.draft.cornerRadius, 23);
}

/// Waits for the builder's earlier file jobs: a job on the same queue finishes after them.
- (void)_waitForFileJobs
{
  DEDeviceBuilderFileController *files = [_builder valueForKey:@"_files"];
  XCTestExpectation *done = [self expectationWithDescription:@"File jobs"];
  [files loadBundleAtURL:_temporaryURL
                  asCopy:YES
              completion:^(DECustomDeviceDraft *draft, NSError *error) {
                [done fulfill];
              }];
  [self waitForExpectationsWithTimeout:5 handler:nil];
}

- (void)testSavingWhileARevertLoadsKeepsOneBundle
{
  NSString *key = [self _newPhone].key;
  XCTAssertTrue([_builder saveDraft]);
  [self._inspectorDelegate inspector:[DEDeviceBuilderInspectorViewController new]
                         changeDraft:^(DECustomDeviceDraft *draft) {
                           draft.displayName = @"Renamed";
                         }
                          actionName:@"Rename"
                         coalesceKey:nil];
  [_builder performSelector:@selector(revert:) withObject:nil];
  XCTAssertTrue([_builder saveDraft]);
  [self _waitForFileJobs];
  XCTAssertEqualObjects(_builder.draft.displayName, @"Renamed", @"The save came after the revert, so it wins.");

  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new]
         didChangeCornerRadius:12 * _builder.draft.pixelsPerPoint];
  XCTAssertTrue([_builder saveDraft]);
  DEDeviceLibrary *reloaded = [[DEDeviceLibrary alloc]
    initWithBuiltinDeviceDirectory:nil
               userDeviceDirectory:_builder.draft.sourceBundleURL.URLByDeletingLastPathComponent];
  XCTAssertEqual(reloaded.userDevices.count, 1u);
  XCTAssertEqualObjects(reloaded.userDevices.firstObject.key, key);
}

- (void)testFindingTheScreenOnOneColorFrameDoesNotMoveItForAnother
{
  DECustomDeviceDraft *phone = [self _newPhone];
  const CGSize screen = phone.screenSize;
  NSURL *blue = [_temporaryURL URLByAppendingPathComponent:@"Blue.png"];
  NSURL *red = [_temporaryURL URLByAppendingPathComponent:@"Red.png"];
  const CGSize image = CGSizeMake(screen.width + 120, screen.height + 120);
  DEWriteFrameImage(blue, image, CGRectMake(20, 20, screen.width, screen.height), 0, 72);
  DEWriteFrameImage(red, image, CGRectMake(100, 100, screen.width, screen.height), 0, 72);
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:blue];
  [self _waitForFrame];
  [_builder _useImageAtURL:red forColor:nil overlay:NO];
  [self _waitForFileJobs];
  XCTAssertEqual(_builder.draft.variants.count, 2u);

  DEDeviceBuilderInspectorViewController *inspector = [DEDeviceBuilderInspectorViewController new];
  [self._inspectorDelegate inspector:inspector selectColorNamed:@"Blue"];
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new]
           didChangeScreenRect:CGRectOffset(_builder.draft.screenRectInImage, 7, 7)];
  const CGRect moved = _builder.draft.screenRectInImage;
  [self._inspectorDelegate inspectorDetectScreen:inspector];
  [self._inspectorDelegate inspector:inspector selectColorNamed:@"Red"];
  [self _waitForFileJobs];
  XCTAssertTrue(CGRectEqualToRect(_builder.draft.screenRectInImage, moved),
                @"%@",
                NSStringFromRect(_builder.draft.screenRectInImage));
}

- (void)testFindingTheScreenKeepsAnEditMadeWhileItRuns
{
  DECustomDeviceDraft *phone = [self _newPhone];
  const CGSize screen = phone.screenSize;
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Frame.png"];
  DEWriteFrameImage(
    url, CGSizeMake(screen.width + 120, screen.height + 120), CGRectMake(60, 60, screen.width, screen.height), 0, 72);
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:url];
  [self _waitForFrame];

  [self._inspectorDelegate inspectorDetectScreen:[DEDeviceBuilderInspectorViewController new]];
  const CGRect edited = CGRectInset(_builder.draft.screenRectInImage, 15, 15);
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didChangeScreenRect:edited];
  const CGRect kept = _builder.draft.screenRectInImage;
  [self _waitForFileJobs];
  XCTAssertTrue(CGRectEqualToRect(_builder.draft.screenRectInImage, kept),
                @"%@",
                NSStringFromRect(_builder.draft.screenRectInImage));
}

- (void)testFindingTheScreenRechecksEditsAfterAskingHowToFit
{
  DECustomDeviceDraft *phone = [self _newPhone];
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Square.png"];
  DEWriteFrameImage(url, CGSizeMake(300, 300), CGRectMake(30, 30, 240, 240), 0, 72);
  [[DEDeviceBuilderFramePlacement importURL:url draft:phone colorName:nil overlay:NO
                                      error:nil] applyToDraft:phone fillOpening:NO];
  [_builder editNewDraft:phone];
  [_builder.window orderFront:nil];
  [self._inspectorDelegate inspectorDetectScreen:[DEDeviceBuilderInspectorViewController new]];
  NSWindow *sheet = DEAttachedSheet(_builder.window);
  XCTAssertNotNil(sheet);
  if (!sheet) {
    return;
  }

  [self _changeCornerRadius];
  NSDictionary *edited = phone.infoDictionary;
  [_builder.window endSheet:sheet returnCode:NSAlertSecondButtonReturn];
  DEEndEvent();
  XCTAssertEqualObjects(_builder.draft.infoDictionary, edited);
}

- (void)testFindingTheScreenKeepsAColorRenameBeingTyped
{
  DECustomDeviceDraft *phone = DEiPhone16Copy();
  phone.cornerRadius = 12;
  [_builder editNewDraft:phone];
  [_builder.window layoutIfNeeded];
  DEDeviceBuilderInspectorViewController *inspector = [_builder valueForKey:@"_inspector"];
  NSArray<NSTextField *> *names = [inspector valueForKey:@"_colorNameFields"];
  [self._inspectorDelegate inspectorDetectScreen:inspector];
  [self _type:@"Midnight" inField:names.firstObject];
  [self _waitForFileJobs];
  XCTAssertNotNil(names.firstObject.currentEditor);
  [_builder.window makeFirstResponder:nil];
  XCTAssertEqualObjects(phone.variants.firstObject.name, @"Midnight");
  XCTAssertEqual(phone.cornerRadius, 12);

  // A new request for the renamed frame should still apply.
  [self._inspectorDelegate inspectorDetectScreen:inspector];
  [self _waitForFileJobs];
  XCTAssertEqualWithAccuracy(phone.cornerRadius, 55, 2);
}

- (void)testChoosingAnotherDeviceWithTheKeyboardAsksAboutChanges
{
  DECustomDeviceDraft *first = [self _newPhone];
  first.displayName = @"First";
  XCTAssertTrue([_builder saveDraft]);
  DECustomDeviceDraft *second = [self _newPhone];
  second.cornerRadius = 3;
  NSWindow *window = _builder.window;
  [window orderFront:nil];
  [window layoutIfNeeded];

  // The arrow keys propose the next row with no click behind it.
  NSTableView *table = [_builder valueForKey:@"_tableView"];
  NSIndexSet *kept = [table.delegate tableView:table
          selectionIndexesForProposedSelection:[NSIndexSet indexSetWithIndex:1]];
  XCTAssertEqualObjects(kept, [NSIndexSet indexSetWithIndex:0], @"The new device stays selected until the answer.");
  NSWindow *sheet = DEAttachedSheet(window);
  XCTAssertNotNil(sheet);
  [window endSheet:sheet returnCode:NSAlertThirdButtonReturn];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while (_builder.draft == second && deadline.timeIntervalSinceNow > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  XCTAssertEqualObjects(_builder.draft.displayName, @"First");
}

- (void)testClickingAwayFromAnUntouchedNewDeviceAsksFirst
{
  [self _newPhone].displayName = @"Saved";
  XCTAssertTrue([_builder saveDraft]);
  DECustomDeviceDraft *fresh = [self _newPhone];
  NSWindow *window = _builder.window;
  [window orderFront:nil];
  NSTableView *table = [_builder valueForKey:@"_tableView"];
  XCTAssertEqual(table.selectedRow, 0, @"The new device's row.");
  NSIndexSet *kept = [table.delegate tableView:table
          selectionIndexesForProposedSelection:[NSIndexSet indexSetWithIndex:1]];
  XCTAssertEqualObjects(kept, [NSIndexSet indexSetWithIndex:0]);
  NSWindow *sheet = DEAttachedSheet(window);
  XCTAssertNotNil(sheet);
  [window endSheet:sheet returnCode:NSAlertSecondButtonReturn]; // Cancel
  DEEndEvent();
  XCTAssertEqual(_builder.draft, fresh);
  XCTAssertTrue(_builder.hasUnsavedChanges);
}

/// Focuses a field and types over its text, without leaving it.
- (void)_type:(NSString *)text inField:(NSTextField *)field
{
  XCTAssertTrue([_builder.window makeFirstResponder:field]);
  NSTextView *editor = (NSTextView *)_builder.window.firstResponder;
  XCTAssertTrue([editor isKindOfClass:[NSTextView class]]);
  [editor selectAll:nil];
  [editor insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
}

- (void)testQuittingAsksAboutUnsavedChanges
{
  [_builder editNewDraft:DEiPhone16Copy()];
  XCTAssertTrue([_builder saveDraft]);
  NSWindow *window = _builder.window;
  [window layoutIfNeeded];
  NSMutableArray<NSNumber *> *answers = [NSMutableArray array];
  void (^completion)(BOOL) = ^(BOOL proceed) {
    [answers addObject:@(proceed)];
  };
  XCTAssertFalse([_builder askAboutUnsavedChanges:completion]);

  // A color's name still being typed is a change too.
  NSArray<NSTextField *> *names = [[_builder valueForKey:@"_inspector"] valueForKey:@"_colorNameFields"];
  [self _type:@"Typed" inField:names.firstObject];
  XCTAssertFalse(_builder.hasUnsavedChanges);
  XCTAssertTrue([_builder askAboutUnsavedChanges:completion]);
  [window endSheet:DEAttachedSheet(window) returnCode:NSAlertSecondButtonReturn]; // Cancel
  DEEndEvent();
  XCTAssertEqualObjects(answers, @[ @NO ]);
  XCTAssertTrue(_builder.hasUnsavedChanges);

  XCTAssertTrue([_builder askAboutUnsavedChanges:completion]);
  [window endSheet:DEAttachedSheet(window) returnCode:NSAlertFirstButtonReturn]; // Save
  DEEndEvent();
  XCTAssertEqualObjects(answers, (@[ @NO, @YES ]));
  XCTAssertNotNil(_library.userDevices.firstObject.deviceImages[@"Typed"]);
}

- (void)testTextBeingTypedDoesNotUndoALaterChange
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];
  NSMutableArray<DEInspectorTextField *> *size = [NSMutableArray array];
  DECollectSubviews([self _editor:@"Size" inSection:@"Screen"].row, [DEInspectorTextField class], size);
  [self _type:@"400" inField:[size.firstObject valueForKey:@"_valueField"]];
  NSResponder<DEInspectorPortRowController> *orientation = [self _editor:@"Default" inSection:@"Orientation"];
  [[orientation de_sendAction] onEnumChange:DECustomDeviceOrientationLandscapeLeft rowController:orientation];
  [_builder.window makeFirstResponder:nil];
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, CGSizeMake(852, 400)),
                @"%@",
                NSStringFromSize(_builder.draft.screenSize));
}

- (void)testAFieldLeftFocusedNeitherUndoesADragNorAddsAnUndoStep
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];
  NSMutableArray<DEInspectorTextField *> *offset = [NSMutableArray array];
  DECollectSubviews([self _editor:@"Offset" inSection:@"Hands"].row, [DEInspectorTextField class], offset);
  [self _type:@"10" inField:[offset.firstObject valueForKey:@"_valueField"]];
  XCTAssertEqual(_builder.draft.handsOffset.width, 10);
  DEEndEvent();

  // Hands are dragged on a view that doesn't take the focus.
  id<DEDeviceBuilderPreviewViewDelegate> delegate = (id<DEDeviceBuilderPreviewViewDelegate>)_builder;
  DEDeviceBuilderPreviewView *preview = [_builder valueForKey:@"_preview"];
  [delegate previewWillBeginChange:preview];
  [delegate preview:preview didChangeHandsOffset:CGSizeMake(50, 0) scale:_builder.draft.handsScale];
  [delegate previewDidEndChange:preview];
  DEEndEvent();
  [_builder.window makeFirstResponder:nil];
  XCTAssertEqual(_builder.draft.handsOffset.width, 50);

  // Setting what is set already, as leaving a field does, is no step to undo.
  NSResponder<DEInspectorPortRowController> *scale = [self _editor:@"Scale" inSection:@"Screen"];
  [[scale de_sendAction] onValueChange:[DEValue valueWithFloat:_builder.draft.screenScale]
                         rowController:scale
                                 range:NSMakeRange(0, 0)];
  DEEndEvent();
  XCTAssertEqualObjects(_builder.window.undoManager.undoActionName, @"Move Hands");
  [_builder.window.undoManager undo];
  XCTAssertEqual(_builder.draft.handsOffset.width, 10);
}

- (void)testAColorNameTypedWhileAnotherDeviceLoadsIsKept
{
  [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  DEDeviceInfo *other = _library.userDevices.firstObject;
  [_builder editNewDraft:DEiPhone16Copy()];
  XCTAssertTrue([_builder saveDraft]);
  [_builder.window layoutIfNeeded];
  DECustomDeviceDraft *current = _builder.draft;

  [_builder showDevice:other];
  NSArray<NSTextField *> *names = [[_builder valueForKey:@"_inspector"] valueForKey:@"_colorNameFields"];
  [self _type:@"Typed" inField:names.firstObject];
  [self _waitForFileJobs];
  XCTAssertEqual(_builder.draft, current);
  XCTAssertEqualObjects(current.variants.firstObject.name, @"Typed");
}

- (void)testBundlesWithTheSameKeyAreDevicesOfTheirOwn
{
  [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  // Duplicated in the Finder.
  NSURL *url = _builder.draft.sourceBundleURL;
  NSURL *copyURL = [url.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"B.origamidevice" isDirectory:YES];
  XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:url toURL:copyURL error:nil]);
  DEDeviceInfo *copy = [[DEDeviceInfo alloc] initWithFileURL:copyURL error:nil];
  [_library registerDevice:copy];
  NSArray<DEDeviceInfo *> *devices = _store.customDevices;
  XCTAssertEqual(devices.count, 2u);
  NSTableView *table = [_builder valueForKey:@"_tableView"];
  for (NSUInteger row = 0; row < devices.count; row++) {
    [_builder showDevice:devices[row]];
    [self _waitForFileJobs];
    XCTAssertEqualObjects(_builder.draft.sourceBundleURL, devices[row].bundleURL);
    XCTAssertEqual(table.selectedRow, (NSInteger)row);
  }
}

- (void)testTheCanvasTurnsAndZoomsAsTheMenusSay
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  [_builder editNewDraft:draft];
  DEDeviceBuilderCanvasView *canvas = [_builder valueForKey:@"_canvas"];
  NSSegmentedControl *orientation = [_builder valueForKey:@"_orientationControl"];
  orientation.selectedSegment = 1;
  [orientation sendAction:orientation.action to:orientation.target];
  XCTAssertEqual(canvas.quarterTurn, 1, @"Landscape Left is Portrait turned counterclockwise.");

  [draft selectDefaultOrientation:DECustomDeviceOrientationLandscapeLeft];
  [orientation sendAction:orientation.action to:orientation.target];
  XCTAssertEqual(canvas.quarterTurn, -1, @"And Portrait is Landscape Left turned clockwise.");

  [_builder tryToPerform:NSSelectorFromString(@"zoom100:") with:nil];
  XCTAssertEqualWithAccuracy(canvas.zoom, 1, 0.0001);
  XCTAssertEqualObjects([[_builder valueForKey:@"_zoomLabel"] stringValue], @"100%");
}

- (void)testRenamingAColorFrameKeepsItSelected
{
  [_builder editNewDraft:DEiPhone16Copy()];
  [_builder.window layoutIfNeeded];
  DEDeviceBuilderInspectorViewController *inspector = [_builder valueForKey:@"_inspector"];
  const NSUInteger last = _builder.draft.variants.count - 1;
  NSString *name = _builder.draft.variants[last].name;
  XCTAssertNotEqualObjects(name, _builder.draft.defaultVariantName);
  [self._inspectorDelegate inspector:inspector selectColorNamed:name];
  NSTextField *field = [[inspector valueForKey:@"_colorNameFields"] objectAtIndex:last];
  XCTAssertEqualObjects(field.stringValue, name);
  field.stringValue = @"Renamed";
  [field sendAction:field.action to:field.target];
  XCTAssertEqualObjects(_builder.draft.variants[last].name, @"Renamed");
  XCTAssertEqualObjects([_builder valueForKey:@"_selectedColorName"], @"Renamed");

  // The default color stays the default.
  _builder.draft.defaultVariantName = @"Renamed";
  field.stringValue = @"New Default";
  [field sendAction:field.action to:field.target];
  XCTAssertEqualObjects(_builder.draft.defaultVariantName, @"New Default");
  DEEndEvent();

  // Clicking another name ends the typing, and starts there.
  NSTextField *other = [[inspector valueForKey:@"_colorNameFields"] firstObject];
  [self _type:@"Again" inField:field];
  XCTAssertTrue([_builder.window makeFirstResponder:other]);
  XCTAssertEqualObjects(_builder.draft.variants[last].name, @"Again");
  XCTAssertNotNil(other.currentEditor);

  // Undone there, the rows have the old name once the typing ends.
  DEEndEvent();
  [_builder.window.undoManager undo];
  XCTAssertEqualObjects(_builder.draft.variants[last].name, @"New Default");
  [_builder.window makeFirstResponder:nil];
  XCTAssertEqualObjects([[inspector valueForKey:@"_colorNameFields"][last] stringValue], @"New Default");
}

- (void)testUndoingARenameGivesTheRowItsOldName
{
  [_builder editNewDraft:DEiPhone16Copy()];
  [_builder.window layoutIfNeeded];
  DEDeviceBuilderInspectorViewController *inspector = [_builder valueForKey:@"_inspector"];
  NSArray<NSString *> *names = [_builder.draft.variants valueForKey:@"name"];
  NSTextField *field = [inspector valueForKey:@"_colorNameFields"][1];
  field.stringValue = @"Renamed";
  [field sendAction:field.action to:field.target];
  DEEndEvent();
  XCTAssertEqualObjects([_builder.draft.variants[1] name], @"Renamed");
  [_builder.window.undoManager undo];
  XCTAssertEqualObjects([_builder.draft.variants valueForKey:@"name"], names);
  NSArray<NSTextField *> *fields = [inspector valueForKey:@"_colorNameFields"];
  XCTAssertEqualObjects([fields valueForKey:@"stringValue"], names);
  XCTAssertEqualObjects([fields valueForKey:@"identifier"], names);
}

- (void)testRemovingAColorWithoutImagesIsAChange
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  DECustomDeviceFrameVariant *empty = [[DECustomDeviceFrameVariant alloc] initWithName:@"Empty"
                                                                         imageFileName:nil
                                                                       overlayFileName:nil];
  draft.variants = [draft.variants arrayByAddingObject:empty];
  [_builder editNewDraft:draft];
  XCTAssertFalse([[_builder valueForKey:@"_issues"] count] == 0);
  [self._inspectorDelegate inspector:[_builder valueForKey:@"_inspector"]
                         changeDraft:^(DECustomDeviceDraft *changed) {
                           changed.variants =
                             [changed.variants subarrayWithRange:NSMakeRange(0, draft.variants.count - 1)];
                         }
                          actionName:@"Remove Color Frame"
                         coalesceKey:nil];
  XCTAssertEqual([[_builder valueForKey:@"_issues"] count], 0u);
  XCTAssertTrue(_builder.window.undoManager.canUndo);
}

- (void)testUndoWhileTypingUndoesWhatWasTyped
{
  [_builder editNewDraft:DEiPhone16Copy()];
  [_builder.window layoutIfNeeded];
  NSUndoManager *undoManager = _builder.window.undoManager;
  void (^undo)(void) = ^{
    // As the Edit menu's Undo does.
    XCTAssertTrue([self->_builder.window.firstResponder tryToPerform:NSSelectorFromString(@"undo:") with:nil]);
    DEEndEvent();
  };
  for (NSString *label in @[ @"Corner Radius", @"Size" ]) {
    NSTextField *field = (NSTextField *)[self _editor:label inSection:@"Screen"].keyViews.firstObject;
    NSDictionary *info = _builder.draft.infoDictionary;
    NSString *text = field.stringValue;
    [self _type:@"12" inField:field];
    DEEndEvent();
    NSDictionary *typed = _builder.draft.infoDictionary;
    XCTAssertNotEqualObjects(typed, info);
    // What isn't a number changes only the text, and so does undoing it.
    [(NSTextView *)field.currentEditor insertText:@"?" replacementRange:NSMakeRange(NSNotFound, 0)];
    DEEndEvent();
    undo();
    XCTAssertEqualObjects(field.stringValue, @"12");
    XCTAssertEqualObjects(_builder.draft.infoDictionary, typed);

    undo();
    XCTAssertEqualObjects(field.stringValue, text);
    XCTAssertNotNil(field.currentEditor, @"The field stays the one being edited.");
    XCTAssertEqualObjects(_builder.draft.infoDictionary, info);
    [_builder.window makeFirstResponder:nil];
    XCTAssertEqualObjects(field.stringValue, text);
    XCTAssertEqualObjects(_builder.draft.infoDictionary, info);
    XCTAssertFalse(undoManager.canUndo);
    [undoManager redo];
    XCTAssertEqualObjects(_builder.draft.infoDictionary, typed);
    XCTAssertEqualObjects(field.stringValue, @"12");
    [undoManager undo];
  }
}

- (void)testAStepThatChangesNothingIsNotUndoable
{
  [_builder editNewDraft:DEiPhone16Copy()];
  [_builder.window layoutIfNeeded];
  NSUndoManager *undoManager = _builder.window.undoManager;
  DEDeviceBuilderInspectorViewController *inspector = [_builder valueForKey:@"_inspector"];
  [self _changeCornerRadius];
  [undoManager undo];
  XCTAssertTrue(undoManager.canRedo);
  NSButton *isDefault = [NSButton new];
  isDefault.identifier = _builder.draft.defaultVariantName;
  [inspector tryToPerform:NSSelectorFromString(@"_defaultColorChanged:") with:isDefault];
  DEEndEvent();
  XCTAssertFalse(undoManager.canUndo);
  XCTAssertTrue(undoManager.canRedo);
}

- (void)testCanvasDragsStartWhereTheyAreGrabbedAndKeepToOneAxis
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  [_builder editNewDraft:draft];
  [_builder.window layoutIfNeeded];
  DEDeviceBuilderCanvasView *canvas = [_builder valueForKey:@"_canvas"];
  [canvas zoomToFit];
  const CGFloat width = draft.screenWidthInImage;
  CGPoint point = CGPointMake(CGRectGetMaxX(canvas._screenViewRect) + 5, CGRectGetMaxY(canvas._screenViewRect) + 5);
  DEDrag(canvas, point, CGPointMake(point.x + 1, point.y), 0);
  XCTAssertEqualWithAccuracy(draft.screenWidthInImage, width + 1 / canvas.zoom, 0.01);

  // The screen's center is near enough the frame's to snap to it.
  const CGPoint center = {draft.frameImagePixelSize.width / 2, draft.frameImagePixelSize.height / 2 + 3 / canvas.zoom};
  draft.screenCenterInImage = center;
  [_builder _updateEditor];
  point = CGPointMake(CGRectGetMidX(canvas._screenViewRect), CGRectGetMidY(canvas._screenViewRect));
  DEDrag(canvas, point, CGPointMake(point.x + 30, point.y + 2), NSEventModifierFlagShift);
  XCTAssertEqualWithAccuracy(draft.screenCenterInImage.x, center.x + 30 / canvas.zoom, 0.01);
  XCTAssertEqualWithAccuracy(draft.screenCenterInImage.y, center.y, 0.01);
}

- (void)testDirtyStateAndWarningsFollowTheDragBackToTheSavedValue
{
  DECustomDeviceDraft *draft = [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  const CGFloat radius = draft.cornerRadius;
  const CGFloat scale = draft.pixelsPerPoint;
  DEDeviceBuilderCanvasView *canvas = [DEDeviceBuilderCanvasView new];
  NSButton *save = [_builder valueForKey:@"_saveButton"];
  NSTextField *status = [_builder valueForKey:@"_statusLabel"];
  NSString *savedStatus = status.stringValue;

  [self._canvasDelegate canvasWillBeginChange:canvas];
  [self._canvasDelegate canvas:canvas didChangeCornerRadius:draft.screenSize.width * scale];
  XCTAssertTrue(save.enabled);
  XCTAssertTrue(_builder.window.documentEdited);
  XCTAssertEqualObjects(status.stringValue, draft.issues.firstObject.message);
  [self._canvasDelegate canvas:canvas didChangeCornerRadius:radius * scale];
  XCTAssertFalse(save.enabled);
  XCTAssertFalse(_builder.window.documentEdited);
  XCTAssertEqualObjects(status.stringValue, savedStatus);
  [self._canvasDelegate canvasDidEndChange:canvas];
  XCTAssertFalse(_builder.hasUnsavedChanges);
}

- (void)testADragIsOneUndoStep
{
  [self _newPhone];
  const CGFloat radius = _builder.draft.cornerRadius;
  NSUndoManager *undoManager = _builder.window.undoManager;
  XCTAssertNotNil(undoManager);

  DEDeviceBuilderCanvasView *canvas = [DEDeviceBuilderCanvasView new];
  const CGFloat pixelsPerPoint = _builder.draft.pixelsPerPoint;
  [self._canvasDelegate canvasWillBeginChange:canvas];
  [self._canvasDelegate canvas:canvas didChangeCornerRadius:(radius + 5) * pixelsPerPoint];
  [self._canvasDelegate canvas:canvas didChangeCornerRadius:(radius + 10) * pixelsPerPoint];
  [self._canvasDelegate canvasDidEndChange:canvas];
  DEEndEvent();
  XCTAssertEqualWithAccuracy(_builder.draft.cornerRadius, radius + 10, 0.01);

  [undoManager undo];
  XCTAssertEqualWithAccuracy(_builder.draft.cornerRadius, radius, 0.01, @"One undo takes back the whole drag.");
  [undoManager redo];
  XCTAssertEqualWithAccuracy(_builder.draft.cornerRadius, radius + 10, 0.01);

  [undoManager removeAllActions];
  [self._canvasDelegate canvasWillBeginChange:canvas];
  [self._canvasDelegate canvasDidEndChange:canvas];
  DEEndEvent();
  XCTAssertFalse(undoManager.canUndo, @"A click that moves nothing is not a step.");
}

- (void)testSafeAreaDragsEditTheOrientationShown
{
  [self _newPhone];
  const CGFloat pixelsPerPoint = _builder.draft.pixelsPerPoint;
  DEDeviceBuilderCanvasView *canvas = [DEDeviceBuilderCanvasView new];
  [self._canvasDelegate canvasWillBeginChange:canvas];
  [self._canvasDelegate canvas:canvas
             didChangeSafeArea:NSEdgeInsetsMake(60 * pixelsPerPoint, 0, 30.4 * pixelsPerPoint, 0)];
  [self._canvasDelegate canvasDidEndChange:canvas];
  XCTAssertEqual(_builder.draft.portraitSafeArea.top, 60);
  XCTAssertEqual(_builder.draft.portraitSafeArea.bottom, 30, @"Drags give whole points.");

  // Only for the edge that was dragged.
  _builder.draft.portraitSafeArea = NSEdgeInsetsMake(47.33, 0, 30, 0);
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new]
             didChangeSafeArea:NSEdgeInsetsMake(47.33 * pixelsPerPoint, 0, 20.4 * pixelsPerPoint, 0)];
  XCTAssertEqual(_builder.draft.portraitSafeArea.top, 47.33);
  XCTAssertEqual(_builder.draft.portraitSafeArea.bottom, 20);
}

- (void)testSlidersCoalesceIntoOneUndoStep
{
  [self _newPhone];
  const CGFloat radius = _builder.draft.cornerRadius;
  DEDeviceBuilderInspectorViewController *inspector = [DEDeviceBuilderInspectorViewController new];
  for (CGFloat value : {20.0, 21.0, 22.0}) {
    [self._inspectorDelegate inspector:inspector
                           changeDraft:^(DECustomDeviceDraft *draft) {
                             draft.cornerRadius = value;
                           }
                            actionName:@"Change Corner Radius"
                           coalesceKey:@"cornerRadius"];
    DEEndEvent();
  }
  XCTAssertEqual(_builder.draft.cornerRadius, 22);
  [_builder.window.undoManager undo];
  XCTAssertEqual(_builder.draft.cornerRadius, radius);
}

- (void)_waitForFrame
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while (!_builder.draft.hasFrameImage && deadline.timeIntervalSinceNow > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  XCTAssertTrue(_builder.draft.hasFrameImage);
  DEEndEvent();
}

- (void)testChangingDraftWhileAnImageLoadsDiscardsTheEarlierResult
{
  DECustomDeviceDraft *old = [self _newPhone];
  CGSize size = old.screenSize;
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Discarded.png"];
  NSURL *other = [_temporaryURL URLByAppendingPathComponent:@"Kept.png"];
  for (NSURL *file in @[ url, other ]) {
    DEWriteFrameImage(
      file, CGSizeMake(size.width + 40, size.height + 40), CGRectMake(20, 20, size.width, size.height), 0, 72);
  }
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:url];
  XCTAssertFalse(old.hasFrameImage);
  [self _newPhone];
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:other];
  [self _waitForFrame];
  XCTAssertFalse(old.hasFrameImage);
  XCTAssertEqualObjects([_builder.draft.variants valueForKey:@"name"], (@[ @"Kept" ]));
}

- (void)testFillingAnOpeningIsPartOfTheImportUndoStep
{
  DECustomDeviceDraft *phone = [self _newPhone];
  const CGSize original = phone.screenSize;
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Square.png"];
  DEWriteFrameImage(url, CGSizeMake(300, 300), CGRectMake(30, 30, 240, 240), 0, 72);
  [_builder.window orderFront:nil];
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:url];
  NSWindow *sheet = DEAttachedSheet(_builder.window);
  XCTAssertNotNil(sheet);
  if (!sheet) {
    return;
  }
  [_builder.window endSheet:sheet returnCode:NSAlertSecondButtonReturn];
  [self _waitForFrame];
  XCTAssertEqualWithAccuracy(phone.screenSize.width, phone.screenSize.height, 1);
  [_builder.window.undoManager undo];
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, original));
  XCTAssertFalse(_builder.draft.hasFrameImage);
}

- (void)testFirstFrameDetectionKeepsACornerRadiusEditedDuringImport
{
  DECustomDeviceDraft *phone = [self _newPhone];
  const CGSize screen = phone.screenSize;
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Frame.png"];
  DEWriteFrameImage(
    url, CGSizeMake(screen.width + 120, screen.height + 120), CGRectMake(60, 60, screen.width, screen.height), 0, 72);
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:url];
  // Edit before yielding the main queue to the import's completion.
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didChangeCornerRadius:23 * phone.pixelsPerPoint];
  [self _waitForFileJobs];
  XCTAssertTrue(phone.hasFrameImage);
  XCTAssertEqualWithAccuracy(phone.screenRectInImage.origin.x, 60, 1.5);
  XCTAssertEqual(phone.cornerRadius, 23);
}

- (void)testImportKeepsAScreenSizeChangedWhileChoosingTheFit
{
  DECustomDeviceDraft *phone = [self _newPhone];
  NSURL *url = [_temporaryURL URLByAppendingPathComponent:@"Square.png"];
  DEWriteFrameImage(url, CGSizeMake(300, 300), CGRectMake(30, 30, 240, 240), 0, 72);
  [_builder.window orderFront:nil];
  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:url];
  NSWindow *sheet = DEAttachedSheet(_builder.window);
  XCTAssertNotNil(sheet);
  if (!sheet) {
    return;
  }

  const CGSize edited = CGSizeMake(400, 800);
  [self._inspectorDelegate inspector:[_builder valueForKey:@"_inspector"]
                         changeDraft:^(DECustomDeviceDraft *draft) {
                           draft.screenSize = edited;
                         }
                          actionName:@"Change Screen Size"
                         coalesceKey:nil];
  [_builder.window endSheet:sheet returnCode:NSAlertSecondButtonReturn];
  [self _waitForFrame];
  XCTAssertTrue(CGSizeEqualToSize(phone.screenSize, edited));
  XCTAssertEqualWithAccuracy(phone.screenWidthInImage, 120, 1);
}

- (void)testDroppingAFrameFindsTheScreen
{
  DECustomDeviceDraft *phone = [self _newPhone];
  // An opening with the screen's proportions, so the builder need not ask which to keep.
  const CGSize screen = phone.screenSize;
  const CGRect opening = CGRectMake(60, 50, screen.width, screen.height);
  const CGFloat radius = 40;
  NSURL *imageURL = [_temporaryURL URLByAppendingPathComponent:@"Midnight-Blue.png"];
  DEWriteFrameImage(imageURL, CGSizeMake(screen.width + 120, screen.height + 100), opening, radius, 144);

  [self._canvasDelegate canvas:[DEDeviceBuilderCanvasView new] didReceiveImageAtURL:imageURL];
  [self _waitForFrame];

  DECustomDeviceDraft *draft = _builder.draft;
  XCTAssertEqual(draft.variants.count, 1u);
  XCTAssertEqualObjects(draft.variants.firstObject.name, @"Midnight Blue");
  XCTAssertEqualObjects(draft.defaultVariantName, @"Midnight Blue");
  XCTAssertTrue(draft.hasFrameImage);
  XCTAssertEqual(DECustomDeviceImageDPI([draft URLForFileName:draft.variants.firstObject.imageFileName]), 72);
  const CGRect placed = draft.screenRectInImage;
  XCTAssertEqualWithAccuracy(placed.origin.x, opening.origin.x, 1.5);
  XCTAssertEqualWithAccuracy(placed.origin.y, opening.origin.y, 1.5);
  XCTAssertEqualWithAccuracy(placed.size.width, opening.size.width, 3);
  XCTAssertEqualWithAccuracy(draft.cornerRadius, radius / draft.pixelsPerPoint, 4);

  [_builder.window.undoManager undo];
  XCTAssertEqual(_builder.draft.variants.count, 0u, @"Adding the frame and placing the screen is one step.");
  XCTAssertFalse(_builder.draft.hasFrameImage);
}

- (void)testEditsSurviveTheDeviceBeingDeletedElsewhere
{
  [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  DEDeviceInfo *saved = _library.userDevices.firstObject;
  XCTAssertNotNil(saved);
  _builder.draft.displayName = @"Edited";

  NSError *error;
  XCTAssertTrue([_store deleteDevice:saved error:&error], @"%@", error);
  XCTAssertEqualObjects(_builder.draft.displayName, @"Edited");
  XCTAssertNil(_builder.draft.sourceBundleURL);
  XCTAssertTrue(_builder.hasUnsavedChanges, @"It can be saved again as a new device.");
  XCTAssertTrue([_builder saveDraft]);
  XCTAssertEqualObjects(_library.userDevices.firstObject.displayName, @"Edited");
}

- (void)testShowsTheNewVersionOfADeviceReplacedElsewhere
{
  [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  DECustomDeviceDraft *newer = [_builder.draft copy];
  newer.cornerRadius = 12;
  XCTAssertNotNil([_store saveDraft:newer error:nil]);
  [self _waitForFileJobs];
  XCTAssertEqual(_builder.draft.cornerRadius, 12);
  XCTAssertFalse(_builder.hasUnsavedChanges);

  // Not over edits, nor when the builder itself saves.
  _builder.draft.cornerRadius = 20;
  DECustomDeviceDraft *current = _builder.draft;
  XCTAssertNotNil([_store saveDraft:newer error:nil]);
  XCTAssertTrue([_builder saveDraft]);
  XCTAssertTrue([_builder saveDraft]);
  [self _waitForFileJobs];
  XCTAssertEqual(_builder.draft, current);
}

- (void)testUndoingWhileAnotherDeviceLoadsReturnsToTheDevice
{
  [self _newPhone];
  XCTAssertTrue([_builder saveDraft]);
  DEDeviceInfo *other = _library.userDevices.firstObject;
  [_builder editNewDraft:DEiPhone16Copy()];
  XCTAssertTrue([_builder saveDraft]);
  NSTableView *table = [_builder valueForKey:@"_tableView"];
  const NSInteger row = table.selectedRow;
  [self _changeCornerRadius];
  XCTAssertTrue([_builder saveDraft]);

  [table selectRowIndexes:[NSIndexSet indexSetWithIndex:1 - row] byExtendingSelection:NO];
  [_builder.window.undoManager undo];
  [self _waitForFileJobs];
  XCTAssertNotEqualObjects(_builder.draft.key, other.key);
  XCTAssertEqual(table.selectedRow, row);
}

- (void)testShowsEveryKindOfDeviceWithoutTrouble
{
  for (DECustomDeviceKind kind : {DECustomDeviceKindPhone,
                                  DECustomDeviceKindTablet,
                                  DECustomDeviceKindWatch,
                                  DECustomDeviceKindComputer,
                                  DECustomDeviceKindTV}) {
    DECustomDeviceDraft *draft = [DECustomDeviceDraft draftWithKind:kind error:nil];
    XCTAssertNotNil(draft);
    [_builder editNewDraft:draft];
    [_builder.window layoutIfNeeded];
  }
  for (NSString *name in @[ @"iPhone 16", @"Apple iMac Pro", @"GooglePixel3", @"Apple Watch 44mm", @"Sony TV" ]) {
    NSError *error;
    DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(name)
                                                                    asCopy:YES
                                                                     error:&error];
    XCTAssertNotNil(draft, @"%@: %@", name, error);
    [_builder editNewDraft:draft];
    [_builder.window layoutIfNeeded];
  }
}

static NSMenuItem *_Nullable DEMenuItemWithTitle(NSMenu *menu, NSString *title, SEL action)
{
  for (NSMenuItem *item in menu.itemArray) {
    if (item.action == action && [item.title isEqualToString:title]) {
      return item;
    }
    if (NSMenuItem *found = item.submenu ? DEMenuItemWithTitle(item.submenu, title, action) : nil) {
      return found;
    }
  }
  return nil;
}

static NSPopUpButton *_Nullable DEPopUpWithMenuItem(NSView *view, NSString *title, SEL action)
{
  if ([view isKindOfClass:[NSPopUpButton class]] && DEMenuItemWithTitle(((NSPopUpButton *)view).menu, title, action)) {
    return (NSPopUpButton *)view;
  }
  for (NSView *subview in view.subviews) {
    if (NSPopUpButton *found = DEPopUpWithMenuItem(subview, title, action)) {
      return found;
    }
  }
  return nil;
}

- (void)testMatchCopiesABuiltInDevicesScreen
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];
  const SEL action = NSSelectorFromString(@"_presetChosen:");
  NSPopUpButton *match = DEPopUpWithMenuItem(_builder.window.contentView, @"iPad Air", action);
  XCTAssertNotNil(match);
  NSMenuItem *item = DEMenuItemWithTitle(match.menu, @"iPad Air", action);
  DEDeviceInfo *iPad = item.representedObject;
  XCTAssertNotNil(iPad);
  [match.menu update];
  XCTAssertTrue(item.isEnabled);

  [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, iPad.defaultScreenSize),
                @"%@",
                NSStringFromSize(_builder.draft.screenSize));
  XCTAssertEqual(_builder.draft.screenScale, iPad.screenScale);
  XCTAssertEqual(_builder.draft.cornerRadius, iPad.deviceCornerRadius);
  XCTAssertEqualObjects(_builder.window.undoManager.undoActionName, @"Match Screen");
}

- (nullable DEInspectorSectionView *)_sectionTitled:(NSString *)title
{
  NSMutableArray<DEInspectorSectionView *> *sections = [NSMutableArray array];
  DECollectSubviews(_builder.window.contentView, [DEInspectorSectionView class], sections);
  for (DEInspectorSectionView *section in sections) {
    if (section.hasHeader && [section.title isEqualToString:title]) {
      return section;
    }
  }
  return nil;
}

/// The controller of the editor labeled so in a section, found as actions find it: next after its row.
- (nullable NSResponder<DEInspectorPortRowController> *)_editor:(NSString *)label inSection:(NSString *)title
{
  for (NSView<DEInspectorRow> *row in [self _sectionTitled:title].stackView.rows) {
    if ([row isKindOfClass:[DEInspectorRow class]] && [((DEInspectorRow *)row).label isEqualToString:label]) {
      NSResponder *next = row.nextResponder;
      return [next conformsToProtocol:@protocol(DEInspectorPortRowController)]
        ? (NSResponder<DEInspectorPortRowController> *)next
        : nil;
    }
  }
  return nil;
}

/// What an editor's text fields show.
static NSArray<NSString *> *DEFieldValues(NSView *row)
{
  NSMutableArray<DEInspectorTextField *> *fields = [NSMutableArray array];
  DECollectSubviews(row, [DEInspectorTextField class], fields);
  NSMutableArray<NSString *> *values = [NSMutableArray array];
  for (DEInspectorTextField *field in fields) {
    [values addObject:field.value ?: @""];
  }
  return values;
}

- (void)testInspectorUsesTheToolsSectionsAndEditors
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];

  for (NSString *title in @[ @"Device", @"Screen", @"Frame", @"Safe Area", @"Orientation", @"Hands" ]) {
    XCTAssertNotNil([self _sectionTitled:title], @"%@", title);
  }
  // The editors the main inspector picks for ports of these types.
  XCTAssertTrue([[self _editor:@"Size" inSection:@"Screen"]
    isKindOfClass:NSClassFromString(@"DEInspectorAutocompleteVectorRowController")]);
  XCTAssertTrue([[self _editor:@"Scale" inSection:@"Screen"] isKindOfClass:[DEInspectorNumberRowController class]]);
  XCTAssertTrue([[self _editor:@"Name" inSection:@"Device"] isKindOfClass:[DEInspectorTextRowController class]]);
  XCTAssertTrue([[self _editor:@"Type" inSection:@"Device"] isKindOfClass:[DEInspectorEnumerationRowController class]]);
  XCTAssertTrue([[self _editor:@"Portrait"
                     inSection:@"Orientation"] isKindOfClass:[DEInspectorCheckboxRowController class]]);

  // They show the draft.
  XCTAssertEqualObjects(DEFieldValues([self _editor:@"Name" inSection:@"Device"].row), @[ @"My Phone" ]);
  XCTAssertEqualObjects(DEFieldValues([self _editor:@"Size" inSection:@"Screen"].row), (@[ @"393", @"852" ]));
  XCTAssertEqualObjects(DEFieldValues([self _editor:@"Scale" inSection:@"Screen"].row), @[ @"3" ]);
  XCTAssertEqualObjects(DEFieldValues([self _editor:@"Portrait" inSection:@"Safe Area"].row),
                        (@[ @"59", @"0", @"34", @"0" ]));

  // Labels are short and nothing is published, so the values get the room: four fields fit at the narrowest the
  // inspector goes.
  NSMutableArray<DEInspectorTextField *> *edges = [NSMutableArray array];
  DECollectSubviews([self _editor:@"Portrait" inSection:@"Safe Area"].row, [DEInspectorTextField class], edges);
  XCTAssertEqual(edges.count, 4u);
  for (DEInspectorTextField *field in edges) {
    XCTAssertGreaterThanOrEqual(field.frame.size.width, 48, @"%@", NSStringFromRect(field.frame));
  }
  // The builder's own rows line up with the editors.
  NSView *scale = [self _editor:@"Scale" inSection:@"Screen"].row;
  NSMutableArray<NSTextField *> *pixels = [NSMutableArray array];
  for (NSView<DEInspectorRow> *row in [self _sectionTitled:@"Screen"].stackView.rows) {
    if (![row isKindOfClass:[DEInspectorRow class]]) {
      DECollectSubviews(row, [NSTextField class], pixels);
      break;
    }
  }
  NSMutableArray<DEInspectorTextField *> *scaleFields = [NSMutableArray array];
  DECollectSubviews(scale, [DEInspectorTextField class], scaleFields);
  XCTAssertEqual(pixels.count, 2u, @"Pixels and its value");
  XCTAssertEqualWithAccuracy([pixels.lastObject convertRect:pixels.lastObject.bounds toView:nil].origin.x,
                             [scaleFields.firstObject convertRect:scaleFields.firstObject.bounds toView:nil].origin.x,
                             1);
}

- (void)testEditorsChangeTheDraft
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];

  // Sent as the editors send them, up the responder chain from the controller.
  NSResponder<DEInspectorPortRowController> *scale = [self _editor:@"Scale" inSection:@"Screen"];
  [[scale de_sendAction] onValueChange:[DEValue valueWithFloat:2] rowController:scale range:NSMakeRange(0, 1)];
  DEEndEvent();
  XCTAssertEqual(_builder.draft.screenScale, 2);
  XCTAssertEqualObjects(_builder.window.undoManager.undoActionName, @"Change Scale");

  NSResponder<DEInspectorPortRowController> *size = [self _editor:@"Size" inSection:@"Screen"];
  const CGFloat height = _builder.draft.screenSize.height;
  [[size de_sendAction] onValuesChanged:@{@(size.ports.firstObject.identifier) : [DEValue valueWithFloat:400]}
                           subportIndex:0
                          rowController:size];
  DEEndEvent();
  XCTAssertEqual(_builder.draft.screenSize.width, 400);
  XCTAssertEqual(_builder.draft.screenSize.height, height);

  // T, R, B and L.
  NSResponder<DEInspectorPortRowController> *safeArea = [self _editor:@"Portrait" inSection:@"Safe Area"];
  [[safeArea de_sendAction] onValuesChanged:@{@(safeArea.ports.firstObject.identifier) : [DEValue valueWithFloat:12]}
                               subportIndex:1
                              rowController:safeArea];
  DEEndEvent();
  XCTAssertEqual(_builder.draft.portraitSafeArea.right, 12);

  NSResponder<DEInspectorPortRowController> *upsideDown = [self _editor:@"Upside Down" inSection:@"Orientation"];
  const BOOL supported = (_builder.draft.supportedOrientations & DECustomDeviceOrientationMaskPortraitUpsideDown) != 0;
  [[upsideDown de_sendAction] onCheckboxChange:!supported rowController:upsideDown];
  DEEndEvent();
  XCTAssertEqual((_builder.draft.supportedOrientations & DECustomDeviceOrientationMaskPortraitUpsideDown) != 0,
                 !supported);

  NSResponder<DEInspectorPortRowController> *type = [self _editor:@"Type" inSection:@"Device"];
  [[type de_sendAction] onEnumChange:1 rowController:type];
  DEEndEvent();
  XCTAssertEqualObjects(_builder.draft.type, @"tablet");

  [_builder.window.undoManager undo];
  XCTAssertEqualObjects(_builder.draft.type, @"phone");
}

- (void)testDisablingTheDefaultOrientationSwapsTheSameAxesAsSelectingAnotherDefault
{
  [self _newPhone];
  NSResponder<DEInspectorPortRowController> *portrait = [self _editor:@"Portrait" inSection:@"Orientation"];
  [[portrait de_sendAction] onCheckboxChange:NO rowController:portrait];
  XCTAssertEqual(_builder.draft.defaultOrientation, DECustomDeviceOrientationPortraitUpsideDown);
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, CGSizeMake(393, 852)), @"The axes stay when they can.");
  NSResponder<DEInspectorPortRowController> *upsideDown = [self _editor:@"Upside Down" inSection:@"Orientation"];
  [[upsideDown de_sendAction] onCheckboxChange:NO rowController:upsideDown];
  XCTAssertEqual(_builder.draft.defaultOrientation, DECustomDeviceOrientationLandscapeLeft);
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, CGSizeMake(852, 393)));
  NSResponder<DEInspectorPortRowController> *choice = [self _editor:@"Default" inSection:@"Orientation"];
  [[choice de_sendAction] onEnumChange:2 rowController:choice];
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, CGSizeMake(852, 393)));
  [[choice de_sendAction] onEnumChange:0 rowController:choice];
  XCTAssertTrue(CGSizeEqualToSize(_builder.draft.screenSize, CGSizeMake(393, 852)));
  XCTAssertTrue(_builder.draft.supportedOrientations & DECustomDeviceOrientationMaskPortrait);
}

- (void)testScrubbingIsOneUndoStep
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];
  const CGFloat radius = _builder.draft.cornerRadius;
  NSResponder<DEInspectorPortRowController> *corners = [self _editor:@"Corner Radius" inSection:@"Screen"];
  [[corners de_sendAction] valueDidBeginScrubbing];
  XCTAssertTrue([[_builder valueForKey:@"_changingContinuously"] boolValue]);
  for (CGFloat value : {radius + 1, radius + 2, radius + 3}) {
    [[corners de_sendAction] onValueChange:[DEValue valueWithFloat:value]
                             rowController:corners
                                     range:NSMakeRange(0, 0)];
    DEEndEvent();
  }
  [[corners de_sendAction] valueDidEndScrubbing];
  XCTAssertEqual(_builder.draft.cornerRadius, radius + 3);
  [_builder.window.undoManager undo];
  XCTAssertEqual(_builder.draft.cornerRadius, radius);
}

- (void)testInspectorShowsTheRowsThatApply
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];
  XCTAssertNil([self _editor:@"Screen At" inSection:@"Frame"], @"No frame, nothing to place the screen on.");

  XCTAssertTrue(_builder.draft.showsShadow);
  XCTAssertNotNil([self _editor:@"Shadow Offset" inSection:@"Shadow"]);
  NSResponder<DEInspectorPortRowController> *shadow = [self _editor:@"Shadow" inSection:@"Shadow"];
  [[shadow de_sendAction] onCheckboxChange:NO rowController:shadow];
  XCTAssertNil([self _editor:@"Shadow Offset" inSection:@"Shadow"]);
  XCTAssertNotNil([self _editor:@"Pointer Input" inSection:@"Input"]);

  XCTAssertEqual(_builder.draft.hands, DECustomDeviceHandsPhone, @"A new phone has hands, as built-in phones do.");
  XCTAssertNotNil([self _editor:@"Offset" inSection:@"Hands"]);
  NSResponder<DEInspectorPortRowController> *hands = [self _editor:@"Hands" inSection:@"Hands"];
  [[hands de_sendAction] onEnumChange:0 rowController:hands];
  XCTAssertEqual(_builder.draft.hands, DECustomDeviceHandsNone);
  XCTAssertNil([self _editor:@"Offset" inSection:@"Hands"]);
}

- (void)testScalesScrubFinely
{
  [self _newPhone];
  [_builder.window layoutIfNeeded];

  // As a layer's Scale does: dragging moves 0.01 a point, and the arrow keys step 0.01.
  for (NSArray<NSString *> *field in @[ @[ @"Scale", @"Screen" ], @[ @"Size", @"Hands" ] ]) {
    NSResponder<DEInspectorPortRowController> *editor = [self _editor:field[0] inSection:field[1]];
    XCTAssertTrue([editor isKindOfClass:[DEInspectorNumberRowController class]], @"%@", field[0]);
    XCTAssertEqualWithAccuracy(
      multiplierForInteractiveScrubOfType(editor.ports.firstObject.typeInfo, 0), 0.01, 1e-6, @"%@", field[0]);
  }

  const CGFloat scale = _builder.draft.screenScale;
  id<NSTextFieldDelegate> editor = (id)[self _editor:@"Scale" inSection:@"Screen"];
  [editor control:[NSTextField new] textView:[NSTextView new] doCommandBySelector:@selector(moveUp:)];
  XCTAssertEqualWithAccuracy(_builder.draft.screenScale, scale + 0.01, 1e-4);
}

- (void)testCollapsedSectionsAreRemembered
{
  NSString *const key = @"DEDeviceBuilderCollapsedInspectorSections";
  NSArray *saved = [NSUserDefaults.standardUserDefaults arrayForKey:key];
  [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
  [self _newPhone];
  [_builder.window layoutIfNeeded];

  DEInspectorSectionView *hands = [self _sectionTitled:@"Hands"];
  XCTAssertTrue(hands.expanded);
  [hands.delegate onArrowClickInSection:hands];
  XCTAssertFalse(hands.expanded);
  XCTAssertEqualObjects([NSUserDefaults.standardUserDefaults arrayForKey:key], @[ @"hands" ]);
  [hands.delegate onArrowClickInSection:hands];
  XCTAssertTrue(hands.expanded);
  XCTAssertEqualObjects([NSUserDefaults.standardUserDefaults arrayForKey:key], @[]);

  if (saved) {
    [NSUserDefaults.standardUserDefaults setObject:saved forKey:key];
  } else {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
  }
}

- (void)testHandsMoveAndResizeAsDragged
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  DEDeviceBuilderPreviewView *preview = [[DEDeviceBuilderPreviewView alloc] initWithFrame:NSMakeRect(0, 0, 600, 700)];
  NSWindow *window = DEWindowWithContent(preview);
  [preview updateWithDraft:draft colorName:nil];
  [window layoutIfNeeded];
  DEViewerView *viewer = preview.viewerView;
  const CGRect before = viewer.handsRect;
  XCTAssertFalse(CGRectIsNull(before));

  // The rect's size is the hand's as the layer draws it. An opaque stand-in of the same pixels and resolution, drawn
  // alone, shows that size; the layer's transform scales it by the viewer's fit.
  CALayer *hands = [viewer valueForKey:@"_handsLayer"];
  NSImage *hand = hands.contents;
  XCTAssertTrue([hand isKindOfClass:[NSImage class]]);
  NSBitmapImageRep *handRep = (NSBitmapImageRep *)hand.representations.firstObject;
  NSBitmapImageRep *opaqueRep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
                                                                        pixelsWide:handRep.pixelsWide
                                                                        pixelsHigh:handRep.pixelsHigh
                                                                     bitsPerSample:8
                                                                   samplesPerPixel:4
                                                                          hasAlpha:YES
                                                                          isPlanar:NO
                                                                    colorSpaceName:NSDeviceRGBColorSpace
                                                                       bytesPerRow:0
                                                                      bitsPerPixel:0];
  memset(opaqueRep.bitmapData, 0xff, opaqueRep.bytesPerRow * opaqueRep.pixelsHigh);
  opaqueRep.size = handRep.size;
  NSImage *opaque = [[NSImage alloc] initWithSize:hand.size];
  [opaque addRepresentation:opaqueRep];
  hands.contents = opaque;
  const size_t side = 4000;
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(nullptr, side, side, 8, 0, space, kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(space);
  CGContextTranslateCTM(context, side / 2 - CGRectGetMidX(hands.bounds), side / 2 - CGRectGetMidY(hands.bounds));
  const float opacity = hands.opacity;
  hands.opacity = 1;
  [hands renderInContext:context];
  hands.opacity = opacity;
  hands.contents = hand;
  const uint8_t *pixels = (const uint8_t *)CGBitmapContextGetData(context);
  const size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context);
  size_t minX = side, maxX = 0, minY = side, maxY = 0;
  for (size_t y = 0; y < side; y++) {
    for (size_t x = 0; x < side; x++) {
      if (pixels[y * bytesPerRow + x * 4 + 3] > 0) {
        minX = std::min(minX, x);
        maxX = std::max(maxX, x);
        minY = std::min(minY, y);
        maxY = std::max(maxY, y);
      }
    }
  }
  CGContextRelease(context);
  XCTAssertLessThan(minX, maxX);
  const CGSize drawn = {(CGFloat)(maxX - minX + 1), (CGFloat)(maxY - minY + 1)};
  const CGFloat fit = before.size.width / drawn.width;
  XCTAssertEqualWithAccuracy(before.size.height / fit, drawn.height, 2);
  XCTAssertEqualWithAccuracy(drawn.width, handRep.pixelsWide / hands.contentsScale, 2);

  // Moving by the viewer's inverse puts the hands where the drag went.
  draft.handsOffset = [viewer handsImageOffset:draft.handsOffset movedBy:CGSizeMake(30, -20)];
  [preview updateWithDraft:draft colorName:nil];
  [window layoutIfNeeded];
  const CGRect moved = viewer.handsRect;
  XCTAssertEqualWithAccuracy(CGRectGetMidX(moved) - CGRectGetMidX(before), 30, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMidY(moved) - CGRectGetMidY(before), -20, 0.5);

  // Twice the scale, twice the size, about the same center.
  draft.handsScale *= 2;
  [preview updateWithDraft:draft colorName:nil];
  [window layoutIfNeeded];
  const CGRect resized = viewer.handsRect;
  XCTAssertEqualWithAccuracy(resized.size.width, moved.size.width * 2, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMidX(resized), CGRectGetMidX(moved), 0.5);
  [window close];
}

- (void)testPreviewSampleScreenIsUpright
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  DEDeviceBuilderPreviewView *preview = [[DEDeviceBuilderPreviewView alloc] initWithFrame:NSMakeRect(0, 0, 600, 700)];
  NSWindow *window = DEWindowWithContent(preview);
  [preview updateWithDraft:draft colorName:draft.defaultVariantName];
  [window layoutIfNeeded];
  [window displayIfNeeded];

  // Draw the sample screen as Core Animation's -display does: into a context it has flipped when the layer's
  // ancestors flip its contents, as the viewer's do.
  CALayer *sample = preview.viewerView.rendererView.layer;
  XCTAssertTrue(sample.contentsAreFlipped);
  const CGSize size = sample.bounds.size;
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(
    nullptr, (size_t)size.width, (size_t)size.height, 8, 0, space, kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(space);
  if (sample.contentsAreFlipped) {
    CGContextTranslateCTM(context, 0, size.height);
    CGContextScaleCTM(context, 1, -1);
  }
  [sample drawInContext:context];
  const uint8_t *pixels = (const uint8_t *)CGBitmapContextGetData(context);
  const size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context);
  // The bitmap's first row is the top of what it shows.
  NSInteger whiteAbove = 0, whiteBelow = 0;
  const size_t x = (size_t)(size.width / 2);
  for (size_t row = 0; row < (size_t)size.height; row++) {
    const uint8_t *pixel = pixels + row * bytesPerRow + x * 4;
    if (pixel[0] > 225 && pixel[1] > 225 && pixel[2] > 225) {
      (row < size.height / 2 ? whiteAbove : whiteBelow) += 1;
    }
  }
  CGContextRelease(context);
  // The white card with the screen's size sits under the top safe area.
  XCTAssertGreaterThan(whiteAbove, 20);
  XCTAssertLessThan(whiteBelow, whiteAbove / 4);

  // Drawing it is slow for large screens, so a change that doesn't show on it leaves it alone.
  [sample displayIfNeeded];
  draft.handsOffset = CGSizeMake(10, 10);
  [preview updateWithDraft:draft colorName:draft.defaultVariantName];
  [window layoutIfNeeded];
  XCTAssertFalse(sample.needsDisplay);
  [window close];
}

- (void)testToolbarHoldsTheToolsOfTheMode
{
  NSWindow *window = _builder.window;
  XCTAssertEqual(window.toolbarStyle, NSWindowToolbarStyleUnified);
  NSArray<NSString *> * (^identifiers)(void) = ^{
    return (NSArray<NSString *> *)[window.toolbar.items valueForKey:@"itemIdentifier"];
  };
  // As the editor window's: separators over the sidebar's and the inspector's dividers.
  NSString *sidebar = NSToolbarSidebarTrackingSeparatorItemIdentifier;
  NSString *inspector = @"DEDeviceBuilder.InspectorSeparator";
  if (@available(macOS 14.0, *)) {
    inspector = NSToolbarInspectorTrackingSeparatorItemIdentifier;
  }
  XCTAssertTrue([window.contentViewController isKindOfClass:NSSplitViewController.class]);
  NSArray<NSSplitViewItem *> *panes = ((NSSplitViewController *)window.contentViewController).splitViewItems;
  XCTAssertEqual(panes.count, 3u);
  XCTAssertEqual(panes.firstObject.behavior, NSSplitViewItemBehaviorSidebar);
  // Nothing to edit: only the separators over the dividers.
  XCTAssertEqualObjects(identifiers(), (@[ sidebar, inspector ]));

  DECustomDeviceDraft *draft = DEiPhone16Copy();
  [_builder editNewDraft:draft];
  // The tools over the editor; the switch between Layout and Preview over the inspector, where the editor window has
  // its inspector button.
  XCTAssertEqualObjects(identifiers(), (@[
                          sidebar,
                          NSToolbarFlexibleSpaceItemIdentifier,
                          @"DEDeviceBuilder.SafeArea",
                          @"DEDeviceBuilder.Orientation",
                          @"DEDeviceBuilder.Overlay",
                          @"DEDeviceBuilder.Zoom",
                          inspector,
                          NSToolbarFlexibleSpaceItemIdentifier,
                          @"DEDeviceBuilder.Mode",
                        ]));
  NSToolbarItem *modeItem = window.toolbar.items.lastObject;
  // With an item over it, the inspector starts under the toolbar, as the editor window's does.
  [window layoutIfNeeded];
  NSView *inspectorPane = ((NSViewController *)[_builder valueForKey:@"_inspector"]).view.superview;
  XCTAssertGreaterThan(inspectorPane.safeAreaInsets.top, 20);

  NSSegmentedControl *mode = [_builder valueForKey:@"_modeControl"];
  mode.selectedSegment = 1;
  [mode sendAction:mode.action to:mode.target];
  XCTAssertEqualObjects(identifiers(), (@[
                          sidebar,
                          NSToolbarFlexibleSpaceItemIdentifier,
                          @"DEDeviceBuilder.SafeArea",
                          @"DEDeviceBuilder.Color",
                          @"DEDeviceBuilder.Rotate",
                          @"DEDeviceBuilder.Hands",
                          inspector,
                          NSToolbarFlexibleSpaceItemIdentifier,
                          @"DEDeviceBuilder.Mode",
                        ]));
  // The switch stayed: the same item, not taken away and put back as the tools changed.
  XCTAssertEqual(window.toolbar.items.lastObject, modeItem);

  // A toggle in the toolbar still turns its option off, in both views.
  NSButton *safeArea = [_builder valueForKey:@"_safeAreaToggle"];
  XCTAssertEqual(safeArea.state, NSControlStateValueOn);
  [safeArea performClick:nil];
  XCTAssertFalse(((DEDeviceBuilderCanvasView *)[_builder valueForKey:@"_canvas"]).showsSafeArea);
  XCTAssertFalse(((DEDeviceBuilderPreviewView *)[_builder valueForKey:@"_preview"]).showsSafeArea);
}

- (void)testCanvasAndPreviewUseTheViewersBackground
{
  // The device sits on the viewer window's wash color, which people can set, in Layout as in Preview.
  NSColor *wash = DEPreferences.viewerBackgroundColor ?: NSColor.whiteColor;
  DEDeviceBuilderCanvasView *canvas = [_builder valueForKey:@"_canvas"];
  DEDeviceBuilderPreviewView *preview = [_builder valueForKey:@"_preview"];
  XCTAssertEqualObjects(canvas.backgroundColor, wash);
  XCTAssertEqualObjects(preview.backgroundColor, wash);
}

- (void)testRemovingANewDeviceAsksFirst
{
  [self _newPhone];
  NSWindow *window = _builder.window;
  // Sheets attach only to windows that show.
  [window orderFront:nil];
  [window layoutIfNeeded];
  NSButton *remove = [_builder valueForKey:@"_removeButton"];
  XCTAssertTrue(remove.enabled);

  [remove performClick:nil];
  NSWindow *sheet = DEAttachedSheet(window);
  XCTAssertNotNil(sheet);
  XCTAssertNotNil(_builder.draft, @"Nothing goes until the answer.");
  [window endSheet:sheet returnCode:NSAlertSecondButtonReturn];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  XCTAssertNotNil(_builder.draft, @"Cancel keeps it.");

  [remove performClick:nil];
  sheet = DEAttachedSheet(window);
  XCTAssertNotNil(sheet);
  [window endSheet:sheet returnCode:NSAlertFirstButtonReturn];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  XCTAssertNil(_builder.draft);
}

static void DECollectAnimations(CALayer *layer, NSMutableArray<NSString *> *animations)
{
  for (NSString *key in layer.animationKeys) {
    [animations addObject:[NSString stringWithFormat:@"%@ %@", NSStringFromClass(layer.class), key]];
  }
  for (CALayer *sublayer in layer.sublayers) {
    DECollectAnimations(sublayer, animations);
  }
}

- (void)testPreviewAppearsWithoutAnimating
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  // As the builder has it: hidden behind the canvas until Preview is chosen.
  DEDeviceBuilderPreviewView *preview = [[DEDeviceBuilderPreviewView alloc] initWithFrame:NSMakeRect(0, 0, 600, 700)];
  preview.hidden = YES;
  NSWindow *window = DEWindowWithContent([[NSView alloc] initWithFrame:preview.frame]);
  [window.contentView addSubview:preview];
  [preview updateWithDraft:draft colorName:draft.defaultVariantName];

  // The hands are in place at once, not sliding in.
  XCTAssertTrue(preview.viewerView.showHand);
  XCTAssertEqualWithAccuracy([[preview.viewerView valueForKey:@"showHandProgress"] doubleValue], 1, 0.001);

  preview.hidden = NO;
  [window layoutIfNeeded];
  [window displayIfNeeded];
  // The sample screen takes its place without a fade or a move.
  NSMutableArray<NSString *> *animations = [NSMutableArray array];
  XCTAssertNotNil(preview.viewerView.layer);
  DECollectAnimations(preview.viewerView.layer, animations);
  XCTAssertEqualObjects(animations, @[]);

  preview.showsHands = NO;
  XCTAssertEqualWithAccuracy([[preview.viewerView valueForKey:@"showHandProgress"] doubleValue], 0, 0.001);
  [window close];
}

- (void)testPreviewShowsHandsAtTheDefaultAfterCompleteTurns
{
  for (NSString *name in @[ @"iPhone 16", @"Apple Pro Display XDR" ]) {
    DECustomDeviceDraft *draft = [DECustomDeviceDraft draftFromBundleAtURL:DEBuiltinDeviceURL(name)
                                                                    asCopy:YES
                                                                     error:nil];
    DEDeviceBuilderPreviewView *preview = [[DEDeviceBuilderPreviewView alloc] initWithFrame:NSMakeRect(0, 0, 600, 700)];
    [preview updateWithDraft:draft colorName:nil];
    XCTAssertTrue(preview.viewerView.showHand, @"%@", name);
    for (NSUInteger step = 1; step <= 8; ++step) {
      [preview rotateCounterclockwise];
      XCTAssertEqual(preview.viewerView.showHand, step % 4 == 0, @"%@ at step %lu", name, (unsigned long)step);
    }
  }
}

- (void)testPreviewRotatesThroughSupportedOrientations
{
  DECustomDeviceDraft *draft = DEiPhone16Copy();
  DEDeviceBuilderPreviewView *preview = [[DEDeviceBuilderPreviewView alloc] initWithFrame:NSMakeRect(0, 0, 600, 700)];
  NSWindow *window = DEWindowWithContent(preview);
  [preview updateWithDraft:draft colorName:draft.defaultVariantName];
  [window layoutIfNeeded];
  // The whole device fits in the preview, smaller than its 852 point screen.
  const CGRect deviceRect = preview.viewerView.deviceRect;
  XCTAssertTrue(CGRectContainsRect(preview.viewerView.bounds, deviceRect), @"%@", NSStringFromRect(deviceRect));
  XCTAssertGreaterThan(deviceRect.size.height, 300);
  // The viewer's own hands, loaded though they were turned on after the device was set.
  XCTAssertEqual(draft.hands, DECustomDeviceHandsPhone);
  XCTAssertTrue(preview.viewerView.showHand);
  CALayer *hands = [preview.viewerView valueForKey:@"_handsLayer"];
  XCTAssertNotNil(hands.contents);
  XCTAssertFalse(hands.hidden);
  XCTAssertTrue(preview.canRotate);

  // The sample screen draws all of itself, though AppKit, not knowing the viewer's transforms, thinks only part of it
  // shows.
  NSView *sample = preview.viewerView.rendererView;
  const CGSize sampleSize = sample.bounds.size;
  XCTAssertTrue(CGSizeEqualToSize(sampleSize, CGSizeMake(393, 852)), @"%@", NSStringFromSize(sampleSize));
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(
    nullptr, (size_t)sampleSize.width, (size_t)sampleSize.height, 8, 0, space, kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(space);
  [sample.layer renderInContext:context];
  const uint8_t *pixels = (const uint8_t *)CGBitmapContextGetData(context);
  const size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context);
  // Bitmap rows run bottom up: the first row is the bottom of the screen, far from where AppKit's clipping fell.
  XCTAssertGreaterThan(pixels[(size_t)(sampleSize.width - 10) * 4 + 3 + bytesPerRow * 10], 0);
  CGContextRelease(context);

  // A new default orientation is the one to show, however the preview was turned.
  [preview rotateCounterclockwise];
  [preview rotateCounterclockwise];
  [draft selectDefaultOrientation:DECustomDeviceOrientationLandscapeLeft];
  [preview updateWithDraft:draft colorName:nil];
  XCTAssertEqual(preview.viewerView.deviceOrientation, diamond::engine::DeviceOrientation::DeviceLandscapeLeft);
  [draft selectDefaultOrientation:DECustomDeviceOrientationPortrait];

  draft.supportedOrientations = DECustomDeviceOrientationMaskPortrait;
  [preview updateWithDraft:draft colorName:nil];
  XCTAssertFalse(preview.canRotate);
  [window close];
}

@end

NS_ASSUME_NONNULL_END
