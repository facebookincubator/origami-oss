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

#import "DERendererTestUtils.h"

#import <XCTest/XCTest.h>

#import <DEDevice/DEDeviceInfo.h>
#import <DeviceClient/IDeviceClientFactory.h>
#import <Engine/core/engine.h>
#import <EngineAPI/basic_message_channel.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Model/DEPatchModel.h>
#import <Model/DEValue.h>
#import <Model/NSNumber+DEIdentifier.h>
#import <Renderer/DRRenderer.h>
#import <Renderer/DREvaluator.h>
#import <Renderer/DRGlobalEvaluator.h>
#import <Renderer/DRRendererEngineBridge.h>
#import <Renderer/DRRendererFactory.h>
#import <Renderer/DeviceClientFactoryImpl.h>
#import <diamond/dispatch/QueueApple.h>

using namespace diamond;
using namespace diamond::client;

NS_ASSUME_NONNULL_BEGIN

@interface DRTestEvaluator : NSObject

+ (instancetype)new NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;

- (instancetype)initWithEngine:(DEEngineBridge *)engine evaluatorID:(DEIdentifier)evaluatorID NS_DESIGNATED_INITIALIZER;

@property (nonatomic, readonly) DREvaluator *evaluator;

@end

@implementation DRTestEvaluator {
  std::shared_ptr<diamond::engine::IRendererBridge> _rb;
  RendererServerChannel::Ptr _localEngineChannel;
  RendererClientChannel::Ptr _localRendererClientChannel;
  DRRendererEngineBridge *_rendererEngineBridge;
}

- (instancetype)initWithEngine:(DEEngineBridge *)engineBridge evaluatorID:(DEIdentifier)evaluatorID
{
  self = [super init];
  if (self) {
    IDeviceClientFactory::is_test = true;
    diamond::client::apple::DeviceClientFactoryImpl::registerFactory();

    _rb = engineBridge.engine->rendererBridgeForEvaluatorID(evaluatorID);
    _localEngineChannel = std::make_shared<RendererServerChannel>();
    auto engineCallbackQueue = diamond::dispatch::QueueApple::create("com.facebook.engine.callback",
                                                                     diamond::dispatch::IQueue::Type::Serial,
                                                                     {
                                                                       .marked = true,
                                                                     });
    _localRendererClientChannel = std::make_shared<RendererClientChannel>(engineCallbackQueue);

    _localEngineChannel->connect(_localRendererClientChannel);
    _localRendererClientChannel->connect(_localEngineChannel);

    _rb->addChannel(_localEngineChannel);

    _rendererEngineBridge =
      [[DRRendererEngineBridge alloc] initWithChannel:_localRendererClientChannel
                                          engineQueue:engineBridge.engineQueue
                                  engineCallbackQueue:std::move(engineCallbackQueue)
                                          renderQueue:dispatch_queue_create("com.facebook.test.render", NULL)];

    auto deviceClient = IDeviceClientFactory::createDeviceClient(DeviceClientType::Test, nullptr);
    _evaluator = [[DREvaluator alloc] initWithRendererBridge:_rendererEngineBridge deviceClient:deviceClient];
  }
  return self;
}

- (void)dealloc
{
  _evaluator = nil;

  _rb->removeChannel(_localEngineChannel);
  [_rendererEngineBridge disconnect];
  _localRendererClientChannel->disconnect();
  _localEngineChannel->disconnect();
}

@end

@interface DRRenderer (TestUtils)
- (void)updateWithTime:(CGFloat)time;
@end

@interface DETestRenderer ()
@end

@implementation DETestRenderer {
  DRTestEvaluator *_testEvaluator;
  DEEngineBridge *_editorEngineBridge;
  DEIdentifier _evaluatorID;

  DEDeviceInfo *_device;
  DEPatchModel *_previewPatch;
}

+ (instancetype)rendererWithDeviceSize:(CGSize)size scale:(CGFloat)scale
{
  NSMutableDictionary *serialized = [NSMutableDictionary new];
  serialized[@"key"] = @"generic.test.device";
  serialized[@"displayName"] = @"Test Device";
  serialized[@"screenSize"] = @[ @(size.width), @(size.height) ];
  serialized[@"screenScale"] = @(scale);
  serialized[@"platform"] = @"agnostic";
  return [self rendererWithDeviceInfo:[[DEDeviceInfo alloc] initWithSerializedRepresentation:serialized]];
}

+ (instancetype)rendererWithDeviceInfo:(DEDeviceInfo *)info
{
  return [self rendererWithDeviceInfo:info engineBridge:nil];
}

+ (instancetype)rendererWithDeviceInfo:(DEDeviceInfo *)info engineBridge:(nullable DEEngineBridge *)engineBridge
{
  DETestRenderer *renderer = [[self alloc] init];
  if (!renderer) {
    return nil;
  }

  renderer->_device = [info copy];

  if (engineBridge) {
    renderer->_editorEngineBridge = engineBridge;
  } else {
    renderer->_editorEngineBridge = [DEEngineBridge newForExecution];
  }

  [renderer _createEvaluator];

  return renderer;
}

#pragma mark - Renderer Creation

- (void)_createEvaluator
{
  _evaluatorID = diamond::engine::DefaultEvaluatorID;

  [_editorEngineBridge setDeviceInfo:_device completion:NULL];

  _testEvaluator = [[DRTestEvaluator alloc] initWithEngine:_editorEngineBridge evaluatorID:_evaluatorID];
}

- (DREvaluator *)evaluator
{
  return _testEvaluator.evaluator;
}

- (DRRenderStateInspector *)renderStateInspector
{
  if (DRRenderStateInspector *renderStateInspector = _testEvaluator.evaluator.renderStateInspector) {
    return renderStateInspector;
  }
  NSLog(@"Wait for a frame to render before accessing the render state inspector.");
  abort();
}

#pragma mark - Values And Root

- (void)setValuesForPorts:(NSDictionary<NSNumber *, DEValue *> *)portValues
{
  [_editorEngineBridge setValuesForPorts:portValues completion:NULL];
}

- (void)setCurrentContainer:(DEPatchContainer *)currentContainer
{
  [_editorEngineBridge updatePatch:currentContainer completion:NULL];
}

NS_ASSUME_NONNULL_END

@end
