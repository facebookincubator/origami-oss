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

#import <EditorLib/DEJSONValueViewController.h>
#import <EditorLib/DEPortValueComponentStylingAttributes.h>
#import <EditorLib/DEPortValueViewController+Internal.h>
#import <EditorUtils/DEComponentIndexPath.h>
#import <EngineTypeAdapter/unstructuredToObjc.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEPortModel.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue.h>
#import <Model/DEValueType.h>

#pragma mark - Expose Private Methods for Testing

@interface DEJSONValueViewController (Testing)
- (NSString *)displayString;
@end

#pragma mark - Test Class

@interface DEJSONValueViewControllerTests : XCTestCase
@end

@implementation DEJSONValueViewControllerTests

#pragma mark - Helpers

/// Creates a DEJSONValueViewController with the given unstructured value for testing.
- (DEJSONValueViewController *)_createViewControllerWithUnstructuredValue:(id)unstructuredValue
{
  DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::UNSTRUCTURED];
  DEValue *defaultValue = [DEValue valueWithUnstructured:@{}];
  DEPortModel *port = [[DEPortModel alloc] initWithName:@"testPort"
                                             identifier:1001
                                                    tag:0
                                               typeInfo:typeInfo
                                           defaultValue:defaultValue
                                             editorData:[DEPortEditorData defaultEditorData]
                                           loopBehavior:DEPortLoopBehavior::Default
                                          virtualPortID:DEIdentifierInvalid];

  DEValue *overrideValue = [DEValue valueWithUnstructured:unstructuredValue];
  DEPortValueComponentStylingAttributes style = getStyling({.location = DEPortValueLocationSubport});

  auto *const path = [DEComponentIndexPath responder:DEEditorResponderPatchEditor
                                               patch:42
                                                port:port.identifier
                                             isInput:YES];
  DEJSONValueViewController *vc = [[DEJSONValueViewController alloc] initWithPort:port
                                                                       identifier:1001
                                                                          isInput:YES
                                                                         location:DEPortValueLocationSubport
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
                                                              shouldOverrideValue:YES
                                                                    overrideValue:overrideValue];
  return vc;
}

#pragma mark - displayString — Error

- (void)testDisplayString_WhenValueIsError_ReturnsErrorString
{
  // The error hash used by unpackError to identify packed errors.
  NSDictionary *errorJSON = @{
    @"Error" : @"Some error occurred",
    @"hash" : @"1f19e3b4d123b9ebce76e882bd597959",
    @"content" : @"invalid json",
  };
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:errorJSON];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"Error", @"Should return 'Error' for packed error values");
}

#pragma mark - displayString — Dictionary

- (void)testDisplayString_WhenValueIsNonEmptyDictionary_ReturnsBraces
{
  NSDictionary *dict = @{@"key" : @"value"};
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:dict];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"{...}", @"Should return '{...}' for non-empty dictionary");
}

- (void)testDisplayString_WhenValueIsEmptyDictionary_ReturnsEmptyBraces
{
  NSDictionary *dict = @{};
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:dict];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"{}", @"Should return '{}' for empty dictionary");
}

#pragma mark - displayString — Array

- (void)testDisplayString_WhenValueIsNonEmptyArray_ReturnsBrackets
{
  NSArray *arr = @[ @1, @2, @3 ];
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:arr];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"[...]", @"Should return '[...]' for non-empty array");
}

- (void)testDisplayString_WhenValueIsEmptyArray_ReturnsEmptyBrackets
{
  NSArray *arr = @[];
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:arr];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"[]", @"Should return '[]' for empty array");
}

#pragma mark - displayString — String

- (void)testDisplayString_WhenValueIsString_ReturnsTheString
{
  NSString *str = @"hello world";
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:str];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"hello world", @"Should return the string value directly");
}

- (void)testDisplayString_WhenValueIsEmptyString_ReturnsEmptyString
{
  NSString *str = @"";
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:str];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"", @"Should return empty string for empty string value");
}

#pragma mark - displayString — Boolean Numbers

- (void)testDisplayString_WhenValueIsBooleanTrue_ReturnsTrueString
{
  // @YES is detected as a boolean by nsNumberIsBoolean
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@YES];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"true", @"Should return 'true' for boolean YES");
}

- (void)testDisplayString_WhenValueIsBooleanFalse_ReturnsFalseString
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@NO];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"false", @"Should return 'false' for boolean NO");
}

#pragma mark - displayString — Numeric Numbers

- (void)testDisplayString_WhenValueIsInteger_ReturnsNumberString
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@42];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"42", @"Should return the string representation of the integer");
}

- (void)testDisplayString_WhenValueIsFloat_ReturnsNumberString
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@3.14];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"3.14", @"Should return the string representation of the float");
}

- (void)testDisplayString_WhenValueIsNegativeNumber_ReturnsNumberString
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@(-7)];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"-7", @"Should return the string representation of a negative number");
}

- (void)testDisplayString_WhenValueIsZero_ReturnsZeroString
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@0];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"0", @"Should return '0' for zero value");
}

#pragma mark - displayString — Fallback

- (void)testDisplayString_WhenValueIsNSNull_ReturnsFallbackString
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:[NSNull null]];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  NSString *result = [vc displayString];
  XCTAssertEqualObjects(result, @"...", @"Should return '...' for NSNull (fallback case)");
}

#pragma mark - defaultSizeForPort

- (void)testDefaultSizeForPort_WhenLocationIsExtendedSubport_ReturnsPositiveSize
{
  DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::UNSTRUCTURED];
  DEValue *defaultValue = [DEValue valueWithUnstructured:@{}];
  DEPortModel *port = [[DEPortModel alloc] initWithName:@"testPort"
                                             identifier:4001
                                                    tag:0
                                               typeInfo:typeInfo
                                           defaultValue:defaultValue
                                             editorData:[DEPortEditorData defaultEditorData]
                                           loopBehavior:DEPortLoopBehavior::Default
                                          virtualPortID:DEIdentifierInvalid];

  CGSize extendedSize = [DEJSONValueViewController defaultSizeForPort:port location:DEPortValueLocationExtendedSubport];
  XCTAssertGreaterThan(extendedSize.width, 0, @"Extended subport width should be positive");
  XCTAssertGreaterThan(extendedSize.height, 0, @"Extended subport height should be positive");
}

- (void)testDefaultSizeForPort_WhenLocationIsPatch_UsesJSONValueWidth
{
  DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::UNSTRUCTURED];
  DEValue *defaultValue = [DEValue valueWithUnstructured:@{}];
  DEPortModel *port = [[DEPortModel alloc] initWithName:@"testPort"
                                             identifier:5001
                                                    tag:0
                                               typeInfo:typeInfo
                                           defaultValue:defaultValue
                                             editorData:[DEPortEditorData defaultEditorData]
                                           loopBehavior:DEPortLoopBehavior::Default
                                          virtualPortID:DEIdentifierInvalid];

  CGSize patchSize = [DEJSONValueViewController defaultSizeForPort:port location:DEPortValueLocationPatch];
  // Patch location should use kDEJSONValueWidth (27) for width
  XCTAssertEqual(patchSize.width, 27, @"Patch location should use kDEJSONValueWidth (27) for width");
  XCTAssertGreaterThan(patchSize.height, 0, @"Patch location height should be positive");
}

- (void)testDefaultSizeForPort_WhenLocationIsNotExtendedSubport_UsesJSONValueWidthConstant
{
  DETypeInfo *typeInfo = [DETypeInfo typeInfoWithType:DEValueType::UNSTRUCTURED];
  DEValue *defaultValue = [DEValue valueWithUnstructured:@{}];
  DEPortModel *port = [[DEPortModel alloc] initWithName:@"testPort"
                                             identifier:6001
                                                    tag:0
                                               typeInfo:typeInfo
                                           defaultValue:defaultValue
                                             editorData:[DEPortEditorData defaultEditorData]
                                           loopBehavior:DEPortLoopBehavior::Default
                                          virtualPortID:DEIdentifierInvalid];

  // All non-extended-subport locations should use kDEJSONValueWidth (27)
  CGSize loopSize = [DEJSONValueViewController defaultSizeForPort:port location:DEPortValueLocationLoopPopover];
  XCTAssertEqual(loopSize.width, 27, @"Loop popover location should use kDEJSONValueWidth (27) for width");
  XCTAssertGreaterThan(loopSize.height, 0, @"Loop popover location height should be positive");
}

#pragma mark - Value Update

- (void)testValueUpdate_WhenValueChanges_DisplayStringReflectsNewValue
{
  DEJSONValueViewController *vc = [self _createViewControllerWithUnstructuredValue:@{}];
  XCTAssertNotNil(vc, @"View controller should be created successfully");

  // Initially should show empty dictionary
  XCTAssertEqualObjects([vc displayString], @"{}", @"Initial value should show empty dictionary");

  // Update the value to a non-empty dictionary
  vc.value = [DEValue valueWithUnstructured:@{@"key" : @"value"}];
  XCTAssertEqualObjects([vc displayString], @"{...}", @"After update, should show non-empty dictionary");

  // Update to an array
  vc.value = [DEValue valueWithUnstructured:@[ @1 ]];
  XCTAssertEqualObjects([vc displayString], @"[...]", @"After update to array, should show '[...]'");
}

@end
