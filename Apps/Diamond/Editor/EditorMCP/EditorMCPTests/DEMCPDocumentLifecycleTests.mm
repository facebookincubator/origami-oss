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

#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorMCP/DEMCPCloseDocumentTool.h>
#import <EditorMCP/DEMCPOpenDocumentTool.h>
#import <MCPServer/DEMCPToolResult.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEMCPLifecycleTestDocument : DEDocument
@property (nonatomic, weak, nullable) DEDocumentController *controller;
@property (nonatomic) BOOL loading;
@property (nonatomic) BOOL saving;
@property (nonatomic) BOOL pretendDraft;
@property (nonatomic) BOOL edited;
@property (nonatomic) BOOL unautosaved;
@property (nonatomic) BOOL refuseClose;
@property (nonatomic) NSUInteger closeCount;
@end

@implementation DEMCPLifecycleTestDocument
- (BOOL)isLoading
{
  return self.loading;
}
- (BOOL)isSaving
{
  return self.saving;
}
- (BOOL)isDraft
{
  return self.pretendDraft;
}
- (BOOL)isDocumentEdited
{
  return self.edited;
}
- (BOOL)hasUnautosavedChanges
{
  return self.unautosaved;
}

- (void)close
{
  ++_closeCount;
  if (!self.refuseClose) {
    [self.controller removeDocument:self];
  }
}
@end

@interface DEMCPDocumentLifecycleTests : XCTestCase
@end

@implementation DEMCPDocumentLifecycleTests {
  DEDocumentController *_controller;
  DEMCPLifecycleTestDocument *_document;
  DEMCPCloseDocumentTool *_closeTool;
  NSString *_identifier;
  NSURL *_fileURL;
}

- (void)setUp
{
  [super setUp];
  _controller = DEDocumentController.sharedDocumentController;
  _fileURL = [NSURL fileURLWithPath:[NSTemporaryDirectory()
                                      stringByAppendingPathComponent:[NSUUID.UUID.UUIDString
                                                                       stringByAppendingPathExtension:@"origami"]]];
  XCTAssertTrue([NSData.data writeToURL:_fileURL atomically:YES]);
  _document = [[DEMCPLifecycleTestDocument alloc] init];
  _document.fileURL = _fileURL;
  _document.controller = _controller;
  [_controller addDocument:_document];
  _identifier = [_controller.documentRegistry sessionIdentifierForDocument:_document];
  XCTAssertNotNil(_identifier);
  _closeTool = [[DEMCPCloseDocumentTool alloc] initWithDocumentController:_controller];
}

- (void)tearDown
{
  if ([_controller.documentRegistry documentForSessionIdentifier:_identifier]) {
    [_controller removeDocument:_document];
  }
  [NSFileManager.defaultManager removeItemAtURL:_fileURL error:nil];
  [super tearDown];
}

- (NSDictionary *)_call:(id<DEMCPTool>)tool arguments:(NSDictionary *)arguments
{
  __block NSDictionary *answer = nil;
  XCTestExpectation *const answered = [self expectationWithDescription:tool.name];
  [tool resultForArguments:arguments
                completion:^(DEMCPToolResult *result) {
                  [result
                    mapSuccess:^id(id object) {
                      answer = object;
                      return @YES;
                    }
                    error:^id(NSString *message) {
                      answer = @ {@"error" : message};
                      return @NO;
                    }];
                  [answered fulfill];
                }];
  [self waitForExpectations:@[ answered ] timeout:5];
  return answer ?: @{};
}

- (NSDictionary *)_closeWithIdentifier:(NSString *)identifier
{
  return [self _call:_closeTool arguments:@{@"document" : identifier}];
}

- (void)test_closeTargetsOnlyTheRequestedDocumentAndInvalidatesItsIdentifier
{
  NSDocument *const other = [NSDocument new];
  [_controller addDocument:other];
  NSString *const otherIdentifier = [_controller.documentRegistry sessionIdentifierForDocument:other];

  XCTAssertNotNil([self _call:_closeTool arguments:@{}][@"error"]);
  XCTAssertNotNil([self _closeWithIdentifier:_fileURL.path][@"error"]);
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier], (@{@"document" : _identifier, @"closed" : @YES}));
  XCTAssertEqual(_document.closeCount, 1u);
  XCTAssertNil([_controller.documentRegistry documentForSessionIdentifier:_identifier]);
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  XCTAssertEqual([_controller.documentRegistry documentForSessionIdentifier:otherIdentifier], other);
  [_controller removeDocument:other];
}

- (void)test_closeRefusesBusyDirtyOrUnsavedDocuments
{
  _document.loading = YES;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  _document.loading = NO;
  _document.saving = YES;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  _document.saving = NO;
  _document.edited = YES;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  _document.edited = NO;
  _document.unautosaved = YES;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  _document.unautosaved = NO;
  _document.pretendDraft = YES;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  _document.pretendDraft = NO;
  XCTAssertTrue([NSFileManager.defaultManager removeItemAtURL:_fileURL error:nil]);
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  _document.fileURL = nil;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  XCTAssertEqual(_document.closeCount, 0u);
  XCTAssertEqual([_controller.documentRegistry documentForSessionIdentifier:_identifier], _document);
}

- (void)test_closeDoesNotReportSuccessIfTheDocumentRemainsOpen
{
  _document.refuseClose = YES;
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  XCTAssertEqual(_document.closeCount, 1u);
  XCTAssertEqual([_controller.documentRegistry documentForSessionIdentifier:_identifier], _document);
}

- (void)test_openRequiresABooleanWhenAddToRecentsIsProvided
{
  DEMCPOpenDocumentTool *const openTool = [[DEMCPOpenDocumentTool alloc] initWithDocumentController:_controller];
  NSDictionary *const badArguments = @{@"path" : _fileURL.path, @"add_to_recents" : @0};
  XCTAssertEqualObjects([self _call:openTool arguments:badArguments][@"error"], @"add_to_recents must be a Boolean.");
  NSString *const originalID = [self _call:openTool
                                 arguments:@{@"path" : _fileURL.path, @"add_to_recents" : @NO}][@"document"];
  XCTAssertEqualObjects(originalID, _identifier);
  XCTAssertFalse(_document.omitsFromRecentDocuments);
}

- (void)test_scratchDocumentSkipsBothRecentDocumentHooks
{
  NSArray<NSURL *> *const previousRecents = _controller.recentDocumentURLs;
  _document.omitsFromRecentDocuments = YES;
  [_controller noteNewRecentDocument:_document];
  [_controller noteNewRecentDocumentURL:_fileURL];
  XCTAssertEqualObjects(_controller.recentDocumentURLs, previousRecents);
}

@end

NS_ASSUME_NONNULL_END
