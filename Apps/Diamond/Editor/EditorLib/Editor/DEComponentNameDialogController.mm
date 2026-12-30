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

#import "DEComponentNameDialogController.h"

#import <DEReportObjC/DEReportObjC.h>
#import <DYDesktop/DYLabel.h>
#import <DYDesktop/DYPushButton.h>
#import <DYDesktop/DYTextField.h>
#import <DYDesktop/DYView.h>
#import <DYLayout/DYLayout.h>
#import <EditorLib/DEModelController.h>
#import <EditorUtils/NSURL+ExternalRoutes.h>
#import <Model/DEComposition.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <OrigamiStyles/NSFont+DEFonts.h>
#import <DiamondPreferences/DEPreferences.h>

#import "DEComponentNameDialogView.h"
#import "DEPatchLibrary.h"

NS_ASSUME_NONNULL_BEGIN

@implementation DEComponentNameDialogController {
  __weak id<DEComponentNameDialogDelegate> _Nullable _delegate;
  DEComponentNameDialogView *_componentView;
  DEPatchSelectionType _patchSelectionType;
  DEComponentDialogPurpose _purpose;
  DEPatchLibrary *_patchLibrary;
  DEModelController *_modelController;
  NSMutableArray<NSString *> *_names;
  DEIdentifier _patchId;
  DYContainer *_componentViewNode;
}

- (nullable instancetype)initWithComponentNames:(NSArray<NSString *> *)names
                                        patchId:(DEIdentifier)patchId
                             patchSelectionType:(DEPatchSelectionType)patchSelectionType
                                        purpose:(DEComponentDialogPurpose)purpose
                                   patchLibrary:(DEPatchLibrary *)patchLibrary
                                modelController:(DEModelController *)modelController
                                       delegate:(id<DEComponentNameDialogDelegate>)delegate
{
  self = [super initWithNibName:nil bundle:nil];
  if (!self) {
    return nil;
  }
  _patchSelectionType = patchSelectionType;
  _patchId = patchId;
  _purpose = purpose;
  _delegate = delegate;
  _patchLibrary = patchLibrary;
  _modelController = modelController;
  _names = [names mutableCopy];
  return self;
}

- (void)loadView
{
  [super loadView];
  _componentView = [[DEComponentNameDialogView alloc] initWithDelegate:self];

  DYContainer *componentContainerNode = [DYContainer newWithView:_componentView];
  [self.root addChild:componentContainerNode];

  NSString *editableName = _names.lastObject;
  [_names removeLastObject];

  if (_purpose == DEComponentDialogPurposeUnlink) {
    [_componentView setButtonTitle:NSLocalizedString(@"Unlink", @"Unlink")];
    [_componentView setTitleField:NSLocalizedString(@"Unlink Component", @"Title of Unlink Component Dialog")];

    if (_names.count == 0) {
      NSString *format = NSLocalizedString(@"Unlinking will create a new document component based on this component.",
                                           @"Description format of unlinking a component dialog");
      [_componentView setDescriptionField:format];
    } else if (_names.count == 1) {
      NSString *format = NSLocalizedString(
        @"Unlinking will create a new document component for this component. \n\nParent components will also be unlinked:\n  - %@",
        @"Description format of unlinking a component dialog");
      [_componentView setDescriptionField:[NSString stringWithFormat:format, _names.firstObject]];
    } else {
      NSString *format = NSLocalizedString(
        @"Unlinking will create a new document component for this component. \n\nParent components will also be unlinked:\n  - %@",
        @"Description format of unlinking a component dialog");
      NSString *componentNames = [_names componentsJoinedByString:@"\n  - "];
      [_componentView setDescriptionField:[NSString stringWithFormat:format, componentNames]];
    }

    {
      NSString *format = NSLocalizedString(@"%@ copy", @"Unlinking new component placeholder");
      [_componentView setNameTextField:[NSString stringWithFormat:format, editableName]];
    }
  } else {
    NSString *groupedItemTitle = nil;
    switch (_patchSelectionType) {
      case DEPatchSelectionNormalPatches:
        [_componentView setTitleField:NSLocalizedString(@"Create Patch Component",
                                                        @"Title for patch component creation dialog box.")];
        groupedItemTitle = NSLocalizedString(@"patches", @"Component patch selection");
        [_componentView setNameTextField:editableName];
        break;
      case DEPatchSelectionLayerPatches:
        [_componentView setTitleField:NSLocalizedString(@"Create Layer Component",
                                                        @"Title for layer component creation dialog box.")];
        groupedItemTitle = NSLocalizedString(@"layers", @"Component layer selection");
        [_componentView setNameTextField:editableName];
        break;
      case DEPatchSelectionMixed:
        [_componentView
          setTitleField:NSLocalizedString(@"Create Component", @"Title for component creation dialog box.")];
        groupedItemTitle = NSLocalizedString(@"patches/layers", @"Component mixed selection");
        [_componentView setNameTextField:editableName];
        break;
      case DEPatchSelectionEmpty:
      case DEPatchSelectionComponents:
        break;
      default:
        DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEPatchSelectionType, _patchSelectionType);
        break;
    }

    if (_patchSelectionType == DEPatchSelectionEmpty) {
      [_componentView
        setDescriptionField:NSLocalizedString(@"No component will be created.", @"Description for component creation")];
    } else {
      NSString *descFormat = NSLocalizedString(
        @"The selected %@ will be combined into a new component. Any time this component is edited, all instances in your document will be updated.",
        @"Description for component creation");
      [_componentView setDescriptionField:[NSString stringWithFormat:descFormat, groupedItemTitle]];
    }
  }

  [_componentView refreshConfirmButton];

  // This needs to be set in other to get it to be as big as the component view
  CGSize rootSize = [_componentView computeSize];
  self.preferredContentSize = rootSize;
}

- (void)viewDidAppear
{
  [super viewDidAppear];
  [self.view.window makeFirstResponder:_componentView.nameField];
}

- (void)addedComponent:(NSString *)name
{
  [_delegate componentDialog:self didConfirmComponentWithName:name forPatchId:_patchId forPurpose:_purpose];
}

- (void)cancelledCreation
{
  [_delegate componentDialogDidCancel:self];
}

- (void)clickedHelpButton
{
  if (NSURL *const helpURL = [NSURL componentCreationHelpButtonURL]) {
    [NSWorkspace.sharedWorkspace openURL:helpURL];
  }
}

- (BOOL)isNameValid:(NSString *)nameToValidate
{
  DEPatchType patchType = DEPatchTypeLayer;
  if (_patchSelectionType == DEPatchSelectionNormalPatches) {
    patchType = DEPatchTypeNormal;
  }

  return [_modelController.composition componentNameIsAvailable:nameToValidate patchType:patchType];
}

@end

NS_ASSUME_NONNULL_END
