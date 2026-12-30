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

#import "DRPreview.h"

#import <DEDevice/DEDeviceInfo.h>
#import <EngineBridge/DEEngineBridge.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Log/DLog.h>
#import <Model/DEComposition.h>
#import <Model/DEModelWireModel.h>
#import <Model/DEPatchAndValuesModel.h>
#import <Model/DEPatchModel.h>
#import <Model/DEResourceInfo.h>
#import <Model/DEResourceInfo+Utils.h>
#import <Renderer/DREvaluator.h>
#import <Renderer/DRRenderer.h>
#import <Renderer/DRRendererEngineBridge.h>
#import <Renderer/DRRendererFactory.h>
#import <RendererBase/DRImage.h>
#import <RendererBase/DRMediaManager.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <Utils/NSFileWrapper+PathDictionary.h>
#import <Utils/NSURL+TempDirectory.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wswitch-default"

#import <DeviceClient/IDeviceClientFactory.h>
#import <Engine/core/engine.h>
#import <EngineAPI/basic_message_channel.h>
#import <EngineAPI/wire_transaction_serialization.h>
#import <diamond/dispatch/QueueApple.h>
#import <diamond/foundation/flatbuffers_verifier.h>
#import <diamond/foundation/graph_generated.h>

#pragma clang diagnostic pop

static const int64_t kDefaultCallbackWaitingTimeInSeconds = (NSEC_PER_SEC * 10);

typedef void (^DEResponseBlock_t)(diamond::engine::WireEditorResponse);

@interface DRPreviewImplementation : NSObject
- (void)cleanupCache;
- (void)previewWithURL:(NSURL *)compositionURL completion:(void (^)(DRImage *_Nullable))completionBlock;
- (void)previewRootOfComposition:(DEComposition *)composition
                          values:(NSDictionary<NSNumber *, DEValue *> *)valuesForPorts
                       resources:(nullable NSArray<DEResourceInfo *> *)resources
                          device:(DEDeviceInfo *)device
                      completion:(void (^)(DRImage *_Nullable))completionBlock;
- (void)preparePreviewWithURL:(NSURL *)url completion:(void (^)(BOOL, NSString *_Nullable))completion;
- (void)drawPreviewInContext:(CGContextRef)context
                    withSize:(CGSize)deviceSize
                       scale:(CGFloat)deviceScale
                  completion:(void (^)(void))completionBlock;
@property (nonatomic, readonly, strong) DRRenderer *renderer;
@end

@implementation DRPreviewImplementation {
  diamond::RendererServerChannel::Ptr _localEngineChannel;
  diamond::RendererClientChannel::Ptr _localRendererClientChannel;
  DEEngineBridge *_engineBridge;
  DRRendererEngineBridge *_rendererEngineBridge;
  diamond::EditorClientChannel::Ptr _ourSideChannel;
  NSURL *_cacheDirectoryURL;
  DREvaluator *_evaluator;
  DRRenderer *_renderer;
  dispatch_queue_t _rendererQueue;
}

- (instancetype)initWithRendererQueue:(nullable dispatch_queue_t)rendererQueue
{
  self = [super init];
  if (!self) {
    return nil;
  }
  _rendererQueue = rendererQueue;

  // Create the default cache directory that we will use, if we do not get another one from the engine that exists on this device.
  _cacheDirectoryURL = [NSURL randomTempDirWithError:nil];
  if (_cacheDirectoryURL == nil) {
    return nil;
  }

  [self _createLocalEngineAndRenderer];
  return self;
}

- (instancetype)init
{
  return [self initWithRendererQueue:nil];
}

- (void)cleanupCache
{
  [[NSFileManager defaultManager] removeItemAtURL:_cacheDirectoryURL error:nil];
}

- (void)_deserializeComposition:(NSURL *)compositionURL completion:(void (^)(BOOL, NSString *_Nullable))completion
{
  [self _configureEngineInitialState];

  // Load the composition into the engine
  NSError *error = nil;
  NSFileWrapper *fileWrapper = [[NSFileWrapper alloc] initWithURL:compositionURL
                                                          options:NSFileWrapperReadingImmediate
                                                            error:&error];
  if (error) {
    completion(NO, nil);
    return;
  }

  NSDictionary *serialized = [fileWrapper recursiveTransformToSerializedWithBaseURL:compositionURL];
  [_engineBridge
    loadFromSerializedRepresentation:serialized
                        documentType:nil
                         resetOnLoad:YES
        additionalForcedUpgradeBlock:nil
                      withCompletion:^(DEFileMetadata *fileMetadata,
                                       DEComposition *composition,
                                       DEDeviceInfo *device,
                                       DIdentifierDictionary<DEValue *> *rootValues,
                                       DIdentifierDictionary<DEResourceInfo *> *rootResources,
                                       NSDictionary<NSString *, DEComponentAndValues *> *documentComponentsAndValues,
                                       NSDictionary<NSString *, DEStyledSystemInfo *> *systemStyles,
                                       NSDictionary<id, id> *_Nullable oldEditorData,
                                       NSArray<NSError *> *warnings,
                                       NSError *loadError) {
                        if (loadError) {
                          completion(NO, nil);
                          return;
                        }

                        NSString *deviceKey = oldEditorData[@"selectedDevice"] ?: nil;
                        completion(YES, deviceKey);
                      }];
}

- (void)_buildResourceRequests:(nullable NSArray<DEResourceInfo *> *)resources completion:(DEResponseBlock_t)completion
{
  // Add resources to request group
  dispatch_group_t requestGroup = dispatch_group_create();

  // Notify engine of all resources on the current model
  for (DEResourceInfo *info in resources) {
    dispatch_group_enter(requestGroup);
    [_engineBridge uploadResourceInfo:info
                      replacingOpaque:DEIdentifierInvalid
                           completion:^(DEResourceInfo *) {
                             dispatch_group_leave(requestGroup);
                           }];
  }

  // Wait for all async jobs to complete before continuing
  dispatch_group_notify(requestGroup, dispatch_get_main_queue(), ^{
    completion({});
  });
}

- (void)_renderComposition:(DEComposition *)composition
                    values:(NSDictionary<NSNumber *, DEValue *> *)valuesForPorts
                 resources:(nullable NSArray<DEResourceInfo *> *)resources
                    device:(DEDeviceInfo *)device
                completion:(void (^)(BOOL))completion
{
  // Retrieve resource cache path if patch has resources
  if (resources.count > 0) {
    NSURL *resourceCacheURL = [resources[0].urlsForType[@(DEResourceInfoURLTypeFile)] URLByDeletingLastPathComponent];
    _cacheDirectoryURL = resourceCacheURL;
    _renderer.mediaManager.cacheDirectoryURL = resourceCacheURL;
  }

  [self _configureEngineInitialStateWithDeviceInfo:device];

  auto __weak weakSelf = self;
  __block BOOL completionRan = NO;

  // Add resources
  [self
    _buildResourceRequests:resources
                completion:^(diamond::engine::WireEditorResponse) {
                  // Add patch
                  if (auto strongSelf1 = weakSelf) {
                    [strongSelf1->_engineBridge
                      updatePatch:composition.root
                       completion:^(const diamond::engine::WireEditorResponse &) {
                         // Add document components
                         if (auto strongSelf2 = weakSelf) {
                           [strongSelf2->_engineBridge
                             addOrUpdateDocumentComponents:composition.legacyDocumentComponents
                               andRemoveDocumentComponents:nil
                                                completion:^(const diamond::engine::WireEditorResponse &) {
                                                  // Add external components
                                                  if (auto strongSelf3 = weakSelf) {
                                                    [strongSelf3->_engineBridge
                                                      addOrUpdateExternalComponents:composition.legacyExternalComponents
                                                        andRemoveExternalComponents:nil
                                                                         completion:^(
                                                                           const diamond::engine::WireEditorResponse
                                                                             &) {
                                                                           // Add values
                                                                           if (auto strongSelf4 = weakSelf) {
                                                                             [strongSelf4->_engineBridge
                                                                               setValuesForPorts:valuesForPorts
                                                                                      completion:^(
                                                                                        const diamond::engine::
                                                                                          WireEditorResponse &) {
                                                                                        if (!completionRan) {
                                                                                          completion(YES);
                                                                                          completionRan = YES;
                                                                                        }
                                                                                      }];
                                                                           }
                                                                         }];
                                                  }
                                                }];
                         }
                       }];
                  }
                }];
}

- (void)previewWithURL:(NSURL *)compositionURL completion:(void (^)(DRImage *_Nullable))completionBlock
{
  [self _deserializeComposition:compositionURL
                     completion:^(BOOL isPreviewAvailable, NSString *_Nullable deviceKey) {
                       if (isPreviewAvailable) {
                         // Explicitly retain self so that it will persist until we are done generating the preview.
                         [self->_renderer getPreviewFromRoot:^(DRImage *_Nullable preview) {
                           completionBlock(preview);
                           [self cleanupCache];
                         }];
                       } else {
                         completionBlock(nil);
                         [self cleanupCache];
                       }
                     }];
}

- (void)previewRootOfComposition:(DEComposition *)composition
                          values:(NSDictionary<NSNumber *, DEValue *> *)valuesForPorts
                       resources:(nullable NSArray<DEResourceInfo *> *)resources
                          device:(DEDeviceInfo *)device
                      completion:(void (^)(DRImage *_Nullable))completionBlock
{
  [self _renderComposition:composition
                    values:valuesForPorts
                 resources:resources
                    device:device
                completion:^(BOOL isPreviewAvailable) {
                  if (isPreviewAvailable) {
                    // Explicitly retain self so that it will persist until we are done generating the preview.
                    [self->_renderer getPreviewFromRootFirstSublayer:^(DRImage *_Nullable preview) {
                      completionBlock(preview);
                    }];
                  } else {
                    completionBlock(nil);
                  }
                }];
}

- (void)preparePreviewWithURL:(NSURL *)url completion:(void (^)(BOOL, NSString *_Nullable))completion
{
  [self _deserializeComposition:url completion:completion];
}

- (void)drawPreviewInContext:(CGContextRef)context
                    withSize:(CGSize)deviceSize
                       scale:(CGFloat)deviceScale
                  completion:(void (^)(void))completionBlock
{
  // Update device info and wait for it to commit
  [_engineBridge beginTransaction];
  DEDeviceInfo *deviceInfo = [self _updatedDeviceInfo:deviceSize scale:deviceScale];
  [_engineBridge setDeviceInfo:deviceInfo completion:NULL];
  dispatch_semaphore_t waitForCompletion = dispatch_semaphore_create(0);
  [_engineBridge commitTransactionWithCompletion:^{
    dispatch_semaphore_signal(waitForCompletion);
  }];
  dispatch_semaphore_wait(waitForCompletion, dispatch_time(DISPATCH_TIME_NOW, kDefaultCallbackWaitingTimeInSeconds));

  // Draw
  [_renderer drawPreviewInContext:context completion:completionBlock];
}

- (void)_configureRenderer:(DRRenderer *)renderer
{
  _renderer = renderer;
  _renderer.shouldHandleMediaPlaybackAndCapture = NO;
  _renderer.isPreview = YES;
  // Use iPhone 7 as default preview renderer size
  _renderer.screenSize = CGSizeMake(375, 667);
  _renderer.screenScale = 2.0;
  _renderer.mediaManager.cacheDirectoryURL = _cacheDirectoryURL;
}

- (void)_createLocalEngineAndRenderer
{
  _engineBridge = [DEEngineBridge newForExecution];

  const auto &rb = [_engineBridge rendererBridgeForEvaluator:diamond::DefaultEvaluatorID];

  _localEngineChannel = std::make_shared<diamond::RendererServerChannel>();

  auto engineCallbackQueue = diamond::dispatch::QueueApple::create("com.facebook.engine.callback",
                                                                   diamond::dispatch::IQueue::Type::Serial,
                                                                   {
                                                                     .marked = true,
                                                                   });
  _localRendererClientChannel = std::make_shared<diamond::RendererClientChannel>(engineCallbackQueue);

  _localEngineChannel->connect(_localRendererClientChannel);
  _localRendererClientChannel->connect(_localEngineChannel);

  rb->addChannel(_localEngineChannel);
  _rendererEngineBridge = [[DRRendererEngineBridge alloc] initWithChannel:_localRendererClientChannel
                                                              engineQueue:_engineBridge.engineQueue
                                                      engineCallbackQueue:std::move(engineCallbackQueue)
                                                              renderQueue:_rendererQueue];

  using namespace diamond::client;
  _evaluator = [[DREvaluator alloc]
    initWithRendererBridge:_rendererEngineBridge
              deviceClient:IDeviceClientFactory::createDeviceClient(DeviceClientType::Preview, nullptr)];
  _evaluator.isForPreview = YES;
  _evaluator.selfishlyUtilizeEngineForFPS = YES; // TODO: Needed?

  auto __weak weakSelf = self;
  [DRRendererFactory createRendererOfClass:[DRRendererFactory preferredRendererClass]
                             withEvaluator:_evaluator
                                completion:^(DRRenderer *_Nullable renderer) {
                                  if (renderer) {
                                    [weakSelf _configureRenderer:renderer];
                                  }
                                }];
}

- (void)_configureEngineInitialState
{
  // Use default device info
  [self _configureEngineInitialStateWithDeviceInfo:[self _updatedDeviceInfo:CGSizeMake(375, 667) scale:2.0]];
}

- (void)_configureEngineInitialStateWithDeviceInfo:(DEDeviceInfo *)deviceInfo
{
  [_engineBridge beginTransaction];

  // Mark as a preview engine
  [_engineBridge setConfig:diamond::engine::ConfigKeys::PREVIEW
                     value:diamond::engine::Unstructured(diamond::engine::Integer(true))
                completion:NULL];

  // Set the cache path
  [_engineBridge setResourceCachePath:_cacheDirectoryURL completion:NULL];

  // Set device info
  [_engineBridge setDeviceInfo:deviceInfo completion:NULL];

  // Commit and wait before continuing
  dispatch_semaphore_t waitForCompletion = dispatch_semaphore_create(0);
  [_engineBridge commitTransactionWithCompletion:^{
    dispatch_semaphore_signal(waitForCompletion);
  }];
  dispatch_semaphore_wait(waitForCompletion, dispatch_time(DISPATCH_TIME_NOW, kDefaultCallbackWaitingTimeInSeconds));
}

- (DEDeviceInfo *)_updatedDeviceInfo:(CGSize)screenSize scale:(CGFloat)screenScale
{
  _renderer.screenSize = screenSize;
  _renderer.screenScale = screenScale;

  return [DEDeviceInfo genericDeviceWithName:@"Preview" scale:screenScale screenSize:screenSize deviceIdentifier:nil];
}

@end

#pragma mark - DRPreview

@implementation DRPreview {
  DRPreviewImplementation *_previewImpl;
  dispatch_queue_t _renderQueue;
  BOOL _previewAvailable;
}

- (instancetype)init
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _renderQueue = dispatch_queue_create("com.facebook.Diamond.ql.render", NULL);

  return self;
}

- (DRPreviewImplementation *)_previewImplementation
{
  if (!_previewImpl) {
    _previewImpl = [[DRPreviewImplementation alloc] initWithRendererQueue:_renderQueue];
  }
  return _previewImpl;
}

+ (void)previewWithURL:(NSURL *)url completion:(void (^)(DRImage *_Nullable))completionBlock
{
  DRPreviewImplementation *impl = [[DRPreviewImplementation alloc] init];
  [impl previewWithURL:url
            completion:^(DRImage *image) {
              if (impl) {
                // HACK: Keep a strong reference to make sure retained until done.
              }
              completionBlock(image);
            }];
}

+ (void)previewWithURL:(NSURL *)url
                 queue:(dispatch_queue_t)queue
            completion:(void (^)(DRImage *_Nullable))completionBlock
{
  DRPreviewImplementation *impl = [[DRPreviewImplementation alloc] init];
  dispatch_async(queue, ^{
    [impl previewWithURL:url
              completion:^(DRImage *image) {
                if (impl) {
                  // HACK: Keep a strong reference to make sure retained until done.
                }
                completionBlock(image);
              }];
  });
}

+ (void)previewRootOfComposition:(DEComposition *)composition
                          values:(NSDictionary<NSNumber *, DEValue *> *)valuesForPorts
                       resources:(nullable NSArray<DEResourceInfo *> *)resources
                          device:(DEDeviceInfo *)device
                      completion:(void (^)(DRImage *_Nullable))completionBlock
{
  dispatch_queue_t renderQueue = dispatch_queue_create("com.facebook.Diamond.ql.render", NULL);
  DRPreviewImplementation *impl = [[DRPreviewImplementation alloc] initWithRendererQueue:renderQueue];

  [impl previewRootOfComposition:composition
                          values:valuesForPorts
                       resources:resources
                          device:device
                      completion:^(DRImage *image) {
                        if (impl) {
                          // HACK: Keep a strong reference to make sure retained until done.
                        }
                        completionBlock(image);
                      }];
}

- (nullable NSString *)preparePreviewWithURL:(NSURL *)url
{
  dispatch_semaphore_t waitForCompletion = dispatch_semaphore_create(0);
  __block BOOL isPreviewAvailable_ = NO;
  __block NSString *deviceKey_;

  [[self _previewImplementation] preparePreviewWithURL:url
                                            completion:^(BOOL isPreviewAvailable, NSString *_Nullable deviceKey) {
                                              isPreviewAvailable_ = isPreviewAvailable;
                                              deviceKey_ = deviceKey;
                                              dispatch_semaphore_signal(waitForCompletion);
                                            }];
  // For Quick Look we need to wait for the file to be fully read.
  dispatch_semaphore_wait(waitForCompletion, dispatch_time(DISPATCH_TIME_NOW, kDefaultCallbackWaitingTimeInSeconds));
  _previewAvailable = isPreviewAvailable_;
  return deviceKey_;
}

- (BOOL)drawPreviewInContextSync:(CGContextRef)context withSize:(CGSize)size
{
  if (_previewImpl && _previewAvailable) {
    dispatch_semaphore_t waitForCompletion = dispatch_semaphore_create(0);
    [[self _previewImplementation] drawPreviewInContext:context
                                               withSize:size
                                                  scale:1.0
                                             completion:^{
                                               dispatch_semaphore_signal(waitForCompletion);
                                             }];
    // For Quick Look we need to wait for the preview to be fully generated.
    dispatch_semaphore_wait(waitForCompletion, dispatch_time(DISPATCH_TIME_NOW, kDefaultCallbackWaitingTimeInSeconds));
    return YES;
  }
  return NO;
}

- (BOOL)loadCompositionAndPrepareSync:(NSURL *)compositionURL
{
  // Step enough frames to allow resources to load and videos to reliably render.
  const NSUInteger stepFrameCount = 30;

  __block BOOL success = NO;
  dispatch_semaphore_t waitForCompletion = dispatch_semaphore_create(0);
  [[self _previewImplementation] _deserializeComposition:compositionURL
                                              completion:^(BOOL deserializeSuccess, NSString *_Nullable deviceKey) {
                                                if (deserializeSuccess) {
                                                  [self->_previewImpl.renderer
                                                    updateRendererForPreview:^{
                                                      success = YES;
                                                      dispatch_semaphore_signal(waitForCompletion);
                                                    }
                                                    bySteppingNumberOfFrames:stepFrameCount];
                                                } else {
                                                  dispatch_semaphore_signal(waitForCompletion);
                                                }
                                              }];
  dispatch_semaphore_wait(waitForCompletion, dispatch_time(DISPATCH_TIME_NOW, kDefaultCallbackWaitingTimeInSeconds));

  return success;
}

- (nullable DRView *)rendererView
{
  return [self _previewImplementation].renderer.outputView;
}

@end
