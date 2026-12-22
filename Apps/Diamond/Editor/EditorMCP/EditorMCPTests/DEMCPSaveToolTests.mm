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

#import <Common/DDocument.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEDocumentRegistry.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEEditor.h>
#import <EditorMCP/DEMCPEditTool.h>
#import <EditorMCP/DEMCPReadTool.h>
#import <EditorMCP/DEMCPSaveTool.h>
#import <EditorTestInfra/DETestEditor.h>
#import <EditorTestInfra/DTComposition.h>
#import <MCPServer/DEMCPTool.h>
#import <MCPServer/DEMCPToolResult.h>
#import <Model/DECompactIdentifierRegistry.h>
#import <Model/DEComposition.h>
#import <Utils/DESafeAccess.h>

using namespace diamond::engine;

NS_ASSUME_NONNULL_BEGIN

@interface DEMCPSaveTrackingDocument : DEDocument
@property (atomic, copy, nullable) NSURL *expectedDestination;
@property (atomic) BOOL sawActiveSave;
@end

@implementation DEMCPSaveTrackingDocument

- (BOOL)writeToURL:(NSURL *)url
               ofType:(NSString *)typeName
     forSaveOperation:(NSSaveOperationType)saveOperation
  originalContentsURL:(nullable NSURL *)originalContentsURL
                error:(NSError **)error
{
  if (NSURL *const destination = self.expectedDestination) {
    self.sawActiveSave = self.isSaving && [self isSavingToURL:destination];
  }
  return [super writeToURL:url
                    ofType:typeName
          forSaveOperation:saveOperation
       originalContentsURL:originalContentsURL
                     error:error];
}

@end

@interface DEMCPSaveToolTests : XCTestCase
@end

@implementation DEMCPSaveToolTests {
  DETestEditor *_testEditor;
  DEMCPSaveTrackingDocument *_document;
  DEEditor *_editor;
  DEDocumentController *_documentController;
  NSString *_session;
  NSURL *_directory;
}

- (void)setUp
{
  [super setUp];
  _directory = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]
                          isDirectory:YES];
  XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtURL:_directory
                                       withIntermediateDirectories:YES
                                                        attributes:nil
                                                             error:nil]);
  NSError *error = nil;
  _testEditor =
    [DETestEditor editorFromTestComposition:DTComposition(1000).child(DTSplitter(Type::FLOAT, "Speed", 2000))
                                       test:self
                                      error:&error];
  XCTAssertNil(error);
  _documentController = DEDocumentController.sharedDocumentController;
  _document = [[DEMCPSaveTrackingDocument alloc] init];
  _document.fileType = DOrigamiDocumentType;
  [_document.modelController loadFromComposition:_testEditor.editor.modelController.composition
                                       andValues:_testEditor.editor.modelController.portValues];
  _editor = [[DEEditor alloc] initWithModelController:_document.modelController];
  _editor.delegate = DESafeCastToProtocol(_testEditor, DEEditorDelegate);
  _session = [_documentController.documentRegistry registerDocument:_document];
}

- (void)tearDown
{
  [_documentController.documentRegistry unregisterDocument:_document];
  [_document close];
  [NSFileManager.defaultManager removeItemAtURL:_directory error:nil];
  [super tearDown];
}

- (NSDictionary<NSString *, id> *)_call:(id<DEMCPTool>)tool arguments:(NSDictionary<NSString *, id> *)arguments
{
  NSMutableDictionary<NSString *, id> *const answer = [NSMutableDictionary dictionary];
  XCTestExpectation *const answered = [self expectationWithDescription:tool.name];
  [tool resultForArguments:arguments
                completion:^(DEMCPToolResult *result) {
                  [result
                    mapSuccess:^id(id object) {
                      [answer addEntriesFromDictionary:DESafeDictionary(object) ?: @ {}];
                      return @YES;
                    }
                    error:^id(NSString *message) {
                      answer[@"error"] = message;
                      return @NO;
                    }];
                  [answered fulfill];
                }];
  [self waitForExpectations:@[ answered ] timeout:30];
  return answer;
}

- (NSDictionary<NSString *, id> *)_save
{
  return [self _call:[[DEMCPSaveTool alloc] initWithDocumentController:_documentController]
           arguments:@{@"document" : _session}];
}

- (NSArray *)_patchesIn:(NSDictionary<NSString *, id> *)arguments
{
  NSDictionary *const read = [self _call:[[DEMCPReadTool alloc] initWithDocumentController:_documentController]
                               arguments:arguments];
  XCTAssertNil(read[@"error"], @"%@", read);
  return DESafeArray(read[@"patches"]) ?: @[];
}

- (void)test_saveWritesTheDocumentToItsFile
{
  NSURL *const url = [_directory URLByAppendingPathComponent:@"saved.origami" isDirectory:NO];
  _document.expectedDestination = url;
  XCTestExpectation *const saved = [self expectationWithDescription:@"first save"];
  [_document saveToURL:url
                ofType:DOrigamiDocumentType
      forSaveOperation:NSSaveAsOperation
     completionHandler:^(NSError *error) {
       XCTAssertNil(error);
       [saved fulfill];
     }];
  [self waitForExpectations:@[ saved ] timeout:30];
  XCTAssertTrue(_document.sawActiveSave);
  XCTAssertFalse(_document.isSaving);
  XCTAssertFalse([_document isSavingToURL:url]);

  NSString *const speed = [[_document.modelController
    compactIdentifierRegistryForContainer:_document.modelController.composition.root] compactStringForIdentifier:2000];
  XCTestExpectation *const edited = [self expectationWithDescription:@"edit"];
  [DEMCPEditTool editWithArguments:@{
    @"revision" : @(_document.modelController.revision),
    @"operations" : @[ @{@"op" : @"set", @"id" : speed ?: @"", @"inputs" : @ {@"In[0]" : @42}} ],
    @"description" : @"Change speed"
  }
                   modelController:_document.modelController
                        completion:^(NSDictionary<NSString *, id> *result) {
                          XCTAssertNil(result[@"error"], @"%@", result);
                          [edited fulfill];
                        }];
  [self waitForExpectations:@[ edited ] timeout:10];
  NSArray *const edits = [self _patchesIn:@{@"document" : _session}];
  XCTAssertNotEqualObjects([self _patchesIn:@{@"path" : url.path ?: @""}], edits);

  XCTAssertNil([self _save][@"error"]);
  XCTAssertEqualObjects([self _patchesIn:@{@"path" : url.path ?: @""}], edits);
}

- (void)test_aDocumentWithoutAFile_isNotSaved
{
  NSString *const expected =
    [NSString stringWithFormat:@"%@ has no file yet. Nothing was saved; ask the user to save it in Origami first.",
                               _document.displayName];
  XCTAssertEqualObjects([self _save][@"error"], expected);
}

@end

NS_ASSUME_NONNULL_END
