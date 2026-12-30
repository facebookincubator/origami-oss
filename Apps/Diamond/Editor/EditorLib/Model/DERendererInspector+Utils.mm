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

#import "DERendererInspector+Utils.h"

#import <Model/DECanvasStateModel.h>
#import <Utils/NSArray+DAdditions.h>

@implementation DERendererInspector (Utils)

+ (instancetype)newWithInspector:(DRRenderStateInspector *)inspector
          rootRendererIdentifier:(DEIdentifier)rootRendererIdentifier
                    canvasStates:(NSArray<DECanvasStateModel *> *)canvasStates
{
  DECanvasStateModel *canvasState =
    [canvasStates de_firstObjectPassingTest:^BOOL(DECanvasStateModel *obj, NSUInteger idx, BOOL *stop) {
      return (obj.renderRootIdentifier == rootRendererIdentifier);
    }];

  return [[self.class alloc] initWithInspector:inspector
                        rootRendererIdentifier:rootRendererIdentifier
                                 resizableSize:canvasState ? canvasState.resizableSize : CGSizeZero];
}

#pragma mark - Search

- (DRIdentifier)findParentOfLayerWithIdentifier:(DRIdentifier)identifier
{
  return [self.inspector findParentOfLayerWithIdentifier:identifier];
}

- (const diamond::engine::RenderLayer &)findRenderLayerMustCheckIfValid:(DRIdentifier)patch
                                                              loopIndex:(NSUInteger)loopIndex
{
  return [self.inspector findRenderLayerMustCheckIfValid:patch loopIndex:loopIndex];
}

#pragma mark - Hit Testing

- (NSArray<DEPatchIndexPathModel *> *)
  hitTestLayerPatchAndAncestorsForEditing:(CGPoint)point
                              parentLayer:(DRIdentifier)parent
                                loopIndex:(NSUInteger)loopIndex
                              passingTest:(BOOL (^_Nullable)(const diamond::engine::PatchIndexPath &path))filter
{
  return [self.inspector hitTestLayerPatchAndAncestorsForEditing:point
                                                     parentLayer:parent
                                                       loopIndex:loopIndex
                                                  rootIdentifier:self.rootRendererIdentifier
                                                        rootSize:self.resizableSize
                                                     passingTest:filter];
}

- (NSArray<NSArray<DEPatchIndexPathModel *> *> *)
  hitTestLayerPatchAndAncestorsForEditingInRect:(CGRect)rect
                                    parentLayer:(DRIdentifier)parent
                                      loopIndex:(NSUInteger)loopIndex
                                    passingTest:(BOOL (^_Nullable)(const diamond::engine::PatchIndexPath &path))filter
{
  return [self.inspector hitTestLayerPatchAndAncestorsForEditingInRect:rect
                                                           parentLayer:parent
                                                             loopIndex:loopIndex
                                                        rootIdentifier:self.rootRendererIdentifier
                                                              rootSize:self.resizableSize
                                                           passingTest:filter];
}

#pragma mark - Geometry

- (CGPoint)convertPointToRoot:(CGPoint)point
{
  return [self.inspector convertPointToRoot:point
                             rootIdentifier:self.rootRendererIdentifier
                                   rootSize:self.resizableSize];
}

- (CGPoint)convertPoint:(CGPoint)point toLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
{
  return [self.inspector convertPoint:point
                          toLayerPath:layerPath
                       rootIdentifier:self.rootRendererIdentifier
                             rootSize:self.resizableSize];
}

- (CGPoint)convertPoint:(CGPoint)point
            toLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
             relativeTo:(const diamond::engine::Point &)relativeTo
{
  return [self.inspector convertPoint:point
                          toLayerPath:layerPath
                           relativeTo:relativeTo
                       rootIdentifier:self.rootRendererIdentifier
                             rootSize:self.resizableSize];
}

- (CGRect)convertRect:(CGRect)rect toLayerPatch:(DRIdentifier)patch loopIndex:(NSUInteger)loopIndex
{
  return [self.inspector convertRect:rect
                        toLayerPatch:patch
                           loopIndex:loopIndex
                      rootIdentifier:self.rootRendererIdentifier
                            rootSize:self.resizableSize];
}

- (CGRect)boundingRectForLayerPatch:(DRIdentifier)patch loopIndex:(NSUInteger)loopIndex
{
  return [self.inspector boundingRectForLayerPatch:patch
                                         loopIndex:loopIndex
                                    rootIdentifier:self.rootRendererIdentifier
                                          rootSize:self.resizableSize];
}

- (CGRect)boundingRectForLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
{
  return [self.inspector boundingRectForLayerPath:layerPath
                                   rootIdentifier:self.rootRendererIdentifier
                                         rootSize:self.resizableSize];
}

- (CGRect)boundingRectForLayerPatches:(NSArray<NSNumber *> *)patches
{
  return [self.inspector boundingRectForLayerPatches:patches
                                      rootIdentifier:self.rootRendererIdentifier
                                            rootSize:self.resizableSize];
}

- (CGRect)boundingRectOfLayerParent:(DRIdentifier)patch loopIndex:(NSUInteger)loopIndex
{
  return [self.inspector boundingRectOfLayerParent:patch
                                         loopIndex:loopIndex
                                    rootIdentifier:self.rootRendererIdentifier
                                          rootSize:self.resizableSize];
}

- (diamond::engine::FloatVec3)convertLayerPathPosition:(const diamond::engine::PatchIndexPath &)layerPath
                                        fromParentRect:(CGRect)parentRect
{
  return [self.inspector convertLayerPathPosition:layerPath
                                   fromParentRect:parentRect
                                   rootIdentifier:self.rootRendererIdentifier
                                         rootSize:self.resizableSize];
}

- (nullable DREditingLayerInfo *)layerInfoForEditingForLayerPatch:(DRIdentifier)patch loopIndex:(NSUInteger)loopIndex
{
  return [self.inspector layerInfoForEditingForLayerPatch:patch
                                                loopIndex:loopIndex
                                           rootIdentifier:self.rootRendererIdentifier
                                                 rootSize:self.resizableSize];
}

- (nullable DREditingLayerInfo *)layerInfoForEditingForLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
{
  return [self.inspector layerInfoForEditingForLayerPath:layerPath
                                          rootIdentifier:self.rootRendererIdentifier
                                                rootSize:self.resizableSize];
}

@end
