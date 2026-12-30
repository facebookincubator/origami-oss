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
#import <Common/NSURL+OrigamiDocument.h>
#import <EditorLib/DEDocument+Testing.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchUpgradeController.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DESharedPatchLoader.h>
#import <EditorUtils/DEUndoManager.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Model/DEComposition.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSFileWrapper+PathDictionary.h>

NS_ASSUME_NONNULL_BEGIN

@interface DETemplatesNeedUpgradeTestCase : XCTestCase
@property (nonatomic, strong) DEComposition *composition;
@end

@implementation DETemplatesNeedUpgradeTestCase

- (void)testTemplateNeededUpdate
{
  const auto expectation = [self expectationWithDescription:@"Failed to load the patch library"];
  [[DESharedPatchLoader sharedLoader]
    loadPatchesWithCompletion:^{
      [expectation fulfill];
    }
         foundOutdatedPatches:nil];
  [self waitForExpectations:@[ expectation ] timeout:10];
  const auto library = [DEPatchLibrary sharedLibrary];
  DEModelController *const modelController =
    [[DEModelController alloc] initWithEngineBridge:[DEEngineBridge newForPatchLoading]
                                        undoManager:[DEUndoManager new]
                                      initialDevice:nil
                                    resourceManager:[[DEResourceManager alloc] initWithInitialDevice:nil document:nil]
                                       patchLibrary:library];
  const auto patchUpgradeController = [[DEPatchUpgradeController alloc] initWithDelegate:nil
                                                                         modelController:modelController];

  const auto templateUrls = DEAllDocumentTemplatesURL();
  XCTAssert(templateUrls.count > 0, @"No templates");

  const auto needToUpgrade = [NSMutableArray<NSURL *> new];
  for (NSURL *const templateUrl in templateUrls) {
    NSError *error = nil;
    XCTAssert([self loadDocument:templateUrl withTimeout:10 error:&error],
              @"Failed to open template at %@: %@",
              templateUrl.relativePath,
              error);

    const auto shouldUpgrade = [patchUpgradeController compositionHasUpgrades];
    if (shouldUpgrade) {
      [needToUpgrade addObject:templateUrl];
    }
  }

  XCTAssert(
    needToUpgrade.count == 0,
    @"Please open following templates in your development version of Origami Studio, re-save them and commit with your current diff for this test to pass: \"%@\"",
    [needToUpgrade map:^id(NSURL *obj) {
      return obj.lastPathComponent;
    }]);
}

- (BOOL)loadDocument:(NSURL *)sourceURL withTimeout:(NSTimeInterval)timeout error:(NSError **)errorPtr
{
  BOOL isTemporalURL = NO;
  NSError *error = nil;
  NSURL *const diamondURL = [sourceURL origamiFileURL:&isTemporalURL error:&error];

  if (!diamondURL) {
    if (errorPtr) {
      *errorPtr = error;
    }
    return NO;
  }

  NSFileWrapper *const fileWrapper = [[NSFileWrapper alloc] initWithURL:diamondURL options:0 error:&error];
  if (!fileWrapper) {
    if (errorPtr) {
      *errorPtr = error;
    }
    return NO;
  }

  NSDictionary *const serialized = [fileWrapper recursiveTransformToSerializedWithBaseURL:sourceURL];

  dispatch_semaphore_t const await = dispatch_semaphore_create(0);
  DEEngineBridge *const eb = [DEEngineBridge newForPatchLoading];
  [eb loadFromSerializedRepresentation:serialized
                          documentType:DDiamondBundleDocumentType // Only .diamond for now
                           resetOnLoad:NO
          additionalForcedUpgradeBlock:nil
                        withCompletion:^(DEFileMetadata *metadata,
                                         DEComposition *composition,
                                         DEDeviceInfo *device,
                                         DIdentifierDictionary<DEValue *> *rootValues,
                                         DIdentifierDictionary<DEResourceInfo *> *rootResources,
                                         NSDictionary<NSString *, DEComponentAndValues *> *documentComponentsAndValues,
                                         NSDictionary<NSString *, DEStyledSystemInfo *> *systemStyles,
                                         NSDictionary<id, id> *_Nullable oldEditorData,
                                         NSArray<NSError *> *_Nullable warnings,
                                         NSError *_Nullable e) {
                          *errorPtr = e;
                          self->_composition = composition;
                          dispatch_semaphore_signal(await);
                        }];

  dispatch_semaphore_wait(await, dispatch_time(DISPATCH_TIME_NOW, timeout * 1000.0 * NSEC_PER_MSEC));
  return _composition.root != nil;
}

@end

NS_ASSUME_NONNULL_END
