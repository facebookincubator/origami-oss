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

#import "DEAllConnectionsView.h"

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#import <DEView/DEView.h>
#import <DesktopUIUtils/NSBezierPath+DEAdditions.h>
#import <EditorLib/DEEditorFocus+Constructors.h>
#import <EditorLib/DEStyle.h>
#import <Model/DEConnectionModel.h>
#import <OrigamiStyles/DEColor.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DSetterDefines.h>
#import <ViewUtils/DELayerUtils.h>

const CGFloat kClickBuffer = 5.0;

@interface DEAllConnectionsView () <DEPortPositionObserver>

@property (nonatomic) DEIdentifier selectedPort;

@end

static void _processPathElement(void *info, const CGPathElement *element);

@implementation DEAllConnectionsView {
  NSArray<CAShapeLayer *> *_connectionLayers;
  NSArray<NSDictionary<NSString *, id> *> *_preparedLayoutAnimationStates;
  NSPoint _lastClickedPoint;
  CGRect _lastDraggedRectangle;
  BOOL _considerLastDraggedRectangle;
  BOOL _showValueInspectorOnLayout;
}

- (void)prepareForLayoutAnimation
{
  NSMutableArray<NSDictionary<NSString *, id> *> *states = [NSMutableArray new];
  for (CAShapeLayer *layer in _connectionLayers) {
    CAShapeLayer *visibleLayer = DESafeCastToClass(layer.presentationLayer, CAShapeLayer) ?: layer;
    CGPathRef visiblePath = visibleLayer.path;
    id _Nullable path = visiblePath == nil ? nil : (__bridge_transfer id _Nullable)CGPathCreateCopy(visiblePath);
    [states addObject:@{
      @"path" : path ?: NSNull.null,
      @"bounds" : [NSValue valueWithRect:visibleLayer.bounds],
      @"position" : [NSValue valueWithPoint:visibleLayer.position],
    }];
  }
  _preparedLayoutAnimationStates = [states copy];
}

- (void)animatePreparedLayoutWithDuration:(NSTimeInterval)duration
{
  [self layoutSubtreeIfNeeded];
  [self layout];

  NSUInteger connectionCount = std::min(_connectionLayers.count, _preparedLayoutAnimationStates.count);
  CAMediaTimingFunction *timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
  for (NSUInteger index = 0; index < connectionCount; index++) {
    CAShapeLayer *layer = _connectionLayers[index];
    NSDictionary<NSString *, id> *state = _preparedLayoutAnimationStates[index];
    NSMutableArray<CAAnimation *> *animations = [NSMutableArray new];

    id oldPath = state[@"path"];
    CGPathRef currentPath = layer.path;
    if (oldPath != NSNull.null && currentPath != nil) {
      CABasicAnimation *pathAnimation = [CABasicAnimation animationWithKeyPath:@"path"];
      pathAnimation.fromValue = oldPath;
      pathAnimation.toValue = (__bridge id _Nullable)currentPath;
      [animations addObject:pathAnimation];
    }

    CABasicAnimation *boundsAnimation = [CABasicAnimation animationWithKeyPath:@"bounds"];
    boundsAnimation.fromValue = state[@"bounds"];
    boundsAnimation.toValue = [NSValue valueWithRect:layer.bounds];
    [animations addObject:boundsAnimation];

    CABasicAnimation *positionAnimation = [CABasicAnimation animationWithKeyPath:@"position"];
    positionAnimation.fromValue = state[@"position"];
    positionAnimation.toValue = [NSValue valueWithPoint:layer.position];
    [animations addObject:positionAnimation];

    CAAnimationGroup *animation = [CAAnimationGroup animation];
    animation.animations = animations;
    animation.duration = duration;
    animation.timingFunction = timingFunction;
    [layer addAnimation:animation forKey:@"DEPatchLayoutAnimation"];
  }
  _preparedLayoutAnimationStates = nil;
}

- (void)cancelPreparedLayoutAnimation
{
  _preparedLayoutAnimationStates = nil;
}

- (instancetype)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame:frameRect];
  if (!self) {
    return nil;
  }

  _connectionLayers = @[];
  self.userInteractionEnabled = NO;
  _considerLastClickedPoint = NO;
  _considerLastDraggedRectangle = NO;
  _showValueInspectorOnLayout = NO;

  return self;
}

- (CGRect)boundsForLineFrom:(CGPoint)from to:(CGPoint)to
{
  CGFloat lineWidth = [DEStyle connectionLineWidth];
  CGPoint d = CGPointMake(to.x - from.x, to.y - from.y);
  CGFloat length = sqrt(d.x * d.x + d.y * d.y);
  return CGRectMake(0, -lineWidth / 1, length, lineWidth / 1);
}

- (CATransform3D)transformForLineFrom:(CGPoint)from to:(CGPoint)to
{
  CGFloat theta = atan2(to.y - from.y, to.x - from.x);
  return CATransform3DMakeRotation(theta, 0, 0, 1);
}

- (BOOL)_connectionIsLooped:(DEConnectionModel *)connection
{
  const BOOL loopedFrom = [_loopedPorts containsObject:@(connection.fromPort)];
  if (loopedFrom) {
    return YES;
  }

  const BOOL loopedTo = [_loopedPorts containsObject:@(connection.toPort)];
  if (loopedTo) {
    return YES;
  }

  return NO;
}

- (BOOL)_connectionIsHidden:(DEConnectionModel *)connection
{
  if (!_hideInsertedConnections) {
    return NO;
  }
  // Only hide if this connection isn't going to an already inserted patch
  return [_insertedPatches containsObject:@(connection.fromPatch)] &&
    [_insertedPatches containsObject:@(connection.toPatch)];
}

- (NSColor *)_connectionColor:(DEConnectionModel *)connection isLooped:(BOOL)isLooped
{
  if (_highlightBackwardsEdges && [_backwardsEdges containsObject:connection]) {
    // Backwards connection
    return deColorOr([DEColor strokeRedSecondary], [NSColor fbeConnectionError]);
  } else if ([_errorPatches containsObject:@(connection.fromPatch)]) {
    // Error connection
    return [NSColor fbeConnectionError];
  } else if ([_highlightedConnectionForRectIntersection isEqual:connection] ||
             [_highlightedConnection isEqual:connection]) {
    // Highlighted connection
    return [NSColor fbeBigSurBlueColor];
  } else if ([_selectedPatches containsObject:@(connection.fromPatch)] ||
             [_selectedPatches containsObject:@(connection.toPatch)] || _selectedPort == connection.fromPort ||
             _selectedPort == connection.toPort) {
    // Connection to/from selected patch
    if (isLooped) {
      return deColorOr([[DEColor strokePatchConnectionLoop] colorWithAlphaComponent:1.],
                       [NSColor fbeConnectionLoopSelected]);
    } else {
      return deColorOr([[DEColor strokePatchConnection] colorWithAlphaComponent:1.], [NSColor deConnectionSelected]);
    }
  } else {
    // Default colors, based on whether looped.
    if (isLooped) {
      return deColorOr([[DEColor strokePatchConnectionLoop] colorWithAlphaComponent:.5],
                       [NSColor fbeConnectionLoopColor]);
    } else {
      return deColorOr([[DEColor strokePatchConnection] colorWithAlphaComponent:0.5], [NSColor deConnection]);
    }
  }
}

- (void)setConnections:(NSArray<DEConnectionModel *> *)connections
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_connections, connections);

  _connections = [connections copy];

  [self setNeedsLayout];
}

- (void)portLocationsChanged
{
  [self setNeedsLayout];
}

- (void)setSelectedPatches:(NSArray<NSNumber *> *)selectedPatches
{
  if (selectedPatches == _selectedPatches || [_selectedPatches isEqual:selectedPatches]) {
    return;
  }

  _selectedPatches = [selectedPatches copy];

  [self setNeedsLayout];
}

- (void)setSelectedPort:(DEIdentifier)selectedPort
{
  DSetterReturnIfSameValue(selectedPort, _selectedPort);

  _selectedPort = selectedPort;

  [self setNeedsLayout];
}

- (void)setBackwardsEdges:(NSArray<DEConnectionModel *> *)backwardsEdges
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_backwardsEdges,
                                                                                        backwardsEdges);

  _backwardsEdges = [backwardsEdges copy];

  [self setNeedsLayout];
}

- (void)setErrorPatches:(NSArray<NSNumber *> *)errorPatches
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_errorPatches, errorPatches);

  _errorPatches = [errorPatches copy];

  [self setNeedsLayout];
}

- (void)setLoopedPorts:(NSSet<NSNumber *> *)loopedPorts
{
  DSetterReturnIfEqualPointers_DOES_NOT_CHECK_OBJECT_EQUALITY_AND_SHOULD_RARELY_BE_USED(_loopedPorts, loopedPorts);

  _loopedPorts = [loopedPorts copy];

  [self setNeedsLayout];
}

- (void)setInsertedPatches:(NSArray<NSNumber *> *)insertedPatches
{
  DSetterReturnIfEqualObjects(_insertedPatches, insertedPatches);
  _insertedPatches = insertedPatches;
  [self setNeedsLayout];
}

- (void)setHideInsertedConnections:(BOOL)hideInsertedConnections
{
  DSetterReturnIfSameValue(_hideInsertedConnections, hideInsertedConnections);
  _hideInsertedConnections = hideInsertedConnections;
  [self setNeedsLayout];
}

- (void)setHighlightBackwardsEdges:(BOOL)highlightBackwardsEdges
{
  DSetterReturnIfSameValue(_highlightBackwardsEdges, highlightBackwardsEdges);

  _highlightBackwardsEdges = highlightBackwardsEdges;

  [self setNeedsLayout];
}

- (void)setConnectionStyle:(DEConnectionStyle)connectionStyle
{
  DSetterReturnIfSameValue(_connectionStyle, connectionStyle);

  _connectionStyle = connectionStyle;

  [self setNeedsLayout];
}

- (void)setPatchEditorView:(DEPatchEditorView *)patchEditorView
{
  DSetterReturnIfSameValue(_patchEditorView, patchEditorView);
  [_patchEditorView removePortPositionObserver:self];
  _patchEditorView = patchEditorView;
  [_patchEditorView addPortPositionObserver:self];
}

- (void)portPositionsChanged
{
  [self setNeedsLayout];
}

- (void)layout
{
  NSInteger delta = _connectionLayers.count - _connections.count;
  if (delta > 0) {
    for (NSInteger i = 0; i < delta; i++) {
      [_connectionLayers[_connectionLayers.count - i - 1] removeFromSuperlayer];
    }
    _connectionLayers = [_connectionLayers subarrayWithRange:NSMakeRange(0, _connections.count)];
  } else if (delta < 0) {
    NSMutableArray<CAShapeLayer *> *newNodes = [NSMutableArray new];
    for (NSInteger i = _connectionLayers.count; i < _connections.count; i++) {
      CAShapeLayer *l = [CAShapeLayer layer];
      [l de_disableActions];
      l.anchorPoint = CGPointMake(0, 0.5);
      [self.layer addSublayer:l];
      [newNodes addObject:l];
    }
    _connectionLayers = [_connectionLayers arrayByAddingObjectsFromArray:newNodes];
  }

  const auto &portLocations = [self.patchEditorView portLocationsInPatchEditor];
  _highlightedConnectionForRectIntersection = nil;
  BOOL shouldClearHighlightedConnectionForRectInsertion =
    NO; // this is used if the patch intersects multiple connections, we should clear highlighted connection color
  CAShapeLayer *currentlyHighlightedConnectionForRectInsertion;

  for (NSInteger i = 0; i < _connections.count; i++) {
    DEConnectionModel *c = _connections[i];

    const BOOL looped = [self _connectionIsLooped:c];
    if ([self _connectionIsHidden:c]) {
      continue;
    }

    NSColor *connectionColor = [self _connectionColor:c isLooped:looped];

    CAShapeLayer *l = _connectionLayers[i];

    l.backgroundColor = [NSColor clearColor].CGColor;
    l.lineWidth = [DEStyle connectionLineWidth];
    l.strokeColor = connectionColor.CGColor;
    l.fillColor = [NSColor clearColor].CGColor;

    const auto &fromIt = portLocations.find(c.fromPort);
    const auto &toIt = portLocations.find(c.toPort);
    if (fromIt == portLocations.end() || toIt == portLocations.end()) {
      if (!l.hidden) {
        l.hidden = YES;
      }
      continue;
    }
    if (l.hidden) {
      l.hidden = NO;
    }

    const auto &from = fromIt->second;
    const auto &to = toIt->second;

    const CGFloat width = to.x - from.x;
    const CGFloat height = to.y - from.y;

    CGPathRef path = nil;

    if ((_connectionStyle == DEConnectionStyleCurved) || (_connectionStyle == DEConnectionStyleAnimated)) {
      path = DECreateCurvedBezierBetweenPoints(from, to, YES);
    } else if (_connectionStyle == DEConnectionStyleCatenary) {
      path = DECreateCatenaryBetweenPoints(from, to, kDECatenaryLengthFactor, YES);
    } else {
      CGMutablePathRef linePath = CGPathCreateMutable();
      CGPathMoveToPoint(linePath, NULL, 0.0, -(height / 2.0));
      CGPathAddLineToPoint(linePath, NULL, width, (height / 2.0));
      path = linePath;
    }

    l.path = path;
    l.bounds = [self boundsForLineFrom:from to:to];
    l.position = CGPointMake(from.x, from.y + (height / 2.0) - (l.lineWidth / 2.0));

    // detect if the path (with buffer) has been clicked
    if (_considerLastClickedPoint && [self isClickWithinPath:path atPosition:l.position]) {
      _patchEditorView.focus = [DEEditorFocus graph];
      // send message to show popover for this connection
      if (_showValueInspectorOnLayout) {
        _highlightedConnection = c;
        [_patchEditorView showValueInspectorForConnection:c atPoint:_lastClickedPoint];
        _showValueInspectorOnLayout = NO;
      }
      _considerLastClickedPoint = NO;
    }

    // detect if the path intersects the last dragged patch
    if (_considerLastDraggedRectangle && [self doesLastDraggedRectangleIntersectPath:path atPosition:l.position]) {
      if (!shouldClearHighlightedConnectionForRectInsertion) {
        _patchEditorView.focus = [DEEditorFocus graph];
        _highlightedConnection = nil;
        _highlightedConnectionForRectIntersection = c;
        shouldClearHighlightedConnectionForRectInsertion = YES;
        currentlyHighlightedConnectionForRectInsertion = l;
      } else {
        // if this patch intersects multiple connections, clear out the highlight
        // even though the highlighted connection is technically deterministic, it won't be clear to the user why
        _highlightedConnectionForRectIntersection = nil;
        // clear the current highlight
        currentlyHighlightedConnectionForRectInsertion.strokeColor = connectionColor.CGColor;
        // don't check the logic anymore to improve performance, once we know it intersects multiple, we no longer need to check for intersections on this layout pass
        _considerLastDraggedRectangle = NO;
      }
    }

    CGPathRelease(path);
  }
  _considerLastDraggedRectangle = NO;
}

- (BOOL)isClickWithinPath:(CGPathRef)path atPosition:(CGPoint)position
{
  CGPathRef hitPath =
    CGPathCreateCopyByStrokingPath(path, NULL, kClickBuffer * 2, kCGLineCapRound, kCGLineJoinRound, 0);
  CGPoint transformedClickPoint = {_lastClickedPoint.x - position.x, _lastClickedPoint.y - position.y};
  BOOL isClickWithinPath = CGPathContainsPoint(hitPath, NULL, transformedClickPoint, false);
  CGPathRelease(hitPath);
  return isClickWithinPath;
}

- (BOOL)doesLastDraggedRectangleIntersectPath:(CGPathRef)path atPosition:(CGPoint)position
{
  // draw a bounding rect for the line
  // if this bounding rect is outside the last dragged rect, return NO
  // if this bounding rect is completely inside the last dragged rect, return YES
  const CGRect pathBoundingBox = CGPathGetBoundingBox(path);
  const CGRect transformedLastDraggedRectangle = CGRectMake(_lastDraggedRectangle.origin.x - position.x,
                                                            _lastDraggedRectangle.origin.y - position.y,
                                                            _lastDraggedRectangle.size.width,
                                                            _lastDraggedRectangle.size.height);

  if (!CGRectIntersectsRect(transformedLastDraggedRectangle, pathBoundingBox)) {
    return NO;
  }
  if (CGRectContainsRect(transformedLastDraggedRectangle, pathBoundingBox)) {
    return YES;
  }

  // each connection style has a different type of bezier curve so we adapt to this
  // straight connections will generally be more efficient since they have less points to consider
  if ((_connectionStyle == DEConnectionStyleCurved) || (_connectionStyle == DEConnectionStyleAnimated) ||
      (_connectionStyle == DEConnectionStyleCatenary)) {
    CGFloat pattern[1];
    pattern[0] = 30.0;
    CGPathRef hitPath = CGPathCreateCopyByDashingPath(path, NULL, 0, pattern, 1);
    NSMutableArray<NSValue *> *bezierPoints = [NSMutableArray array];
    CGPathApply(hitPath, (__bridge void *)bezierPoints, _processPathElement);
    CGPathRelease(hitPath);

    for (NSValue *value in bezierPoints) {
      if (CGRectContainsPoint(transformedLastDraggedRectangle, value.pointValue)) {
        return YES;
      }
    }
  } else {
    NSMutableArray<NSValue *> *bezierPoints = [NSMutableArray array];
    CGPathApply(path, (__bridge void *)bezierPoints, _processPathElement);

    if (bezierPoints.count == 2) {
      return [self rectContainsLine:transformedLastDraggedRectangle
                         startPoint:bezierPoints[0].pointValue
                           endPoint:bezierPoints[1].pointValue];
    }
  }

  return NO;
}

- (BOOL)rectContainsLine:(CGRect)rect startPoint:(CGPoint)lineStart endPoint:(CGPoint)lineEnd
{
  // follows the formula for line intersection from wikipedia: https://en.wikipedia.org/wiki/Line%E2%80%93line_intersection
  BOOL (^linesIntersect)(CGPoint, CGPoint, CGPoint, CGPoint) =
    ^BOOL(CGPoint line1Start, CGPoint line1End, CGPoint line2Start, CGPoint line2End) {
      const CGFloat x1 = line1Start.x;
      const CGFloat y1 = line1Start.y;
      const CGFloat x2 = line1End.x;
      const CGFloat y2 = line1End.y;
      const CGFloat x3 = line2Start.x;
      const CGFloat y3 = line2Start.y;
      const CGFloat x4 = line2End.x;
      const CGFloat y4 = line2End.y;
      const CGFloat d = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4);

      if (d == 0) {
        return NO;
      }

      CGFloat q = (x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4);
      const CGFloat t = q / d;

      q = (x2 - x1) * (y1 - y3) - (y2 - y1) * (x1 - x3);
      const CGFloat u = q / d;

      if (t < 0 || t > 1 || u < 0 || u > 1) {
        return NO;
      }

      return YES;
    };

  // check for 4 possible intersections of these lines representing the top, right, bottom, left edges of the rectangle
  return (linesIntersect(lineStart,
                         lineEnd,
                         CGPointMake(rect.origin.x, rect.origin.y),
                         CGPointMake(rect.origin.x + rect.size.width, rect.origin.y)) // top
          || linesIntersect(lineStart,
                            lineEnd,
                            CGPointMake(rect.origin.x + rect.size.width, rect.origin.y),
                            CGPointMake(rect.origin.x + rect.size.width, rect.origin.y + rect.size.height)) // right
          || linesIntersect(lineStart,
                            lineEnd,
                            CGPointMake(rect.origin.x, rect.origin.y + rect.size.height),
                            CGPointMake(rect.origin.x + rect.size.width, rect.origin.y + rect.size.height)) // bottom
          || linesIntersect(lineStart,
                            lineEnd,
                            CGPointMake(rect.origin.x, rect.origin.y),
                            CGPointMake(rect.origin.x, rect.origin.y + rect.size.height))); // left
}

- (void)selectCableAtPoint:(NSPoint)point
{
  _lastClickedPoint = point;
  _showValueInspectorOnLayout = YES;
  _considerLastClickedPoint = YES;
  [self setNeedsLayout];
}

- (void)highlightCableIfIntersectsRectangle:(CGRect)patchRect
{
  _lastDraggedRectangle = patchRect;
  _considerLastDraggedRectangle = YES;
  [_patchEditorView closeValueInspectorIfOpenWhileDraggingPatch];
  [self setNeedsLayout];
}

- (void)updateWithFocus:(nullable DEEditorFocus *)focus
{
  if (focus.target == DEEditorFocusTargetInputPortDot || focus.target == DEEditorFocusTargetOutputPortDot ||
      focus.target == DEEditorFocusTargetInputPortValue) {
    self.selectedPort = focus.selectedPort;
    self.selectedPatches = @[];
  } else {
    self.selectedPort = DEIdentifierInvalid;
    self.selectedPatches = focus.selectedPatches ?: @[];
  }
}

@end

static void _processPathElement(void *info, const CGPathElement *element)
{
  NSMutableArray<NSValue *> *array = (__bridge NSMutableArray<NSValue *> *)info;
  switch (element->type) {
    case kCGPathElementMoveToPoint:
    case kCGPathElementAddLineToPoint:
    case kCGPathElementAddCurveToPoint: {
      CGPoint point = element->points[0];
      [array addObject:[NSValue valueWithPoint:point]];
      break;
    }
    case kCGPathElementAddQuadCurveToPoint:
    case kCGPathElementCloseSubpath:
    default:
      break;
  }
}
