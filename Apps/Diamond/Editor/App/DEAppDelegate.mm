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

#import "DEAppDelegate.h"

#import <Foundation/Foundation.h>

#import <AIGenerationCore/DEAIGenerationProviderInstaller.h>
#import <AIGenerationCore/DEAIGenerationRequestTargetProviderRegistry.h>
#import <ColorSyncManager/DEColorSyncManager.h>
#import <Common/DRMainColorSpace.h>
#import <Common/NSURL+Common.h>
#import <Common/NSURL+OrigamiDocument.h>
#import <Common/OrigamiRemoteFileURL.h>
#import <ComponentLibraryModel/DESystemInfoModel.h>
#import <ComponentStoreAPI/DEComponentStore.h>
#import <ComponentStoreAPI/DEComponentStoreObserver.h>
#import <ComponentStoreManager/DEComponentStoreManager.h>
#import <ComponentStoreModel/DEComponentStoreLibraryInstallation.h>
#import <ComponentStoreUI/DEComponentStoreUIInstaller.h>
#import <DEReportObjC/DEReportObjC.h>
#import <Deeplinking/DCompositionDownloadController.h>
#import <DesktopUIUtils/NSMenu+DEAdditions.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEAnalyticsSources.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEAboutWindowController.h>
#import <EditorLib/DEAppAppearance.h>
#import <EditorLib/DECanvasController.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEDocumentStateLogger.h>
#import <EditorLib/DEDocumentUpdater.h>
#import <EditorLib/DEEditablePreference.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DELicensesWindowController.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DESettingsWindowController.h>
#import <EditorLib/DESharedPatchLibrary.h>
#import <EditorLib/DESharedPatchLoader.h>
#import <EditorLib/DEWelcomeWindow.h>
#import <EditorLib/DEWelcomeWindowController.h>
#import <EditorLib/DEWelcomeWindowDelegate.h>
#import <EditorLib/DEWelcomeWindowManager.h>
#import <EditorLib/DEWelcomeWindowViewController.h>
#import <EditorLib/NSApplication+DEAnalytics.h>
#import <EditorLib/NSViewController+DEAnalytics.h>
#import <EditorLibSwift/EditorLibSwift-Swift.h>
#import <EditorMCP/DEMCPServerController.h>
#import <EditorUI/DEDebugConsoleHostWindow.h>
#import <EditorUI/DEDeviceBuilderWindowController.h>
#import <EditorUI/DEEditorViewController.h>
#import <EditorUI/DEEditorWindow.h>
#import <EditorUI/DEEditorWindowController.h>
#import <EditorUtils/DEUndoManager.h>
#import <EditorUtils/NSBundle+OrigamiStudioURLScheme.h>
#import <EditorUtils/NSURL+ExternalRoutes.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <HelpLinksCore/DEHelpLinks.h>
#import <HelpLinksCore/DEHelpLinksInstaller.h>
#import <HelpLinksCore/DEHelpLinksProvider.h>
#import <Log/DLog.h>
#import <LoginCore/DELogin.h>
#import <LoginCore/DELoginInstaller.h>
#import <LoginCore/DELoginProvider.h>
#import <Model/DECommonPatches.h>
#import <Model/DEWelcomeWindowSection.h>
#import <PixelcloudCore/DEPixelcloud.h>
#import <PixelcloudCore/DEPixelcloudInstaller.h>
#import <PixelcloudCore/DEPixelcloudProvider.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <PreferencesEngine/Preferences.h>
#import <Renderer/DRPreviewClientService.h>
#import <Renderer/DRRenderer.h>
#import <Renderer/DeviceClientFactoryImpl.h>
#import <Updater/DEUpdateManager.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSURL+ApplicationSupport.h>
#import <Utils/NSURL+DEString.h>
#import <ViewUtils/DEScrollView.h>
#import <ViewerEditorLib/DERecordController.h>
#import <diamond/core/gated_defines.h>
#import <diamond/foundation/defs.h>

#import "DEAppDebugMenuHelper.h"
#import "DEApplication.h"
#import "DECrashManager.h"
#import "DEDeviceDiscoveryServiceMenuManager.h"

#if !defined(DEBUG) && !defined(PROFILE)
#import <LetsMove/PFMoveApplication.h>
#endif

static SEL const kDECreateGroupSelector = NSSelectorFromString(@"createLayerGroupFitSelection:");
static SEL const kDECreateGroupWithLayoutSelector = NSSelectorFromString(@"createLayerGroupWithLayout:");

static NSString *const kComponentUpgradeAlertSuppressionKey = @"ComponentUpgradeAlertSuppressionKey";

@interface DEAppDelegate () <DEWelcomeWindowDelegate,
                             DEWelcomeWindowManager,
                             DEPreferenceComponentStoreButtonDelegate,
                             NSWindowDelegate,
                             NSUserNotificationCenterDelegate,
                             NSMenuDelegate,
                             DEDocumentControllerDelegate,
                             DEComponentStoreObserver>
@end

@implementation DEAppDelegate {
  NSWindow *_docsWindow;
  DESettingsWindowController *_settingsWindowController;
  DEWelcomeWindowController *_welcomeWindowController;
  DEAboutWindowController *_aboutWindowController;
  DELicensesWindowController *_licensesWindowController;

  DEDeviceDiscoveryServiceMenuManager *_deviceDiscoveryServiceMenuManager;
  DEMCPServerController *_mcpServerController;
  DCompositionDownloadController *_compositionDownloadController;

  BOOL _compositionIdle;

  IBOutlet NSMenu *_debugMenu;
  IBOutlet NSMenu *_deviceServicesMenu;
  IBOutlet NSMenu *_groupMenu;

  id<DEComponentStore> _componentStore;

  DEColorSyncManager *_colorSyncManager;
  DRPreviewClientService *_previewGeneratorService;
  BOOL _didBecomeActiveBefore;

  // Debug
  DEDebugConsoleHostWindow *_debugConsoleWindow;

  DEDocumentStateLogger *_documentStateLogger;
}

- (void)registerForURLSchemes
{
  NSAppleEventManager *appleEventManager = [NSAppleEventManager sharedAppleEventManager];
  [appleEventManager setEventHandler:self
                         andSelector:@selector(handleGetURLEvent:withReplyEvent:)
                       forEventClass:kInternetEventClass
                          andEventID:kAEGetURL];
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
  diamond::client::apple::DeviceClientFactoryImpl::registerFactory();
  // NOTE: Do things here that must happen before any document loads.

  // Disable the legacy scrollbars throughout Origami Studio
  [DEScrollView disableLegacyScrollStyle];

  // Ensure this is the document controller class that's used; note, we must call
  // this before potentially doing the user certificate logic, because whatever
  // subclass of NSDocumentController is called first, is the one we get from here
  // on out. Not doing this here, will cause DEDocumentController.sharedDocumentController
  // to return an instance of NSDocumentController instead of DEDocumentController.
  DEDocumentController *documentController = DEDocumentController.sharedDocumentController;

  // Setup exception handling and logging before checking managed client keychain, so it
  // will report issues as well.
  [DECrashManager setupWithSessionId:[NSUUID UUID].UUIDString];

  [DELoginInstaller install];
  [DEPixelcloudInstaller install];
  [DEHelpLinksInstaller install];

  documentController.delegate = self;
  documentController.windowControllerClass = DEEditorWindowController.class;
  [self registerForURLSchemes];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.AppOpen];

  [self removeInternalMenuItemsFromMainMenu:[NSApp mainMenu]];
  [self _addLoginMenuItems];

  [self updateGroupMenuWithLayoutSettings];

  _colorSyncManager = [DEColorSyncManager sharedManager];
  [_colorSyncManager updateColors:^(NSError *error) {
    if (error) {
      DECReportWarning(@"Error loading colors SoT %@", error);
    }
  }];

  [[NSUserNotificationCenter defaultUserNotificationCenter] setDelegate:self];

  _previewGeneratorService = [DRPreviewClientService new];
  [_previewGeneratorService queryStatus:^(NSNumber *result) {
    NSLog(@"Preview Service Status: %@", result);
  }];

  [DEComponentStoreUIInstaller install];
  _componentStore = [DEComponentStoreManager sharedInstance];
  [_componentStore addComponentStoreObserver:self];

  // automatically install certain libraries from the store
  if (_componentStore) {
    [_componentStore preInstallComponentLibraries];
  }

  // DESharedPatchLoader will eventually load patches into [DEPatchLibrary sharedLibrary],
  // but if Origami is reopening with a document, it will try to access the sharedLibrary
  // on a background thread triggering must-fix reports. Make sure that the
  // sharedLibrary is always loaded upfront on main so that it doesn't matter when it is
  // accessed later.
  [DEPatchLibrary sharedLibrary];

  if (DEPreferences.preventLoadingPatchLibrary) {
    // Prevent logging patches, but also warn that this is enabled
    DEReportWarning(
      @"preventLoadingPatchLibrary is turned on. The patch library won't be loaded until manually triggered.");
  } else {
    // Load patches as normal
    [self loadPatchesIfNeeded];
  }

  if ([NSApplication.sharedApplication respondsToSelector:@selector(setAutomaticCustomizeTouchBarMenuItemEnabled:)]) {
    NSApplication.sharedApplication.automaticCustomizeTouchBarMenuItemEnabled = YES;
  }
  NSWindow.allowsAutomaticWindowTabbing = NO; // No tabs in Origami

  // Configure our appearance for light/dark mode
  [[DEAppAppearanceManager sharedInstance] beginMonitoring];
}

- (IBAction)forceLoadPatchesIfNeeded:(id)sender
{
  [self loadPatchesIfNeeded];
}

- (void)loadPatchesIfNeeded
{
  // Make sure we only try to do this once
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    // Make sure builtins are loaded on the shared library.
    [[DEPatchLibrary sharedLibrary] registerBuiltinsIfNeeded];
    // Then load all components from libraries.
    [self loadPatchesWithVerboseLogging:DEPreferences.preventLoadingPatchLibrary];
  });
}

- (void)loadPatchesWithVerboseLogging:(BOOL)verbose
{
  if (verbose) {
    DLogDebug(@"Loading patch library");
  }
  __block BOOL needsToPromptLibraryUpdate = YES;
  auto __weak weakSelf = self;
  DEFoundOutdatedPatchCompletion foundOutdatedPatches = ^(BOOL outdatedPatchesFound) {
    if (outdatedPatchesFound && diamond::engine::OrigamiFileVersionWarningMinimumToUpdate > 0) {
      if (needsToPromptLibraryUpdate) {
        [weakSelf _showOutdatedLibrariesAlertWithError:nil];
        needsToPromptLibraryUpdate = NO;
      }
    }
  };

  if (!_componentStore.componentStoreIsAvailable) {
    [[DESharedPatchLoader sharedLoader] loadPatchesWithCompletion:nil foundOutdatedPatches:foundOutdatedPatches];
    return;
  }

  [[DESharedPatchLibrary sharedLibrary] ignoreSourceFromDirectoryURL:[NSURL designStoreOrigamiSystemFolderPath]];
  [_componentStore componentStoreSetup];
  // Get the installed libraries before loading patches.
  if (verbose) {
    DLogDebug(@"Performing: -componentStoreGetLibraryInstallations");
  }
  [_componentStore componentStoreGetLibraryInstallations:^(
                     NSArray<DEComponentStoreLibraryInstallation *> *_Nonnull installations, NSError *_Nullable error) {
    dispatch_async(dispatch_get_main_queue(), ^{
      // Load all the enabled installed libraries.
      for (DEComponentStoreLibraryInstallation *installation in installations) {
        if (verbose) {
          DCLogDebug(@"Found CS Installation: %@", installation);
        }
        if (installation.enabled) {
          if (verbose) {
            DCLogDebug(@"Enabled, registering with library");
          }
          [[DESharedPatchLibrary sharedLibrary] addComponentStoreSourceWithBaseURL:installation.url];
        }
      }

      if (verbose) {
        DCLogDebug(@"Performing: -loadPatchesWithCompletion");
      }
      // Now load all patches, including those from libraries we just added.
      [[DESharedPatchLoader sharedLoader]
        loadPatchesWithCompletion:^() {
          if (auto strongSelf = weakSelf) {
            // Check for updates after loading current libraries.
            [strongSelf->_componentStore componentStoreUpdateInstalledLibraries];
          }
        }
             foundOutdatedPatches:foundOutdatedPatches];
    });
  }];
}

- (void)_showOutdatedLibrariesAlertWithError:(NSError *)error
{
  if ([[NSUserDefaults standardUserDefaults] stringForKey:kComponentUpgradeAlertSuppressionKey]) {
    return;
  }

  if (diamond::engine::OrigamiFileVersionWarningMinimumToUpdate > 0) {
    NSAlert *alert = [NSAlert alertWithError:error];
    alert.messageText =
      NSLocalizedString(@"Component Libraries need to be updated", @"File or user library is outdated");
    alert.informativeText = NSLocalizedString(
      @"Some of your components will become outdated soon. Please update your libraries to ensure compatibility with the latest version of Origami.",
      @"Users should open and re-save their component libraries to migrate/update them.");
    alert.alertStyle = NSAlertStyleCritical;
    [alert addButtonWithTitle:NSLocalizedString(@"Update Libraries\u2026", nil)];
    [alert addButtonWithTitle:NSLocalizedString(@"Learn More", nil)];
    [alert addButtonWithTitle:NSLocalizedString(@"Dismiss", nil)];
    alert.showsSuppressionButton = true;
    auto __weak weakSelf = self;
    [alert
      beginSheetModalForWindow:[self _welcomeWindowGetOrCreate]
             completionHandler:^(NSModalResponse response) {
               if (auto strongSelf = weakSelf) {
                 if (response == NSAlertFirstButtonReturn) {
                   [strongSelf welcomeWindowOpenComponentsPreferencesWithLocalLibraries:YES];
                 } else if (response == NSAlertSecondButtonReturn) {
                   NSURL *const redirect = DEHelpLinks.provider.componentUpgradeLearnMoreURL
                     ?: [NSURL
                          URLWithString:@"https://www.facebook.com/groups/origami.community/posts/6970776623021160/"];
                   [[NSWorkspace sharedWorkspace] openURL:redirect];
                 }

                 if (alert.suppressionButton.state == NSControlStateValueOn) {
                   [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kComponentUpgradeAlertSuppressionKey];
                 }
               }
             }];
  }
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
  // NOTE: Only do things here that could happen after a document loads.

#if !defined(DEBUG) && !defined(PROFILE)
  dispatch_async(dispatch_get_main_queue(), ^{
    PFMoveToApplicationsFolderIfNecessary();
  });
#endif

  // Register the available AI generation providers. Which providers exist is
  // determined by the installer implementation linked into this build.
  [DEAIGenerationProviderInstaller installIntoRegistry:[DEAIGenerationRequestTargetProviderRegistry sharedRegistry]];

  [[DEUpdateManager sharedInstance] applicationFinishedLaunching];

  // By default we use the screen color profile, only when the settings override this, we use sRGB.
  if (!DEPreferences.colorProfileScreen) {
    [[DRMainColorSpace deviceColorSpace] useGenericColorSpace];
  }

  _deviceDiscoveryServiceMenuManager = [[DEDeviceDiscoveryServiceMenuManager alloc] initWithMenu:_deviceServicesMenu];

  _mcpServerController =
    [[DEMCPServerController alloc] initWithDocumentController:[DEDocumentController sharedDocumentController]];
  [_mcpServerController start];

  [[DEFalcoAnalytics sharedAnalytics] logPreferenceSnapshot:DEPreferences.analyticsSnapshot];
}

- (void)applicationDidBecomeActive:(NSNotification *)notification
{
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.AppActive
                                           userInfo:NSApplication.lifecycleEventUserInfo];

  [DECrashManager applicationDidBecomeActive];
}

- (void)applicationDidResignActive:(NSNotification *)notification
{
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.AppInactive
                                           userInfo:NSApplication.lifecycleEventUserInfo];

  [DECrashManager applicationDidResignActive];
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
  // Documents have asked about theirs by now. The device builder is no document, so it asks here.
  for (NSWindow *window in sender.windows) {
    if ([window.windowController isKindOfClass:[DEDeviceBuilderWindowController class]] &&
        [(DEDeviceBuilderWindowController *)window.windowController askAboutUnsavedChanges:^(BOOL proceed) {
          [sender replyToApplicationShouldTerminate:proceed];
        }]) {
      return NSTerminateLater;
    }
  }
  return NSTerminateNow;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
  {
    // Allow all documents to perform teardown before we terminate.
    auto *const dc = [DEDocumentController sharedDocumentController];
    for (DEDocument *const document in dc.documents) {
      [document tearDown];
    }
  }

  [_mcpServerController stop];

  [[DEAppAppearanceManager sharedInstance] endMonitoring];

  [_componentStore removeComponentStoreObserver:self];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.AppClose
                                           userInfo:NSApplication.lifecycleEventUserInfo];
}

// NB: Both of these methods are required to correctly re-open the welcome window after closing an untitled document.
- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)sender
{
  // We show the welcome window instead of an untitled file on start.
  [self showWelcomeWindow:self];
  return NO;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)hasVisibleWindows
{
  /**
   *  hasVisibleWindows doesn't actually work for us because we have hacky windows for autocomplete and overlays, so we'll do it manually.a
   *  We only re-open the welcome window if there's no editor window and no welcome window.
   */
  if ([sender.windows de_firstObjectPassingTest:^BOOL(NSWindow *window, NSUInteger idx, BOOL *stop) {
        return ([window isKindOfClass:[DEEditorWindow class]] || [window isKindOfClass:[DEWelcomeWindow class]]);
      }] == nil) {
    [self showWelcomeWindow:self];
    return YES;
  }
  return NO;
}

- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent
{
  NSURL *const url =
    DEURLFromStringRejectingInvalidCharacters([event paramDescriptorForKeyword:keyDirectObject].stringValue);
  if ([url.scheme isEqualToString:NSBundle.mainBundle.origamiStudioURLScheme]) {
    NSURLComponents *const components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];

    NSArray<NSString *> *pathComponents = [components.path componentsSeparatedByString:@"/"];
    if (pathComponents.count > 0 && pathComponents.firstObject.length == 0) {
      pathComponents = [pathComponents subarrayWithRange:NSMakeRange(1, pathComponents.count - 1)];
    }

    NSMutableDictionary<NSString *, NSString *> *queryItems =
      [NSMutableDictionary dictionaryWithCapacity:components.queryItems.count];
    for (NSURLQueryItem *item in components.queryItems) {
      queryItems[item.name] = item.value;
    }

    [self _handleOrigamiStudioURLWithHost:components.host pathComponents:pathComponents queryItems:queryItems];
  } else if (IsOrigamiRemoteFileScheme([url scheme])) {
    NSURL *downloads = [[[NSFileManager defaultManager] URLsForDirectory:NSDownloadsDirectory
                                                               inDomains:NSUserDomainMask] objectAtIndex:0];

    _compositionDownloadController = [DCompositionDownloadController
                      startDownloadWithURL:url
                      folderForComposition:downloads
                             finalFileName:nil
            downloadSourceIsAlreadyTrusted:NO
                 pixelcloudFileURLResolver:DEPixelcloud.provider.downloadURLResolver
      downloadCompletionHandlerOnMainQueue:^(NSURL *fileLocation, NSError *error) {
        if (!error) {
          [[NSDocumentController sharedDocumentController]
            openDocumentWithContentsOfURL:fileLocation
                                  display:YES
                        completionHandler:^(NSDocument *document, BOOL documentWasAlreadyOpen, NSError *openError) {
                          if (openError) {
                            [[NSAlert alertWithError:openError] runModal];
                          }
                        }];
        }
      }];
  } else if ([url.scheme isEqualToString:@"origami-template"]) {
    NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
    components.scheme = @"file";
    auto __weak weakSelf = self;
    const auto dc = [DEDocumentController sharedDocumentController];
    [dc newDocumentFromTemplateWithURL:[components URL] sender:weakSelf];
  }
}

- (void)_handleOrigamiStudioURLWithHost:(NSString *)host
                         pathComponents:(NSArray<NSString *> *)pathComponents
                             queryItems:(NSDictionary<NSString *, NSString *> *)queryItems
{
  if ([host isEqualToString:@"store"]) {
    if ([pathComponents[0] isEqualToString:@"library"]) {
      NSString *const libraryID = queryItems[@"id"];
      if (libraryID.length) {
        // origami-studio://store/library/?id=UUID
        [self showWelcomeWindowComponentStoreLibraryWithID:libraryID];
      }
    }
  } else if ([host isEqualToString:@"licenses"]) {
    // origami-studio://licenses
    [self showLicenses];
  } else if ([host isEqualToString:@"focus"]) {
    // origami-studio://focus?id=<id>&type=<layer|patch>
    // origami-studio://focus?ids=<id1>,<id2>,<id3>&type=<layer|patch>
    [self _handleFocusDeepLinkWithQueryItems:queryItems];
  }
}

- (DEIdentifier)_parseIdentifierFromString:(NSString *)idString error:(NSError **)error
{
  if (!idString || idString.length == 0) {
    if (error) {
      *error = [NSError errorWithDomain:@"DEAppDelegateDeepLinkErrorDomain"
                                   code:1
                               userInfo:@{NSLocalizedDescriptionKey : @"Empty identifier string"}];
    }
    return 0;
  }

  const char *encodingString = [idString cStringUsingEncoding:NSUTF8StringEncoding];
  if (encodingString == nil) {
    if (error) {
      *error = [NSError errorWithDomain:@"DEAppDelegateDeepLinkErrorDomain"
                                   code:2
                               userInfo:@{NSLocalizedDescriptionKey : @"Failed to encode identifier string"}];
    }
    return 0;
  }

  DEIdentifier identifierValue;
  try {
    identifierValue = std::stoull(std::string(encodingString));
  } catch (const std::exception &e) {
    NSLog(@"[DeepLink] Failed to parse identifier '%@': %s", idString, e.what());
    if (error) {
      *error = [NSError
        errorWithDomain:@"DEAppDelegateDeepLinkErrorDomain"
                   code:3
               userInfo:@{NSLocalizedDescriptionKey : [NSString stringWithFormat:@"Invalid identifier: %@", idString]}];
    }
    return 0;
  }

  return identifierValue;
}

- (void)_handleFocusDeepLinkWithQueryItems:(NSDictionary<NSString *, NSString *> *)queryItems
{
  // Get the current document
  DEDocumentController *documentController = [DEDocumentController sharedDocumentController];
  DEDocument *currentDocument = documentController.currentDocument;

  if (!currentDocument) {
    DLogDebug(@"No open document to focus on");
    return;
  }

  // Get the editor interface
  DEEditorViewController *editorInterface = nil;
  for (NSWindowController *windowController in currentDocument.windowControllers) {
    if (DESafeCastToClass(windowController.window, DEEditorWindow)) {
      editorInterface = DESafeCastToClass(windowController.contentViewController, DEEditorViewController);
      break;
    }
  }

  if (!editorInterface) {
    DLogDebug(@"No editor interface found");
    return;
  }

  // Parse query parameters
  NSString *singleID = queryItems[@"id"];
  NSString *multipleIDs = queryItems[@"ids"];

  // Collect patch/layer identifiers
  NSMutableArray<NSNumber *> *identifiers = [NSMutableArray array];

  if (singleID) {
    NSError *error = nil;
    DEIdentifier identifier = [self _parseIdentifierFromString:singleID error:&error];
    if (identifier != 0) {
      [identifiers addObject:@(identifier)];
    } else if (error) {
      DLogDebug(@"Failed to parse identifier: %@", error.localizedDescription);
    }
  } else if (multipleIDs) {
    NSArray<NSString *> *idStrings = [multipleIDs componentsSeparatedByString:@","];
    for (NSString *idString in idStrings) {
      NSString *trimmedID = [idString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      NSError *error = nil;
      DEIdentifier identifier = [self _parseIdentifierFromString:trimmedID error:&error];
      if (identifier != 0) {
        [identifiers addObject:@(identifier)];
      } else if (error) {
        DLogDebug(@"Failed to parse identifier: %@", error.localizedDescription);
      }
    }
  }

  if (identifiers.count == 0) {
    DLogDebug(@"No valid identifiers found in deep link");
    return;
  }

  // Determine the focus type
  BOOL isLayer = NO;

  // Auto-detect: check if the first identifier exists as a layer
  DEIdentifier firstIdentifier = [identifiers.firstObject unsignedLongLongValue];
  DEPatchContainer *currentContainer = editorInterface.editor.currentContainer;
  if (!currentContainer) {
    // No current container indicates editor is not in a valid state
    DLogDebug(@"No current container found, cannot focus on identifiers");
    return;
  }

  DEPatchInstance *instance = [currentContainer.patchGraph findPatchWithIdentifier:firstIdentifier];
  if (instance) {
    isLayer = [instance isLayer];
    DLogDebug(@"Auto-detected type: %@", isLayer ? @"layer" : @"patch");
  } else {
    DLogDebug(@"Could not find identifier %llu", firstIdentifier);
    return;
  }

  [editorInterface.view.window makeKeyAndOrderFront:nil];

  // Set focus on the specified patches/layers
  if (isLayer) {
    // Focus on layers
    [editorInterface.editor setFocus:[DEEditorFocus layerPatches:identifiers]
                 andSelectedRenderer:[editorInterface canvasStateForLayers:identifiers]];
  } else {
    // Focus on patches (graph patches) - ensure patch editor is visible first
    [editorInterface showPatchEditorIfNeeded];
    [editorInterface.editor setFocus:[DEEditorFocus graphPatches:identifiers] andSelectedRenderer:DEIdentifierInvalid];
  }

  DLogDebug(@"Focused on %@ with IDs: %@", isLayer ? @"layers" : @"patches", identifiers);
}

- (IBAction)showHelp:(id)sender
{
  [[NSWorkspace sharedWorkspace] openURL:[NSURL websiteDocumentationURL]];
}

- (IBAction)showPreferences:(id)sender
{
  [self.settingsWindowController.window makeKeyAndOrderFront:nil];
}

- (void)showLicenses
{
  if (!_licensesWindowController) {
    _licensesWindowController = [DELicensesWindowController new];
  }
  [_licensesWindowController.window makeKeyAndOrderFront:self];
}

- (IBAction)showAboutWindow:(id)sender
{
  if (!_aboutWindowController) {
    _aboutWindowController = [DEAboutWindowController new];
    [_aboutWindowController.window center];
  }
  [_aboutWindowController.window makeKeyAndOrderFront:self];
}

- (IBAction)enterUpgradeFlow:(id)sender
{
  for (NSWindowController *windowController in
       [[[NSDocumentController sharedDocumentController] currentDocument] windowControllers]) {
    if (DESafeCastToClass(windowController.window, DEEditorWindow)) {
      [(DEEditorViewController *)[windowController.window contentViewController]
        showUpgradeSheet:DEUpgradeEntrypointComponentMenu];
    }
  }
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem
{
  SEL action = menuItem.action;

  // Preferences
  if (action == @selector(showPreferences:)) {
    // Avoid showing preferences when recording since Command+Comma is close to Command+Period and we'll
    // end up recording the preference window.
    return ![DERecordController isInRecordMode];
  }
  // Helper
  else if ([DEAppDebugMenuHelper validateMenuItem:menuItem]) {
    return YES;
  }

  if (action == @selector(debugChangeLogLevel:)) {
    if ([menuItem.identifier isEqualToString:@"change_log_level"]) {
#ifndef ENABLE_LOGGING
      menuItem.hidden = YES;
#endif
    } else {
#ifdef ENABLE_LOGGING
      DLogLevel currentLevel = DLogGetDefaultLevel();
      DLogLevel levelForMenuItem = [self _logLevelForIdentifier:menuItem.identifier];
      if (currentLevel == levelForMenuItem) {
        [menuItem setState:NSControlStateValueOn];
      } else {
        [menuItem setState:NSControlStateValueOff];
      }
#endif
    }
  }

  // Hide Component Upgrade items from menu if there are no updates available
  if ([menuItem.title isEqualToString:@"Review Component Updates"]) {
    BOOL hideUpgradeItems = YES;
    for (NSWindowController *windowController in
         [[[NSDocumentController sharedDocumentController] currentDocument] windowControllers]) {
      if (DESafeCastToClass(windowController.window, DEEditorWindow)) {
        hideUpgradeItems =
          ![(DEEditorViewController *)[windowController.window contentViewController] documentHasUpgrades];
      }
    }

    // items without actions don't get validated, so we hide or show the non-interactable items for component updates here
    NSMenu *menu = [[NSApp mainMenu] itemWithTitle:@"Component"].submenu;
    if (NSMenuItem *separatorItem = [menu itemWithTitle:@"Component Update Divider"]) {
      separatorItem.hidden = hideUpgradeItems;
    }
    if (NSMenuItem *descriptionItem = [menu itemWithTitle:@"Component Update Available"]) {
      descriptionItem.hidden = hideUpgradeItems;
    }
    menuItem.hidden = hideUpgradeItems;
  }

  // Hide Component Store from menu if it is unavailable
  if ([menuItem.title isEqualToString:@"Component Store"]) {
    menuItem.hidden = !_componentStore.componentStoreIsAvailable;
  }

  return YES;
}

#if ENABLE_LOGGING
- (DLogLevel)_logLevelForIdentifier:(NSString *)identifier
{
  if ([identifier isEqualToString:@"log_level_off"]) {
    return DLogLevelOff;
  } else if ([identifier isEqualToString:@"log_level_error"]) {
    return DLogLevelError;
  } else if ([identifier isEqualToString:@"log_level_warning"]) {
    return DLogLevelWarning;
  } else if ([identifier isEqualToString:@"log_level_info"]) {
    return DLogLevelInfo;
  } else if ([identifier isEqualToString:@"log_level_debug"]) {
    return DLogLevelDebug;
  } else if ([identifier isEqualToString:@"log_level_verbose"]) {
    return DLogLevelVerbose;
  } else {
    return DLogLevelDebug;
  }
}

#endif

#pragma mark - Debug

- (IBAction)debugChangeLogLevel:(NSMenuItem *)menuItem
{
#ifdef ENABLE_LOGGING
  DLogLevel levelToSet = [self _logLevelForIdentifier:menuItem.identifier];
  DLogSetDefaultLevel(levelToSet);
#endif
}

- (IBAction)showDebugConsole:(id)sender
{
  if (!_debugConsoleWindow) {
    _debugConsoleWindow = [DEDebugConsoleHostWindow new];
    _debugConsoleWindow.title = NSLocalizedString(@"Debug Console", @"Title of the entire debug console");
    [_debugConsoleWindow center];
  }
  [_debugConsoleWindow makeKeyAndOrderFront:self];
}

#pragma mark NSWindowDelegate

- (BOOL)windowShouldClose:(NSWindow *)window
{
  if (window == _docsWindow) {
    _docsWindow = nil;
  }

  return YES;
}

#pragma mark - NSUserNotificationCenterDelegate

- (BOOL)userNotificationCenter:(NSUserNotificationCenter *)center
     shouldPresentNotification:(NSUserNotification *)notification
{
  return YES;
}

- (void)userNotificationCenter:(NSUserNotificationCenter *)center
       didActivateNotification:(NSUserNotification *)notification
{
  NSString *urlString = notification.userInfo[@"url"];
  if (urlString) {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:urlString]];
  }
}

#pragma mark - Device Builder

- (IBAction)showDeviceBuilder:(id)sender
{
  // Not from a document, so no "Use in Document".
  DEDeviceBuilderWindowController *builder = [DEDeviceBuilderWindowController sharedController];
  builder.useDeviceHandler = nil;
  [builder showWindow:sender];
}

#pragma mark - Welcome Window

- (IBAction)showWelcomeWindow:(id)sender
{
  [self _welcomeWindowGetOrCreate];
  [self _welcomeWindowShow];
}

- (IBAction)showGettingStartedSectionItem:(id)sender
{
  // if not an NSMenuItem/NSButton, default to Patterns index
  DEWelcomeWindowGettingStartedItem item = DEWelcomeWindowGettingStartedItemPatterns;
  if ([sender isKindOfClass:[NSMenuItem class]] || [sender isKindOfClass:[NSButton class]]) {
    item = (DEWelcomeWindowGettingStartedItem)[(NSControl *)sender tag];
  }

  [self _welcomeWindowShowGettingStartedSectionItem:item];
}

- (void)_welcomeWindowShowGettingStartedSectionItem:(DEWelcomeWindowGettingStartedItem)item
{
  NSWindow *welcomeWindow = [self _welcomeWindowGetOrCreate];

  // Make sure to have the correct section selected before showing to avoid window flicker
  DEWelcomeWindowViewController *wwvc =
    DESafeCastToClass(welcomeWindow.contentViewController, DEWelcomeWindowViewController);
  [wwvc selectGettingStartedSectionItem:item];

  [self _welcomeWindowShow];
}

- (DEWelcomeWindow *)_welcomeWindowGetOrCreate
{
  if (!_welcomeWindowController || !_welcomeWindowController.window) {
    _welcomeWindowController = [[DEWelcomeWindowController alloc] initWithDelegate:self];
  }
  auto *welcomeWindow = DESafeCastToClass(_welcomeWindowController.window, DEWelcomeWindow);
  DEReportMustFixIfNil(welcomeWindow, @"Failed to get or create welcome window to show to user.");
  return welcomeWindow;
}

- (void)_welcomeWindowShow
{
  [_welcomeWindowController showWindow:self];
}

#pragma mark - DEWelcomeWindowManager

- (void)showWelcomeWindowComponentStore
{
  if (!_componentStore.componentStoreIsAvailable) {
    return;
  }
  [self _welcomeWindowShowGettingStartedSectionItem:DEWelcomeWindowGettingStartedItemComponentStore];
}

- (void)showWelcomeWindowComponentStoreLibraryWithID:(NSString *)libraryID
{
  if (!_componentStore.componentStoreIsAvailable) {
    return;
  }
  [self _welcomeWindowGetOrCreate];

  NSWindow *welcomeWindow = [self _welcomeWindowGetOrCreate];

  // Make sure to have the correct section selected before showing to avoid window flicker
  DEWelcomeWindowViewController *wwvc =
    DESafeCastToClass(welcomeWindow.contentViewController, DEWelcomeWindowViewController);
  [wwvc selectGettingStartedSectionItem:DEWelcomeWindowGettingStartedItemComponentStore];
  [wwvc showComponentLibraryWithIdentifier:libraryID];

  [self _welcomeWindowShow];
}

#pragma mark - DEWelcomeWindowDelegate

- (void)performWelcomeWindowAction:(void (^)())action automaticallyCloseWindow:(BOOL)automaticallyCloseWindow
{
  NSParameterAssert(action);

  // Dispatch to allow for the welcome window to update its UI
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    action();
    if (automaticallyCloseWindow) {
      [self->_welcomeWindowController.window close];
    }
  });
}

- (void)welcomeWindow:(NSWindow *)window didOpenRecentURL:(NSURL *)URL
{
  [self
    performWelcomeWindowAction:^{
      [[NSDocumentController sharedDocumentController]
        openDocumentWithContentsOfURL:URL
                              display:YES
                    completionHandler:^(NSDocument *document, BOOL documentWasAlreadyOpen, NSError *error) {
                      [window close];
                    }];
    }
      automaticallyCloseWindow:NO];
}

- (void)welcomeWindowDidOpenOtherDocument:(NSWindow *)window
{
  [self
    performWelcomeWindowAction:^{
      [[NSDocumentController sharedDocumentController] beginOpenPanelWithCompletionHandler:^(NSArray<NSURL *> *URLs) {
        if (URLs.count == 0) {
          return;
        }

        for (NSURL *URL in URLs) {
          [[NSDocumentController sharedDocumentController]
            openDocumentWithContentsOfURL:URL
                                  display:YES
                        completionHandler:^(NSDocument *document, BOOL documentWasAlreadyOpen, NSError *error) {
                          // Close the window when the last document has opened
                          if ([URL isEqual:URLs.lastObject]) {
                            [window close];
                          }
                        }];
        }
      }];
    }
      automaticallyCloseWindow:NO];
}

- (void)welcomeWindow:(NSWindow *)window didCreateNewDocumentWithDeviceKey:(NSString *)deviceKey
{
  auto __weak weakSelf = self;
  [self
    performWelcomeWindowAction:^{
      const auto dc = [DEDocumentController sharedDocumentController];
      [dc newDocumentFromTemplateWithDeviceKey:deviceKey sender:weakSelf];
    }
      automaticallyCloseWindow:YES];
}

- (void)welcomeWindow:(NSWindow *)window didCreateNewDocumentTemplateWithURL:(NSURL *)URL
{
  auto __weak weakSelf = self;
  [self
    performWelcomeWindowAction:^{
      const auto dc = [DEDocumentController sharedDocumentController];
      [dc newDocumentFromTemplateWithURL:URL sender:weakSelf];
    }
      automaticallyCloseWindow:YES];
}

- (void)welcomeWindowOpenComponentsPreferencesWithLocalLibraries:(BOOL)openLocalLibraries
{
  if (openLocalLibraries) {
    [self.settingsWindowController openLocalLibraries];
  } else {
    [self.settingsWindowController selectWithTitle:@"Components"];
    [self.settingsWindowController.window makeKeyAndOrderFront:nil];
  }
}

- (void)welcomeWindow:(NSWindow *)window didOpenLayerPickerForItem:(DEWelcomeWindowItem *)item
{
  __block NSString *searchText;
  [item matchTemplate:nil
            component:^(DEWelcomeWindowComponentModel *_Nonnull model) {
              // TODO: This should just be passed the name for the system from the welcome window,
              // but for now, we have to do this in a roundabout way.
              NSURL *const systemURL = [self->_componentStore componentStoreGetURLForLibraryID:model.npmName];
              searchText = [DESystemInfoModel nameFromSystemInfoModelForSystemAtURL:systemURL];
            }];
  if (searchText == nil) {
    // Should not get here in theory, since all installed packages will have had their system
    // name populated; fallback to an empty search if it somehow does
    searchText = @"";
  }

  auto *const dc = [DEDocumentController sharedDocumentController];

  void (^openLayerPicker)(void) = ^void(void) {
    auto *const currentDocument = dc.documentsOrderedFrontToBack.firstObject;
    auto *const editorInterface =
      DESafeCastToClass(currentDocument.windowControllers.firstObject.contentViewController, DEEditorViewController);

    [self->_welcomeWindowController.window close];
    [editorInterface ensureEditorWindowIsKey];
    [editorInterface.layerPickerController
      showLayerPickerWithAction:DEPatchPickerActionInsert
                      andSource:SourceNameFromDEAnalyticsSource(DEAnalyticsSourceWelcomeWindow)];
    [editorInterface.layerPickerController getComponentStoreSearchResults:searchText];
  };

  // If opening a new document, wait a bit before triggering a layer picker open
  if (dc.documents.count == 0) {
    auto __weak weakSelf = self;
    [self
      performWelcomeWindowAction:^{
        if (auto strongSelf = weakSelf) {
          [dc newDocumentFromTemplateWithDeviceKey:DEDefaultDeviceKey sender:strongSelf];
        }
      }
        automaticallyCloseWindow:YES];

    dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), openLayerPicker);
  } else {
    openLayerPicker();
  }
}

- (void)updateGroupMenuWithLayoutSettings
{
  NSMenuItem *groupWithLayout = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"With Layout", nil)
                                                           action:kDECreateGroupWithLayoutSelector
                                                    keyEquivalent:@"g"];

  NSMenuItem * (^configureItemWithNoLayout)(NSMenuItem *) = nil;

  if (DEPreferences.groupsStartWithLayoutEnabled) {
    groupWithLayout.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    configureItemWithNoLayout = ^NSMenuItem *(NSMenuItem *groupNoLayout) {
      groupNoLayout.keyEquivalent = @"g";
      groupNoLayout.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
      return groupNoLayout;
    };
  } else {
    groupWithLayout.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
  }

  [_groupMenu prependItem:groupWithLayout
     beforeItemWithAction:kDECreateGroupSelector
                configure:configureItemWithNoLayout];
}

#pragma mark - Internal Menu

// NOTE: It is strongly preferred to add internal items instead of removing them to avoid their names leaking with the app.
- (void)removeInternalMenuItemsFromMainMenu:(NSMenu *)mainMenu
{
  NSMenuItem *debugMenuItem = [mainMenu itemWithTag:-1];
  if (debugMenuItem) {
    [mainMenu removeItem:debugMenuItem];
  }

  // report bug
  const auto helpMenu = [mainMenu itemWithTitle:@"Help"];
  const auto reportBug = [helpMenu.submenu itemWithTag:-1];
  if (reportBug) {
    [helpMenu.submenu removeItem:reportBug];
  }
}

- (void)_addLoginMenuItems
{
  id<DELoginProvider> const loginProvider = DELogin.provider;
  if (!loginProvider) {
    return;
  }

  NSMenu *const applicationMenu = [NSApp mainMenu].itemArray.firstObject.submenu;
  const NSInteger preferencesIndex = [applicationMenu indexOfItemWithTarget:nil andAction:@selector(showPreferences:)];
  [applicationMenu insertItem:[loginProvider newApplicationMenuItem] atIndex:preferencesIndex + 1];

  [_debugMenu addItem:[loginProvider newDebugMenuItem]];
}

#pragma mark - DESettingsWindowController

- (DESettingsWindowController *)settingsWindowController
{
  if (_settingsWindowController == nil) {
    _settingsWindowController = [[DESettingsWindowController alloc]
      initWithEditablePreferences:DEEditablePreference.editablePreferenceCategoriesByIdentifier];
    [_settingsWindowController.window center];
  }
  return _settingsWindowController;
}

#pragma mark - DEDocumentControllerDelegate

- (void)documentControllerWillCreateOrOpenDocument:(DEDocumentController *)documentController
{
  [_welcomeWindowController close];
  _welcomeWindowController = nil;
}

- (void)documentControllerDidCloseDocument:(DEDocumentController *)documentController
{
  // If all documents are closed, reopen the welcome window.
  if (documentController.documents.count == 0) {
    [self showWelcomeWindow:documentController];
  }
}

#pragma mark - DEComponentStoreObserver

- (void)componentStore:(id<DEComponentStore>)componentStore
  didUpdateAllAvailableLibraries:(NSArray<DEComponentStoreLibrary *> *)libraries
{
}

- (void)componentStore:(id<DEComponentStore>)componentStore didInstallLibraryAtURL:(NSURL *)libraryURL
{
  [self _updatedInstalledLibrariesAtURLs:@[ libraryURL ]];
}

- (void)componentStore:(id<DEComponentStore>)componentStore
  didUpdateInstalledLibrariesAtURLs:(NSArray<NSURL *> *)libraryURLs
{
  [self _updatedInstalledLibrariesAtURLs:libraryURLs];
}

- (void)_updatedInstalledLibrariesAtURLs:(NSArray<NSURL *> *)libraryURLs
{
  // Register and load/reload all the installed/updated libraries.
  dispatch_group_t group = dispatch_group_create();
  for (NSURL *libraryURL in libraryURLs) {
    [[DESharedPatchLibrary sharedLibrary] addComponentStoreSourceWithBaseURL:libraryURL];

    dispatch_group_enter(group);
    [[DESharedPatchLoader sharedLoader] loadSystemDocumentAtURL:libraryURL
                                                     completion:^(NSArray<NSError *> *errors) {
                                                       dispatch_group_leave(group);
                                                     }];
  }

  // Once loaded, notify all the documents about updated libraries.
  dispatch_group_notify(group, dispatch_get_main_queue(), ^{
    DECReportMustFixIfNotMainThread();
    for (DEDocument *document in [[DEDocumentController sharedDocumentController] documents]) {
      DEEditorViewController *editorInterface =
        DESafeCastToClass(document.windowControllers.firstObject.contentViewController, DEEditorViewController);
      [editorInterface externalComponentsAvailable:libraryURLs.count];
    }

    if (libraryURLs.count) {
      [[NSNotificationCenter defaultCenter] postNotificationName:NSNotification.DESystemUpdatedNotification object:nil];
    }
  });
}

#pragma mark - DEPreferenceComponentStoreButtonDelegate

- (void)showComponentStore:(id)sender
{
  [self showWelcomeWindowComponentStore];
}

@end
