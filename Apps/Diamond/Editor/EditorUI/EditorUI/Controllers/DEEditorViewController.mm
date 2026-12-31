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

#import "DEEditorViewController.h"

#import <algorithm>
#import <optional>

#import <AssetManager/DEAssetManagerHUDController.h>
#import <Common/DDocument.h>
#import <Common/DDocumentColors.h>
#import <Common/DDocumentInfoModel.h>
#import <Common/DEGradientColor.h>
#import <Common/DEGradientColor+JSON.h>
#import <Common/DPlatformFileTypes.h>
#import <ComponentInfoLib/DEComponentPopoverEditableViewController.h>
#import <ComponentInfoLib/DEComponentPopoverJavascriptExpressionEditorViewController.h>
#import <ComponentInfoLib/DEComponentPopoverLottiePreviewViewController.h>
#import <ComponentInfoLib/DEComponentPopoverViewAudioPreviewViewController.h>
#import <ComponentInfoLib/DEComponentPopoverViewDocumentationViewController.h>
#import <ComponentInfoLib/DEComponentPopoverViewImagePreviewViewController.h>
#import <ComponentInfoLib/DEComponentPopoverViewVideoPreviewViewController.h>
#import <ComponentInfoLib/DEJavascriptPatchRequestManager.h>
#import <ComponentInfoLib/DEPatchPromptEditorViewController.h>
#import <ComponentInfoLib/DESKSLShaderPatchEditor.h>
#import <ComponentInfoLib/DEShaderPromptEditorContentProvider.h>
#import <ComponentLibraryModel/DESystemInfoModel.h>
#import <ComponentLibraryPublishingModel/DEComponentLibraryPublisherProgressModel.h>
#import <ComponentLibraryPublishingModel/DEComponentPublishingSystemInfoModel+Mutations.h>
#import <ComponentLibraryPublishingModel/DESystemInfoDetailsModel.h>
#import <ComponentLibraryPublishingModel/DESystemPublishingDestinationModel.h>
#import <ComponentLibraryPublishingModel/DESystemPublishingStoreDestinationDetailsModel.h>
#import <ComponentStoreAPI/DEComponentStore.h>
#import <ComponentStoreManager/DEComponentStoreManager.h>
#import <Copilot/DECopilotPatchPickerSections.h>
#import <DEDevice/DEDeviceInfo.h>
#import <DEDevice/DEDeviceLibrary.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DebugCore/DebugCore.h>
#import <DesktopUIUtils/NSWindow+DEAdditions.h>
#import <Devices/FBAHDevice.h>
#import <Devices/FBAHDiscovery.h>
#import <EditorAnalytics/DEAnalytics.h>
#import <EditorAnalytics/DEAnalyticsModelObserver.h>
#import <EditorAnalytics/DEAnalyticsSources.h>
#import <EditorAnalytics/DEFalcoAnalytics.h>
#import <EditorLib/DEAnchorPortValueSetter.h>
#import <EditorLib/DEAspectRatioSizeValueSetter.h>
#import <EditorLib/DEBottomHUDContainerViewController.h>
#import <EditorLib/DECanvasController.h>
#import <EditorLib/DECanvasPropertyValues.h>
#import <EditorLib/DEComponentAlertDialogs.h>
#import <EditorLib/DEComponentUnlinkBannerController.h>
#import <EditorLib/DEComponentUnlinkBannerView.h>
#import <EditorLib/DEConnectionsOverlaySurface.h>
#import <EditorLib/DEDevicePickerController.h>
#import <EditorLib/DEDocument.h>
#import <EditorLib/DEDocumentEditorState.h>
#import <EditorLib/DEDocumentInfoViewController.h>
#import <EditorLib/DEEditor.h>
#import <EditorLib/DEEditor+Mutations.h>
#import <EditorLib/DEEditorBannerContainerViewController.h>
#import <EditorLib/DEEditorFocus+AfterDeletion.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEEditorFocus+Helpers.h>
#import <EditorLib/DEEditorFocus+Mutations.h>
#import <EditorLib/DEEditorFocus+Selection.h>
#import <EditorLib/DEEditorPatchSuggestionsHost.h>
#import <EditorLib/DEEditorShortcutRouter.h>
#import <EditorLib/DEEditorState.h>
#import <EditorLib/DEEditorStatusHostView.h>
#import <EditorLib/DEEditorSurfaceDispatcher.h>
#import <EditorLib/DEEditorSurfaceViewController+Internal.h>
#import <EditorLib/DEExternalMediaCoordinator.h>
#import <EditorLib/DEInsertionControllerInterface.h>
#import <EditorLib/DEInsertionModel+BindingMutations.h>
#import <EditorLib/DEInsertionModel+LayerArrangementMutations.h>
#import <EditorLib/DEInsertionModel+LayerGroupingMutations.h>
#import <EditorLib/DEInsertionModel+LayerToggleMutations.h>
#import <EditorLib/DEInsertionModel+LayoutMutations.h>
#import <EditorLib/DEInsertionModel+LocalComponents.h>
#import <EditorLib/DEInsertionModel+Mutations.h>
#import <EditorLib/DEInsertionModel+Resources.h>
#import <EditorLib/DEInsertionModel+UpgradePatches.h>
#import <EditorLib/DEInsertionModel+WirelessMutations.h>
#import <EditorLib/DEInspectorFilterUtils.h>
#import <EditorLib/DELogTableController.h>
#import <EditorLib/DEKeyboardHelper.h>
#import <EditorLib/DELayerToPatchesStateManager.h>
#import <EditorLib/DEModelController.h>
#import <EditorLib/DEModelController+LayerMeasurement.h>
#import <EditorLib/DEModelController+Query.h>
#import <EditorLib/DEPasteInfo.h>
#import <EditorLib/DEPasteType.h>
#import <EditorLib/DEPatchBackStack.h>
#import <EditorLib/DEPatchContainer+Debug.h>
#import <EditorLib/DEPatchExporter.h>
#import <EditorLib/DEPatchInstance+Layout.h>
#import <EditorLib/DEPatchLibrary.h>
#import <EditorLib/DEPatchLibrary+ReplaceablePrototypes.h>
#import <EditorLib/DEPatchLibraryInfo.h>
#import <EditorLib/DEPatchLibraryMain.h>
#import <EditorLib/DEPatchLoader.h>
#import <EditorLib/DEPatchSuggestionsBuilder.h>
#import <EditorLib/DEPatchUpgradeController.h>
#import <EditorLib/DEPatchUpgradeResult.h>
#import <EditorLib/DEPortValuesManager.h>
#import <EditorLib/DEQPLTimedAction.h>
#import <EditorLib/DEResourceManager.h>
#import <EditorLib/DESectionedViewController.h>
#import <EditorLib/DESemaphoreConstants.h>
#import <EditorLib/DESemaphoreDebug.h>
#import <EditorLib/DESemaphoreReader.h>
#import <EditorLib/DESemaphoreSerialization.h>
#import <EditorLib/DESemaphoreWriter.h>
#import <EditorLib/DEShaderPatchRequestManager.h>
#import <EditorLib/DESharedPatchLibrary.h>
#import <EditorLib/DESharedPatchLoader.h>
#import <EditorLib/DEShowDeleteComponentConfirmationComponent.h>
#import <EditorLib/DESplitViewController.h>
#import <EditorLib/DEStyle.h>
#import <EditorLib/DEStyleLibrary.h>
#import <EditorLib/DESystemInfoViewController.h>
#import <EditorLib/DESystemLookup.h>
#import <EditorLib/DESystemPublishingWizardController.h>
#import <EditorLib/DETextFormatterHelper.h>
#import <EditorLib/DEValue+NSPasteboardWriting.h>
#import <EditorLib/DEWelcomeWindow.h>
#import <EditorLib/DEWelcomeWindowController.h>
#import <EditorLib/DEWelcomeWindowFileContainerView.h>
#import <EditorLib/DEWelcomeWindowViewController.h>
#import <EditorLib/FBAHDevice+DEAdditions.h>
#import <EditorLib/NSError+DESemaphoreError.h>
#import <EditorLib/NSError+DESemaphoreWarning.h>
#import <EditorLib/NSSplitViewItem+CollapseObserver.h>
#import <EditorLib/NSViewController+DEAnalytics.h>
#import <EditorLib/NSViewController+Sheets.h>
#import <EditorModel/DEInsertionModel.h>
#import <EditorModel/DEModel.h>
#import <EditorUI/DEDebugConsoleViewController.h>
#import <EditorUI/DEDeviceBuilderWindowController.h>
#import <EditorUtils/DEConnectionDraggingTarget.h>
#import <EditorUtils/DEPatchLayoutCoordinator.h>
#import <EditorUtils/DEPatchToImage.h>
#import <EditorUtils/DEPatchToImagesPerContainer.h>
#import <EditorUtils/DEProspectiveResource.h>
#import <EditorUtils/DERasterizeLayerFinder.h>
#import <EditorUtils/DEUndoManager.h>
#import <EditorUtils/NSBundle+ImageLoading.h>
#import <Engine/util/shortcutkey_utils.h>
#import <EngineBridge/DEEngineBridge.h>
#import <EngineBridge/DEEngineValueObserverContext.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Fonts/DEFontsHUDController.h>
#import <Fonts/DEVariableFontAxis.h>
#import <Fonts/DEVariableFontComponentBuilder.h>
#import <Fonts/DEVariableFontSelectorController.h>
#import <GraphLib/DEGraphComponentLayoutQueries.h>
#import <GraphLib/DEPatchEditorView.h>
#import <GraphLib/DEPatchEditorView+AutoLayout.h>
#import <GraphLib/DEPatchEditorViewController.h>
#import <Inspector/DEColorPickerController.h>
#import <LayerHierarchyLib/DEComponentListViewController.h>
#import <LayerHierarchyLib/DEInspectorViewController.h>
#import <LayerHierarchyLib/DELayerListViewController.h>
#import <LayerHierarchyLib/DELayerSearchManager.h>
#import <LayerHierarchyLib/DELayerSearchView.h>
#import <LayerHierarchyLib/DELayerSearchViewController.h>
#import <Log/DLog.h>
#import <LoginCore/DELogin.h>
#import <LoginCore/DELoginNotification.h>
#import <LoginCore/DELoginObserver.h>
#import <LoginCore/DELoginProvider.h>
#import <Model/DECanvasEditorData.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DECommonPatches.h>
#import <Model/DECommonPorts.h>
#import <Model/DEComponentAndValues+Utils.h>
#import <Model/DEComponentUnlinkInfo.h>
#import <Model/DEComposition.h>
#import <Model/DECompositionDiff.h>
#import <Model/DEContainerDiff.h>
#import <Model/DEContainerGlobalVariableState.h>
#import <Model/DEInstanceDiff.h>
#import <Model/DELayer+Mutations.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEMutationSource.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchAndValuesModel+Mutations.h>
#import <Model/DEPatchEditorData+Mutations.h>
#import <Model/DEPatchGraphDiff.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEPatchInstance+TypeVariance.h>
#import <Model/DEPatchModel+Classifications.h>
#import <Model/DEPatchModel+Mutations.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPatchModel+Utils.h>
#import <Model/DEPatchPasteboard.h>
#import <Model/DEPatchPasteboard+Serialization.h>
#import <Model/DEPatchPrototypeNameLookup.h>
#import <Model/DEPortBindingModel.h>
#import <Model/DEPortBindingsState.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Model/DEResourceSource.h>
#import <Model/DESelectedDevice.h>
#import <Model/DETextAttributesModel.h>
#import <Model/DETypeInfo+Factories.h>
#import <Model/DEValueFormatter.h>
#import <Model/DEWirelessBroadcastState.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <OrigamiStyles/DEColor.h>
#import <PatchLibraryCore/DEPatchLibrarySourceType.h>
#import <PatchPickerLib/DEPatchPickerController.h>
#import <DiamondPreferences/DEPreference+Mutations.h>
#import <DiamondPreferences/DEPreferences.h>
#import <DiamondPreferences/DEPreferencesObservationManager.h>
#import <DiamondPreferences/DEPreferencesObserver.h>
#import <QPLOrigamiStudioModule/QPLOrigamiStudioModule.h>
#import <Renderer/DRGlobalEvaluator.h>
#import <Utils/DEEditorData.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DRunLoopObserver.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSError+DEAdditions.h>
#import <Utils/NSFileWrapper+PathDictionary.h>
#import <Utils/NSSet+DAdditions.h>
#import <ViewUtils/DEConnectionView.h>
#import <ViewUtils/DEFixedSplitViewController.h>
#import <ViewUtils/DEPopover.h>
#import <ViewUtils/DEProgressController.h>
#import <ViewUtils/NSToolbar+Utils.h>
#import <ViewerEditorLib/DEFloatingViewerController.h>
#import <ViewerEditorLib/DERemoteViewersManager.h>
#import <ViewerEditorLib/DEViewerController.h>
#import <ViewerEditorLib/DEViewerWindowController.h>
#import <diamond/LiveSocket/FBAHConstant.h>
#import <diamond/core/didentifier_component_mapping.h>
#import <diamond/text/DTParseFont.h>
#import <diamond/utils/math.h>
#import <perflogger/c_api/qpl.h>
#import <perfloggerbase/ActionIds.h>

#import "DEEditorWindowController.h"
#import "DEMirrorToDeviceShareDestinationProvider.h"
#import "DESaveToDeviceShareDestinationProvider.h"
#import "DEShareController.h"
#import "DEShareDestination.h"
#import "DEShareServiceController.h"
#import "DEShareServiceMetadata.h"

typedef NS_ENUM(NSInteger, DEEditorLastActiveEditor) {
  DEEditorLastActiveEditorUnknown,
  DEEditorLastActiveEditorCanvas,
  DEEditorLastActiveEditorPatchGraph,
};

static NSString *const kDERestartTouchBarIdentifier = @"com.facebook.origami.restart";
static NSString *const kDEInsertLayerTouchBarIdentifier = @"com.facebook.origami.insertlayer";
static NSString *const kDEPrimaryViewControllerSplitIdentifier = @"primaryViewControllerSplitIdentifier";
static NSString *const kDELeftHandLayerListAndMoreSplitIdentifier = @"left-hand-layer-list-and-more";
static const NSTimeInterval kDEGeneratedPreviewImageDebounceInterval = 60.0;
static const NSTimeInterval kDEGeneratedPreviewImageMinimumInterval = 300.0;
static const CGFloat kDEGeneratedPreviewImageScale = 1.0;

@interface DEEditorViewController () <DEComponentNameDialogDelegate,
                                      DEModelControllerBindingDataSource,
                                      DEEditorDelegate,
                                      DEModelObserver,
                                      DEDevicePickerControllerDelegate,
                                      DERemoteViewersObserver,
                                      DEDeviceLibraryObserver,
                                      DEUndoManagerObserver,
                                      DEExternalMediaCoordinator,
                                      DEPatchUpgradeControllerDelegate,
                                      DEEditorHotkeyHandler,
                                      DEEditorStatusResponder,
                                      CAAnimationDelegate,
                                      NSMenuDelegate,
                                      DESplitViewItemObserver,
                                      DESplitViewControllerDivideObserver,
                                      NSTouchBarDelegate,
                                      DELoginObserver,
                                      DEFloatingViewerControllerDelegate,
                                      DEShareDestinationHandler,
                                      NSPopoverDelegate,
                                      DESystemPublishingWizardControllerDelegate,
                                      DEPreferencesObserver,
                                      DEAssetManagerControllerDelegate,
                                      DEEditorBannerContainerViewControllerDelegate,
                                      DEComponentUnlinkBannerViewDelegate,
                                      DEProgressControllerDelegate,
                                      DELogTableControllerDelegate,
                                      DELoginNotificationDelegate,
                                      DELayerToPatchesStateManagerDelegate>

// Document + Engine
@property (nonatomic, weak) DEEngineBridge *engineBridge;
@property (nonatomic, weak) DEModelController *modelController;
@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) DEEditorWindowController *editorWindowController;
@property (nonatomic, assign) BOOL awaitingDocumentLoading;

/// The root currently displayed in the editor: either a root of the document or the component you are in right now
@property (nonatomic, readonly) DEPatchContainer *currentContainer;

// Patches
@property (nonatomic, assign) BOOL awaitingPatchLibraryLoading;

// Device
@property (nonatomic, readonly, copy) NSString *deviceColor;

// Other
@property (nonatomic, readwrite, strong) DEValueFormatter *valueFormatter;
@property (nonatomic, strong) DEEditorShortcutRouter *shortcutRouter;

// State
@property (nonatomic, readonly, copy) DEPortBindingsState *bindingsState;
@property (nonatomic, readonly, copy) DELayerToPatchesStateManager *layerToPatchesStateManager;

// Viewer
@property (nonatomic, assign) CGSize viewerScreenSize;
@property (nonatomic, assign) diamond::engine::DeviceOrientation viewerDeviceOrientation;
@property (nonatomic, assign) diamond::engine::InterfaceOrientation viewerInterfaceOrientation;
@property (nonatomic, assign) diamond::engine::InterfaceOrientation viewerDefaultInterfaceOrientation;

// Helper Controllers
@property (nonatomic, strong) DEPatchUpgradeController *upgradeController;

// Child Controllers
@property (nonatomic, strong) NSSplitViewController *splitViewController;
@property (nonatomic, strong) DEFloatingViewerController *floatingViewerController;
@property (nonatomic, strong) DEPatchEditorViewController *patchEditorController;
@property (nonatomic, strong) DEInspectorViewController *inspectorViewController;
@property (nonatomic, strong) DESectionedViewController *layerListAndVariablesInspectorViewController;
@property (nonatomic, strong) DELayerListViewController *layerListViewController;
@property (nonatomic, strong) DELayerSearchViewController *layerSearchViewController;
@property (nonatomic, strong) DEComponentListViewController *componentListViewController;
@property (nonatomic, strong) DESystemInfoViewController *systemInfoViewController;
@property (nonatomic, strong) DECanvasController *canvasController;
@property (nonatomic, strong) DEFixedSplitViewController *primaryViewController;
@property (nonatomic, strong) DESplitViewController *canvasPatchSplitViewController;
@property (nonatomic, strong) DESplitViewItem *canvasSplitViewItem;
@property (nonatomic, strong) DESplitViewItem *graphSplitViewItem;
@property (nonatomic, assign) std::optional<CGFloat> preferredCanvasGraphRatio;

// Values we get back from model controller
@property (nonatomic, copy) NSDictionary<NSNumber *, NSArray<DEValue *> *> *observedLoopValues;
@property (nonatomic, copy) DIdentifierDictionary<NSNumber *> *evaluationTimes;

@property (nonatomic, readwrite, strong) DEEditorConnectionManager *connectionManager;

@end

@implementation DEEditorViewController {
  __weak DEUndoManager *_undoManager;

  DEPrototypePauseOverride _prototypePauseOverride;

  // When the first responder resigns from items like NSTextField we want to either set it back to the patch editor
  // or canvas - so we keep track of the last one that was set and restore it when the responder will reset back to the window
  NSResponder *_lastResponderForEditorSurface;

  DELogTableController *_consoleTableController;
  DELogTableController *_logTableController;
  DELogTableController *_interactionsTableController;

  DEBottomHUDContainerViewController *_bottomHUDContainerViewController;
  NSArray<NSViewController<DEBottomHUDSurface> *> *_HUDSurfaces;
  DEAssetManagerHUDController *_assetManagerHUDController;
  DEFontsHUDController *_fontsHUDController;

  DEEditorBannerContainerViewController *_bannerContainerViewController;
  DEComponentUnlinkBannerController *_componentUnlinkBannerController;

  DEDevicePickerController *_devicePickerController;
  // Device that is conceptually picked
  DEDeviceInfo *_baseDevice;
  // Device including current screen size override
  DEDeviceInfo *_device;

  DEShareController *_shareController;

  DEPatchPickerController *_layerPickerController;
  NSPopover *_patchInfoPopover;

  DEPortValuesManager *_portValuesManager;

  DEShareServiceController *_shareServiceController;
  DEPatchExporter *_patchExporter;

  DEIdentifier _hoveredLayer;

  // JavaScript Errors
  DEIdentifier _lastErrorPatchID;

  // Undo/Redo state
  BOOL _isAboutToPerformUndoRedoOperation;

  // Status
  DEEditorStatusHostView *_editorStatusCurrent;
  DEEditorStatusHostView *_editorStatusPatchLoading;
  DEEditorStatusHostView *_editorStatusJavascriptError;
  DEEditorStatusHostView *_editorStatusToggleSetupMode;
  DEEditorStatusHostView *_editorStatusSemaphorePasting;
  DEEditorStatusHostView *_editorStatusSemaphoreMissingFonts;
  DEEditorStatusHostView *_editorStatusCheckingComponentUpdates;
  CAAnimation *_editorStatusAnimation;
  NSSet<NSString *> *_semaphoreMissingFonts;

  // Object to notify the corresponding surfaces on editor changes.
  DEEditorSurfaceDispatcher *_editorSurfaceDispatcher;

  NSMenu *_replaceWithMenu;

  __weak NSTimer *_editorStatusToggleSetupModeTimer;
  DEStyleLibrary *_styleLibrary;

  DEConnectionDraggingTarget *_currentConnectionDraggingTarget;
  __weak __kindof DEEditorSurfaceViewController *_currentSurfaceControllerHandlingConnectionDrop;

  DEWirelessBroadcastState *_wirelessBroadcastState;

  DEAnalyticsWithPatchStatistics *_analyticsWithPatchStatistics;

  DEEditorLastActiveEditor _lastFocusEditor;
  DERemoteViewersManager *_remoteViewersManager;

  DEMirrorToDeviceShareDestinationProvider *_mirrorToProvider;
  DESaveToDeviceShareDestinationProvider *_saveToProvider;
  DEPatchLoader *_patchLoader;

  // document upgrades
  DEPatchUpgradePromptViewController *_patchUpgradePromptViewController;
  DEPatchUpgradeSheetViewController *_patchUpgradeSheetViewController;
  DEPatchUpgradeReviewViewController *_patchUpgradeReviewViewController;
  BOOL _isCheckingForComponentsUpdates;
  BOOL _localComponentsNewVersionsAvailable;

  NSMutableDictionary<NSNumber *, DEComponentPopoverEditableViewController *> *_detachedPopovers;

  // component publishing
  DESystemPublishingWizardController *_systemPublishingWizardController;
  DEProgressController *_componentLibraryPublishProgressController;

  DELayerSearchManager *_layerSearchManager;

  // Analytics model observer
  DEAnalyticsModelObserver *_analyticsModelObserver;

  NSTimer *_generatedPreviewImageTimer;
  NSDate *_lastGeneratedPreviewImageDate;

  BOOL _forceUpdateBindingsState;

  // We need to track when we're unlinking so the actual mutation to unlink
  // gets applied
  BOOL _allowMutationsWhileUnlinking;

  id<DELoginNotification> _certificateNotification;

  /// What the device builder calls to use its device in this document, if this document opened it.
  void (^_useDeviceHandler)(DEDeviceInfo *);
}

@synthesize editor = _editor;
@synthesize connectionManager = _connectionManager;
@synthesize wirelessBroadcastState = _wirelessBroadcastState;

- (instancetype)initWithDocument:(DEDocument *)document
{
  self = [super initWithNibName:nil bundle:nil];
  if (!self) {
    return nil;
  }
  self.awaitingDocumentLoading = YES;
  _document = document;

  _undoManager = DESafeCastToClass(document.undoManager, DEUndoManager);
  [_undoManager addObserver:self];

  // Set up our analytics model observer to track events on state changes
  _analyticsModelObserver = [DEAnalyticsModelObserver new];
  [_document.modelController addModelObserver:_analyticsModelObserver];

  _javascriptPatchRequestManager = [[DEJavascriptPatchRequestManager alloc] init];
  {
    auto __weak weakEditor = self;
    _javascriptPatchRequestManager.backgroundResultHandler =
      ^(DEIdentifier patchIdentifier, DEJavascriptPatchRequestResult *result) {
        auto strongEditor = weakEditor;
        if (!strongEditor || result.error || !result.resultJS) {
          return;
        }
        // Look up the patch instance from the current graph
        DEInsertionModel *const im = [strongEditor currentContainerInsertionModel];
        DEPatchInstance *const instance = [im.patch.patchGraph findPatchWithIdentifier:patchIdentifier];
        if (!instance) {
          return;
        }
        // Get resource info for the patch's script
        DEPortModel *const sourcePort = instance.inputs.firstObject;
        DEValue *const currentValue = [strongEditor valueForPort:sourcePort ofPatch:instance component:NSNotFound];
        DEResourceManager *const resourceManager = strongEditor.modelController.resourceManager;
        DEResourceInfo *const resource = [resourceManager resourceInfoForOpaque:currentValue.opaqueValue];
        NSURL *const existingURL = resource.urlsForType[@(DEResourceInfoURLTypeFile)];
        if (!existingURL) {
          return;
        }
        // Write the generated JS to a new file and update the resource
        NSURL *const newURL = [[[existingURL URLByDeletingLastPathComponent]
          URLByAppendingPathComponent:NSUUID.UUID.UUIDString] URLByAppendingPathExtension:@"js"];
        if (!newURL) {
          return;
        }
        NSData *const data = [result.resultJS dataUsingEncoding:NSUTF8StringEncoding];
        [data writeToURL:newURL atomically:YES];
        [resourceManager updateScript:resource toResourceAtURL:newURL];
        // Auto-rename the patch if the LLM provided a title (only on initial creation)
        if (!result.edited && result.title.length > 0) {
          DEInsertionModel *updatedIM = [strongEditor currentContainerInsertionModel];
          DEPatchInstance *const updatedInstance = [updatedIM.patch.patchGraph findPatchWithIdentifier:patchIdentifier];
          if (updatedInstance) {
            DEPatchInstance *const renamedInstance = [updatedInstance modelByChangingName:result.title];
            updatedIM = [updatedIM insertionModelWithPatch:[updatedIM.patch modelWithUpdate:renamedInstance]];
            [strongEditor.editor insertInsertionModel:updatedIM];
          }
        }
      };
  }

  _shaderPatchRequestManager = [[DEShaderPatchRequestManager alloc] init];
  {
    auto __weak weakEditor = self;
    _shaderPatchRequestManager.backgroundResultHandler =
      ^(DEIdentifier patchIdentifier, DEShaderPatchRequestResult *result) {
        auto strongEditor = weakEditor;
        if (!strongEditor || result.error || !result.resultSource) {
          return;
        }
        // Apply the generated shader source to the patch while the popover is closed.
        // compileAndApplySource: re-resolves the patch by identifier and recompiles.
        [DESKSLShaderPatchEditor compileAndApplySource:result.resultSource
                                     toPatchIdentifier:patchIdentifier
                                                editor:strongEditor.editor];
      };
  }

  _engineBridge = document.engineBridge;

  _baseDevice = document.modelController.device;
  _device = _baseDevice;
  _viewerScreenSize = _device.screenSize;
  _viewerDeviceOrientation = _device.defaultDeviceOrientation;
  _viewerInterfaceOrientation = diamond::engine::interfaceOrientationForDeviceOrientation(_viewerDeviceOrientation);

  _modelController = document.modelController;
  [_modelController addModelObserver:self];
  _editor = [[DEEditor alloc] initWithModelController:_modelController];
  _modelController.bindingDataSource = self;

  _upgradeController = [[DEPatchUpgradeController alloc] initWithDelegate:self modelController:_modelController];
  _patchUpgradePromptViewController = [[DEPatchUpgradePromptViewController alloc] initWithDelegate:self
                                                                                 upgradeController:_upgradeController];
  _patchUpgradeSheetViewController = [[DEPatchUpgradeSheetViewController alloc] initWithDelegate:self
                                                                               upgradeController:_upgradeController
                                                                                 modelController:_modelController];
  _patchUpgradeReviewViewController = [[DEPatchUpgradeReviewViewController alloc] initWithDelegate:self];
  _certificateNotification = [DELogin.provider newCertificateNotificationWithDelegate:self];

  _editor.delegate = self;

  _portValuesManager = _modelController.portValuesManager;
  _devicePickerController = [[DEDevicePickerController alloc] initWithUndoManager:(DEUndoManager *)_undoManager];
  _devicePickerController.delegate = self;
  _devicePickerController.device = _device;

  _shareController = [DEShareController new];

  _mirrorToProvider = [DEMirrorToDeviceShareDestinationProvider new];
  _mirrorToProvider.handler = self;
  [_shareController addDestinationProvider:_mirrorToProvider];

  _saveToProvider = [DESaveToDeviceShareDestinationProvider new];
  _saveToProvider.handler = self;
  [_shareController addDestinationProvider:_saveToProvider];

  _shareServiceController = [[DEShareServiceController alloc] initWithEditorController:self];
  _shareServiceController.shareController = _shareController;

  NSNotificationCenter *defaultCenter = [NSNotificationCenter defaultCenter];
  [defaultCenter addObserver:self
                    selector:@selector(_updatePatchLoadingState)
                        name:DESharedPatchLoadCompleteNotification
                      object:[DESharedPatchLoader sharedLoader]];

  [defaultCenter addObserver:self
                    selector:@selector(_applyLookupsToEditorSurfaces)
                        name:DEPatchLibraryUpdatedNotification
                      object:self.modelController.patchLibrary];

  [defaultCenter addObserver:self
                    selector:@selector(notifySplitViewSizeChanged)
                        name:NSSplitViewDidResizeSubviewsNotification
                      object:_splitViewController];

  [defaultCenter addObserver:self
                    selector:@selector(_attemptPatchUpgradeIfReady)
                        name:NSNotification.DESystemUpdatedNotification
                      object:nil];
  [defaultCenter addObserver:self
                    selector:@selector(viewerControllerEvaluatorReady:)
                        name:DEViewerControllerEvaluatorReadyNotification
                      object:nil];

  _styleLibrary = self.modelController.styleLibrary;

  _valueFormatter = [DEValueFormatter new];
  [_valueFormatter updateDeviceConstants:_device];

  _shortcutRouter = [DEEditorShortcutRouter new];

  // Register ourselves as the first chance to handle keyboard shortcuts
  [_shortcutRouter addHandlerForHotkeys:self];

  NSMutableArray<NSViewController<DEBottomHUDSurface> *> *const hudSurfaces = [NSMutableArray new];
  _consoleTableController = [[DELogTableController alloc] initWithKind:DELogTableKindConsole];
  _consoleTableController.modelController = self.modelController;
  _consoleTableController.delegate = self;
  [hudSurfaces addObject:_consoleTableController];
  _logTableController = [[DELogTableController alloc] initWithKind:DELogTableKindValues];
  _logTableController.modelController = self.modelController;
  _logTableController.delegate = self;
  [hudSurfaces addObject:_logTableController];

  _componentUnlinkBannerController = [[DEComponentUnlinkBannerController alloc] initWithDelegate:self];
  [_modelController addModelObserver:_componentUnlinkBannerController];

  _bannerContainerViewController = [DEEditorBannerContainerViewController new];
  _bannerContainerViewController.delegate = self;
  [_bannerContainerViewController registerBannerViewController:_componentUnlinkBannerController];

  [DELogin.provider addObserver:self];
  [self _updateConfigWithAccessToken];

  _connectionManager = [[DEEditorConnectionManager alloc] initWithPortValuesManager:_portValuesManager];

  _lastFocusEditor = DEEditorLastActiveEditorUnknown;

  _remoteViewersManager = [DERemoteViewersManager sharedInstance];

  _detachedPopovers = [NSMutableDictionary new];

  [[DEPreferencesObservationManager sharedInstance] addObserver:self];

  _interactionsTableController = [[DELogTableController alloc] initWithKind:DELogTableKindInteractions];
  _interactionsTableController.modelController = self.modelController;
  _interactionsTableController.delegate = self;
  [hudSurfaces addObject:_interactionsTableController];

  _assetManagerHUDController = [[DEAssetManagerHUDController alloc] initWithModelController:self.modelController
                                                                                   document:self.document
                                                                                andDelegate:self];
  [hudSurfaces addObject:_assetManagerHUDController];
  _fontsHUDController = [[DEFontsHUDController alloc] initWithDocument:self.document];
  [hudSurfaces addObject:_fontsHUDController];
  _HUDSurfaces = [hudSurfaces copy];

  _layerSearchManager = [DELayerSearchManager new];
  _layerSearchManager.dataSource = (id<DELayerSearchManagerDataSource>)_editor;

  return self;
}

- (void)dealloc
{
  [_undoManager removeObserver:self];
  [_modelController removeModelObserver:self];
  [[DEPreferencesObservationManager sharedInstance] removeObserver:self];
}

- (void)documentHasFinishedLoading
{
  self.awaitingDocumentLoading = NO;
}

- (__kindof DEEditorSurfaceViewController *)createSurfaceForClass:(Class)clazz
{
  DEEditorSurfaceViewController *surface = [[clazz alloc] initWithEditorInterface:self
                                                                           editor:self.editor
                                                                         document:self.document
                                                                     patchLibrary:self.modelController.patchLibrary
                                                                     styleLibrary:self.modelController.styleLibrary
                                                                  resourceManager:self.modelController.resourceManager
                                                                   valueFormatter:self.valueFormatter
                                                                   patchBackStack:self.editor.patchBackStack
                                                                   shortcutRouter:self.shortcutRouter
                                                                portValuesManager:_portValuesManager
                                                                  modelController:self.modelController
                                                               layerSearchManager:_layerSearchManager
                                                    bannerContainerViewController:_bannerContainerViewController];

  // Make sure we also set the initial device as some surfaces depend on this (e.g. Viewer)
  surface.device = _device;
  return surface;
}

- (void)loadView
{
  CGRect screenRect = [[NSScreen mainScreen] visibleFrame];
  // Make it just smaller than the size of the screen
  CGSize desiredSize =
    CGSizeMake(round((screenRect.size.width - 50) * 0.9), round((screenRect.size.height - 50) * 0.9));
  self.view = [[DEView alloc] initWithFrame:{.size = desiredSize}];
}

- (void)viewDidLoad
{
  [super viewDidLoad];

  // After setting everything up we can load the patch library and get ready to go
  [self _updatePatchLoadingState];
  [self _updateDevicePickerData];

  // This is getting pretty complex now but essentially we have:
  // - A floating viewer controller, which wraps everything so events bubble to the docked viewer
  // - A horizontal split view showing:
  // - Left hand side layer list (if experiment enabled)
  // - A "primary" editor
  // - This will be a DEFixedSplitViewController, with the JS console as the accessory view
  // - The primary view of the fixed split view controller will either be:
  // - A vertical split view with canvas/patch editor (if canvas is enabled)
  // - Just the patch editor for public/non-canvas enabled
  // - The inspector on the right

  // Everything is a child controller of the floating viewer controller so that events bubble to the viewer
  _floatingViewerController = [self createSurfaceForClass:[DEFloatingViewerController class]];
  _floatingViewerController.view.frame = self.view.bounds;
  _floatingViewerController.view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

  // Setup our split view items
  DEPatchPickerController *picker = [self layerPickerController];
  _patchEditorController = [self createSurfaceForClass:[DEPatchEditorViewController class]];
  _patchEditorController.patchPickerController = picker;
  _patchEditorController.invertedZoomDirection = DEPreferences.invertZoomDirection;
  picker.graphDelegate = _patchEditorController;
  picker.additionalSectionDelegate = _patchEditorController;

  // Make a vertical split for canvas
  _canvasController = [self createSurfaceForClass:[DECanvasController class]];
  _canvasController.invertedZoomDirection = DEPreferences.invertZoomDirection;

  DESplitViewItem *canvasSplitViewItem =
    [[DESplitViewItem alloc] initWithViewController:_canvasController
                                         identifier:DECanvasController.splitViewItemIdentifier];
  canvasSplitViewItem.minimumSize = 200;
  canvasSplitViewItem.canCollapse = YES;
  [canvasSplitViewItem addObserver:self];
  [canvasSplitViewItem addObserver:_canvasController];
  self.canvasSplitViewItem = canvasSplitViewItem;

  DESplitViewItem *graphSplitViewItem =
    [[DESplitViewItem alloc] initWithViewController:_patchEditorController
                                         identifier:DEPatchEditorViewController.splitViewItemIdentifier];
  graphSplitViewItem.isFixedPanel = YES;
  graphSplitViewItem.minimumSize = 30;
  graphSplitViewItem.preferredInitialSize = 0;
  graphSplitViewItem.canCollapse = YES;
  graphSplitViewItem.collapsed = YES;
  [graphSplitViewItem addObserver:_patchEditorController];
  self.graphSplitViewItem = graphSplitViewItem;

  NSArray<DESplitViewItem *> *splitViewItems = @[
    self.canvasSplitViewItem,
    self.graphSplitViewItem,
  ];
  _canvasPatchSplitViewController =
    [[DESplitViewController alloc] initWithItems:splitViewItems direction:DEPreferences.canvasPatchGraphSplitDirection];
  _canvasPatchSplitViewController.dividerColorOverride = [NSColor quaternaryLabelColor];
  _canvasPatchSplitViewController.extendCollapseSupportToAccountForWindowTitlebar = YES;

  // If we didn't add the floating view controller as a child yet we should do it now. We may have already based on some UI experiments
  if (_floatingViewerController.parentViewController == nil) {
    [self addChildViewController:_floatingViewerController];
    [self.view addSubview:_floatingViewerController.view];
  }

  // Set up our primary view controller which wraps showing the JS console as an accessory view
  NSViewController *primaryViewController = _canvasPatchSplitViewController;

  _bottomHUDContainerViewController =
    [[DEBottomHUDContainerViewController alloc] initWithPrimaryViewController:primaryViewController
                                                                     surfaces:_HUDSurfaces];

  _primaryViewController =
    [DEFixedSplitViewController controllerWithOrientation:DEFixedSplitViewOrientationVerticalTopAccessory
                                    primaryViewController:_bottomHUDContainerViewController
                                  accessoryViewController:nil
                                        accessoryViewSize:200
                                     headerViewController:_bannerContainerViewController];

  // Make sure we show the console by default if it's meant to be visible
  _primaryViewController.accessoryViewControllerVisible = NO;
  _primaryViewController.headerViewControllerVisible = NO;

  // Wrap our primary editor into a horizontal split with the layer list and inspector
  NSSplitViewItem *primaryEditorItem = [NSSplitViewItem splitViewItemWithViewController:_primaryViewController];
  primaryEditorItem.minimumThickness = 300;
  primaryEditorItem.canCollapse = NO;

  // Set our dockable container so the floating viewer snaps to the edges of side panels such as the inspector
  _floatingViewerController.delegate = self;

  // Create our inspector controller(s)
  _inspectorViewController = [self createSurfaceForClass:DEInspectorViewController.class];
  NSViewController *inspectorRootVC = _inspectorViewController;
  NSSplitViewItem *inspectorItem = [NSSplitViewItem inspectorWithViewController:inspectorRootVC];
  inspectorItem.allowsFullHeightLayout = YES;
  inspectorItem.minimumThickness = 316;
  inspectorItem.maximumThickness = 400;

  // Configure all our horizontal split items
  _layerListViewController =
    (DELayerListViewController *)[self createSurfaceForClass:[DELayerListViewController class]];
  _layerListViewController.nextResponder = _canvasController;
  _layerListViewController.upgradeController = _upgradeController;

  _componentListViewController = [[DEComponentListViewController alloc] initWithEditor:self.editor
                                                                       editorInterface:self
                                                                        shortcutRouter:self.shortcutRouter
                                                              layerContextMenuDelegate:_layerListViewController
                                                                    layerSearchManager:_layerSearchManager];
  _componentListViewController.nextResponder = _layerListViewController;

  _layerSearchViewController = [self createSurfaceForClass:[DELayerSearchViewController class]];

  _systemInfoViewController = [DESystemInfoViewController new];
  if (_modelController.systemInfoModel != nil) {
    _layerListAndVariablesInspectorViewController =
      [[DESectionedViewController alloc] initWithViewControllers:@[
        _componentListViewController,
        _layerListViewController,
        _systemInfoViewController,
      ]
                                            footerViewController:_layerSearchViewController];
  } else {
    _layerListAndVariablesInspectorViewController =
      [[DESectionedViewController alloc] initWithViewControllers:@[
        _componentListViewController,
        _layerListViewController,
      ]
                                            footerViewController:_layerSearchViewController];
  }

  NSSplitViewItem *layerListAndVariablesInspector =
    [NSSplitViewItem sidebarWithViewController:_layerListAndVariablesInspectorViewController];
  layerListAndVariablesInspector.minimumThickness = 250;
  layerListAndVariablesInspector.maximumThickness = 400;
  layerListAndVariablesInspector.canCollapse = YES;

  // Create our main editor split view interface
  _splitViewController = [NSSplitViewController new];
  [_splitViewController addSplitViewItem:layerListAndVariablesInspector];
  [_splitViewController addSplitViewItem:primaryEditorItem];
  [_splitViewController addSplitViewItem:inspectorItem];
  [_splitViewController.splitView setPosition:250 ofDividerAtIndex:0];

  // Add the split view as a child of the floating viewer so menu shortcuts can be handled regardless of first responder
  [_floatingViewerController addChildViewController:_splitViewController];
  _splitViewController.view.frame = _floatingViewerController.view.bounds;
  _splitViewController.view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [_floatingViewerController.view addSubview:_splitViewController.view];

  // Be sure to set our floating overlay window
  _connectionManager.overlayConnectionsSurface = self.overlayConnectionsSurface;

  NSArray<__kindof DEEditorSurfaceViewController *> *surfaces = @[
    _patchEditorController,
    _inspectorViewController,
    _layerListViewController,
    _floatingViewerController,
    _layerSearchViewController
  ];

  if (_canvasController) {
    surfaces = [surfaces arrayByAddingObject:_canvasController];
  }

  _editorSurfaceDispatcher = [DEEditorSurfaceDispatcher dispatcherWithSurfaces:surfaces];

  // The document may be created/opened after all the patches have been loadeded, we
  // therefore have missed the notifications sent on patch loading, so we bootstrap this
  // state.
  DESharedPatchLoader *loader = [DESharedPatchLoader sharedLoader];
  if (!loader.loadingSources) {
    [self _applyLookupsToEditorSurfaces];
  }

  DEReportMustFixIfNil(_editorSurfaceDispatcher, @"Editor Surface Dispatcher cannot be nil");
}

- (void)viewWillLayout
{
  [_editorStatusCurrent setFrameBasedOnParentFrame:self.view.frame];
  [_patchUpgradePromptViewController repositionNotification];
  [_certificateNotification reposition];
}

- (DEEditorWindowController *)editorWindowController
{
  return self.window.windowController;
}

- (NSWindow *)window
{
  // Returns the most logical window to present sheets from for our document
  return self.document.windowForSheet;
}

- (void)readyForInteraction
{
  // If we loaded a different device be sure to set it once we've loaded the content
  if (_document.initialDevice) {
    [self setBaseDevice:_document.initialDevice];
  }
  if (_document.initialDeviceColor) {
    self.deviceColor = _document.initialDeviceColor;
  }

  [_modelController startCoalescingMutations];
  [[DEDeviceLibrary sharedLibrary] addObserver:self];

  [self _currentContainerChanged:_editor.currentContainer from:nil diff:nil];

  // Restore editor state for the document. Needs to happen right after we load the root.
  [self _loadFromEditorState:_document.editorState];

  // NB: This needs to run when DVFloatingViewController.viewerController is not nil
  // _loadFromEditorState should ensure that DVFloatingViewController.viewerController is not nil
  [[DERemoteViewersManager sharedInstance] addObserver:self];

  // Now that the split view has been restored to the correct position, register for changes
  [_canvasPatchSplitViewController addDivideObserver:self forDividerAtIndex:1];

  _layerListAndVariablesInspectorViewController.expandedSectionIdentifiers =
    ((_document.editorState.expandedSectionIdentifiers.count != 0)
       ? [NSSet setWithArray:_document.editorState.expandedSectionIdentifiers]
       : nil);

  // Preload style library with serialised data
  DESharedPatchLoader *patchLoader = [DESharedPatchLoader sharedLoader];
  [_styleLibrary setSharedStyleSystems:patchLoader.sharedStyledSystems];
  [_modelController ensureCorrectDesignSystemsAreCached];

  // Focus canvas initially
  [self focusFirstArtboardIfNoPatchesSelected];
  // Setup our initial canvas state
  self.editor.selectedRenderer = self.modelController.composition.canvasStates.firstObject.stateID;

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      // Notify our child view controllers
      [controller documentIsReadyForInteraction];
    }
       withContext:nil];

  // The patch editor's view exists only once its controller's view loaded, which happens after setup.
  _editor.patchLayoutCoordinator = self.patchEditorController.patchLayoutCoordinator;

  // This allows the viewer to position itself before we start doing fun animations
  [_floatingViewerController.windowController startAnimatingViewerFrameChanges];

  [self.document logDocumentReadyForInteraction];

  // Post that the document has loaded
  _documentFullyLoaded = YES;
  [self _scheduleGeneratedPreviewImageUpdate];
  [[NSNotificationCenter defaultCenter] postNotificationName:DEDocumentDidFinishLoadingNotification
                                                      object:self.document];
}

- (void)documentWillClose
{
  [_generatedPreviewImageTimer invalidate];
  _generatedPreviewImageTimer = nil;

  // Update editor state with current state for document so it will be persisted.
  [self _saveToEditorState:_document.editorState];

  // The device builder can't use its device in a closed document.
  if (_useDeviceHandler && _useDeviceHandler == [DEDeviceBuilderWindowController sharedController].useDeviceHandler) {
    [DEDeviceBuilderWindowController sharedController].useDeviceHandler = nil;
  }

  [_modelController removeModelObserver:self];
  [_modelController invalidate];

  // These are strong references from the document so make sure to nil out
  _engineBridge = nil;
  _editor = nil;
  _modelController = nil;
  _replaceWithMenu.delegate = nil;
  _replaceWithMenu = nil;

  // nil out patch upgrade controllers
  _upgradeController = nil;
  _patchUpgradePromptViewController = nil;
  _patchUpgradeSheetViewController = nil;
  _patchUpgradeReviewViewController = nil;
  _certificateNotification = nil;

  // Cancel any in-flight AI requests
  [_javascriptPatchRequestManager cancelAllRequests];
  _javascriptPatchRequestManager = nil;
  [_shaderPatchRequestManager cancelAllRequests];
  _shaderPatchRequestManager = nil;

  for (NSSplitViewItem *item in _splitViewController.splitViewItems) {
    DESplitViewItem *deSplitViewItem = DESafeCastToClass(item, DESplitViewItem);
    if (deSplitViewItem) {
      [deSplitViewItem invalidate];
    }
  }

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      // Notify our child view controllers
      [controller removeFromParentViewController];
      [controller documentWillClose];
    }
       withContext:NSStringFromSelector(_cmd)];

  _patchEditorController = nil;
  _floatingViewerController = nil;
  _inspectorViewController = nil;

  if (_layerListAndVariablesInspectorViewController != nil) {
    [_layerListAndVariablesInspectorViewController removeFromParentViewController];
    _layerListAndVariablesInspectorViewController = nil;
  }

  if (_canvasPatchSplitViewController) {
    [_canvasPatchSplitViewController invalidate];
    [_canvasPatchSplitViewController removeFromParentViewController];
    _canvasPatchSplitViewController = nil;
  }

  // Remove observers
  [[NSNotificationCenter defaultCenter] removeObserver:self];

  if (_bottomHUDContainerViewController && _floatingViewerController.viewerController) {
    [_floatingViewerController.viewerController
      removeEvaluatorObserver:(id<DREvaluatorObserver>)_bottomHUDContainerViewController.bottomHUDViewController];
  }
}

- (void)becameMainEditor
{
  [self prepareReplaceWithMenu];
}

- (void)resignMainEditor
{
}

// TODO: Remove in favor of ModelController transactions
- (void)stopUpdatesForSurfaces:(nullable NSSet<NSNumber *> *)surfaceTypes
                 portsToIgnore:(nullable NSSet<NSNumber *> *)portsToIgnore
{
  _editorSurfaceDispatcher.filter = ^(__kindof DEEditorSurfaceViewController *controller, id _Nullable context) {
    return [surfaceTypes containsObject:@(controller.surfaceType)];
  };
  [_portValuesManager excludeNotificationChangesOnPorts:portsToIgnore];
  [[NSNotificationCenter defaultCenter]
    postNotificationName:DEEditorSurfaceDispatcherStoppedUpdatesNotification
                  object:self
                userInfo:@{DEEditorSurfaceDispatcherSurfaceTypesKey : surfaceTypes}];
}

// TODO: Remove in favor of ModelController transactions
- (void)resumeUpdatesToSurfaces
{
  _editorSurfaceDispatcher.filter = NULL;
  [_portValuesManager excludeNotificationChangesOnPorts:nil];
  [[NSNotificationCenter defaultCenter] postNotificationName:DEEditorSurfaceDispatcherResumedUpdatesNotificaton
                                                      object:self
                                                    userInfo:nil];
}

- (NSResponder *)firstResponderWillChange:(NSResponder *)responder
{
  if (!responder) {
    // Either return our last responder or canvas. If no canvas controller we just default to patch editor
    return _lastResponderForEditorSurface ?: (_canvasController ?: _patchEditorController);
  }

  // Helper Fn to check if VC or VC's view is the first responder
  const auto recordResponderForSurfaceIfNeeded = [&](__kindof NSViewController *vc) {
    if (responder == vc || responder == vc.view) {
      _lastResponderForEditorSurface = vc;
    }
  };

  // Record what our last responder was for specific surfaces so we can restore them
  recordResponderForSurfaceIfNeeded(_canvasController);
  recordResponderForSurfaceIfNeeded(_patchEditorController);
  recordResponderForSurfaceIfNeeded(_inspectorViewController);

  // No change
  return responder;
}

- (void)viewerControllerEvaluatorReady:(NSNotification *)notification
{
  DRGlobalEvaluator *const globalEvaluator = notification.object;
  if (globalEvaluator.evaluator) {
    [globalEvaluator.evaluator
      addObserver:(id<DREvaluatorObserver>)_bottomHUDContainerViewController.bottomHUDViewController];
  }
}

#pragma mark - NSTouchBar Support

- (NSTouchBar *)makeTouchBar
{
  NSTouchBar *bar = [NSTouchBar new];
  bar.delegate = self;
  bar.defaultItemIdentifiers =
    @[ kDERestartTouchBarIdentifier, NSTouchBarItemIdentifierOtherItemsProxy, kDEInsertLayerTouchBarIdentifier ];
  return bar;
}

- (NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier
{
  if ([identifier isEqualToString:kDERestartTouchBarIdentifier]) {
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    NSImage *image = [[NSBundle bundleForClass:self.class] cachedImageNamed:@"touchbar_reload"];
    [image setTemplate:YES]; // can't use image.template because it's a C++ keyword
    item.view = [NSButton buttonWithImage:image target:_floatingViewerController action:@selector(viewerRestart:)];
    return item;
  } else if ([identifier isEqualToString:kDEInsertLayerTouchBarIdentifier]) {
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = [NSButton buttonWithTitle:@"Insert Layer" target:self action:@selector(showLayerPicker:)];
    return item;
  }
  return nil;
}

#pragma mark - Appearance

- (void)showCanvas
{
  [self showCanvas:self];
}

- (IBAction)showCanvas:(id)sender
{
  // Collapse the patch graph. Display the canvas, only
  // canvas-to-graph ratio of 1.0 means the canvas will take up 100% of the available frame
  const CGFloat canvasGraphRatio = 1.0;
  [self _showCanvasGraphRatio:canvasGraphRatio];
  self.preferredCanvasGraphRatio = canvasGraphRatio;

  [self trackNavigationToDestination:DENavigationDestinationCanvas];

  if (_layerListViewController != nil) {
    self.editor.focus = [DEEditorFocus layerPatches:_layerListViewController.selectedLayerPatchIDs];
  } else {
    self.editor.focus = [DEEditorFocus layers];
  }

  _lastFocusEditor = DEEditorLastActiveEditorCanvas;

  [self.layerPickerController detachIfVisible];
}

- (void)showPatchEditor
{
  [self showPatchEditor:self];
}

- (IBAction)showPatchEditor:(id)sender
{
  // Collapse the canvas. Display the patch graph, only
  // canvas-to-graph ratio of 0.0 means the canvas will take up 0% of the available frame
  // Fill the entire view with just the patch graph
  const CGFloat canvasGraphRatio = 0.0;
  [self _showCanvasGraphRatio:canvasGraphRatio];
  self.preferredCanvasGraphRatio = canvasGraphRatio;

  [self trackNavigationToDestination:DENavigationDestinationPatchEditor];
  self.editor.focus = [DEEditorFocus graph];

  _lastFocusEditor = DEEditorLastActiveEditorPatchGraph;
}

- (void)showPatchEditorAndCanvas
{
  [self showPatchEditorAndCanvas:self];
}

- (IBAction)showPatchEditorAndCanvas:(id)sender
{
  CGFloat canvasGraphRatio = self.preferredCanvasGraphRatio.value_or(0.5);
  if ((canvasGraphRatio > 0.95) || (canvasGraphRatio < 0.05)) {
    canvasGraphRatio = 0.5;
  }

  [self _showCanvasGraphRatio:canvasGraphRatio];

  [self trackNavigationToDestination:DENavigationDestinationPatchEditor];
  self.editor.focus = [DEEditorFocus graph];

  _lastFocusEditor = DEEditorLastActiveEditorPatchGraph;
}

- (void)showPatchEditorIfNeeded
{
  if (self.splitState == DEEditorSplitStateCanvasOnly) {
    [self showPatchEditorAndCanvas];
  }
}

- (void)_showCanvasGraphRatio:(CGFloat)canvasGraphRatio
{
  using diamond::math::FloatsEqual;

  self.canvasSplitViewItem.collapsed = FloatsEqual(canvasGraphRatio, 0.0);
  self.graphSplitViewItem.collapsed = FloatsEqual(canvasGraphRatio, 1.0);
  if ((canvasGraphRatio > 0.0) && (canvasGraphRatio < 1.1)) {
    const CGFloat canvasPatchSplitDimension =
      DESplitViewDimension(DEPreferences.canvasPatchGraphSplitDirection, _canvasPatchSplitViewController.view.frame);
    const CGFloat canvasPatchDividerPosition = ceil(canvasPatchSplitDimension * canvasGraphRatio) - 1.;
    [_canvasPatchSplitViewController setPosition:canvasPatchDividerPosition ofDividerAtIndex:0];
  }

  if (self.preferredCanvasGraphRatio.has_value()) {
    DEPreferences.preferredCanvasGraphRatio = @(canvasGraphRatio);
  }
}

- (void)splitViewController:(DESplitViewController *)controller
             dividerAtIndex:(NSUInteger)index
            updatedPosition:(CGFloat)position
{
  if (controller == _canvasPatchSplitViewController) {
    // Can't save preference if patch graph is not showing
    if (!self.graphSplitViewItem.collapsed && !self.canvasSplitViewItem.collapsed) {
      const CGFloat canvasPatchSplitDimension =
        DESplitViewDimension(DEPreferences.canvasPatchGraphSplitDirection, _canvasPatchSplitViewController.view.frame);
      const CGFloat canvasPatchDividerPosition = [_canvasPatchSplitViewController positionOfDividerAtIndex:0];
      self.preferredCanvasGraphRatio = (canvasPatchDividerPosition + 1) / canvasPatchSplitDimension;
    }
    if (self.preferredCanvasGraphRatio.has_value()) {
      DEPreferences.preferredCanvasGraphRatio = @(self.preferredCanvasGraphRatio.value());
    }
  }
}

- (void)toggleViewerWindow:(id)sender
{
  [_floatingViewerController toggleViewerWindow];
}

- (void)setBottomHUDExpanded:(BOOL)expanded
{
  const NSUInteger consoleIndex = [_HUDSurfaces indexOfObject:_consoleTableController];
  [_bottomHUDContainerViewController showSurfaceAtIndex:consoleIndex];
}

- (void)showViewerWindow:(id)sender
{
  [_floatingViewerController toggleViewerWindow];
}

- (void)setInterfaceHidden:(BOOL)interfaceHidden
{
  DSetterReturnIfSameValue(_interfaceHidden, interfaceHidden);
  _interfaceHidden = interfaceHidden;

  NSViewController *const inspectorController = _inspectorViewController;

  if (interfaceHidden) {
    [_splitViewController splitViewItemForViewController:inspectorController].collapsed = YES;
    [_splitViewController splitViewItemForViewController:_layerListAndVariablesInspectorViewController].collapsed = YES;
  } else {
    [_splitViewController splitViewItemForViewController:inspectorController].collapsed = NO;
    [_splitViewController splitViewItemForViewController:_layerListAndVariablesInspectorViewController].collapsed = NO;
  }

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      controller.interfaceHidden = interfaceHidden;
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (BOOL)isRecording
{
  return _floatingViewerController.viewerController.recordingMode;
}

- (void)stopRecording
{
  [_floatingViewerController.viewerController recordStopOrCancelRequested];
}

- (void)titlebarStyleChanged:(BOOL)expanded
{
  [_inspectorViewController titlebarStyleChanged:expanded];
  [_layerListAndVariablesInspectorViewController titlebarStyleChanged:expanded];
}

- (BOOL)documentHasUpgrades
{
  return [_upgradeController compositionHasUpgrades];
}

- (IBAction)checkForComponentUpdates:(id)sender
{
  // Show status
  NSString *message = NSLocalizedString(@"Checking for component updates\u2026",
                                        @"Status message when manually checking for component updates");
  _editorStatusCheckingComponentUpdates = [DEEditorStatusHostView newProgressWithMessage:message];
  [self showEditorStatus:_editorStatusCheckingComponentUpdates];

  // Check for new versions of the sources on disk.
  auto __weak weakSelf = self;
  [[DESharedPatchLibrary sharedLibrary]
    checkForUserSourcesUpdatesOfType:DEPatchLibrarySourceTypeShared
                        systemLookup:self.modelController.patchLibrary.systemLookup
                          completion:^(NSUInteger newVersionsAvailable, NSArray<NSError *> *_Nullable errors) {
                            [weakSelf _processCheckForComponentUpdates:newVersionsAvailable errors:errors];
                          }];

  [[DEFalcoAnalytics sharedAnalytics] logManualCheckComponentUpdates];
}

- (void)_processCheckForComponentUpdates:(NSUInteger)newVersionsAvailable errors:(nullable NSArray<NSError *> *)errors
{
  DEReportMustFixIfNotMainThread();

  _localComponentsNewVersionsAvailable = _localComponentsNewVersionsAvailable || (newVersionsAvailable > 0);
  if (errors.count) {
    // Errors found.
    NSAlert *alert = [NSAlert new];
    alert.messageText =
      NSLocalizedString(@"Some components failed to update",
                        @"Title for when checking for updated `local` components and there were errors");
    alert.alertStyle = NSAlertStyleCritical;
    alert.informativeText = [NSString
      stringWithFormat:NSLocalizedString(
                         @"Updates were found but failed to be loaded. The Components need to be manually added again.",
                         @"Message when checking for updated `local` components and there were errors")];
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"Button title that dismisses the component update error")];
    [alert runModal];
  }

  // If no updates found, we need to check if the composition is using old components compared to the ones
  // loaded in the patch library. This can happen if user dismissed the updates when opening the file but
  // wants to update the components later.
  BOOL compositionUpdatesAvailable = NO;
  if (!_localComponentsNewVersionsAvailable) {
    compositionUpdatesAvailable = [_upgradeController compositionHasUpgrades];
  }

  id<DEComponentStore> componentStore = [DEComponentStoreManager sharedInstance];
  if (componentStore.componentStoreIsAvailable) {
    // Check for Component Store updates.
    _isCheckingForComponentsUpdates = YES;
    [componentStore componentStoreUpdateInstalledLibraries];
  } else {
    [self _componentUpdatesResult:compositionUpdatesAvailable
             newVersionsAvailable:_localComponentsNewVersionsAvailable];
  }

  if (_localComponentsNewVersionsAvailable) {
    [[DEFalcoAnalytics sharedAnalytics] logManualCheckLocalComponentFound:newVersionsAvailable];
  } else {
    [[DEFalcoAnalytics sharedAnalytics] logManualCheckLocalComponentNotFound];
  }
}

- (void)externalComponentsAvailable:(NSUInteger)newVersionsAvailable
{
  if (_isCheckingForComponentsUpdates) {
    BOOL newExternalVersions = newVersionsAvailable > 0;
    _isCheckingForComponentsUpdates = NO;
    auto __weak weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      if (auto strongSelf = weakSelf) {
        [strongSelf _componentUpdatesResult:NO
                       newVersionsAvailable:(newExternalVersions || strongSelf->_localComponentsNewVersionsAvailable)];

        if (newExternalVersions) {
          [[DEFalcoAnalytics sharedAnalytics] logManualCheckExternalComponentFound:newVersionsAvailable];
        } else {
          [[DEFalcoAnalytics sharedAnalytics] logManualCheckExternalComponentNotFound];
        }
      }
    });
  }
}

- (void)_componentUpdatesResult:(BOOL)compositionUpdatesAvailable newVersionsAvailable:(BOOL)newVersionsAvailable
{
  BOOL updatesAvailable = NO;
  [self hideEditorStatus:_editorStatusCheckingComponentUpdates];

  // Present upgrade sheet if there is are new versions or the composition is different to the one on the patch library.
  if (newVersionsAvailable || compositionUpdatesAvailable) {
    if (self.document.shouldCheckForUpgrades) {
      if (compositionUpdatesAvailable || [_upgradeController compositionHasUpgrades]) {
        [self showUpgradeSheet:DEUpgradeEntrypointComponentMenu];
        updatesAvailable = YES;
      }
    }
  }

  // No updates found.
  if (!updatesAvailable) {
    NSAlert *alert = [NSAlert new];
    alert.messageText =
      NSLocalizedString(@"Components are up to date!",
                        @"Title for when checking for updated `local` components and there are no updates");
    alert.alertStyle = NSAlertStyleInformational;
    alert.informativeText =
      [NSString stringWithFormat:NSLocalizedString(
                                   @"There are currently no updates available for your Component Libraries.",
                                   @"Message when checking for updated `local` components and there are no updates")];
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"Button title that dismisses the no component updates alert")];
    [alert runModal];
  }
}

- (IBAction)enterComponentPublishingFlow:(id)sender
{
  NSDocument *currentDocument = [[NSDocumentController sharedDocumentController] currentDocument];
  BOOL documentIsSaved = (currentDocument.fileURL != nil);

  if (documentIsSaved) {
    [self showComponentPublishingSheet];
  } else {
    [self promptUserToSaveBeforePublishComponent];
  }
}

- (void)promptUserToSaveBeforePublishComponent
{
  NSAlert *alert = [NSAlert new];
  NSString *title = NSLocalizedString(@"Save document?", nil);
  NSString *message = NSLocalizedString(@"This document needs to be saved before publishing.", nil);
  alert.messageText = title;
  alert.informativeText = message;
  [alert addButtonWithTitle:NSLocalizedString(@"Save", @"Button title that saves the document before publishing")];
  [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Button title that cancels publishing without saving")];

  NSModalResponse response = [alert runModal];

  if (response == NSAlertFirstButtonReturn) {
    NSDocument *currentDocument = [[NSDocumentController sharedDocumentController] currentDocument];
    [currentDocument saveDocument:nil];
  }
}

- (BOOL)_shouldEnableComponentPublishingItems
{
  // Check if document contains components.
  return self.modelController.composition.documentComponents.count > 0;
}

- (void)showComponentPublishingSheet
{
  const BOOL enableUploadToComponentStore = [DEComponentStoreManager sharedInstance].componentStoreIsAvailable;
  _systemPublishingWizardController =
    [[DESystemPublishingWizardController alloc] initWithDelegate:self
                                                 modelController:_modelController
                                                        document:_document
                                                mediaCoordinator:self
                                    enableUploadToComponentStore:enableUploadToComponentStore];

  [self presentViewControllerAsSheet:_systemPublishingWizardController];
  [[DEFalcoAnalytics sharedAnalytics] logComponentPublishingOpened];
}

- (BOOL)shouldShowExportSystemInMenu
{
  return _modelController.systemInfoModel != nil;
}

#pragma mark - DESplitViewItemObserver

- (void)splitViewItem:(DESplitViewItem *)item collapsedChanged:(BOOL)collapsed
{
  if (collapsed) {
    // If we've just hidden a view that was the first responder then we want
    // to update our first responder to a view that can also bubble events up the responder chain
    [self _setFirstResponderForFocus:self.focus];
  }

  if (item == _canvasSplitViewItem) {
    // When the canvas split item changes we should invalidate the floating viewer bounds
    [self invalidateFloatingViewerContainerBounds];
  }
}

#pragma mark - Helper Properties

- (NSString *)documentTitle
{
  return _document.displayName ?: _document.fileURL.lastPathComponent ?: _device.displayName;
}

- (nullable NSURL *)documentFileURL
{
  return _document.fileURL;
}

- (BOOL)updatePreviewVideoURL:(NSURL *)previewVideoURL error:(NSError **)error
{
  return [_document updatePreviewVideoURL:previewVideoURL error:error];
}

- (NSString *)documentIdentifier
{
  return _document.identifier;
}

- (nullable NSString *)previousDocumentIdentifier
{
  return _document.previousIdentifier;
}

- (nullable NSString *)pixelcloudShortCode
{
  return _document.pixelcloudCode;
}

- (DEDocumentEditorState *)documentEditorState
{
  return [DEDocumentEditorState newWithDocument:_document];
}

- (DEConnectionsOverlaySurface *)overlayConnectionsSurface
{
  return self.editorWindowController.overlayConnectionsSurface;
}

- (DEAnalyticsWithPatchStatistics *)analyticsWithPatchStatistics
{
  return self.document.analyticsWithPatchStatistics;
}

#pragma mark - Patch Loading

- (void)_updatePatchLoadingState
{
  DESharedPatchLoader *patchLoader = [DESharedPatchLoader sharedLoader];
  self.awaitingPatchLibraryLoading = patchLoader.loadingSources;
}

- (void)_applyLookupsToEditorSurfaces
{
  DEReportMustFixIfNotMainThread();

#if DEBUG
  [self.modelController.patchLibrary __checkForDuplicateHotkeys];
#endif
  DEReportMustFixIfNil(_editorSurfaceDispatcher, @"_editorSurfaceDispatcher not initialised");
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      controller.systemLookup = self->_modelController.patchLibrary.systemLookup;
      controller.prototypeNameLookup = self->_modelController.prototypeNameLookup;
    }
       withContext:NULL];
}

- (void)notifySplitViewSizeChanged
{
  [self.window.windowController notifySplitViewSizeChanged];
}

#pragma mark - Patch/Document Loading Callbacks

- (void)setAwaitingDocumentLoading:(BOOL)awaitingDocumentLoading
{
  DSetterReturnIfSameValue(_awaitingDocumentLoading, awaitingDocumentLoading);

  _awaitingDocumentLoading = awaitingDocumentLoading;

#if LOG_LOAD_TIMES
  static CFTimeInterval startTime;
  if (_awaitingDocumentLoading) {
    startTime = CACurrentMediaTime();
  } else {
    DLogDebug(@"--- Document load time: %0.4f", CACurrentMediaTime() - startTime);
  }
#endif

  [self _updateLoadingStatus];
  [self _checkIfReadyForInteraction];
  [self _attemptPatchUpgradeIfReady];
}

- (void)setAwaitingPatchLibraryLoading:(BOOL)awaitingPatchLibraryLoading
{
  DSetterReturnIfSameValue(_awaitingPatchLibraryLoading, awaitingPatchLibraryLoading);

  _awaitingPatchLibraryLoading = awaitingPatchLibraryLoading;

#if LOG_LOAD_TIMES
  static CFTimeInterval startTime;
  if (_awaitingOtherSourcesLoading) {
    startTime = CACurrentMediaTime();
  } else {
    DLogDebug(@"--- Other sources load time: %0.4f", CACurrentMediaTime() - startTime);
  }
#endif

  [self _updateLoadingStatus];
  [self _attemptPatchUpgradeIfReady];
}

- (void)_checkIfReadyForInteraction
{
  if (_awaitingDocumentLoading) {
    return;
  }

  [self readyForInteraction];
}

- (void)_attemptPatchUpgradeIfReady
{
  if (_awaitingDocumentLoading || _awaitingPatchLibraryLoading) {
    return;
  }

  // Only check for upgrades automatically if the document indicates it should.
  if (self.document.shouldCheckForUpgrades) {
    if ([_upgradeController compositionHasUpgrades]) {
      _localComponentsNewVersionsAvailable = YES;
      [_patchUpgradePromptViewController present];
      [_certificateNotification moveUpWithExtraDisplacement:YES];
    }
  }
}

- (void)_updateLoadingStatus
{
  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf __updateLoadingStatus];
  });
}

- (void)__updateLoadingStatus
{
  // Prefer to show the document loading status over the patch loading status as they are
  // both loading at the same time.
  NSString *message = nil;
  if (_awaitingDocumentLoading) {
    message = NSLocalizedString(@"Loading document\u2026", @"Status message when the document is loading.");
  } else if (_awaitingPatchLibraryLoading) {
    message = NSLocalizedString(@"Loading patch library\u2026", @"Status message when patches are loading.");
  }

  // If we have a message, show it. If we don't, then remove if we were showing one.
  if (message) {
    _editorStatusPatchLoading = [DEEditorStatusHostView newProgressWithMessage:message];
    [self showEditorStatus:_editorStatusPatchLoading];
  } else if (_editorStatusPatchLoading) {
    [self hideEditorStatus:_editorStatusPatchLoading];
    _editorStatusPatchLoading = nil;
  }
}

#pragma mark - Status

- (void)showEditorStatus:(DEEditorStatusHostView *)editorStatus
{
  BOOL shouldFadeIn = _editorStatusCurrent == nil;

  if (_editorStatusCurrent) {
    [_editorStatusCurrent removeFromSuperview];
    _editorStatusCurrent = nil;
  }
  [_patchUpgradePromptViewController moveNotificationUp];
  [_certificateNotification moveUpWithExtraDisplacement:NO];

  _editorStatusCurrent = editorStatus;
  [self.view addSubview:_editorStatusCurrent];
  [_editorStatusCurrent setFrameBasedOnParentFrame:self.view.frame];

  if (shouldFadeIn) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"opacity"];
    animation.duration = 0.3;
    animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    animation.fromValue = @0;
    animation.toValue = @1;
    [_editorStatusCurrent.layer addAnimation:animation forKey:@"fadeIn"];
  }
}

- (void)hideEditorStatus:(DEEditorStatusHostView *)editorStatus
{
  if (_editorStatusCurrent == editorStatus) {
    [CATransaction begin];
    CABasicAnimation *animation = (CABasicAnimation *)[_editorStatusCurrent.layer animationForKey:@"fadeOut"];
    if (!animation) {
      animation = [CABasicAnimation animationWithKeyPath:@"opacity"];
      animation.fillMode = kCAFillModeForwards;
      animation.duration = 0.3;
      animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
      animation.fromValue = @1;
      animation.toValue = @0;
      animation.removedOnCompletion = NO;
      animation.delegate = self;
      [CATransaction setCompletionBlock:^{
        [self->_patchUpgradePromptViewController moveNotificationDown];
        [self->_certificateNotification moveDownWithExtraDisplacement:NO];
      }];
      [_editorStatusCurrent.layer addAnimation:animation forKey:@"fadeOut"];
    }
    [CATransaction commit];
  } else {
    // If we are not the current status view, we shouldn't be shown, but remove from
    // superview just to be safe.
    [editorStatus removeFromSuperview];
  }
}

- (void)animationDidStop:(CAAnimation *)anim finished:(BOOL)flag
{
  CABasicAnimation *fadeOutAnimation = (CABasicAnimation *)[_editorStatusCurrent.layer animationForKey:@"fadeOut"];
  if (anim == fadeOutAnimation) {
    [_editorStatusCurrent removeFromSuperview];
    _editorStatusCurrent = nil;
  }
}

#pragma mark - DEEditorStatusResponder

- (void)editorStatusDidClickEmptySpace:(DEEditorStatusHostView *)editorStatus
{
  if (editorStatus.dismissOnClick) {
    [self hideEditorStatus:editorStatus];
  }
}

- (void)editorStatusDidClickButton:(DEEditorStatusHostView *)editorStatus
{
  if (editorStatus == _editorStatusJavascriptError) {
    self.editor.focus = [DEEditorFocus graphPatch:_lastErrorPatchID];
    if (![_bottomHUDContainerViewController isDrawerExpanded]) {
      const NSUInteger consoleIndex = [_HUDSurfaces indexOfObject:_consoleTableController];
      if (consoleIndex == NSNotFound) {
        DEReportMustFix(@"Failed to find the Console in HUD Surfaces");
        return;
      }
      [_bottomHUDContainerViewController showSurfaceAtIndex:consoleIndex];
    }
  } else if (editorStatus == _editorStatusSemaphoreMissingFonts) {
    // Remove the toast immediately so that it doesn't show while alert shows
    [_editorStatusSemaphoreMissingFonts removeFromSuperview];
    _editorStatusSemaphoreMissingFonts = nil;

    // Show alert with fonts
    [self _showSemaphoreMissingFontsAlert];
  }
  [self hideEditorStatus:editorStatus];
}

#pragma mark - Shortcuts

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item
{
  SEL action = item.action;
  NSMenuItem *menuItem = [(id<NSObject>)item respondsToSelector:@selector(setState:)] ? (NSMenuItem *)item : nil;

  // Edit
  if (action == @selector(replaceWithSubmenu:)) {
    return [self _replaceablesForSelection].count > 0;
  } else if (action == @selector(toggleHitAreaSetupMode:)) {
    return [self _canToggleHitAreaSetupMode];
  } else if (action == @selector(copy:) || action == @selector(copyAsJSON:) || action == @selector(cut:) ||
             action == @selector(duplicate:) || action == @selector(delete:)) {
    return self.focus.selectedPatches.count > 0;
  }
  // Layer
  else if (action == @selector(showLayerPicker:)) {
    DEAnalyticsSource source = static_cast<DEAnalyticsSource>(menuItem.tag);
    DEPatchPickerAction pickerAction = DEPatchPickerActionFromDEAnalyticsSource(source);
    if (pickerAction == DEPatchPickerActionReplace) {
      return self.canInsertLayersInCurrentContainer && self.editor.focus.selectedPatches.count == 1;
    } else {
      return self.canInsertLayersInCurrentContainer && [self canEditCurrentContainer];
    }
  }
  // Component
  else if (action == @selector(createComponent:)) {
    return [self canEditCurrentContainer];
  } else if (action == @selector(detachComponent:)) {
    return [self.focus selectionCanDetachComponentsInCurrentContainer:self.currentContainer
                                                   currentComposition:self.modelController.composition];
  } else if (action == @selector(checkForComponentUpdates:)) {
    return (!_awaitingDocumentLoading && !_awaitingPatchLibraryLoading);
  }
  // Layer List Hiding/Showing
  else if (action == @selector(toggleLayerHierarchyCollapsed:)) {
    NSSplitViewItem *layerHierarchyItem =
      [_splitViewController splitViewItemForViewController:_layerListAndVariablesInspectorViewController];
    if (layerHierarchyItem.isCollapsed) {
      menuItem.title = NSLocalizedString(@"Show Layers", nil);
    } else {
      menuItem.title = NSLocalizedString(@"Hide Layers", nil);
    }
  }
  // Inspector Hiding/Showing
  else if (action == @selector(toggleInspector:)) {
    NSSplitViewItem *const inspectorItem =
      [_splitViewController splitViewItemForViewController:_inspectorViewController];
    menuItem.title =
      inspectorItem.isCollapsed ? NSLocalizedString(@"Show Inspector", nil) : NSLocalizedString(@"Hide Inspector", nil);
  }
  // View showing/hiding
  else if (action == @selector(showCanvas:)) {
    // Only allow showing canvas if enabled for current container.
    return [_canvasController canvasIsEnabledForCurrentContainer:self.currentContainer];
    if (self.interfaceHidden) {
      // Don't allow switching views when the interface is collapsed
      return NO;
    } else {
      // Only allow showing canvas if enabled for current container.
      return [_canvasController canvasIsEnabledForCurrentContainer:self.currentContainer];
    }
  } else if (action == @selector(showPatchEditor:)) {
    // Don't allow switching views when the interface is collapsed
    return !self.interfaceHidden;
  }
  // Javascript
  else if (action == @selector(toggleShowJavascriptConsole:)) {
    if ([_bottomHUDContainerViewController isDrawerExpanded]) {
      menuItem.title = @"Hide JavaScript Console";
    } else {
      menuItem.title = @"Show JavaScript Console";
    }
  }
  // Debug
  else if (action == @selector(debugPatchGeneratedFrom:)) {
    auto *const model = [self _selectedPatchInstance];
    if (model) {
      if (model.editorData.isGenerated) {
        menuItem.title =
          [NSString stringWithFormat:@"%@ was generated by %@", model.name, model.editorData.generationSource];
      } else {
        menuItem.title = [NSString stringWithFormat:@"%@ was user generated", model.name];
      }
    } else {
      menuItem.title = @"Select a patch to see where it was generated from";
      return NO;
    }
  } else if (action == @selector(debugFirstResponder:)) {
    menuItem.title = [NSString stringWithFormat:@"Log Responder Chain. First Responder: (%@): %@",
                                                NSApp.keyWindow.title,
                                                NSApp.keyWindow.firstResponder];
  } else if (action == @selector(toggleDebugShowHiddenPatchesAndPorts:)) {
    [menuItem setState:DEPreferences.showHiddenPatchesAndPorts];
  } else if (action == @selector(toggleDebugShowPatchAndPortIdentifiers:)) {
    [menuItem setState:DEPreferences.showPatchAndPortIdentifiers];
  } else if (action == @selector(copyCurrentValuesAsDefaults:)) {
    return [self shouldAllowCopyCurrentValuesAsDefaults];
  } else if (action == @selector(debugRestoreInvalidLayerHierarchy:)) {
    return [self.currentContainer hasInvalidLayerHierarchy];
  }
  // Debug copying identifiers
  else if (action == @selector(debugCopyPatchIdentifier:)) {
    // Check if we have a patch selected
    auto *const model = [self _selectedPatchInstance];
    if (!model || self.focus.selectedPatch == DEIdentifierInvalid) {
      menuItem.title = @"No patch selected";
      menuItem.submenu = nil;
      return NO;
    } else {
      menuItem.title = [NSString stringWithFormat:@"Copy %@ Identifier", model.name];
      menuItem.representedObject = model;

      const auto portMenuTitle = [](DEPortModel *port) {
        return [NSString stringWithFormat:@"Copy %@ identifier", port.name ?: @"Untitled Port"];
      };

      NSMenu *subMenu = [NSMenu new];
      [subMenu addItemWithTitle:@"Inputs" action:nil keyEquivalent:@""];
      for (DEPortModel *input in model.inputs) {
        NSMenuItem *copyInput = [[NSMenuItem alloc] initWithTitle:portMenuTitle(input)
                                                           action:@selector(debugCopyPortIdentifier:)
                                                    keyEquivalent:@""];
        copyInput.representedObject = input;
        [subMenu addItem:copyInput];
      }
      [subMenu addItem:[NSMenuItem separatorItem]];
      [subMenu addItemWithTitle:@"Outputs" action:nil keyEquivalent:@""];
      for (DEPortModel *output in model.outputs) {
        NSMenuItem *copyOutput = [[NSMenuItem alloc] initWithTitle:portMenuTitle(output)
                                                            action:@selector(debugCopyPortIdentifier:)
                                                     keyEquivalent:@""];
        copyOutput.representedObject = output;
        [subMenu addItem:copyOutput];
      }

      menuItem.submenu = subMenu;
      return YES;
    }
  } else if (action == @selector(debugCopyPatchPrototype:)) {
    if (auto *const instance = [self _selectedPatchInstance]) {
      menuItem.title = [NSString stringWithFormat:@"Copy %@ Prototype (%@)", instance.name, instance.prototype];
      menuItem.representedObject = instance;
      return YES;
    } else if (auto *const component = [self _selectedDocumentComponentMain]) {
      menuItem.title = [NSString stringWithFormat:@"Copy %@ Prototype (%@)", component.name, component.prototype];
      menuItem.representedObject = component;
      return YES;
    }
    menuItem.title = @"No patch selected";
    menuItem.submenu = nil;
    return NO;
  }
  // Patch Library
  else if (action == @selector(addSelectedComponentToLibrary:)) {
    auto *const patch = [self _selectedPatchInstance];
    menuItem.title = [self titleForAddComponentToLibrary:patch];
    return patch && [self canAddComponentToLibrary];
  } else if (action == @selector(addToOtherLibrary:)) {
    return [self canAddComponentToLibrary];
  }
  // Linking/Unlinking Prototypes
  else if (action == @selector(unlinkPatch:)) {
    auto *const patch = [self _selectedPatchInstance];
    menuItem.title = [self titleForUnlinkComponent:patch];
    return patch && [self canUnlinkPatch:patch];
  } else if (action == @selector(relinkPatch:)) {
    auto *const patch = [self _selectedPatchInstance];
    menuItem.title = [self titleForRelinkComponent:patch];
    return patch && [self canRelinkPatch:patch];
  }
  // Patch Groups/Components
  else if (action == @selector(menuEditMainComponent:)) {
    auto *const instance = [self _selectedPatchInstance];
    return [self canEnterPatchGroupInstance:instance];
  } else if (action == @selector(menuEnterComponent:)) {
    if (auto *const instance = [self _selectedPatchInstance]) {
      return [self canEnterPatchGroupInstance:instance];
    } else if (auto *const component = [self _selectedDocumentComponentMain]) {
      return YES;
    } else {
      return NO;
    }
  } else if (action == @selector(menuExitComponent:)) {
    return [self.editor canExitCurrentContainerGroup];
  }
  // Components
  else if (action == @selector(createComponent:)) {
    return [self canCreateComponent];
  }
  // Copy/Paste
  else if (action == @selector(pasteAlternate:)) {
    NSPasteboard *p = [NSPasteboard generalPasteboard];
    if ([DEPasteInfo pasteboardContainsSemaphoreData:p]) {
      menuItem.title = NSLocalizedString(@"Paste as Layers", @"Menu item title to paste copied layers as layers.");
      return YES;
    } else {
      menuItem.title = NSLocalizedString(@"Paste in Graph", @"Menu item title to paste patches in graph.");
      return [DEPasteInfo pasteboardContainsImageData:p];
    }
  } else if (action == @selector(paste:)) {
    NSPasteboard *p = [NSPasteboard generalPasteboard];
    if ([DEPasteInfo pasteboardContainsPatchData:p]) {
      DEPasteInfo *pasteInfo =
        [DEPasteInfo pasteInfoFromPasteboard:p
                                   withFocus:self.focus
                         resourceDestination:self.modelController.resourceManager.cacheDirectoryURL];
      if (pasteInfo.patch) {
        return [self.editor canBePasted:pasteInfo.patch];
      }
    }
  }
  // Copy/Paste Style
  else if (action == @selector(pasteStyle:)) {
    NSPasteboard *p = [NSPasteboard generalPasteboard];
    return (([DEPasteInfo pasteboardContainsLayerStyleData:p] || [DEPasteInfo pasteboardContainsPatchData:p]) &&
            self.focus.selectedPatches.count);
  } else if (action == @selector(copyStyle:)) {
    return _firstLayer(self.focus.selectedPatches, self.currentContainer) != nil;
  }
  // Text Formatting
  else if (action == @selector(boldText:) || action == @selector(italicsText:) || action == @selector(underlineText:)) {
    BOOL isTextLayer = NO;
    BOOL hasFocus = self.focus.selectedPatch != DEIdentifierInvalid;
    if (hasFocus) {
      auto *const patch = [self _selectedPatchInstance];
      isTextLayer = [patch.prototype isEqualToString:DEPatchPrototypeTextLayer];
    }
    return isTextLayer;
  } else if (action == @selector(rasterizeLayersInComposition:)) {
    return self.currentContainer.isRoot;
  }
  // Hide Asset Manager from menu if preference is disabled
  else if (action == @selector(showAssetManager:)) {
    menuItem.hidden = !self.modelController.resourceManager.hasResources;
  }
  // Handling Publish component update menu items
  else if (action == @selector(enterComponentPublishingFlow:)) {
    BOOL havePublishToSystemBefore = (_modelController.systemInfoModel != nil);
    menuItem.title = havePublishToSystemBefore
      ? NSLocalizedString(@"Publish Component Updates", @"Publish Component Updates")
      : NSLocalizedString(@"Publish Components", nil);

    return [self _shouldEnableComponentPublishingItems];
  } else if ([menuItem.title isEqualToString:@"Export System"]) {
    // Hide Export System from menu if not in an editor window or no system to export
    menuItem.hidden = ![self shouldShowExportSystemInMenu];
  } else if (action == @selector(collapseLayers:)) {
    return self.currentContainer.layerHierarchy.topLayers.count > 0;
  }
  return YES;
}

- (void)collapseLayers:(id)sender
{
  NSArray<NSNumber *> *currentSelection = self.focus.selectedPatches;
  BOOL layerResponder = (self.focus.responder == DEEditorResponderLayers);
  // This call will reset the selection, that's why we stored it first.
  [self.layerListViewController closeAllLayers];
  [self.editor collapseAllLayersInCurrentContainerPreservingPathOfLayers:currentSelection];
  // Restore the selection at the end.
  if (layerResponder) {
    self.focus = [DEEditorFocus layerPatches:currentSelection];
  }
}

- (void)insertNewPatch:(id)sender
{
  [_patchEditorController insertNewPatch:sender];
}

- (BOOL)handleSpecialHotkeyWithEvent:(NSEvent *)e
{
  using diamond::engine::shortcut::CollapseLayersShortcut;
  using diamond::toNSString;
  NSString *activeShortcut = [DEKeyboardHelper stringFromKeyCode:e.keyCode modifier:e.modifierFlags];
  NSString *collapseLayersShortcut = toNSString(CollapseLayersShortcut);
  if ([collapseLayersShortcut isEqualToString:activeShortcut] &&
      self.currentContainer.layerHierarchy.topLayers.count > 0) {
    [self collapseLayers:self];
    return YES;
  }
  return NO;
}

- (BOOL)handleReleaseSpecialHotkeyWithEvent:(NSEvent *)e
{
  return NO;
}

- (BOOL)handleHotkey:(NSString *)hotkey withEvent:(NSEvent *)event
{
  return NO;
}

#pragma mark - Values

- (void)setValue:(DEValue *)value forPort:(DEIdentifier)port
{
  [_portValuesManager writeValue:value forPort:port];
}

- (void)setValue:(DEValue *)value component:(NSUInteger)component forPort:(DEIdentifier)port
{
  [_portValuesManager writeValue:value component:component forPort:port];
}

- (void)setValue:(DEValue *)value forPort:(DEIdentifier)port onRange:(NSRange)range
{
  [_portValuesManager writeValue:value forPort:port component:NSNotFound onRange:range];
}

- (void)setAnchorPoint:(DEValue *)value
             forPortID:(DEIdentifier)portID
             onLayerID:(DEIdentifier)layerID
        updatePosition:(BOOL)shouldUpdatePosition
{
  DEAnchorPortValueSetter *setter = [DEAnchorPortValueSetter setterWithAnchorValue:value
                                                                             layer:layerID
                                                                  currentContainer:self.currentContainer
                                                                        screenSize:self.device.screenSize
                                                                 rendererInspector:self.rendererInspector
                                                                    updatePosition:shouldUpdatePosition];

  [self setValue:setter.anchorValue forPort:portID];

  if (shouldUpdatePosition) {
    [self setValue:setter.updatedPositionValue forPort:setter.positionPort.identifier];
  }
}

- (void)setSizeValues:(NSDictionary<NSNumber *, DEValue *> *)values component:(NSUInteger)component
{
  [_editor setSizeValues:values component:component];
}

- (void)setSmartLayout:(BOOL)enabled onGroupLayer:(DEPatchInstance *)groupLayer
{
  auto propValuesImpl = [[DECanvasPropertyValues alloc] initWithPatch:self.currentContainerInsertionModel.patch
                                                           portValues:_portValuesManager.portValues
                                                         bindingState:self.bindingsState
                                                    rendererInspector:self.rendererInspector
                                                               device:self.device
                                                           mainLookup:self.modelController.mainLookup];
  [_editor setSmartLayout:enabled
               onGroupLayer:groupLayer
          portValuesManager:&_portValuesManager
    propertyValuesInterface:propValuesImpl
              bindingsState:self.bindingsState];
}

- (nullable DEValue *)valueForPort:(DEPortModel *)port ofPatch:(nullable DEPatchInstance *)patch
{
  return [_portValuesManager readValueForPort:port ofPatch:patch];
}

- (DEValue *)valueForPort:(DEPortModel *)port ofPatch:(DEPatchInstance *)patch component:(NSUInteger)component
{
  return [_portValuesManager readValueForPort:port ofPatch:patch component:component];
}

#pragma mark - DEModelControllerBindingDataSource

- (DEPortBindingModel *)portValuesManagerBindingModelForPort:(DEIdentifier)portId patch:(DEIdentifier)patchId
{
  return [_bindingsState bindingForLayerPort:portId onPatch:patchId];
}

#pragma mark - DEEditorDelegate

- (BOOL)editor:(DEEditor *)editor shouldChangeFocusAfterMutations:(DEEditorFocus *)focus
{
  // If we are actively editing a field then we don't want to apply the focus during a mutation
  // as this will cause the text field to end editing - so prevent the model controller from updating focus now
  if ([self.window.firstResponder isKindOfClass:[NSText class]]) {
    DEReportWarning(@"Tried to change the focus but there was an active field being edited so skipping");
    return NO;
  }
  return YES;
}

- (void)editorChangedContainerLoopIndexOrCount:(DEEditor *)editor
{
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller updateContainerLoopIndex:editor.patchBackStack.topLoopIndex
                                 loopCount:editor.patchBackStack.topLoopCount];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)editorChangedPatchGraphSearchQuery:(DEEditor *)editor
{
  [self.patchEditorController.patchEditorView restorePatchGraphSearchQuery:editor.patchBackStack.topSearchQuery];
}

- (void)presentRecoverableErrorModally:(NSError *)error
{
  [self presentError:error];
}

- (void)editor:(DEEditor *)editor revealPatches:(NSArray<NSNumber *> *)patches
{
  // The patch editor lays out a container it just entered on the next run loop.
  auto __weak weakSelf = self;
  [DRunLoopObserver performOnNextRunloop:^{
    [weakSelf _framePatchesInPatchEditor:patches];
  }];
}

- (void)_framePatchesInPatchEditor:(NSArray<NSNumber *> *)patches
{
  DEPatchEditorView *const patchEditorView = _patchEditorController.patchEditorView;
  const CGRect frame = [patchEditorView boundingRectOfPatches:patches];
  if (!CGRectIsNull(frame) && !CGRectIsEmpty(frame)) {
    [patchEditorView ensureRectIsVisibleAndCenter:frame];
  }
}

- (void)didPopBackToContainer:(DEPatchContainer *)container
{
  // Here, we only want to check the model otherwise the banner will
  // show if any UI is preventing editing
  BOOL shouldShowBanner = ![self.editor canEditModelInCurrentContainer];
  shouldShowBanner ? [self _showUnlinkBannerForPatch:container]
                   : [self showComponentUnlinkBanner:NO forPatch:nil withSystemInfoName:nil];
}

- (void)trackComponentUnlinkAnalytic:(DEPatchInstance *)patch
{
  [self trackUnlinkComponent:patch containerType:self.currentContainer.containerType];
}

- (DEPatchGraphSearchQuery *)patchGraphSearchQuery
{
  return [self.patchEditorController.patchEditorView patchGraphSearchQuery];
}

- (BOOL)editorCanEditCurrentContainer:(DEEditor *)editor
{
  return _allowMutationsWhileUnlinking || [self canEditCurrentContainer];
}

#pragma mark - Document Gradients

- (NSArray<DEValue *> *)documentGradientsForEditor:(DEEditor *)editor
{
  DDocumentColors *colorsModel = self.document.documentColors;
  if (!colorsModel) {
    return @[];
  }

  NSMutableArray<DEValue *> *gradients = [NSMutableArray array];
  for (DEGradientColor *gradient in colorsModel.gradientColors) {
    [gradients addObject:[DEValue valueWithGradientColor:[gradient toEngineGradientColor]]];
  }
  return gradients;
}

- (void)editor:(DEEditor *)editor didSaveDocumentGradient:(DEValue *)gradientValue
{
  if (!self.document) {
    return;
  }

  DDocumentColors *colorsModel = self.document.documentColors;
  NSMutableArray<DEGradientColor *> *gradients =
    colorsModel ? [colorsModel.gradientColors mutableCopy] : [NSMutableArray array];

  DEGradientColor *newGradient = [DEGradientColor fromDictionaryRepresentation:gradientValue.unstructured];
  if (newGradient) {
    [gradients addObject:newGradient];
  }

  DDocumentColors *updatedModel =
    [[DDocumentColors alloc] initWithSolidColors:colorsModel.solidColors ?: @[]
                                  gradientColors:gradients
                                     fileVersion:colorsModel ? colorsModel.fileVersion : 1];
  self.document.documentColors = updatedModel;
}

- (void)editor:(DEEditor *)editor didDeleteDocumentGradientAtIndex:(NSUInteger)index
{
  DDocumentColors *colorsModel = self.document.documentColors;
  if (!colorsModel || index >= colorsModel.gradientColors.count) {
    return;
  }

  // Register current state for undo using coalesced undo system
  DEUndoManager *undoManager = DESafeCastToClass(self.document.undoManager, DEUndoManager);
  [undoManager registerCoalescedUndoWhenSomethingNewChanges];
  [undoManager registerUndoDocumentColors:colorsModel];
  [undoManager
    setActionName:NSLocalizedString(@"Delete Gradient", @"Undo action name for deleting a document gradient")];

  NSMutableArray<DEGradientColor *> *gradients = [colorsModel.gradientColors mutableCopy];
  [gradients removeObjectAtIndex:index];

  DDocumentColors *updatedModel = [[DDocumentColors alloc] initWithSolidColors:colorsModel.solidColors ?: @[]
                                                                gradientColors:gradients
                                                                   fileVersion:colorsModel.fileVersion];
  self.document.documentColors = updatedModel;
}

- (void)editor:(DEEditor *)editor restoreDocumentColors:(DDocumentColors *)documentColors
{
  // Capture current state for redo before restoring (matches pattern in DEModelController)
  DDocumentColors *currentColors = self.document.documentColors;
  if (currentColors) {
    [[self.document.undoManager prepareWithInvocationTarget:self] editor:editor restoreDocumentColors:currentColors];
  }
  self.document.documentColors = documentColors;

  // Refresh the shared color picker's document colors
  [DEColorPickerController refreshDocumentGradients];
  [DEColorPickerController refreshDocumentColors];
}

#pragma mark - Document Colors

- (NSArray<DEValue *> *)documentColorsForEditor:(DEEditor *)editor
{
  DDocumentColors *colorsModel = self.document.documentColors;
  if (!colorsModel) {
    return @[];
  }

  NSMutableArray<DEValue *> *colors = [NSMutableArray array];
  for (DEGradientColor *solidColor in colorsModel.solidColors) {
    [colors addObject:[DEValue valueWithGradientColor:[solidColor toEngineGradientColor]]];
  }
  return colors;
}

- (void)editor:(DEEditor *)editor didSaveDocumentColor:(DEValue *)colorValue
{
  if (!self.document) {
    return;
  }

  DDocumentColors *colorsModel = self.document.documentColors;
  NSMutableArray<DEGradientColor *> *solidColors =
    colorsModel ? [colorsModel.solidColors mutableCopy] : [NSMutableArray array];

  // Register current state for undo
  DEUndoManager *undoManager = DESafeCastToClass(self.document.undoManager, DEUndoManager);
  [undoManager registerCoalescedUndoWhenSomethingNewChanges];
  [undoManager registerUndoDocumentColors:colorsModel];
  [undoManager setActionName:NSLocalizedString(@"Add Color", @"Undo action name for adding a document color")];

  DEGradientColor *newColor = [DEGradientColor fromDictionaryRepresentation:colorValue.unstructured];
  if (newColor) {
    [solidColors addObject:newColor];
  }

  DDocumentColors *updatedModel =
    [[DDocumentColors alloc] initWithSolidColors:solidColors
                                  gradientColors:colorsModel.gradientColors ?: @[]
                                     fileVersion:colorsModel ? colorsModel.fileVersion : 1];
  self.document.documentColors = updatedModel;
}

- (void)editor:(DEEditor *)editor didDeleteDocumentColorAtIndex:(NSUInteger)index
{
  DDocumentColors *colorsModel = self.document.documentColors;
  if (!colorsModel || index >= colorsModel.solidColors.count) {
    return;
  }

  // Register current state for undo using coalesced undo system
  DEUndoManager *undoManager = DESafeCastToClass(self.document.undoManager, DEUndoManager);
  [undoManager registerCoalescedUndoWhenSomethingNewChanges];
  [undoManager registerUndoDocumentColors:colorsModel];
  [undoManager setActionName:NSLocalizedString(@"Delete Color", @"Undo action name for deleting a document color")];

  NSMutableArray<DEGradientColor *> *solidColors = [colorsModel.solidColors mutableCopy];
  [solidColors removeObjectAtIndex:index];

  DDocumentColors *updatedModel = [[DDocumentColors alloc] initWithSolidColors:solidColors
                                                                gradientColors:colorsModel.gradientColors ?: @[]
                                                                   fileVersion:colorsModel.fileVersion];
  self.document.documentColors = updatedModel;
}

#pragma mark - Inspector

- (void)toggleInspector:(id)sender
{
  NSSplitViewItem *const inspectorItem = [_splitViewController splitViewItemForViewController:_inspectorViewController];
  inspectorItem.collapsed = !inspectorItem.collapsed;
}

#pragma mark - Layer Hierarchy

- (void)toggleLayerHierarchyCollapsed:(id)sender
{
  NSSplitViewItem *layerHierarchyItem =
    [_splitViewController splitViewItemForViewController:_layerListAndVariablesInspectorViewController];
  layerHierarchyItem.collapsed = !layerHierarchyItem.collapsed;
}

- (BOOL)canInsertLayersInPatch:(DEPatchModel *)patch
{
  return ([self.modelController.composition isRoot:patch.identifier]) || patch.type == DEPatchTypeLayer;
}

- (void)addLayerInteraction:(DEIdentifier)patchId
             patchPrototype:(NSString *)patchPrototype
                  component:(NSInteger)componentIndex
{
  [_patchEditorController addLayerInteraction:patchId patchPrototype:patchPrototype component:componentIndex];
}

- (void)addLayerBindingForPort:(DEPortModel *)layerPort onLayerPatch:(DEPatchInstance *)layerPatch
{
  [_patchEditorController addLayerBindingForPort:layerPort onLayerPatch:layerPatch];
}

- (void)addLayerBindingForPort:(DEPortModel *)layerPort
                     component:(NSUInteger)component
                  onLayerPatch:(DEPatchInstance *)layerPatch
{
  [_patchEditorController addLayerBindingForPort:layerPort component:component onLayerPatch:layerPatch];
}

- (void)addLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
{
  [_patchEditorController addLayerBindingForPorts:layerPorts];
}

- (void)addLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
                      component:(NSUInteger)component
{
  [_patchEditorController addLayerBindingForPorts:layerPorts component:component];
}

- (void)removeLayerBindingForPort:(DEPortModel *)layerPort onLayerPatch:(DEPatchInstance *)layerPatch
{
  [_patchEditorController removeLayerBindingForPort:layerPort onLayerPatch:layerPatch];
}

- (void)removeLayerBindingForPort:(DEPortModel *)layerPort
                        component:(NSUInteger)component
                     onLayerPatch:(DEPatchInstance *)layerPatch
{
  [_patchEditorController removeLayerBindingForPort:layerPort component:component onLayerPatch:layerPatch];
}

- (void)removeLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
{
  [_patchEditorController removeLayerBindingForPorts:layerPorts];
}

- (void)removeLayerBindingForPorts:(NSArray<DPair<DEPortModel *, DEPatchInstance *> *> *)layerPorts
                         component:(NSUInteger)component
{
  [_patchEditorController removeLayerBindingForPorts:layerPorts component:component];
}

- (void)addOutputBindingForPort:(DEPortModel *)layerPort onLayerPatch:(DEPatchInstance *)layerPatch
{
  [_patchEditorController addOutputBindingForPort:layerPort onLayerPatch:layerPatch];
}

- (void)showPatchInfo
{
  const DEPatchSelectionType currentSelectionType = [self _currentSelectionType];
  if (currentSelectionType == DEPatchSelectionLayerPatches) {
    [_layerListViewController showPatchInfoForLayer];
  } else if (currentSelectionType == DEPatchSelectionComponents) {
    [_componentListViewController showPatchInfoForLayer];
  }
}

- (void)toggleLockedLayer:(DEIdentifier)layerIdentifier
{
  DEPatchEditorData *ed = self.currentContainer.editorData;
  BOOL isLocked = [ed.lockedLayers containsObject:@(layerIdentifier)];
  [_editor layer:layerIdentifier setLocked:!isLocked];
}

- (void)setHoveredLayer:(DEIdentifier)hoveredLayer
{
  DSetterReturnIfSameValue(_hoveredLayer, hoveredLayer);
  _hoveredLayer = hoveredLayer;

  NSMutableArray<NSNumber *> *hoveredLayers = [NSMutableArray array];
  if (_hoveredLayer != DEIdentifierInvalid) {
    // Note that the order of these hovered layers is important. Only the first one is used for
    // show measurements based on hovered layer. Renderers today only support showing one callout
    // layer and will only show the first one they find.
    [hoveredLayers addObject:@(_hoveredLayer)];

    // Special logic for when inspecting an instance (of a component).
    if (const DEIdentifier containerInstanceID = _editor.instanceToObserveValuesOf.legacyPatchID) {
      // Check if the hovered layer is one of the root layers of the component.
      const BOOL onRootLayerInComponent =
        [self.currentContainer.layerHierarchy.topLayers
          de_firstObjectPassingTest:^BOOL(DELayer *layer, NSUInteger idx, BOOL *stop) {
            return layer.identifier == hoveredLayer;
          }] != nil;
      if (onRootLayerInComponent) {
        // If the hovered layer IS one of the root layers of the component, then we should also pass the
        // instance identifier of the component (which is the instance being observed) as that is what
        // the root layers of the component are rendered as, so that identifier will exist for this layer.
        [hoveredLayers addObject:@(containerInstanceID)];
      } else {
        // If the hovered layer is NOT one of the root layers of the component, then we should make sure
        // to map the main layer identifier to the instance layer identifier in this instance so that it
        // will also show as hovered inside the instance.
        const DEIdentifier remappedID = DIdentifierComponentMapToInstance(containerInstanceID, 0, _hoveredLayer);
        [hoveredLayers addObject:@(remappedID)];
      }
    }
  }

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller setHoveredLayers:hoveredLayers];
    }
       withContext:NSStringFromSelector(_cmd)];
}

#pragma mark - Canvas

- (void)canvasStateDidUpdate:(DECanvasStateModel *)canvasState
{
  if (!canvasState) {
    return;
  }

  // If this is the current state by identifier then notify that the instance has changed
  if (self.editor.selectedRenderer == canvasState.stateID) {
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.canvasState = canvasState;
      }
         withContext:NSStringFromSelector(_cmd)];
  }
}

- (id<DECanvasInterface>)canvasInterface
{
  return _canvasController;
}

- (void)alignLayersWithAlignmentOperation:(DECanvasAlignmentOperation)operation
{
  [self.canvasInterface alignLayersWithAlignmentOperation:operation];
}

- (CGSize)artboardSizeFromIdentifier:(DEIdentifier)artboardId
{
  DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:artboardId];

  if (patchInstance.isArtboard) {
    DECanvasStateModel *canvasState = [self.modelController.composition.canvasStates
      de_firstObjectPassingTest:^BOOL(DECanvasStateModel *obj, NSUInteger idx, BOOL *stop) {
        return (obj.patchID == patchInstance.identifier);
      }];

    if (canvasState && !CGSizeEqualToSize(CGSizeZero, canvasState.resizableSize)) {
      return canvasState.resizableSize;
    } else {
      return self.device.screenSize;
    }
  } else {
    // If this is not an artboard return 0 size
    return CGSizeZero;
  }
}

#pragma mark - Editor Focus

- (void)_invalidateKeyWindowForEditorFocus:(DEEditorFocus *)focus
{
  if (self.focus.responder == DEEditorResponderViewer) {
    [_floatingViewerController.windowController.window makeKeyWindow];
  } else {
    [self.view.window makeKeyWindow];
  }
}

- (void)_setFirstResponderForFocus:(DEEditorFocus *)focus
{
  switch (self.focus.responder) {
    case DEEditorResponderViewer:
      [self
        _makeFirstViewResponderOfParentWindow:self.floatingViewerController.viewerController.viewToMakeFirstResponder];
      break;
    case DEEditorResponderLayers: {
      if (!self.canvasController.view.hidden) {
        if (focus.target == DEEditorFocusTargetLayerSearchResult) {
          [self _makeFirstViewResponderOfParentWindow:self.layerSearchViewController.view];
        } else {
          [self _makeFirstViewResponderOfParentWindow:self.canvasController.view];
          _lastFocusEditor = DEEditorLastActiveEditorCanvas;
        }
      } else {
        if (focus.target == DEEditorFocusTargetLayerSearchResult) {
          [self _makeFirstViewResponderOfParentWindow:self.layerSearchViewController.view];
        } else {
          [self _makeFirstViewResponderOfParentWindow:self.inspectorViewController.view];
        }
      }
      break;
    }
    case DEEditorResponderPatchEditor: {
      [self _makeFirstViewResponderOfParentWindow:self.patchEditorController.view];
      _lastFocusEditor = DEEditorLastActiveEditorPatchGraph;
      break;
    }
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEEditorResponder, self.focus.responder);
      break;
  }
}

- (void)_makeFirstViewResponderOfParentWindow:(NSView *)view
{
  NSWindow *window = view.window;
  if (window) {
    [window makeFirstResponder:view];
  }
}

- (void)setFocus:(DEEditorFocus *)focus
{
  self.editor.focus = focus;
}

- (DEEditorFocus *)focus
{
  return self.editor.focus;
}

/// Focus the first artboard, if any, otherwise focus canvas/layers.
- (void)focusFirstArtboardIfNoPatchesSelected
{
  NSArray<NSNumber *> *selectedLayerPatchIDs = [_inspectorViewController selectedLayerPatchIdentifiers];
  // Track the currently selected layer patch ids to keep these if any.
  // self.editor.focus.selectedPatches is always empty when focus was switched back from the viewer, so fetching the
  // selectedPatches from the inspector instead.
  selectedLayerPatchIDs = [selectedLayerPatchIDs filter:^BOOL(NSNumber *_Nonnull obj) {
    DEPatchInstance *instance = [self.editor.currentContainer findPatchWithIdentifier:obj.deIdentifierValue];
    return instance.isLayer;
  }];

  // Focus the first artboard, unless we don't have any, then proceed to focus on just the canvas area.
  DECanvasStateModel *const mainCanvasState = self.modelController.composition.canvasStates.firstObject;
  const DEIdentifier artboardID = mainCanvasState.patchID;

  DEEditorFocus *focus = nil;
  if (artboardID != DEIdentifierInvalid && selectedLayerPatchIDs.count == 0) {
    // Make sure we have no selected layer or our selected layer is already the artboard we are trying to refocus.
    // Otherwise this could cause unexpected changes in focus.
    focus = [DEEditorFocus layerPatch:artboardID];
  } else if (selectedLayerPatchIDs.count) {
    // Keep the current selected layer patches for the inspector selected.
    focus = [DEEditorFocus layerPatches:selectedLayerPatchIDs];
  } else {
    // Move selection to the layer list.
    focus = [DEEditorFocus layers];
  }
  self.editor.focus = focus;
}

- (DEIdentifier)canvasStateForLayers:(NSArray<NSNumber *> *)patchIdentifiers
{
  if (patchIdentifiers.count == 0) {
    return DEIdentifierInvalid;
  }
  return [_canvasController canvasStateIDFromSelection:patchIdentifiers];
}

#pragma mark - DECanvasDrawingToolSubscriber

- (void)addDrawingToolObserver:(id<DECanvasDrawingToolObserver>)observer
{
  [_canvasController addDrawingToolObserver:observer];
}

- (void)removeDrawingToolObserver:(id<DECanvasDrawingToolObserver>)observer
{
  [_canvasController removeDrawingToolObserver:observer];
}

#pragma mark - Undo/Redo

- (void)undo
{
  [_undoManager undo];
}

- (void)redo
{
  [_undoManager redo];
}

- (void)beginUndoGroupingWithIdentifier:(NSString *)groupIdentifier
{
  [_undoManager beginUndoGroupingWithIdentifier:groupIdentifier];
}

- (void)endUndoGroupingWithIdentifier:(NSString *)groupIdentifier
{
  [_undoManager endUndoGroupingWithIdentifier:groupIdentifier];
}

#pragma mark - Renderer Bridge

- (DERendererInspector *)rendererInspector
{
  return _canvasController.activeRenderStateInfo;
}

- (DRRenderer *)viewerRenderer
{
  return _floatingViewerController.viewerController.renderer;
}

#pragma mark - Patch Manipulation

- (BOOL)duplicatePatches:(NSArray<NSNumber *> *)patches
{
  DEPastePatchInfo *pasteInfo = [self.editor copy:patches];
  [self trackMergePasteEvent:pasteInfo optionDragging:YES];

  NSError *error = nil;
  return [self.editor paste:pasteInfo
                isDuplicating:YES
       insertInsideIfPossible:NO // Do not insert duplication inside itself
    patchEditorDataApplicator:NULL
     editorMutationApplicator:^DEInsertionModel *(DEInsertionModel *insertion,
                                                  NSArray<DEPatchInstance *> *patchesInserted) {
       return [self _updatePastedInsertionModel:insertion patches:patchesInserted];
     }
                        error:&error];
}

- (BOOL)canPatchBeRenamed:(DEIdentifier)patchIdentifier
{
  if (![self canEditCurrentContainer]) {
    return NO;
  }

  DEPatchInstance *patch = [self.currentContainer findPatchWithIdentifier:patchIdentifier];
  if (!patch || patch.type != DEPatchTypeNormal) {
    return NO;
  }

  // Do not allow renaming of layer binding patches, since we keep these in sync with the layer.
  return !([patch isLayerBindingOrCombiner] || [patch.prototype isEqualToString:DEPatchPrototypeLayerOutput]);
}

- (DEInsertionModel *)currentContainerInsertionModel
{
  return [_editor currentContainerInsertionModel];
}

- (void)presentPatchPickerForCurrentFocus
{
  [_patchEditorController insertNewPatch:nil];
}

- (DEInsertionModel *)appendVirtualLayerIfNeeded:(DEInsertionModel *)insertionModel
                                 toInsertedPatch:(DEPatchInstance *)insertedPatch
{
  if (![insertedPatch shouldContainVirtualSublayer]) {
    return insertionModel;
  }

  DEComponent *virtualSublayerComponent = [DEComponent virtualSublayerComponent];
  DEComponentAndValues *virtualSublayerComponentAndValues =
    [DEComponentAndValues mainComponentModelWithFilteredStaticValuesFromPatch:virtualSublayerComponent
                                                            changedPortValues:nil
                                                         baseStaticPortValues:nil
                                                       generateNewIdentifiers:YES];
  DEPatchLibraryMain *virtualSublayerMain =
    [[DEPatchLibraryMain alloc] initWithDocumentComponent:virtualSublayerComponentAndValues];
  if (!virtualSublayerMain) {
    DEReportMustFix(@"Unable to create virtualSublayerMain.");
    return insertionModel;
  }
  DELibraryInstance virtualSublayerLibraryInstance = [virtualSublayerMain newUniqueInstance];
  auto parentLayer = [insertionModel.patch.layerHierarchy find:insertedPatch.identifier];
  return [insertionModel insertLayerInstanceFromLibrary:virtualSublayerLibraryInstance
                                              asChildOf:parentLayer
                                             mainLookup:_modelController.mainLookup];
}

- (void)convertLayerToImage:(DEPatchInstance *)patch
{
  const DEIdentifier layerID = patch.identifier;

  // Then, get the Image form the current hierachy from the renderer.
  const CGFloat scale = self.device.screenScale;
  DRImage *image = [self imageFromLayer:layerID scale:scale canvasStateID:DEIdentifierInvalid];
  if (!image) {
    return;
  }

  auto propValuesImpl = [[DECanvasPropertyValues alloc] initWithPatch:self.currentContainerInsertionModel.patch
                                                           portValues:_portValuesManager.portValues
                                                         bindingState:self.bindingsState
                                                    rendererInspector:self.rendererInspector
                                                               device:self.device
                                                           mainLookup:self.modelController.mainLookup];
  // Create a prospective resource with a random name.
  DEProspectiveResource *resource = [DEProspectiveResource imageResourceWithData:[image dataRepresentation]
                                                                        fileName:[[NSUUID UUID] UUIDString]
                                                                     originScale:1.0];

  auto layerImagePair = [[DEPatchToImage alloc] initWithLayer:static_cast<DEPatchInstance *>(patch) resource:resource];

  auto patchImagesPerContainer = [[DEPatchToImagesPerContainer alloc] initWithContainer:self.currentContainer
                                                                          layerToImages:@[ layerImagePair ]];

  [self.editor replaceLayersWithProspectiveImages:@[ patchImagesPerContainer ]
                    avoidCheckingIfReplaceIsValid:NO
                          propertyValuesInterface:propValuesImpl
                                    bindingsState:self.bindingsState];
}

- (void)revertRasterizedImageToLayers:(DEPatchInstance *)patch
{
  [self.editor revertRasterizedImageToLayers:patch bindingsState:self.bindingsState];
}

- (BOOL)canConvertLayerToImage:(DEPatchInstance *)patch
{
  return [_canvasController canProvideImageFromLayer:patch.identifier canvasStateID:DEIdentifierInvalid];
}

#pragma mark - DEPatchInsertionInterface

- (void)insertPatch:(DEPatchInstance *)patch
  withInsertionModel:(DEInsertionModel *)insertionModel
    priorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  if (self.currentContainer.layerHierarchy.root && insertionModel.patch.layerHierarchy.root == nil) {
    DEReportMustFix(@"Attempted to insert patch, but it would break layer hierarchy, so aborting.");
    NSBeep();
    return;
  }

  NSError *error;
  if (![self.modelController canInsertPatch:patch inContainer:self.currentContainer pasted:NO error:&error]) {
    NSAlert *alert = [NSAlert alertWithError:error];
    alert.alertStyle = NSAlertStyleWarning;
    [alert runModal];
    return;
  }

  __block DEInsertionModel *afterMutations = [self appendVirtualLayerIfNeeded:insertionModel toInsertedPatch:patch];
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      afterMutations = [controller insertionModel:afterMutations afterInsertingPatch:patch];
    }
       withContext:NSStringFromSelector(_cmd)];
  [_editor insertInsertionModel:afterMutations priorityRenderer:priorityRenderer];
}

- (void)resetToDefaults:(DEPatchInstance *)patch
{
  [_editor resetPatchInstancesToDefaultValues:@[ patch ] portValuesManager:self.modelController.portValuesManager];
}

#pragma mark - Link or Unlink

- (IBAction)unlinkPatch:(id)sender
{
  auto *const patch = [self _selectedPatchInstanceReportIfNotFound];
  [self unlinkPatchInstance:patch];
}

- (IBAction)relinkPatch:(id)sender
{
  auto *const patch = [self _selectedPatchInstanceReportIfNotFound];
  [self relinkPatchWithModel:patch];
}

- (void)relinkPatchWithModel:(DEPatchInstance *)patch
{
  NSArray<DEPatchInstance *> *relinkedPatches = nil;
  DEInsertionModel *im = [self.currentContainerInsertionModel relinkComponentInstance:patch.identifier
                                                                      modelController:self.modelController
                                                                      relinkedPatches:&relinkedPatches];
  [_editor insertInsertionModel:im];

  if (relinkedPatches.count) {
    [self trackRelinkComponent:relinkedPatches.lastObject];
  }
}

- (void)unlinkPatchInstance:(DEPatchInstance *)patchInstance
{
  const DEPatchSelectionType patchSelectionType =
    patchInstance.type == DEPatchTypeNormal ? DEPatchSelectionNormalPatches : DEPatchSelectionLayerPatches;

  if (![self canEditCurrentContainer] && !patchInstance.isLocalComponent) {
    // unlinking nested external components
    DEExternalComponent *externalComponent =
      [_editor findExternalComponentInCurrentPatchStackWithPrototype:patchInstance.prototype];
    if (!externalComponent) {
      return;
    }
    [_editor didEnterPatch:patchInstance.identifier externalComponent:externalComponent];
    [self openUnlinkDialogForExternalComponents];
  } else {
    DEComponentNameDialogController *dialogController =
      [[DEComponentNameDialogController alloc] initWithComponentNames:@[ patchInstance.name ]
                                                              patchId:patchInstance.identifier
                                                   patchSelectionType:patchSelectionType
                                                              purpose:DEComponentDialogPurposeUnlink
                                                         patchLibrary:self.modelController.patchLibrary
                                                      modelController:self.modelController
                                                             delegate:self];
    [self presentViewControllerAsSheet:dialogController];
  }
}

- (void)unlinkPatch:(DEIdentifier)patch withPatchName:(NSString *)patchName
{
  _allowMutationsWhileUnlinking = YES;
  [_editor unlinkPatch:patch withPatchName:patchName];
  _allowMutationsWhileUnlinking = NO;
}

#pragma mark - DEModelObserver

- (void)modelController:(DEModelController *)modelController
   didUpdateComposition:(DEComposition *)updatedComposition
               withDiff:(DECompositionDiff *)diff
{
  [self _scheduleGeneratedPreviewImageUpdate];
}

- (void)modelControllerDidUpdateExecutionContext:(DEModelController *)modelController
{
  [self _reloadLogTables];

  // Update our observed loop values if they've changed
  if (![_observedLoopValues isEqualToDictionary:_modelController.fullLoopValues]) {
    _observedLoopValues = _modelController.fullLoopValues;
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.observedLoopValues = self->_observedLoopValues;
      }
         withContext:NSStringFromSelector(_cmd)];
  }

  // Update evaluation times
  if (![_evaluationTimes isEqualToDictionary:_modelController.evaluationTimes]) {
    _evaluationTimes = _modelController.evaluationTimes;
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.evaluationTimes = self->_evaluationTimes;
      }
         withContext:NSStringFromSelector(_cmd)];
  }

  if (_modelController.errorPatches.count > 0) {
    [self _showJavascriptErrorMessageForPatches:_modelController.errorPatches];
  }
}

- (void)modelController:(DEModelController *)modelController
      didLoadSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
  [self _setSystemInfoInSidebar:modelController];
}

- (void)modelController:(DEModelController *)modelController
    didUpdateSystemInfo:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
  [self _setSystemInfoInSidebar:modelController];
  // mark change done
  [_document updateChangeCount:NSChangeDone];
}

- (void)modelController:(DEModelController *)modelController
  didUpdatePatchLoopCounts:(DIdentifierDictionary<NSNumber *> *)patchLoopCounts
{
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller updatePatchLoopCounts:patchLoopCounts];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)modelController:(DEModelController *)modelController
  didUpdateLayerLoopCounts:(DIdentifierDictionary<NSNumber *> *)layerLoopCounts
{
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller updateLayerLoopCounts:layerLoopCounts];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)modelController:(DEModelController *)modelController didUpdateLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller updateLoopedPorts:loopedPorts];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)modelController:(DEModelController *)modelController
  didUpdateBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller updateBackwardsEdges:backwardsEdges];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)modelController:(DEModelController *)modelController didUpdateErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller updateErrorPatches:errorPatches];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)_setSystemInfoInSidebar:(DEModelController *)modelController
{
  if (_modelController.systemInfoModel != nil) {
    [_systemInfoViewController setSystemInfo:_modelController.systemInfoModel];
    // refresh the sectioned view controller
    [self _updateSectionedViewControllers];
  }
}

- (void)modelController:(DEModelController *)modelController didUpdateResources:(DEResourceManager *)resourceManager
{
  [self _scheduleGeneratedPreviewImageUpdate];
}

- (void)modelController:(DEModelController *)modelController
  didCommitValueForPortId:(DEIdentifier)portID
              commitValue:(nullable DEValue *)value
                 oldValue:(nullable DEValue *)oldValue
{
  [self _scheduleGeneratedPreviewImageUpdate];
}

- (void)modelControllerDidAttemptToEditExternalComponent:(DEModelController *)modelController
{
}

- (void)modelController:(DEModelController *)modelController
      didAddConnections:(NSArray<DEConnectionModel *> *)connections
{
}

- (void)modelController:(DEModelController *)modelController
   didRemoveConnections:(NSArray<DEConnectionModel *> *)connections
{
}

#pragma mark - DEEditorObserver

- (void)editor:(DEEditor *)editor
   didUpdateState:(DEEditorState *)editorState
             from:(DEEditorState *)oldEditorState
  compositionDiff:(nullable DECompositionDiff *)compositionDiff
{
  DEReportMustFixIfNotMainThread();

  // If this is a result of undo/redo, we should track what was deleted/inserted for analytics
  if (_isAboutToPerformUndoRedoOperation) {
    [self _logUndoRedoAnalyticsForDiff:compositionDiff];
  }

  if (compositionDiff.updatedComponents.count > 0 || compositionDiff.insertedComponents.count > 0 ||
      compositionDiff.deletedComponents.count > 0) {
    // Update the name lookup
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.systemLookup = self->_modelController.patchLibrary.systemLookup;
        controller.prototypeNameLookup = self->_modelController.prototypeNameLookup;
      }
         withContext:NULL];
  }

  DEContainerDiff *currentContainerDiff = [compositionDiff diffForChangedContainer:editorState.currentContainerID];
  BOOL changedToNewContainer = editorState.currentContainerID != oldEditorState.currentContainerID;
  if (currentContainerDiff || changedToNewContainer) {
    // The current container changed, either by moving to a new container or just by updating internally to the container

    DEPatchContainer *oldContainer;
    if (changedToNewContainer) {
      DEIdentifier oldContainerID = oldEditorState.currentContainerID;
      // Get the old container either from the diff, or if there is no diff for it we can just get it from the current composition because it hasn't changed
      oldContainer = [compositionDiff diffForChangedContainer:oldContainerID].oldContainer
        ?: [_modelController.composition findContainer:oldContainerID];
    } else {
      // Easy to get the old version of this same container from the diff
      oldContainer = currentContainerDiff.oldContainer;
    }

    DEPatchContainer *currentContainer =
      [_editor findContainerInCurrentPatchStackWithID:editorState.currentContainerID];
    [self _currentContainerChanged:currentContainer from:oldContainer diff:currentContainerDiff];
  }

  if (editorState.selectedRenderer != oldEditorState.selectedRenderer) {
    DECanvasStateModel *state;
    if (editorState.selectedRenderer != DEIdentifierInvalid) {
      state = [_modelController.composition findCanvasState:editorState.selectedRenderer];
      DEReportMustFixIfNil(state, @"CanvasState id:%llu not found", editorState.selectedRenderer);
      if (!state) {
        return;
      }
    }

    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.canvasState = state;
      }
         withContext:NSStringFromSelector(_cmd)];
  }

  // See if focus changed
  if (editorState.focus != oldEditorState.focus) {
    DEEditorFocus *focus = editorState.focus;

    if (focus.target == DEEditorFocusTargetText) {
      [_editorSurfaceDispatcher
        notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
          controller.focus = focus;
        }
           withContext:NSStringFromSelector(_cmd)];
      return;
    }

    [self _invalidateKeyWindowForEditorFocus:focus];
    [self _setFirstResponderForFocus:focus];

    // Notify our surfaces and update our props
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.focus = focus;
      }
         withContext:NSStringFromSelector(_cmd)];
  }
}

#pragma mark - Generated Preview Image

- (BOOL)_shouldGeneratePreviewImage
{
  if (!_documentFullyLoaded) {
    return NO;
  }

  DDocumentInfoModel *infoModel = _document.infoModel;
  if (infoModel.previewVideoPath || infoModel.previewVideoURL) {
    return NO;
  }

  return infoModel.previewImageSource != DDocumentInfoPreviewImageSourceUser;
}

- (void)_scheduleGeneratedPreviewImageUpdate
{
  if (![self _shouldGeneratePreviewImage]) {
    [_generatedPreviewImageTimer invalidate];
    _generatedPreviewImageTimer = nil;
    return;
  }

  NSTimeInterval delay = kDEGeneratedPreviewImageDebounceInterval;
  if (_lastGeneratedPreviewImageDate) {
    NSTimeInterval minimumDelay =
      kDEGeneratedPreviewImageMinimumInterval + _lastGeneratedPreviewImageDate.timeIntervalSinceNow;
    delay = std::max(delay, minimumDelay);
  }

  [_generatedPreviewImageTimer invalidate];
  _generatedPreviewImageTimer = [NSTimer scheduledTimerWithTimeInterval:delay
                                                                 target:self
                                                               selector:@selector(_generatedPreviewImageTimerDidFire:)
                                                               userInfo:nil
                                                                repeats:NO];
}

- (void)_generatedPreviewImageTimerDidFire:(NSTimer *)timer
{
  _generatedPreviewImageTimer = nil;

  if (![self _shouldGeneratePreviewImage]) {
    return;
  }

  auto __weak weakSelf = self;
  [_floatingViewerController previewImageWithScale:kDEGeneratedPreviewImageScale
                                        completion:^(NSImage *_Nullable previewImage) {
                                          [weakSelf _updateGeneratedPreviewImage:previewImage];
                                        }];
}

- (void)_updateGeneratedPreviewImage:(nullable NSImage *)previewImage
{
  if (!previewImage || ![self _shouldGeneratePreviewImage]) {
    return;
  }

  [_document updateGeneratedPreviewImage:previewImage autosave:YES];
  _lastGeneratedPreviewImageDate = [NSDate date];
}

#pragma mark - Current Container Changed

- (nullable DEPatchContainer *)currentContainer
{
  return _editor.currentContainer;
}

- (void)_currentContainerChanged:(DEPatchContainer *)currentContainer
                            from:(nullable DEPatchContainer *)old
                            diff:(nullable DEContainerDiff *)currentContainerDiff
{
  // The current container may change by dragging patches around, this lets us know if we've entered/exited a subpatch
  const BOOL patchLevelChanged = currentContainer.identifier != old.identifier;

  [self _updateLayerToPatchesStateWithCurrentContainer:currentContainer
                                          oldContainer:old
                                  currentContainerDiff:currentContainerDiff];

  [self _updateBindingStateIfNeededWithCurrentContainer:currentContainer
                                            composition:self.modelController.composition
                                   currentContainerDiff:currentContainerDiff];

  NSSet<DEPatchInstance *> *insertedPatches = currentContainerDiff.patchGraphDiff.insertedPatchInstances;
  NSSet<DEPatchInstance *> *deletedPatches = currentContainerDiff.patchGraphDiff.deletedPatchInstances;
  if (insertedPatches.count) {
    NSDictionary<NSNumber *, DEValue *> *portValues = self.modelController.portValuesManager.portValues;
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        [controller didInsertPatches:insertedPatches portValues:portValues];
      }
         withContext:NSStringFromSelector(_cmd)];
  }

  if (deletedPatches.count) {
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        [controller didDeletePatches:deletedPatches];
      }
         withContext:NSStringFromSelector(_cmd)];
  }

  // Update wireless broadcaster state and other models before update props
  [self _invalidateWirelessBroadcasterState];

  // Notify about all the changes we just made
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      controller.currentContainer = currentContainer;
    }
       withContext:NSStringFromSelector(_cmd)];

  if (patchLevelChanged) {
    // Save our expanded section state and any additional editor UI that we want to track across scopes
    [self.editor setExpandedSectionIdentifiers:_layerListAndVariablesInspectorViewController.expandedSectionIdentifiers
                                  forContainer:old];
    [self _updateSectionedViewControllers];
    // Re-apply any saved editor state
    _layerListAndVariablesInspectorViewController.expandedSectionIdentifiers =
      [self.editor expandedSectionIdentifiersForContainer:currentContainer];
  }
}

- (void)_updateLayerToPatchesStateWithCurrentContainer:(DEPatchContainer *)currContainer
                                          oldContainer:(DEPatchContainer *)oldContainer
                                  currentContainerDiff:(DEContainerDiff *)currentContainerDiff
{
  BOOL changed = NO;

  if (currContainer.identifier != oldContainer.identifier) {
    // If we newly open a document, or switch to another container in the doc, blow everything away and create a new layerToPatchesState.
    if (auto *const currentContainer = self.currentContainer) {
      _layerToPatchesStateManager = [[DELayerToPatchesStateManager alloc] initWithCurrentContainer:currentContainer
                                                                                 portValuesManager:_portValuesManager];
      _layerToPatchesStateManager.delegate = self;
    } else {
      _layerToPatchesStateManager = nil;
    }

    changed = YES;
  } else {
    [_layerToPatchesStateManager setCurrentContainer:currContainer];

    // When patches are added/removed, only adjust state to account for these changes
    if (auto *const insertedPatches = currentContainerDiff.patchGraphDiff.insertedPatchInstances;
        insertedPatches.count) {
      if ([_layerToPatchesStateManager updateWithInsertedPatches:insertedPatches]) {
        changed = YES;
      }
    }

    if (auto *const deletedPatches = currentContainerDiff.patchGraphDiff.deletedPatchInstances; deletedPatches.count) {
      if ([_layerToPatchesStateManager updateWithDeletedPatches:deletedPatches]) {
        changed = YES;
      }
    }

    if (auto *const changedPatches = currentContainerDiff.patchGraphDiff.changedPatches; changedPatches.count) {
      if ([_layerToPatchesStateManager updateWithChangedPatches:changedPatches]) {
        changed = YES;
      }
    }
  }

  if (changed) {
    auto *const updatedLayerToPatchesState = _layerToPatchesStateManager.layerToPatchesState;
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.layerToPatchesState = updatedLayerToPatchesState;
      }
         withContext:NSStringFromSelector(_cmd)];
  }
}

#pragma mark - DELayerToPatchesStateManagerDelegate

- (void)layerToPatchesStateHasChangedByPortValueChange
{
  [self.patchEditorController.patchEditorView patchGraphSearchRefreshSearchResults];
}

- (void)_updateSectionedViewControllers
{
  NSArray<NSViewController<DECollapsibleViewControllerProtocol> *> *sectionedViewControllers;
  if ([self.modelController.composition isRoot:self.currentContainer.identifier]) {
    sectionedViewControllers = @[ _componentListViewController, _layerListViewController ];
    if (_modelController.systemInfoModel != nil) {
      sectionedViewControllers = [sectionedViewControllers arrayByAddingObject:_systemInfoViewController];
    }
  } else {
    // Show only Layers
    sectionedViewControllers = @[ _layerListViewController ];
  }
  _layerListAndVariablesInspectorViewController.viewControllers = sectionedViewControllers;
}

- (void)_updateBindingStateIfNeededWithCurrentContainer:(DEPatchContainer *)currentContainer
                                            composition:(DEComposition *)composition
                                   currentContainerDiff:(nullable DEContainerDiff *)currentContainerDiff
{
  DEPortBindingsState *bindingsState = _bindingsState;

  DEPatchGraphDiff *diff = currentContainerDiff.patchGraphDiff;

  BOOL bindingsStateNeedsUpdate = _forceUpdateBindingsState || currentContainerDiff == nil || bindingsState == nil;
  _forceUpdateBindingsState = NO;

  if (!bindingsStateNeedsUpdate) {
    // See if any binding patches have changed/deleted/inserted. If so we need to invalidate our bindings state
    NSSet<DEPatchInstance *> *allPatchChanges =
      [diff.insertedPatchInstances setByAddingObjectsFromSet:diff.deletedPatchInstances];
    // Filter down to see if any bindings have changed
    NSSet<DEPatchInstance *> *changedBindings = [allPatchChanges filter:^BOOL(DEPatchInstance *obj) {
      return [obj isLayerBindingOrCombiner];
    }];

    bindingsStateNeedsUpdate = changedBindings.count > 0;
  }

  // Check if a connection to a binding has been changed
  if (!bindingsStateNeedsUpdate) {
    const BOOL prevBindingHasBeenDeleted =
      [diff.deletedConnections.allObjects any:^BOOL(DEConnectionModel *_Nonnull conn) {
        return ([bindingsState bindingForLayerPort:conn.toPort onPatch:conn.toPatch] != nil);
      }];

    const BOOL bindingHasBeenUpdated =
      [diff.insertedOrChangedConnections.allObjects any:^BOOL(DEConnectionModel *_Nonnull conn) {
        return ([bindingsState bindingForLayerPort:conn.toPort onPatch:conn.toPatch] != nil);
      }];

    bindingsStateNeedsUpdate = prevBindingHasBeenDeleted || bindingHasBeenUpdated;
  }

  // It is possible for a layer to be replaced, but reuse bindings from the old layer.
  // Check for any incoming connections to inserted layers and update bindings if any exist.
  if (!bindingsStateNeedsUpdate) {
    NSSet<NSNumber *> *insertedLayerPatches = [diff.insertedPatchInstances map:^NSNumber *(DEPatchInstance *obj) {
      return [obj isLayer] ? @(obj.identifier) : nil;
    }];
    if (insertedLayerPatches.count) {
      for (DEConnectionModel *connectionModel in diff.insertedOrChangedConnections) {
        if ([insertedLayerPatches containsObject:@(connectionModel.toPatch)]) {
          bindingsStateNeedsUpdate = YES;
          break;
        }
      }
    }
  }

  if (bindingsStateNeedsUpdate) {
    _bindingsState = [DEPortBindingsState bindingsStateForCurrentContainer:currentContainer
                                                              canvasStates:composition.canvasStates
                                                          oldBindingsState:bindingsState];
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.bindingsState = self->_bindingsState;
      }
         withContext:NSStringFromSelector(_cmd)];
  }
}

- (void)_invalidateWirelessBroadcasterState
{
  // Update our wireless broadcast state
  DEWirelessBroadcastState *wirelessBroadcastState =
    [self.editor wirelessBroadcastStateForCurrentContainer:self.currentContainer];
  if (![_wirelessBroadcastState isEqual:wirelessBroadcastState]) {
    _wirelessBroadcastState = [wirelessBroadcastState copy];
    [_editorSurfaceDispatcher
      notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
        controller.wirelessBroadcastState = self->_wirelessBroadcastState;
      }
         withContext:NSStringFromSelector(_cmd)];
  }
}

#pragma mark - Javascript Console

- (void)_reloadLogTables
{
  // Only the table on screen updates; the others catch up when they appear.
  if (![_bottomHUDContainerViewController isDrawerExpanded]) {
    return;
  }
  [DESafeCastToClass([_bottomHUDContainerViewController selectedSurface], DELogTableController) reload];
}

- (void)_showJavascriptErrorMessageForPatches:(NSArray<NSNumber *> *)patchIDs
{
  // We shouldn't show this toast if we're already surfacing errors for these patches in the console
  const BOOL consoleVisible = [_bottomHUDContainerViewController isDrawerExpanded] &&
    [_bottomHUDContainerViewController selectedSurface] == _consoleTableController;
  if (consoleVisible) {
    return;
  }
  if (patchIDs.count == 0) {
    return;
  }
  NSString *message;
  if (patchIDs.count == 1) {
    DEPatchInstance *patch = [self.currentContainer findPatchWithIdentifier:patchIDs.firstObject.deIdentifierValue];
    message = [NSString stringWithFormat:@"A JavaScript error occurred in the '%@' patch", patch.name];
  } else {
    message = @"JavaScript errors occurred in multiple patches";
  }
  _editorStatusJavascriptError = [DEEditorStatusHostView newActionWithMessage:message actionLabel:@"View Console"];
  [self showEditorStatus:_editorStatusJavascriptError];
  [NSTimer scheduledTimerWithTimeInterval:10.0
                                   target:self
                                 selector:@selector(_hideJavascriptErrorMessage)
                                 userInfo:nil
                                  repeats:NO];
  _lastErrorPatchID = patchIDs.firstObject.deIdentifierValue;
}

- (void)_hideJavascriptErrorMessage
{
  [self hideEditorStatus:_editorStatusJavascriptError];
  _editorStatusJavascriptError = nil;
}

#pragma mark - Patch/Component Groups

- (void)menuEditMainComponent:(id)sender
{
  auto *const patchInstance = [self _selectedPatchInstanceReportIfNotFound];
  [self editMainComponentInstanceAndCenterInCanvas:patchInstance];
}

- (void)menuEnterComponent:(id)sender
{
  if (auto *const instance = [self _selectedPatchInstance]) {
    [self inspectComponentInstanceAndCenterInCanvas:instance];
  } else if (auto *const component = [self _selectedDocumentComponentMain]) {
    [self editMainComponentAndCenterInCanvas:component];
  }
}

- (void)menuExitComponent:(id)sender
{
  [self.editor exitComponent];
}

- (BOOL)canEnterPatchGroupInstance:(DEPatchInstance *)patch
{
  BOOL isDocumentComponent = [self.modelController.composition hasDocumentComponentWithPrototype:patch.prototype];
  BOOL isExternalComponent = [self.editor findExternalComponentInCurrentPatchStackWithPrototype:patch.prototype] != nil;

  return (isDocumentComponent || isExternalComponent) && ![patch isVirtualLayer];
}

- (BOOL)canEnterPatchGroupContainer:(DEPatchContainer *)patch
{
  BOOL isDocumentComponent = [self.modelController.composition hasDocumentComponentWithPrototype:patch.prototype];
  BOOL isExternalComponent = [self.editor findExternalComponentInCurrentPatchStackWithPrototype:patch.prototype] != nil;

  return (isDocumentComponent || isExternalComponent) && ![patch isVirtualLayer];
}

/**
 @param patch is an instance
 @param observingInstance if you want to observe the values of a particular instance you need to pass it here, otherwise just pass DEIdentifierInvalid
 */
- (void)_editAndCenterInCanvasMainComponentOfInstance:(DEPatchInstance *)patch
                                    observingInstance:(DEIdentifier)observingInstance
{
  if (![self canEnterPatchGroupInstance:patch]) {
    return;
  }

  DEComponent *mainComponent;
  if (patch.isLocalComponent) {
    // Since you can't edit single components instances anymore we need to get the main component from the library
    // And edit that.
    mainComponent = [self.modelController.composition documentComponentWithPrototype:patch.prototype];
  } else {
    DEExternalComponent *externalComponent =
      [self.editor findExternalComponentInCurrentPatchStackWithPrototype:patch.prototype];
    if (!externalComponent) {
      return;
    }

    [self _showUnlinkBannerForPatch:patch];

    mainComponent = externalComponent.container.component;
  }
  if (!mainComponent) {
    return;
  }

  [self.editor editMainComponentAndPushOnStack:mainComponent observingInstance:observingInstance];

  DEIdentifier artboardId = self.currentContainer.editorData.canvasEditorData.identifier;
  // If the main component is an artboard (aka exists in canvas)
  // we want to center the screen there.
  if (artboardId != DEIdentifierInvalid) {
    [self.canvasInterface centerArtboard:artboardId];
  }
}

- (void)_editAndCenterInCanvasMainComponentOfContainer:(DEPatchContainer *)patch
                                     observingInstance:(DEIdentifier)observingInstance
{
  if (![self canEnterPatchGroupContainer:patch]) {
    return;
  }

  DEComponent *mainComponent;
  if (patch.isLocalComponent) {
    // Since you can't edit single components instances anymore we need to get the main component from the library
    // And edit that.
    mainComponent = [self.modelController.composition documentComponentWithPrototype:patch.prototype];
  } else {
    DEExternalComponent *externalComponent =
      [self.editor findExternalComponentInCurrentPatchStackWithPrototype:patch.prototype];
    if (!externalComponent) {
      return;
    }

    [self _showUnlinkBannerForPatch:patch];

    mainComponent = externalComponent.container.component;
  }
  if (!mainComponent) {
    return;
  }

  [self.editor editMainComponentAndPushOnStack:mainComponent observingInstance:observingInstance];

  DEIdentifier artboardId = self.currentContainer.editorData.canvasEditorData.identifier;
  // If the main component is an artboard (aka exists in canvas)
  // we want to center the screen there.
  if (artboardId != DEIdentifierInvalid) {
    [self.canvasInterface centerArtboard:artboardId];
  }
}

- (void)inspectComponentInstanceAndCenterInCanvas:(DEPatchInstance *)patch
{
  [self _editAndCenterInCanvasMainComponentOfInstance:patch observingInstance:patch.identifier];
}

- (void)editMainComponentInstanceAndCenterInCanvas:(DEPatchInstance *)patch
{
  [self _editAndCenterInCanvasMainComponentOfInstance:patch observingInstance:DEIdentifierInvalid];
}

- (void)editMainComponentAndCenterInCanvas:(DEPatchContainer *)patch
{
  [self _editAndCenterInCanvasMainComponentOfContainer:patch observingInstance:DEIdentifierInvalid];
}

- (void)exitComponent
{
  [self.editor exitComponent];
}

/// Returns the model for the selected patch, if any. Asserts that the patch can be found.
- (nullable DEPatchInstance *)_selectedPatchInstanceReportIfNotFound
{
  const DEIdentifier selectedPatchID = self.focus.selectedPatch;
  if (selectedPatchID != DEIdentifierInvalid) {
    auto *const patch = [self.currentContainer findPatchWithIdentifier:selectedPatchID];
    DEReportMustFixIfNil(patch, @"Patch with id:%llu not found", selectedPatchID);
    return patch;
  }
  return nil;
}

/// Returns the model for the selected patch, if any.
- (nullable DEPatchInstance *)_selectedPatchInstance
{
  const DEIdentifier selectedPatchID = self.focus.selectedPatch;
  if (selectedPatchID != DEIdentifierInvalid) {
    return [self.currentContainer findPatchWithIdentifier:selectedPatchID];
  }
  return nil;
}

/// Returns the selected document component main if one is selected.
- (nullable DEComponent *)_selectedDocumentComponentMain
{
  return [self.modelController.composition documentComponentWithID:self.focus.selectedPatch];
}

- (nullable NSString *)_prototypeOfSelectedComponentMainOrInstance
{
  if (self.focus.selectedPatch == DEIdentifierInvalid) {
    return nil;
  }

  NSString *selectedComponentPrototype;
  if (auto *const main = [self _selectedDocumentComponentMain]) {
    selectedComponentPrototype = main.prototype;
  } else if (auto *const instance = [self _selectedPatchInstance]) {
    if (instance.isLocalComponent) {
      selectedComponentPrototype = instance.prototype;
    }
  }
  return selectedComponentPrototype;
}

#pragma mark - Component Creation

- (BOOL)canCreateComponent
{
  return [self.focus selectionCanCreateComponentInCurrentContainer:self.currentContainer];
}

- (IBAction)createComponent:(id)sender
{
  NSString *proposedName =
    [self.modelController.composition proposedComponentNameWithSelection:self.editor.focus.selectedPatches
                                                             onContainer:self.currentContainer.identifier];

  DEComponentNameDialogController *dialogController =
    [[DEComponentNameDialogController alloc] initWithComponentNames:(@[ proposedName ?: @"" ])
                                                            patchId:DEIdentifierInvalid
                                                 patchSelectionType:[self _currentSelectionType]
                                                            purpose:DEComponentDialogPurposeCreate
                                                       patchLibrary:self.modelController.patchLibrary
                                                    modelController:self.modelController
                                                           delegate:self];
  [self presentViewControllerAsSheet:dialogController];
}

- (void)createComponentWithName:(NSString *)name
{
  if (name.length == 0) {
    name = @"New Component";
  }
  NSUInteger numberOfLayers = 0;
  NSUInteger numberOfPatches = 0;
  [_editor countPatchesAndLayersForIds:self.focus.selectedPatches
                        numberOfLayers:&numberOfLayers
                       numberOfPatches:&numberOfPatches];

  DEPatchEditorView *patchEditorView = self.patchEditorController.patchEditorView;
  DEInsertionModel *componentCreationInsertionModel = [self.currentContainerInsertionModel
     createComponentWithName:name
         withSelectedPatches:self.focus.selectedPatches
                  portValues:_portValuesManager.staticPortValues
                      device:self.device
                patchLibrary:self.modelController.patchLibrary
           connectionManager:self.connectionManager
                bindingState:self.bindingsState
           rendererInspector:[self.modelController rendererInspector:self.rendererInspector
                                                     measuringLayers:self.focus.selectedPatches
                                                         inContainer:self.currentContainer]
                  mainLookup:self.modelController.mainLookup
                patchLayouts:patchEditorView.patchLayouts
    patchPrototypeNameLookup:self.modelController.prototypeNameLookup];

  [self trackCreateComponent:numberOfLayers numberOfPatches:numberOfPatches];

  // Actually insert the model
  [_editor insertInsertionModel:componentCreationInsertionModel];
}

- (BOOL)hasAssociatedPatchesWithLayer:(DEPatchInstance *)layer
{
  auto *const state = _layerToPatchesStateManager.layerToPatchesState;
  NSSet<NSNumber *> *const patchIds = [state associatedPatchIdsForLayerId:layer.identifier];
  return patchIds.count != 0;
}

- (void)openPatchGraphSearchWithLayer:(DEPatchInstance *)layer
{
  [self.patchEditorController.patchEditorView openPatchGraphSearchWithLayer:layer];
}

- (DEPatchSelectionType)_currentSelectionType
{
  return [self.focus selectionTypeInCurrentContainer:self.currentContainer];
}

#pragma mark - Patch Info

- (void)showPatchEditorPopoverForPatchInstance:(DEPatchInstance *)instance
                                      fromView:(NSView *)view
                          showHiddenProperties:(BOOL)showHiddenProperties
                                          rect:(CGRect)rect
                                 preferredEdge:(NSRectEdge)edge
{
  [self _showPatchInfoPopoverForPatchInstance:instance
                                   showEditor:YES
                                     fromView:view
                         showHiddenProperties:showHiddenProperties
                                         rect:rect
                                preferredEdge:edge];
}

- (void)showPatchInfoPopoverForPatchInstance:(DEPatchInstance *)instance
                                    fromView:(NSView *)view
                        showHiddenProperties:(BOOL)showHiddenProperties
                                        rect:(CGRect)rect
                               preferredEdge:(NSRectEdge)edge
{
  [self _showPatchInfoPopoverForPatchInstance:instance
                                   showEditor:NO
                                     fromView:view
                         showHiddenProperties:showHiddenProperties
                                         rect:rect
                                preferredEdge:edge];
}

- (void)showPatchInfoPopoverForComponent:(DEComponent *)component
                                fromView:(NSView *)view
                    showHiddenProperties:(BOOL)showHiddenProperties
                                    rect:(CGRect)rect
                           preferredEdge:(NSRectEdge)edge
{
  [self _showPatchInfoPopoverForComponent:component
                                 fromView:view
                     showHiddenProperties:showHiddenProperties
                                     rect:rect
                            preferredEdge:edge];
}

- (nullable __kindof NSViewController *)_editorControllerForPatchInstance:(DEPatchInstance *)instance
                                                                 editable:(BOOL)editable
{
  NSString *const prototype = instance.prototype;
  NSViewController *contentViewController = nil;
  auto __weak weakSelf = self;

  DEPatchLibraryInfo *info = [self.modelController.patchLibrary patchInfoForPrototype:instance.prototype];
  if ([DEPatchPrototypeJavascript isEqualToString:prototype]) {
    contentViewController = [[DEPatchPromptEditorViewController alloc]
      initWithJavaScriptPatchInstance:instance
                          libraryInfo:info
                        openJSConsole:^{
                          auto strongSelf = weakSelf;
                          if (!strongSelf) {
                            return;
                          }
                          const NSUInteger consoleIndex =
                            [strongSelf->_HUDSurfaces indexOfObject:strongSelf->_consoleTableController];
                          if (consoleIndex == NSNotFound) {
                            DECReportMustFix(@"Failed to find the Console in HUD Surfaces");
                            return;
                          }
                          [strongSelf->_bottomHUDContainerViewController showSurfaceAtIndex:consoleIndex];
                        }
                             editable:editable];
  } else if ([DEPatchPrototypeJavascriptExpression isEqualToString:prototype]) {
    contentViewController =
      [[DEComponentPopoverJavascriptExpressionEditorViewController alloc] initWithJavaScriptPatchInstance:instance];
  } else if ([DEPatchPrototypeShaderLayer isEqualToString:prototype]) {
    contentViewController =
      [[DEPatchPromptEditorViewController alloc] initWithPatchInstance:instance
                                                       contentProvider:[DEShaderPromptEditorContentProvider new]
                                                              editable:editable];
  }

  return contentViewController;
}

- (void)_showPatchInfoPopoverForPatchInstance:(DEPatchInstance *)instance
                                   showEditor:(BOOL)showEditor
                                     fromView:(NSView *)view
                         showHiddenProperties:(BOOL)showHiddenProperties
                                         rect:(CGRect)rect
                                preferredEdge:(NSRectEdge)edge
{
  if (DEIdentifierInvalid == instance.identifier) {
    return;
  }

  BOOL editable = [_modelController.patchLibrary canEditPatch:instance];

  // The controller we will configure and present
  NSViewController<DEPatchInfoContentController> *contentViewController;

  // First check if we are editable
  if (editable) {
    DEComponentAndValues *_Nullable componentAndValues =
      [self.modelController documentComponentAndValuesForPrototype:instance.prototype];
    if (!componentAndValues) {
      DEReportMustFix(@"Couldn't find the component for an editable patch.");
      return;
    }
    DEComponentPopoverEditableViewController *vc =
      [[DEComponentPopoverEditableViewController alloc] initWithComponent:componentAndValues.component];
    vc.showHiddenProperties = showHiddenProperties;
    contentViewController = vc;

    if (auto detachedComponentController = _detachedPopovers[@(componentAndValues.component.identifier)]) {
      [detachedComponentController closeContainingWindow];
      [_detachedPopovers removeObjectForKey:@(componentAndValues.component.identifier)];
    }
  } else {
    NSString *const prototype = instance.prototype;
    // Handle showing editor if this is the request. If no editor is found we
    // will beep and cancel, since that's an invalid operation.
    if (showEditor) {
      contentViewController = [self _editorControllerForPatchInstance:instance editable:self.canEditCurrentContainer];
      if (!contentViewController) {
        NSBeep();
        return;
      }
    } else {
      // Patch info controllers. These should be read-only and provide useful information
      // about the specific patch (e.g. an image or a video preview)
      if ([DEPatchPrototypeImage isEqualToString:prototype]) {
        DEValue *const value = _portValuesManager.portValues[@(instance.firstInputPortID)];
        contentViewController = [[DEComponentPopoverViewImagePreviewViewController alloc]
          initWithImageValue:value
             resourceManager:_modelController.resourceManager];
      } else if ([DEPatchPrototypeVideo isEqualToString:prototype]) {
        DEValue *const value = _portValuesManager.portValues[@(instance.firstInputPortID)];
        contentViewController = [[DEComponentPopoverViewVideoPreviewViewController alloc]
          initWithVideoValue:value
             resourceManager:_modelController.resourceManager];
      } else if ([DEPatchPrototypeLottieAnimation isEqualToString:prototype]) {
        DEValue *const value = _portValuesManager.portValues[@(instance.firstInputPortID)];
        contentViewController =
          [[DEComponentPopoverLottiePreviewViewController alloc] initWithLottieValue:value
                                                                     resourceManager:_modelController.resourceManager];
      } else if ([DEPatchPrototypeSound isEqualToString:prototype]) {
        DEValue *const value = _portValuesManager.portValues[@(instance.firstInputPortID)];
        contentViewController = [[DEComponentPopoverViewAudioPreviewViewController alloc]
          initWithVideoValue:value
             resourceManager:_modelController.resourceManager];
      } else {
        DEPatchLibraryInfo *const info = [self.modelController.patchLibrary patchInfoForPrototype:instance.prototype];
        // Initialize to the default documentation view
        contentViewController =
          [[DEComponentPopoverViewDocumentationViewController alloc] initWithLibraryInfo:info
                                                                               patchType:instance.type
                                                                            patchLibrary:_modelController.patchLibrary
                                                                   imagesReadyForDisplay:NO
                                                          pixelcloudLinksReadyForDisplay:NO
                                                                          pixelcloudURLs:@{}];
      }
    }
  }

  // Finally, configure the view controller with other parameters
  contentViewController.mediaCoordinator = self;
  contentViewController.editor = self.editor;
  contentViewController.editorInterface = self;

  [self dismissPatchInfoPopover];
  DEPopover *p = [DEPopover new];
  p.delegate = self;
  p.contentViewController = contentViewController;
  _patchInfoPopover = p;
  _patchInfoPopover.delegate = self;

  NSMutableDictionary<NSString *, id> *analyticsInfo = [instance.analyticsInfo mutableCopy];
  analyticsInfo[@"editable"] = @(editable);
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchInfoOpened userInfo:analyticsInfo];
  [[DEFalcoAnalytics sharedAnalytics] logPatchInfoOpened:instance.analyticsPatchInstancePrototype
                                                    name:instance.analyticsPatchInstanceName
                                                    type:instance.analyticsPatchInstanceType
                                       unlinkedPrototype:instance.analyticsPatchInstanceUnlinkedPrototype
                                                editable:editable];

  [p showRelativeToRect:rect ofView:view preferredEdge:edge];
  DEPatchEditorView *patchEditorView = self.patchEditorController.patchEditorView;
  [patchEditorView closeValueInspector:DEValueInspectorAutomaticCloseOpenAnotherPopover];
}

- (void)_showPatchInfoPopoverForComponent:(DEComponent *)component
                                 fromView:(NSView *)view
                     showHiddenProperties:(BOOL)showHiddenProperties
                                     rect:(CGRect)rect
                            preferredEdge:(NSRectEdge)edge
{
  if (DEIdentifierInvalid == component.identifier) {
    return;
  }

  BOOL editable = [_modelController.patchLibrary canEditPatchContainer:component];
  // The controller we will configure and present
  NSViewController<DEPatchInfoContentController> *contentViewController;
  // First check if we are editable
  if (editable) {
    DEComponentAndValues *_Nullable componentAndValues =
      [self.modelController documentComponentAndValuesForPrototype:component.prototype];
    if (!componentAndValues) {
      DEReportMustFix(@"Couldn't find the component for an editable patch.");
      return;
    }

    // Early return if the component is nil
    if (componentAndValues.component == nil) {
      return;
    }

    DEComponentPopoverEditableViewController *vc =
      [[DEComponentPopoverEditableViewController alloc] initWithComponent:componentAndValues.component];
    vc.showHiddenProperties = showHiddenProperties;
    contentViewController = vc;

    if (auto detachedComponentController = _detachedPopovers[@(componentAndValues.component.identifier)]) {
      [detachedComponentController closeContainingWindow];
      [_detachedPopovers removeObjectForKey:@(componentAndValues.component.identifier)];
    }
  } else {
    NSString *const prototype = component.prototype;

    // Patch info controllers. These should be read-only and provide useful information
    // about the specific patch (e.g. an image or a video preview)
    if ([DEPatchPrototypeImage isEqualToString:prototype]) {
      DEValue *const value = _portValuesManager.portValues[@(component.firstInputPortID)];
      contentViewController =
        [[DEComponentPopoverViewImagePreviewViewController alloc] initWithImageValue:value
                                                                     resourceManager:_modelController.resourceManager];
    } else if ([DEPatchPrototypeVideo isEqualToString:prototype]) {
      DEValue *const value = _portValuesManager.portValues[@(component.firstInputPortID)];
      contentViewController =
        [[DEComponentPopoverViewVideoPreviewViewController alloc] initWithVideoValue:value
                                                                     resourceManager:_modelController.resourceManager];
    } else if ([DEPatchPrototypeLottieAnimation isEqualToString:prototype]) {
      DEValue *const value = _portValuesManager.portValues[@(component.firstInputPortID)];
      contentViewController =
        [[DEComponentPopoverLottiePreviewViewController alloc] initWithLottieValue:value
                                                                   resourceManager:_modelController.resourceManager];
    } else if ([DEPatchPrototypeSound isEqualToString:prototype]) {
      DEValue *const value = _portValuesManager.portValues[@(component.firstInputPortID)];
      contentViewController =
        [[DEComponentPopoverViewAudioPreviewViewController alloc] initWithVideoValue:value
                                                                     resourceManager:_modelController.resourceManager];
    } else {
      DEPatchLibraryInfo *const info = [self.modelController.patchLibrary patchInfoForPrototype:component.prototype];
      // Initialize to the default documentation view
      contentViewController =
        [[DEComponentPopoverViewDocumentationViewController alloc] initWithLibraryInfo:info
                                                                             patchType:component.type
                                                                          patchLibrary:_modelController.patchLibrary
                                                                 imagesReadyForDisplay:NO
                                                        pixelcloudLinksReadyForDisplay:NO
                                                                        pixelcloudURLs:@{}];
    }
  }

  // Finally, configure the view controller with other parameters
  contentViewController.mediaCoordinator = self;
  contentViewController.editor = self.editor;
  contentViewController.editorInterface = self;

  [self dismissPatchInfoPopover];
  DEPopover *p = [DEPopover new];
  p.delegate = self;
  p.contentViewController = contentViewController;
  _patchInfoPopover = p;
  _patchInfoPopover.delegate = self;

  NSMutableDictionary<NSString *, id> *analyticsInfo = [component.analyticsInfo mutableCopy];
  analyticsInfo[@"editable"] = @(editable);
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchInfoOpened userInfo:analyticsInfo];
  [[DEFalcoAnalytics sharedAnalytics] logPatchInfoOpened:component.analyticsPatchContainerPrototype
                                                    name:component.analyticsPatchContainerName
                                                    type:component.analyticsPatchContainerType
                                       unlinkedPrototype:component.analyticsPatchContainerUnlinkedPrototype
                                                editable:editable];

  [p showRelativeToRect:rect ofView:view preferredEdge:edge];
  DEPatchEditorView *patchEditorView = self.patchEditorController.patchEditorView;
  [patchEditorView closeValueInspector:DEValueInspectorAutomaticCloseOpenAnotherPopover];
}

- (void)dismissPatchInfoPopover
{
  [_patchInfoPopover close];
}

- (void)popoverDidClose:(NSNotification *)notification
{
  if (auto *const popoverController =
        DESafeCastToClass(_patchInfoPopover.contentViewController, DEComponentPopoverEditableViewController)) {
    // If the close reason is the detach, trigger our detach method on the detached inspector.
    NSString *const popoverCloseReason = [notification.userInfo valueForKey:NSPopoverCloseReasonKey];
    if (popoverCloseReason == NSPopoverCloseReasonDetachToWindow) {
      auto *const detachedController = _detachedPopovers[@(popoverController.componentIdentifier)];
      [detachedController updateForDetachedWindow];
    }
  }

  _patchInfoPopover = nil;
}

#pragma mark - Selection/Deletion

- (void)selectAll:(id)sender
{
  // Build a set of the topmost layer identifiers so that we can exclude layers that are contained within other layers.
  NSMutableSet *topmostLayerIdentifiers =
    [NSMutableSet setWithCapacity:self.currentContainer.layerHierarchy.root.sublayers.count];
  [self.currentContainer.layerHierarchy.root.sublayers
    enumerateObjectsUsingBlock:^(DELayer *model, NSUInteger idx, BOOL *stop) {
      [topmostLayerIdentifiers addObject:@(model.identifier)];
    }];

  NSArray<NSNumber *> *all =
    [self.currentContainer.patchGraph.patches mapObjects:^id(DEPatchInstance *patch, NSUInteger idx, BOOL *stop) {
      // Default to including patches unless we decide otherwise.
      BOOL include = YES;

      NSNumber *identifier = @(patch.identifier);

      // Exclude layers that are contained within other layers.
      if (patch.type == DEPatchTypeLayer) {
        include = [topmostLayerIdentifiers containsObject:identifier];
      }

      return include ? identifier : nil;
    }];

  self.editor.focus = [DEEditorFocus graphPatches:all];
}

- (NSArray<NSNumber *> *)_outputPortsFromCombiners:(NSArray<NSNumber *> *)patchIds
{
  NSMutableArray<NSNumber *> *outputPorts = [NSMutableArray array];
  for (NSNumber *patchID in patchIds) {
    DEPatchInstance *patchModel = [self.currentContainer findPatchWithIdentifier:patchID.deIdentifierValue];
    if ([patchModel.prototype isEqualToString:DEPatchPrototypeCombiner]) {
      NSArray<DEConnectionModel *> *outboundConnections =
        [self.currentContainer.patchGraph outboundConnectionsForSubpatches:@[ patchID ]];
      for (DEConnectionModel *conn in outboundConnections) {
        [outputPorts addObject:@(conn.toPort)];
      }
    }
  }
  return outputPorts;
}

- (void)deleteSelection
{
  NSMutableSet<DEComponent *> *componentsSelected = [NSMutableSet set];
  for (NSNumber *selectedMainComponentIdentifier in self.editor.focus.selectedPatches) {
    DEComponent *selectedMainComponent =
      [self.modelController.composition documentComponentWithID:selectedMainComponentIdentifier.deIdentifierValue];
    if (selectedMainComponent != nil) {
      [componentsSelected addObject:selectedMainComponent];
    }
  }

  DRRenderer *priorityRenderer;
  if (self.focus.responder == DEEditorResponderLayers && _canvasController.activeRenderer) {
    priorityRenderer = _canvasController.activeRenderer;
  }

  // If main components are selected, we should confirm before deleting them.
  if (componentsSelected.count > 0) {
    [self deleteMainComponents:componentsSelected
              withConfirmation:YES
         withConfirmationBlock:nil
              priorityRenderer:priorityRenderer];
  } else {
    [self _deleteSelection:priorityRenderer];
  }
}

- (void)_deleteSelection:(DRRenderer *)priorityRenderer
{
  if (self.focus.responder == DEEditorResponderLayers && _canvasController.activeRenderer) {
    [priorityRenderer trackAction:[[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.DELETE_LAYERS]];
  } else if (self.focus.responder == DEEditorResponderPatchEditor) {
    const int32_t perfMarker = QPLOrigamiStudioModule.DELETE_PATCHES;
    QPLMarkerStart(perfMarker, kQPLDefaultInstanceKey);

    // Mark the deletion as complete on the next runloop once the inspector and layer hierarchy have had a chance to reflow
    dispatch_async(dispatch_get_main_queue(), ^{
      QPLMarkerEnd(perfMarker, kQPLDefaultInstanceKey, PerfLoggerActions.SUCCESS);
    });
  }

  DEPatchContainer *currentContainerCopy =
    self.editor.currentContainer; // Save this so we can find the deleted patches after

  NSSet<NSNumber *> *deletedPatchIDs = [self.editor deleteSelectionWithPriorityRenderer:priorityRenderer];
  if (deletedPatchIDs == nil) {
    NSBeep();
    return;
  }

  // Notify Asset Manager.
  [_assetManagerHUDController updateAssetsUsing:_modelController.resourceManager];

  // Track analytics about what was deleted (we need to send actual patch models to get the right info)
  NSArray<DEPatchInstance *> *deletedPatches =
    [currentContainerCopy findPatchesWithIdentifiers:deletedPatchIDs.allObjects];
  [self trackDeletionEventForPatches:deletedPatches
                             inPatch:self.currentContainer
                       bindingsState:_bindingsState
                              source:DEPatchDeletionSourceUserDeleted];
}

#pragma mark - Paste

- (void)paste:(id)sender
{
  NSPasteboard *p = [NSPasteboard generalPasteboard];
  [self pasteFromPasteboard:p position:CGPointZero usePosition:NO insertInsideIfPossible:YES];
}

- (void)pasteOverSelection:(id)sender
{
  NSPasteboard *p = [NSPasteboard generalPasteboard];
  [self pasteFromPasteboard:p position:CGPointZero usePosition:NO insertInsideIfPossible:NO];
}

- (void)pasteFromPasteboard:(NSPasteboard *)p
                   position:(const CGPoint)position
                usePosition:(const BOOL)usePosition
     insertInsideIfPossible:(const BOOL)insertInsideIfPossible
{
  QPLTimestamp startTime = QPLGetTimestamp();

  DEPasteInfo *pasteInfo = [DEPasteInfo pasteInfoFromPasteboard:p
                                                      withFocus:self.focus
                                            resourceDestination:self.modelController.resourceManager.cacheDirectoryURL];

  if (pasteInfo.patch) {
    NSError *error;
    [self.editor paste:pasteInfo.patch
      isDuplicating:NO
      insertInsideIfPossible:insertInsideIfPossible
      patchEditorDataApplicator:^DEPatchGraph *(DEPatchGraph *patchGraph) {
        return [self _centerPatchGraphInEditor:patchGraph];
      }
      editorMutationApplicator:^DEInsertionModel *(DEInsertionModel *insertion,
                                                   NSArray<DEPatchInstance *> *patchesInserted) {
        return [self _updatePastedInsertionModel:insertion patches:patchesInserted];
      }
      error:&error];

    if (error) {
      [self presentError:error];
    } else {
      [self trackMergePasteEvent:pasteInfo.patch optionDragging:NO];
    }
  } else if (pasteInfo.semaphore) {
    DEQPLTimedAction *timedAction = [[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.PASTE_SEMAPHORE
                                                                     startTime:startTime];

    [self _pasteSemaphoreAsLayersFromPasteInfo:pasteInfo
                                      position:position
                                   usePosition:usePosition
                        insertInsideIfPossible:insertInsideIfPossible
                                   timedAction:timedAction];
  } else if (pasteInfo.image) {
    [self _pasteImageAsLayerFromPasteInfo:pasteInfo
                                 position:position
                              usePosition:usePosition
                        pasteTypeOverride:DEPasteTypeUnknown
                      originScaleOverride:0];
  } else if (pasteInfo.jsPatch) {
    [self _pasteJavaScriptPatchFromPasteInfo:pasteInfo];
  } else if (pasteInfo.text) {
    [self _pasteTextAsSplitterPatchFromPasteInfo:pasteInfo];
  }
}

- (void)pasteAlternate:(id)sender
{
  NSPasteboard *p = [NSPasteboard generalPasteboard];
  [self pasteAlternateFromPasteboard:p position:CGPointZero usePosition:NO];
}

- (void)pasteAlternateFromPasteboard:(NSPasteboard *)p position:(CGPoint)position usePosition:(BOOL)usePosition
{
  DEPasteInfo *pasteInfo = [DEPasteInfo pasteInfoFromPasteboard:p
                                                      withFocus:self.focus
                                            resourceDestination:self.modelController.resourceManager.cacheDirectoryURL];

  if (pasteInfo.semaphore) {
    [self _pasteSemaphoreAsLayersFromPasteInfo:pasteInfo
                                      position:position
                                   usePosition:usePosition
                        insertInsideIfPossible:YES
                                   timedAction:nil];
  } else {
    [self _pasteImageAsConstantPatchFromPasteInfo:pasteInfo];
  }
}

- (void)copy:(id)sender
{
  // Find selected patches in root (support recursive hierarchies ??)
  NSArray<NSNumber *> *patches = self.focus.selectedPatches;

  DEPastePatchInfo *pasteInfo = [self.editor copy:patches];

  [pasteInfo writeToPasteboard:[NSPasteboard generalPasteboard]];

  NSMutableDictionary<NSString *, NSDictionary *> *identifierToInfo = [NSMutableDictionary new];
  for (DEPatchInstance *patch in pasteInfo.patchPasteboard.graph.patches) {
    NSDictionary *info = @{
      @"prototype" : patch.prototype,
      @"name" : patch.name,
      @"unlinkedPrototype" : patch.editorData.unlinkedPrototype ?: @""
    };

    identifierToInfo[@(patch.identifier)] = info;
  }

  [[DEFalcoAnalytics sharedAnalytics] logCopyWithEventData:identifierToInfo.copy];
}

- (void)copyAsJSON:(id)sender
{
  NSArray<NSNumber *> *patches = self.focus.selectedPatches;

  DEPastePatchInfo *pasteInfo = [self.editor copy:patches];

  NSString *json = [pasteInfo.patchPasteboard serializedJSONString];
  if (!json) {
    return;
  }

  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
  [pasteboard clearContents];
  [pasteboard setString:json forType:NSPasteboardTypeString];
}

template <typename T> static DEPatchInstance *_firstLayer(NSArray<NSNumber *> *patches, T root)
{
  NSNumber *layerId = [patches de_firstObjectPassingTest:^BOOL(NSNumber *obj, NSUInteger idx, BOOL *stop) {
    DEPatchInstance *patchInstance = [root findPatchWithIdentifier:obj.deIdentifierValue];
    return (patchInstance.type == DEPatchTypeLayer);
  }];
  return (layerId) ? [root findPatchWithIdentifier:layerId.deIdentifierValue] : nil;
}

- (IBAction)copyStyle:(id)sender
{
  DEPatchInstance *selectedLayer = _firstLayer(self.focus.selectedPatches, self.currentContainer);
  if (selectedLayer) {
    DELayerStyleModel *layerStyle = [DELayerStyleModel layerStyle:selectedLayer
                                                       portValues:_portValuesManager.portValues];
    DEPasteStyleInfo *pasteInfo = [DEPasteStyleInfo pasteInfoWithStyle:layerStyle];
    [pasteInfo writeToPasteboard:[NSPasteboard generalPasteboard]];
  }
}

- (void)pasteStyle:(id)sender
{
  // Bail early if there's no layers selected to apply the style.
  if (self.focus.selectedPatches.count == 0) {
    return;
  }

  NSPasteboard *p = [NSPasteboard generalPasteboard];
  DEPasteInfo *pasteInfo = [DEPasteInfo pasteInfoFromPasteboard:p
                                                      withFocus:self.focus
                                            resourceDestination:self.modelController.resourceManager.cacheDirectoryURL];
  DELayerStyleModel *layerStyle;

  // When pasting a style we can either have it directly from the "copyStyle" pasteboard.
  // Or we can use the style of the "first" layer we have in the pasteboard from DEPastePatchInfo.
  if (pasteInfo.layerStyle) {
    layerStyle = pasteInfo.layerStyle.styleInfo;
  } else if (pasteInfo.patch) {
    NSArray<NSNumber *> *selectedPatches = [pasteInfo.patch.patchPasteboard.graph.patches map:^id(DEPatchModel *obj) {
      return @(obj.identifier);
    }];

    DEPatchInstance *selectedLayer = _firstLayer(selectedPatches, pasteInfo.patch.patchPasteboard.graph);

    if (selectedLayer) {
      layerStyle = [DELayerStyleModel layerStyle:selectedLayer portValues:pasteInfo.patch.patchPasteboard.values];
    }
  }

  if (layerStyle) {
    // Apply style to all selected layers.
    [_undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierPasteLayerStyle];
    for (NSNumber *patchID in self.focus.selectedPatches) {
      DEPatchInstance *patchInstance = [self.currentContainer findPatchWithIdentifier:patchID.deIdentifierValue];
      if (patchInstance.type == DEPatchTypeLayer) {
        [layerStyle matchStylePropertiesToPatch:patchInstance
                               enumerationBlock:^(DEPortModel *port, DEValue *value) {
                                 DEConnectionModel *connection =
                                   [self.currentContainer findConnectionToInputPort:port.identifier];
                                 // Do not modify an already bounded property/port.
                                 if (!connection) {
                                   [self setValue:value forPort:port.identifier];
                                 }
                               }];
      }
    }
    [_undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierPasteLayerStyle];
  }
}

#pragma mark - Text Formatting

- (IBAction)boldText:(id)sender
{
  auto *const textLayer = [self _selectedPatchInstance];
  if (!textLayer ||
      self.focus.selectedTextRange.length == 0) { // Currently not supporting format changes if there is no selection
    return;
  }
  DEValue *value;
  DEPortModel *updatePort;
  std::tie(value, updatePort) = valueAndPortByApplyingTextFormat(
    textLayer, self.focus.selectedTextRange, _portValuesManager.portValues, DETextFormatActionBold);
  [self setValue:value forPort:updatePort.identifier];
}

- (IBAction)italicsText:(id)sender
{
  auto *const textLayer = [self _selectedPatchInstance];
  if (!textLayer ||
      self.focus.selectedTextRange.length == 0) { // Currently not supporting format changes if there is no selection
    return;
  }
  DEValue *value;
  DEPortModel *updatePort;
  std::tie(value, updatePort) = valueAndPortByApplyingTextFormat(
    textLayer, self.focus.selectedTextRange, _portValuesManager.portValues, DETextFormatActionItalics);
  [self setValue:value forPort:updatePort.identifier];
}

- (IBAction)underlineText:(id)sender
{
  auto *const textLayer = [self _selectedPatchInstance];
  if (!textLayer ||
      self.focus.selectedTextRange.length == 0) { // Currently not supporting format changes if there is no selection
    return;
  }
  DEValue *value;
  DEPortModel *updatePort;
  std::tie(value, updatePort) = valueAndPortByApplyingTextFormat(
    textLayer, self.focus.selectedTextRange, _portValuesManager.portValues, DETextFormatActionUnderline);
  [self setValue:value forPort:updatePort.identifier onRange:self.focus.selectedTextRange];
}

- (void)cut:(id)sender
{
  [self copy:sender];
  [self deleteSelection];
}

- (void)duplicate:(id)sender
{
  [self duplicateSelection];
}

- (BOOL)duplicateSelection
{
  if (self.focus.selectedPatches.count <= 0) {
    return NO;
  }

  DEPastePatchInfo *pasteInfo = [self.editor copy:self.focus.selectedPatches];
  [self trackMergePasteEvent:pasteInfo optionDragging:YES];

  return [self.editor paste:pasteInfo
    isDuplicating:YES
    insertInsideIfPossible:NO // Do not insert duplication inside itself
    patchEditorDataApplicator:^DEPatchGraph *(DEPatchGraph *patchGraph) {
      return [self _offsetPatchesInGraph:patchGraph];
    }
    editorMutationApplicator:^DEInsertionModel *(DEInsertionModel *insertion,
                                                 NSArray<DEPatchInstance *> *patchesInserted) {
      return [self _updatePastedInsertionModel:insertion patches:patchesInserted];
    }
    error:nil];
}

- (void)semaphoreWriter:(void (^)(DESemaphoreWriter *writer))callback
{
  DESemaphoreWriter *writer = [[DESemaphoreWriter alloc] initWithComposition:self.modelController.composition
                                                                  portValues:_portValuesManager.portValues
                                                                engineBridge:self.engineBridge
                                                            canvasController:_canvasController
                                                             resourceManager:self.modelController.resourceManager
                                                                      device:self.device];
  callback(writer);
}

#pragma mark - Editor Methods

// Method to refresh the viewer - useful after programmatic changes like Copilot operations
- (void)refreshViewer
{
  [_engineBridge restartEngine:nullptr];
}

#pragma mark - Plugin Methods

// Exposed for plugins
- (void)pluginInsertSemaphoreFromString:(NSString *)semaphoreString
{
  DEPasteInfo *pasteInfo = [DEPasteInfo pasteInfoFromSemaphoreString:semaphoreString withFocus:self.focus];

  [self _pasteSemaphoreAsLayersFromPasteInfo:pasteInfo
                                    position:CGPointZero
                                 usePosition:NO
                      insertInsideIfPossible:YES
                                 timedAction:nil];
}

- (void)_pasteSemaphoreAsLayersFromPasteInfo:(DEPasteInfo *)pasteInfo
                                    position:(const CGPoint)position
                                 usePosition:(const BOOL)usePosition
                      insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                                 timedAction:(nullable DRTimedAction *)timedAction
{
  if (!pasteInfo.semaphore) {
    [self hideEditorStatus:_editorStatusSemaphorePasting];
    _editorStatusSemaphorePasting = nil;
    NSError *error = [NSError semaphoreErrorUnableToGetSemaphoreFromPasteboard];
    [self presentError:error];
    [timedAction cancel];
    return;
  }

  // The only two sources we should have are Figma and Sketch, but fall back to
  // "Pasting from clipboard..." if we don't get a string match.
  NSString *pasteSource = @"clipboard";
  switch (deSemaphoreSourceFromString(pasteInfo.semaphore.pasteSource)) {
    case DESemaphoreSourceFigma:
      pasteSource = @"Figma";
      break;
    case DESemaphoreSourceSketch:
      pasteSource = @"Sketch";
      break;
    case DESemaphoreSourceOrigami:
    case DESemaphoreSourceUnknown:
    default:
      break;
  }

  if (!_editorStatusSemaphorePasting) {
    NSString *messageString = [[NSString alloc] initWithFormat:@"Pasting from %@\u2026", pasteSource];
    NSString *message = NSLocalizedString(messageString, @"Status message for pasting semaphore JSON.");
    _editorStatusSemaphorePasting = [DEEditorStatusHostView newProgressWithMessage:message];
  }

  [self showEditorStatus:_editorStatusSemaphorePasting];

  // If a position was specified for the paste, then we will want to center around it.
  const BOOL anchorCenterRootLayers = usePosition;

  const CGPoint originForArtboards = self.modelController.suggestedPositionOfNewArtboard;

  const BOOL useScreensForArtboards = [self _useScreensForArtboardsForSemaphorePaste:pasteInfo
                                                              insertInsideIfPossible:insertInsideIfPossible];

  auto __weak weakSelf = self;
  [DESemaphoreReader processSemaphore:pasteInfo.semaphore.commands
                         patchLibrary:self.modelController.patchLibrary
                               device:self.device
               anchorCenterRootLayers:anchorCenterRootLayers
                    insertionPosition:position
                 useInsertionPosition:usePosition
               useScreensForArtboards:useScreensForArtboards
                   originForArtboards:originForArtboards
                               source:deSemaphoreSourceFromString(pasteInfo.semaphore.pasteSource)
                             callback:^(DEInsertionModel *insertionModel,
                                        NSArray<DEProspectiveResource *> *prospectiveResources,
                                        NSArray<NSError *> *warnings,
                                        NSError *error) {
                               [weakSelf
                                 _resolveProspectiveResources:prospectiveResources
                                                   completion:^(NSArray<DEResourceInfo *> *processedResources,
                                                                NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                                                NSArray<DEProspectiveResource *> *failures) {
                                                     dispatch_async(dispatch_get_main_queue(), ^{
                                                       [weakSelf _finishProcessingSemaphore:insertionModel
                                                                                   position:position
                                                                                usePosition:usePosition
                                                                     insertInsideIfPossible:insertInsideIfPossible
                                                                                  pasteInfo:pasteInfo
                                                                       prospectiveResources:prospectiveResources
                                                                         processedResources:processedResources
                                                                                timedAction:timedAction
                                                                                      stats:pasteInfo.semaphore.stats
                                                                                   failures:failures
                                                                                   warnings:warnings
                                                                                      error:error];
                                                       // TODO(robwood): This is causing people issue, we need to ensure it doesn't lay out everything here
                                                       //                                    [weakSelf cleanUpPatchGraph:weakSelf];
                                                     });
                                                   }];
                             }];
}

- (BOOL)_useScreensForArtboardsForSemaphorePaste:(DEPasteInfo *)pasteInfo
                          insertInsideIfPossible:(const BOOL)insertInsideIfPossible
{
  // We need to determine if we will try to paste artboards as screens (or as groups).
  // Basically, if we will insert in the root, then we will use a screen.

  // Figma artboards should always remain editable groups. If the paste is
  // inserted at the root, this avoids creating a new Screen.
  if (deSemaphoreSourceFromString(pasteInfo.semaphore.pasteSource) == DESemaphoreSourceFigma) {
    return NO;
  }

  auto *const selectedPatches = pasteInfo.focus.selectedPatches;
  if (selectedPatches.count == 0) {
    // No selection, so will insert in root.
    return YES;
  }

  // Determine what layer we would insert relative to based on the selection.
  auto *const currentContainer = _editor.currentContainer;
  NSSet<NSNumber *> *const selectedPatchIDSet = [NSSet
    setWithArray:[pasteInfo.focus.selectedPatches filter:^BOOL(NSNumber *patchID) {
      DEPatchInstance *const patch = [currentContainer.patchGraph findPatchWithIdentifier:patchID.deIdentifierValue];
      DECReportMustFixIfNil(patch, @"Cannot find patch to determine if it is a layer patch.");
      return patch.isLayer;
    }]];
  const DEIdentifier insertionReferenceLayerID =
    [currentContainer.layerHierarchy.root insertionReferenceLayerID:selectedPatchIDSet];

  // Helper to determine if identifier is considered root.
  BOOL (^isRootLayerID)(const DEIdentifier) = ^BOOL(const DEIdentifier layerID) {
    return layerID == currentContainer.layerHierarchy.root.identifier || layerID == DEIdentifierInvalid;
  };

  if (isRootLayerID(insertionReferenceLayerID)) {
    // Insertion is relative to root, so we can insert as screen.
    return YES;
  }

  // If we can insert inside, then check if the layer would allow inserting inside,
  // in which case, we will not be in inserting in root, so no screen.
  if (insertInsideIfPossible) {
    DEPatchInstance *const patch = [currentContainer.patchGraph findPatchWithIdentifier:insertionReferenceLayerID];
    if ([patch canContainChildLayers:_modelController.mainLookup]) {
      // Will try to insert inside a non-root layer, so do not use a screen.
      return NO;
    }
  }

  // Finally, we won't insert inside, so we will insert above, so we will use a screen
  // if and only if the parent is the root.
  DELayer *const parentLayer =
    [currentContainer.layerHierarchy findParentOfLayerWithIdentifier:insertionReferenceLayerID];
  return !parentLayer || isRootLayerID(parentLayer.identifier);
}

- (void)_finishProcessingSemaphore:(DEInsertionModel *)insertionModel
                          position:(const CGPoint)position
                       usePosition:(const BOOL)usePosition
            insertInsideIfPossible:(const BOOL)insertInsideIfPossible
                         pasteInfo:(DEPasteInfo *)pasteInfo
              prospectiveResources:(NSArray<DEProspectiveResource *> *)prospectiveResources
                processedResources:(NSArray<DEResourceInfo *> *)processedResources
                       timedAction:(nullable DRTimedAction *)timedAction
                             stats:(NSDictionary *)stats
                          failures:(NSArray<DEProspectiveResource *> *)failures
                          warnings:(NSArray<NSError *> *)warnings
                             error:(NSError *)error
{
  if (error || failures.count > 0) {
    if (error) {
      [self presentError:error];
    }
    [timedAction cancel];
    return;
  }

  // Before we merge our insertion model, we want to flag every patch + layer as being generated from semaphore
  NSString *const generatedSource = pasteInfo.semaphore.pasteSource ?: @"Figma";
  // We make up a generation ID for now
  NSString *const generationID = NSUUID.UUID.UUIDString;
  DEPatchContainer *container = insertionModel.patch;
  for (DEPatchInstance *const patch in container.patchGraph.patches) {
    // Apply our generated user data
    DEPatchEditorData *currentData = patch.editorData ?: [DEPatchEditorData editorDataWithPosition:CGPointZero];
    currentData = [currentData withGenerated:YES generationSource:generatedSource generationIdentifier:generationID];
    DEPatchInstance *const updated = [patch modelByApplyingEditorData:currentData];
    container = [container modelByReplacingPatch:patch withPatch:updated];
  }
  // Update the container on the insertion model
  insertionModel = [insertionModel insertionModelWithPatch:container];

  // Combine insertion model with current insertion model for insertion.
  DEInsertionModel *newInsertionModel = self.currentContainerInsertionModel;
  newInsertionModel = [insertionModel modelByMergingIntoParentInsertionModel:newInsertionModel
                                                                   withFocus:pasteInfo.focus
                                                      insertInsideIfPossible:insertInsideIfPossible
                                                                  mainLookup:_modelController.mainLookup];

  // Add the resources into the insertion model.
  NSArray<DEResourceInfo *> *resources =
    [newInsertionModel.resources ?: @[] arrayByAddingObjectsFromArray:processedResources];
  newInsertionModel = [newInsertionModel insertionModelWithResources:resources];

  DRRenderer *activeRenderer = _canvasController.activeRenderer;
  if (timedAction) {
    if (activeRenderer) {
      [activeRenderer trackAction:timedAction];
    } else {
      [timedAction cancel];
    }
  }
  [self.editor insertInsertionModel:newInsertionModel priorityRenderer:activeRenderer];
  [self trackPaste:pasteInfo.semaphore.pasteSource
    versionNumberString:pasteInfo.semaphore.versionNumberString
              withStats:pasteInfo.semaphore.stats];

  [self hideEditorStatus:_editorStatusSemaphorePasting];
  _editorStatusSemaphorePasting = nil;

  // Check for warnings that we want to show.
  NSMutableSet<NSString *> *const missingFonts = [NSMutableSet new];
  for (NSError *warning in warnings) {
    if (warning.code == DESemaphoreWarningCodeMissingFont) {
      [missingFonts addObject:warning.userInfo[kDESemaphoreWarningUserInfoFontName]];
    }
  }

  if (missingFonts.count) {
    [self _hideSemaphoreMissingFonts];

    _semaphoreMissingFonts = [missingFonts copy];

    _editorStatusSemaphoreMissingFonts =
      [DEEditorStatusHostView newActionWithMessage:NSLocalizedString(@"Missing fonts for paste.", nil)
                                       actionLabel:NSLocalizedString(@"Review", nil)];
    [self showEditorStatus:_editorStatusSemaphoreMissingFonts];
    [NSTimer scheduledTimerWithTimeInterval:10.0
                                     target:self
                                   selector:@selector(_hideSemaphoreMissingFonts)
                                   userInfo:nil
                                    repeats:NO];
  }
}

- (void)_showSemaphoreMissingFontsAlert
{
  if (_semaphoreMissingFonts.count == 0) {
    return;
  }

  NSArray<NSString *> *const missingFonts =
    [_semaphoreMissingFonts.allObjects sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];

  NSMutableString *const info = [NSMutableString new];
  [info
    appendString:
      NSLocalizedString(
        @"Some pasted layers use fonts that are not installed. Restart Origami Studio after fonts are installed to update.",
        nil)];
  [info appendString:@"\n\n"];
  for (NSString *missingFont in missingFonts) {
    [info appendFormat:@"%@\n", missingFont];
  }

  NSAlert *const alert = [NSAlert new];
  alert.messageText = NSLocalizedString(@"Install Missing Fonts from Paste", nil);
  alert.informativeText = info;
  [alert addButtonWithTitle:NSLocalizedString(@"OK", @"Button title that dismisses the missing fonts alert")];
  [alert runModal];
}

- (void)_hideSemaphoreMissingFonts
{
  if (_editorStatusSemaphoreMissingFonts) {
    [self hideEditorStatus:_editorStatusSemaphoreMissingFonts];
    _editorStatusSemaphoreMissingFonts = nil;
  }
  _semaphoreMissingFonts = nil;
}

#pragma mark - Copy/Paste Helpers

- (DEInsertionModel *)_updatePastedInsertionModel:(DEInsertionModel *)insertion
                                          patches:(NSArray<DEPatchInstance *> *)patchesInserted
{
  __block DEInsertionModel *afterMutations = insertion;
  [self->_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      afterMutations = [controller insertionModel:afterMutations afterPastingPatches:patchesInserted];
    }
       withContext:NULL];
  return afterMutations;
}

- (DEPatchGraph *)_centerPatchGraphInEditor:(DEPatchGraph *)graph
{
  // Find the center of the patch to insert.
  CGRect patchBounds = [DEPatchInstance boundsOfPatches:graph.patches];
  CGPoint patchCenter = CGPointMake(CGRectGetMidX(patchBounds), CGRectGetMidY(patchBounds));

  // Find the center of the editor.
  CGPoint editorCenter = [_patchEditorController centerInsertionPoint];

  // Calculated offset to move center of patch to center of editor.
  CGFloat offsetX = round(editorCenter.x - patchCenter.x);
  CGFloat offsetY = round(editorCenter.y - patchCenter.y);
  CGPoint offset = CGPointMake(offsetX, offsetY);
  return [self _offsetPatchesInGraph:graph byOffset:offset];
}

- (DEPatchGraph *)_offsetPatchesInGraph:(DEPatchGraph *)graph
{
  const CGPoint offset = {10, 10};
  return [self _offsetPatchesInGraph:graph byOffset:offset];
}

- (DEPatchGraph *)_offsetPatchesInGraph:(DEPatchGraph *)graph byOffset:(CGPoint)offset
{
  NSArray<DEPatchInstance *> *subpatches = [graph.patches map:^id _Nonnull(DEPatchInstance *_Nonnull patch) {
    if (patch.type == DEPatchTypeLayer) {
      return patch;
    } else {
      CGPoint position = patch.editorData.position;
      position = CGPointMake(position.x + offset.x, position.y + offset.y);
      position = [self->_patchEditorController suggestPatchPosition:position]; // Make sure to align properly.
      return [patch modelWithPosition:position];
    }
  }];

  return [graph modelWithPatches:subpatches];
}

#pragma mark - Pasting Resources

- (void)_pasteImageAsLayerFromPasteInfo:(DEPasteInfo *)pasteInfo
                               position:(CGPoint)position
                            usePosition:(BOOL)usePosition
                      pasteTypeOverride:(DEPasteType)pasteTypeOverride
                    originScaleOverride:(CGFloat)originScaleOverride
{
  // Check if the pasteboard contains an image we can use
  if (!pasteInfo.image) {
    return;
  }

  DEPasteType pasteType =
    pasteTypeOverride != DEPasteTypeUnknown ? pasteTypeOverride : pasteInfo.image.preferredPasteType;

  NSString *usableType =
    pasteType == DEPasteTypeImageBitmap ? pasteInfo.image.bitmapContentType : pasteInfo.image.vectorContentType;
  if (!usableType) {
    return;
  }

  const CGFloat originScale = originScaleOverride ?: [self assumedOriginScaleForImagePasting];

  DEProspectiveResource *prospectiveResource = pasteType == DEPasteTypeImageBitmap
    ? [pasteInfo.image bitmapImageWithOriginScale:originScale]
    : [pasteInfo.image vectorImageWithOriginScale:originScale];

  auto __weak weakSelf = self;
  [self resolveProspectiveResource:prospectiveResource
                        completion:^(DEResourceInfo *info, DEValue *value) {
                          auto strongSelf = weakSelf;
                          if (!strongSelf) {
                            return;
                          }

                          DEInsertionModel *insertion = strongSelf.currentContainerInsertionModel;
                          insertion = [insertion addLayerWithResourceInfo:info
                                                                    value:value
                                                                 position:position
                                                             patchLibrary:strongSelf->_modelController.patchLibrary
                                                                    focus:pasteInfo.focus
                                                           mutationSource:DEMutationSourceCanvasDrawing
                                                               mainLookup:strongSelf->_modelController.mainLookup];

                          [strongSelf.editor insertInsertionModel:insertion];

                          [strongSelf trackPaste:pasteInfo.semaphore.pasteSource versionNumberString:nil];
                        }];
}

- (void)_pasteImageAsConstantPatchFromPasteInfo:(DEPasteInfo *)pasteInfo
{
  // Make sure that we have an image that we can paste.
  if (!pasteInfo.image) {
    return;
  }

  DEPasteType pasteType = pasteInfo.image.preferredPasteType;

  NSString *usableType =
    pasteType == DEPasteTypeImageBitmap ? pasteInfo.image.bitmapContentType : pasteInfo.image.vectorContentType;
  if (!usableType) {
    return;
  }

  const CGFloat originScale = [self assumedOriginScaleForImagePasting];

  DEProspectiveResource *prospectiveResource = pasteType == DEPasteTypeImageBitmap
    ? [pasteInfo.image bitmapImageWithOriginScale:originScale]
    : [pasteInfo.image vectorImageWithOriginScale:originScale];

  auto __weak weakSelf = self;
  [self resolveProspectiveResource:prospectiveResource
                        completion:^(DEResourceInfo *info, DEValue *value) {
                          auto strongSelf = weakSelf;
                          if (!strongSelf) {
                            return;
                          }

                          DEInsertionModel *currentContainerInsertionModel = strongSelf.currentContainerInsertionModel;

                          DEInsertionModel *insertion = [currentContainerInsertionModel
                            addResourceAsConstantPatchWithResourceInfo:info
                                                                 value:value
                                                         graphPosition:[strongSelf
                                                                           .patchEditorController centerInsertionPoint]
                                                          patchLibrary:strongSelf->_modelController.patchLibrary
                                                            mainLookup:strongSelf->_modelController.mainLookup];
                          [strongSelf.editor insertInsertionModel:insertion];
                        }];
}

- (void)_pasteTextAsSplitterPatchFromPasteInfo:(DEPasteInfo *)pasteInfo
{
  [self _insertSplitterPatchWithString:pasteInfo.text];
}

- (void)_insertSplitterPatchWithString:(NSString *)text
{
  if (text.length == 0) {
    return;
  }

  // Get a Splitter prototype specialized to the STRING (text) data type.
  DEPatchLibraryMain *const splitterMain =
    [_modelController.patchLibrary variantPatchForPrototype:DEPatchPrototypeSplitter withPortType:DEValueType::STRING];
  if (!splitterMain) {
    DEReportMustFix(@"Unable to find Splitter prototype for STRING type when pasting text.");
    return;
  }

  // Build a fresh instance and place it at the patch editor's insertion point.
  DELibraryInstance libraryInstance = [splitterMain newUniqueInstance];
  const CGPoint insertionPoint = [self.patchEditorController centerInsertionPoint];
  libraryInstance.instance = [libraryInstance.instance modelWithPosition:insertionPoint];

  // Insert and seed the input port with the pasted text.
  DEInsertionModel *insertion =
    [self.currentContainerInsertionModel insertInstanceFromLibrary:libraryInstance
                                                             focus:self.focus
                                                    mutationSource:DEMutationSourcePastingPatchesAndLayers
                                                        mainLookup:_modelController.mainLookup];

  const DEIdentifier inputPortID = [libraryInstance.instance inputPortIDForTag:DESplitterPortTagInput];
  if (inputPortID != DEIdentifierInvalid) {
    insertion = [insertion addValues:@{@(inputPortID) : [DEValue valueWithString:text]}];
  }

  [self.editor insertInsertionModel:insertion];
}

- (void)_pasteJavaScriptPatchFromPasteInfo:(DEPasteInfo *)pasteInfo
{
  NSString *const script = pasteInfo.jsPatch.script;
  if (script.length == 0) {
    return;
  }

  // Stage the pasted code as a script resource so the JS patch can reference and
  // execute it, mirroring the drag-and-drop-a-.js-file flow
  // (-addResourcesFromFiles:live:resourceSource:asPatchAtGraphPoint:).
  NSData *const scriptData = [script dataUsingEncoding:NSUTF8StringEncoding];
  DEProspectiveResource *const resource = [DEProspectiveResource resourceWithData:scriptData
                                                                         fileName:@"pasted-script.js"
                                                                           ofType:DEResourceTypeScript];
  if (!resource) {
    [self _insertSplitterPatchWithString:script];
    return;
  }

  auto __weak weakSelf = self;
  [self
    resolveProspectiveResource:resource
                    completion:^(DEResourceInfo *info, DEValue *value) {
                      auto strongSelf = weakSelf;
                      if (!strongSelf) {
                        return;
                      }

                      // Fall back to the plain-text Splitter if anything
                      // goes wrong so a paste never silently drops.
                      if (!info || !value) {
                        [strongSelf _insertSplitterPatchWithString:script];
                        return;
                      }

                      NSString *jsError = nil;
                      DEInsertionModel *const currentModel = strongSelf.currentContainerInsertionModel;
                      DEInsertionModel *const insertion = [currentModel
                        addResourceAsJavascriptPatchWithResourceInfo:info
                                                               value:value
                                                            position:[strongSelf
                                                                         .patchEditorController centerInsertionPoint]
                                                        patchLibrary:strongSelf->_modelController.patchLibrary
                                                          mainLookup:strongSelf->_modelController.mainLookup
                                                      resourceSource:DEResourceSource::ExternalFile
                                                               error:&jsError];

                      // Authoritative check: if the script didn't load as a
                      // valid Origami patch the builder no-ops (returns the
                      // same model) and/or reports an error. Treat the paste
                      // as plain text in that case.
                      if (jsError.length > 0 || insertion == currentModel) {
                        [strongSelf _insertSplitterPatchWithString:script];
                        return;
                      }

                      [strongSelf.editor insertInsertionModel:insertion];
                    }];
}

#pragma mark - Adding New Resources From Files

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
                         type:(DEValueType)type
      asLayerWithContentPoint:(CGPoint)contentPoint
{
  [self addResourcesFromFiles:filePaths
                         live:live
                         type:type
      asLayerWithContentPoint:contentPoint
               mutationSource:DEMutationSourceUnknown];
}

- (void)_addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                          live:(BOOL)live
                          type:(DEValueType)type
       asLayerWithContentPoint:(CGPoint)contentPoint
         parentLayerIdentifier:(std::optional<DEIdentifier>)parentLayerIdentifier
                    childIndex:(NSUInteger)childIndex
                mutationSource:(DEMutationSource)mutationSource
{
  // Round content point so that we always insert layers on integral positions.
  contentPoint = (CGPoint) {round(contentPoint.x), round(contentPoint.y)};

  NSMutableArray *resources = [NSMutableArray new];
  for (NSString *path in filePaths) {
    DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:[NSURL fileURLWithPath:path]
                                                                liveResource:live];
    if (!resource) {
      continue;
    }
    [resources addObject:resource];
  }

  auto __weak weakSelf = self;
  [self _resolveProspectiveResources:resources
                          completion:^(NSArray<DEResourceInfo *> *resourceInfos,
                                       NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                       NSArray<DEProspectiveResource *> *failed) {
                            auto strongSelf = weakSelf;
                            if (!strongSelf) {
                              return;
                            }

                            DEInsertionModel *root = [strongSelf currentContainerInsertionModel];

                            // Iterate through in reverse so that these come out in order top to bottom in the layer list.
                            for (DEResourceInfo *info in resourceInfos.reverseObjectEnumerator) {
                              if (parentLayerIdentifier.has_value()) {
                                DELayer *parentLayer = [root.patch.layerHierarchy find:parentLayerIdentifier.value()];
                                if (!parentLayer) {
                                  return;
                                }
                                root = [root addLayerWithResourceInfo:info
                                                                value:valuesByOpaque[@(info.opaque)]
                                                             position:contentPoint
                                                         patchLibrary:strongSelf->_modelController.patchLibrary
                                                          parentLayer:parentLayer
                                                              atIndex:std::min(childIndex, parentLayer.sublayers.count)
                                                       mutationSource:mutationSource
                                                           mainLookup:strongSelf->_modelController.mainLookup];
                              } else {
                                root = [root addLayerWithResourceInfo:info
                                                                value:valuesByOpaque[@(info.opaque)]
                                                             position:contentPoint
                                                         patchLibrary:strongSelf->_modelController.patchLibrary
                                                                focus:root.focus
                                                       mutationSource:mutationSource
                                                           mainLookup:strongSelf->_modelController.mainLookup];
                              }
                            }
                            [strongSelf.editor insertInsertionModel:root];
                          }];
}

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
                         type:(DEValueType)type
      asLayerWithContentPoint:(CGPoint)contentPoint
               mutationSource:(DEMutationSource)mutationSource
{
  [self _addResourcesFromFiles:filePaths
                          live:live
                          type:type
       asLayerWithContentPoint:contentPoint
         parentLayerIdentifier:std::nullopt
                    childIndex:0
                mutationSource:mutationSource];
}

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
                         type:(DEValueType)type
      asLayerWithContentPoint:(CGPoint)contentPoint
        parentLayerIdentifier:(DEIdentifier)parentLayerIdentifier
                   childIndex:(NSUInteger)childIndex
               mutationSource:(DEMutationSource)mutationSource
{
  [self _addResourcesFromFiles:filePaths
                          live:live
                          type:type
       asLayerWithContentPoint:contentPoint
         parentLayerIdentifier:parentLayerIdentifier
                    childIndex:childIndex
                mutationSource:mutationSource];
}

- (void)addResourcesFromFiles:(NSArray<NSString *> *)filePaths
                         live:(BOOL)live
               resourceSource:(DEResourceSource)source
          asPatchAtGraphPoint:(CGPoint)graphPoint
{
  NSMutableArray<DEProspectiveResource *> *resources = [NSMutableArray new];
  for (NSString *path in filePaths) {
    DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:[NSURL fileURLWithPath:path]
                                                                liveResource:live];
    if (!resource) {
      continue;
    }
    [resources addObject:resource];
  }
  auto __weak weakSelf = self;
  [self _resolveProspectiveResources:resources
                          completion:^(NSArray<DEResourceInfo *> *resourceInfo,
                                       NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                       NSArray<DEProspectiveResource *> *failed) {
                            auto strongSelf = weakSelf;
                            if (!strongSelf) {
                              return;
                            }
                            DEInsertionModel *root = [strongSelf currentContainerInsertionModel];
                            for (DEResourceInfo *info in resourceInfo) {
                              if (info.type == DEResourceTypeScript) {
                                NSString *error;
                                root = [root
                                  addResourceAsJavascriptPatchWithResourceInfo:info
                                                                         value:valuesByOpaque[@(info.opaque)]
                                                                      position:graphPoint
                                                                  patchLibrary:strongSelf->_modelController.patchLibrary
                                                                    mainLookup:strongSelf->_modelController.mainLookup
                                                                resourceSource:source
                                                                         error:&error];
                                if (error.length > 0) {
                                  [strongSelf showJavascriptAlertWithError:error info:info];
                                  return;
                                }
                              } else {
                                root = [root
                                  addResourceAsConstantPatchWithResourceInfo:info
                                                                       value:valuesByOpaque[@(info.opaque)]
                                                               graphPosition:graphPoint
                                                                patchLibrary:strongSelf->_modelController.patchLibrary
                                                                  mainLookup:strongSelf->_modelController.mainLookup];
                              }
                            }
                            [strongSelf.editor insertInsertionModel:root];
                          }];
}

- (void)showJavascriptAlertWithError:(NSString *)error info:(DEResourceInfo *)info
{
  NSAlert *alert = [NSAlert new];
  alert.messageText = [NSString stringWithFormat:@"The file \"%@\" could not be opened", info.name];
  NSFont *font = [NSFont userFixedPitchFontOfSize:[NSFont labelFontSize]];
  NSAttributedString *str = [[NSAttributedString alloc] initWithString:error attributes:@{NSFontAttributeName : font}];
  NSRect rect = [str boundingRectWithSize:NSMakeSize(600, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin];
  rect.size.width = ceil(rect.size.width);
  rect.size.height = ceil(rect.size.height);
  NSTextView *text = [[NSTextView alloc] initWithFrame:rect];
  text.translatesAutoresizingMaskIntoConstraints = YES;
  text.textStorage.attributedString = str;
  text.textContainer.lineFragmentPadding = 0;
  text.editable = NO;
  text.drawsBackground = NO;
  alert.accessoryView = text;
  alert.alertStyle = NSAlertStyleCritical;
  [alert runModal];
}

- (void)addResourcesFromFiles:(DETypeToFilePathsMap *)filePathsForTypes asLoopPatchAtGraphPoint:(CGPoint)graphPoint
{
  NSMutableArray *newPatches = [NSMutableArray new];
  __block DEInsertionModel *root = [self currentContainerInsertionModel];

  for (NSString *typeString in filePathsForTypes) {
    NSMutableArray *resources = [NSMutableArray new];
    NSArray *filePaths = [filePathsForTypes objectForKey:typeString];
    DEValueType type = DEValueTypeFromString(typeString);

    for (NSString *path in filePaths) {
      DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:[NSURL fileURLWithPath:path]
                                                                  liveResource:NO];
      if (!resource) {
        continue;
      }
      [resources addObject:resource];
    }

    [self _resolveProspectiveResources:resources
                            completion:^(NSArray<DEResourceInfo *> *resourceInfo,
                                         NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                         NSArray<DEProspectiveResource *> *failed) {
                              // Make sure we order the values in the order we processed them (to match the order on disk)
                              NSArray *orderedValues = [resourceInfo map:^id(DEResourceInfo *obj) {
                                return valuesByOpaque[@(obj.opaque)];
                              }];

                              DEPatchModel *outPatch = nil;
                              root = [root addResourcesAsLoop:resourceInfo
                                                       values:orderedValues
                                                         type:type
                                                graphPosition:graphPoint
                                                 patchLibrary:self->_modelController.patchLibrary
                                                   mainLookup:self->_modelController.mainLookup
                                                     outPatch:&outPatch];

                              if (outPatch) {
                                [newPatches insertObject:outPatch atIndex:0];
                              }

                              if (filePathsForTypes.allKeys.count == newPatches.count) {
                                [self.editor insertInsertionModel:root];
                              }
                            }];
  }
}

- (void)_resolveProspectiveResources:(NSArray<DEProspectiveResource *> *)resources
                          completion:(void (^)(NSArray<DEResourceInfo *> *processedResources,
                                               NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                               NSArray<DEProspectiveResource *> *failures))completion
{
  if (resources.count == 0) {
    if (completion) {
      completion(nil, nil, nil);
    }
    return;
  }

  auto __weak weakSelf = self;
  [_modelController.resourceManager resolveProspectiveResources:resources
                                                     completion:^(NSArray<DEResourceInfo *> *processedResources,
                                                                  NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                                                  NSArray<DEProspectiveResource *> *failures) {
                                                       auto strongSelf = weakSelf;
                                                       if (!strongSelf) {
                                                         if (completion) {
                                                           completion(nil, nil, nil);
                                                         }
                                                         return;
                                                       }

                                                       for (DEResourceInfo *info in processedResources) {
                                                         [strongSelf trackInsertionOfResource:info];
                                                       }

                                                       dispatch_async(dispatch_get_main_queue(), ^{
                                                         if (completion) {
                                                           completion(processedResources, valuesByOpaque, failures);
                                                         }
                                                       });
                                                     }];
}

- (void)resolveProspectiveResource:(DEProspectiveResource *)resource
                        completion:(void (^)(DEResourceInfo *info, DEValue *value))completion
{
  [self _resolveProspectiveResources:@[ resource ]
                          completion:^(NSArray<DEResourceInfo *> *processedResources,
                                       NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                       NSArray<DEProspectiveResource *> *failures) {
                            DEResourceInfo *info = processedResources.firstObject;
                            completion(info, valuesByOpaque[@(info.opaque)]);
                          }];
}

#pragma mark - Updating Resources

- (void)updateResource:(DEProspectiveResource *)resource ports:(NSArray<NSNumber *> *)portIdentifiers
{
  if (!resource) {
    return;
  }

  __weak __typeof__(self) weakSelf = self;
  [self _resolveProspectiveResources:@[ resource ]
                          completion:^(NSArray<DEResourceInfo *> *processedResources,
                                       NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                       NSArray<DEProspectiveResource *> *failures) {
                            [self->_modelController.resourceManager
                              uploadResourcesToEngine:processedResources
                                           completion:^(NSArray<DEResourceInfo *> *completedResources) {
                                             // Actually update our port value once the resource has been updated (needs to be on main queue)
                                             dispatch_async(dispatch_get_main_queue(), ^{
                                               if (auto strongSelf = weakSelf) {
                                                 BOOL shouldReloadInspectorController = NO;
                                                 DEResourceInfo *info = completedResources.firstObject;

                                                 // Enumerate all our patch/port pairs and apply this resource
                                                 for (NSNumber *portId : portIdentifiers) {
                                                   DEValue *newValue = valuesByOpaque[@(info.opaque)];
                                                   [strongSelf->_portValuesManager writeValue:newValue
                                                                                      forPort:portId.deIdentifierValue];
                                                   // TODO: If there are multiple resources it would be good to group them into one undo using transaction API
                                                   [strongSelf.editor
                                                       .undoManager registerCoalescedUndoWhenSomethingNewChanges];
                                                 }

                                                 if (shouldReloadInspectorController) {
                                                   // TODO: reload inspector controller to reflect added inputs
                                                   // This didn't work [strongSelf.layerHierarchyController->_inspectorViewController reloadData];
                                                   // Neighter did this [strongSelf.layerListController->_inspectorViewController reloadData];
                                                 }
                                               }
                                             });
                                           }];
                          }];
}

- (void)updateResourceWithData:(NSData *)data
                          type:(NSString *)type
                      fileName:(NSString *)fileName
                         ports:(NSArray<NSNumber *> *)portIdentifiers
            sourceResourceInfo:(nullable DEResourceInfo *)sourceResourceInfo
{
  // If a sourceResourceInfo is provided, reload from the resourceManager to confirm that
  // it exists in this document. Otherwise, we will need to use the raw data.
  if (sourceResourceInfo) {
    sourceResourceInfo = [_modelController.resourceManager resourceInfoForOpaque:sourceResourceInfo.opaque];
  }

  if (DEValue *resourceValue = sourceResourceInfo.value) {
    // We have a sourceResourceInfo and can get a value from it, so just set the reference
    // on all the ports, so we reuse the existing resource.
    for (NSNumber *portIDNumber : portIdentifiers) {
      [self setValue:resourceValue forPort:portIDNumber.deIdentifierValue];
    }
  } else {
    // Resource not found, may be from another document or not provided, use raw data.
    const CGFloat originScale = [self assumedOriginScaleForImagePasting];
    DEProspectiveResource *resource = [DEProspectiveResource imageResourceWithData:data
                                                                          fileName:fileName
                                                                       originScale:originScale];
    [self updateResource:resource ports:portIdentifiers];
  }
}

- (void)updateResourceBySelectingMediaOfType:(DEResourceType)type ports:(NSArray<NSNumber *> *)portIdentifiers
{
  [self showMediaPickerForType:type
                        window:self.window
                    completion:^(NSURL *pickedURL) {
                      if (!pickedURL) {
                        return; // User cancelled
                      }
                      DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:pickedURL
                                                                                  liveResource:NO];
                      [self updateResource:resource ports:portIdentifiers];
                    }];
}

#pragma mark - Asset Manager
- (void)trackOpenedAssetManagerFromSource:(id)sender
{
  NSNumber *total_asset_size = @(_assetManagerHUDController.assetsTotalSize);
  if ([sender isKindOfClass:[NSButton class]]) {
    [[DEAnalytics sharedAnalytics]
      trackEventWithName:DEAnalyticsEvent.OpenedAssetManager
                userInfo:@{
                  @"extra_data_fields" :
                    @ {@"asset_manager_source" : @"Toolbar Button", @"starting_file_size" : total_asset_size}
                }];
    [[DEFalcoAnalytics sharedAnalytics] logOpenedAssetManager:@"Toolbar Button" startingFileSize:total_asset_size];
  } else if ([sender isKindOfClass:[NSMenuItem class]]) {
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.OpenedAssetManager
                                             userInfo:@{
                                               @"extra_data_fields" : @ {
                                                 @"asset_manager_source" : @"Window Menu Item or Shortcut",
                                                 @"starting_file_size" : total_asset_size
                                               }
                                             }];
    [[DEFalcoAnalytics sharedAnalytics] logOpenedAssetManager:@"Window Menu Item or Shortcut"
                                             startingFileSize:total_asset_size];
  }
}

- (void)presentAssetManager
{
  const NSUInteger assetManagerIndex = [_HUDSurfaces indexOfObject:_assetManagerHUDController];
  if (assetManagerIndex == NSNotFound) {
    DECReportMustFix(@"Failed to find assetManagerHUDController in HUD Surfaces");
    return;
  }
  [_bottomHUDContainerViewController showSurfaceAtIndex:assetManagerIndex];
}

- (IBAction)showAssetManager:(id)sender
{
  [self trackOpenedAssetManagerFromSource:sender];
  [self presentAssetManager];
}

- (void)pickAssetOfType:(DEResourceType)type
             fromWindow:(NSWindow *)window
             completion:(void (^)(NSURL *_Nullable))completion
{
  [self showMediaPickerForType:type
                        window:window
                    completion:^(NSURL *pickedURL) {
                      completion(pickedURL);
                    }];
}

- (void)updatePatchName:(NSString *)newName forPatchWithIdentifier:(DEIdentifier)patchIdentifier
{
  DEInsertionModel *model = self.currentContainerInsertionModel;
  model = [model setName:newName forPatch:patchIdentifier];
  [_editor insertInsertionModel:model];
}

#pragma mark - Helper Functions

- (void)ensureEditorWindowIsKey
{
  if (!([NSApp keyWindow] == _patchEditorController.view.window || _layerPickerController.isKeyWindow)) {
    [_patchEditorController.view.window becomeKeyWindow];
  }
}

- (nullable NSWindow *)mainEditorWindow
{
  return self.view.window;
}

#pragma mark - Document Info

- (void)showDocumentInfo:(id)sender
{
  DEDocumentInfoViewController *controller = [[DEDocumentInfoViewController alloc] initWithDocument:_document];
  [self presentViewControllerAsSheet:controller];
}

- (NSArray<NSString *> *)tagsForSharing
{
  // We consider a prototype "made with canvas" if we have 2 or more states.
  const BOOL canvasEnabled = self.modelController.composition.canvasStates.count >= 2;
  return DETagsForSharing(canvasEnabled, _baseDevice.platform, _baseDevice.key);
}

/// Called to get a zipped copy of the current document.
- (void)zipDocumentWithCallback:(void (^)(NSURL *zipURL, NSError *zipError))callback
{
  [self.document zipDocumentWithCallback:callback];
}

#pragma mark - DEExternalMediaCoordinator

- (void)showMediaPickerForType:(DEResourceType)type window:(NSWindow *)window completion:(void (^)(NSURL *))completion
{
  NSOpenPanel *openPanel = [NSOpenPanel openPanel];
  openPanel.canChooseFiles = YES;

  if (type == DEResourceTypeImage) {
    openPanel.allowedFileTypes = [DPlatformFileTypes imageTypes];
  } else if (type == DEResourceTypeVideo) {
    openPanel.allowedFileTypes = [DPlatformFileTypes videoTypes];
  } else if (type == DEResourceTypeSound) {
    openPanel.allowedFileTypes = [DPlatformFileTypes audioTypes];
  } else if (type == DEResourceTypeModel3D) {
    openPanel.allowedFileTypes = [DPlatformFileTypes modelTypes];
  } else if (type == DEResourceTypeDataFile) {
    openPanel.allowedFileTypes = [DPlatformFileTypes dataTypes];
  } else if (type == DEResourceTypeScript) {
    openPanel.allowedFileTypes = [DPlatformFileTypes scriptTypes];
  } else if (type == DEResourceTypeKeyframes) {
    openPanel.allowedFileTypes = [DPlatformFileTypes keyframesTypes];
  } else if (type == DEResourceTypeLottieAnimation) {
    openPanel.allowedFileTypes = [DPlatformFileTypes lottieTypes];
  } else {
    DEReportMustFix(@"invalid media type");
    return;
  }

  /*
   Presenting modal inside a transient popover causes some undefined behaviour when the editor is in
   fullscreen. The popover will be stuck on screen and not dismissable, when you present a modal on the
   popover window and dismiss the modal. So in order to work around presenting something above the transient popover
   we change behaviour of the popover to application defined when we present the modal, so it doesn't get automatically
   dismissed. Then revert the behaviour after dismissal of the modal and the popover functions the same as before.
   */
  NSPopover *patchInfoPopover = _patchInfoPopover;
  BOOL patchInfoPopoverShown = patchInfoPopover.isShown;
  NSPopoverBehavior behavior = patchInfoPopover.behavior;

  if (patchInfoPopoverShown && behavior != NSPopoverBehaviorApplicationDefined) {
    patchInfoPopover.behavior = NSPopoverBehaviorApplicationDefined;
  }

  [openPanel beginSheetModalForWindow:window
                    completionHandler:^(NSInteger result) {
                      if (patchInfoPopoverShown) {
                        patchInfoPopover.behavior = behavior;
                      }
                      if (completion) {
                        if (result == NSModalResponseOK) {
                          completion(openPanel.URL);
                        } else {
                          completion(nil);
                        }
                      }
                    }];
}

- (NSArray *)validPastedDataContentTypes
{
  return DEPasteImageInfo.validContentTypes;
}

- (CGFloat)assumedOriginScaleForImagePasting
{
  if (!DEPreferences.assumedOriginScaleForImagePasting) {
    // If the value is zero, then it is assumed to be the device scale.
    return _device.screenScale;
  } else {
    // Non-zero values should just be converted to their float equivalent.
    return static_cast<CGFloat>(DEPreferences.assumedOriginScaleForImagePasting);
  }
}

#pragma mark - DEUndoManagerObserver

- (void)_updateSelectionAfterUndo
{
  // Undo and Redo can potentially delete some patches. So we need to update the current selection to reflect those changes.

  // Only update the selection for canvas states.
  if (!DEEditorFocusIsCanvasState(self.focus)) {
    return;
  }

  NSArray<NSNumber *> *deletedPatches = [self.focus.selectedPatches filter:^BOOL(NSNumber *selectedPatchId) {
    // We want to find all selected patches which don't exist anymore
    if ([self.currentContainer findPatchWithIdentifier:selectedPatchId.deIdentifierValue] == nil) {
      // This was deleted, so we keep it in the list of deleted patches
      return YES;
    }
    return NO;
  }];

  if (deletedPatches.count) {
    self.focus = [self.focus findFocusAfterDeletingPatches:deletedPatches inCurrentContainer:self.currentContainer];
  }
}

- (void)_logUndoRedoAnalyticsForDiff:(DECompositionDiff *)diff
{
  for (NSNumber *const container in diff.changedContainers) {
    DEContainerDiff *const containerDiff = [diff diffForChangedContainer:container.deIdentifierValue];
    if (!containerDiff.didAnythingChange) {
      continue;
    }
    DEPatchGraphDiff *const patchDiff = containerDiff.patchGraphDiff;
    // Log insertions
    for (DEPatchInstance *const inserted in patchDiff.insertedPatchInstances) {
      DEPatchLibraryMain *const main = [_modelController.patchLibrary defaultMainForPrototype:inserted.prototype];
      [self trackInsertionEventForPatch:inserted
                           patchLibrary:main
                                 source:DEPatchInsertionSourceUndoRedo
                        extraDataFields:@{}];
    }
    if (patchDiff.deletedPatchInstances.count > 0) {
      [self trackDeletionEventForPatches:patchDiff.deletedPatchInstances.allObjects
                                 inPatch:containerDiff.updatedContainer
                           bindingsState:self.bindingsState
                                  source:DEPatchDeletionSourceUndoRedo];
    }
  }
}

- (void)undoManagerWillUndo:(DEUndoManager *)undoManager
{
  _isAboutToPerformUndoRedoOperation = YES;
  [_patchUpgradeReviewViewController dismissEditorStatus];
  [self dismissPatchInfoPopover];

  [[DEFalcoAnalytics sharedAnalytics] logDocumentUndo:self.documentIdentifier
                                  previousPrototypeId:self.previousDocumentIdentifier
                                       pixelcloudCode:self.pixelcloudShortCode];

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller undoManagerWillUndo:undoManager];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)undoManagerDidUndo:(DEUndoManager *)undoManager
{
  _isAboutToPerformUndoRedoOperation = NO;
  [self _updateSelectionAfterUndo];

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller undoManagerDidUndo:undoManager];
    }
       withContext:NSStringFromSelector(_cmd)];

  [_patchUpgradeReviewViewController dismissEditorStatus];
}

- (void)undoManagerWillRedo:(DEUndoManager *)undoManager
{
  _isAboutToPerformUndoRedoOperation = YES;
  [self dismissPatchInfoPopover];

  [[DEFalcoAnalytics sharedAnalytics] logDocumentRedo:self.documentIdentifier
                                  previousPrototypeId:self.previousDocumentIdentifier
                                       pixelcloudCode:self.pixelcloudShortCode];

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller undoManagerWillRedo:undoManager];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)undoManagerDidRedo:(DEUndoManager *)undoManager
{
  _isAboutToPerformUndoRedoOperation = NO;

  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      [controller undoManagerDidRedo:undoManager];
    }
       withContext:NSStringFromSelector(_cmd)];
}

- (void)undoManagerWillRegisterUndo:(DEUndoManager *)undoManager undoDescription:(NSString *)undoDescription
{
}

- (void)undoManager:(DEUndoManager *)undoManager didBeginUndoGroupWithIdentifier:(nonnull NSString *)identifier
{
}

- (void)undoManager:(DEUndoManager *)undoManager didEndUndoGroupWithIdentifier:(nonnull NSString *)identifier
{
}

- (void)undoManager:(DEUndoManager *)undoManager didBeginCoalescingChanges:(DECoalescedUndoInfo *)undoInfo
{
  if (!undoManager.isUndoing && !undoManager.isRedoing) {
    // Register it as a change immediately, so that even coalesced changes mark the document as dirty
    [_document updateChangeCount:NSChangeDone];
  }
}

- (void)undoManager:(DEUndoManager *)undoManager
  willRegisterCoalescedChangesWhenSomethingNewChanges:(DECoalescedUndoInfo *)undoInfo
{
}

#pragma mark - Image Export

- (DRImage *)imageFromLayer:(DEIdentifier)layer scale:(CGFloat)scale canvasStateID:(DEIdentifier)canvasStateID
{
  return [_canvasController imageFromLayer:layer scale:scale canvasStateID:canvasStateID];
}

#pragma mark - Patch Layout

- (IBAction)cleanUpPatchGraph:(id)sender
{
  DEPatchEditorView *patchEditorView = self.patchEditorController.patchEditorView;
  NSMutableArray<NSNumber *> *patchesInCurrentContainer = [NSMutableArray new];
  for (DEPatchInstance *subPatch in self.currentContainer.patchGraph.patches) {
    [patchesInCurrentContainer addObject:@(subPatch.identifier)];
  }
  [patchEditorView autoLayoutPatches:[patchesInCurrentContainer copy]];
}

#pragma mark - Patch Library

- (BOOL)canInsertLayersInCurrentContainer
{
  return [self canInsertLayersInPatch:self.currentContainer] && !_editor.isReferenceLayerInsideASublayerContainer;
}

- (BOOL)currentContainerIsRoot
{
  return self.currentContainer.isRoot;
}

- (BOOL)canUnlinkPatch:(DEPatchInstance *)patch
{
  return [self.modelController.patchLibrary canUnlinkPatch:patch];
}

- (BOOL)canRelinkPatch:(DEPatchInstance *)patch
{
  NSString *unlinkedFrom = patch.editorData.unlinkedPrototype;
  BOOL isUnlinkedFromADocumentComponent =
    ([patch isUnlinkedFromLibrary] && [_modelController.composition hasDocumentComponentWithPrototype:unlinkedFrom]);
  // if we have a the new main in cachedExternalCompomnents we would relink to that one
  BOOL isUnlinkedFromExternalComponent = unlinkedFrom.length > 0 &&
    ([_modelController.composition externalComponentWithPrototype:unlinkedFrom] != nil
     // but if we don't have it, we'd relink to the one in the library if present
     || [self.modelController.patchLibrary defaultMainForPrototype:unlinkedFrom] != nil);
  return isUnlinkedFromADocumentComponent || isUnlinkedFromExternalComponent;
}

- (BOOL)canAddComponentToLibrary:(NSString *)componentPrototype
{
  // You can only add document components to your patch library.
  return [_modelController.composition hasDocumentComponentWithPrototype:componentPrototype];
}

- (BOOL)canAddComponentToLibrary
{
  if (self.focus.selectedPatches.count > 1) {
    return NO;
  }

  NSString *componentPrototype = [self _prototypeOfSelectedComponentMainOrInstance];
  if (!componentPrototype) {
    return NO;
  }

  return [self canAddComponentToLibrary:componentPrototype];
}

- (NSString *)titleForAddComponentToLibrary:(DEPatchInstance *)patch
{
  if ([self.modelController.patchLibrary prototypeIsPartOfUserLibrary:patch.prototype]) {
    return NSLocalizedString(@"Replace in User Library\u2026", nil);
  } else {
    return NSLocalizedString(@"Add to User Library\u2026", nil);
  }
}

- (NSString *)titleForAddComponentContainerToLibrary:(DEComponent *)patch
{
  if ([self.modelController.patchLibrary prototypeIsPartOfUserLibrary:patch.prototype]) {
    return NSLocalizedString(@"Replace in User Library\u2026", nil);
  } else {
    return NSLocalizedString(@"Add to User Library\u2026", nil);
  }
}

- (NSString *)titleForUnlinkComponent:(DEPatchInstance *)patch
{
  if (patch.isLocalComponent) {
    return NSLocalizedString(@"Unlink Component", nil);
  } else {
    return NSLocalizedString(@"Unlink Component from Library", nil);
  }
}

- (NSString *)titleForRelinkComponent:(DEPatchInstance *)patch
{
  if (patch.isLocalComponent) {
    return NSLocalizedString(@"Relink Component", nil);
  } else {
    return NSLocalizedString(@"Relink Component from Library", nil);
  }
}

- (void)addComponentToLibrary:(NSString *)componentPrototype
{
  // If there is only one instance of this component in the composition, we show one message. If there
  // are multiple instances, then we show another. Continue do to this for now.
  NSUInteger compositionInstanceCount =
    [_modelController.composition.root findAllInstancesOfPrototypeInGraph:componentPrototype].count;
  if (compositionInstanceCount < 2) {
    // If we did not find multiple in the root, then we have to look through the document
    // components until we find multiple or have looked through them all.
    for (DEComponent *const component in _modelController.composition.documentComponents) {
      // Add instances in this component to the composition instance count.
      compositionInstanceCount += [component findAllInstancesOfPrototypeInGraph:componentPrototype].count;
      // The above check will return the component itself, so subtract ourselves as we are
      // a main and not an instance.
      if ([component.prototype isEqualToString:componentPrototype]) {
        compositionInstanceCount--;
      }
      // If we have already know we have multiple, then we are done and can stop looking.
      if (compositionInstanceCount > 1) {
        break;
      }
    }
  }

  if (compositionInstanceCount > 1) {
    // Multiple instances, so warn that all will be replaced.
    [self _promptUserWarningForAddingLocalComponentToUserLibrary:componentPrototype];
  } else {
    // Only one instance, so just add it to the patch library.
    [self _addPatchToLibrary:componentPrototype askingForSaveLocation:NO];
  }
}

- (void)_promptUserWarningForAddingLocalComponentToUserLibrary:(NSString *)componentPrototype
{
  NSString *patchName = [self.modelController.composition documentComponentWithPrototype:componentPrototype].name;

  NSString *titleText;
  NSString *informativeText;
  NSString *confirmText;
  if ([self.modelController.patchLibrary prototypeIsPartOfUserLibrary:componentPrototype]) {
    titleText = NSLocalizedString(@"Replace in User Library?", @"Replace User Library Warning Title");
    NSString *infoFormat =
      NSLocalizedString(@"Replacing \"%@\" in the User Library will update all linked instances in this document. "
                        @"Are you sure you want to replace it?",
                        @"Replace User Library Warning Text Format");
    informativeText = [NSString stringWithFormat:infoFormat, patchName];
    confirmText = NSLocalizedString(@"Replace", @"Replace");
  } else {
    titleText = NSLocalizedString(@"Add to User Library?", @"Add User Library Warning");
    NSString *infoFormat =
      NSLocalizedString(@"Adding \"%@\" to the library will update all linked instances in this document. "
                        @"Are you sure you want to add it?",
                        @"Adding User Library Warning Text Format");
    informativeText = [NSString stringWithFormat:infoFormat, patchName];
    confirmText = NSLocalizedString(@"Add", @"Add");
  }

  auto __weak weakSelf = self;

  [self showModalWithTitle:titleText
    message:informativeText
    firstButtonTitle:confirmText
    secondButtonTitle:NSLocalizedString(@"Cancel", @"Cancel button title")
    thirdButtonTitle:nil
    suppressionMessage:NSLocalizedString(@"Don't show again", @"Supression checkbox text")
    readPreferenceBlock:^BOOL {
      return DEPreferences.suppressAddToUserLibraryWarning;
    }
    writePreferenceBlock:^(BOOL suppress) {
      [DEPreferences setSuppressAddToUserLibraryWarning:suppress];
    }
    completionHandler:^(NSModalResponse modalResponse) {
      switch (modalResponse) {
        case NSAlertFirstButtonReturn:
          [weakSelf _addPatchToLibrary:componentPrototype askingForSaveLocation:NO];
          break;
        default:
          break;
      }
    }];
}

- (void)addSelectedComponentToLibrary:(id)sender
{
  NSString *selectedComponentPrototype = [self _prototypeOfSelectedComponentMainOrInstance];
  if (!selectedComponentPrototype) {
    return;
  }

  [self addComponentToLibrary:selectedComponentPrototype];
}

- (void)_addPatchToLibrary:(NSString *)prototype askingForSaveLocation:(BOOL)askForSaveLocation
{
  DEComponentAndValues *mainComponent = [self.modelController documentComponentAndValuesForPrototype:prototype];
  if (mainComponent) {
    NSDictionary<NSString *, DEComponentAndValues *> *localDependencies = @{};
    NSDictionary<NSString *, DEExternalComponent *> *externalDependencies = @{};

    NSDictionary<NSString *, DEComponent *> *localDepsWithoutValues = @{};
    [self.modelController.composition
      collectDirectAndTransitiveDependenciesOfComponentWithPrototype:prototype
                                                   localDependencies:&localDepsWithoutValues
                                                externalDependencies:&externalDependencies];

    // now we need to add values and resources to the local deps
    localDependencies = [localDepsWithoutValues
      mapObjects:^DEComponentAndValues *(__unused NSString *key, DEComponent *component, __unused BOOL *stop) {
        return [self.modelController documentComponentAndValuesForPrototype:component.prototype];
      }];

    NSString *oldPrototype = mainComponent.component.prototype;
    // Export to user library folder
    auto __weak weakSelf = self;
    _patchExporter = [DEPatchExporter new];
    [_patchExporter exportMainComponent:mainComponent
                        asPreferredType:DOrigamiDocumentType
                      localDependencies:localDependencies
                   externalDependencies:externalDependencies
                          patchExported:^(DEExternalComponent *exportedModel, DDocument *document, NSError *error) {
                            [weakSelf _handleExportedMainComponent:exportedModel
                                                      oldPrototype:oldPrototype
                                                          document:document
                                           askingForSavingLocation:askForSaveLocation
                                                             error:error];
                          }];
  }
}

- (void)_handleExportedMainComponent:(DEExternalComponent *)exportedModel
                        oldPrototype:(NSString *)oldPrototype
                            document:(DDocument *)document
             askingForSavingLocation:(BOOL)askForSaveLocation
                               error:(NSError *)error
{
  if (!document && error) {
    auto __weak weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      [weakSelf presentError:error];
    });
    return;
  }

  void (^savePatch)(NSURL *) = ^(NSURL *toURL) {
    NSError *writeError;
    [document writeToURL:toURL error:&writeError];
    dispatch_async(dispatch_get_main_queue(), ^{
      [self _finishMainThreadSavePatch:exportedModel
                          oldPrototype:oldPrototype
                               saveURL:toURL
                       inUserDirectory:!askForSaveLocation
                                 error:writeError];
    });
  };

  if (askForSaveLocation) {
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedFileTypes = @[ DPatchExtension ];
    [panel beginSheetModalForWindow:self.window
                  completionHandler:^(NSInteger result) {
                    if (result == NSModalResponseOK) {
                      savePatch(panel.URL);
                    }
                  }];
  } else {
    NSURL *urlInUserLibrary = [[[DESharedPatchLibrary sharedLibrary] userSource].baseURL
      URLByAppendingPathComponent:document.preferredFilename];
    savePatch(urlInUserLibrary);
  }
}

- (void)_finishMainThreadSavePatch:(DEExternalComponent *)exportedModel
                      oldPrototype:(NSString *)oldPrototype
                           saveURL:(NSURL *)url
                   inUserDirectory:(BOOL)inUserDirectory
                             error:(NSError *)error
{
  if (error) {
    [self presentError:error];
    return;
  }

  [self trackAddPatchToLibrary:exportedModel.component];

  if (inUserDirectory) {
    // Reload the patch from disk - this is slower but we do this so that our resource paths are pointing
    // to a valid location, otherwise they could be coming from another documents cache which is volatile.
    auto __weak weakSelf = self;
    DEPatchLibrarySource *source = [[DESharedPatchLibrary sharedLibrary] userSource];
    _patchLoader = [DEPatchLoader new];
    [_patchLoader
      deserializeLibraryPatch:url
                   fromSource:source
                   completion:^(
                     NSArray<DEPatchLibraryMain *> *libraryMains, DEFileMetadata *metadata, NSError *registerError) {
                     dispatch_async(dispatch_get_main_queue(), ^{
                       if (__strong auto strongSelf = weakSelf) {
                         if (registerError) {
                           [weakSelf presentError:registerError];
                         } else {
                           auto libraryMain = [libraryMains
                             de_firstObjectPassingTest:^BOOL(DEPatchLibraryMain *obj, NSUInteger idx, BOOL *stop) {
                               return [obj.main.prototype isEqualToString:exportedModel.prototype];
                             }];
                           DECReportMustFixIfNil(libraryMain, @"model should not be nil here");
                           if (libraryMain) {
                             DEPatchLibraryMain *main = [weakSelf.modelController.patchLibrary
                               registerLibraryMainAndOverrideInstanceValues:libraryMain
                                                                     system:nil
                                                                     source:source];
                             [weakSelf.modelController
                               deleteMainComponentByReplacingInstancesWithNewComponent:main.externalComponent
                                                                 mainComponentToDelete:oldPrototype];
                           }
                         }
                       }
                     });
                   }];

    DCLogDebug(@"Saved patch %@ to shared patch library", exportedModel.component.name);
  } else {
    DCLogDebug(@"Saved patch %@ to other library", exportedModel.component.name);
    DEPatchLibraryMain *libraryMain =
      [[DEPatchLibraryMain alloc] initWithSystemComponent:exportedModel
                                               fromSource:[[DESharedPatchLibrary sharedLibrary] userSource]];
    [self.modelController.patchLibrary registerLibraryMain:libraryMain system:nil];
    [self.modelController deleteMainComponentByReplacingInstancesWithNewComponent:libraryMain.externalComponent
                                                            mainComponentToDelete:oldPrototype];
  }
}

- (void)addComponentToOtherLibrary:(NSString *)componentPrototype
{
  [self _addPatchToLibrary:componentPrototype askingForSaveLocation:YES];
}

- (void)addToOtherLibrary:(id)sender
{
  NSString *selectedComponentPrototype = [self _prototypeOfSelectedComponentMainOrInstance];
  if (!selectedComponentPrototype) {
    return;
  }
  [self _addPatchToLibrary:selectedComponentPrototype askingForSaveLocation:YES];
}

- (void)showPatchLibraryFolder:(id)sender
{
  DEReportMustFixIfNotMainThread();

  NSURL *url = [[DESharedPatchLibrary sharedLibrary] userSource].baseURL;
  if (url) {
    [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.PatchFolderOpened];
    [[DEFalcoAnalytics sharedAnalytics] logPatchFolderOpened];
    [NSWorkspace.sharedWorkspace openURL:url];
  }
}

#pragma mark - Pause

- (void)setEditorWindowIsVisible:(BOOL)editorWindowIsVisible
{
  DSetterReturnIfSameValue(_editorWindowIsVisible, editorWindowIsVisible);
  _editorWindowIsVisible = editorWindowIsVisible;
  [self _endAgentPauseIfVisible:editorWindowIsVisible];
  [self updatePausedState];
}

- (void)setViewerIsVisible:(BOOL)viewerIsVisible
{
  DSetterReturnIfSameValue(_viewerIsVisible, viewerIsVisible);
  _viewerIsVisible = viewerIsVisible;
  [self _endAgentPauseIfVisible:viewerIsVisible];
  [self updatePausedState];
}

// The user returning to the document resumes a prototype an agent paused, since nothing else in the window resumes it.
- (void)_endAgentPauseIfVisible:(BOOL)visible
{
  if (visible && _prototypePauseOverride == DEPrototypePauseOverridePaused) {
    _prototypePauseOverride = DEPrototypePauseOverrideNone;
  }
}

- (void)updatePausedState
{
  [self _updatePausedStateWithCompletion:nil];
}

- (void)_updatePausedStateWithCompletion:(nullable dispatch_block_t)completion
{
  // Can pause if recording or auto pausing preference enabled, unless an agent overrides it.
  const BOOL canPause =
    _prototypePauseOverride == DEPrototypePauseOverrideNone && (self.isRecording || DEPreferences.autoPausing);
  const BOOL agentPaused = _prototypePauseOverride == DEPrototypePauseOverridePaused;

  BOOL shouldPauseCanvas = agentPaused || (canPause && !self.editorWindowIsVisible);
  BOOL shouldPauseViewer = agentPaused || (canPause && !self.viewerIsVisible);
  _editor.valueObservingPaused = shouldPauseCanvas;
  _canvasController.paused = shouldPauseCanvas;
  _floatingViewerController.viewerController.paused = shouldPauseViewer;

  [_engineBridge setPaused:(shouldPauseCanvas && shouldPauseViewer)
                completion:^(const diamond::engine::WireEditorResponse &) {
                  if (completion) {
                    dispatch_async(dispatch_get_main_queue(), completion);
                  }
                }];
}

- (BOOL)viewerPaused
{
  return _floatingViewerController.viewerController.paused;
}

- (DEPrototypePauseOverride)prototypePauseOverride
{
  return _prototypePauseOverride;
}

- (void)overridePrototypePausing:(DEPrototypePauseOverride)pauseOverride completion:(dispatch_block_t)completion
{
  _prototypePauseOverride = pauseOverride;
  [self _updatePausedStateWithCompletion:completion];
}

#pragma mark - Device + Device Observation

- (void)updateViewerScreenSize:(CGSize)viewerScreenSize
{
  if (CGSizeEqualToSize(_viewerScreenSize, viewerScreenSize)) {
    return;
  }
  _viewerScreenSize = viewerScreenSize;
  [self _updateDeviceFromBase];
}

- (void)updateViewerDeviceOrientation:(NSNumber *)viewerDeviceOrientation
{
  diamond::engine::DeviceOrientation deviceOrientation =
    (diamond::engine::DeviceOrientation)[viewerDeviceOrientation longLongValue];

  DSetterReturnIfSameValue(_viewerDeviceOrientation, deviceOrientation);
  _viewerDeviceOrientation = deviceOrientation;
  [self _updateDeviceFromBase];
}

- (void)updateViewerInterfaceOrientation:(NSNumber *)viewerInterfaceOrientation
{
  diamond::engine::InterfaceOrientation interfaceOrientation =
    (diamond::engine::InterfaceOrientation)[viewerInterfaceOrientation longLongValue];

  DSetterReturnIfSameValue(_viewerInterfaceOrientation, interfaceOrientation);
  _viewerInterfaceOrientation = interfaceOrientation;
  [self _updateDeviceFromBase];
}

- (void)updateViewerDefaultInterfaceOrientation:(NSNumber *)viewerDefaultInterfaceOrientation
{
  diamond::engine::InterfaceOrientation interfaceOrientation =
    (diamond::engine::InterfaceOrientation)[viewerDefaultInterfaceOrientation longLongValue];

  DSetterReturnIfSameValue(_viewerDefaultInterfaceOrientation, interfaceOrientation);
  _viewerDefaultInterfaceOrientation = interfaceOrientation;
  [self _updateDeviceFromBase];
}

- (void)invalidateFloatingViewerContainerBounds
{
  [_floatingViewerController invalidateFloatingViewerContainerBounds];
}

- (void)_updateDeviceFromBase
{
  // Compute device from base device, updating screen size.
  _device = [_baseDevice withViewerScreenSize:_viewerScreenSize
                            deviceOrientation:_viewerDeviceOrientation
                         interfaceOrientation:_viewerInterfaceOrientation
                  defaultInterfaceOrientation:_viewerDefaultInterfaceOrientation];

  // Propagate updated device
  _modelController.device = _device;

  // Notify about device changes
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      controller.device = self->_device;
      controller.deviceColor = self->_deviceColor;
    }
       withContext:NSStringFromSelector(_cmd)];

  _devicePickerController.device = _baseDevice;
  _devicePickerController.deviceColor = _deviceColor;

  self.layerPickerController.platform = _device.platform;

  [_valueFormatter updateDeviceConstants:_device];
}

- (void)setBaseDevice:(DEDeviceInfo *)device
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_baseDevice, device);

  _baseDevice = device;

  // Update the screen size and default interface orientation based on the new device.
  _viewerScreenSize = device.defaultScreenSize;
  _viewerDefaultInterfaceOrientation = device.defaultInterfaceOrientation;

  [self _updateDeviceFromBase];
}

- (void)setDeviceColor:(NSString *)deviceColor
{
  DSetterReturnIfEqualObjects(_deviceColor, deviceColor);

  _deviceColor = [deviceColor copy];

  [_modelController setDeviceColor:_deviceColor];

  // Notify about device color changes
  [_editorSurfaceDispatcher
    notifySurfaces:^(__kindof DEEditorSurfaceViewController *_Nonnull controller) {
      controller.deviceColor = self->_deviceColor;
    }
       withContext:NSStringFromSelector(_cmd)];

  _devicePickerController.deviceColor = _deviceColor;
}

- (void)_updateDevicePickerData
{
  // Show devices that are available to mirror, or connected but detect that the app is installed
  const auto allDevices = [_remoteViewersManager.allDevices filter:^BOOL(FBAHDevice *obj) {
    return obj.status == FBAHDeviceStatusAvailable;
  }];

  // Update the Origami Live icon
  if (allDevices.count > 0 && _saveToProvider.realDevices.count == 0) {
    [_shareController realDevicesConnected];
  } else if (_saveToProvider.realDevices.count > 0 && allDevices.count == 0) {
    [_shareController realDevicesDisconnected];
  }

  DEDeviceLibrary *const library = [DEDeviceLibrary sharedLibrary];
  _devicePickerController.customDeviceURLs = [NSSet setWithArray:[library.userDevices valueForKey:@"bundleURL"]];
  _devicePickerController.simulatedDevices = library.devices;
  _mirrorToProvider.realDevices = allDevices;
  _mirrorToProvider.ownedDevice =
    [_remoteViewersManager desiredDeviceForViewerOwner:_floatingViewerController.viewerController];
  _saveToProvider.realDevices = allDevices;
  _devicePickerController.device = _baseDevice;
}

- (void)updateCompositionToEnableDeviceRotation
{
  [_patchEditorController updateCompositionToEnableDeviceRotation];
}

- (CGFloat)deviceScreenScale
{
  return self.device.screenScale;
}

- (void)dismissPopovers
{
  DEPatchEditorView *patchEditorView = self.patchEditorController.patchEditorView;
  [patchEditorView closeValueInspector:DEValueInspectorAutomaticCloseByViewer];
}

#pragma mark - DEDeviceLibraryObserver

/// The current device changed in the library. Nothing to undo, but the document stores the device's screen, so it has a
/// change to save.
- (void)_replaceBaseDevice:(DEDeviceInfo *)device
{
  DESelectedDevice *const old = _modelController.composition.root.editorData.selectedDevice;
  self.baseDevice = device;
  if (![_modelController.composition.root.editorData.selectedDevice isEqual:old]) {
    [_document updateChangeCount:NSChangeDone];
  }
}

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary addedDevice:(DEDeviceInfo *)device
{
  [self _updateDevicePickerData];

  // If the new device is our current, then update!
  if ([device.key isEqualToString:_baseDevice.key] && ![deviceLibrary hasDevice:_baseDevice]) {
    [self _replaceBaseDevice:device];
  }
}

- (void)deviceLibrary:(DEDeviceLibrary *)deviceLibrary removedDevice:(DEDeviceInfo *)device
{
  [self _updateDevicePickerData];

  // A custom device we show was deleted: show the default device, or another with its key, as opening the document again
  // would.
  if ([device.key isEqualToString:_baseDevice.key] && ![deviceLibrary hasDevice:_baseDevice]) {
    [self _replaceBaseDevice:[deviceLibrary deviceWithKey:_baseDevice.key] ?: deviceLibrary.defaultDevice];
  }
}

#pragma mark - Remote Viewer Management

- (void)remoteViewersManager:(DERemoteViewersManager *)manager remoteDevicesChanged:(NSArray *)allDevices
{
  DEReportMustFixIfNotMainThread();
  [self _updateDevicePickerData];
}

- (void)remoteViewersManager:(DERemoteViewersManager *)manager didConnectToDevice:(FBAHDevice *)device
{
  [_remoteViewersManager updateDeviceInfo:_baseDevice];
  [self _sendEmbeddedFontsToDevice:device];
}

- (void)_sendEmbeddedFontsToDevice:(FBAHDevice *)device
{
  NSURL *fontsDirectoryURL = _document.fontsDirectoryURL;
  if (fontsDirectoryURL == nil) {
    return;
  }

  NSArray<NSURL *> *fontURLs =
    [[NSFileManager defaultManager] contentsOfDirectoryAtURL:fontsDirectoryURL
                                  includingPropertiesForKeys:nil
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                       error:nil];
  if (fontURLs.count == 0) {
    return;
  }

  // fontFileNamesToEmbed is nil when every file in the folder is embedded; when
  // set it names exactly the fonts that will persist into the bundle, so mirror
  // that same set to the device.
  NSSet<NSString *> *namesToEmbed = _document.fontFileNamesToEmbed;
  if (namesToEmbed != nil) {
    NSMutableArray<NSURL *> *filtered = [NSMutableArray array];
    for (NSURL *fontURL in fontURLs) {
      NSString *const fileName = fontURL.lastPathComponent;
      if (fileName != nil && [namesToEmbed containsObject:fileName]) {
        [filtered addObject:fontURL];
      }
    }
    fontURLs = filtered;
  }

  [_remoteViewersManager sendFonts:fontURLs toDevice:device];
}

- (void)remoteViewersManagerOwnersChanged:(DERemoteViewersManager *)manager
{
  DEReportMustFixIfNotMainThread();

  [self _updateDevicePickerData];
}

- (void)remoteViewersManager:(DERemoteViewersManager *)manager remoteDeviceAvailable:(FBAHDevice *)device
{
  DEReportMustFixIfNotMainThread();

  // If not compatible, then we cannot try to auto-connect.
  if (!device.isCompatible) {
    return;
  }

  // If we are already connected to a device, then no need to try to auto-connect to this one.
  FBAHDevice *currentDevice = [manager desiredDeviceForViewerOwner:_floatingViewerController.viewerController];
  if (currentDevice) {
    return;
  }

  // We should only try to connect on the foremost document as a convention.
  NSDocumentController *documentController = [NSDocumentController sharedDocumentController];
  NSDocument *currentDocument = [documentController currentDocument] ?: documentController.documents.lastObject;
  if ((!_document && !currentDocument) || _document != currentDocument) {
    return;
  }

  // If we got this far, then we want to auto-connect to the device.

  if (!_floatingViewerController.viewerController) {
    DLogError(
      @"Attempting to connect to a device when floating viewerController does not exists. Mirroring won't work");
  }
  [manager setDesiredDevice:device
             forViewerOwner:_floatingViewerController.viewerController
                 documentID:_document.identifier];
}

- (void)remoteViewersManagerDiscoveryServicesChanged:(DERemoteViewersManager *)manager
{
  // Ignored
}

- (IBAction)exportToDeviceClicked:(NSButton *)sender
{
  NSMenu *shareMenu = [_shareController shareMenu];
  NSPoint local = CGPointMake(0, CGRectGetHeight(sender.bounds) + 5);
  [shareMenu popUpMenuPositioningItem:shareMenu.itemArray.firstObject atLocation:local inView:sender];
}

- (void)shareToDevice:(DEShareDestination *)shareDestination
{
  using namespace diamond;
  FBAHDevice *currentDevice = shareDestination.representedObject;
  if (!currentDevice) {
    return;
  }

  FBAHDeviceInfo *deviceInfo = currentDevice.deviceInfo;
  NSString *deviceModel = deviceInfo.model;

  // This is copy-pasta from -[DDocument tempURLForWriting]
  NSURL *tempURL = [DDocument randomTempURLForWriting];
  NSString *fileName = [_document.fileURL lastPathComponent];

  // For Android devices, we always want to send an .origami file.
  // For iOS devices, we will keep sending the .diamond version of the file for now.
  bool isAndroidDevice = [deviceModel isEqualToString:@"Android"];
  NSString *fileType = isAndroidDevice ? DOrigamiDocumentType : DDiamondBundleDocumentType;
  if (isAndroidDevice) {
    if (fileName == nil) {
      fileName = @"Untitled.origami";
    }
  } else {
    if (fileName == nil) {
      fileName = @"Untitled.diamond";
    } else {
      // We are sending a .diamond version of the file regardless of whether it is .origami, so make sure
      // we call it .diamond so that the Viewer knows how/that it can load it.
      fileName = [[fileName stringByDeletingPathExtension] stringByAppendingPathExtension:@"diamond"];
    }
  }

  [self shareToDevice:currentDevice
                atURL:tempURL
         withFileType:fileType
             fileName:fileName
     shareDestination:shareDestination];
}

- (void)shareToDevice:(FBAHDevice *)currentDevice
                atURL:(NSURL *)tempURL
         withFileType:(NSString *)type
             fileName:(NSString *)fileName
     shareDestination:(DEShareDestination *)shareDestination
{
  [shareDestination.shareController startShareOperationWithTitle:@"Exporting\u2026"];

  auto __weak weakSelf = self;
  // Save document to a temporary location so we can use the existing code to send it to the device
  [_document saveToURL:tempURL
                ofType:type
      forSaveOperation:NSSaveToOperation
     completionHandler:^(NSError *_Nullable errorOrNil) {
       __strong auto strongSelf = weakSelf;
       if (!strongSelf) {
         return;
       }

       if (errorOrNil) {
         return;
       }

       NSError *error;

       NSFileWrapper *wrapper = [[NSFileWrapper alloc] initWithURL:tempURL options:0 error:&error];
       if (!wrapper && error) {
         DECReportMustFix(@"Failed to get file wrapper with error %@", error);
         return;
       }
       wrapper.preferredFilename = fileName;

       DERemoteCompositionInfo compositionInfo = {type};

       [strongSelf->_remoteViewersManager
         sendCompositionFileWrapper:wrapper
                withCompositionInfo:compositionInfo
                           toDevice:currentDevice
                         completion:^(NSError *sendError) {
                           if (sendError) {
                             [[NSAlert
                               alertWithError:[NSError failedToShareCompositionErrorWithDeviceName:currentDevice.name]]
                               beginSheetModalForWindow:[NSApp keyWindow]
                                      completionHandler:nil];
                             DECReportMustFix(@"Failed to send composition to device with error %@", sendError);
                           }
                           [shareDestination.shareController completeShareOperation];

                           auto strongSelf2 = weakSelf;
                           if (!strongSelf2) {
                             return;
                           }
                         }];
     }];
}

#pragma mark - DEEditorControllerToolbarInterface

- (NSSplitViewController *)splitViewController
{
  return _splitViewController;
}

- (DESplitViewController *)canvasPatchSplitViewController
{
  return _canvasPatchSplitViewController;
}

- (DEDevicePickerController *)devicePickerController
{
  return _devicePickerController;
}

- (void)editorToolbarExportToDeviceClicked:(NSButton *)sender
{
  __weak NSView *view;
  if ([sender isKindOfClass:NSView.class]) {
    view = sender;
  } else {
    __weak NSToolbar *toolbar = [DESafeCastToClass([sender target], NSToolbarItem) toolbar];
    view = [toolbar lastVisibleItemView];
  }
  if (view) {
    NSMenu *shareMenu = [_shareController shareMenu];
    NSPoint local = CGPointMake(0, CGRectGetHeight(view.bounds) + 5);
    [shareMenu popUpMenuPositioningItem:shareMenu.itemArray.firstObject atLocation:local inView:view];
  } else {
    DEReportMustFix(@"Sender should be an NSButton or at least a view. Instead found type: %@",
                    NSStringFromClass([sender class]));
  }
}

- (DEShareController *)shareController
{
  return _shareController;
}

- (void)editorToolbarNativeShareClicked:(id)sender
{
  [_shareServiceController chooseFromSharingServicePicker:sender];
}

- (void)editorToolbarPixelcloudShareClicked:(id)sender
{
  [_shareServiceController pixelcloudSharingServiceChosen];
}

- (void)editorSplitStateControlChanged:(id)sender
{
  // If the patch graph is collapsed, then we will show it. Otherwise, if the patch graph is showing at all,
  // then we will collapse it, preferring to show canvas.
  NSSegmentedControl *segmentedControl = DESafeCastToClass(sender, NSSegmentedControl);
  const NSInteger selectedSegment = segmentedControl.selectedSegment;

  if (selectedSegment == DEEditorSplitStateCanvasOnly) {
    // Show canvas only.
    [self showCanvas];
  } else if (selectedSegment == DEEditorSplitStatePatchGraphOnly) {
    // Show patch graph only.
    [self showPatchEditor];
  } else if (selectedSegment == DEEditorSplitStateMixed) {
    // Show patch graph and canvas.
    [self showPatchEditorAndCanvas];
  } else {
    DEReportMustFix(@"Please configure any additional segments added here.");
  }
}

#pragma mark - DEDevicePickerControllerDelegate

- (void)devicePicker:(DEDevicePickerController *)picker pickedSimulatedDevice:(DEDeviceInfo *)device
{
  DLogDebug(@"Make simulated device current %@", device);

  // Undo brings back the device as it was when picked: use it as it is now, if it still exists.
  DEDeviceLibrary *const library = [DEDeviceLibrary sharedLibrary];
  if (![library hasDevice:device]) {
    device = [library deviceWithKey:device.key ?: @""] ?: library.defaultDevice;
  }

  NSString *fromDevice = _baseDevice.displayName ?: @"Unknown Device";
  NSString *toDevice = device.displayName ?: @"Unknown Device";
  NSDictionary *analyticsInfo = @{
    @"from_device" : fromDevice,
    @"to_device" : toDevice,
  };
  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.SimulatedViewerDeviceChanged
                                           userInfo:analyticsInfo];
  [[DEFalcoAnalytics sharedAnalytics] logSimulatedViewerDeviceChanged:fromDevice toDevice:toDevice];
  self.baseDevice = device;

  [_remoteViewersManager updateDeviceInfo:device];
}

- (void)devicePicker:(DEDevicePickerController *)picker pickedRealDevice:(FBAHDevice *)device
{
  DLogDebug(@"Make device current %@ for owner: %@", device, _floatingViewerController.viewerController);
  [_remoteViewersManager setDesiredDevice:device
                           forViewerOwner:_floatingViewerController.viewerController
                               documentID:_document.identifier];
}

- (void)pickSimulatedDevice:(DEDeviceInfo *)device color:(nullable NSString *)color
{
  [_devicePickerController pickSimulatedDevice:device deviceColor:color];
}

- (void)devicePicker:(DEDevicePickerController *)picker pickedDeviceColor:(NSString *)deviceColor
{
  self.deviceColor = deviceColor;
  self.floatingViewerController.viewerController.deviceColor = deviceColor;
}

- (void)devicePickerCreateCustomDevice:(DEDevicePickerController *)picker
{
  [self._deviceBuilder showNewDevice];
}

- (void)devicePicker:(DEDevicePickerController *)picker editCustomDevice:(DEDeviceInfo *)device
{
  [self._deviceBuilder showDevice:device];
}

/// The device builder, set to offer its device to this document.
- (DEDeviceBuilderWindowController *)_deviceBuilder
{
  DEDeviceBuilderWindowController *const builder = [DEDeviceBuilderWindowController sharedController];
  __weak DEEditorViewController *weakSelf = self;
  builder.useDeviceHandler = ^(DEDeviceInfo *device) {
    DEEditorViewController *const strongSelf = weakSelf;
    if (!strongSelf) {
      return;
    }
    [strongSelf->_devicePickerController pickSimulatedDevice:device deviceColor:nil];
    [strongSelf.view.window makeKeyAndOrderFront:nil];
  };
  _useDeviceHandler = builder.useDeviceHandler;
  return builder;
}

- (DEPatchPickerController *)layerPickerController
{
  if (!_layerPickerController) {
    NSArray<id<DEPatchPickerSectionController>> *additionalSections = @[];
    // Load our patch suggestion provider
    DEPatchSuggestionsDataProvider *const suggestionsDataProvider = [[DEPatchSuggestionsDataProvider alloc]
      initWithSQLDatabaseURL:DEPatchSuggestionsDataProvider.defaultSQLDatabaseURL];
    id<DEPatchSuggestionsProvider> provider =
      [[DEPatchSuggestionsBuilder alloc] initWithDataProvider:suggestionsDataProvider];
    id<DEPatchSuggestionsUIProvider> uiProvider = nil;
    id<DEPatchSuggestionsLoggingProvider> loggingProvider = nil;

    NSArray<id<DEPatchPickerAsyncSectionController>> *const asyncSections =
      [DECopilotPatchPickerSections asyncSectionControllers];
    _layerPickerController = [[DEPatchPickerController alloc] initWithPatchLibrary:self.modelController.patchLibrary
                                                                   modelController:self.modelController
                                                                   editorInterface:self
                                                          patchSuggestionsProvider:provider
                                                        patchSuggestionsUIProvider:uiProvider
                                                   patchSuggestionsLoggingProvider:loggingProvider
                                                                additionalSections:additionalSections
                                                              asyncResultProviders:asyncSections];
    _layerPickerController.platform = _device.platform;
    _layerPickerController.layerDelegate = self;
    _layerPickerController.upgradeController = _upgradeController;
  }

  return _layerPickerController;
}

- (IBAction)showLayerPicker:(id)sender
{
  [self ensureEditorWindowIsKey];
  NSMenuItem *senderItem = DESafeCastToClass(sender, NSMenuItem);
  DEAnalyticsSource source = DEAnalyticsSourceUndefined;
  if (senderItem) {
    source = static_cast<DEAnalyticsSource>(senderItem.tag);
  }
  DEPatchPickerAction action = DEPatchPickerActionFromDEAnalyticsSource(source);
  [self.layerPickerController showLayerPickerWithAction:action andSource:SourceNameFromDEAnalyticsSource(source)];
}

#pragma mark - DELayerPatchPickerControllerDelegate

- (NSView *)patchPickerController:(id<DEInsertionControllerInterface>)picker
   viewToUseForPresentingFromView:(NSView *)view
{
  if (!view.window) {
    return self.view.window.contentView;
  }
  return view;
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)controller
                     didPickMain:(DEPatchLibraryMain *)main
  suggestedInsertedPortToConnect:(nullable NSNumber *)suggestedInsertedPortToConnect
                          action:(DEPatchPickerAction)action
        analyticsExtraDataFields:(NSDictionary<NSString *, id> *)analyticsExtraDataFields
{
  if (action == DEPatchPickerActionInsert) {
    [self insertFromLibrary:main
                        source:DEPatchInsertionSourcePopover
      analyticsExtraDataFields:analyticsExtraDataFields];
  } else if (action == DEPatchPickerActionReplace) {
    [self replaceWithMainFromLibrary:main
                              source:DEPatchInsertionSourcePopoverReplace
            analyticsExtraDataFields:analyticsExtraDataFields];
  }
}

- (void)patchPickerControllerShouldCommitCurrentInsertionState:(id<DEInsertionControllerInterface>)controller
{
  // TODO: Not supported for layers yet
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)controller
     didChooseDeleteComponent:(DEPatchLibraryMain *)main
             withSuccessBlock:(void (^)())onSuccess
{
  [self.editor setFocus:[DEEditorFocus graphPatch:main.main.identifier]];
  [self deleteSelection];
  if (onSuccess) {
    onSuccess();
  }
}

/// Finds the parent size of the inserted layer and returns as a DEValue.
/// If there is no parent, then it will return a DEValue with the screen size.
/// If the parent does not have a size port or a fixed value, we will return nil,
/// so that the layer will keep default sizing.
static DEValue *_Nullable _parentSizeForInstanceInsertion(const DELibraryInstance &libraryInstance,
                                                          DEInsertionModel *const insertionModel,
                                                          DEPortValuesManager *const portValuesManager,
                                                          DEDeviceInfo *const device)
{
  const DEIdentifier insertedLayerID = libraryInstance.instance.identifier;

  // Try to find the parent of the inserted layer.
  DELayer *const parent = [insertionModel.patch.layerHierarchy findParentOfLayerWithIdentifier:insertedLayerID];
  DEPatchInstance *const parentPatchInstance =
    parent.identifier ? [insertionModel.patch findPatchWithIdentifier:parent.identifier] : nil;
  if (!parentPatchInstance || parentPatchInstance.isArtboard) {
    // This layer has no parent, so it must be in the root,
    // so we will return the size of the device.
    return [DEValue valueWithDimensionVec2:diamond::engine::DimensionVec2Make(diamond::fromCGSize(device.screenSize))];
  }

  // We have a parent, so we will only size to it if it has a size port.
  if (DEPortModel *const parentSizePort = [parentPatchInstance findInputPortWithTag:DELayerPortTag::Size]) {
    // Check value on port, if we have one.
    if (DEValue *const parentSizeValue = [portValuesManager readValueForPort:parentSizePort
                                                                     ofPatch:parentPatchInstance]) {
      if (auto dimensionVec2 = parentSizeValue.dimensionVec2Value; dimensionVec2.isFixed()) {
        return [DEValue valueWithDimensionVec2:diamond::engine::DimensionVec2Make(dimensionVec2.asFloatVec2())];
      }
    }

    // Check default value on port, if no value set.
    if (auto dimensionVec2 = parentSizePort.defaultValue.dimensionVec2Value; dimensionVec2.isFixed()) {
      return [DEValue valueWithDimensionVec2:diamond::engine::DimensionVec2Make(dimensionVec2.asFloatVec2())];
    }
  }

  // No size found, so return nil, so we will keep default size.
  return nil;
}

- (void)insertFromLibrary:(DEPatchLibraryMain *)main
                    source:(DEPatchInsertionSource)source
  analyticsExtraDataFields:(NSDictionary *)analyticsExtraDataFields
{
  DRRenderer *priorityRenderer;
  if (_canvasController.activeRenderer) {
    priorityRenderer = _canvasController.activeRenderer;
    [priorityRenderer trackAction:[[DEQPLTimedAction alloc] initWithActionID:QPLOrigamiStudioModule.INSERT_LAYER]];
  }

  DELibraryInstance libraryInstance = [main newUniqueInstance];
  DEInsertionModel *insertionModel =
    [self.currentContainerInsertionModel insertInstanceFromLibrary:libraryInstance
                                                        mainLookup:self.modelController.mainLookup];

  // If group layer, then set size to be the size of the current device before calling delegate.
  if ([libraryInstance.instance shouldBeInsertedWithParentSize]) {
    // Make sure we have a size port to even set.
    const DEIdentifier sizePortID = [libraryInstance.instance inputPortIDForTag:DELayerPortTag::Size];
    if (sizePortID != DEIdentifierInvalid) {
      // See if we can determine a size value to use and add to insertion model if we can.
      if (auto *const sizeValue =
            _parentSizeForInstanceInsertion(libraryInstance, insertionModel, _portValuesManager, _device)) {
        insertionModel = [insertionModel addValues:@{
          @(sizePortID) : sizeValue,
        }];
      }
    }
  }

  // If group layer or screen layer, then expand layer by default
  if ([libraryInstance.instance canContainChildLayers:self.modelController.mainLookup] ||
      [libraryInstance.instance isArtboard]) {
    DEPatchEditorData * (^updateEditorDataBlock)(DEPatchEditorData *) =
      ^DEPatchEditorData *(DEPatchEditorData *editorData) {
        NSSet *expandedLayerGroups = [NSSet setWithObject:@(libraryInstance.instance.identifier)];
        return [editorData withExpandedLayerGroups:expandedLayerGroups];
      };
    insertionModel = [insertionModel modelByUpdatingEditorDataWithBlock:updateEditorDataBlock];
  }

  [self trackInsertionEventForPatch:libraryInstance.instance
                       patchLibrary:main
                             source:source
                    extraDataFields:analyticsExtraDataFields];
  [self insertPatch:libraryInstance.instance withInsertionModel:insertionModel priorityRenderer:priorityRenderer];
}

// Called when replacing a layer with another layer from the library.
- (void)replaceWithMainFromLibrary:(DEPatchLibraryMain *)main
                            source:(DEPatchInsertionSource)source
          analyticsExtraDataFields:(NSDictionary *)analyticsExtraDataFields
{
  NSArray<DEPatchInstance *> *replacedPatches = [NSArray new];
  NSArray<DEPatchInstance *> *newPatchInstances = [NSArray new];
  BOOL brokeAnyConnections = NO;
  DEInsertionModel *insertion = [self.currentContainerInsertionModel changeMain:main
                                                                     forPatches:self.focus.selectedPatches
                                                                     nameLookup:self.modelController.prototypeNameLookup
                                                                     portValues:_portValuesManager.portValues
                                                                replacedPatches:&replacedPatches
                                                           outNewPatchInstances:&newPatchInstances
                                                            brokeAnyConnections:&brokeAnyConnections];
  if (newPatchInstances.count) {
    // Set bindings state to force state update during insertion.
    _forceUpdateBindingsState = YES;

    // Append a Virtual sublayer if needed.
    for (DEPatchInstance *newPatchInstance in newPatchInstances) {
      insertion = [self appendVirtualLayerIfNeeded:insertion toInsertedPatch:newPatchInstance];
    }

    // Commit the insertion.
    [_editor insertInsertionModel:insertion];

    // Analytics logging.
    if (replacedPatches.count ==
        newPatchInstances.count) { // replacedPatches and newPatchInstances should match in size, but just in case...
      for (NSUInteger i = 0; i < replacedPatches.count; i++) {
        DEPatchInstance *oldPatch = replacedPatches[i];
        DEPatchInstance *newPatch = newPatchInstances[i];
        [self trackInsertionEventForPatch:newPatch
                             patchLibrary:main
                                   source:source
                          extraDataFields:analyticsExtraDataFields];
        [DEAnalytics.sharedAnalytics
          trackEventWithName:DEAnalyticsEvent.PatchReplacedWithPatchFromLibrary
                    userInfo:[oldPatch analyticsInfoForReplaceWith:newPatch
                                               brokeAnyConnections:brokeAnyConnections
                                                   replacementType:kAnalyticsReplaceTypeLayer]];
        [[DEFalcoAnalytics sharedAnalytics] logPatchReplacedWithPatchFromLibrary:oldPatch.prototype
                                                                  patchReplaceTo:newPatch.prototype
                                                   patchReplaceBrokenConnections:brokeAnyConnections
                                                                patchReplaceType:kAnalyticsReplaceTypeLayer];
      }
    }
  }

  // If any broken connection, show an alert.
  if (brokeAnyConnections) {
    [self showBrokenConnectionsAlert:main.main.type];
  }
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)picker
  shouldChooseImageAndInsertPatch:(DEPatchLibraryMain *)main
                      asLiveImage:(BOOL)asLiveImage
{
  [self addMediaOfType:DEResourceTypeImage asLiveFile:asLiveImage];
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)picker
  shouldChooseVideoAndInsertPatch:(DEPatchLibraryMain *)main
                       asLiveFile:(BOOL)asLiveFile
{
  [self addMediaOfType:DEResourceTypeVideo asLiveFile:asLiveFile];
}

- (void)addMediaOfType:(DEResourceType)type asLiveFile:(BOOL)asLiveFile
{
  auto __weak weakSelf = self;
  [self
    showMediaPickerForType:type
                    window:[NSApp mainWindow]
                completion:^(NSURL *pickedURL) {
                  auto strongSelf = weakSelf;
                  if (!strongSelf) {
                    return;
                  }

                  if (!pickedURL) {
                    return; // User cancelled
                  }

                  DEProspectiveResource *resource = [DEProspectiveResource resourceWithURL:pickedURL
                                                                              liveResource:asLiveFile];
                  [strongSelf
                    _resolveProspectiveResources:@[ resource ]
                                      completion:^(NSArray<DEResourceInfo *> *resourceInfo,
                                                   NSDictionary<NSNumber *, DEValue *> *valuesByOpaque,
                                                   NSArray<DEProspectiveResource *> *failed) {
                                        auto innerStrongSelf = weakSelf;
                                        if (!innerStrongSelf) {
                                          return;
                                        }

                                        DEInsertionModel *model = [innerStrongSelf currentContainerInsertionModel];
                                        model = [model
                                          addLayerWithResourceInfo:resourceInfo.firstObject
                                                             value:valuesByOpaque[@(resourceInfo.firstObject.opaque)]
                                                          position:CGPointZero
                                                      patchLibrary:innerStrongSelf->_modelController.patchLibrary
                                                             focus:model.focus
                                                    mutationSource:DEMutationSourceCanvasDrawing
                                                        mainLookup:innerStrongSelf->_modelController.mainLookup];
                                        [innerStrongSelf.editor insertInsertionModel:model];
                                      }];
                }];
}

- (void)patchPickerController:(id<DEInsertionControllerInterface>)picker
  shouldRunPluginWithPrototype:(NSString *)prototype
{
  if ([prototype isEqualToString:DEPatchPrototypeLayerPluginVariableFont]) {
    [self runVariableFontSelectorView];
  }
}

- (void)showBrokenConnectionsAlert:(DEPatchType)patchType
{
  dispatch_async(dispatch_get_main_queue(), ^{
    NSAlert *alert = [NSAlert new];
    if (patchType == DEPatchTypeLayer) {
      alert.messageText = NSLocalizedString(@"Layer replacement created broken connections.",
                                            @"Broken connections after replacement alert title");
    } else {
      alert.messageText = NSLocalizedString(@"Patch replacement created broken connections.",
                                            @"Broken connections after replacement alert title");
    }
    alert.informativeText = NSLocalizedString(
      @"There is an attempt to keep connections, but there were conflicts resulting in unconnected or deleted patches. ⌘Z to undo.",
      @"Broken connections after replacement alert text");
    alert.alertStyle = NSAlertStyleCritical;
    [alert addButtonWithTitle:NSLocalizedString(@"Dismiss", @"Button label for dismiss")];
    [alert runModal];
  });
}

#pragma mark - DEFloatingViewerControllerDelegate

- (NSView *)floatingViewerControllerHostViewForFloatingViewer:(DEFloatingViewerController *)controller
{
  return _primaryViewController.view;
}

- (CGRect)floatingViewerController:(DEFloatingViewerController *)controller dockableBoundsForHostView:(NSView *)view
{
  if (_canvasSplitViewItem.isCollapsed) {
    // Delegate to patch editor
    return [_patchEditorController floatingViewerBoundsForFloatingViewerContainerBounds:view.bounds];
  }

  // Fallback to canvas as this is the "top" view in the split
  return [_canvasController floatingViewerBoundsForFloatingViewerContainerBounds:view.bounds];
}

- (void)floatingViewerControllerDidOpen:(DEFloatingViewerController *)controller
{
  NSArray<FBAHDevice *> *const devices = _mirrorToProvider.realDevices;
  if (devices.count) {
    // Start mirroring to the first device by default
    [_remoteViewersManager setDesiredDevice:devices.firstObject
                             forViewerOwner:_floatingViewerController.viewerController
                                 documentID:_document.identifier];
  }
}

- (void)floatingViewerControllerDidClose:(DEFloatingViewerController *)controller
{
}

- (void)floatingViewerControllerDidUpdateVisibleStatus:(BOOL)viewerIsVisible
{
  self.viewerIsVisible = viewerIsVisible;
}

- (void)runVariableFontSelectorView
{
  DEVariableFontSelectorController *const selector =
    [[DEVariableFontSelectorController alloc] initWithEmbeddedFontManager:self.document.fontManager];
  auto __weak weakSelf = self;
  selector.onSelectFont = ^(NSString *displayName, NSString *postScriptName, NSArray<DEVariableFontAxis *> *axes) {
    [weakSelf _insertVariableFontComponentWithDisplayName:displayName postScriptName:postScriptName axes:axes];
  };
  [self presentViewControllerAsSheet:selector];
}

- (void)_insertVariableFontComponentWithDisplayName:(NSString *)displayName
                                     postScriptName:(NSString *)postScriptName
                                               axes:(NSArray<DEVariableFontAxis *> *)axes
{
  DEModelController *const modelController = self.modelController;
  DEComponentAndValues *const componentAndValues =
    [DEVariableFontComponentBuilder componentAndValuesForFontDisplayName:displayName
                                                          postScriptName:postScriptName
                                                                    axes:axes
                                                            patchLibrary:modelController.patchLibrary];
  if (componentAndValues == nil) {
    return;
  }

  DEInsertionModel *im = [self.editor rootInsertionModel];
  if (im == nil) {
    return;
  }
  im = [im addDocumentComponentMain:componentAndValues];

  const DEIdentifier instanceIdentifier = DEIdentifierCreate();
  DEComponentInstance *const instance = [[componentAndValues newInstanceWithIdentifier:instanceIdentifier]
    modelWithPosition:[self.patchEditorController centerInsertionPoint]];
  im = [im insertionModelWithPatch:[im.patch modelByAddingPatch:instance
                                                       toParent:nil
                                                selectedPatches:self.focus.selectedPatches
                                                 mutationSource:DEMutationSourceCanvasDrawing
                                                     mainLookup:modelController.mainLookup]];
  im = [im addValues:[componentAndValues staticValuesForInstance:instanceIdentifier]];

  NSError *error = nil;
  [modelController insertInsertionModel:im priorityRenderer:nil error:&error];
}

// Helper that puts up an alert with an input to paste semaphore and then executes it.
- (IBAction)debugProcessSemaphore:(id)sender
{
  [DESemaphoreDebug promptForSemaphoreWithEditorController:self
                            currentContainerInsertionModel:self.currentContainerInsertionModel
                                              patchLibrary:self.modelController.patchLibrary
                                                    device:self.device];
}

- (IBAction)debugCopySemaphoreToPasteboard:(id)sender
{
  DEEditorFocus *focus = self.focus;
  [self semaphoreWriter:^(DESemaphoreWriter *writer) {
    [DESemaphoreDebug copySemaphoreToPasteboardForFocus:focus withSemaphoreWriter:writer];
  }];
}

#pragma mark - Debug

NS_INLINE void DECopyIdentifier(DEIdentifier identifier)
{
  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
  [pasteboard declareTypes:@[ NSPasteboardTypeString ] owner:nil];
  [pasteboard setString:[NSString stringWithFormat:@"%llu", identifier] forType:NSPasteboardTypeString];
}

- (void)debugCopyPatchIdentifier:(NSMenuItem *)sender
{
  DEPatchModel *model = sender.representedObject;
  DECopyIdentifier(model.identifier);
}

- (void)debugCopyPatchPrototype:(NSMenuItem *)sender
{
  DEPatchModel *model = sender.representedObject;
  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
  [pasteboard declareTypes:@[ NSPasteboardTypeString ] owner:nil];
  [pasteboard setString:[NSString stringWithFormat:@"%@", model.prototype] forType:NSPasteboardTypeString];
}

- (void)debugCopyPortIdentifier:(NSMenuItem *)sender
{
  DEPortModel *model = sender.representedObject;
  DECopyIdentifier(model.identifier);
}

- (void)toggleShowJavascriptConsole:(id)sender
{
  const NSUInteger consoleIndex = [_HUDSurfaces indexOfObject:_consoleTableController];
  if (consoleIndex == NSNotFound) {
    DECReportMustFix(@"Failed to find the Console in HUD Surfaces");
    return;
  }
  [_bottomHUDContainerViewController showSurfaceAtIndex:consoleIndex];
}

- (void)debugFirstResponder:(id)sender
{
  // This will show a message of the current responder chain
  NSResponder *nextResponder = NSApp.keyWindow.firstResponder;
  NSMutableString *responderLog = [NSMutableString string];
  while (nextResponder) {
    [responderLog appendFormat:@"-> %@\n", nextResponder];
    nextResponder = nextResponder.nextResponder;
  }
  NSAlert *alert = [NSAlert new];
  alert.messageText = @"Responder Chain Debug";
  alert.informativeText = responderLog;
  [alert runModal];
}

- (void)debugPatchGeneratedFrom:(id)sender
{
}

- (void)_showUnlinkBannerForPatch:(DEPatchModel *)patch
{
  NSString *libraryName;
  if (DESystemInfoModel *const info =
        [self.modelController.patchLibrary.systemLookup systemInfoForComponentPrototype:patch.prototype]) {
    libraryName = info.name;
  }
  [self showComponentUnlinkBanner:YES forPatch:patch withSystemInfoName:libraryName];
}

- (void)showComponentUnlinkBanner:(BOOL)showComponentUnlinkBanner
                         forPatch:(nullable DEPatchModel *)patch
               withSystemInfoName:(nullable NSString *)systemName
{
  if (patch) {
    [_componentUnlinkBannerController setLibraryName:systemName];
  }
  [_bannerContainerViewController setBannerVisible:showComponentUnlinkBanner
                                     forController:_componentUnlinkBannerController];
}

- (void)toggleDebugShowHiddenPatchesAndPorts:(id)sender
{
  DEPreferences.showHiddenPatchesAndPorts = !DEPreferences.showHiddenPatchesAndPorts;
}

- (IBAction)toggleDebugShowPatchAndPortIdentifiers:(id)sender
{
  DEPreferences.showPatchAndPortIdentifiers = !DEPreferences.showPatchAndPortIdentifiers;
}

- (IBAction)rasterizeLayersInComposition:(id)sender
{
  DERasterizeLayerFinder *finder = [[DERasterizeLayerFinder alloc]
    initWithComposition:self.modelController.composition
          resourceBlock:^DEResourceInfo *_Nullable(const DEIdentifier opaque) {
            return [self->_modelController.resourceManager resourceInfoForOpaque:opaque];
          }
                 values:self.modelController.portValuesManager.staticPortValues];

  const CGFloat scale = self.device.screenScale;

  // Generate all the images and create the layer-image pairs to feed on the method that does the replacement.
  __block NSMutableArray<DEPatchToImage *> *tmpLayerImagePairs = [NSMutableArray array];
  NSMutableArray<DEPatchToImagesPerContainer *> *patchImagesPerContainerArray = [NSMutableArray array];
  __block DEPatchContainer *prevContainer = nil;
  __block BOOL wasAbleToRasterizeLayer = NO;
  [finder
    enumerateLayers:^(DEPatchContainer *_Nonnull container, DEIdentifier canvasState, DEPatchInstance *_Nonnull layer) {
      if (prevContainer.identifier != container.identifier) {
        if (prevContainer) {
          auto patchImagesPerContainer = [[DEPatchToImagesPerContainer alloc] initWithContainer:prevContainer
                                                                                  layerToImages:tmpLayerImagePairs];
          [patchImagesPerContainerArray addObject:patchImagesPerContainer];
          tmpLayerImagePairs = [NSMutableArray array];
        }
        prevContainer = container;
      }
      const DEIdentifier layerID = layer.identifier;
      if (![self->_canvasController canProvideImageFromLayer:layerID canvasStateID:canvasState]) {
        return;
      }

      DRImage *image = [self imageFromLayer:layerID scale:scale canvasStateID:canvasState];
      // Then, get the Image form the current hierachy from the renderer.
      if (!image) {
        return;
      }

      // Create a prospective resource with a random name.
      DEProspectiveResource *resource = [DEProspectiveResource imageResourceWithData:[image dataRepresentation]
                                                                            fileName:[[NSUUID UUID] UUIDString]
                                                                         originScale:1.0];

      auto layerImagePair = [[DEPatchToImage alloc] initWithLayer:layer resource:resource];

      [tmpLayerImagePairs addObject:layerImagePair];
      wasAbleToRasterizeLayer = YES;
    }];

  // At the end of the enumeration we need to add the last container if exist.
  if (prevContainer) {
    auto patchImagesPerContainer = [[DEPatchToImagesPerContainer alloc] initWithContainer:prevContainer
                                                                            layerToImages:tmpLayerImagePairs];
    [patchImagesPerContainerArray addObject:patchImagesPerContainer];
  }

  const auto alert = [NSAlert new];

  // bail if we have nothing to do.
  if (!wasAbleToRasterizeLayer) {
    alert.messageText = NSLocalizedString(@"No layers to optimize", nil);
    alert.informativeText =
      NSLocalizedString(@"There aren’t any layers in your composition that we can automatically rasterize.", nil);
    [alert addButtonWithTitle:@"OK"];
    alert.alertStyle = NSAlertStyleInformational;
    [alert runModal];
    return;
  }

  auto propValuesImpl = [[DECanvasPropertyValues alloc] initWithPatch:self.currentContainerInsertionModel.patch
                                                           portValues:_portValuesManager.portValues
                                                         bindingState:self.bindingsState
                                                    rendererInspector:self.rendererInspector
                                                               device:self.device
                                                           mainLookup:self.modelController.mainLookup];

  [self.editor replaceLayersWithProspectiveImages:patchImagesPerContainerArray
                    avoidCheckingIfReplaceIsValid:YES
                          propertyValuesInterface:propValuesImpl
                                    bindingsState:self.bindingsState];

  alert.messageText = NSLocalizedString(@"Optimization completed", nil);
  alert.informativeText = NSLocalizedString(
    @"Please verify your composition looks and behaves correctly, otherwise use undo to revert these changes.", nil);
  [alert addButtonWithTitle:@"OK"];
  alert.alertStyle = NSAlertStyleInformational;
  [alert runModal];
}

- (void)forceUpgradeOfCurrentContainer:(id)sender
{
  [_upgradeController forceUpgradesInContainer:self.currentContainer];
}

- (void)debugRestoreInvalidLayerHierarchy:(id)sender
{
  DEPatchModel *restored = [self.currentContainer modelByRestoringInvalidLayerHierarchy];
  [_editor insertInsertionModel:[self.currentContainerInsertionModel insertionModelWithPatch:restored]];
}

#pragma mark - DELoginObserver

- (void)loginProviderDidChangeLoginState:(id<DELoginProvider>)provider
{
  [self _updateConfigWithAccessToken];
}

- (void)_updateConfigWithAccessToken
{
  NSString *const accessToken = DELogin.provider.graphAccessToken ?: @"";
  [_engineBridge setFBGraphAccessToken:accessToken completion:NULL];
  [DRGlobalEvaluator setFBGraphAccessToken:accessToken forEngine:_engineBridge];
}

#pragma mark - Inspector port updates

- (void)portsDidBeginUpdateOnInspector:(NSArray<DEPortModel *> *)ports
{
  [_canvasController portsDidBeginUpdateOnInspector:ports];
}

- (void)portsDidEndUpdateOnInspector:(NSArray<DEPortModel *> *)ports
{
  [_canvasController portsDidEndUpdateOnInspector:ports];
}

#pragma mark - Copy Current Values to Defaults

- (BOOL)shouldAllowCopyCurrentValuesAsDefaults
{
  // This does a very simple validation if the values can be copied.
  // However it only verifies if the selected patch is a Layer
  if (1 == self.focus.selectedPatches.count) {
    auto *const patch = [self _selectedPatchInstance];
    return patch && patch.type == DEPatchTypeLayer;
  }
  return NO;
}

- (void)_setCurrentValuesToDefaultsForPatch:(DEPatchInstance *)patch
{
  DEInsertionModel *insert =
    [self.currentContainerInsertionModel modelBySettingDefaultsToSetValuesOnPatch:patch
                                                                           values:_portValuesManager.portValues];
  [_editor insertInsertionModel:insert];
}

- (void)copyCurrentValuesAsDefaults:(id)sender
{
  auto *const patchInstance = [self _selectedPatchInstanceReportIfNotFound];

  if (![_modelController.patchLibrary canEditPatch:patchInstance]) {
    [self _setCurrentValuesToDefaultsForPatch:patchInstance];
  }
}

- (IBAction)crashInBackgroundQueue:(id)sender
{
  [self crashNowWithBlock:^() {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      NSArray *blah = @[];
      // @lint-ignore CLANGTIDY
      NSNumber *test = blah[1];
      test = nil;
    });
  }];
}

- (IBAction)crashInMainQueue:(id)sender
{
  [self crashNowWithBlock:^() {
    dispatch_async(dispatch_get_main_queue(), ^{
      NSArray *blah = @[];
      // @lint-ignore CLANGTIDY
      NSNumber *test = blah[1];
      test = nil;
    });
  }];
}

- (IBAction)crashWithDeferencingNull:(id)sender
{
  [self crashNowWithBlock:^() {
    int *a = NULL;
    *a = 0xdeadbeef;
  }];
}

- (IBAction)crashUncaughException:(id)sender
{
  [self crashNowWithBlock:^() {
    @throw [NSException exceptionWithName:@"ForcedException" reason:@"Testing exceptions." userInfo:nil];
  }];
}

- (void)crashNowWithBlock:(void (^)(void))crashBlock
{
  NSString *okButtonTitle = NSLocalizedString(@"OK", @"Button title that confirms intentionally crashing the app");
  NSString *cancelButtonTitle =
    NSLocalizedString(@"Cancel", @"Button title that cancels intentionally crashing the app");
  NSAlert *alert = [NSAlert new];

  // @lint-ignore CLANGTIDY
  alert.messageText = @"Crash Now?";
  // @lint-ignore CLANGTIDY
  alert.informativeText = @"Are you sure you want to force a crash?";
  [alert addButtonWithTitle:okButtonTitle];
  [alert addButtonWithTitle:cancelButtonTitle];

  NSModalResponse response = [alert runModal];

  if (response == NSAlertFirstButtonReturn) {
    crashBlock();
  }
}

- (IBAction)reportMustFix:(id)sender
{
  NSString *okButtonTitle = NSLocalizedString(@"OK", @"Button title that confirms reporting a must-fix error");
  NSString *cancelButtonTitle = NSLocalizedString(@"Cancel", @"Button title that cancels reporting a must-fix error");
  NSAlert *alert = [NSAlert new];

  // @lint-ignore CLANGTIDY
  alert.messageText = @"Report Must Fix?";
  // @lint-ignore CLANGTIDY
  alert.informativeText = @"Are you sure you want to report must fix?";
  [alert addButtonWithTitle:okButtonTitle];
  [alert addButtonWithTitle:cancelButtonTitle];

  NSModalResponse response = [alert runModal];
  if (response == NSAlertFirstButtonReturn) {
    DEReportMustFix(@"Testing Report Must Fix");
  }
}

#pragma mark - ReplaceWith...

- (void)prepareReplaceWithMenu
{
  if (!_replaceWithMenu) {
    NSMenuItem *editMenuItem = [[NSApp mainMenu] itemWithTitle:@"Edit"];
    NSMenuItem *replaceWithMenuItem = [[editMenuItem submenu] itemWithTitle:@"Replace With"];
    _replaceWithMenu = [replaceWithMenuItem submenu];
  }
  _replaceWithMenu.delegate = self;
}

- (void)replaceWithSubmenu:(id)sender
{
  // No-op just for validating the menu item. Note that the menu is technically selectable due to this
  // but managing the state otherwise is going to be more error prone, so we're okay with the trade off.
}

// Called when replacing a patch using the Edit main Menu > Replace With > [Variant patch]
- (void)replaceSelectedPatchesPrototype:(id)sender
{
  id ob = [sender representedObject];
  if (![ob isKindOfClass:[NSString class]]) {
    DEReportMustFix(@"replaceSelectedPatchesPrototype should have a NSString prototype. Class instead was %@",
                    [ob class]);
    return;
  }
  NSString *newPrototype = (NSString *)ob;
  NSArray<DEPatchModel *> *replacedPatches = [NSArray new];
  NSArray<DEPatchInstance *> *newPatchInstances = [NSArray new];

  auto *const patch = [self _selectedPatchInstance];

  DEPatchLibraryMain *const main = [self.modelController.patchLibrary variantPatchForPrototype:newPrototype
                                                                                  withPortType:patch.typeVariant
                                                                             preferPortSubtype:patch.subtypeVariant];

  BOOL brokeAnyConnections = NO;
  DEInsertionModel *insertion = [self.currentContainerInsertionModel changeMain:main
                                                                     forPatches:self.focus.selectedPatches
                                                                     nameLookup:self.modelController.prototypeNameLookup
                                                                     portValues:_portValuesManager.portValues
                                                                replacedPatches:&replacedPatches
                                                           outNewPatchInstances:&newPatchInstances
                                                            brokeAnyConnections:&brokeAnyConnections];
  [_editor insertInsertionModel:insertion];

  /// Analytics logging.
  if (replacedPatches.count ==
      newPatchInstances.count) { // replacedPatches and newPatchInstances should match in size, but just in case...
    for (NSUInteger i = 0; i < replacedPatches.count; i++) {
      DEPatchModel *oldPatch = replacedPatches[i];
      DEPatchInstance *newPatch = newPatchInstances[i];
      [DEAnalytics.sharedAnalytics trackEventWithName:DEAnalyticsEvent.PatchReplacedWithVariant
                                             userInfo:@{
                                               @"patch_replace_from" : oldPatch.prototype,
                                               @"patch_replace_to" : newPatch.prototype,
                                               @"patch_replace_broken_connections" : @(brokeAnyConnections),
                                               @"patch_replace_type" : kAnalyticsReplaceTypePatch
                                             }];
      [[DEFalcoAnalytics sharedAnalytics] logPatchReplacedWithVariant:oldPatch.prototype
                                                       patchReplaceTo:newPatch.prototype
                                        patchReplaceBrokenConnections:brokeAnyConnections
                                                     patchReplaceType:kAnalyticsReplaceTypePatch];
    }
  }
}

- (NSArray<DEPatchLibraryMain *> *)_replaceablesForSelection
{
  NSArray<DEPatchInstance *> *selection =
    [self.focus.selectedPatches mapObjects:^DEPatchInstance *(NSNumber *key, NSUInteger idx, BOOL *stop) {
      return [self.currentContainer findPatchWithIdentifier:[key deIdentifierValue]];
    }];
  NSArray<DEPatchLibraryMain *> *replaceables =
    [self.modelController.patchLibrary replaceablePrototypesFromSelection:selection];
  return replaceables;
}

#pragma mark - Hit Area

- (BOOL)_canToggleHitAreaSetupMode
{
  return [self _toggleableHitAreaSetupPorts].count > 0;
}

- (void)toggleHitAreaSetupMode:(id)sender
{
  NSArray<NSNumber *> *setupModePorts = [self _toggleableHitAreaSetupPorts];
  if (!setupModePorts.count) {
    return;
  }

  // By default, we will turn on the setup mode ports, unless one of them is off.
  __block BOOL setupMode = NO;
  [setupModePorts enumerateObjectsUsingBlock:^(NSNumber *identifierValue, NSUInteger idx, BOOL *stop) {
    DEValue *setupModeValue =
      [self->_portValuesManager slowerReadValueForPortIdentifier:[identifierValue deIdentifierValue]];
    if (setupModeValue == nil || ![setupModeValue boolValue]) {
      // A port is not found or false, so we will want to turn them on.
      setupMode = YES;
    }
  }];

  // Update the ports to all be the desired value, wrap in an undo group for easy undo.
  DEValue *setupModeValue = [DEValue valueWithBool:setupMode];
  [_undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierToggleHitAreaSetupMode];
  [setupModePorts enumerateObjectsUsingBlock:^(NSNumber *setupModePortIdentifier, NSUInteger idx, BOOL *stop) {
    [self setValue:setupModeValue forPort:[setupModePortIdentifier deIdentifierValue]];
  }];
  [_undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierToggleHitAreaSetupMode];

  // Show/update status message to indicate change.
  if (_editorStatusToggleSetupModeTimer) {
    [_editorStatusToggleSetupModeTimer invalidate];
    _editorStatusToggleSetupModeTimer = nil;
  }

  NSString *message = setupMode ? NSLocalizedString(@"Hit Areas Setup Mode: ON", nil)
                                : NSLocalizedString(@"Hit Areas Setup Mode: OFF", nil);

  _editorStatusToggleSetupMode = [DEEditorStatusHostView newWithMessage:message];
  [self showEditorStatus:_editorStatusToggleSetupMode];

  _editorStatusToggleSetupModeTimer =
    [NSTimer scheduledTimerWithTimeInterval:3.0
                                     target:self
                                   selector:@selector(_hideToggleHitAreaSetupModeStatus)
                                   userInfo:nil
                                    repeats:NO];

  [[DEAnalytics sharedAnalytics] trackEventWithName:DEAnalyticsEvent.ToggledAllHitTargets];
  [[DEFalcoAnalytics sharedAnalytics] logToggledAllHitTargets];
}

- (void)_hideToggleHitAreaSetupModeStatus
{
  [self hideEditorStatus:_editorStatusToggleSetupMode];
  _editorStatusToggleSetupMode = nil;
}

- (NSArray<NSNumber *> *)_toggleableHitAreaSetupPorts
{
  // Find all the hit area
  return [self.currentContainer.patchGraph.patches map:^id(DEPatchInstance *patch) {
    // Skip all patches that are not hit areas.
    if (![patch.prototype isEqualToString:DEPatchPrototypeHitArea]) {
      return nil;
    }

    // Find the setup mode port on the patch.
    DEPortModel *setupModePort = [patch findInputPortWithTag:DEHitAreaPortTagSetupMode];
    if (!setupModePort) {
      return nil;
    }

    // Skip setup mode ports that have incoming connections.
    DEConnectionModel *connection = [self.currentContainer findConnectionToInputPort:setupModePort.identifier];
    if (connection) {
      return nil;
    }

    // Found a setup mode port without connection, so return it!
    return @(setupModePort.identifier);
  }];
}

#pragma mark - NSMenuDelegate

- (void)menuNeedsUpdate:(NSMenu *)menu
{
  if (_replaceWithMenu == menu) {
    [menu removeAllItems];

    NSArray<DEPatchLibraryMain *> *replaceables = [self _replaceablesForSelection];
    for (DEPatchLibraryMain *alternative in replaceables) {
      NSMenuItem *item = [NSMenuItem new];
      item.title = alternative.libraryInfo.name;
      item.action = @selector(replaceSelectedPatchesPrototype:);
      item.representedObject = alternative.libraryInfo.prototype;
      item.target = self;
      [menu addItem:item];
    }
  }
}

#pragma mark Idle Status Notifications

- (NSWindow *)viewerWindow
{
  return self.floatingViewerController.viewerWindow;
}

- (BOOL)viewerIsDocked
{
  return self.floatingViewerController.viewerIsDocked;
}

#pragma mark - Editor State

// Will always get a DEDocumentEditorState object, so defaults so be set in there.
- (void)_loadFromEditorState:(nonnull DEDocumentEditorState *)editorState
{
  // Restore canvas/patch graph split
  self.preferredCanvasGraphRatio = editorState.canvasGraphRatio;
  BOOL wasGraphShowing = editorState.wasGraphShowing;

  // If not read from disk, then default based on document contents.
  if (!self.preferredCanvasGraphRatio.has_value()) {
    if (NSNumber *globalPreferences = DEPreferences.preferredCanvasGraphRatio; globalPreferences != nil) {
      const double globalPreferencesDoubleValue = [globalPreferences doubleValue];
      self.preferredCanvasGraphRatio = globalPreferencesDoubleValue;
      // Value of 1 means ONLY the canvas is showing. Less means the graph is also showing
      if (globalPreferencesDoubleValue < 1) {
        wasGraphShowing = YES;
      }
    }
  }
  CGFloat canvasGraphRatio = wasGraphShowing ? self.preferredCanvasGraphRatio.value_or(0.5) : 1;
  [self _showCanvasGraphRatio:canvasGraphRatio];

  if (editorState.viewerWindowShown != [self isViewerOpen]) {
    [self toggleViewerWindow:nil];
  }
}

- (void)_saveToEditorState:(nonnull DEDocumentEditorState *)editorState
{
  // Save canvas/patch graph split
  if (self.graphSplitViewItem.collapsed) {
    editorState.wasGraphShowing = NO;
  } else {
    editorState.wasGraphShowing = YES;
  }
  editorState.canvasGraphRatio = self.preferredCanvasGraphRatio;

  editorState.expandedSectionIdentifiers =
    [_layerListAndVariablesInspectorViewController.expandedSectionIdentifiers allObjects];

  editorState.viewerWindowShown = [self isViewerOpen];
}

- (IBAction)detachComponent:(id)sender
{
  DEInsertionModel *result = self.currentContainerInsertionModel;

  [self trackUngroupingOfPatches:self.focus.selectedPatches inPatchContainer:self.currentContainer];
  NSArray<NSNumber *> *selectedPatches = [NSArray new];
  NSMutableArray<NSError *> *const outErrors = [NSMutableArray new];
  for (NSNumber *identifier in self.focus.selectedPatches) {
    NSError *outError = nil;
    result = [result modelByDeconstructingInstanceWithIdentifier:identifier.deIdentifierValue
                                                      mainLookup:self.modelController.mainLookup
                                               portValuesManager:self.modelController.portValuesManager
                                                outAddedPatchIDs:&selectedPatches
                                                    invalidError:&outError];
    if (outError) {
      [outErrors addObject:outError];
    }
  }
  result = [result insertionModelWithFocus:[DEEditorFocus graphPatches:selectedPatches.copy]];
  [_editor insertInsertionModel:result];
  // If we got errors, we should alert that some components couldn't be ungrouped
  if (outErrors.count > 0) {
    NSMutableString *const errorString = [NSMutableString new];
    for (NSError *outError in outErrors) {
      [errorString appendFormat:@"%@\n", outError.localizedDescription];
    }
    NSAlert *a = [NSAlert new];
    a.messageText = outErrors.count == 1
      ? NSLocalizedString(@"Component was not able to be ungrouped",
                          @"default copy for when ungroup component has one component that couldn't be ungrouped:")
      : NSLocalizedString(@"Some components were not able to be ungrouped",
                          @"default copy for when ungroup component has some components that couldn't be ungrouped:");
    a.informativeText = errorString;
    [a runModal];
  }
}

- (void)deleteMainComponents:(NSSet<DEComponent *> *)components
            withConfirmation:(BOOL)withConfirmation
       withConfirmationBlock:(void (^)())onConfirm
            priorityRenderer:(nullable DRRenderer *)priorityRenderer
{
  const auto *const instanceCounts = [self.modelController.composition countInstancesOfMainComponents:components];

  auto __weak weakSelf = self;
  NSArray<DEShowDeleteComponentConfirmationComponent *> *confirmationComponents =
    [components.allObjects map:^DEShowDeleteComponentConfirmationComponent *(DEComponent *component) {
      return [[DEShowDeleteComponentConfirmationComponent alloc]
             initWithName:component.name
        numberOfInstances:instanceCounts[component.prototype].unsignedIntegerValue];
    }];
  NSArray<NSNumber *> *componentIds = [components.allObjects map:^NSNumber *(DEComponent *component) {
    return @(component.identifier);
  }];

  void (^deleteBlock)(void) = ^{
    NSSet<NSNumber *> *deletedPatchIDs =
      [weakSelf.editor deleteMainComponentsWithIdentifiers:[NSSet setWithArray:componentIds]
                                          priorityRenderer:priorityRenderer];
    if (deletedPatchIDs == nil) {
      NSBeep();
    }
    if (onConfirm) {
      onConfirm();
    }
  };

  BOOL anyInstances = [confirmationComponents any:^BOOL(DEShowDeleteComponentConfirmationComponent *component) {
    return (component.numberOfInstances > 0);
  }];

  if (anyInstances) {
    DEShowDeleteComponentConfirmationAlert(confirmationComponents, self.view.window, ^(BOOL shouldDeleteComponent) {
      if (shouldDeleteComponent) {
        deleteBlock();
      }
    });
  } else {
    deleteBlock();
  }
}

#pragma mark - DEComponentNameDialogControllerDelegate

- (void)componentDialogDidCancel:(DEComponentNameDialogController *)dialogController
{
  [self dismissViewController:dialogController];
  if (self.editor.currentContainer) {
    [_editor removeItemsFromUnlinkInfoCollectionAfterContainer:self.editor.currentContainer];
  }
}

- (void)componentDialog:(DEComponentNameDialogController *)dialogController
  didConfirmComponentWithName:(NSString *)name
                   forPatchId:(DEIdentifier)patchId
                   forPurpose:(DEComponentDialogPurpose)purpose
{
  [self dismissViewController:dialogController];
  if (purpose == DEComponentDialogPurposeUnlink) {
    [self unlinkPatch:patchId withPatchName:name];
  } else {
    [self createComponentWithName:name];
  }
}

#pragma mark - Split state

- (DEEditorSplitState)splitState
{
  if (!self.canvasSplitViewItem.isCollapsed && !self.graphSplitViewItem.isCollapsed) {
    return DEEditorSplitStateMixed;
  } else if (!self.canvasSplitViewItem.isCollapsed) {
    return DEEditorSplitStateCanvasOnly;
  } else if (!self.graphSplitViewItem.isCollapsed) {
    return DEEditorSplitStatePatchGraphOnly;
  }
  DEReportMustFix(@"Unexpected state of canvas (%d) and graph (%d) collapsed items",
                  self.canvasSplitViewItem.isCollapsed,
                  self.graphSplitViewItem.isCollapsed);
  // we return mixed since this is defeintely the case that shouldn't happen, if it does we should debug it, not introduce unknown state
  return DEEditorSplitStateMixed;
}

// For cases when neighter canvas nor patch graph is focused, we want to route the event manually
- (void)canvasDrawingToolSelected:(DECanvasDrawingToolbarItem *)item
{
  switch (_lastFocusEditor) {
    case DEEditorLastActiveEditorPatchGraph:
      [self.patchEditorController canvasDrawingToolSelected:item];
      break;

    case DEEditorLastActiveEditorCanvas:
      [self.canvasController canvasDrawingToolSelected:item];
      break;

    case DEEditorLastActiveEditorUnknown:
      // we can't tell definitively who should act
      switch (self.splitState) {
        case DEEditorSplitStateCanvasOnly:
          // always interactive insertion
          [self.canvasController canvasDrawingToolSelected:item];
          break;
        case DEEditorSplitStatePatchGraphOnly:
        case DEEditorSplitStateMixed:
          [self.patchEditorController canvasDrawingToolSelected:item];
          break;
        default:
          DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEEditorSplitState, self.splitState);
          break;
      }
      break;
    default:
      DE_SWITCH_UNEXPECTED_VALUE_REPORT(DEEditorLastActiveEditor, _lastFocusEditor);
      break;
  }
}

- (void)insertionMenuControllerDidAddArtboard
{
  // Delegate to canvas so it can position it properly.
  [self.canvasInterface addScreenArtboard];
}

#pragma mark - Update suspended evaluators

- (BOOL)isCanvasOpen
{
  return !_canvasSplitViewItem.isCollapsed;
}

- (BOOL)isViewerOpen
{
  return _floatingViewerController.windowController.isOpen;
}

- (BOOL)remoteDeviceIsConnected
{
  return (
    nil !=
    [[DERemoteViewersManager sharedInstance] desiredDeviceForViewerOwner:_floatingViewerController.viewerController]);
}

#pragma mark - DEInsertionMenuControllerDelegate

- (BOOL)insertionMenuControllerShouldEnableArtboardInsertion:(DEInsertionMenuController *)controller
{
  return [self.modelController.composition isRoot:self.currentContainer.identifier];
}

- (BOOL)canEditCurrentContainer
{
  return [self.editor canEditModelInCurrentContainer];
}

#pragma mark - DEShareDestinationHandler

- (void)saveToDeviceShareDestinationProvider:(DESaveToDeviceShareDestinationProvider *)provider
                        didSaveToDestination:(DEShareDestination *)destination
{
  [self shareToDevice:destination];
}

- (void)mirrorToDevice:(DEShareDestination *)destination
{
}

- (BOOL)isFloatingViewerOpened
{
  return _floatingViewerController.viewerController != nil;
}

#pragma mark - DEPatchUpgradeControllerDelegate

- (void)patchUpgradeController:(DEPatchUpgradeController *)controller
               upgradedToModel:(DEInsertionModel *)upgradedModel
                upgradedStyles:(NSDictionary<NSString *, DEStyledSystemInfo *> *)upgradedStyles
{
  DLogDebug(@"Applying patch upgrade");

  DEUndoManager *undoManager = _undoManager;

  [undoManager beginUndoGroupingWithIdentifier:kDEUndoGroupIdentifierUpgrade];

  if (upgradedStyles.count) {
    [_styleLibrary upgradeStyles:upgradedStyles];
  }

  [_editor insertInsertionModel:upgradedModel];
  [undoManager endUndoGroupingWithIdentifier:kDEUndoGroupIdentifierUpgrade];

  // Restart engine after upgrading as upgrades could change patches in ways that
  // make them incompatible with their previous implementation, so starting over
  // is the best way to make sure things are consistent.
  [_engineBridge restartEngine:NULL];
}

#pragma mark - DEPatchUpgradePromptViewControllerDelegate

- (void)showUpgradeSheet:(DEUpgradeEntrypoint)entrypoint
{
  [_patchUpgradePromptViewController closeNotification:NO];
  [_certificateNotification moveDownWithExtraDisplacement:YES];
  [_patchUpgradeSheetViewController present:[_upgradeController compositionUpgradeViewModel] entrypoint:entrypoint];
  [self presentViewControllerAsSheet:_patchUpgradeSheetViewController];
}

- (void)closeNotificationView
{
  [_certificateNotification moveDownWithExtraDisplacement:YES];
}

- (NSView *)presentingViewForNotification
{
  return self.view;
}

#pragma mark - DELoginNotificationDelegate

- (NSView *)presentingViewForLoginNotification:(id<DELoginNotification>)notification
{
  return self.view;
}

#pragma mark - DEPatchUpgradeSheetViewControllerDelegate

- (void)performUpgradesWithUpgradeReferences:(NSSet<DEUpgradeReferences *> *)upgradeReferences
                                   andStyles:(NSDictionary<NSString *, DEStyledSystemInfo *> *)stylesToUpgrade
{
  DEInsertionModel *insertionModel = [DEInsertionModel upgradeComposition:_modelController.composition
                                                             patchLibrary:_modelController.patchLibrary
                                                         staticPortValues:_portValuesManager.staticPortValues
                                                           upgradedStyles:stylesToUpgrade
                                                    onlyUpgradeReferences:upgradeReferences
                                                     outUpgradeReferences:nil];
  [self patchUpgradeController:_upgradeController upgradedToModel:insertionModel upgradedStyles:stylesToUpgrade];

  // show upgrade review popover
  // this will be shown until the modelController notification that the document has been modified
  [_patchUpgradeReviewViewController present:upgradeReferences.count + stylesToUpgrade.count];
}

- (NSView *)presentingViewForSheet
{
  return self.view;
}

- (void)closeSheet
{
  [self dismissViewController:_patchUpgradeSheetViewController];
}

#pragma mark - DEPatchUpgradeReviewViewControllerDelegate

- (void)upgradeReviewPressedRevertChanges
{
  _localComponentsNewVersionsAvailable = YES;
  [_modelController.undoManager undo];
}

- (void)showUpgradeEditorStatus:(DEEditorStatusHostView *)editorStatus
{
  _localComponentsNewVersionsAvailable = NO;
  [self showEditorStatus:editorStatus];
}

- (void)closeUpgradeEditorStatus:(DEEditorStatusHostView *)editorStatus
{
  [self hideEditorStatus:editorStatus];
}

#pragma mark - DEPopoverDelegate

- (NSWindow *)detachableWindowForPopover:(NSPopover *)popover
{
  if (auto editableController =
        DESafeCastToClass(popover.contentViewController, DEComponentPopoverEditableViewController)) {
    NSWindow *window = [editableController detachableWindow];

    auto detachedControllerCopy =
      DESafeCastToClass(window.contentViewController, DEComponentPopoverEditableViewController);

    _detachedPopovers[@(detachedControllerCopy.componentIdentifier)] = detachedControllerCopy;
    return window;
  }
  DEReportMustFix(@"Only the DEComponentPopoverEditableViewController can be detached");
  return nil;
}

- (BOOL)popoverShouldDetach:(NSPopover *)popover
{
  return DESafeCastToClass(popover.contentViewController, DEComponentPopoverEditableViewController) != nil;
}

#pragma mark - DESystemPublishingWizardControllerDelegate

- (void)componentPublishingWizardDidRequestToClose:(DESystemPublishingWizardController *)controller
{
  if ([self.presentedViewControllers containsObject:controller]) {
    [self dismissViewController:controller];
  }
}

- (void)componentPublishingWizard:(DESystemPublishingWizardController *)controller
  didBeginPublishingSystemInfoModel:(DEComponentPublishingSystemInfoModel *)publishingSystemInfoModel
{
  DECReportMustFixIfNotMainThread();
  // Close the wizard before beginning upload.
  [self componentPublishingWizardDidRequestToClose:controller];
}

- (void)componentPublishingWizard:(DESystemPublishingWizardController *)controller
      didUpdatePublishingProgress:(DEComponentLibraryPublisherProgressModel *)progressModel
{
  DECReportMustFixIfNotMainThread();

  if (!_componentLibraryPublishProgressController) {
    _componentLibraryPublishProgressController = [DEProgressController new];
    _componentLibraryPublishProgressController.delegate = self;
    _componentLibraryPublishProgressController.parentWindow = self.view.window;
  }

  [_componentLibraryPublishProgressController updateProgress:progressModel.progress
                                                 withMessage:progressModel.titleString];
}

- (void)componentPublishingWizard:(DESystemPublishingWizardController *)controller
              didFinishPublishing:(DEComponentPublishingSystemInfoModel *)publishingSystemInfoModel
                        WithError:(nullable NSError *)error
{
  DECReportMustFixIfNotMainThread();
  [self _closeProgressView];

  if (error) {
    // Publish failed. Reset to previous model before
    _modelController.systemInfoModel = publishingSystemInfoModel;

    [self _showErrorAlertForComponentLibrary:error];
  } else {
    // If uploaded to store, trigger a resync of available libraries so that the store will include this update.
    if (auto *const destinationModel = publishingSystemInfoModel.destinationModel;
        destinationModel.publishToStore && destinationModel.storeDetailsModel != nil) {
      auto *const store = [DEComponentStoreManager sharedInstance];
      [store componentStoreSyncAllAvailableLibraries];
    }

    [self _showSuccessfulAlertForComponentLibrary:publishingSystemInfoModel];
  }
}

- (void)_closeProgressView
{
  [_componentLibraryPublishProgressController hideProgress];
}

#pragma mark - DEProgressControllerDelegate

- (void)progressControllerShouldCancel:(DEProgressController *)controller
{
  [_systemPublishingWizardController cancelPublishing];
}

- (void)_showErrorAlertForComponentLibrary:(nullable NSError *)error
{
  NSString *const alertTitle = NSLocalizedString(@"Publishing Error", nil);
  NSString *const alertDescription =
    NSLocalizedString(@"An error occurred when publishing your components. Please try again.", nil);

  NSAlert *errorAlert = [NSAlert new];
  [errorAlert setMessageText:alertTitle];
  [errorAlert setInformativeText:alertDescription];
  [errorAlert addButtonWithTitle:NSLocalizedString(@"Try again", nil)];
  [errorAlert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
  [errorAlert setAlertStyle:NSAlertStyleCritical];

  // Setup a text view in a scroll view to show the actual error.
  if (NSString *errorString = error.description; errorString.length) {
    NSTextView *const textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 280, CGFLOAT_MAX)];
    textView.font = [NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightThin];
    textView.editable = NO;
    textView.selectable = YES;
    textView.string = error.description;
    [textView sizeToFit];

    NSScrollView *const scrollView =
      [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 280, MIN(100, textView.frame.size.height))];
    scrollView.documentView = textView;

    errorAlert.accessoryView = scrollView;
  }

  const NSModalResponse response = [errorAlert runModal];

  if (response == NSAlertFirstButtonReturn) {
    // User pressed "Try again"
    [_systemPublishingWizardController retryPublishing];
  } else if (response == NSAlertSecondButtonReturn) {
    // User pressed "Cancel"
    // Set to nil to prevent in-flight or cancelled operations or progress updates from notifying.
    _systemPublishingWizardController = nil;
  }
}

- (void)_showSuccessfulAlertForComponentLibrary:(DEComponentPublishingSystemInfoModel *)systemInfoModel
{
  auto *const destinationModel = systemInfoModel.destinationModel;

  const BOOL userUploadedLocally = destinationModel.localExportDirectoryURL != nil;
  const BOOL userUploadedToComponentStore =
    destinationModel.publishToStore && destinationModel.storeDetailsModel != nil;
  const BOOL userUploadedToComponentStoreAndLocally = userUploadedLocally && userUploadedToComponentStore;

  NSAlert *successfulPublishAlert = [NSAlert new];
  NSString *const viewInStoreButtonTitle = NSLocalizedString(@"View in Component Store", nil);

  NSString *informativeText = @"";
  if (userUploadedToComponentStoreAndLocally) {
    informativeText = [NSString
      stringWithFormat:@"%@ has been published locally and to the Component Store.", systemInfoModel.detailsModel.name];
    [successfulPublishAlert addButtonWithTitle:viewInStoreButtonTitle];
  } else if (userUploadedToComponentStore) {
    informativeText =
      [NSString stringWithFormat:@"%@ has been published to the Component Store.", systemInfoModel.detailsModel.name];
    [successfulPublishAlert addButtonWithTitle:viewInStoreButtonTitle];
  } else if (userUploadedLocally) {
    informativeText = [NSString stringWithFormat:@"%@ has been published locally.", systemInfoModel.detailsModel.name];
  } else {
    DEReportMustFix(
      @"The user must have published locally, to the Component Store or both. But not neither. System info model: %@",
      systemInfoModel);
    return;
  }

  [successfulPublishAlert setMessageText:NSLocalizedString(@"Success!", nil)];
  [successfulPublishAlert
    addButtonWithTitle:NSLocalizedString(@"Done", @"Button title that dismisses a successful publishing alert")];
  [successfulPublishAlert setInformativeText:NSLocalizedString(informativeText, nil)];

  const NSModalResponse response = [successfulPublishAlert runModal];
  if (response == NSAlertFirstButtonReturn) {
    if (userUploadedToComponentStoreAndLocally || userUploadedToComponentStore) {
      // User pressed "View in Component Store".
      [DEWelcomeWindow showWelcomeWindowComponentStoreLibraryWithID:systemInfoModel.detailsModel.systemID];
    }
  }
  // Otherwise, the user pressed "Done".
  _systemPublishingWizardController = nil;
}

- (void)showErrorMessage:(NSString *)errorMessage
         informativeText:(nullable NSString *)informativeText
              alertStyle:(NSAlertStyle)alertStyle
{
  dispatch_async(dispatch_get_main_queue(), ^{
    NSAlert *alert = [NSAlert new];
    alert.messageText = errorMessage;
    if (informativeText.length) {
      alert.informativeText = informativeText;
    }
    alert.alertStyle = alertStyle;
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"Button title that dismisses a component publishing alert")];
    [alert runModal];
  });
}

#pragma mark - DELogTableControllerDelegate

- (void)logTableController:(DELogTableController *)controller didTapPatchAtPath:(DEPatchIndexPathModel *)patchPath
{
  DELogPatchLocation *const location = [_modelController locationOfPatchAtLogPath:patchPath];
  if (!location) {
    return;
  }
  // A path from the root enters its instances on the way; a main component on the canvas opens by itself.
  const diamond::engine::PatchIndexPath &path = patchPath.enginePatchIndexPath;
  const std::optional<diamond::engine::PatchIndexPath> instances = path.parent();
  DEPatchIndexPathModel *const instancePath = location.fromRoot && instances && !instances->empty()
    ? [DEPatchIndexPathModel modelWithEnginePatchIndexPath:*instances]
    : nil;
  [self.editor showPatches:@[ @(path.lastPatchID()) ] inContainer:location.container instancePath:instancePath];
}

#pragma mark - DEPreferencesObserver

- (NSArray<NSString *> *)preferenceKeysToObserve
{
  return @[
    kDEPreferenceCanvasPatchGraphSplitDirection,
    kDEPreferenceInvertZoomDirection,
  ];
}

- (void)preferenceDidUpdate:(NSString *)preference
{
  if ([preference isEqualToString:kDEPreferenceCanvasPatchGraphSplitDirection]) {
    _canvasPatchSplitViewController.direction = DEPreferences.canvasPatchGraphSplitDirection;
  } else if ([preference isEqualToString:kDEPreferenceInvertZoomDirection]) {
    _canvasController.invertedZoomDirection = DEPreferences.invertZoomDirection;
    _patchEditorController.invertedZoomDirection = DEPreferences.invertZoomDirection;
  }
}

#pragma mark - DEEditorBannerContainerViewControllerDelegate

- (void)bannerDidCalculateHeight:(CGFloat)height
{
  _primaryViewController.headerViewHeight = height;
  _primaryViewController.headerViewControllerVisible = height > 0;
  [_floatingViewerController invalidateFloatingViewerContainerBounds];
}

#pragma mark-- DEComponentUnlinkBannerViewDelegate

- (void)openUnlinkDialogForExternalComponents
{
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  NSArray<DEComponentUnlinkInfo *> *itemsToUnlink = [_editor getItemsToUnlink];

  [itemsToUnlink
    enumerateObjectsUsingBlock:^(DEComponentUnlinkInfo *_Nonnull obj, NSUInteger idx, BOOL *_Nonnull stop) {
      [names addObject:obj.instance.name];
    }];

  DEComponentNameDialogController *dialogController =
    [[DEComponentNameDialogController alloc] initWithComponentNames:names
                                                            patchId:itemsToUnlink.lastObject.instance.identifier
                                                 patchSelectionType:[self _currentSelectionType]
                                                            purpose:DEComponentDialogPurposeUnlink
                                                       patchLibrary:self.modelController.patchLibrary
                                                    modelController:self.modelController
                                                           delegate:self];

  [self presentViewControllerAsSheet:dialogController];
}

@end
