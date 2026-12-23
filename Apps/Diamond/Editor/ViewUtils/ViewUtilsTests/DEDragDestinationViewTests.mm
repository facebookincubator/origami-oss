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

#import <ViewUtils/DEDragDestinationView.h>

NS_ASSUME_NONNULL_BEGIN

@interface DEFileDragInfo : NSObject
@property (nonatomic, strong) NSPasteboard *draggingPasteboard;
@property (nonatomic) NSPoint draggingLocation;
@end

@implementation DEFileDragInfo
@end

@interface DERecordingDragDestinationView : DEDragDestinationView
@property (nonatomic, copy) NSArray<NSString *> *images;
@property (nonatomic, copy) NSArray<NSString *> *videos;
@end

@implementation DERecordingDragDestinationView

+ (BOOL)acceptsDraggedImages
{
  return YES;
}

+ (BOOL)acceptsDraggedVideos
{
  return YES;
}

- (void)acceptDraggedImages:(NSArray *)files atPoint:(NSPoint)point
{
  self.images = files;
}

- (void)acceptDraggedVideos:(NSArray *)files atPoint:(NSPoint)point
{
  self.videos = files;
}

@end

@interface DEDragDestinationViewTests : XCTestCase
@end

@implementation DEDragDestinationViewTests

- (void)testMixedDropRoutesEachFileToItsOwnHandler
{
  DERecordingDragDestinationView *view = [[DERecordingDragDestinationView alloc] initWithFrame:NSZeroRect];
  NSURL *image = [NSURL fileURLWithPath:@"/tmp/image.png"];
  NSURL *video = [NSURL fileURLWithPath:@"/tmp/video.mov"];
  DEFileDragInfo *info = [DEFileDragInfo new];
  info.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
  NSArray *files = @[ image, video ];
  XCTAssertTrue([info.draggingPasteboard writeObjects:files]);

  id sender = info;
  [view draggingEntered:sender];
  XCTAssertTrue([view performDragOperation:sender]);
  XCTAssertEqualObjects(view.images, @[ image.path ]);
  XCTAssertEqualObjects(view.videos, @[ video.path ]);
  [info.draggingPasteboard releaseGlobally];
}

@end

NS_ASSUME_NONNULL_END
