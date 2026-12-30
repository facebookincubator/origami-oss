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

#import "DECanvasStateRenderersView.h"

#import <DEDevice/DEDeviceInfo.h>
#import <DEReportObjC/DEReportObjC.h>
#import <DYDesktop/DYView.h>
#import <DYLayout/DYLayout.h>
#import <EngineBridge/DEEngineBridge.h>
#import <Model/DECanvasStateModel.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Utils/DSetterDefines.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Map.h>
#import <folly/container/F14Set.h>

#import "DECanvasComponentStyle.h"
#import "DECanvasResponder.h"
#import "DECanvasScreenView.h"
#import "DECanvasStateViewController.h"

NS_ASSUME_NONNULL_BEGIN

/// Struct to contain all the properties we need for each state.
struct _StateRendererProps {
  DECanvasStateViewController *vc = nil;
  DYNode *stateNode = nil;
};

inline bool operator==(const CGRect &a, const CGRect &b)
{
  return CGRectEqualToRect(a, b);
}

#pragma mark - DECanvasStateRenderersView

@implementation DECanvasStateRenderersView {
  DYContainer *_root;
  DYView *_rootView;

  DEEngineBridge *_engineBridge;
  __weak id<DECanvasResponder> _canvasResponder;
  CGFloat _zoomLevel;
  NSArray<DECanvasStateModel *> *_canvasStates;
  folly::F14FastMap<DEIdentifier, CGRect> _canvasStateFrames;
  DEDeviceInfo *_device;
  DECanvasComponentStyle *_style;
  NSArray<NSNumber *> *_calloutLayers;
  DEPatchIndexPathModel *_topObservedInstancePath;
  BOOL _isLiveZooming;

  BOOL _statesNeedUpdate;
  folly::F14FastMap<DEIdentifier, _StateRendererProps> _stateRendererProps;
}

- (instancetype)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame:frameRect];
  if (self) {
    _zoomLevel = 1.; // Reasonable default to avoid division by zero.
    self.clipsToBounds = NO;

    _rootView = [DYView new];
    _rootView.clipsToBounds = NO;
    _root = [DYContainer newWithView:_rootView];
    _root.origin = [DYPosition Zero];
    _root.size = [DYSize fromCGSize:frameRect.size];
    [self addSubview:_rootView];
  }
  return self;
}

- (nullable NSView *)hitTest:(NSPoint)aPoint
{
  // Ignore hits to this view itself or root view, allow those to pass-through.
  NSView *const hit = [super hitTest:aPoint];
  return (hit != self && hit != _rootView) ? hit : nil;
}

- (void)setFrame:(NSRect)frame
{
  [super setFrame:frame];
  _root.size = [DYSize fromCGSize:frame.size];
}

#pragma mark - Updates

- (void)layout
{
  [super layout];

  if (_statesNeedUpdate) {
    [self _updateStates];
    _statesNeedUpdate = NO;
  }
}

- (void)_setStatesNeedUpdate
{
  if (!_statesNeedUpdate) {
    _statesNeedUpdate = YES;
    [self setNeedsLayout];
  }
}

- (void)_updateStates
{
  // Track which are referenced so we know which need to be removed.
  folly::F14FastSet<DEIdentifier> referencedCanvasStateIDs;

  for (DECanvasStateModel *const canvasState in _canvasStates) {
    const DEIdentifier canvasStateID = canvasState.stateID;
    referencedCanvasStateIDs.emplace(canvasStateID);

    const CGRect stateFrame = folly::get_default(_canvasStateFrames, canvasStateID, CGRectNull);
    const BOOL stateFrameFound = !CGRectIsNull(stateFrame);

    // Will get or create the item in the map.
    auto &stateProps = _stateRendererProps[canvasStateID];

    // Create view controller, if necessary
    if (stateProps.vc == nil) {
      stateProps.vc = [DECanvasStateViewController new];
    }

    // Configure view controller
    if (auto *vc = stateProps.vc) {
      vc.engineBridge = _engineBridge;
      vc.canvasResponder = _canvasResponder;
      vc.zoomLevel = _zoomLevel;
      vc.canvasState = canvasState;
      vc.rendererFrame = stateFrameFound ? (CGRect) {.size = stateFrame.size} : CGRectZero;
      vc.device = _device;
      vc.borderColor = [_style borderColorForState:canvasState];
      vc.calloutLayers = _calloutLayers;
      vc.topObservedInstancePath = _topObservedInstancePath;
      vc.isLiveZooming = _isLiveZooming;
    } else {
      DEReportMustFix(@"Expected to have DECanvasStateViewController for canvas state.");
    }

    // Create node, if necessary
    if (stateProps.stateNode == nil) {
      // Configure node
      if (auto *const view = stateProps.vc.view) {
        stateProps.stateNode = [DYNode newWithView:view];
        [_root addChild:stateProps.stateNode];
      } else {
        DEReportMustFix(@"Unable to get view for DECanvasStateViewController.");
      }
    }

    // Configure node
    if (auto *const node = stateProps.stateNode) {
      node.enable = stateFrameFound;
      if (stateFrameFound) {
        node.origin = [DYPosition fromCGPoint:stateFrame.origin];
        node.size = [DYSize fromCGSize:stateFrame.size];
      }
    } else {
      DEReportMustFix(@"Expected to have DYNode for canvas state.");
    }
  }

  // Remove anything related to no longer referenced canvas states.
  for (auto it = _stateRendererProps.begin(); it != _stateRendererProps.end();) {
    if (referencedCanvasStateIDs.contains(it->first)) {
      // Was referenced so leave alone.
      ++it;
    } else {
      // Not referenced so remove it.
      [_root removeChild:it->second.stateNode];
      it = _stateRendererProps.erase(it);
    }
  }

  [_root layoutIfNeeded];
}

#pragma mark - Setters

- (void)setEngineBridge:(nullable DEEngineBridge *)engineBridge
{
  DSetterReturnIfEqualObjects(_engineBridge, engineBridge);
  _engineBridge = engineBridge;
  [self _setStatesNeedUpdate];
}

- (void)setCanvasResponder:(id<DECanvasResponder>)canvasResponder
{
  DSetterReturnIfEqualObjects(_canvasResponder, canvasResponder);
  _canvasResponder = canvasResponder;
  [self _setStatesNeedUpdate];
}

- (void)setZoomLevel:(CGFloat)zoomLevel
{
  DSetterReturnIfSameValue(_zoomLevel, zoomLevel);
  _zoomLevel = zoomLevel;
  [self _setStatesNeedUpdate];
}

- (void)setCanvasStates:(NSArray<DECanvasStateModel *> *)canvasStates
{
  DSetterReturnIfEqualObjects(_canvasStates, canvasStates);
  _canvasStates = canvasStates;
  [self _setStatesNeedUpdate];
}

- (void)setCanvasStateFrames:(folly::F14FastMap<DEIdentifier, CGRect>)canvasStateFrames
{
  DSetterReturnIfSameValue(_canvasStateFrames, canvasStateFrames);
  _canvasStateFrames = canvasStateFrames;
  [self _setStatesNeedUpdate];
}

- (void)setDevice:(nullable DEDeviceInfo *)device
{
  DSetterReturnIfEqualObjects(_device, device);
  _device = device;
  [self _setStatesNeedUpdate];
}

- (void)setStyle:(DECanvasComponentStyle *)style
{
  DSetterReturnIfEqualObjects(_style, style);
  _style = style;
  [self _setStatesNeedUpdate];
}

- (void)setCalloutLayers:(nullable NSArray<NSNumber *> *)calloutLayers
{
  DSetterReturnIfEqualObjects(_calloutLayers, calloutLayers);
  _calloutLayers = calloutLayers;
  [self _setStatesNeedUpdate];
}

- (void)setTopObservedInstancePath:(nullable DEPatchIndexPathModel *)topObservedInstancePath
{
  DSetterReturnIfEqualObjects(_topObservedInstancePath, topObservedInstancePath);
  _topObservedInstancePath = topObservedInstancePath;
  [self _setStatesNeedUpdate];
}

- (void)setIsLiveZooming:(BOOL)isLiveZooming
{
  DSetterReturnIfSameValue(_isLiveZooming, isLiveZooming);
  _isLiveZooming = isLiveZooming;
  [self _setStatesNeedUpdate];
}

#pragma mark - Outputs

- (nullable DRRenderer *)rendererForStateID:(DEIdentifier)stateID
{
  return folly::get_default(_stateRendererProps, stateID).vc.renderer;
}

@end

NS_ASSUME_NONNULL_END
