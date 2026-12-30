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

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEInstallDeviceDocument.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEDeviceTests : XCTestCase
@end

@implementation DEDeviceTests

- (void)testSerializationOmitsMissingKeyAndDisplayName
{
  DEDeviceInfo *device = [[DEDeviceInfo alloc] initWithSerializedRepresentation:@{
    @"screenSize" : @[ @402, @874 ],
    @"screenScale" : @3,
  }];

  NSDictionary<NSString *, id> *serialized = device.serialized;
  XCTAssertNil(serialized[@"key"]);
  XCTAssertNil(serialized[@"displayName"]);
  XCTAssertEqualObjects(serialized[@"deviceIdentifier"], @"");
  XCTAssertEqualObjects(serialized[@"screenSize"], (@[ @402, @874 ]));
}

- (void)testColorsIncludeOverlaysWithoutBaseImages
{
  DEDeviceInfo *device = [[DEDeviceInfo alloc] initWithSerializedRepresentation:@{
    @"deviceOverlayImages" : @ {@"White" : @"Overlay.png"},
  }];

  XCTAssertEqualObjects(device.colors, (@[ @"White" ]));
}

- (void)testInstallRejectsFileWrapperWithoutFilename
{
  NSFileWrapper *wrapper = [[NSFileWrapper alloc] initDirectoryWithFileWrappers:@{}];
  if (wrapper.filename) {
    XCTFail(@"Test requires a wrapper without a filename");
    return;
  }

  DEInstallDeviceDocument *document = [[DEInstallDeviceDocument alloc] init];
  NSError *error = nil;
  XCTAssertFalse([document readFromFileWrapper:wrapper ofType:@"com.facebook.origami.device" error:&error]);
  XCTAssertEqualObjects(error.domain, NSCocoaErrorDomain);
  XCTAssertEqual(error.code, NSFileWriteInvalidFileNameError);
}

@end

NS_ASSUME_NONNULL_END
