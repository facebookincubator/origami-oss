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

#import <Cocoa/Cocoa.h>
#import <Utils/DDefines.h>

@class DEDeviceInfo;
@class DEUndoManager;
@protocol DEDevicePickerControllerDelegate;

// One of these bad boys per document
@interface DEDevicePickerController : NSObject <NSMenuItemValidation>

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithUndoManager:(DEUndoManager *)undoManager NS_DESIGNATED_INITIALIZER;

// Inputs to the picker
@property (nonatomic, copy) NSArray<DEDeviceInfo *> *simulatedDevices;
/// Bundles of the user's own devices, listed under Custom and editable.
@property (nonatomic, copy) NSSet<NSURL *> *customDeviceURLs;

@property (nonatomic, strong) DEDeviceInfo *device;
@property (nonatomic, copy) NSString *deviceColor;

// This is the button on which we update the NSMenu
@property (nonatomic, weak) NSPopUpButton *devicePickerButton;

/// Picks a simulated device and/or a color as choosing them in the menu does: tells the delegate, picks a color the new
/// device has when none is given and the current one does not fit, and registers one undo step.
- (void)pickSimulatedDevice:(DEDeviceInfo *)device deviceColor:(NSString *)deviceColor;

// Communicate back to EditorController
@property (nonatomic, weak) id<DEDevicePickerControllerDelegate> delegate;

@end

@protocol DEDevicePickerControllerDelegate <NSObject>

- (void)devicePicker:(DEDevicePickerController *)picker pickedSimulatedDevice:(DEDeviceInfo *)device;
- (void)devicePicker:(DEDevicePickerController *)picker pickedDeviceColor:(NSString *)deviceColor;

@optional

- (void)devicePickerCreateCustomDevice:(DEDevicePickerController *)picker;
/// Edit a custom device, or with nil, manage them all.
- (void)devicePicker:(DEDevicePickerController *)picker editCustomDevice:(DEDeviceInfo *)device;

@end
