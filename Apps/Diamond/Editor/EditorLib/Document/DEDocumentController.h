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
#import <DEDevice/DEDeviceLibrary.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentRegistry.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@class DEDocumentController;
@protocol DEDocumentControllerDocumentObserver;

@protocol DEDocumentControllerDelegate <NSObject>

// Called to inform delegate that welcome window must be closed if it's shown
- (void)documentControllerWillCreateOrOpenDocument:(DEDocumentController *)documentController;
- (void)documentControllerDidCloseDocument:(DEDocumentController *)documentController;

@end

@interface DEDocumentController : NSDocumentController

D_INIT_AND_NEW_UNAVAILABLE

/// Cast type of class method here to avoid casting everywhere else.
+ (DEDocumentController *)sharedDocumentController;

/// Creates a new document using the template associated with the deviceKey.
- (void)newDocumentFromTemplateWithDeviceKey:(nullable NSString *)deviceKey sender:(nullable id)sender;

- (void)newDocumentFromTemplateWithURL:(NSURL *)URL sender:(nullable id)sender;

/// Opens and shows a scratch file without adding its document instance to Open Recent.
/// If the document is already open, its existing policy is left unchanged.
- (void)openScratchDocumentWithContentsOfURL:(NSURL *)url
                           completionHandler:
                             (void (^)(NSDocument *_Nullable, BOOL, NSError *_Nullable))completionHandler;

/// The last device key that was used for opening a document.
@property (nonatomic, readwrite, copy) NSString *lastUsedDeviceKey;

/// The main window controller Class used by the document.
@property (nonatomic, readwrite, copy) Class<DEDocumentDelegate> windowControllerClass;

@property (nonatomic, weak) id<DEDocumentControllerDelegate> delegate;

/// Helper to return the documents in screen order from front to back.
@property (nonatomic, readonly, copy) NSArray<DEDocument *> *documentsOrderedFrontToBack;

/// Every document is registered while it is open, so it has a session identifier from the moment it is added until it is removed.
@property (nonatomic, readonly) DEDocumentRegistry *documentRegistry;

#pragma mark - Observers

- (void)addDocumentObserver:(id<DEDocumentControllerDocumentObserver>)observer;
- (void)removeDocumentObserver:(id<DEDocumentControllerDocumentObserver>)observer;

@end

@protocol DEDocumentControllerDocumentObserver <NSObject>

- (void)documentController:(DEDocumentController *)controller didAddDocument:(NSDocument *)document;

- (void)documentController:(DEDocumentController *)controller didRemoveDocument:(NSDocument *)document;

@end

NS_ASSUME_NONNULL_END
