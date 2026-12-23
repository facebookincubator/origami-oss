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
#import <MCPServer/DEMCPToolResult.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEMCPCloseTestDocument : DEDocument
@property (nonatomic, weak, nullable) DEDocumentController *controller;
@property (nonatomic) BOOL loading;
@property (nonatomic) BOOL saving;
@property (nonatomic) BOOL pretendDraft;
@property (nonatomic) BOOL edited;
@property (nonatomic) BOOL unautosaved;
@property (nonatomic) BOOL refuseClose;
@property (nonatomic) NSUInteger closeCount;
@end

@implementation DEMCPCloseTestDocument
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

@interface DEMCPCloseDocumentToolTests : XCTestCase
@end

@implementation DEMCPCloseDocumentToolTests {
  DEDocumentController *_controller;
  DEMCPCloseTestDocument *_document;
  DEMCPCloseDocumentTool *_closeTool;
  NSString *_identifier;
  NSURL *_directory;
}

- (void)setUp
{
  [super setUp];
  _controller = DEDocumentController.sharedDocumentController;
  _directory = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]
                          isDirectory:YES];
  XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtURL:_directory
                                       withIntermediateDirectories:YES
                                                        attributes:nil
                                                             error:nil]);
  _document = [self _addSavedDocumentNamed:@"target.origami"];
  _identifier = [_controller.documentRegistry sessionIdentifierForDocument:_document];
  XCTAssertNotNil(_identifier);
  _closeTool = [[DEMCPCloseDocumentTool alloc] initWithDocumentController:_controller];
}

- (void)tearDown
{
  if ([_controller.documents containsObject:_document]) {
    [_controller removeDocument:_document];
  }
  [_controller.documentRegistry unregisterDocument:_document];
  [NSFileManager.defaultManager removeItemAtURL:_directory error:nil];
  [super tearDown];
}

- (DEMCPCloseTestDocument *)_addSavedDocumentNamed:(NSString *)name
{
  NSURL *const url = [_directory URLByAppendingPathComponent:name isDirectory:NO];
  XCTAssertTrue([NSData.data writeToURL:url atomically:YES]);
  DEMCPCloseTestDocument *const document = [[DEMCPCloseTestDocument alloc] init];
  document.fileURL = url;
  document.controller = _controller;
  [_controller addDocument:document];
  return document;
}

- (NSDictionary *)_callCloseWithArguments:(NSDictionary *)arguments
{
  __block NSDictionary *answer = nil;
  XCTestExpectation *const answered = [self expectationWithDescription:_closeTool.name];
  [_closeTool resultForArguments:arguments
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
  return [self _callCloseWithArguments:@{@"document" : identifier}];
}

- (void)test_closeRequiresAnExactLiveIdentifier
{
  DEMCPCloseTestDocument *const other = [self _addSavedDocumentNamed:@"other.origami"];
  NSString *const otherIdentifier = [_controller.documentRegistry sessionIdentifierForDocument:other];

  XCTAssertNotNil([self _callCloseWithArguments:@{}][@"error"]);
  XCTAssertNotNil([self _closeWithIdentifier:@""][@"error"]);
  XCTAssertNotNil([self _closeWithIdentifier:_document.fileURL.path][@"error"]);
  XCTAssertNotNil([self _closeWithIdentifier:[_identifier stringByAppendingString:@" "]][@"error"]);
  XCTAssertEqual(_document.closeCount, 0u);

  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier], (@{@"document" : _identifier, @"closed" : @YES}));
  XCTAssertEqual(_document.closeCount, 1u);
  XCTAssertFalse([_controller.documents containsObject:_document]);
  XCTAssertNil([_controller.documentRegistry documentForSessionIdentifier:_identifier]);
  XCTAssertNotNil([self _closeWithIdentifier:_identifier][@"error"]);
  XCTAssertEqual(_document.closeCount, 1u);
  XCTAssertEqual(other.closeCount, 0u);
  XCTAssertTrue([_controller.documents containsObject:other]);
  XCTAssertEqual([_controller.documentRegistry documentForSessionIdentifier:otherIdentifier], other);
  [_controller removeDocument:other];
}

- (void)test_closeRefusesARegistryEntryThatIsNotOpen
{
  [_controller removeDocument:_document];
  NSString *const identifier = [_controller.documentRegistry registerDocument:_document];
  XCTAssertNotNil([self _closeWithIdentifier:identifier][@"error"]);
  XCTAssertEqual(_document.closeCount, 0u);
}

- (void)test_closeRefusesLoadingOrSavingDocuments
{
  NSString *const busy = @"The document is loading or saving. Nothing was closed.";
  _document.loading = YES;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], busy);
  _document.loading = NO;
  _document.saving = YES;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], busy);
  XCTAssertEqual(_document.closeCount, 0u);
  XCTAssertTrue([_controller.documents containsObject:_document]);
}

- (void)test_closeRefusesDirtyOrUnsavedDocuments
{
  NSString *const unsaved = @"The document is untitled or has unsaved changes. Nothing was closed.";
  _document.edited = YES;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], unsaved);
  _document.edited = NO;
  _document.unautosaved = YES;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], unsaved);
  _document.unautosaved = NO;
  _document.pretendDraft = YES;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], unsaved);
  _document.pretendDraft = NO;
  XCTAssertTrue([NSFileManager.defaultManager removeItemAtURL:_document.fileURL error:nil]);
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], unsaved);
  _document.fileURL = nil;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"], unsaved);
  XCTAssertEqual(_document.closeCount, 0u);
  XCTAssertEqual([_controller.documentRegistry documentForSessionIdentifier:_identifier], _document);
}

- (void)test_closeDoesNotReportSuccessIfTheDocumentRemainsOpen
{
  _document.refuseClose = YES;
  XCTAssertEqualObjects([self _closeWithIdentifier:_identifier][@"error"],
                        @"Could not confirm that the document closed.");
  XCTAssertEqual(_document.closeCount, 1u);
  XCTAssertEqual([_controller.documentRegistry documentForSessionIdentifier:_identifier], _document);
}

@end

NS_ASSUME_NONNULL_END
