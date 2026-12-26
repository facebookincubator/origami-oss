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

#import <Renderer/DRReflectiveLayer.h>

@interface DRGlassViewContainerTests : XCTestCase
@end

@implementation DRGlassViewContainerTests

- (void)testFallbackUsesThePresetFillUntilTinted
{
  DRReflectiveLayer *layer = [DRReflectiveLayer layer];
  layer.props =
    @{@"reflectiveProps" : @ {@"inputFaceColorMatrixFillColor" : @ {@"r" : @1, @"g" : @1, @"b" : @1, @"a" : @0.4}}};
  [layer applyFallbackFill];
  XCTAssertEqualWithAccuracy(CGColorGetAlpha(layer.backgroundColor), 0.4, 0.001);

  layer.tintColor = {0, 0, 1, 0.75};
  [layer applyFallbackFill];
  XCTAssertEqualWithAccuracy(CGColorGetAlpha(layer.backgroundColor), 0.75, 0.001);

  layer.tintColor = {};
  layer.props = @{};
  [layer applyFallbackFill];
  XCTAssertEqual(CGColorGetAlpha(layer.backgroundColor), 0);
}

- (void)testLayoutRestoresModelOrderWithoutReattachingRemovedSiblings
{
  DRNativeViewContainer *parent = [[DRNativeViewContainer alloc] initWithFrame:NSMakeRect(0, 0, 200, 60)];
  CALayer *glass = [CALayer layer];
  CALayer *label = [CALayer layer];
  parent.layer.sublayers = @[ glass, label ];
  [parent preserveSublayerOrder];

  parent.layer.sublayers = @[ label, glass ];
  [parent.layer layoutSublayers];
  XCTAssertEqualObjects(parent.layer.sublayers, (@[ glass, label ]));

  CALayer *replacement = [CALayer layer];
  parent.layer.sublayers = @[ label, replacement ];
  [parent.layer layoutSublayers];
  XCTAssertEqualObjects(parent.layer.sublayers, (@[ label, replacement ]));
}

- (void)testReusingGlassUpdatesStyleAndClearsTint
{
  if (@available(macOS 26.0, *)) {
    DRGlassViewContainer *view = [[DRGlassViewContainer alloc] initWithFrame:NSMakeRect(0, 0, 200, 60)];
    DRReflectiveLayer *layer = (DRReflectiveLayer *)view.renderLayer;
    layer.props =
      @{@"reflectiveProps" : @ {@"inputBleedAmount" : @52.5, @"inputFaceColorMatrixFillColor" : @ {@"r" : @0}}};
    layer.tintColor = {1, 0, 0, 0.25};
    layer.cornerRadius = 30;
    const diamond::engine::FloatVec4 radii = {30, 30, 30, 30};
    [view updateGlassWithCornerRadius:radii];
    NSGlassEffectView *glass = (NSGlassEffectView *)view.subviews.firstObject;
    XCTAssertEqual(glass.style, NSGlassEffectViewStyleRegular);
    XCTAssertEqualObjects(glass.appearance.name, NSAppearanceNameDarkAqua);
    XCTAssertNotNil(glass.tintColor);
    XCTAssertEqual(glass.cornerRadius, 30);
    XCTAssertNil([view hitTest:NSMakePoint(100, 30)]);

    layer.props = @{@"reflectiveProps" : @ {@"inputBleedAmount" : @0}};
    layer.tintColor = {};
    view.frame = NSMakeRect(0, 0, 280, 80);
    [view updateGlassWithCornerRadius:radii];
    XCTAssertEqual(view.subviews.count, 1);
    XCTAssertEqual(view.subviews.firstObject, glass);
    XCTAssertEqual(glass.style, NSGlassEffectViewStyleClear);
    XCTAssertNil(glass.appearance);
    XCTAssertNil(glass.tintColor);
    XCTAssertTrue(NSEqualRects(glass.frame, view.bounds));
  }
}

#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
- (void)testInteractiveGlassCanExpandWithoutChangingParentClipping
{
  if (@available(macOS 27.0, *)) {
    NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 320, 100)];
    parent.wantsLayer = YES;
    parent.layer.masksToBounds = YES;
    DRGlassViewContainer *view = [[DRGlassViewContainer alloc] initWithFrame:NSMakeRect(0, 0, 200, 60)];
    [parent addSubview:view];
    DRReflectiveLayer *layer = (DRReflectiveLayer *)view.renderLayer;
    layer.masksToBounds = YES;
    layer.props = @{@"interactive" : @YES};
    [view updateGlassWithCornerRadius:{}];
    NSGlassEffectView *glass = (NSGlassEffectView *)view.subviews.firstObject;
    XCTAssertTrue(glass.effectIsInteractive);
    XCTAssertNotNil([view hitTest:NSMakePoint(100, 30)]);
    XCTAssertFalse(layer.masksToBounds);
    XCTAssertTrue(parent.layer.masksToBounds);

    layer.props = @{};
    [view updateGlassWithCornerRadius:{}];
    XCTAssertFalse(glass.effectIsInteractive);
    XCTAssertNil([view hitTest:NSMakePoint(100, 30)]);
  }
}
#endif

@end
