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

#import "DEPatchUpgradeController.h"

#import <EditorLib/DEPatchLibraryMain.h>
#import <Model/DEComposition.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEStyledSystemInfo.h>
#import <Model/DEUpgradeReferences.h>
#import <Utils/NSArray+DAdditions.h>

#import "DEInsertionModel+UpgradePatches.h"
#import "DEPatchLibrary.h"
#import "DEStyleLibrary.h"

@implementation DEPatchUpgradeController {
  __weak id<DEPatchUpgradeControllerDelegate> _delegate;
  __weak DEModelController *_modelController;

  DEInsertionModel *_newModel;
}

- (instancetype)initWithDelegate:(id<DEPatchUpgradeControllerDelegate>)delegate
                 modelController:(DEModelController *)modelController
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _delegate = delegate;
  _modelController = modelController;

  return self;
}

- (BOOL)compositionHasUpgrades
{
  DECompositionUpgradeViewModel compositionUpgradeViewModel = [self compositionUpgradeViewModel];
  return compositionUpgradeViewModel.upgradedGraph != nil;
}

- (DECompositionUpgradeViewModel)compositionUpgradeViewModel
{
  DECompositionUpgradeViewModel compositionUpgradeViewModel;

  NSSet<DEUpgradeReferences *> *upgradeReferences = nil;
  DEComposition *const composition = _modelController.composition;
  compositionUpgradeViewModel.upgradedGraph = composition
    ? [DEInsertionModel upgradeComposition:composition
                              patchLibrary:_modelController.patchLibrary
                          staticPortValues:_modelController.portValuesManager.staticPortValues
                            upgradedStyles:compositionUpgradeViewModel.stylesToUpgrade
                     onlyUpgradeReferences:nil
                      outUpgradeReferences:&upgradeReferences]
    : nil;
  compositionUpgradeViewModel.stylesToUpgrade =
    [NSMutableDictionary dictionaryWithDictionary:[_modelController.styleLibrary stylesToUpgrade]];
  compositionUpgradeViewModel.upgradeReferences = upgradeReferences;

  return compositionUpgradeViewModel;
}

- (void)forceUpgradesInContainer:(DEPatchContainer *)container
{
  NSDictionary<NSString *, DEStyledSystemInfo *> *stylesToUpgrade = [_modelController.styleLibrary stylesToUpgrade];

  DEInsertionModel *_Nullable upgradedContainer =
    [DEInsertionModel upgradeContainer:container
                      staticPortValues:_modelController.portValuesManager.staticPortValues
                          patchLibrary:_modelController.patchLibrary
                        upgradedStyles:stylesToUpgrade
                  outUpgradeReferences:nil];

  [_delegate patchUpgradeController:self upgradedToModel:upgradedContainer upgradedStyles:stylesToUpgrade];
}

- (BOOL)prototypeUpdatesAvailable:(NSString *)prototype
{
  DEExternalComponent *libraryVersion =
    [[_modelController.patchLibrary defaultMainForPrototype:prototype] externalComponent];
  DEExternalComponent *documentVersion = [_modelController.composition externalComponentWithPrototype:prototype];
  BOOL needsUpgrade = libraryVersion && documentVersion && ![libraryVersion isEqual:documentVersion];
  return needsUpgrade;
}

@end
