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

#import "DEMCPServerController.h"

#import <unistd.h>

#import <DEReportObjC/DEReportObjC.h>
#import <EditorLib/DEDocumentController.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorMCP/DEMCPChangesSinceTool.h>
#import <EditorMCP/DEMCPCloseDocumentTool.h>
#import <EditorMCP/DEMCPDescribeTool.h>
#import <EditorMCP/DEMCPDocumentInfoTool.h>
#import <EditorMCP/DEMCPEditTool.h>
#import <EditorMCP/DEMCPEditorStateTool.h>
#import <EditorMCP/DEMCPListComponentsTool.h>
#import <EditorMCP/DEMCPListDocumentsTool.h>
#import <EditorMCP/DEMCPLogsTool.h>
#import <EditorMCP/DEMCPOpenDocumentTool.h>
#import <EditorMCP/DEMCPSaveTool.h>
#import <EditorMCP/DEMCPReadSourceTool.h>
#import <EditorMCP/DEMCPReadTool.h>
#import <EditorMCP/DEMCPRenderTreeTool.h>
#import <EditorMCP/DEMCPRestartPrototypeTool.h>
#import <EditorMCP/DEMCPRuntimeValuesTool.h>
#import <EditorMCP/DEMCPSetDeviceTool.h>
#import <EditorMCP/DEMCPSetDocumentInfoTool.h>
#import <EditorMCP/DEMCPSetPausedTool.h>
#import <EditorMCP/DEMCPShowTool.h>
#import <EditorMCP/DEMCPViewerImageTool.h>
#import <Log/DLog.h>
#import <MCPBridgeCore/DEMCPBridgePaths.h>
#import <MCPServer/DEMCPRequestHandler.h>
#import <MCPServer/DEMCPServer.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <DiamondPreferences/DEPreferencesObserver.h>

static NSString *const kDEMCPServerInstructions =
  @"Origami Studio prototypes. Open-document tools take a `document` id from list_documents.\n"
  @"\n"
  @"Call changes_since with the revision you hold before relying on an earlier read; the user can edit the document while you work.\n"
  @"\n"
  @"Every instance of a component shares the component's patches and layers but has its own values. The main component is the definition itself, running with default inputs.\n"
  @"\n"
  @"Find: list_documents, list_components, read (root or one component), describe (what a patch, layer or value type is).\n"
  @"Change: edit, set_device (the device the document is shown on).\n"
  @"Run: runtime_values (this frame), logs (over time), render_tree (layers drawn), viewer_image (picture), restart_prototype, set_paused (Origami Studio pauses background documents).\n"
  @"The user: editor_state (where they are, what they selected), show (take them there).\n"
  @"Code: read_source.\n"
  @"Files: open_document (set add_to_recents to false for scratch files), save, close_document (saved and unmodified only).\n"
  @"Document Info (name, description, author, version, preview video): document_info, set_document_info.";

NS_ASSUME_NONNULL_BEGIN

/// The version of the app whose Contents/MacOS holds the helper.
static NSString *_appVersionForHelperPath(NSString *helperPath)
{
  NSString *const bundlePath =
    helperPath.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
  return [NSBundle bundleWithPath:bundlePath].infoDictionary[@"CFBundleShortVersionString"] ?: @"0";
}

@interface DEMCPServerController () <DEPreferencesObserver>
@end

@implementation DEMCPServerController {
  DEDocumentController *_documentController;
  DEMCPServer *_server;
  BOOL _started;
}

- (instancetype)initWithDocumentController:(DEDocumentController *)documentController
{
  self = [super init];
  if (self) {
    _documentController = documentController;
  }
  return self;
}

- (void)dealloc
{
  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];
}

- (void)start
{
  DEReportMustFixIfNotMainThread();
  if (_started) {
    return;
  }
  _started = YES;
  [[DEPreferencesObservationManager sharedInstance] addObserver:self];
  [self _updateServer];
}

- (void)stop
{
  DEReportMustFixIfNotMainThread();
  _started = NO;
  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];
  [self _updateServer];
}

#pragma mark - DEPreferencesObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[ kDEPreferenceEnableMCPServer ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  [self _updateServer];
}

#pragma mark - Private

- (void)_updateServer
{
  const BOOL shouldRun = _started && DEPreferences.enableMCPServer;
  if (shouldRun && !_server) {
    _server = [self _newRunningServer];
  } else if (!shouldRun && _server) {
    [_server stop];
    _server = nil;
  }
}

- (nullable DEMCPServer *)_newRunningServer
{
  NSString *const directoryPath = DEMCPBridgeSocketDirectoryPath();
  NSError *error = nil;
  if (![NSFileManager.defaultManager createDirectoryAtPath:directoryPath
                               withIntermediateDirectories:YES
                                                attributes:@{NSFilePosixPermissions : @(0700)}
                                                     error:&error]) {
    DLogError(@"Unable to create the MCP socket directory: %@", error);
    return nil;
  }

  NSString *const socketPath =
    [directoryPath stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.sock", getpid()]];
  DEMCPServer *const server =
    [[DEMCPServer alloc] initWithSocketPath:socketPath
                             requestHandler:[[self class] newRequestHandlerWithDocumentController:_documentController]];
  if (![server startWithError:&error]) {
    DLogError(@"Unable to start the MCP server: %@", error);
    return nil;
  }
  DLogInfo(@"MCP server listening on %@", socketPath);
  [self _linkStableHelperPath];
  return server;
}

- (void)_linkStableHelperPath
{
  NSString *const helperPath = [NSBundle.mainBundle pathForAuxiliaryExecutable:@"origami-mcp"];
  if (!helperPath) {
    return;
  }
  NSFileManager *const fileManager = NSFileManager.defaultManager;
  NSString *const linkPath = DEMCPBridgeStableHelperPath();
  NSString *const currentPath = [fileManager destinationOfSymbolicLinkAtPath:linkPath error:nil];
  if ([currentPath isEqualToString:helperPath]) {
    return;
  }
  if (currentPath && [fileManager isExecutableFileAtPath:currentPath] &&
      [_appVersionForHelperPath(currentPath) compare:_appVersionForHelperPath(helperPath)
                                             options:NSNumericSearch] == NSOrderedDescending) {
    return;
  }
  NSError *error = nil;
  [fileManager createDirectoryAtPath:linkPath.stringByDeletingLastPathComponent
         withIntermediateDirectories:YES
                          attributes:nil
                               error:nil];
  [fileManager removeItemAtPath:linkPath error:nil];
  if (![fileManager createSymbolicLinkAtPath:linkPath withDestinationPath:helperPath error:&error]) {
    DLogError(@"Unable to link %@ to the MCP helper: %@", linkPath, error);
  }
}

+ (DEMCPRequestHandler *)newRequestHandlerWithDocumentController:(DEDocumentController *)documentController
{
  NSDictionary<NSString *, id> *const info = NSBundle.mainBundle.infoDictionary;
  NSString *const name = info[@"CFBundleName"] ?: @"Origami Studio";
  NSString *const version = info[@"CFBundleShortVersionString"] ?: @"0";
  return [[DEMCPRequestHandler alloc]
    initWithServerName:name
         serverVersion:version
          instructions:kDEMCPServerInstructions
                 tools:@[
                   [[DEMCPListDocumentsTool alloc] initWithDocumentController:documentController],
                   [[DEMCPOpenDocumentTool alloc] initWithDocumentController:documentController],
                   [[DEMCPCloseDocumentTool alloc] initWithDocumentController:documentController],
                   [[DEMCPSaveTool alloc] initWithDocumentController:documentController],
                   [[DEMCPDocumentInfoTool alloc] initWithDocumentController:documentController],
                   [[DEMCPSetDocumentInfoTool alloc] initWithDocumentController:documentController],
                   [[DEMCPReadTool alloc] initWithDocumentController:documentController],
                   [[DEMCPListComponentsTool alloc] initWithDocumentController:documentController],
                   [[DEMCPDescribeTool alloc] initWithDocumentController:documentController
                                                            patchLibrary:[DEPatchLibrary sharedLibrary]],
                   [[DEMCPEditTool alloc] initWithDocumentController:documentController],
                   [[DEMCPReadSourceTool alloc] initWithDocumentController:documentController],
                   [[DEMCPChangesSinceTool alloc] initWithDocumentController:documentController],
                   [[DEMCPEditorStateTool alloc] initWithDocumentController:documentController],
                   [[DEMCPShowTool alloc] initWithDocumentController:documentController],
                   [[DEMCPLogsTool alloc] initWithDocumentController:documentController],
                   [[DEMCPRuntimeValuesTool alloc] initWithDocumentController:documentController],
                   [[DEMCPRenderTreeTool alloc] initWithDocumentController:documentController],
                   [[DEMCPViewerImageTool alloc] initWithDocumentController:documentController],
                   [[DEMCPRestartPrototypeTool alloc] initWithDocumentController:documentController],
                   [[DEMCPSetDeviceTool alloc] initWithDocumentController:documentController],
                   [[DEMCPSetPausedTool alloc] initWithDocumentController:documentController],
                 ]];
}

@end

NS_ASSUME_NONNULL_END
