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

#import "DEValueObservingRenderer.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EditorAnalytics/DEAnalyticsManager.h>
#import <EditorLib/DEModelController.h>
#import <EngineBridge/DEEngineValueObserverContext.h>
#import <EngineTypeAdapter/objc_collections_interop.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <Model/DELogMessage.h>
#import <Model/DEModelWireModel.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Model/DEValue+WireDefs.h>
#import <Renderer/DRDisplayLink.h>
#import <Renderer/DRGlobalEvaluator.h>
#import <Renderer/DRRendererEngineBridge.h>
#import <folly/container/F14Set.h>

using namespace diamond;

@interface DEValueObservingRenderer ()

@end

@implementation DEValueObservingRenderer {
  DRGlobalEvaluator *_globalEvaluator;
  DRDisplayLink *_displayLink;
  std::optional<BOOL> _isRunning; // No state yet, or started/stopped
}

- (instancetype)initWithEvaluatorID:(DEIdentifier)evaluatorID modelController:(DEModelController *)modelController
{
  self = [super init];
  if (self) {
    auto analyticsManager = std::make_shared<diamond::client::analytics::DEAnalyticsManager>();
    _globalEvaluator = [DRGlobalEvaluator globalEvaluatorForEngine:modelController.engineBridge
                                                       evaluatorID:evaluatorID
                                                  analyticsManager:analyticsManager];
    _modelController = modelController;
  }
  return self;
}

- (void)dealloc
{
  [self stopRunning];
}

- (DREvaluator *)evaluator
{
  return _globalEvaluator.evaluator;
}

- (void)updateWithLayersResponse:(const diamond::engine::WireGetLayersResponse &)r
                     renderState:(const diamond::engine::RenderState &)renderState
{
  // Ignored
}

- (diamond::engine::FrameNumber)frameNumber
{
  // for now, default to 1.
  return 1;
}

- (void)requestsHaveFinishedForFrame:(int64_t)frameNumber
{
  // Ignored
}

- (BOOL)shouldHandleMediaPlaybackAndCapture
{
  return NO;
}

- (const diamond::engine::TimedAssetInfoMap)timedAssetInfos
{
  return {};
}

- (const diamond::engine::MapViewOutputMap)mapViewOutputs
{
  return {};
}

- (const diamond::engine::AudioMeteringInfoMap)audioMeteringInfos
{
  return {};
}

- (const diamond::engine::AudioStreamingInfoMap)audioStreamingInfos
{
  return {};
}

- (const diamond::engine::DetectedFeatureMap)detectedFeatures
{
  return {};
}

- (void)updateWithSounds:(const diamond::engine::PlayingSounds &)sounds
{
}

- (void)updateWithHaptics:(const diamond::engine::ReadyAndPlayingHaptics &)sounds
{
}

- (void)updateWithMediaCaptures:(const diamond::engine::MediaCaptures &)mediaCaptures
{
}

- (void)updateWithImageDetectorRequests:
  (const folly::F14FastMap<diamond::engine::PatchIndexPath, diamond::engine::ImageDetectorRequest> &)
    imageDetectorRequests
{
}

- (void)updateWithAudioMeteringRequests:(const folly::F14FastSet<PatchIndexPath> &)audioMeteringRequests
{
}

- (void)updateNeedsPhotoLibrary:(BOOL)needsPhotoLibrary
{
}

- (void)updateNeedsGPS:(BOOL)needsGPS
{
}

- (void)updateWithMouseCursor:(const diamond::engine::MouseCursorInfo &)mouseCursorInfo
{
}

- (void)updateOpenURL:(NSString *)urlString
{
}

- (void)evaluatorDidSendFrameRequests
{
  /*
   This is usually called on a background thread! Be careful about thread safety please.
   */
  if (!_isRunning.has_value()) {
    // If we have never started running, then something is wrong, so report and return.
    DEReportMustFix(
      @"This should only happen after startRunning has been called. Otherwise, we won't pair this with a stopObservingExecution request.");
    return;
  } else if (!_isRunning.value()) {
    // We stopped running, so just ignore.
    return;
  }

  auto testCompletionBlock = self.test_valuesUpdatedCompletion;
  self.test_valuesUpdatedCompletion = nil;

  DEEngineValueObserverContext *observerContext = self.valueObserverContext;
  if (observerContext) {
    if (auto modelController = self.modelController) {
      [_globalEvaluator.evaluator.rendererEngineBridge
        observeExecutionWithEvaluatorID:observerContext.evaluatorID
                           instancePath:observerContext.instancePath
              portsToSendFullLoopValues:observerContext.fullLoopPorts
                              loopIndex:observerContext.loopIndex
           completionForBackgroundQueue:^(const std::shared_ptr<const WireRendererResponse> &evaluatorResponse) {
             const auto &response = evaluatorResponse->observeExecutionResponse;

             // Turn wire values into DEValues for the editor
             DIdentifierDictionary<DEValue *> *values =
               DIdentifierDictionaryWriter(response.portValues, [](const std::pair<engine::ID, engine::Value> &pair) {
                 return std::pair<DEIdentifier, id>(pair.first, [DEValue valueWithWireValue:pair.second]);
               });

             NSArray<NSNumber *> *removedValues =
               NSArrayWriter(response.removedValues, [](const DEIdentifier identifier) { return @(identifier); });

             NSSet<NSNumber *> *loopedPortIDs =
               NSSetWriter(response.loopedPortIDs, [](const DEIdentifier identifier) { return @(identifier); });

             DIdentifierDictionary<NSArray<DEValue *> *> *fullLoopValues = DIdentifierDictionaryWriter(
               response.fullLoopValues,
               [](const std::pair<engine::ID, engine::Loop> &pair) -> std::pair<DEIdentifier, id> {
                 NSArray *loopValues =
                   NSArrayWriter(pair.second, [](const engine::Value &v) { return [DEValue valueWithWireValue:v]; });
                 return {pair.first, loopValues};
               });

             DIdentifierDictionary<NSNumber *> *patchLoopCounts = DIdentifierDictionaryWriter(
               response.patchLoopCounts,
               [](const std::pair<engine::ID, engine::LoopCount> &pair) -> std::pair<DEIdentifier, NSNumber *> {
                 return {pair.first, [NSNumber numberWithInteger:pair.second]};
               });

             DIdentifierDictionary<NSNumber *> *layerLoopCounts = DIdentifierDictionaryWriter(
               response.layerLoopCounts,
               [](const std::pair<engine::ID, engine::LoopCount> &pair) -> std::pair<DEIdentifier, NSNumber *> {
                 return {pair.first, [NSNumber numberWithInteger:pair.second]};
               });

             // Transform these std::vectors to NSArrays
             NSArray<DEConnectionModel *> *backwardsEdges =
               NSArrayWriter(response.backwardsEdges, connectionModelFromWireConnection);
             NSArray<NSNumber *> *errorPatches =
               NSArrayWriter(response.errorPatches, [](const engine::ID &patchID) { return @(patchID); });

             NSArray<DELogMessage *> *logMessages =
               NSArrayWriter(response.consoleLogMessages, [](const engine::WireConsoleMessage msg) {
                 return [[DELogMessage alloc]
                   initWithPatchPath:[DEPatchIndexPathModel modelWithEnginePatchIndexPath:msg.patchPath]
                             message:toNSString(msg.message)
                               value:toNSString(msg.value)
                             logType:msg.type
                               frame:msg.frame
                                time:msg.time
                           loopIndex:msg.loopIndex
                           valueType:msg.valueType.empty() ? nil : toNSString(msg.valueType)];
               });

             // Process any evaluation times that were returned
             DIdentifierDictionary<NSNumber *> *evaluationTimes = DIdentifierDictionaryWriter(
               response.evaluationTimes, [](const std::pair<engine::ID, engine::Float> &pair) {
                 return std::pair<DEIdentifier, id>(pair.first, [NSNumber numberWithDouble:pair.second]);
               });

             [modelController observedEvaluatorDidExecuteWithPortValues:values
                                                          removedValues:removedValues
                                                          loopedPortIDs:loopedPortIDs
                                                         fullLoopValues:fullLoopValues
                                                        patchLoopCounts:patchLoopCounts
                                                        layerLoopCounts:layerLoopCounts
                                                           forContainer:observerContext.containerID
                                                         backwardsEdges:backwardsEdges
                                                           errorPatches:errorPatches
                                                            logMessages:logMessages
                                                        evaluationTimes:evaluationTimes
                                                             completion:testCompletionBlock];
           }];
    }
  }
}

- (void)startRunning:(DRDisplayLink *)displayLink
{
  if (_displayLink) { // Can only be added to one display link
    return;
  }

  _displayLink = displayLink;
  [_displayLink addRenderer:self];
  _isRunning = YES;
}

- (void)stopRunning
{
  if (!_displayLink) {
    return;
  }

  [_displayLink removeRenderer:self];
  _displayLink = nil;
  [_globalEvaluator.evaluator.rendererEngineBridge stopObservingExecution];
  _isRunning = NO;
}

- (BOOL)isRunning
{
  return _isRunning.value_or(false);
}

- (BOOL)needsRendererReset
{
  return NO;
}

@end
