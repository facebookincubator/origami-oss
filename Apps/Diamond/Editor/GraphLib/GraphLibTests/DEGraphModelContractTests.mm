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

#import <objc/runtime.h>

#import <XCTest/XCTest.h>

#import <GraphLib/DEPatchEditorInsertionContext.h>
#import <GraphLib/DEPatchInsertionState.h>
#import <GraphLib/DEWirelessReceiverConnectionRequest.h>
#import <GraphLib/DESinglePatchInsertionController.h>
#import <ModelSupportTestSupport/DEModelContractTestSupport.h>

@interface DEMissingInsertionModelInterface : NSObject <DEPatchEditorInsertionInterface>
@end

@implementation DEMissingInsertionModelInterface

- (nullable DEInsertionModel *)currentContainerInsertionModel
{
  return nil;
}

- (DEPatchEditorInsertionContext *)insertionContext
{
  @throw [NSException exceptionWithName:NSInternalInconsistencyException
                                 reason:@"Should not request an insertion context without a model"
                               userInfo:nil];
}

- (void)updateInsertionModel
{
}

- (NSDictionary<NSNumber *, NSValue *> *)positionsOfInsertedPatchesWithIdentifiers:(NSArray<NSNumber *> *)identifiers
{
  return @{};
}

@end

@interface DEGraphModelContractTests : XCTestCase
@end

@implementation DEGraphModelContractTests

- (void)testInsertionPreviewRequiresACurrentContainerModel
{
  DEMissingInsertionModelInterface *interface = [DEMissingInsertionModelInterface new];
  DESinglePatchInsertionController *controller =
    [[DESinglePatchInsertionController alloc] initWithPatchToInsert:DELibraryInstance { }
                                                    connectedToPort:nil
                                         connectedToInsertedPortTag:nil
                                                   isSuggestedPatch:NO
                                                replacingIdentifier:DEIdentifierInvalid];
  [controller prepareForInsertionWithPatchEditorInterface:interface];
  XCTAssertNil([controller currentInsertionState:interface insertionPosition:CGPointZero]);
}

- (void)testPatchInsertionStateContractCoversEveryProperty
{
  id insertionModel = @"insertion-model";
  DEModelFactory factory = ^{
    return [[DEPatchInsertionState alloc] initWithInsertionModel:insertionModel
                                                isSuggestedPatch:YES
                                       autolayoutInsertedPatches:YES
                                        insertedPatchIdentifiers:@[ @1 ]];
  };
  NSArray<NSString *> *failures = DEModelContractFailures(DEPatchInsertionState.class, factory, @{
    @"insertionModel" : @"other-model",
    @"isSuggestedPatch" : @NO,
    @"autolayoutInsertedPatches" : @NO,
    @"insertedPatchIdentifiers" : @[ @2, @3 ],
  });
  XCTAssertEqual(failures.count, 0u, @"%@", failures);
}

- (void)testPatchEditorInsertionContextContractCoversEveryProperty
{
  id focus = [NSObject new];
  id modelController = [NSObject new];
  id patchLibrary = [NSObject new];
  id portValuesManager = [NSObject new];
  id wirelessBroadcastState = [NSObject new];
  DEPatchEditorInsertionContext * (^factory)(void) = ^{
    return [[DEPatchEditorInsertionContext alloc] initWithFocus:focus
                                                modelController:modelController
                                                   patchLibrary:patchLibrary
                                              portValuesManager:portValuesManager
                                         wirelessBroadcastState:wirelessBroadcastState
                      preventInsertionBetweenExistingConnection:YES];
  };
  DEPatchEditorInsertionContext *context = factory();

  unsigned int propertyCount = 0;
  objc_property_t *properties = class_copyPropertyList(DEPatchEditorInsertionContext.class, &propertyCount);
  NSMutableSet<NSString *> *propertyNames = [NSMutableSet setWithCapacity:propertyCount];
  for (unsigned int index = 0; index < propertyCount; index++) {
    objc_property_t property = properties[index];
    NSString *propertyName = @(property_getName(property));
    [propertyNames addObject:propertyName];
    char *readonlyAttribute = property_copyAttributeValue(property, "R");
    XCTAssertNotEqual(readonlyAttribute, nullptr, @"Property `%@` is not readonly", propertyName);
    free(readonlyAttribute);
  }
  free(properties);

  NSSet<NSString *> *expectedProperties = [NSSet setWithArray:@[
    @"focus",
    @"modelController",
    @"patchLibrary",
    @"portValuesManager",
    @"wirelessBroadcastState",
    @"preventInsertionBetweenExistingConnection",
  ]];
  XCTAssertEqualObjects(propertyNames, expectedProperties);
  XCTAssertEqual(context.focus, focus);
  XCTAssertEqual(context.modelController, modelController);
  XCTAssertEqual(context.patchLibrary, patchLibrary);
  XCTAssertEqual(context.portValuesManager, portValuesManager);
  XCTAssertEqual(context.wirelessBroadcastState, wirelessBroadcastState);
  XCTAssertTrue(context.preventInsertionBetweenExistingConnection);
  XCTAssertFalse([context conformsToProtocol:@protocol(NSCopying)]);

  __weak id weakFocus;
  DEPatchEditorInsertionContext *retainingContext;
  @autoreleasepool {
    id temporaryFocus = [NSObject new];
    weakFocus = temporaryFocus;
    retainingContext = [[DEPatchEditorInsertionContext alloc] initWithFocus:temporaryFocus
                                                            modelController:modelController
                                                               patchLibrary:patchLibrary
                                                          portValuesManager:portValuesManager
                                                     wirelessBroadcastState:wirelessBroadcastState
                                  preventInsertionBetweenExistingConnection:NO];
  }
  XCTAssertNotNil(weakFocus);
  XCTAssertNotNil(retainingContext);

  DEPatchEditorInsertionContext *equalContext = factory();
  XCTAssertEqualObjects(context, equalContext);
  XCTAssertEqual(context.hash, equalContext.hash);
  NSDictionary<NSString *, id> *alternateValues = @{
    @"focus" : [NSObject new],
    @"modelController" : [NSObject new],
    @"patchLibrary" : [NSObject new],
    @"portValuesManager" : [NSObject new],
    @"wirelessBroadcastState" : [NSObject new],
    @"preventInsertionBetweenExistingConnection" : @NO,
  };
  for (NSString *propertyName in expectedProperties) {
    XCTAssertTrue([context.description containsString:propertyName]);
    DEPatchEditorInsertionContext *differentContext = factory();
    [differentContext setValue:alternateValues[propertyName] forKey:propertyName];
    XCTAssertNotEqualObjects(context, differentContext, @"Equality omits property `%@`", propertyName);
    XCTAssertNotEqual(context.hash, differentContext.hash, @"Hash omits property `%@`", propertyName);
  }
}

- (void)testWirelessReceiverConnectionRequestFactoriesAndMatchers
{
  id typeInfo = [NSObject new];
  DEWirelessReceiverConnectionRequest *local =
    [DEWirelessReceiverConnectionRequest localBroadcasterWithBroadcasterPatchIdentifier:11];
  DEWirelessReceiverConnectionRequest *global =
    [DEWirelessReceiverConnectionRequest globalBroadcasterWithBroadcasterPatchName:@"name"
                                                          broadcasterPatchTypeInfo:typeInfo];
  DEWirelessReceiverConnectionRequest *none = [DEWirelessReceiverConnectionRequest noneWithNoBroadcasterName:@"none"];

  __block NSUInteger matchedCases = 0;
  [local
    matchLocalBroadcaster:^(DEIdentifier identifier) {
      XCTAssertEqual(identifier, 11u);
      matchedCases |= 1;
    }
        globalBroadcaster:nil
                     none:nil];
  [global matchLocalBroadcaster:nil
              globalBroadcaster:^(NSString *name, id matchedTypeInfo) {
                XCTAssertEqualObjects(name, @"name");
                XCTAssertEqual(matchedTypeInfo, typeInfo);
                matchedCases |= 2;
              }
                           none:nil];
  [none matchLocalBroadcaster:nil
            globalBroadcaster:nil
                         none:^(NSString *name) {
                           XCTAssertEqualObjects(name, @"none");
                           matchedCases |= 4;
                         }];

  XCTAssertEqual(matchedCases, 7u);
  XCTAssertEqual([local copy], local);
  XCTAssertEqualObjects(local, [DEWirelessReceiverConnectionRequest localBroadcasterWithBroadcasterPatchIdentifier:11]);
  XCTAssertEqual(local.hash,
                 [DEWirelessReceiverConnectionRequest localBroadcasterWithBroadcasterPatchIdentifier:11].hash);
  XCTAssertNotEqualObjects(local, global);
  XCTAssertTrue([local.description containsString:@"broadcasterPatchIdentifier"]);
  XCTAssertTrue([global.description containsString:@"broadcasterPatchName"]);
  XCTAssertTrue([global.description containsString:@"broadcasterPatchTypeInfo"]);
  XCTAssertTrue([none.description containsString:@"noBroadcasterName"]);
}

@end
