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

#import <EditorTestInfra/DEPatchLibrary+TestUtils.h>
#import <EditorTestInfra/DETestEditor.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComposition.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <diamond/foundation/builtins.h>

using namespace diamond::engine;

@interface DEPatchSearchTests : XCTestCase
@property (nonatomic, strong) DEComposition *composition;
@property (nonatomic, strong) DEPatchPrototypeNameLookup *prototypeNameLookup;
@property (nonatomic, strong) DEWirelessBroadcastState *wirelessBroadcastState;
@end

@implementation DEPatchSearchTests

/*
 * Test Composition contains:
 *  - 1 Layer (Color Fill)
 *  - 3 Transitions
 *  - 3 Splitters, one renamed to 'Split Color'
 *  - 2 Layer bindings (Color Fill: Color and Opacity)
 *  - 1 Interaction
 *  - 1 Wireless broadcaster (My Wireless)
 *  - 2 Wireless receivers. (My Wireless and None)
 */
- (void)setUp
{
  const DEIdentifier colorFillID = DEIdentifierCreate();
  const DEIdentifier colorFillColorBindingID = DEIdentifierCreate();
  const DEIdentifier colorFillOpacityBindingID = DEIdentifierCreate();
  const DEIdentifier interactionID = DEIdentifierCreate();
  const DEIdentifier transitionAID = DEIdentifierCreate();
  const DEIdentifier transitionBID = DEIdentifierCreate();
  const DEIdentifier transitionCID = DEIdentifierCreate();
  const DEIdentifier wirelessBroadcasterID = DEIdentifierCreate();
  const DEIdentifier wirelessReceiverAID = DEIdentifierCreate();
  const DEIdentifier wirelessReceiverBID = DEIdentifierCreate();
  const DEIdentifier splitterAID = DEIdentifierCreate();
  const DEIdentifier splitterBID = DEIdentifierCreate();
  const DEIdentifier splitterCID = DEIdentifierCreate();

  DTComposition c = DTComposition()
                      .child(DTScreen().child(DTGenericLayer(DEPatchPrototypeColorFill, colorFillID)))
                      .child(DTBinding({.patch = colorFillID, .port = "Color"}, colorFillColorBindingID))
                      .child(DTBinding({.patch = colorFillID, .port = "Opacity"}, colorFillOpacityBindingID))
                      .child(DTBuiltinPatch(Type::FLOAT, "Interaction", "builtin.layer.interaction"))
                      .child(DTBuiltinPatch(Type::FLOAT, "Transition", "builtin.transition", transitionAID))
                      .child(DTBuiltinPatch(Type::FLOAT, "Transition", "builtin.transition", transitionBID))
                      .child(DTBuiltinPatch(Type::FLOAT, "Transition", "builtin.transition", transitionCID))
                      .child(DTWirelessBroadcasterPatch(Type::FLOAT, "My Wireless", wirelessBroadcasterID))
                      .child(DTWirelessReceiverPatch(Type::FLOAT, "My Wireless", wirelessReceiverAID))
                      .child(DTWirelessReceiverPatch(Type::FLOAT, "Other Wireless", wirelessReceiverBID))
                      .child(DTSplitter(Type::FLOAT, "Splitter", splitterAID))
                      .child(DTSplitter(Type::FLOAT, "Split Color", splitterBID))
                      .child(DTSplitter(Type::FLOAT, "Splitter", splitterCID))
                      .connect({.from = {.patch = interactionID, .tag = DEInteractionPortTagDown},
                                .to = {.patch = transitionAID, .tag = DETransitionPortTagProgress}})
                      .connect({.from = {.patch = transitionAID, .tag = DETransitionPortTagOutput},
                                .to = {.patch = wirelessBroadcasterID, .tag = DESplitterPortTagInput}})
                      .connect({.from = {.patch = transitionAID, .tag = DETransitionPortTagOutput},
                                .to = {.patch = splitterAID, .tag = DESplitterPortTagInput}})
                      .connect({.from = {.patch = splitterAID, .tag = DESplitterPortTagResult},
                                .to = {.patch = colorFillOpacityBindingID, .tag = DESplitterPortTagInput}})
                      .connect({.from = {.patch = wirelessReceiverAID, .tag = DESplitterPortTagResult},
                                .to = {.patch = splitterBID, .tag = DESplitterPortTagInput}})
                      .connect({.from = {.patch = wirelessReceiverBID, .tag = DESplitterPortTagResult},
                                .to = {.patch = splitterCID, .tag = DESplitterPortTagInput}});

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c test:self error:&error];
  DEEditor *editor = testEditor.editor;

  _composition = testEditor.modelController.composition;
  _prototypeNameLookup = testEditor.modelController.prototypeNameLookup;
  _wirelessBroadcastState = [editor wirelessBroadcastStateForCurrentContainer:testEditor.currentContainer];

  [super setUp];
}

- (void)testSearchingForExactNameMatch
{
  NSString *query = @"Transition";
  NSArray *results = [self.composition.root findSubpatchesMatchingSearchQuery:query
                                                          prototypeNameLookup:self.prototypeNameLookup
                                                       wirelessBroadcastState:self.wirelessBroadcastState];

  XCTAssertEqual(results.count, 3, @"Expected to find 3 results");
  for (DEPatchInstance *instance in results) {
    XCTAssertTrue([instance.prototype isEqualToString:@"builtin.transition"],
                  @"Expected search result to be a transition patch");
  }
}

- (void)testSearchingForLowercaseNameMatches
{
  NSString *query = @"transition";
  NSArray *results = [self.composition.root findSubpatchesMatchingSearchQuery:query
                                                          prototypeNameLookup:self.prototypeNameLookup
                                                       wirelessBroadcastState:self.wirelessBroadcastState];

  XCTAssertEqual(results.count, 3, @"Expected to find 3 results");
  for (DEPatchInstance *instance in results) {
    XCTAssertTrue([instance.prototype isEqualToString:@"builtin.transition"],
                  @"Expected search result to be a transition patch");
  }
}

- (void)testEmptySearchQueryReturnsEmptyResultSet
{
  NSString *query = @"";
  NSArray *results = [self.composition.root findSubpatchesMatchingSearchQuery:query
                                                          prototypeNameLookup:self.prototypeNameLookup
                                                       wirelessBroadcastState:self.wirelessBroadcastState];

  XCTAssertEqual(results.count, 0, @"Expected to find no results");
}

- (void)testSearchingWirelessBroadcasterNameAlsoSearchesReceivers
{
  NSString *query = @"my wireless";
  NSArray *results = [self.composition.root findSubpatchesMatchingSearchQuery:query
                                                          prototypeNameLookup:self.prototypeNameLookup
                                                       wirelessBroadcastState:self.wirelessBroadcastState];

  XCTAssertEqual(results.count, 2, @"Expected to find 2 results");
  NSArray<NSString *> *prototypesOfResults = [results valueForKey:@"prototype"];
  XCTAssertTrue([prototypesOfResults containsObject:DEPatchPrototypeWirelessBroadcaster],
                @"Expected to find a wireless broadcaster");
  XCTAssertTrue([prototypesOfResults containsObject:DEPatchPrototypeWirelessReceiver],
                @"Expected to find a wireless receiver");
}

- (void)testSearchingByPrototypeNameLookupMatchesResults
{
  // One splitter is renamed Split Color but should still match searching for splitter
  NSString *query = @"splitter";
  NSArray *results = [self.composition.root findSubpatchesMatchingSearchQuery:query
                                                          prototypeNameLookup:self.prototypeNameLookup
                                                       wirelessBroadcastState:self.wirelessBroadcastState];

  XCTAssertEqual(results.count, 3, @"Expected to find 3 results");
  for (DEPatchInstance *instance in results) {
    XCTAssertTrue([instance.prototype isEqualToString:DEPatchPrototypeSplitter],
                  @"Expected search result to be a splitter patch");
  }
}

- (void)testLayerOutputMatchesTheCurrentLayerNameAfterRenaming
{
  const DEIdentifier layerID = DEIdentifierCreate();
  const DEIdentifier outputID = DEIdentifierCreate();
  DTComposition c = DTComposition()
                      .child(DTScreen().child(DTGenericLayer(DEPatchPrototypeTextInputLayer, layerID)))
                      .child(DTBinding({.patch = layerID, .port = "Editing"}, outputID));
  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c test:self error:&error];
  XCTAssertNil(error);

  DEPatchContainer *root = testEditor.modelController.composition.root;
  DEPatchInstance *layer = [root findPatchWithIdentifier:layerID];
  XCTAssertEqualObjects([root findPatchWithIdentifier:outputID].prototype, DEPatchPrototypeLayerOutput);
  root = [root modelWithUpdate:[layer modelByChangingName:@"Recipient"]];

  DEPatchPrototypeNameLookup *lookup = testEditor.modelController.prototypeNameLookup;
  DEWirelessBroadcastState *wirelessState = [testEditor.editor wirelessBroadcastStateForCurrentContainer:root];
  NSArray<DEPatchInstance *> *matches = [root findSubpatchesMatchingSearchQuery:@"recipient"
                                                            prototypeNameLookup:lookup
                                                         wirelessBroadcastState:wirelessState];
  XCTAssertEqual(matches.count, 1);
  XCTAssertEqual(matches.firstObject.identifier, outputID);

  NSArray *oldMatches = [root findSubpatchesMatchingSearchQuery:layer.name
                                            prototypeNameLookup:lookup
                                         wirelessBroadcastState:wirelessState];
  XCTAssertEqual(oldMatches.count, 0);
}

- (void)testSearchingForLayerBindingName
{
  NSString *query = @"Color Fill";
  NSArray<DEPatchInstance *> *results =
    [self.composition.root findSubpatchesMatchingSearchQuery:query
                                         prototypeNameLookup:self.prototypeNameLookup
                                      wirelessBroadcastState:self.wirelessBroadcastState];

  // Filter for layer binding prototypes only
  NSMutableArray<DEPatchInstance *> *filteredResults = [NSMutableArray new];

  for (DEPatchInstance *m : results) {
    if ([[m prototype] isEqualToString:DEPatchPrototypeLayerBinding]) {
      [filteredResults addObject:m];
    }
  }

  XCTAssertEqual(filteredResults.count, 2, @"Expected to find 2 results");
  for (DEPatchInstance *instance in results) {
    XCTAssertTrue([instance.prototype isEqualToString:DEPatchPrototypeLayerBinding],
                  @"Expected search result to be a layer binding");
  }
}

@end
