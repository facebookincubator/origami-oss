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

#import "DEDevicePickerController.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEReportObjC/DEReportObjC.h>
#import <Devices/FBAHDevice.h>
#import <EditorUtils/DEUndoManager.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DSetterDefines.h>

static NSString *const kDEDevicePickerTypeComputer = @"computer";
static NSString *const kDEDevicePickerTypeHome = @"home";
static NSString *const kDEDevicePickerTypePhone = @"phone";
static NSString *const kDEDevicePickerTypeTablet = @"tablet";
static NSString *const kDEDevicePickerTypeTV = @"tv";
static NSString *const kDEDevicePickerTypeWatch = @"watch";
static NSString *const kDEDevicePickerTypeWindow = @"window";
static NSString *const kDEDevicePickerTypeCustom = @"custom";

@interface DEDevicePickerController () <NSMenuDelegate>

@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *typeNames;
@property (nonatomic, readonly, copy) NSOrderedSet<NSString *> *orderedTypes;

@end

@implementation DEDevicePickerController {
  NSArray *_simulatedDevices;
  NSMenu *_devicePickerMenu;
  NSMenuItem *_selectedDeviceMenuItem;
  __weak DEUndoManager *_undoManager;
}

- (instancetype)initWithUndoManager:(DEUndoManager *)undoManager
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _undoManager = undoManager;
  return self;
}

- (void)setDevicePickerButton:(NSPopUpButton *)devicePickerButton
{
  if (_devicePickerButton == devicePickerButton) {
    return;
  }

  _devicePickerButton = devicePickerButton;

  [self _updateButton];
}

- (void)_updateButton
{
  if (!_devicePickerButton) {
    return;
  }

  DEReportMustFixIfNotMainThread();

  _devicePickerButton.menu = self.devicePickerMenu;
  [self _updateMenu];

  if (_selectedDeviceMenuItem) {
    [_devicePickerButton selectItem:_selectedDeviceMenuItem];
  }
}

- (void)setSimulatedDevices:(NSArray<DEDeviceInfo *> *)simulatedDevices
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_simulatedDevices,
                                                                                        simulatedDevices);

  _simulatedDevices = [simulatedDevices copy];

  [self _updateButton];
}

- (void)setCustomDeviceURLs:(NSSet<NSURL *> *)customDeviceURLs
{
  if ([_customDeviceURLs isEqualToSet:customDeviceURLs]) {
    return;
  }
  _customDeviceURLs = [customDeviceURLs copy];
  [self _updateButton];
}

- (BOOL)_isCustomDevice:(nullable DEDeviceInfo *)device
{
  return device.bundleURL && [_customDeviceURLs containsObject:(NSURL *)device.bundleURL];
}

/// Two bundles can have the same key, such as a copy made in the Finder.
- (BOOL)_isCurrentDevice:(DEDeviceInfo *)device
{
  return [_device isSameBaseDevice:device] &&
    (_device.bundleURL == device.bundleURL || [_device.bundleURL isEqual:device.bundleURL]);
}

// Can be called on BG thread initially
- (void)setDevice:(DEDeviceInfo *)device
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_device, device);

  _device = [device copy];

  [self _updateButton];
}

- (void)setDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_deviceColor, deviceColor);

  _deviceColor = [deviceColor copy];

  [self _updateButton];
}

- (void)_updateMenu
{
  // This may get called before we have a view due to stupid NSDocument threading stuff
  if (!_devicePickerMenu) {
    return;
  }

  DEReportMustFixIfNotMainThread();

  [_devicePickerMenu removeAllItems];
  _selectedDeviceMenuItem = nil;

  // Selected Simulator

  NSMenuItem *selectedSimulatedDeviceItem = [NSMenuItem new];
  selectedSimulatedDeviceItem.title = _device.displayName;
  selectedSimulatedDeviceItem.state = NSControlStateValueOn;
  if (_selectedDeviceMenuItem == nil) {
    _selectedDeviceMenuItem = selectedSimulatedDeviceItem;
  }
  [_devicePickerMenu addItem:selectedSimulatedDeviceItem];

  [_devicePickerMenu addItem:[NSMenuItem separatorItem]];

  // Simulated devices, grouped by type

  NSMutableDictionary<NSString *, NSMutableArray *> *devicesByType = [NSMutableDictionary new];
  for (DEDeviceInfo *deviceInfo in _simulatedDevices) {
    NSString *type = deviceInfo.type.lowercaseString;

    // Map unknown keys, and the user's own devices, to "Custom"
    if (![self.orderedTypes containsObject:type] || [self _isCustomDevice:deviceInfo]) {
      type = kDEDevicePickerTypeCustom.lowercaseString;
    }

    if (devicesByType[type]) {
      [devicesByType[type] addObject:deviceInfo];
    } else {
      devicesByType[type] = [NSMutableArray arrayWithObject:deviceInfo];
    }
  }

  for (NSString *type in self.orderedTypes) {
    NSArray<DEDeviceInfo *> *devices = [devicesByType[type] copy];
    if (devices.count == 0) {
      continue;
    }

    // Add a divider before the custom type
    if ([type isEqualToString:(NSString *)kDEDevicePickerTypeCustom]) {
      [_devicePickerMenu addItem:[NSMenuItem separatorItem]];
    }

    if ([type isEqualToString:(NSString *)kDEDevicePickerTypeWindow]) {
      // The "window" type gets added directly to the main menu.
      [self _addDevices:devices toMenu:_devicePickerMenu];
    } else {
      NSMenuItem *typeMenuItem = [self _menuItemForType:type devices:devices];
      [_devicePickerMenu addItem:typeMenuItem];
    }
  }

  [self _addDeviceBuilderItems];
}

- (void)_addDeviceBuilderItems
{
  id<DEDevicePickerControllerDelegate> delegate = self.delegate;
  const BOOL canCreate = [delegate respondsToSelector:@selector(devicePickerCreateCustomDevice:)];
  const BOOL canEdit = [delegate respondsToSelector:@selector(devicePicker:editCustomDevice:)];
  if (!canCreate && !canEdit) {
    return;
  }
  [_devicePickerMenu addItem:[NSMenuItem separatorItem]];
  if (canCreate) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"New Custom Device…", nil)
                                                  action:@selector(_createCustomDevice:)
                                           keyEquivalent:@""];
    item.target = self;
    item.toolTip = NSLocalizedString(@"Make a device from a picture of it in the Device Builder", nil);
    [_devicePickerMenu addItem:item];
  }
  if (canEdit) {
    const BOOL editsCurrent = [self _isCustomDevice:_device];
    if (editsCurrent || _customDeviceURLs.count > 0) {
      NSString *title = editsCurrent
        ? [NSString stringWithFormat:NSLocalizedString(@"Edit “%@”…", @"Device picker: edit a custom device"),
                                     _device.displayName ?: @""]
        : NSLocalizedString(@"Manage Custom Devices…", nil);
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                    action:@selector(_editCustomDevice:)
                                             keyEquivalent:@""];
      item.target = self;
      item.representedObject = editsCurrent ? _device : nil;
      [_devicePickerMenu addItem:item];
    }
  }
}

- (void)_createCustomDevice:(NSMenuItem *)sender
{
  [self.delegate devicePickerCreateCustomDevice:self];
}

- (void)_editCustomDevice:(NSMenuItem *)sender
{
  [self.delegate devicePicker:self editCustomDevice:sender.representedObject];
}

- (NSDictionary<NSString *, NSString *> *)typeNames
{
  static NSDictionary<NSString *, NSString *> *typeNames = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    typeNames = [NSDictionary dictionaryWithObjectsAndKeys:NSLocalizedString(@"Computer", nil),
                                                           kDEDevicePickerTypeComputer,
                                                           NSLocalizedString(@"Home", nil),
                                                           kDEDevicePickerTypeHome,
                                                           NSLocalizedString(@"Phone", nil),
                                                           kDEDevicePickerTypePhone,
                                                           NSLocalizedString(@"Tablet", nil),
                                                           kDEDevicePickerTypeTablet,
                                                           NSLocalizedString(@"Television", nil),
                                                           kDEDevicePickerTypeTV,
                                                           NSLocalizedString(@"Watch", nil),
                                                           kDEDevicePickerTypeWatch,
                                                           NSLocalizedString(@"Window", nil),
                                                           kDEDevicePickerTypeWindow,
                                                           NSLocalizedString(@"Custom", nil),
                                                           kDEDevicePickerTypeCustom,
                                                           nil];
  });
  return typeNames;
}

- (NSOrderedSet<NSString *> *)orderedTypes
{
  static NSOrderedSet<NSString *> *orderedTypes = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    orderedTypes = [NSOrderedSet orderedSetWithObjects:kDEDevicePickerTypeWatch,
                                                       kDEDevicePickerTypePhone,
                                                       kDEDevicePickerTypeTablet,
                                                       kDEDevicePickerTypeComputer,
                                                       kDEDevicePickerTypeTV,
                                                       kDEDevicePickerTypeHome,
                                                       kDEDevicePickerTypeWindow,
                                                       kDEDevicePickerTypeCustom,
                                                       nil];
  });
  return orderedTypes;
}

- (NSMenuItem *)_menuItemForType:(NSString *)type devices:(NSArray<DEDeviceInfo *> *)devices
{
  NSString *typeName = self.typeNames[type];
  NSMenu *typeMenu = [[NSMenu alloc] initWithTitle:typeName];

  BOOL typeSelected = [self _addDevices:devices toMenu:typeMenu];

  NSMenuItem *typeMenuItem = [NSMenuItem new];
  typeMenuItem.title = typeName;
  typeMenuItem.submenu = typeMenu;
  typeMenuItem.state = typeSelected ? NSControlStateValueOn : NSControlStateValueOff;
  return typeMenuItem;
}

- (BOOL)_addDevices:(NSArray<DEDeviceInfo *> *)devices toMenu:(NSMenu *)menu
{
  BOOL hasSelectedDevice = NO;
  NSString *lastPlatformCategory = nil;
  for (DEDeviceInfo *device in devices) {
    BOOL deviceSelected = [self _isCurrentDevice:device];
    if (deviceSelected) {
      hasSelectedDevice = YES;
    }

    // Insert separator when platform category changes within phone list
    // Categories: ios, android, other
    NSString *platform = device.platform.lowercaseString ?: @"";
    NSString *platformCategory;
    if ([platform isEqualToString:@"ios"]) {
      platformCategory = @"ios";
    } else if ([platform isEqualToString:@"android"]) {
      platformCategory = @"android";
    } else {
      platformCategory = @"other";
    }

    // Only add separators for phone-type devices (where platform grouping matters)
    BOOL isPhone = [device.type.lowercaseString isEqualToString:@"phone"];
    if (isPhone && lastPlatformCategory && ![lastPlatformCategory isEqualToString:platformCategory]) {
      [menu addItem:[NSMenuItem separatorItem]];
    }
    if (isPhone) {
      lastPlatformCategory = platformCategory;
    }

    NSMenuItem *deviceMenuItem = [self _menuItemForDevice:device deviceSelected:deviceSelected];
    [menu addItem:deviceMenuItem];
  }
  return hasSelectedDevice;
}

- (NSMenuItem *)_menuItemForDevice:(DEDeviceInfo *)device deviceSelected:(BOOL)deviceSelected
{
  NSMenuItem *deviceMenuItem = [NSMenuItem new];
  deviceMenuItem.title = device.displayName;
  deviceMenuItem.target = self;
  deviceMenuItem.action = @selector(_pickSimulatedDeviceWithMenuItem:);

  deviceMenuItem.representedObject = @[ device ];
  deviceMenuItem.state = deviceSelected ? NSControlStateValueOn : NSControlStateValueOff;

  // Add color submenu, if there is more than one variant.
  NSArray<NSString *> *deviceColors = device.colors;
  deviceColors = [deviceColors sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];

  if (deviceColors.count > 1) {
    NSMenu *colorMenu = [[NSMenu alloc] initWithTitle:device.displayName];

    NSString *selectedDeviceColor;
    if (deviceSelected) {
      if ([deviceColors containsObject:_deviceColor]) {
        selectedDeviceColor = _deviceColor;
      } else if ([deviceColors containsObject:kDeviceDefaultColor]) {
        selectedDeviceColor = kDeviceDefaultColor;
      } else {
        selectedDeviceColor = deviceColors.firstObject;
      }
    }

    for (NSString *deviceColor in deviceColors) {
      BOOL colorSelected = [selectedDeviceColor isEqualToString:deviceColor];
      NSMenuItem *colorMenuItem = [self _menuItemForDeviceColor:deviceColor
                                                  colorSelected:colorSelected
                                                     withDevice:device];
      [colorMenu addItem:colorMenuItem];
    }
    deviceMenuItem.submenu = colorMenu;
  } else {
    // Only set when no submenu, otherwise it obscures it.
    deviceMenuItem.toolTip = device.toolTip;
  }

  return deviceMenuItem;
}

- (NSMenuItem *)_menuItemForDeviceColor:(NSString *)deviceColor
                          colorSelected:(BOOL)colorSelected
                             withDevice:(DEDeviceInfo *)device
{
  NSMenuItem *colorMenuItem = [NSMenuItem new];
  colorMenuItem.title = deviceColor;

  colorMenuItem.target = self;
  colorMenuItem.action = @selector(_pickSimulatedDeviceWithMenuItem:);
  colorMenuItem.representedObject = @[ device, deviceColor ];
  colorMenuItem.toolTip = device.toolTip;

  colorMenuItem.state = colorSelected ? NSControlStateValueOn : NSControlStateValueOff;

  return colorMenuItem;
}

- (void)_pickSimulatedDeviceWithMenuItem:(NSMenuItem *)menuItem
{
  NSArray *result = DESafeArray(menuItem.representedObject);
  [self pickSimulatedDevice:result.count > 0 ? result[0] : nil deviceColor:result.count > 1 ? result[1] : nil];
}

- (void)pickSimulatedDevice:(DEDeviceInfo *)device deviceColor:(NSString *)pickedColor
{
  NSString *deviceColor = pickedColor;

  DEDeviceInfo *previousDevice = _device;
  NSString *previousDeviceColor = _deviceColor;

  BOOL didChangeDevice = device && ![self _isCurrentDevice:device];
  BOOL didChangeColor = deviceColor && ![_deviceColor isEqualToString:deviceColor];

  if (didChangeDevice) {
    [self.delegate devicePicker:self pickedSimulatedDevice:device];

    // If device changed, but device color not specified, then make sure a compatible color is chosen.
    if (!deviceColor) {
      NSArray<NSString *> *deviceColors = device.colors;
      if (![deviceColors containsObject:_deviceColor]) {
        deviceColor =
          [deviceColors containsObject:kDeviceDefaultColor] ? kDeviceDefaultColor : deviceColors.firstObject;
      }
    }
  }

  if (didChangeColor) {
    [self.delegate devicePicker:self pickedDeviceColor:deviceColor];
  }

  if (didChangeDevice || didChangeColor) {
    DEDeviceInfo *undoDevice = [previousDevice copy];
    NSString *undoDeviceColor = [previousDeviceColor copy];
    [_undoManager registerUndoWithTarget:self
                                 handler:^(DEDevicePickerController *target) {
                                   [target _undoPickSimulatedDeviceWithDevice:undoDevice deviceColor:undoDeviceColor];
                                 }];
  }
}

- (void)_undoPickSimulatedDeviceWithDevice:(DEDeviceInfo *)previousDevice deviceColor:(NSString *)previousDeviceColor
{
  if (previousDevice) {
    [self.delegate devicePicker:self pickedSimulatedDevice:previousDevice];
  }

  if (previousDeviceColor) {
    [self.delegate devicePicker:self pickedDeviceColor:previousDeviceColor];
  }

  if (previousDevice || previousDeviceColor) {
    [self _updateButton];
  }
}

- (NSMenu *)devicePickerMenu
{
  if (!_devicePickerMenu) {
    _devicePickerMenu = [[NSMenu alloc] initWithTitle:@"Menu"];
    _devicePickerMenu.delegate = self;
  }
  return _devicePickerMenu;
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem
{
  return menuItem.enabled;
}

@end
