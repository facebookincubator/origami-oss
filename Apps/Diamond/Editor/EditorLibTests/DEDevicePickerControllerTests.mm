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
#import <EditorLib/DEDevicePickerController.h>
#import <EditorUtils/DEUndoManager.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

/// Records what the picker tells its editor, as DEEditorViewController applies it.
@interface DEDevicePickerRecordingDelegate : NSObject <DEDevicePickerControllerDelegate>
@property (nullable, nonatomic, strong) DEDeviceInfo *device;
@property (nullable, nonatomic, copy) NSString *color;
@end

@implementation DEDevicePickerRecordingDelegate

- (void)devicePicker:(DEDevicePickerController *)picker pickedSimulatedDevice:(DEDeviceInfo *)device
{
  self.device = device;
  picker.device = device;
}

- (void)devicePicker:(DEDevicePickerController *)picker pickedDeviceColor:(NSString *)deviceColor
{
  self.color = deviceColor;
  picker.deviceColor = deviceColor;
}

@end

static DEDeviceInfo *_device(NSString *key, NSString *name)
{
  return [[DEDeviceInfo alloc] initWithSerializedRepresentation:@{
    @"key" : key,
    @"displayName" : name,
    @"screenSize" : @[ @402, @874 ],
    @"screenScale" : @3,
    @"platform" : @"iOS",
    @"type" : @"phone",
  }];
}

/// A delegate that can also make and edit custom devices.
D_FINAL_CLASS
@interface DEDevicePickerBuilderDelegate : DEDevicePickerRecordingDelegate
@property (nonatomic, assign) NSInteger createCount;
@property (nonatomic, copy) NSArray *editedDevices;
@end

@implementation DEDevicePickerBuilderDelegate

- (void)devicePickerCreateCustomDevice:(DEDevicePickerController *)picker
{
  self.createCount++;
}

- (void)devicePicker:(DEDevicePickerController *)picker editCustomDevice:(DEDeviceInfo *)device
{
  self.editedDevices = [(self.editedDevices ?: @[]) arrayByAddingObject:device ?: [NSNull null]];
}

@end

static NSMenuItem *_Nullable _item(NSMenu *menu, NSString *title)
{
  for (NSMenuItem *item in menu.itemArray) {
    if ([item.title isEqualToString:title]) {
      return item;
    }
  }
  return nil;
}

static void _perform(NSMenuItem *item)
{
  [NSApp sendAction:item.action to:item.target from:item];
}

@interface DEDevicePickerControllerTests : XCTestCase
@end

@implementation DEDevicePickerControllerTests

/// set_device (Origami MCP) picks devices through this, so it must behave as choosing one in the menu.
- (void)test_pickSimulatedDevice_tellsTheEditor_andUndoes
{
  DEDeviceInfo *const colorful = _device(@"phone.a", @"Phone A");
  DEDeviceInfo *const other = _device(@"phone.b", @"Phone B");
  NSString *const color = @"Sage";

  DEUndoManager *const undoManager = [DEUndoManager new];
  undoManager.groupsByEvent = NO;
  DEDevicePickerController *const picker = [[DEDevicePickerController alloc] initWithUndoManager:undoManager];
  DEDevicePickerRecordingDelegate *const delegate = [DEDevicePickerRecordingDelegate new];
  picker.delegate = delegate;
  picker.device = other;
  picker.deviceColor = @"Previous";

  [undoManager beginUndoGrouping];
  [picker pickSimulatedDevice:colorful deviceColor:color];
  [undoManager endUndoGrouping];
  XCTAssertTrue([delegate.device isSameBaseDevice:colorful]);
  XCTAssertEqualObjects(delegate.color, color);

  [undoManager undo];
  XCTAssertTrue([delegate.device isSameBaseDevice:other], @"one Undo goes back to the previous device and color");
  XCTAssertEqualObjects(delegate.color, @"Previous");

  delegate.color = nil;
  [undoManager beginUndoGrouping];
  [picker pickSimulatedDevice:colorful deviceColor:nil];
  [undoManager endUndoGrouping];
  XCTAssertTrue([delegate.device isSameBaseDevice:colorful], @"a device alone is picked too");
}

- (void)test_customDevices_areListedTogether_andCanBeEdited
{
  DEDeviceInfo *const builtIn = _device(@"phone.a", @"Phone A");
  // It can even have the built-in one's key.
  NSURL *const url = [NSURL fileURLWithPath:@"/Devices/My Phone.origamidevice" isDirectory:YES];
  DEDeviceInfo *const mine = [DEDeviceInfo
    deviceWithSerializedRepresentation:@{@"key" : @"phone.a", @"displayName" : @"My Phone", @"type" : @"phone"}
                             bundleURL:url];

  DEDevicePickerController *const picker = [[DEDevicePickerController alloc] initWithUndoManager:[DEUndoManager new]];
  DEDevicePickerBuilderDelegate *const delegate = [DEDevicePickerBuilderDelegate new];
  picker.delegate = delegate;
  picker.simulatedDevices = @[ builtIn, mine ];
  picker.customDeviceURLs = [NSSet setWithObject:url];
  picker.device = builtIn;
  NSPopUpButton *const button = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 24) pullsDown:NO];
  picker.devicePickerButton = button;

  NSMenu *const menu = button.menu;
  NSMenu *const phones = _item(menu, @"Phone").submenu;
  NSMenu *const custom = _item(menu, @"Custom").submenu;
  XCTAssertNotNil(_item(phones, @"Phone A"));
  XCTAssertNil(_item(phones, @"My Phone"), @"The user's phone is not among the built-in phones");
  XCTAssertNotNil(_item(custom, @"My Phone"));
  XCTAssertEqual(_item(phones, @"Phone A").state, NSControlStateValueOn);
  XCTAssertEqual(_item(custom, @"My Phone").state, NSControlStateValueOff);

  NSMenuItem *const create = _item(menu, @"New Custom Device…");
  XCTAssertNotNil(create);
  _perform(create);
  XCTAssertEqual(delegate.createCount, 1);

  NSMenuItem *const manage = _item(menu, @"Manage Custom Devices…");
  XCTAssertNotNil(manage, @"With a built-in device showing, the builder opens without a device");
  _perform(manage);
  XCTAssertEqualObjects(delegate.editedDevices, @[ [NSNull null] ]);

  _perform(_item(custom, @"My Phone"));
  XCTAssertEqual(picker.device, mine);
  NSMenuItem *const edit = _item(button.menu, @"Edit “My Phone”…");
  XCTAssertNotNil(edit, @"The custom device showing can be edited");
  _perform(edit);
  XCTAssertEqual(delegate.editedDevices.lastObject, mine);
}

- (void)test_withoutABuilder_theMenuOffersNone
{
  DEDevicePickerController *const picker = [[DEDevicePickerController alloc] initWithUndoManager:[DEUndoManager new]];
  DEDevicePickerRecordingDelegate *const delegate = [DEDevicePickerRecordingDelegate new];
  picker.delegate = delegate;
  picker.simulatedDevices = @[ _device(@"phone.a", @"Phone A") ];
  picker.device = picker.simulatedDevices.firstObject;
  NSPopUpButton *const button = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 24) pullsDown:NO];
  picker.devicePickerButton = button;
  XCTAssertNil(_item(button.menu, @"New Custom Device…"));
}

@end

NS_ASSUME_NONNULL_END
