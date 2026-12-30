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

#import <EditorLib/DEConnectionValueViewController.h>
#import <EditorLib/DEPortValueComponentStylingAttributes.h>
#import <EditorLib/DEPortValueViewController+Internal.h>
#import <EditorUtils/DEComponentIndexPath.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue.h>
#import <Model/DEValueType.h>
#import <Utils/DESafeAccess.h>
#import <ViewUtils/DEImageView.h>

#pragma mark - Test Class

@interface DEConnectionValueViewControllerTests : XCTestCase
@end

@implementation DEConnectionValueViewControllerTests

#pragma mark - Helpers

/// Creates a DEConnectionValueViewController configured for testing.
- (DEConnectionValueViewController *)_createViewController
{
  return [self _createViewControllerWithOverrideValue:nil shouldOverrideValue:NO];
}

/// Creates a DEConnectionValueViewController with a specific override value.
- (DEConnectionValueViewController *)_createViewControllerWithOverrideValue:(DEValue *)overrideValue
                                                        shouldOverrideValue:(BOOL)shouldOverride
{
  DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::PATCH_INDEX_PATH];
  DEValue *defaultValue = [DEValue valueWithPatchIndexPath:nil];
  DEPortModel *port = [[DEPortModel alloc] initWithName:@"testConnection"
                                             identifier:1001
                                                    tag:0
                                               typeInfo:typeInfo
                                           defaultValue:defaultValue
                                             editorData:[DEPortEditorData defaultEditorData]
                                           loopBehavior:DEPortLoopBehavior::Default
                                          virtualPortID:DEIdentifierInvalid];

  DEPortValueComponentStylingAttributes style = getStyling({.location = DEPortValueLocationPatch});

  auto *const path = [DEComponentIndexPath responder:DEEditorResponderPatchEditor
                                               patch:42
                                                port:port.identifier
                                             isInput:YES];
  DEConnectionValueViewController *vc = [[DEConnectionValueViewController alloc] initWithPort:port
                                                                                   identifier:1001
                                                                                      isInput:YES
                                                                                     location:DEPortValueLocationPatch
                                                                                   customSize:std::nullopt
                                                                                 bindingModel:nil
                                                                                        style:style
                                                                                    component:0
                                                                                      editing:NO
                                                                               editingSubport:0
                                                                           currentContainerID:DEIdentifierInvalid
                                                                              modelController:nil
                                                                                         path:path
                                                                              resourceManager:nil
                                                                               valueFormatter:nil
                                                                          overrideHiddenValue:NO
                                                                          shouldOverrideValue:shouldOverride
                                                                                overrideValue:overrideValue];
  return vc;
}

#pragma mark - View Loading

- (void)testSubclassConfigureLoadedView_CreatesImageView
{
  DEConnectionValueViewController *vc = [self _createViewController];
  // Accessing .view triggers loadView -> subclassConfigureLoadedView
  NSView *view = vc.view;
  XCTAssertNotNil(view, @"View should be loaded");

  // The image view should be added as a subview
  BOOL hasImageViewSubview = NO;
  for (NSView *subview in view.subviews) {
    if ([subview isKindOfClass:[DEImageView class]]) {
      hasImageViewSubview = YES;
      break;
    }
  }
  XCTAssertTrue(hasImageViewSubview, @"View should contain a DEImageView subview after loading");
}

#pragma mark - layoutDisplayValue — Connection State

- (void)testLayoutDisplayValue_WhenValueIsNil_ImageViewAlphaIsFaded
{
  DEConnectionValueViewController *vc = [self _createViewController];
  // Load the view to create _imageView
  (void)vc.view;

  // Set nil value (no connection)
  vc.value = nil;
  [vc layoutDisplayValue];

  DEImageView *imageView = [self _imageViewFromViewController:vc];
  XCTAssertNotNil(imageView, @"Image view should exist after view is loaded");
  XCTAssertEqualWithAccuracy(imageView.alphaValue, 0.5, 0.01, @"Alpha should be 0.5 when there is no connection");
}

- (void)testLayoutDisplayValue_WhenPatchIndexPathIsNonEmpty_ImageViewAlphaIsFull
{
  DEConnectionValueViewController *vc = [self _createViewController];
  (void)vc.view;

  // Create a non-empty PatchIndexPath (connected state)
  diamond::engine::PatchIndexPath path(42, 0);
  DEPatchIndexPathModel *model = [DEPatchIndexPathModel modelWithEnginePatchIndexPath:path];
  DEValue *connectedValue = [DEValue valueWithPatchIndexPath:model];
  vc.value = connectedValue;
  [vc layoutDisplayValue];

  DEImageView *imageView = [self _imageViewFromViewController:vc];
  XCTAssertNotNil(imageView, @"Image view should exist after view is loaded");
  XCTAssertEqualWithAccuracy(
    imageView.alphaValue, 1.0, 0.01, @"Alpha should be 1.0 when there is an active connection");
}

#pragma mark - Image View Helper

- (DEImageView *)_imageViewFromViewController:(DEConnectionValueViewController *)vc
{
  for (NSView *subview in vc.view.subviews) {
    if ([subview isKindOfClass:[DEImageView class]]) {
      return DESafeCastToClass(subview, DEImageView);
    }
  }
  return nil;
}

@end
