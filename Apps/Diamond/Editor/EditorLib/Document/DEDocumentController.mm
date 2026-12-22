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

#import "DEDocumentController.h"

#import <Common/DDocument.h>
#import <Common/DPlatforms.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEDocument+DEAnalytics.h>
#import <EditorLib/DEDocument+Testing.h>
#import <EditorLib/DETemplateRecipe.h>
#import <HelpLinksCore/DEHelpLinks.h>
#import <HelpLinksCore/DEHelpLinksProvider.h>
#import <PixelcloudPreferences/DEPixelcloudPreferences.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSError+DEAdditions.h>

@interface NSDocumentController (Private)
- (BOOL)_hasOverrideForSelector:(SEL)selector;
@end

@implementation DEDocumentController {
  NSHashTable<id<DEDocumentControllerDocumentObserver>> *_observers;
  NSCountedSet<NSURL *> *_openingScratchURLs;
  BOOL _isDuplicatingATemplate;
}

- (BOOL)_hasOverrideForSelector:(SEL)selector
{
  // If we override this method then NSApplicationDelegate - applicationShouldOpenUntitledFile: doesn't get called.
  // We use this hook to show the welcome window when clicking the dock icon. Thanks AppKit!
  if (selector == @selector(openDocumentWithContentsOfURL:display:completionHandler:)) {
    return NO;
  }
  return [super _hasOverrideForSelector:selector];
}

- (instancetype)init
{
  self = [super init];
  if (self) {
    _lastUsedDeviceKey = DEDefaultDeviceKey;
    _observers = [NSHashTable weakObjectsHashTable];
    _openingScratchURLs = [NSCountedSet new];
    _documentRegistry = [DEDocumentRegistry new];
  }
  return self;
}

+ (DEDocumentController *)sharedDocumentController
{
  return [super sharedDocumentController];
}

// Overridden so that we can load from templates when using Command+N.
- (IBAction)newDocument:(id)sender
{
  [self newDocumentFromTemplateWithDeviceKey:_lastUsedDeviceKey sender:sender];
}

#pragma mark - Template

static NSURL *DETemplateURLForDeviceKey(NSString *deviceKey)
{
  auto bundle = [NSBundle bundleForClass:DEDocument.class];
  if ([deviceKey hasPrefix:@"Mac"]) {
    return [bundle URLForResource:@"macOS" withExtension:@"origami" subdirectory:@"Templates"];
  } else if ([deviceKey hasPrefix:@"Nexus"]) {
    return [bundle URLForResource:@"Android" withExtension:@"origami" subdirectory:@"Templates"];
  } else {
    return [bundle URLForResource:@"iOS" withExtension:@"origami" subdirectory:@"Templates"];
  }
}

NSArray<NSURL *> *DEAllDocumentTemplatesURL(void)
{
  return @[
    DETemplateURLForDeviceKey(DEDefaultiOSDeviceKey),
    DETemplateURLForDeviceKey(DEDefaultAndroidDeviceKey),
    DETemplateURLForDeviceKey(DEDefaultMacOSDeviceKey),
  ];
}

- (void)newDocumentFromTemplateWithURL:(NSURL *)templateURL sender:(nullable id)sender
{
  [self _newDocumentFromTemplateWithDeviceKey:nil templateURL:templateURL sender:sender];
}

- (void)newDocumentFromTemplateWithDeviceKey:(nullable NSString *)deviceKey sender:(nullable id)sender
{
  [self _newDocumentFromTemplateWithDeviceKey:deviceKey templateURL:DETemplateURLForDeviceKey(deviceKey) sender:sender];
}

- (void)_newDocumentFromTemplateWithDeviceKey:(nullable NSString *)deviceKey
                                  templateURL:(nullable NSURL *)templateURL
                                       sender:(nullable id)sender
{
  [self.delegate documentControllerWillCreateOrOpenDocument:self];

  // If no templateURL, then just fallback to default new document logic.
  if (!templateURL) {
    [super newDocument:sender];
    return;
  }

  // Flag that we are duplicating a template right now so that we will not log this as
  // a regular user duplication event.
  _isDuplicatingATemplate = YES;
  NSError *error = nil;
  DEDocument *const document = [self duplicateDocumentWithContentsOfURL:templateURL
                                                                copying:YES
                                                            displayName:nil
                                                                  error:&error];
  _isDuplicatingATemplate = NO;

  if (document) {
    document.isLoadingFromTemplate = YES;

    auto __weak weakSelf = self;
    document.readingCompletion = ^(DEDocument *loadedDocument) {
      if (auto strongSelf = weakSelf) {
        const auto recipeUrl = DETemplateRecipeURLForTemplateURL(templateURL);
        if (recipeUrl) {
          if (const auto templateRecipe = [[DETemplateRecipe alloc] initWithContentsOfURL:recipeUrl]) {
            [templateRecipe applyToDocument:loadedDocument
                                 completion:^{
                                   [loadedDocument forceAutosaveAndResetChangeCount];
                                 }];
          }
        }

        if (deviceKey) {
          strongSelf->_lastUsedDeviceKey = deviceKey;
        }
      }
    };
  } else {
    if (error) {
      [self presentError:error];
    }
    if (deviceKey != nil) {
      DEReportMustFix(@"Failed to read the template %@ for the deviceKey %@; Error: %@", templateURL, deviceKey, error);
    } else {
      DEReportMustFix(@"Failed to read the template %@; Error: %@", templateURL, error);
    }
  }
}

- (void)reopenDocumentForURL:(NSURL *)urlOrNil
           withContentsOfURL:(NSURL *)contentsURL
                     display:(BOOL)displayDocument
           completionHandler:(void (^)(NSDocument *_Nullable, BOOL, NSError *_Nullable))completionHandler
{
  if ([self checkIfDeprecatedSystemMakerDocument:urlOrNil]) {
    completionHandler(nil, NO, nil);
    return;
  }

  [super reopenDocumentForURL:urlOrNil
            withContentsOfURL:contentsURL
                      display:displayDocument
            completionHandler:completionHandler];
}

- (void)openDocumentWithContentsOfURL:(NSURL *)url
                              display:(BOOL)displayDocument
                    completionHandler:(void (^)(NSDocument *__nullable document,
                                                BOOL documentWasAlreadyOpen,
                                                NSError *__nullable error))completionHandler
{
  if ([self checkIfDeprecatedSystemMakerDocument:url]) {
    completionHandler(nil, NO, nil);
    return;
  }

  [self.delegate documentControllerWillCreateOrOpenDocument:self];

  // When opening documents, close any new unsaved documents that do not have edits.
  [self.documents enumerateObjectsUsingBlock:^(NSDocument *document, NSUInteger idx, BOOL *stop) {
    if (document.isDraft && !document.isDocumentEdited) {
      [document close];
    }
  }];

  [super openDocumentWithContentsOfURL:url display:displayDocument completionHandler:completionHandler];
}

- (void)openScratchDocumentWithContentsOfURL:(NSURL *)url
                           completionHandler:
                             (void (^)(NSDocument *_Nullable, BOOL, NSError *_Nullable))completionHandler
{
  // Don't change the policy of an already-open document or record another open for it.
  if (NSDocument *const document = [self documentForURL:url]) {
    [document showWindows];
    completionHandler(document, YES, nil);
    return;
  }

  NSURL *const recentURL = url.URLByStandardizingPath.URLByResolvingSymlinksInPath ?: url;
  [_openingScratchURLs addObject:recentURL];
  [self.delegate documentControllerWillCreateOrOpenDocument:self];
  // Use AppKit's coordinated open, but don't close any untitled documents when opening a scratch file.
  [super openDocumentWithContentsOfURL:url
                               display:YES
                     completionHandler:^(NSDocument *_Nullable opened, BOOL alreadyOpen, NSError *_Nullable error) {
                       [self->_openingScratchURLs removeObject:recentURL];
                       completionHandler(opened, alreadyOpen, error);
                     }];
}

#pragma mark - Open Recent

- (void)noteNewRecentDocument:(NSDocument *)document
{
  if (DESafeCastToClass(document, DEDocument).omitsFromRecentDocuments) {
    return;
  }
  [super noteNewRecentDocument:document];
}

- (void)noteNewRecentDocumentURL:(NSURL *)url
{
  NSURL *const recentURL = url.URLByStandardizingPath.URLByResolvingSymlinksInPath;
  if (recentURL && [_openingScratchURLs containsObject:recentURL]) {
    return;
  }
  // Some AppKit paths supply just a URL. Save As may supply the destination before fileURL changes.
  for (NSDocument *document in self.documents) {
    DEDocument *const origamiDocument = DESafeCastToClass(document, DEDocument);
    if (origamiDocument.omitsFromRecentDocuments &&
        ([recentURL isEqual:document.fileURL.URLByStandardizingPath.URLByResolvingSymlinksInPath] ||
         [origamiDocument isSavingToURL:url])) {
      return;
    }
  }
  [super noteNewRecentDocumentURL:url];
}

- (BOOL)checkIfDeprecatedSystemMakerDocument:(nullable NSURL *)url
{
  if (![url.pathExtension isEqualToString:@"origami-system-maker"]) {
    return NO;
  }

  // The old .origami-system-maker file is deprecated, but we still register to open it so that we can
  // fail to load and present this alert with how to migrate. If this has been around for a year, you
  // can probably remove this and any further traces of this file type in the codebase.
  const NSModalResponse response = [[NSAlert
         alertWithMessageText:NSLocalizedString(@"System Maker File Deprecated", nil)
                defaultButton:NSLocalizedString(@"OK",
                                                @"Button title that dismisses the deprecated System Maker file alert")
              alternateButton:NSLocalizedString(@"Previous Studio Versions", nil)
                  otherButton:NSLocalizedString(@"Migration Instructions", nil)
    informativeTextWithFormat:
      NSLocalizedString(
        @"The .origami-system-maker file was deprecated in Origami Studio v147. Please migrate to the new format for managing component systems.",
        nil)] runModal];

  NSURL *urlToOpen = nil;
  if (response == NSAlertOtherReturn) {
    urlToOpen = [NSURL
      URLWithString:
        @"https://origami.design/documentation/workflow/systemcreation#migrating-from-system-maker-to-the-new-publishing-flow"];
  } else if (response == NSAlertAlternateReturn) {
    urlToOpen = DEHelpLinks.provider.previousReleasesURL ?: [NSURL URLWithString:@"https://origami.design/releases/"];
  }
  if (urlToOpen) {
    [[NSWorkspace sharedWorkspace] openURL:urlToOpen];
  }

  return YES;
}

#pragma mark - Observers

- (void)addDocumentObserver:(id<DEDocumentControllerDocumentObserver>)observer
{
  [_observers addObject:observer];
}

- (void)removeDocumentObserver:(id<DEDocumentControllerDocumentObserver>)observer
{
  [_observers removeObject:observer];
}

#pragma mark - Analytics

- (void)addDocument:(NSDocument *)document
{
  // AppKit registers a new document before showing its windows and before the open completion.
  if (_openingScratchURLs.count) {
    NSURL *const recentURL = document.fileURL.URLByStandardizingPath.URLByResolvingSymlinksInPath;
    if (recentURL && [_openingScratchURLs containsObject:recentURL]) {
      DESafeCastToClass(document, DEDocument).omitsFromRecentDocuments = YES;
    }
  }
  [super addDocument:document];
  [_documentRegistry registerDocument:document];
  for (const id<DEDocumentControllerDocumentObserver> obs in _observers.allObjects) {
    [obs documentController:self didAddDocument:document];
  }
}

- (void)removeDocument:(NSDocument *)document
{
  [super removeDocument:document];
  [_documentRegistry unregisterDocument:document];

  for (const id<DEDocumentControllerDocumentObserver> obs in _observers.allObjects) {
    [obs documentController:self didRemoveDocument:document];
  }

  [[NSNotificationCenter defaultCenter] postNotificationName:DEDocumentIsClosed object:document];

  [self.delegate documentControllerDidCloseDocument:self];
}

- (NSArray<DEDocument *> *)documentsOrderedFrontToBack
{
  // Use the apps window order and the main window of the document to determine an order.
  auto *const orderedWindows = [NSApp orderedWindows];
  NSUInteger (^documentWindowOrder)(DEDocument *) = ^(DEDocument *document) {
    auto *const documentWindow = document.windowControllers.firstObject.window;
    return documentWindow ? [orderedWindows indexOfObject:documentWindow] : NSNotFound;
  };

  // Sort all the documents by this window ordering.
  return [self.documents
    sortedArrayUsingComparator:^NSComparisonResult(DEDocument *_Nonnull document1, DEDocument *_Nonnull document2) {
      const NSUInteger windowOrder1 = documentWindowOrder(document1);
      const NSUInteger windowOrder2 = documentWindowOrder(document2);
      if (windowOrder1 < windowOrder2) {
        return NSOrderedAscending;
      } else if (windowOrder1 > windowOrder2) {
        return NSOrderedDescending;
      } else {
        return NSOrderedSame;
      }
    }];
}

@end
