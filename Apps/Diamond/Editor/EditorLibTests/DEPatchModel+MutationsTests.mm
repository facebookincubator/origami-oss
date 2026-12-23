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

#import <EditorModel/DEModel.h>
#import <EditorTestInfra/DEPatchModel+TestUtils.h>
#import <EditorTestInfra/DETestEditor.h>
#import <Model/DComponentReference+Mutations.h>
#import <Model/DComponentReference+Utils.h>
#import <Model/DEConnectionModel.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DEIdentifier.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+UnsafeMutations.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortModel+Mutations.h>
#import <Model/DETypeInfo.h>
#import <Model/DETypeInfo+Factories.h>
#import <Utils/NSArray+DAdditions.h>

static DEConnectionModel *
conn(DEIdentifier sourcePatchID, DEIdentifier sourcePortID, DEIdentifier destPatchID, DEIdentifier destPortID)
{
  return [DEConnectionModel modelWithFromPortIdentifier:sourcePortID
                                      ofPatchIdentifier:sourcePatchID
                                       toPortIdentifier:destPortID
                                      ofPatchIdentifier:destPatchID];
}

@interface DEPatch_MutationsTests : XCTestCase
@end

@interface DEPatchContainer (MutationsPrivate)

- (NSArray<DEConnectionModel *> *)_connectionsToPreserveGraphWhenDeletingPatches:(NSSet<NSNumber *> *)identifiers;

@end

@implementation DEPatch_MutationsTests

- (void)testUpdatingComponentReference
{
  auto *const initial = [DEComponent modelWithIdentifier:DEIdentifierCreate()
                                                 builtin:0
                                               prototype:@"foo.bar"
                                      componentReference:[DComponentReference emptyBecauseNewDocumentComponent]
                                                    type:DEPatchTypeNormal
                                                    name:@"Component"
                                                  inputs:@[]
                                                 outputs:@[]
                                              patchGraph:[DEPatchGraph empty]
                                          layerHierarchy:nil
                                              editorData:nil
                                     replaceableBuiltins:nil
                                        isPatchEphemeral:NO];
  auto *const initialComponentReference = initial.componentReference;
  XCTAssertEqualObjects(initialComponentReference, [DComponentReference emptyBecauseNewDocumentComponent]);

  // Initialize the model.
  auto *const before =
    [initial modelWithComponentReference:[DComponentReference componentReferenceForNewDocumentComponentMain]];
  auto *const beforeComponentReference = before.componentReference;
  XCTAssertNotEqualObjects(beforeComponentReference, initialComponentReference);
  XCTAssertNotEqualObjects(beforeComponentReference.mainUUID, initialComponentReference.mainUUID);
  XCTAssertEqualObjects(beforeComponentReference.sourceUUID, initialComponentReference.sourceUUID);
  XCTAssertNotEqualObjects(beforeComponentReference.versionUUID, initialComponentReference.versionUUID);
  XCTAssertEqualObjects(beforeComponentReference.legacyPrototype, initialComponentReference.legacyPrototype);

  // Update the sourceUUID in the component reference.
  auto *const afterManualUpdateSourceUUIDComponentReference =
    [beforeComponentReference withSourceUUID:[DComponentReferenceSourceUUID generate]];
  auto *const afterManualUpdateSourceUUID =
    [before modelWithComponentReference:afterManualUpdateSourceUUIDComponentReference];
  XCTAssertEqualObjects(afterManualUpdateSourceUUID.componentReference, afterManualUpdateSourceUUIDComponentReference);
  XCTAssertNotEqualObjects(afterManualUpdateSourceUUID.componentReference, beforeComponentReference);

  // Update the legacy prototype in the component reference.
  auto *const afterManualUpdateLegacyPrototypeComponentReference =
    [beforeComponentReference withLegacyPrototype:@"foo.bar"];
  auto *const afterManualUpdateLegacyPrototype =
    [before modelWithComponentReference:afterManualUpdateLegacyPrototypeComponentReference];
  XCTAssertEqualObjects(afterManualUpdateLegacyPrototype.componentReference,
                        afterManualUpdateLegacyPrototypeComponentReference);
  XCTAssertNotEqualObjects(afterManualUpdateLegacyPrototype.componentReference, beforeComponentReference);

  // Bump the versionUUID
  auto *const afterBumpingVersion = [before modelWithComponentReferenceVersionBumped];
  XCTAssertNotEqualObjects(afterBumpingVersion.componentReference, beforeComponentReference);
  XCTAssertEqualObjects(afterBumpingVersion.componentReference.mainUUID, beforeComponentReference.mainUUID);
  XCTAssertNotEqualObjects(afterBumpingVersion.componentReference.versionUUID, beforeComponentReference.versionUUID);
  XCTAssertEqualObjects(afterBumpingVersion.componentReference.sourceUUID, beforeComponentReference.sourceUUID);
  XCTAssertEqualObjects(afterBumpingVersion.componentReference.legacyPrototype,
                        beforeComponentReference.legacyPrototype);
  XCTAssertTrue(afterBumpingVersion.componentReference.versionUUID.UUID.length > 0);
}

#pragma mark - Tags

static DEPortModel *portTagged(DEIdentifier tag)
{
  return [[DEPortModel alloc] initWithName:[NSString stringWithFormat:@"Input %llu", tag]
                                identifier:DEIdentifierCreate()
                                       tag:tag
                                  typeInfo:[DETypeInfo typeInfoWithType:DEValueType::FLOAT]
                              defaultValue:[DEValue valueWithFloat:0.]
                                editorData:[DEPortEditorData defaultEditorData]
                              loopBehavior:DEPortLoopBehavior::Default
                             virtualPortID:DEIdentifierInvalid];
}

- (void)testAddingPortTags
{
  DEComponent *before = [DEComponent modelWithIdentifier:DEIdentifierCreate()
                                                 builtin:0
                                               prototype:@"abcd"
                                      componentReference:[DComponentReference emptyButNotSureWhatThisShouldBe]
                                                    type:DEPatchTypeNormal
                                                    name:@"My Patch"
                                                  inputs:@[
                                                    portTagged(0),
                                                    portTagged(43),
                                                    portTagged(0),
                                                  ]
                                                 outputs:@[
                                                   portTagged(50),
                                                   portTagged(0),
                                                 ]
                                              patchGraph:[DEPatchGraph empty]
                                          layerHierarchy:nil
                                              editorData:nil
                                     replaceableBuiltins:nil
                                        isPatchEphemeral:NO];

  auto *after = [before modelByAddingPortTags];
  NSArray *inputTagsAfter = [after valueForKeyPath:@"inputs.tag"];
  NSArray *outputTagsAfter = [after valueForKeyPath:@"outputs.tag"];

  XCTAssertTrue([inputTagsAfter containsObject:@43]);
  XCTAssertTrue(inputTagsAfter.count == 3);
  // All of the tags should have been remapped to their own unique values, not 0
  XCTAssertFalse([inputTagsAfter containsObject:@0]);

  XCTAssertTrue([outputTagsAfter containsObject:@50]);
  XCTAssertTrue(outputTagsAfter.count == 2);
  // All of the tags should have been remapped to their own unique values, not 0
  XCTAssertFalse([outputTagsAfter containsObject:@0]);
}

#pragma mark - Connections

- (void)testConnectionsOverwriteDestination
{
  // [ 1000 ]--[ 2000 ]
  // [ 3000 ]
  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001 ],
      @"outputs" : @[ @2101 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001 ],
      @"outputs" : @[ @3101 ],
    },
    @"conns" : @ {
      @2001 : @1101,
    },
  }];

  // [ 1000 ] /[ 2000 ]
  // [ 3000 ]/

  DEConnectionModel *newConnection = conn(3000, 3101, 1000, 1001);
  auto *updatedRoot = [root modelWithConnections:@[ newConnection ]];

  XCTAssertTrue(updatedRoot.patchGraph.connections.count == 1);
  XCTAssertEqual(newConnection, updatedRoot.patchGraph.connections.firstObject);
}

#pragma mark - _connectionsToPreserveGraphWhenDeletingPatches

- (void)testConnectionsToPreserveGraphChain
{
  // [ 1000 ]--[ 2000 ]--[ 3000 ]--[ 4000 ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001 ],
      @"outputs" : @[ @2101 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001 ],
      @"outputs" : @[ @3101 ],
    },
    @4000 : @ {
      @"inputs" : @[ @4001 ],
      @"outputs" : @[ @4101 ],
    },
    @"conns" : @ {
      @2001 : @1101,
      @3001 : @2101,
      @4001 : @3101,
    },
  }];

  // Left-most in chain
  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @1000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[];
  XCTAssertEqualObjects(actualConnections, expectedConnections);

  // Right-most in chain
  actualConnections = [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @4000 ]]];
  expectedConnections = @[];
  XCTAssertEqualObjects(actualConnections, expectedConnections);

  // One middle patch in chain
  actualConnections = [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  expectedConnections = @[ conn(1000, 1101, 3000, 3001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);

  // Two middle patches in chain
  actualConnections = [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000, @3000 ]]];
  expectedConnections = @[ conn(1000, 1101, 4000, 4001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphTree
{
  // [ 1000 ]--[ 2000 ]--[ 3000 ]--[ 4000 ]
  // \
  //                    \[ 5000 ]--[ 6000 ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001 ],
      @"outputs" : @[ @2101 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001 ],
      @"outputs" : @[ @3101 ],
    },
    @4000 : @ {
      @"inputs" : @[ @4001 ],
      @"outputs" : @[ @4101 ],
    },
    @5000 : @ {
      @"inputs" : @[ @5001 ],
      @"outputs" : @[ @5101 ],
    },
    @6000 : @ {
      @"inputs" : @[ @6001 ],
      @"outputs" : @[ @6101 ],
    },
    @"conns" : @ {
      @2001 : @1101,
      @3001 : @2101,
      @4001 : @3101,
      @5001 : @2101,
      @6001 : @5101,
    },
  }];

  // Patch with multiple outgoing connections
  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[ conn(1000, 1101, 5000, 5001), conn(1000, 1101, 3000, 3001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);

  // One patch to right of split
  actualConnections = [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @3000 ]]];
  expectedConnections = @[ conn(2000, 2101, 4000, 4001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);

  // Both patches to right of split
  actualConnections = [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @3000, @5000 ]]];
  expectedConnections = @[ conn(2000, 2101, 4000, 4001), conn(2000, 2101, 6000, 6001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);

  // All three patches involved in split
  actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000, @3000, @5000 ]]];
  expectedConnections = @[ conn(1000, 1101, 4000, 4001), conn(1000, 1101, 6000, 6001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphNotFirstInput
{
  // [ 1000 ]\ [ 2000 ]--[ 3000 ]
  // [      ] \[      ]  [      ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001, @2002 ],
      @"outputs" : @[ @2101 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001 ],
      @"outputs" : @[ @3101 ],
    },
    @"conns" : @ {
      @2002 : @1101,
      @3001 : @2101,
    },
  }];

  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphNotFirstInputOutside
{
  // [ 1000 ] /[ 2000 ]--[ 3000 ]
  // [      ]/ [      ]  [      ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101, @1102 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001, @2002 ],
      @"outputs" : @[ @2101 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001 ],
      @"outputs" : @[ @3101 ],
    },
    @"conns" : @ {
      @2001 : @1102,
      @3001 : @2101,
    },
  }];

  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[ conn(1000, 1102, 3000, 3001) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphNotFirstOutput
{
  // [ 1000 ]--[ 2000 ] /[ 3000 ]
  // [      ]  [      ]/ [      ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001 ],
      @"outputs" : @[ @2101, @2102 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001 ],
      @"outputs" : @[ @3101 ],
    },
    @"conns" : @ {
      @2001 : @1101,
      @3001 : @2102,
    },
  }];

  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphNotFirstOutputOutside
{
  // [ 1000 ]--[ 2000 ]\ [ 3000 ]
  // [      ]  [      ] \[      ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001 ],
      @"outputs" : @[ @2101 ],
    },
    @3000 : @ {
      @"inputs" : @[ @3001, @3002 ],
      @"outputs" : @[ @3101 ],
    },
    @"conns" : @ {
      @2001 : @1101,
      @3002 : @2101,
    },
  }];

  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[ conn(1000, 1101, 3000, 3002) ];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphComesFromInputOnParentPatch
{
  // [ 1000 \                     ]
  // [       \[ 2000 ]--[ 3000 ]  ]
  // [        [      ]  [      ]  ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @2000 : @ {
        @"inputs" : @[ @2001 ],
        @"outputs" : @[ @2101 ],
      },
      @3000 : @ {
        @"inputs" : @[ @3001 ],
        @"outputs" : @[ @3101 ],
      },
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
      @"conns" : @ {
        @2001 : @1001,
        @3001 : @2101,
      },
    },
  }];

  auto *currentPatch = root.patchGraph.patches.firstObject;
  XCTAssertEqual(1000, currentPatch.identifier);

  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

- (void)testConnectionsToPreserveGraphGoesToOutputOnParentPatch
{
  // [                     / 1000 ]
  // [  [ 2000 ]--[ 3000 ]/       ]
  // [  [      ]  [      ]        ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @2000 : @ {
        @"inputs" : @[ @2001 ],
        @"outputs" : @[ @2101 ],
      },
      @3000 : @ {
        @"inputs" : @[ @3001 ],
        @"outputs" : @[ @3101 ],
      },
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
      @"conns" : @ {
        @1101 : @3101,
        @3001 : @2101,
      },
    },
  }];

  auto *currentPatch = root.patchGraph.patches.firstObject;
  XCTAssertEqual(1000, currentPatch.identifier);

  NSArray<DEConnectionModel *> *actualConnections =
    [root _connectionsToPreserveGraphWhenDeletingPatches:[NSSet setWithArray:@[ @2000 ]]];
  NSArray<DEConnectionModel *> *expectedConnections = @[];
  XCTAssertEqualObjects(actualConnections, expectedConnections);
}

#pragma mark - Replacing Patches

- (void)testReplacingSubpatchDoesntDuplicateConnections
{
  // [ 1000 ]--[ 2000 ]
  // [      ]  [      ]

  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {
      @"inputs" : @[ @1001 ],
      @"outputs" : @[ @1101 ],
    },
    @2000 : @ {
      @"inputs" : @[ @2001 ],
      @"outputs" : @[ @2101, @2102 ],
    },
    @"conns" : @ {
      @2001 : @1101,
    },
  }];

  DEBuiltinInstance *toReplace = [DEBuiltinInstance _fakeInstance:2000
                                                       withInputs:@[ @2001 ]
                                                       andOutputs:@[ @2101, @2102 ]];

  DEPatchInstance *originalPatch = [root findPatchWithIdentifier:2000];
  auto *replaced = [root modelByReplacingPatch:originalPatch withPatch:toReplace];
  XCTAssertEqual(root.patchGraph.connections.count, replaced.patchGraph.connections.count);
}

- (void)testReplacingPatchPreservesConnectionWhenOutputTagChanges
{
  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {@"outputs" : @[ @1101 ]},
    @2000 : @ {@"inputs" : @[ @2001 ]},
    @"conns" : @ {@2001 : @1101},
  }];

  DEPatchInstance *original = [root findPatchWithIdentifier:1000];
  DEPatchInstance *replacement = [DEBuiltinInstance _fakeInstance:3000 withInputs:@[] andOutputs:@[ @3101 ]];
  DEPortModel *output = [replacement.outputs.firstObject modelWithTag:original.outputs.firstObject.tag + 1];
  replacement = [replacement modelWithOutputs:@[ output ]];

  BOOL brokeAnyConnections = NO;
  DERoot *replaced = [root modelByReplacingPatch:original
                                       withPatch:replacement
                             brokeAnyConnections:&brokeAnyConnections];
  XCTAssertFalse(brokeAnyConnections);
  XCTAssertEqualObjects(replaced.patchGraph.connections, @[ conn(3000, 3101, 2000, 2001) ]);
}

- (void)testReplacingPatchDoesNotMergeDistinctOutputsOfTheSameType
{
  DERoot *root = [DERoot _fakeRoot:@{
    @1000 : @ {@"outputs" : @[ @1101, @1102 ]},
    @2000 : @ {@"inputs" : @[ @2001, @2002 ]},
    @"conns" : @ {@2001 : @1101, @2002 : @1102},
  }];

  // Only the first output has a matching tag on the replacement.
  DEPatchInstance *original = [root findPatchWithIdentifier:1000];
  DEPatchInstance *replacement = [DEBuiltinInstance _fakeInstance:3000 withInputs:@[] andOutputs:@[ @3101 ]];
  BOOL brokeAnyConnections = NO;
  DERoot *replaced = [root modelByReplacingPatch:original
                                       withPatch:replacement
                             brokeAnyConnections:&brokeAnyConnections];
  XCTAssertTrue(brokeAnyConnections);
  XCTAssertEqualObjects(replaced.patchGraph.connections, @[ conn(3000, 3101, 2000, 2001) ]);
}

- (void)testReplacingLayerPatchWithDifferentIdentifierUpdatesLayerHierarchy
{
  DTComposition c = DTComposition().child(DTRectangle(1000));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c
                                                            settings:{.useRenderer = NO}
                                                                test:self
                                                               error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  DERoot *root = testEditor.modelController.composition.root;
  XCTAssertEqual(root.layerHierarchy.root.sublayers.count, 1);
  XCTAssertEqual(root.layerHierarchy.root.sublayers.firstObject.identifier, 1000);

  DEPatchInstance *oldPatch = [root findPatchWithIdentifier:1000];
  DEPatchInstance *newPatch = [oldPatch unsafe_modelByChangingIdentifier:2000];

  root = [root modelByReplacingPatch:oldPatch withPatch:newPatch];
  XCTAssertEqual(root.layerHierarchy.root.sublayers.count, 1);
  XCTAssertEqual(root.layerHierarchy.root.sublayers.firstObject.identifier, 2000);
}

@end
