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

#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchModel+MutationsWithLibrary.h>
#import <EditorTestInfra/DEPatchLibrary+TestUtils.h>
#import <Model/DECommonPatches.h>
#import <Model/DELibraryInstance.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+UnsafeMutations.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEValue.h>

#pragma mark - Test Class

@interface DEPatchModel_MutationsWithLibraryTests : XCTestCase
@end

@implementation DEPatchModel_MutationsWithLibraryTests {
  DEPatchLibrary *_patchLibrary;
}

- (void)setUp
{
  [super setUp];
  _patchLibrary = [DEPatchLibrary loadTestPatchLibrary];
}

#pragma mark - modelByChangingVariantType:subtype:usingPatchLibrary:

- (void)testChangingVariantType_ToStringType_ChangesTypeVariant
{
  DELibraryInstance libraryInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = libraryInstance.instance;
  XCTAssertNotNil(instance, @"Should have a valid patch instance from the test library");

  DEValueType originalType = instance.typeVariant;

  DEPatchInstance *result = [instance modelByChangingVariantType:DEValueType::STRING
                                                         subtype:DEValueSubtype { }
                                               usingPatchLibrary:_patchLibrary];

  XCTAssertNotNil(result, @"Should return a valid instance when changing to STRING type");
  XCTAssertEqual(
    result.typeVariant, DEValueType::STRING, @"Result should have STRING as its type variant after the change");
  XCTAssertNotEqual(
    originalType, DEValueType::STRING, @"Original type should not already be STRING to make this test meaningful");
}

- (void)testChangingVariantType_WithoutPatchLibraryReturnsNil
{
  DELibraryInstance libraryInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(libraryInstance.instance);
  XCTAssertNil([libraryInstance.instance modelByChangingVariantType:DEValueType::STRING
                                                            subtype:DEValueSubtype { }
                                                  usingPatchLibrary:nil]);
}

- (void)testChangingVariantType_PreservesNameAndIdentifier
{
  DELibraryInstance splitterInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = splitterInstance.instance;
  instance = [instance modelByChangingName:@"My Custom Splitter"];
  DEIdentifier originalIdentifier = instance.identifier;

  DEPatchInstance *result = [instance modelByChangingVariantType:DEValueType::STRING
                                                         subtype:DEValueSubtype { }
                                               usingPatchLibrary:_patchLibrary];

  XCTAssertNotNil(result, @"Should return a valid instance when changing variant type");
  XCTAssertEqualObjects(
    result.name, @"My Custom Splitter", @"Should preserve the original patch name after variant type change");
  XCTAssertEqual(
    result.identifier, originalIdentifier, @"Should preserve the original patch identifier after variant type change");
}

- (void)testChangingVariantType_PreservesEditorDataPosition
{
  DELibraryInstance splitterInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = splitterInstance.instance;

  // Set a distinctive position on the old patch's editor data
  DEPatchPosition customPosition = {.x = 42.0, .y = 99.0};
  DEPatchEditorData *customEditorData = [instance.editorData withPosition:customPosition];
  XCTAssertNotNil(customEditorData, @"Should create valid editor data with custom position");
  instance = [instance modelByApplyingEditorData:(DEPatchEditorData *_Nonnull)customEditorData];

  DEPatchInstance *result = [instance modelByChangingVariantType:DEValueType::STRING
                                                         subtype:DEValueSubtype { }
                                               usingPatchLibrary:_patchLibrary];

  XCTAssertNotNil(result, @"Should return a valid instance");
  XCTAssertEqual(
    result.editorData.position.x, 42.0, @"Should preserve the x position from the old patch's editor data");
  XCTAssertEqual(
    result.editorData.position.y, 99.0, @"Should preserve the y position from the old patch's editor data");
}

#pragma mark - modelByReplacingWithMain:name:

- (void)testReplacingWithMain_CreatesNewInstanceWithCorrectPrototype
{
  DELibraryInstance originalInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = originalInstance.instance;

  DEPatchLibraryMain *newMain = [_patchLibrary defaultMainForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(newMain, @"Should have a valid main for splitter");

  DELibraryInstance result = [instance modelByReplacingWithMain:newMain name:nil];

  XCTAssertNotNil(result.instance, @"Should create a new instance when main is valid");
  XCTAssertEqualObjects(
    result.instance.prototype, instance.prototype, @"Replaced instance should have the same prototype as the original");
}

- (void)testReplacingWithMain_WhenNameProvided_ChangesName
{
  DELibraryInstance originalInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = originalInstance.instance;

  DEPatchLibraryMain *newMain = [_patchLibrary defaultMainForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(newMain, @"Should have a valid main for splitter");

  DELibraryInstance result = [instance modelByReplacingWithMain:newMain name:@"Custom Name"];

  XCTAssertNotNil(result.instance, @"Should create a new instance");
  XCTAssertEqualObjects(result.instance.name, @"Custom Name", @"Should apply the provided name to the new instance");
}

- (void)testReplacingWithMain_WhenNameIsNil_UsesDefaultName
{
  DELibraryInstance originalInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = originalInstance.instance;

  DEPatchLibraryMain *newMain = [_patchLibrary defaultMainForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(newMain, @"Should have a valid main for splitter");

  DELibraryInstance freshInstance = [newMain newUniqueInstance];
  NSString *defaultName = freshInstance.instance.name;

  DELibraryInstance result = [instance modelByReplacingWithMain:newMain name:nil];

  XCTAssertNotNil(result.instance, @"Should create a new instance");
  XCTAssertEqualObjects(result.instance.name, defaultName, @"Should keep the default name when name parameter is nil");
}

- (void)testReplacingWithMain_OverridesOldCountBoundsWithNewPatchBounds
{
  DELibraryInstance originalInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = originalInstance.instance;

  // Set distinctive count bounds on the old patch's editor data
  // These should NOT appear in the result — the new main's bounds should win
  DEPatchEditorData *customEditorData = instance.editorData;
  customEditorData = [customEditorData withInputCountMin:777];
  customEditorData = [customEditorData withInputCountMax:888];
  customEditorData = [customEditorData withOutputCountMin:333];
  customEditorData = [customEditorData withOutputCountMax:444];
  instance = [instance modelByApplyingEditorData:(DEPatchEditorData *_Nonnull)customEditorData];

  // Verify the old patch now has our custom bounds
  XCTAssertEqual(instance.editorData.inputCountMin, 777, @"Precondition: old patch should have custom inputCountMin");

  DEPatchLibraryMain *newMain = [_patchLibrary defaultMainForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(newMain, @"Should have a valid main for splitter");

  DELibraryInstance newInstance = [newMain newUniqueInstance];

  DELibraryInstance result = [instance modelByReplacingWithMain:newMain name:nil];

  // The result's count bounds should come from the NEW patch, not the old one
  XCTAssertNotNil(result.instance, @"Should create a new instance");
  XCTAssertEqual(result.instance.editorData.inputCountMin,
                 newInstance.instance.editorData.inputCountMin,
                 @"Input count min should come from the new patch, not the old custom value of 777");
  XCTAssertEqual(result.instance.editorData.inputCountMax,
                 newInstance.instance.editorData.inputCountMax,
                 @"Input count max should come from the new patch, not the old custom value of 888");
  XCTAssertEqual(result.instance.editorData.outputCountMin,
                 newInstance.instance.editorData.outputCountMin,
                 @"Output count min should come from the new patch, not the old custom value of 333");
  XCTAssertEqual(result.instance.editorData.outputCountMax,
                 newInstance.instance.editorData.outputCountMax,
                 @"Output count max should come from the new patch, not the old custom value of 444");
}

- (void)testReplacingWithMain_CreatesNewUniqueIdentifier
{
  DELibraryInstance originalInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = originalInstance.instance;
  DEIdentifier originalIdentifier = instance.identifier;

  DEPatchLibraryMain *newMain = [_patchLibrary defaultMainForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(newMain, @"Should have a valid main for splitter");

  DELibraryInstance result = [instance modelByReplacingWithMain:newMain name:nil];

  XCTAssertNotNil(result.instance, @"Should create a new instance");
  XCTAssertNotEqual(
    result.instance.identifier, originalIdentifier, @"Should create a new unique identifier, not reuse the original");
}

- (void)testReplacingWithMain_PreservesEditorDataPositionFromOldPatch
{
  DELibraryInstance originalInstance = [_patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeSplitter];
  DEPatchInstance *instance = originalInstance.instance;

  // Set a distinctive position on the old patch's editor data
  DEPatchPosition customPosition = {.x = 123.0, .y = 456.0};
  DEPatchEditorData *customEditorData = [instance.editorData withPosition:customPosition];
  XCTAssertNotNil(customEditorData, @"Should create valid editor data with custom position");
  instance = [instance modelByApplyingEditorData:(DEPatchEditorData *_Nonnull)customEditorData];

  DEPatchLibraryMain *newMain = [_patchLibrary defaultMainForPrototype:DEPatchPrototypeSplitter];
  XCTAssertNotNil(newMain, @"Should have a valid main for splitter");

  DELibraryInstance result = [instance modelByReplacingWithMain:newMain name:nil];

  XCTAssertNotNil(result.instance, @"Should create a new instance");
  XCTAssertEqual(
    result.instance.editorData.position.x, 123.0, @"Should preserve the x position from the old patch's editor data");
  XCTAssertEqual(
    result.instance.editorData.position.y, 456.0, @"Should preserve the y position from the old patch's editor data");
}

@end
