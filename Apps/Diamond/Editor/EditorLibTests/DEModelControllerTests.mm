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

#import <OCMock/OCMock.h>
#import <XCTest/XCTest.h>

#import <DEDevice/DEDeviceInfo.h>
#import <EditorLib/DEEditorConnectionManager.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorState.h>
#import <EditorLib/DEInsertionModel+LocalComponents.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInsertionModel+Resources.h>
#import <EditorLib/DEInsertionModel+WirelessMutations.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchContainer+ComponentMutations.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorRemodel/DEEditorFocus.h>
#import <EditorTestInfra/DEPatchModel+TestUtils.h>
#import <EditorTestInfra/DEPortBindingsState+TestUtils.h>
#import <EditorTestInfra/DERealBuiltinTestCase.h>
#import <EditorTestInfra/DERendererTestUtils.h>
#import <EditorTestInfra/DETestEditor.h>
#import <EditorTestInfra/DTUtils.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DEUndoManager.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentAndValues+Utils.h>
#import <Model/DEComposition.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEConnectionModel+Utils.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEGlobalVariableSyncer.h>
#import <Model/DEIdentifier.h>
#import <Model/DEIdentifierMap.h>
#import <Model/DELayer.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DELayerHierarchyEdit.h>
#import <Model/DEPatchEditorData+Utils.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchInstance+JS.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPortEditorData.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DEResourceSource.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValue.h>
#import <DiamondPreferences/DEPreferences.h>
#import <Utils/NSArray+DAdditions.h>
#import <diamond/core/didentifier_component_mapping.h>

#pragma mark - DEFakeModelObserver

@interface DEFakeModelObserver : NSObject <DEModelObserver, DEEditorObserver>
@property (nonatomic, readonly, strong) DEComposition *lastComposition;
@property (nonatomic, readonly, strong) DECompositionDiff *lastDiff;
@property (nonatomic, readonly, strong) DEEditorFocus *focus;
@property (nonatomic, readonly, strong) DEEditorFocus *oldFocus;
@property (nonatomic, strong) XCTestExpectation *compositionUpdateExpectation;
- (void)reset;
@end

@implementation DEFakeModelObserver

- (void)reset
{
  _lastComposition = nil;
  _lastDiff = nil;
}

#pragma mark - DEModelObserver

- (void)modelController:(DEModelController *)modelController
   didUpdateComposition:(DEComposition *)updatedComposition
               withDiff:(DECompositionDiff *)diff
{
  _lastComposition = updatedComposition;
  _lastDiff = diff;
  [_compositionUpdateExpectation fulfill];
  _compositionUpdateExpectation = nil;
}

- (void)modelControllerDidUpdateExecutionContext:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didLoadSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
}

- (void)modelController:(DEModelController *)modelController
    didUpdateSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
}

- (void)modelController:(DEModelController *)modelController didUpdateResources:(DEResourceManager *)resourceManager
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
{
}

- (void)modelController:(DEModelController *)modelController didUpdateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
}

- (void)modelController:(DEModelController *)modelController
  didUpdateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
}

- (void)modelController:(DEModelController *)modelController didUpdateErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
}

- (void)modelController:(DEModelController *)modelController
  didCommitValueForPortId:(DEIdentifier)portID
              commitValue:(nullable DEValue *)value
                 oldValue:(nullable DEValue *)oldValue
{
}

- (void)modelControllerDidAttemptToEditExternalComponent:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didAddConnections:(NSArray<DEConnectionModel *> *)connections
{
}

- (void)modelController:(DEModelController *)modelController
   didRemoveConnections:(NSArray<DEConnectionModel *> *)connections
{
}

#pragma mark - DEEditorObserver

- (void)editor:(DEEditor *)editor
   didUpdateState:(DEEditorState *)editorState
             from:(DEEditorState *)oldEditorState
  compositionDiff:(nullable DECompositionDiff *)compositionDiff
{
  if (editorState.focus != oldEditorState.focus) {
    _focus = editorState.focus;
    _oldFocus = oldEditorState.focus;
  }
}

- (void)editor:(DEEditor *)editor didUpdateSelectedRenderer:(DEIdentifier)selectedRenderer
{
}

@end

#pragma mark - DEModelControllerTests

@interface DEModelControllerTests : DERealBuiltinTestCase
@end

@implementation DEModelControllerTests {
  DEFakeModelObserver *_modelObserver;
  DETestEditorSettings _settings;
}

- (void)setUp
{
  [super setUp];

  _modelObserver = [DEFakeModelObserver new];
  _settings = {
    .modelObserver = _modelObserver,
    .editorObserver = _modelObserver,
  };
}

- (void)tearDown
{
  _modelObserver = nil;

  [super tearDown];
}

- (NSURL *)_temporaryJavaScriptFileURLWithName:(NSString *)name contents:(NSString *)contents
{
  NSURL *directoryURL = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
  NSURL *fileURL =
    [directoryURL URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.js", name, NSUUID.UUID.UUIDString]];
  NSError *writeError = nil;
  BOOL didWrite = [contents writeToURL:fileURL atomically:YES encoding:NSUTF8StringEncoding error:&writeError];
  XCTAssertTrue(didWrite);
  XCTAssertNil(writeError);
  return fileURL;
}

- (DEResourceInfo *)_uploadedScriptResourceForEditor:(DETestEditor *)testEditor
                                             fileURL:(NSURL *)fileURL
                                               value:(DEValue **)value
{
  __block NSArray<DEResourceInfo *> *resolvedResources = nil;
  XCTestExpectation *resolveExpectation = [self expectationWithDescription:@"Resolve script resource"];
  DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:fileURL liveResource:NO];
  [testEditor.modelController.resourceManager
    resolveProspectiveResources:@[ resource ]
                     completion:^(NSArray<DEResourceInfo *> *processedResources,
                                  NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                  NSArray<DEProspectiveResource *> *failures) {
                       resolvedResources = processedResources;
                       XCTAssertEqual(failures.count, 0);
                       XCTAssertEqual(processedResources.count, 1);
                       [resolveExpectation fulfill];
                     }];
  [self waitForExpectations:@[ resolveExpectation ] timeout:5.0];

  __block NSArray<DEResourceInfo *> *uploadedResources = nil;
  XCTestExpectation *uploadExpectation = [self expectationWithDescription:@"Upload script resource"];
  [testEditor.modelController.resourceManager uploadResourcesToEngine:resolvedResources
                                                           completion:^(NSArray<DEResourceInfo *> *processedResources) {
                                                             uploadedResources = processedResources;
                                                             [uploadExpectation fulfill];
                                                           }];
  [self waitForExpectations:@[ uploadExpectation ] timeout:5.0];

  XCTAssertEqual(uploadedResources.count, 1);
  DEResourceInfo *resourceInfo = uploadedResources.firstObject;
  if (value) {
    *value = resourceInfo.value;
  }
  return resourceInfo;
}

- (nullable DEPatchInstance *)_firstJavaScriptPatchInEditor:(DETestEditor *)testEditor
{
  for (DEPatchInstance *patch in testEditor.modelController.composition.root.patchGraph.patches) {
    if ([patch.prototype isEqualToString:DEPatchPrototypeJavascript]) {
      return patch;
    }
  }
  return nil;
}

- (nullable DEPatchInstance *)_insertJavaScriptPatchInEditor:(DETestEditor *)testEditor
                                                      script:(NSString *)script
                                               resourceValue:(DEValue *)resourceValue
                                                       error:(NSString **)error
{
  DELibraryInstance libraryInstance =
    [testEditor.patchLibrary defaultNewInstanceForPrototype:DEPatchPrototypeJavascript];
  DEPatchInstance *patch = [libraryInstance.instance modelWithPortsFromScript:script error:error];
  if (!patch) {
    return nil;
  }

  DEInsertionModel *insertionModel = [testEditor.editor rootInsertionModel];
  insertionModel = [insertionModel
    insertionModelWithPatch:[insertionModel.patch modelByAddingPatch:patch
                                                            toParent:nil
                                                     selectedPatches:testEditor.editor.focus.selectedPatches
                                                      mutationSource:DEMutationSourceCanvasDrawing
                                                          mainLookup:testEditor.modelController.mainLookup]];
  insertionModel = [insertionModel addValues:@{
    @(patch.inputs.firstObject.identifier) : resourceValue,
  }];
  XCTAssertTrue([testEditor.editor insertInsertionModel:insertionModel priorityRenderer:nil error:nil]);
  return patch;
}

- (void)testEditingSelectedDeviceRefreshesDocumentMetadataWithoutChangingItsKey
{
  DTComposition c = DTComposition(1).child(DTScreen(2000));
  NSError *error = nil;
  DETestEditor *editor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error);
  DEModelController *model = editor.modelController;
  NSMutableDictionary *info = [@{
    @"key" : @"custom.test",
    @"displayName" : @"Test Phone",
    @"screenSize" : @[ @393, @852 ],
    @"screenScale" : @3,
    @"platform" : @"iOS",
    @"type" : @"phone",
  } mutableCopy];
  model.device = [DEDeviceInfo deviceWithSerializedRepresentation:info bundleURL:nil];
  XCTAssertEqualObjects(model.composition.root.editorData.dictionaryRepresentation[@"selectedDevice"], @"custom.test");

  info[@"screenSize"] = @[ @410, @880 ];
  info[@"screenScale"] = @2;
  info[@"platform"] = @"Android";
  info[@"type"] = @"tablet";
  info[@"deviceIdentifier"] = @"test-v2";
  model.device = [DEDeviceInfo deviceWithSerializedRepresentation:info bundleURL:nil];
  NSDictionary *saved = model.composition.root.editorData.dictionaryRepresentation;
  XCTAssertEqualObjects(saved[@"selectedDevice"], @"custom.test");
  XCTAssertEqualObjects(saved[@"selectedScreenSize"], info[@"screenSize"]);
  XCTAssertEqualObjects(saved[@"selectedScreenScale"], @2);
  XCTAssertEqualObjects(saved[@"selectedPlatform"], @"Android");
  XCTAssertEqualObjects(saved[@"selectedType"], @"tablet");
  XCTAssertEqualObjects(saved[@"selectedDeviceIdentifier"], @"test-v2");

  DEComposition *unchanged = model.composition;
  model.device = [DEDeviceInfo deviceWithSerializedRepresentation:info bundleURL:nil];
  XCTAssertTrue(model.composition == unchanged);

  // Rotating the viewer swaps the screen size, which isn't a change to the device.
  using diamond::engine::DeviceOrientation;
  using diamond::engine::InterfaceOrientation;
  auto rotated = [&info]() {
    DEDeviceInfo *device = [DEDeviceInfo deviceWithSerializedRepresentation:info bundleURL:nil];
    return [device withViewerScreenSize:device.defaultScreenSize
                      deviceOrientation:DeviceOrientation::DeviceLandscapeLeft
                   interfaceOrientation:InterfaceOrientation::InterfaceLandscapeRight
            defaultInterfaceOrientation:device.defaultInterfaceOrientation];
  };
  model.device = rotated();
  XCTAssertTrue(CGSizeEqualToSize(model.device.screenSize, CGSizeMake(880, 410)));
  XCTAssertTrue(model.composition == unchanged);

  // An edit made while the viewer is rotated saves the size as the device is held by default.
  info[@"screenSize"] = @[ @420, @900 ];
  model.device = rotated();
  XCTAssertEqualObjects(model.composition.root.editorData.dictionaryRepresentation[@"selectedScreenSize"],
                        (@[ @420, @900 ]));

  // So does a device held in landscape by default.
  info[@"defaultDeviceOrientation"] = @"LandscapeLeft";
  info[@"screenSize"] = @[ @900, @420 ];
  model.device = [DEDeviceInfo deviceWithSerializedRepresentation:info bundleURL:nil];
  XCTAssertEqualObjects(model.composition.root.editorData.dictionaryRepresentation[@"selectedScreenSize"],
                        (@[ @900, @420 ]));
}

- (void)test_insertingAnInsertionModel_notifiesObserversWithUpdatedRootAndDiff
{
  DTComposition c = DTComposition(1).child(DTScreen(2000)).child(DTScreen(2001)).child(DTScreen(2002));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  DEEditor *editor = testEditor.editor;
  [editor setFocus:[DEEditorFocus layerPatch:2001]];

  DEInsertionModel *im = [editor rootInsertionModel];

  auto insertion = DTPatchConvertToLibraryInstance(self.patchLibrary, DTRectangle(1000));
  im = [im insertInstanceFromLibrary:insertion mainLookup:editor.modelController.mainLookup];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil], @"Insertion model failed if it was false");

  DERoot *const expected = DTComposition(1)
                             .child(DTScreen(2000))
                             .child(DTScreen(2001).child(DTRectangle(1000)))
                             .child(DTScreen(2002))
                             .buildCompositionAndValues(self.patchLibrary)
                             .composition.root;

  XCTAssertEqual(editor.modelController.composition, _modelObserver.lastComposition);
  XCTAssertNotNil(_modelObserver.lastDiff);
  DEPatchGraphDiff *rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  XCTAssertEqual(1, rootDiff.insertedPatchInstances.count);
  XCTAssertEqualObjects(rootDiff.insertedPatchInstances, [NSSet setWithObject:insertion.instance]);

  DERoot *newRoot = editor.modelController.composition.root;
  XCTAssertEqual(4, newRoot.patchGraph.patches.count);
  XCTAssertEqualObjects(expected.layerHierarchy.root, newRoot.layerHierarchy.root);
  XCTAssertNotNil([newRoot findPatchWithIdentifier:1000]);

  NSArray<DELayerHierarchyEdit *> *expectedEditScript =
    @[ [DELayerHierarchyEdit insertWithNode:[[DELayer alloc] initWithIdentifier:1000 sublayers:@[] maskedLayers:@[]]
                                 intoParent:2001
                                    atIndex:0
                           intoMaskedLayers:NO] ];
  XCTAssertEqualObjects(expectedEditScript, [_modelObserver.lastDiff layerHierarchyEditScriptFor:newRoot.identifier]);
}

- (void)test_undoingAndRedoingAnInsertion_updatesRootAppropiatelyAndNotifiesObservers_OnlyWhenUpdatesHappen
{
  DTComposition c = DTComposition(1).child(DTScreen(2000)).child(DTScreen(2001)).child(DTScreen(2002));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);
  DEEditor *editor = testEditor.editor;

  [editor setFocus:[DEEditorFocus layerPatch:2001]];

  DEInsertionModel *im = [editor rootInsertionModel];

  auto insertion = DTPatchConvertToLibraryInstance(self.patchLibrary, DTRectangle(1000));

  im = [im insertInstanceFromLibrary:insertion mainLookup:editor.modelController.mainLookup];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil], @"Insertion model failed if it was false");

  DERoot *const expectedPatch = DTComposition(1)
                                  .child(DTScreen(2000))
                                  .child(DTScreen(2001) // Selection
                                           .child(DTRectangle(1000))) // Insertion
                                  .child(DTScreen(2002))
                                  .buildCompositionAndValues(self.patchLibrary)
                                  .composition.root;

  XCTAssertEqual(editor.modelController.composition, _modelObserver.lastComposition);
  XCTAssertNotNil(_modelObserver.lastDiff);
  DEPatchGraphDiff *rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  XCTAssertEqual(1, rootDiff.insertedPatchInstances.count);
  XCTAssertEqualObjects(rootDiff.insertedPatchInstances, [NSSet setWithObject:insertion.instance]);

  DERoot *newRoot = editor.modelController.composition.root;

  XCTAssertEqual(4, newRoot.patchGraph.patches.count);
  XCTAssertEqualObjects(expectedPatch.layerHierarchy.root, newRoot.layerHierarchy.root);
  XCTAssertNotNil([newRoot findPatchWithIdentifier:1000]);

  NSArray<DELayerHierarchyEdit *> *expectedEditScript =
    @[ [DELayerHierarchyEdit insertWithNode:[[DELayer alloc] initWithIdentifier:1000 sublayers:@[] maskedLayers:@[]]
                                 intoParent:2001
                                    atIndex:0
                           intoMaskedLayers:NO] ];
  XCTAssertEqualObjects(expectedEditScript, [_modelObserver.lastDiff layerHierarchyEditScriptFor:newRoot.identifier]);

  [_modelObserver reset];

  [editor.undoManager undo];

  XCTAssertEqual(editor.modelController.composition, _modelObserver.lastComposition);
  XCTAssertNotNil(_modelObserver.lastDiff);
  rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  XCTAssertEqual(1, rootDiff.deletedPatchInstances.count);
  XCTAssertEqualObjects(rootDiff.deletedPatchInstances, [NSSet setWithObject:insertion.instance]);

  expectedEditScript = @[ [DELayerHierarchyEdit deleteWithNode:1000 fromParent:2001 fromIndex:0 fromMaskedLayers:NO] ];
  XCTAssertEqualObjects(expectedEditScript, [_modelObserver.lastDiff layerHierarchyEditScriptFor:newRoot.identifier]);

  // Also, undoing when the undo stack is empty doesn't notify
  [_modelObserver reset];
  [editor.undoManager undo];

  XCTAssertNil(_modelObserver.lastComposition);
  XCTAssertNil(_modelObserver.lastDiff);

  // Redoing works too
  [_modelObserver reset];
  [editor.undoManager redo];

  XCTAssertEqual(editor.modelController.composition, _modelObserver.lastComposition);
  XCTAssertNotNil(_modelObserver.lastDiff);
  rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  XCTAssertEqual(1, rootDiff.insertedPatchInstances.count);
  XCTAssertEqualObjects(rootDiff.insertedPatchInstances, [NSSet setWithObject:insertion.instance]);

  newRoot = editor.modelController.composition.root;

  XCTAssertEqual(4, newRoot.patchGraph.patches.count);
  XCTAssertEqualObjects(expectedPatch.layerHierarchy.root, newRoot.layerHierarchy.root);
  XCTAssertNotNil([newRoot findPatchWithIdentifier:1000]);

  expectedEditScript = @[ [DELayerHierarchyEdit insertWithNode:[[DELayer alloc] initWithIdentifier:1000
                                                                                         sublayers:@[]
                                                                                      maskedLayers:@[]]
                                                    intoParent:2001
                                                       atIndex:0
                                              intoMaskedLayers:NO] ];
  XCTAssertEqualObjects(expectedEditScript, [_modelObserver.lastDiff layerHierarchyEditScriptFor:newRoot.identifier]);

  // Redoing when there is no more redo steps does nothing
  [_modelObserver reset];
  [editor.undoManager redo];

  XCTAssertNil(_modelObserver.lastComposition);
  XCTAssertNil(_modelObserver.lastDiff);
}

- (void)test_insertingAnInsertionModelWithCoalesceRegistersOneUndoAction
{
  DTComposition c =
    DTComposition(1).child(DTScreen(2000).child(DTRectangle(1000)).child(DTRectangle(1001)).child(DTRectangle(1002)));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);
  DEEditor *editor = testEditor.editor;

  [editor setFocus:[DEEditorFocus layerPatch:2001]];

  DEInsertionModel *im = [editor rootInsertionModel];

  im = [im insertInstanceFromLibrary:DTPatchConvertToLibraryInstance(self.patchLibrary, DTRectangle(3000))
                          mainLookup:editor.modelController.mainLookup];

  im = [im insertionModelWithUndoBehavior:DEUndoBehaviorCoalesceWithNextAction];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");

  // We need to begin an undo group, even if this weren't necessary in the app because we don't have automatic groups being created on the runloop.
  // If we turned on groupsByEvent then the coalescing API wouldn't have much effect because all insertion models would be in the same automatic
  // undo group.
  [editor.undoManager beginUndoGroupingWithIdentifier:@"TestRunloop"];

  // Add another layer. The last insertion model will be coalesced into this one
  im = [[editor rootInsertionModel]
    insertInstanceFromLibrary:DTPatchConvertToLibraryInstance(self.patchLibrary, DTRectangle(4000))
                   mainLookup:editor.modelController.mainLookup];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");

  [editor.undoManager endUndoGroupingWithIdentifier:@"TestRunloop"];

  // We got an update for the insertion
  XCTAssertEqual(editor.modelController.composition, _modelObserver.lastComposition);

  XCTAssertNotNil([editor.modelController.composition.root findPatchWithIdentifier:3000],
                  @"The layer patch should have been inserted");
  XCTAssertNotNil([editor.modelController.composition.root findPatchWithIdentifier:4000],
                  @"The layer patch should have been inserted");

  [_modelObserver reset];
  [editor.undoManager undo];

  // Both layer patches were removed with the one undo
  XCTAssertNil([editor.modelController.composition.root findPatchWithIdentifier:3000],
               @"The layer patch should have been deleted");
  XCTAssertNil([editor.modelController.composition.root findPatchWithIdentifier:4000],
               @"The layer patch should have been deleted");

  XCTAssertFalse(editor.undoManager.canUndo, @"No more undo left");

  [editor.undoManager redo];

  // Redo brought back both patches
  XCTAssertNotNil([editor.modelController.composition.root findPatchWithIdentifier:3000],
                  @"The layer patch should have been brought back");
  XCTAssertNotNil([editor.modelController.composition.root findPatchWithIdentifier:4000],
                  @"The layer patch should have been brought back");
}

- (void)test_whenDeletingADocumentComponent_itUnbundlesTheInstances
{
  DTComposition c = DTComposition(1).child(DTScreen(2000) // Selection
                                             .child(DTRectangle(1000))
                                             .child(DTRectangle(1001))
                                             .child(DTRectangle(1002)));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  DEEditor *editor = testEditor.editor;

  /********** Create the component ****************/

  [editor setFocus:[DEEditorFocus layerPatch:1001]];

  DEInsertionModel *im = [editor rootInsertionModel];
  DEPortBindingsState *bindingsState = testEditor.bindingsState
    ?: [DEPortBindingsState testBindingsStateInComposition:testEditor.modelController.composition];

  DEEditorConnectionManager *manager =
    [[DEEditorConnectionManager alloc] initWithPortValuesManager:editor.modelController.portValuesManager];

  im = [im createComponentWithName:@"Test Component"
               withSelectedPatches:editor.focus.selectedPatches
                        portValues:editor.modelController.portValuesManager.staticPortValues
                            device:editor.modelController.device
                      patchLibrary:testEditor.patchLibrary
                 connectionManager:manager
                      bindingState:bindingsState
                 rendererInspector:testEditor.rendererInspector
                        mainLookup:editor.modelController.mainLookup
                      patchLayouts:nil
          patchPrototypeNameLookup:editor.modelController.prototypeNameLookup];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");

  // We got an update for the insertion
  XCTAssertEqual(editor.modelController.composition, _modelObserver.lastComposition);
  XCTAssertNotNil(_modelObserver.lastDiff);
  DEPatchGraphDiff *rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  DERoot *newRoot = editor.modelController.composition.root;
  DEIdentifier firstComponentId = editor.focus.selectedPatch;
  DEPatchInstance *firstComponentInstance = [newRoot findPatchWithIdentifier:firstComponentId];
  NSString *componentPrototype = firstComponentInstance.prototype;
  XCTAssertNotNil(firstComponentInstance);
  XCTAssertTrue([rootDiff.insertedPatchInstances containsObject:firstComponentInstance]);

  NSArray<DELayerHierarchyEdit *> *expectedEditScript = @[
    [DELayerHierarchyEdit insertWithNode:[[DELayer alloc] initWithIdentifier:firstComponentId
                                                                   sublayers:@[]
                                                                maskedLayers:@[]]
                              intoParent:2000
                                 atIndex:1
                        intoMaskedLayers:NO],
    [DELayerHierarchyEdit deleteWithNode:1001 fromParent:2000 fromIndex:2 fromMaskedLayers:NO]
  ];
  XCTAssertEqualObjects(expectedEditScript, [_modelObserver.lastDiff layerHierarchyEditScriptFor:newRoot.identifier]);
  XCTAssertNil([_modelObserver.lastDiff layerHierarchyEditScriptFor:firstComponentId]);

  [_modelObserver reset];

  XCTAssertEqual(editor.undoManager.groupingLevel, 0, @"An undo group was left open");

  /********** Insert a second instance ****************/

  DEComponentAndValues *mainComponent =
    [editor.modelController documentComponentAndValuesForPrototype:firstComponentInstance.prototype];
  XCTAssertNotNil(mainComponent);

  DEComponentInstance *secondInstanceToInsert = [mainComponent newInstanceWithIdentifier:DEIdentifierCreate()];
  DEIdentifier secondComponentId = secondInstanceToInsert.identifier;
  im = [editor rootInsertionModel];
  im = [im insertionModelWithPatch:[im.patch modelByAddingPatch:secondInstanceToInsert
                                                       toParent:nil
                                                selectedPatches:editor.focus.selectedPatches
                                                 mutationSource:DEMutationSourceCanvasDrawing
                                                     mainLookup:editor.modelController.mainLookup]];
  im = [im addValues:[mainComponent staticValuesForInstance:secondComponentId]];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");

  rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  newRoot = editor.modelController.composition.root;
  DEPatchInstance *secondComponent = [newRoot findPatchWithIdentifier:secondComponentId];
  XCTAssertNotNil(secondComponent);
  XCTAssertTrue([rootDiff.insertedPatchInstances containsObject:secondComponent]);
  expectedEditScript = @[ [DELayerHierarchyEdit insertWithNode:[[DELayer alloc] initWithIdentifier:secondComponentId
                                                                                         sublayers:@[]
                                                                                      maskedLayers:@[]]
                                                    intoParent:2000
                                                       atIndex:2
                                              intoMaskedLayers:NO] ];
  XCTAssertEqualObjects(expectedEditScript, [_modelObserver.lastDiff layerHierarchyEditScriptFor:newRoot.identifier]);

  [_modelObserver reset];
  // Now we have two instances of the same Component. Let's update one

  DEPatchInstance *firstInstance = [newRoot findPatchWithIdentifier:firstComponentId];
  DEPatchInstance *secondInstance = [newRoot findPatchWithIdentifier:secondComponentId];
  DEIdentifier mainInnerGroupID = mainComponent.component.layerHierarchy.root.sublayers.firstObject.identifier;
  DEIdentifier firstInstanceInnerGroupId =
    DIdentifierComponentMapToInstance(firstInstance.identifier, mainComponent.identifier, mainInnerGroupID);
  DEIdentifier secondInstanceInnerGroupId =
    DIdentifierComponentMapToInstance(secondInstance.identifier, mainComponent.identifier, mainInnerGroupID);

  /********** Delete the main component ****************/

  im = [DEInsertionModel modelWithPatch:mainComponent.component];
  im = [im insertionModelWithDeletedComponents:[NSSet setWithObject:componentPrototype] focus:[DEEditorFocus layers]];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");

  newRoot = editor.modelController.composition.root;
  DEPatchInstance *firstComponentUpdated = [newRoot findPatchWithIdentifier:firstComponentId];
  DEPatchInstance *secondComponentUpdated = [newRoot findPatchWithIdentifier:secondComponentId];

  XCTAssertNil(firstComponentUpdated);
  XCTAssertNil(secondComponentUpdated);

  // Make sure no instances exist anywhere anymore.
  [editor.modelController.composition
    traverseAllInstances:DETraverseContainerAll
           traverseBlock:^(
             DEPatchContainer *_Nonnull container, DEPatchInstance *_Nonnull instance, DEContainerType containerType) {
             XCTAssertNotEqual(
               componentPrototype, instance.prototype, @"Instance of component still exists in composition.");
           }];

  DELayer *firstComponentInnerGroup = [newRoot.layerHierarchy find:firstInstanceInnerGroupId];
  DELayer *secondComponentInnerGroup = [newRoot.layerHierarchy find:secondInstanceInnerGroupId];

  DTComposition d =
    DTComposition(1).child(DTScreen(2000)
                             .child(DTRectangle(1000))
                             .child(DTGroup(secondComponentInnerGroup.identifier)
                                      .child(DTRectangle(secondComponentInnerGroup.sublayers.firstObject.identifier)))
                             .child(DTGroup(firstComponentInnerGroup.identifier)
                                      .child(DTRectangle(firstComponentInnerGroup.sublayers.firstObject.identifier)))
                             .child(DTRectangle(1002)));

  XCTAssertTrue(d.equalsComposition(editor.modelController.composition, editor.modelController.portValues));
  XCTAssertEqualObjects(@{}, editor.modelController.composition.legacyDocumentComponents);

  [_modelObserver reset];

  /********** Undo the deletion ****************/

  [editor.undoManager undo];

  newRoot = editor.modelController.composition.root;
  firstComponentUpdated = [newRoot findPatchWithIdentifier:firstComponentId];
  secondComponentUpdated = [newRoot findPatchWithIdentifier:secondComponentId];
  XCTAssertNotNil(firstComponentUpdated);
  XCTAssertNotNil(secondComponentUpdated);

  XCTAssertEqualObjects(@{componentPrototype : mainComponent.component},
                        editor.modelController.composition.legacyDocumentComponents);

  [_modelObserver reset];
}

- (void)test_whenInsertingAConflictingDocumentComponent_itUnlinksTheIncomingDocumentComponent
{
  id preferences = OCMClassMock([DEPreferences class]);
  OCMStub([preferences promptOnComponentConflict]).andReturn(YES);

  DTComposition c = DTComposition(1).child(DTScreen(2000)
                                             .child(DTRectangle(1000))
                                             .child(DTRectangle(1001)) // Selection
                                             .child(DTRectangle(1002)));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  DEEditor *editor = testEditor.editor;
  DEModelController *modelController = editor.modelController;
  [editor setFocus:[DEEditorFocus layerPatch:1001]];

  DEInsertionModel *im = [editor rootInsertionModel];
  DEPortBindingsState *bindingsState = testEditor.bindingsState
    ?: [DEPortBindingsState testBindingsStateInComposition:testEditor.modelController.composition];

  DEEditorConnectionManager *manager =
    [[DEEditorConnectionManager alloc] initWithPortValuesManager:editor.modelController.portValuesManager];

  im = [im createComponentWithName:@"Test Component"
               withSelectedPatches:editor.focus.selectedPatches
                        portValues:modelController.portValuesManager.staticPortValues
                            device:modelController.device
                      patchLibrary:testEditor.patchLibrary
                 connectionManager:manager
                      bindingState:bindingsState
                 rendererInspector:testEditor.rendererInspector
                        mainLookup:editor.modelController.mainLookup
                      patchLayouts:nil
          patchPrototypeNameLookup:editor.modelController.prototypeNameLookup];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");
  DEPatchGraphDiff *rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  XCTAssertEqual(1, rootDiff.insertedPatchInstances.count);
  DEPatchInstance *originalComponentInstance = rootDiff.insertedPatchInstances.anyObject;

  [_modelObserver reset];

  /* Inserting the same document component twice (they are strictly isEqual:) is not an error. It gets ignored */

  NSString *documentComponentPrototype = modelController.composition.documentComponents.anyObject.prototype;
  DEComponentAndValues *originalDocumentComponent =
    [modelController documentComponentAndValuesForPrototype:documentComponentPrototype];
  im = [editor rootInsertionModel];
  im = [im addDocumentComponentMain:originalDocumentComponent];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Inserting the same document component twice does not error, just gets ignored");
  XCTAssertEqual(1, modelController.composition.documentComponents.count);

  [_modelObserver reset];

  /* Inserting a conflicting document component (same prototype but is not isEqual:), with the default behavior presents a recoverable error */

  originalDocumentComponent = [modelController documentComponentAndValuesForPrototype:documentComponentPrototype];
  DIdentifierDictionary<DEValue *> *updatedStaticValues =
    [originalDocumentComponent.staticValues copyWithObject:[DEValue valueWithBool:true] forIdentifier:12345];
  DEComponentAndValues *updatedComponent =
    [[DEComponentAndValues alloc] initWithMain:originalDocumentComponent.component
                                  staticValues:updatedStaticValues
                                     resources:originalDocumentComponent.resources];
  im = [editor rootInsertionModel];
  im = [im addDocumentComponentMain:updatedComponent];

  [testEditor recoverNextErrorBySelectingOption:CancelOption];
  error = nil;
  XCTAssertFalse([editor insertInsertionModel:im priorityRenderer:nil error:&error]);
  XCTAssertNotNil(error);
  XCTAssertEqual(NSUserCancelledError, error.code);
  XCTAssertEqualObjects(NSCocoaErrorDomain, error.domain);
  XCTAssertEqual(1, modelController.composition.documentComponents.count);
  XCTAssertEqualObjects(originalDocumentComponent,
                        [modelController documentComponentAndValuesForPrototype:documentComponentPrototype]);
  XCTAssertNil(_modelObserver.lastDiff, @"When the insertion model fails no diff is produced");

  [_modelObserver reset];

  /*
     With unlink behavior it takes the incoming component by unlinking it
     We need to upgrade all the instances of the conflicting component to the new unlinked main
     but most crucially, the exsiting instances of the existing main should remain pointing to the old main
   */

  im = [editor rootInsertionModel];
  im = [im addDocumentComponentMain:updatedComponent];
  DEComponentInstance *divergingInstanceToInsert = [updatedComponent newInstanceWithIdentifier:DEIdentifierCreate()];
  DEIdentifier divergingInstanceId = divergingInstanceToInsert.identifier;
  im = [im insertionModelWithPatch:[im.patch modelByAddingPatch:divergingInstanceToInsert
                                                       toParent:nil
                                                selectedPatches:editor.focus.selectedPatches
                                                 mutationSource:DEMutationSourceCanvasDrawing
                                                     mainLookup:editor.modelController.mainLookup]];
  im = [im addValues:[updatedComponent staticValuesForInstance:divergingInstanceId]];
  im = [im
    insertionModelWithComponentConflictBehavior:DEComponentConflictBehaviorUnlinkIncomingAndAddAsNewDocumentComponent];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil]);
  XCTAssertEqual(2, modelController.composition.documentComponents.count);
  XCTAssertEqualObjects(originalDocumentComponent,
                        [modelController documentComponentAndValuesForPrototype:documentComponentPrototype]);

  XCTAssertEqual(1, _modelObserver.lastDiff.insertedComponents.count);
  XCTAssertEqual(0, _modelObserver.lastDiff.updatedComponents.count);
  XCTAssertEqual(0, _modelObserver.lastDiff.deletedComponents.count);

  NSString *newUnlinkedComponentPrototype = _modelObserver.lastDiff.insertedComponents.allValues.firstObject.prototype;
  DEComponentAndValues *newUnlinkedComponent =
    [modelController documentComponentAndValuesForPrototype:newUnlinkedComponentPrototype];
  XCTAssertEqualObjects(originalDocumentComponent.prototype,
                        newUnlinkedComponent.component.editorData.unlinkedPrototype,
                        @"The new document component is marked as unlinked from the original one");
  DEPatchInstance *divergingInstance = [modelController.composition.root findPatchWithIdentifier:divergingInstanceId];
  XCTAssertNotNil(divergingInstance);
  XCTAssertEqualObjects(
    newUnlinkedComponentPrototype,
    divergingInstance.prototype,
    @"The inserted instance of the conflicting component has been upgraded to the new unlinked component");

  XCTAssertEqualObjects(originalComponentInstance,
                        [modelController.composition.root findPatchWithIdentifier:originalComponentInstance.identifier],
                        @"The original instance remains untouched");
}

- (void)test_whenInsertingAConflictingNestedDocumentComponent_itUnlinksAllTheAffectedIncomingDocumentComponents
{
  id preferences = OCMClassMock([DEPreferences class]);
  OCMStub([preferences promptOnComponentConflict]).andReturn(YES);

  DTComposition c =
    DTComposition(751215)
      .mainComponent(DTBasicLayerComponent("Pig Nose", 104857, 106173)
                       .sublayer(DTRectangle(140039).size(DTSize(20.00, 20.00)))
                       .sublayer(DTRectangle(155865).size(DTSize(20.00, 20.00))))
      .mainComponent(
        DTBasicLayerComponent("Pig Head", 109438, 109674).sublayer(DTLayerComponentInstance("Pig Nose", 961977)))
      .child(DTScreen(868573).child(DTLayerComponentInstance("Pig Head", 164000)));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  DEEditor *editor = testEditor.editor;
  DEModelController *modelController = editor.modelController;

  DEPatchInstance *originalInstance = [modelController.composition.root findPatchWithIdentifier:164000];

  NSString *originalPigNosePrototype = [modelController.composition documentComponentWithID:104857].prototype;
  DEComponentAndValues *originalPigNose =
    [modelController documentComponentAndValuesForPrototype:originalPigNosePrototype];

  NSString *originalPigHeadPrototype = [modelController.composition documentComponentWithID:109438].prototype;
  DEComponentAndValues *originalPigHead =
    [modelController documentComponentAndValuesForPrototype:originalPigHeadPrototype];

  DIdentifierDictionary<DEValue *> *updatedStaticValues =
    [originalPigNose.staticValues copyWithObject:[DEValue valueWithBool:true] forIdentifier:12345];
  DEComponentAndValues *updatedPigNose = [[DEComponentAndValues alloc] initWithMain:originalPigNose.component
                                                                       staticValues:updatedStaticValues
                                                                          resources:originalPigNose.resources];

  /*
   Inserting a conflicting NESTED document component (same prototype but is not isEqual:)
   With unlink behavior it takes the incoming component by unlinking it
   We need to upgrade all the instances of the conflicting component to the new unlinked main
   but most crucially, the exsiting instances of the existing main should remain pointing to the old main


   Because the conflict in cause by a nested component we need to:
   - Unlink the conflicting nested component
   - Upgrade all instances of it to the new main, including the ones inside outer component Pig Head
   - This modifies the Pig Head main, which causes a conflict.

   At that point we need to repeat the process with the Pig Head component.
   */

  DEInsertionModel *im = [editor rootInsertionModel];
  im = [im addDocumentComponentMain:originalPigHead]; // The outer component is not modified
  im = [im addDocumentComponentMain:updatedPigNose]; // The nested component has been modified
  // We insert an instance of the outer component
  DEComponentInstance *divergingInstanceToInsert = [originalPigHead newInstanceWithIdentifier:DEIdentifierCreate()];
  DEIdentifier divergingInstanceId = divergingInstanceToInsert.identifier;
  im = [im insertionModelWithPatch:[im.patch modelByAddingPatch:divergingInstanceToInsert
                                                       toParent:nil
                                                selectedPatches:editor.focus.selectedPatches
                                                 mutationSource:DEMutationSourceCanvasDrawing
                                                     mainLookup:editor.modelController.mainLookup]];
  im = [im addValues:[originalPigHead staticValuesForInstance:divergingInstanceId]];
  im = [im addValues:[updatedPigNose staticValuesForInstance:divergingInstanceId]];
  im = [im
    insertionModelWithComponentConflictBehavior:DEComponentConflictBehaviorUnlinkIncomingAndAddAsNewDocumentComponent];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil]);
  XCTAssertEqual(4, modelController.composition.documentComponents.count);
  XCTAssertEqualObjects(originalPigNose,
                        [modelController documentComponentAndValuesForPrototype:originalPigNosePrototype]);
  XCTAssertEqualObjects(originalPigHead,
                        [modelController documentComponentAndValuesForPrototype:originalPigHeadPrototype]);

  XCTAssertEqual(2, _modelObserver.lastDiff.insertedComponents.count);
  XCTAssertEqual(0, _modelObserver.lastDiff.updatedComponents.count);
  XCTAssertEqual(0, _modelObserver.lastDiff.deletedComponents.count);

  NSString *unlinkedPigNosePrototype =
    [_modelObserver.lastDiff.insertedComponents.allValues de_firstObjectPassingTest:^BOOL(
                                                            DEComponent *component, NSUInteger idx, BOOL *stop) {
      return [originalPigNose.prototype isEqual:component.editorData.unlinkedPrototype];
    }].prototype;
  NSString *unlinkedPigHeadPrototype =
    [_modelObserver.lastDiff.insertedComponents.allValues de_firstObjectPassingTest:^BOOL(
                                                            DEComponent *component, NSUInteger idx, BOOL *stop) {
      return [originalPigHead.prototype isEqual:component.editorData.unlinkedPrototype];
    }].prototype;
  DEComponentAndValues *newUnlinkedPigNose =
    [modelController documentComponentAndValuesForPrototype:unlinkedPigNosePrototype];
  DEComponentAndValues *newUnlinkedPigHead =
    [modelController documentComponentAndValuesForPrototype:unlinkedPigHeadPrototype];
  XCTAssertNotNil(newUnlinkedPigNose);
  XCTAssertNotNil(newUnlinkedPigHead);

  DEPatchInstance *divergingInstance = [modelController.composition.root findPatchWithIdentifier:divergingInstanceId];
  XCTAssertNotNil(divergingInstance);
  XCTAssertEqualObjects(
    unlinkedPigHeadPrototype,
    divergingInstance.prototype,
    @"The inserted instance of the conflicting component has been upgraded to the new unlinked component");

  XCTAssertEqualObjects(originalInstance,
                        [modelController.composition.root findPatchWithIdentifier:164000],
                        @"The original instance remains untouched");

  DEPatchInstance *upgradePigNoseInstanceInsidePigHead = [newUnlinkedPigHead.component.patchGraph.patches
    de_firstObjectPassingTest:^BOOL(DEPatchInstance *instance, NSUInteger idx, BOOL *stop) {
      return [instance.prototype isEqualToString:newUnlinkedPigNose.prototype];
    }];
  XCTAssertNotNil(upgradePigNoseInstanceInsidePigHead);

  XCTAssertEqualObjects(originalInstance,
                        [modelController.composition.root findPatchWithIdentifier:originalInstance.identifier],
                        @"The original instance remains untouched");
}

- (void)test_whenInsertingAConflictingDocumentComponent_itDiscardsTheIncomingDocumentComponent
{
  id preferences = OCMClassMock([DEPreferences class]);
  OCMStub([preferences promptOnComponentConflict]).andReturn(YES);

  DTComposition c = DTComposition(1).child(DTScreen(2000)
                                             .child(DTRectangle(1000))
                                             .child(DTRectangle(1001)) // Selection
                                             .child(DTRectangle(1002)));

  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  DEEditor *editor = testEditor.editor;
  DEModelController *modelController = editor.modelController;
  [editor setFocus:[DEEditorFocus layerPatch:1001]];

  DEInsertionModel *im = [editor rootInsertionModel];

  DEEditorConnectionManager *manager =
    [[DEEditorConnectionManager alloc] initWithPortValuesManager:editor.modelController.portValuesManager];

  im = [im createComponentWithName:@"Test Component"
               withSelectedPatches:editor.focus.selectedPatches
                        portValues:modelController.portValuesManager.staticPortValues
                            device:modelController.device
                      patchLibrary:testEditor.patchLibrary
                 connectionManager:manager
                      bindingState:testEditor.bindingsState
                 rendererInspector:testEditor.rendererInspector
                        mainLookup:editor.modelController.mainLookup
                      patchLayouts:nil
          patchPrototypeNameLookup:editor.modelController.prototypeNameLookup];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil],
            @"Insertion model failed if it returned false");
  DEPatchGraphDiff *rootDiff = [_modelObserver.lastDiff diffForRoot].patchGraphDiff;
  XCTAssertNotNil(rootDiff);
  XCTAssertEqual(1, rootDiff.insertedPatchInstances.count);
  DEPatchInstance *originalComponentInstance = rootDiff.insertedPatchInstances.anyObject;

  [_modelObserver reset];

  NSString *documentComponentPrototype = modelController.composition.documentComponents.anyObject.prototype;
  DEComponentAndValues *originalDocumentComponent =
    [modelController documentComponentAndValuesForPrototype:documentComponentPrototype];

  /* Inserting a conflicting document component (same prototype but is not isEqual:), with the default behavior presents a recoverable error */

  DIdentifierDictionary<DEValue *> *updatedStaticValues =
    [originalDocumentComponent.staticValues copyWithObject:[DEValue valueWithBool:true] forIdentifier:12345];
  // We add a new input to the diverging main
  DEPortModel *newInput = [[DEPortModel alloc] initWithName:@"New Input"
                                                 identifier:DEIdentifierCreate()
                                                        tag:666
                                                   typeInfo:[DETypeInfo typeInfoWithType:DEValueType::FLOAT
                                                                                 subtype:{DEValueSubtypeFloat::Generic}]
                                               defaultValue:[DEValue valueWithFloat:2.2]
                                                 editorData:[DEPortEditorData defaultEditorData]
                                               loopBehavior:DEPortLoopBehavior::Default
                                              virtualPortID:DEIdentifierInvalid];
  DEComponent *updatedMain = [originalDocumentComponent.component modelByAddingComponentPort:newInput
                                                                                  atPosition:CGPointZero
                                                                                     isInput:YES
                                                                      componentPublishedPort:nil
                                                                      publishedSplitterPatch:nil];

  DEComponentAndValues *updatedComponent =
    [[DEComponentAndValues alloc] initWithMain:updatedMain
                                  staticValues:updatedStaticValues
                                     resources:originalDocumentComponent.resources];

  /* With discard incoming behavior it discards the incoming component and upgrades instances new instances to the original component */

  im = [editor rootInsertionModel];
  im = [im addDocumentComponentMain:updatedComponent];
  DEComponentInstance *divergingInstanceToInsert = [updatedComponent newInstanceWithIdentifier:DEIdentifierCreate()];
  DEIdentifier divergingInstanceId = divergingInstanceToInsert.identifier;
  im = [im insertionModelWithPatch:[im.patch modelByAddingPatch:divergingInstanceToInsert
                                                       toParent:nil
                                                selectedPatches:editor.focus.selectedPatches
                                                 mutationSource:DEMutationSourceCanvasDrawing
                                                     mainLookup:editor.modelController.mainLookup]];
  im = [im addValues:[updatedComponent staticValuesForInstance:divergingInstanceId]];
  DEIdentifier newInputIdInDiveringInstance = DEIdentifierMapForCopyingMainComponentToInstance(
    divergingInstanceId, updatedComponent.identifier)(newInput.identifier);
  // We set a static value in the new input of the diverging instance
  im = [im addValues:@{@(newInputIdInDiveringInstance) : [DEValue valueWithFloat:3.3]}];
  im = [im insertionModelWithComponentConflictBehavior:
             DEComponentConflictBehaviorDiscardIncomingAndUpgradeInstancesToComponentAlreadyInComposition];

  XCTAssert([editor insertInsertionModel:im priorityRenderer:nil error:nil]);
  XCTAssertEqual(1, modelController.composition.documentComponents.count);
  XCTAssertEqualObjects(originalDocumentComponent,
                        [modelController documentComponentAndValuesForPrototype:documentComponentPrototype]);

  XCTAssertEqual(0, _modelObserver.lastDiff.insertedComponents.count);
  XCTAssertEqual(0, _modelObserver.lastDiff.updatedComponents.count);
  XCTAssertEqual(0, _modelObserver.lastDiff.deletedComponents.count);

  DEComponentInstance *divergingInstance =
    [modelController.composition.root findPatchWithIdentifier:divergingInstanceId];
  XCTAssertNotNil(divergingInstance);
  XCTAssertEqualObjects([originalDocumentComponent newInstanceWithIdentifier:divergingInstanceId],
                        divergingInstance,
                        @"The diverging instance should be equal to the original component, not the updated one");

  XCTAssertEqualObjects(
    originalDocumentComponent.prototype,
    divergingInstance.prototype,
    @"The inserted instance of the conflicting component has been upgraded to the existing document component");
  XCTAssertEqualObjects(originalComponentInstance,
                        [modelController.composition.root findPatchWithIdentifier:originalComponentInstance.identifier],
                        @"The original instance remains untouched");
}

- (void)test_updatingJavaScriptResourcePreservesSelectedVariantTypeWhenStillSupported
{
  DTComposition composition = DTComposition();
  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:composition
                                                            settings:_settings
                                                                test:self
                                                               error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  NSString *originalScript = @
  "var patch = new Patch();\n"
                              "patch.inputs = [new PatchInput('Input', types.VARIANT)];\n"
                              "patch.outputs = [new PatchOutput('Output', types.VARIANT)];\n"
                              "patch.variants = [types.STRING, types.NUMBER];\n"
                              "return patch;";
  NSURL *originalURL = [self _temporaryJavaScriptFileURLWithName:@"js-variance-preserve-original"
                                                        contents:originalScript];
  DEValue *resourceValue = nil;
  DEResourceInfo *resourceInfo = [self _uploadedScriptResourceForEditor:testEditor
                                                                fileURL:originalURL
                                                                  value:&resourceValue];

  NSString *scriptError = nil;
  XCTAssertNotNil([self _insertJavaScriptPatchInEditor:testEditor
                                                script:originalScript
                                         resourceValue:resourceValue
                                                 error:&scriptError]);
  XCTAssertNil(scriptError);

  DEPatchInstance *currentPatch = [self _firstJavaScriptPatchInEditor:testEditor];
  XCTAssertNotNil(currentPatch);
  XCTAssertEqual(currentPatch.javaScriptSelectedVariantTypeInfo.type, DEValueType::STRING);

  DEPatchInstance *numberPatch = [currentPatch modelWithPortsFromScript:originalScript
                                                      preferredTypeInfo:[DETypeInfo typeInfoWithType:DEValueType::FLOAT]
                                                                  error:&scriptError];
  XCTAssertNotNil(numberPatch);
  XCTAssertNil(scriptError);

  DEInsertionModel *updateModel = [testEditor.editor rootInsertionModel];
  updateModel = [updateModel insertionModelWithPatch:[updateModel.patch modelWithUpdate:numberPatch]];
  XCTAssertTrue([testEditor.editor insertInsertionModel:updateModel priorityRenderer:nil error:nil]);

  currentPatch = [self _firstJavaScriptPatchInEditor:testEditor];
  XCTAssertNotNil(currentPatch);
  XCTAssertEqual(currentPatch.javaScriptSelectedVariantTypeInfo.type, DEValueType::FLOAT);

  NSString *updatedScript = @
  "var patch = new Patch();\n"
                             "patch.inputs = [new PatchInput('Input', types.VARIANT)];\n"
                             "patch.outputs = [new PatchOutput('Output', types.VARIANT)];\n"
                             "patch.variants = [types.NUMBER, types.STRING, types.POSITION];\n"
                             "return patch;";
  NSURL *updatedURL = [self _temporaryJavaScriptFileURLWithName:@"js-variance-preserve-updated" contents:updatedScript];

  _modelObserver.compositionUpdateExpectation = [self expectationWithDescription:@"Wait for JS patch update"];
  [testEditor.modelController.resourceManager updateScript:resourceInfo toResourceAtURL:updatedURL];
  [self waitForExpectations:@[ _modelObserver.compositionUpdateExpectation ] timeout:5.0];

  currentPatch = [self _firstJavaScriptPatchInEditor:testEditor];
  XCTAssertNotNil(currentPatch);
  XCTAssertEqual(currentPatch.identifier, numberPatch.identifier);
  XCTAssertEqual(currentPatch.javaScriptSelectedVariantTypeInfo.type, DEValueType::FLOAT);
  XCTAssertTrue(currentPatch.inputs[1].editorData.isVariant);
  XCTAssertTrue(currentPatch.outputs.firstObject.editorData.isVariant);
}

- (void)test_updatingJavaScriptResourceFallsBackWhenSelectedVariantTypeIsRemoved
{
  DTComposition composition = DTComposition();
  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:composition
                                                            settings:_settings
                                                                test:self
                                                               error:&error];
  XCTAssertNil(error, @"error %@", error.description);

  NSString *originalScript = @
  "var patch = new Patch();\n"
                              "patch.inputs = [new PatchInput('Input', types.VARIANT)];\n"
                              "patch.outputs = [new PatchOutput('Output', types.VARIANT)];\n"
                              "patch.variants = [types.STRING, types.NUMBER];\n"
                              "return patch;";
  NSURL *originalURL = [self _temporaryJavaScriptFileURLWithName:@"js-variance-fallback-original"
                                                        contents:originalScript];
  DEValue *resourceValue = nil;
  DEResourceInfo *resourceInfo = [self _uploadedScriptResourceForEditor:testEditor
                                                                fileURL:originalURL
                                                                  value:&resourceValue];

  NSString *scriptError = nil;
  XCTAssertNotNil([self _insertJavaScriptPatchInEditor:testEditor
                                                script:originalScript
                                         resourceValue:resourceValue
                                                 error:&scriptError]);
  XCTAssertNil(scriptError);

  DEPatchInstance *currentPatch = [self _firstJavaScriptPatchInEditor:testEditor];
  XCTAssertNotNil(currentPatch);

  DEPatchInstance *numberPatch = [currentPatch modelWithPortsFromScript:originalScript
                                                      preferredTypeInfo:[DETypeInfo typeInfoWithType:DEValueType::FLOAT]
                                                                  error:&scriptError];
  XCTAssertNotNil(numberPatch);
  XCTAssertNil(scriptError);

  DEInsertionModel *updateModel = [testEditor.editor rootInsertionModel];
  updateModel = [updateModel insertionModelWithPatch:[updateModel.patch modelWithUpdate:numberPatch]];
  XCTAssertTrue([testEditor.editor insertInsertionModel:updateModel priorityRenderer:nil error:nil]);

  NSString *updatedScript = @
  "var patch = new Patch();\n"
                             "patch.inputs = [new PatchInput('Input', types.VARIANT)];\n"
                             "patch.outputs = [new PatchOutput('Output', types.VARIANT)];\n"
                             "patch.variants = [types.STRING];\n"
                             "return patch;";
  NSURL *updatedURL = [self _temporaryJavaScriptFileURLWithName:@"js-variance-fallback-updated" contents:updatedScript];

  _modelObserver.compositionUpdateExpectation = [self expectationWithDescription:@"Wait for JS patch fallback update"];
  [testEditor.modelController.resourceManager updateScript:resourceInfo toResourceAtURL:updatedURL];
  [self waitForExpectations:@[ _modelObserver.compositionUpdateExpectation ] timeout:5.0];

  currentPatch = [self _firstJavaScriptPatchInEditor:testEditor];
  XCTAssertNotNil(currentPatch);
  XCTAssertEqual(currentPatch.identifier, numberPatch.identifier);
  XCTAssertEqual(currentPatch.javaScriptSelectedVariantTypeInfo.type, DEValueType::STRING);
  XCTAssertEqual(currentPatch.inputs[1].typeInfo.type, DEValueType::STRING);
  XCTAssertEqual(currentPatch.outputs.firstObject.typeInfo.type, DEValueType::STRING);
}

/*
 - [x] insert updates root and notifies
 - [x] undo, once
 - [ ] undo several times
 - [x] undo past the stack depth does nothing
 - [x] redo, once
 - [x] undo several times
 - [x] redo past the stack does nothing
 - [x] no undo with registerUndo = NO
 - [ ] mix of insertions with different registerUndo then undo/redo
 - [x] propagates local component updates (both patches and values)
 - [x] inserts local component instances with correct identifier mapping scheme
 - [ ] shifts to using the root if IM.patch is not root
 - [x] deleting main components

 - [ ] sets values and notifies
 - [ ] deletes unneeded values (both from toRemove and from removed ports)

 - [ ] uploads resources
 - [ ] lays out patches
 - [ ] updates focus and notifies
 - [ ] updates canvasState and notifies

 - [ ] rejects no-ops
 - [ ] fails if there are duplicate ids
 - [ ] steps the engine if priority render
 - [ ] updates the composition in the engiune
 - [ ] updates resources in the engine

 - [ ] when the engine steps, it gets notified and propagates
 */

#pragma mark - Focus

- (void)test_changingFocus_notifiesObserversWithFocusAndOldFocus
{
  DTComposition c = DTComposition();
  NSError *error = nil;
  DETestEditor *testEditor = [DETestEditor editorFromTestComposition:c settings:_settings test:self error:&error];
  XCTAssertNil(error, @"error %@", error.description);
  DEEditor *editor = testEditor.editor;

  // Set the initial focus and confirm observer gets called.
  DEEditorFocus *initialFocus = [DEEditorFocus graph];
  editor.focus = initialFocus;
  XCTAssertEqual(_modelObserver.focus, initialFocus);
  XCTAssertNil(_modelObserver.oldFocus);

  // Change the focus and confirm the observer gets called with new and old focus.
  DEEditorFocus *updatedFocus = [DEEditorFocus layers];
  editor.focus = updatedFocus;
  XCTAssertEqual(_modelObserver.focus, updatedFocus);
  XCTAssertEqual(_modelObserver.oldFocus, initialFocus);
}

@end
