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

#import "DRViewRenderer.h"

#import <functional>
#import <optional>
#include <ranges>

#import <CoreMedia/CoreMedia.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import <Common/DPlatformDefines.h>
#import <Common/DPlatforms.h>
#import <Common/DRMainColorSpace.h>
#import <DEReportObjC/DEReportObjC.h>
#import <EngineTypeAdapter/CGPathFromPath.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <EngineTypeAdapter/unstructuredToObjc.h>
#import <Model/DEPatchIndexPathModel.h>
#import <Renderer/DRAVPlayerItemCreator.h>
#import <Renderer/DRAVPlayerLayer.h>
#import <Renderer/DRAbstractTouch.h>
#import <Renderer/DRArtLayer.h>
#import <Renderer/DRAudioPlayer.h>
#import <Renderer/DRCACalloutLayer.h>
#import <Renderer/DRCACompositingContinuityPlanner.h>
#import <Renderer/DRCAConfigurationCacheKey.h>
#import <Renderer/DRCAHostLayer.h>
#import <Renderer/DRCALayer.h>
#import <Renderer/DRCALayerCornerRadiusApplier.h>
#import <Renderer/DRCALayerPropertyState.h>
#import <Renderer/DRCALayerShapeGeometry.h>
#import <Renderer/DRCARenderLayerHost.h>
#import <Renderer/DRCARenderLayerHostCoordinator.h>
#import <Renderer/DRCARenderLayerHostPlan.h>
#import <Renderer/DRCARenderLayerHostTraversal.h>
#import <Renderer/DRCAWrapperLayer.h>
#import <Renderer/DRCloneLayer.h>
#import <Renderer/DRCompositedLayerImage.h>
#import <Renderer/DREditingLayerInfo.h>
#import <Renderer/DREvaluator.h>
#import <Renderer/DRHapticPlayer.h>
#import <Renderer/DRImageDetector.h>
#import <Renderer/DRKeyframes1Layer.h>
#import <Renderer/DRKeyframesLayer.h>
#import <Renderer/DRLayerPropertyConfigurator.h>
#import <Renderer/DRLocationManager.h>
#import <Renderer/DRLottieLayer.h>
#import <Renderer/DRMapLayer.h>
#import <Renderer/DRMapView.h>
#import <Renderer/DRMediaCapture.h>
#import <Renderer/DRNativeViewContainer.h>
#import <Renderer/DRNativeViewTouchObserver.h>
#import <Renderer/DRPhotoLibrary.h>
#import <Renderer/DRReflectiveContainerLayer.h>
#import <Renderer/DRReflectiveLayer.h>
#import <Renderer/DRRenderStateInspector.h>
#import <Renderer/DRRenderer+EngineBridge.h>
#import <Renderer/DRShaderLayer.h>
#import <Renderer/DRStreamAudioPlayer.h>
#import <Renderer/DRStreamController.h>
#import <Renderer/DRTextLayer.h>
#import <Renderer/DRVideoLayer.h>
#import <Renderer/DRView3DLayer.h>
#import <Renderer/DRView3DSceneDescriptorBuilder.h>
#import <Renderer/DRView3DSettingsApplier.h>
#import <RendererBase/DRCALayerReuseKey.h>
#import <RendererBase/DRCALayerStorageProtocol.h>
#import <RendererBase/DRContentMode.h>
#import <RendererBase/DRGradientLayer.h>
#import <RendererBase/DRIdentifier.h>
#import <RendererBase/DRImage.h>
#import <RendererBase/DRImageResponse.h>
#import <RendererBase/DRMediaManager.h>
#import <RendererBase/DRShapePaths.h>
#import <Utils/CGGeometry+DAdditions.h>
#import <Utils/DESafeAccess.h>
#import <Utils/DSetterDefines.h>
#import <Utils/NSURL+DEString.h>
#import <diamond/core/didentifier.h>
#import <diamond/foundation/audio_metering_info.h>
#import <diamond/foundation/audio_streaming_info.h>
#import <diamond/foundation/detected_feature.h>
#import <diamond/foundation/render_layer.h>
#import <diamond/foundation/render_sound_generated.h>
#import <diamond/foundation/render_state.h>
#import <diamond/foundation/renderer_haptic.h>
#import <diamond/foundation/timed_asset_info.h>
#import <diamond/utils/math.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Map.h>
#import <folly/container/F14Set.h>

#import "DRViewRendererRootView.h"

NS_ASSUME_NONNULL_BEGIN

using diamond::engine::RenderLayerType;

constexpr CGFloat calloutBorderWidth = 2;

// A SHADER only needs its private children captured into the built-in iImage1 texture when its
// authored SKSL source actually references iImage1; otherwise the offscreen child capture is
// skipped entirely.
NS_INLINE BOOL renderLayerUsesBuiltinImageInput(const diamond::engine::RenderLayer &renderLayer)
{
  return renderLayer.type == diamond::engine::RenderLayerType::SHADER && renderLayer.shader.has_value() &&
    renderLayer.shader->skslSource.find("iImage1") != std::string::npos;
}

static CALayer<DRCALayerStorageProtocol> *layerWithType(RenderLayerType type)
{
  switch (type) {
    case RenderLayerType::SHAPE:
    case RenderLayerType::STANDARD_SHAPE:
    case RenderLayerType::ILLUSTRATION:
    case RenderLayerType::MODEL: {
      DRCAShapeLayer *const shapeLayer = [[DRCAShapeLayer alloc] init];
      shapeLayer.fillRule = kCAFillRuleEvenOdd;
      return shapeLayer;
    }

    case RenderLayerType::TEXT: {
      return [[DRTextLayer alloc] init];
    }

    case RenderLayerType::GRADIENT: {
      return [DRGradientLayer layer];
    }

    case RenderLayerType::VIDEO:
    case RenderLayerType::HLS: {
      return [[DRVideoLayer alloc] init];
    }

    case RenderLayerType::PRIVATE_BLUR: {
      return [[DRArtLayer alloc] init];
    }

    case RenderLayerType::STATIC_MAP: {
      return [[DRMapLayer alloc] init];
    }

    case RenderLayerType::MAP_VIEW: {
      return [DRCALayer layer];
    }

    case RenderLayerType::PARTICLE: {
      DRCAEmitterLayer *const l = [DRCAEmitterLayer layer];
      CAEmitterCell *const cell = [CAEmitterCell emitterCell];
      l.emitterCells = @[ cell ];
      return l;
    }

    case RenderLayerType::LOTTIE: {
      return [DRLottieLayer new];
    }

    case RenderLayerType::KEYFRAMES: {
      return [[DRKeyframesLayer alloc] init];
    }

    case RenderLayerType::KEYFRAMES1: {
      return [DRKeyframes1Layer new];
    }

    case RenderLayerType::CLONE_LAYER: {
      return [DRCloneLayer new];
    }

    case RenderLayerType::SHADER: {
      return [[DRShaderLayer alloc] init];
    }

    case RenderLayerType::VIEW_3D: {
      return [[DRView3DLayer alloc] init];
    }
    case RenderLayerType::MODEL_3D:
    case RenderLayerType::GROUP_3D: {
      return [[DRCALayer alloc] init];
    }

    case RenderLayerType::PRIVATE_REFLECTIVE_ELEMENT: {
      return [[DRCALayer alloc] init];
    }

    case RenderLayerType::PRIVATE_REFLECTIVE_LAYER: {
      return [DRReflectiveLayer layer];
    }

    case RenderLayerType::PRIVATE_REFLECTIVE_CONTAINER: {
      return [DRReflectiveContainerLayer layer];
    }

    case RenderLayerType::SCENE_GROUP: {
      return [[DRCATransformLayer alloc] init];
    }

    case RenderLayerType::DEFAULT:
    case RenderLayerType::IMAGE:
    case RenderLayerType::COLOR_FILL:
    case RenderLayerType::EMBODIMENT_LAYER: // Deprecated so for now return the base
    default: {
      return [[DRCALayer alloc] init];
    }
  }
}

#pragma mark - Image Helpers

#if TARGET_OS_IPHONE
static UIImage *flipImage(UIImage *image)
{
  UIGraphicsImageRendererFormat *const format = [UIGraphicsImageRendererFormat new];
  format.scale = image.scale;

  UIGraphicsImageRenderer *const renderer = [[UIGraphicsImageRenderer alloc] initWithSize:image.size format:format];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext *_Nonnull context) {
    CGContextDrawImage(context.CGContext, CGRectMake(0., 0., image.size.width, image.size.height), image.CGImage);
  }];
}

#endif

NS_INLINE DRColor *colorWithPatternImageForImage(diamond::engine::ID opaque,
                                                 DRImage *image,
                                                 CGSize imageSize,
                                                 CGFloat scale,
                                                 NSMutableDictionary<NSNumber *, DRColor *> *colorCache)
{
  NSNumber *const key = @(opaque);
  if (!colorCache[key]) {
    CGImageRef img = image.CGImage;
    if (img) {
#if TARGET_OS_IPHONE
      UIImage *tileImage = [[UIImage alloc] initWithCGImage:img scale:scale orientation:UIImageOrientationUp];
      tileImage = flipImage(tileImage);
#else
      NSImage *tileImage = [[NSImage alloc] initWithCGImage:img size:imageSize];
#endif
      colorCache[key] = [DRColor colorWithPatternImage:tileImage];
    }
  }
  return colorCache[key];
}

#pragma mark - Gradient Helpers

static void _configureGradientLayerFromGradientColor(DRGradientLayer *gradientLayer,
                                                     const diamond::engine::GradientColor &gradient)
{
  [gradientLayer configureWithGradientColor:gradient];
  setGradientColors(gradientLayer, gradient);
}

NS_INLINE DRCAShapeLayer *getOrCreateMaskLayer(DRGradientLayer *gradientLayer)
{
  DRCAShapeLayer *maskLayer = DESafeCastToClass(gradientLayer.mask, DRCAShapeLayer);
  if (!maskLayer) {
    maskLayer = [DRCAShapeLayer layer];
    gradientLayer.mask = maskLayer;
  }
  return maskLayer;
}

NS_INLINE void clearFillGradientLayer(DRCAShapeLayer *shapeLayer)
{
  if (shapeLayer.dr_gradientLayer) {
    [shapeLayer.dr_gradientLayer removeFromSuperlayer];
    shapeLayer.dr_gradientLayer = nil;
  }
}

static void
configureGradientFillForShapeLayer(DRCAShapeLayer *shapeLayer, const diamond::engine::GradientColor &color, CGSize size)
{
  const bool isGradient = color.gradientStops.size() > 1;
  if (isGradient) {
    shapeLayer.fillColor = nil;

    DRGradientLayer *gradientLayer = shapeLayer.dr_gradientLayer;
    if (!gradientLayer) {
      gradientLayer = [[DRGradientLayer alloc] init];
      gradientLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      shapeLayer.dr_gradientLayer = gradientLayer;
      [shapeLayer addSublayer:gradientLayer];
    }

    gradientLayer.frame = CGRectMake(0, 0, size.width, size.height);
    _configureGradientLayerFromGradientColor(gradientLayer, color);

    DRCAShapeLayer *const gradientMaskLayer = getOrCreateMaskLayer(gradientLayer);
    gradientMaskLayer.path = shapeLayer.path;
    gradientMaskLayer.frame = gradientLayer.bounds;
  } else {
    clearFillGradientLayer(shapeLayer);
    setFillColor(shapeLayer, color.getFirstColor());
  }
}

static void
configureGradientBackgroundForLayer(DRCALayer *layer, const diamond::engine::GradientColor &color, CGSize size)
{
  const bool isGradient = color.gradientStops.size() > 1;
  if (isGradient) {
    layer.backgroundColor = nil;

    // Insert at index 0 so the gradient renders behind children.
    DRGradientLayer *gradientLayer = layer.dr_gradientLayer;
    if (!gradientLayer) {
      gradientLayer = [[DRGradientLayer alloc] init];
      gradientLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      layer.dr_gradientLayer = gradientLayer;
      [layer insertSublayer:gradientLayer atIndex:0];
    }

    gradientLayer.frame = CGRectMake(0, 0, size.width, size.height);
    _configureGradientLayerFromGradientColor(gradientLayer, color);
    gradientLayer.mask = nil;
  } else {
    if (layer.dr_gradientLayer) {
      [layer.dr_gradientLayer removeFromSuperlayer];
      layer.dr_gradientLayer = nil;
    }

    setBackgroundColor(layer, color.getFirstColor());
  }
}

#pragma mark - Text Layer Gradient Helpers

NS_INLINE void clearTextGradientBackgroundLayer(DRTextLayer *textLayer)
{
  if (textLayer.dr_backgroundLayer) {
    [textLayer.dr_backgroundLayer removeFromSuperlayer];
    textLayer.dr_backgroundLayer = nil;
  }
}

NS_INLINE void clearTextGradientFillLayer(DRTextLayer *textLayer)
{
  if (textLayer.dr_fillLayer) {
    [textLayer.dr_fillLayer removeFromSuperlayer];
    textLayer.dr_fillLayer = nil;
  }
}

NS_INLINE void clearTextGradientStrokeLayer(DRTextLayer *textLayer)
{
  if (textLayer.dr_strokeLayer) {
    [textLayer.dr_strokeLayer removeFromSuperlayer];
    textLayer.dr_strokeLayer = nil;
  }
}

NS_INLINE void clearAllTextGradientLayers(DRTextLayer *textLayer)
{
  clearTextGradientBackgroundLayer(textLayer);
  clearTextGradientFillLayer(textLayer);
  clearTextGradientStrokeLayer(textLayer);
}

static void configureGradientLayerWithBitmapMask(DRGradientLayer *gradientLayer,
                                                 CGImageRef CF_CONSUMED maskImage,
                                                 CGSize size,
                                                 CGFloat scale,
                                                 const diamond::engine::GradientColor &gradient)
{
  gradientLayer.frame = CGRectMake(0, 0, size.width, size.height);
  gradientLayer.contentsScale = scale;
  _configureGradientLayerFromGradientColor(gradientLayer, gradient);

  if (maskImage) {
    CALayer *const maskLayer = gradientLayer.mask ?: [CALayer layer];
    maskLayer.frame = CGRectMake(0, 0, size.width, size.height);
    maskLayer.contents = (__bridge id)maskImage;
    maskLayer.contentsScale = scale;
    gradientLayer.mask = maskLayer;
    CGImageRelease(maskImage);
  } else {
    gradientLayer.mask = nil;
  }
}

static void configureLayerWithBitmapImage(DRCALayer *layer, CGImageRef CF_CONSUMED image, CGSize size, CGFloat scale)
{
  layer.frame = CGRectMake(0, 0, size.width, size.height);
  layer.contentsScale = scale;
  if (image) {
    layer.contents = (__bridge id)image;
    CGImageRelease(image);
  } else {
    layer.contents = nil;
  }
}

static void configureTextGradientBackground(DRTextLayer *textLayer,
                                            const diamond::engine::GradientColor &bgColor,
                                            CGSize size,
                                            CGFloat scale)
{
  const bool isGradient = bgColor.gradientStops.size() > 1;
  if (isGradient) {
    DRGradientLayer *bgLayer = DESafeCastToClass(textLayer.dr_backgroundLayer, DRGradientLayer);
    if (!bgLayer) {
      clearTextGradientBackgroundLayer(textLayer);
      bgLayer = [[DRGradientLayer alloc] init];
      bgLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      textLayer.dr_backgroundLayer = bgLayer;
      [textLayer insertSublayer:bgLayer atIndex:0];
    }
    bgLayer.frame = CGRectMake(0, 0, size.width, size.height);
    bgLayer.contentsScale = scale;
    _configureGradientLayerFromGradientColor(bgLayer, bgColor);
  } else {
    DRCALayer *bgLayer = DESafeCastToClass(textLayer.dr_backgroundLayer, DRCALayer);
    if (!bgLayer || [bgLayer isKindOfClass:[DRGradientLayer class]]) {
      clearTextGradientBackgroundLayer(textLayer);
      bgLayer = [DRCALayer layer];
      bgLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      textLayer.dr_backgroundLayer = bgLayer;
      [textLayer insertSublayer:bgLayer atIndex:0];
    }
    bgLayer.frame = CGRectMake(0, 0, size.width, size.height);
    bgLayer.edgeAntialiasingMask = 0;
    setBackgroundColor(bgLayer, bgColor.getFirstColor());
  }
}

static void configureTextGradientFill(DRTextLayer *textLayer,
                                      const diamond::engine::GradientColor &fgColor,
                                      CGSize size,
                                      CGFloat scale)
{
  const bool isGradient = fgColor.gradientStops.size() > 1;

  if (isGradient) {
    DRGradientLayer *fillLayer = DESafeCastToClass(textLayer.dr_fillLayer, DRGradientLayer);
    if (!fillLayer) {
      clearTextGradientFillLayer(textLayer);
      fillLayer = [[DRGradientLayer alloc] init];
      fillLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      textLayer.dr_fillLayer = fillLayer;
      [textLayer addSublayer:fillLayer];
    }
    CGImageRef maskImage = [textLayer createTextMaskImageWithSize:size scale:scale];
    configureGradientLayerWithBitmapMask(fillLayer, maskImage, size, scale, fgColor);
  } else {
    DRCALayer *fillLayer = DESafeCastToClass(textLayer.dr_fillLayer, DRCALayer);
    if (!fillLayer || [fillLayer isKindOfClass:[DRGradientLayer class]]) {
      clearTextGradientFillLayer(textLayer);
      fillLayer = [DRCALayer layer];
      fillLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      textLayer.dr_fillLayer = fillLayer;
      [textLayer addSublayer:fillLayer];
    }
    CGImageRef fillImage = [textLayer createTextFillImageWithSize:size scale:scale];
    configureLayerWithBitmapImage(fillLayer, fillImage, size, scale);
  }
}

static void configureTextGradientStroke(DRTextLayer *textLayer,
                                        const diamond::engine::GradientColor &strokeColor,
                                        CGSize size,
                                        CGFloat scale)
{
  const bool isGradient = strokeColor.gradientStops.size() > 1;

  if (isGradient) {
    DRGradientLayer *strokeLayer = DESafeCastToClass(textLayer.dr_strokeLayer, DRGradientLayer);
    if (!strokeLayer) {
      clearTextGradientStrokeLayer(textLayer);
      strokeLayer = [[DRGradientLayer alloc] init];
      strokeLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      textLayer.dr_strokeLayer = strokeLayer;
      [textLayer addSublayer:strokeLayer];
    }
    CGImageRef strokeMaskImage = [textLayer createTextStrokeMaskImageWithSize:size scale:scale];
    configureGradientLayerWithBitmapMask(strokeLayer, strokeMaskImage, size, scale, strokeColor);
  } else {
    DRCALayer *strokeLayer = DESafeCastToClass(textLayer.dr_strokeLayer, DRCALayer);
    if (!strokeLayer || [strokeLayer isKindOfClass:[DRGradientLayer class]]) {
      clearTextGradientStrokeLayer(textLayer);
      strokeLayer = [DRCALayer layer];
      strokeLayer.dr_propertyState = [[DRCALayerPropertyState alloc] init];
      textLayer.dr_strokeLayer = strokeLayer;
      [textLayer addSublayer:strokeLayer];
    }
    CGImageRef strokeImage = [textLayer createTextStrokeImageWithSize:size scale:scale];
    configureLayerWithBitmapImage(strokeLayer, strokeImage, size, scale);
  }
}

// Diff then assign so we only touch the sublayers array when it actually changed. Used for the
// masked-layer parent, which is a plain container with no private content sublayers. Normal content
// layers route through the DRCARenderLayerHost, whose applyModelSublayers re-includes private
// gradient/text/border sublayers.
NS_INLINE void setSublayers(NSArray<CALayer<DRCALayerStorageProtocol> *> *sublayers,
                            CALayer<DRCALayerStorageProtocol> *layer)
{
  if (sublayers.count == 0) {
    sublayers = nil;
  }

  NSArray *const existing = layer.sublayers;
  if (![existing isEqualToArray:sublayers]) {
    layer.sublayers = sublayers;
  }
}

// Some layers contain their own private sublayers, so we must not recurse into them.
static BOOL viewRendererShouldRecurse(const diamond::engine::RenderLayer &layer)
{
  switch (layer.type) {
    case RenderLayerType::GRADIENT:
    case RenderLayerType::HLS:
    case RenderLayerType::KEYFRAMES1:
    case RenderLayerType::KEYFRAMES:
    case RenderLayerType::PRIVATE_BLUR:
    case RenderLayerType::PRIVATE_REFLECTIVE_LAYER:
    case RenderLayerType::CLONE_LAYER:
    case RenderLayerType::VIDEO:
    case RenderLayerType::STATIC_MAP:
    case RenderLayerType::LOTTIE:
    case RenderLayerType::VIEW_3D:
    case RenderLayerType::MODEL_3D:
    case RenderLayerType::GROUP_3D:
      return NO;

    case RenderLayerType::DEFAULT:
    case RenderLayerType::PRIVATE_REFLECTIVE_CONTAINER:
    case RenderLayerType::PRIVATE_REFLECTIVE_ELEMENT:
    case RenderLayerType::SCENE_GROUP:
    case RenderLayerType::TEXT:
    case RenderLayerType::SHAPE:
    case RenderLayerType::MODEL:
    case RenderLayerType::PARTICLE:
    case RenderLayerType::COLOR_FILL:
    case RenderLayerType::STANDARD_SHAPE:
    case RenderLayerType::ILLUSTRATION:
    case RenderLayerType::IMAGE:
    case RenderLayerType::EMBODIMENT_LAYER:
    case RenderLayerType::SHADER:
    case RenderLayerType::MAP_VIEW:
    default:
      return YES;
  }
}

static BOOL supportsImageDetection(RenderLayerType layerType)
{
  return layerType == RenderLayerType::HLS || layerType == RenderLayerType::VIDEO;
}

// Keep in sync with Engine/layer_configurator.h adjustLayerSize().
static CGSize adjustLayerSize(const diamond::engine::RenderLayer &layer,
                              CGSize specifiedSize,
                              CGSize naturalSize,
                              diamond::engine::ContentMode contentMode)
{
  CGSize adjustedSize;
  if (naturalSize.width == 0.0 || naturalSize.height == 0.0) {
    adjustedSize = specifiedSize;
  } else if (layer.widthIsAuto || layer.heightIsAuto) {
    adjustedSize = naturalSize;
  } else if (layer.widthIsAuto) {
    if (contentMode == diamond::engine::ContentMode::TILE) {
      adjustedSize = CGSizeMake(naturalSize.width, specifiedSize.height);
    } else {
      adjustedSize = CGSizeMake(specifiedSize.height / naturalSize.height * naturalSize.width, specifiedSize.height);
    }
  } else if (layer.heightIsAuto) {
    if (contentMode == diamond::engine::ContentMode::TILE) {
      adjustedSize = CGSizeMake(specifiedSize.width, naturalSize.height);
    } else {
      adjustedSize = CGSizeMake(specifiedSize.width, specifiedSize.width / naturalSize.width * naturalSize.height);
    }
  } else {
    adjustedSize = specifiedSize;
  }

  return adjustedSize;
}

#pragma mark - Particle Helpers

NS_INLINE CGFloat toRadians(diamond::engine::Float degrees)
{
  const CGFloat wcf = M_PI / 180.0;
  return wcf * degrees;
}

static CGImageRef defaultParticleImage(void)
{
  static CGImageRef contents;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    const size_t width = 40;
    const size_t height = 40;
    const size_t depth = 8;
    const size_t bytesPerColor = 4;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();

    CGContextRef ctx =
      CGBitmapContextCreate(NULL,
                            width,
                            height,
                            depth,
                            bytesPerColor * width,
                            space,
                            kCGBitmapByteOrderDefault | static_cast<CGBitmapInfo>(kCGImageAlphaPremultipliedLast));
    CGColorSpaceRelease(space);

    CGContextSetFillColor(ctx, (CGFloat[]) {1, 1, 1, 1});
    CGContextFillEllipseInRect(ctx,
                               CGRectMake(0, 0, static_cast<CGFloat>(width) / 2., static_cast<CGFloat>(height) / 2.));

    contents = CGBitmapContextCreateImage(ctx);

    CGContextRelease(ctx);
  });
  return contents;
}

#pragma mark - Sparse update helpers

// Walks the full hierarchy but only invokes the callback (and stops early) for the paths still
// pending in remainingLayerPathsToUpdate, so property updates visit exactly the changed layers.
static void enumerateHierarchiesToUpdate(
  const diamond::engine::RenderLayerHierarchy &hierarchy,
  const diamond::engine::RenderState &renderState,
  folly::F14FastSet<diamond::engine::PatchIndexPath> &remainingLayerPathsToUpdate,
  const std::function<void(const diamond::engine::RenderLayer &renderLayer,
                           const diamond::engine::RenderLayerHierarchy &renderHierarchy)> &callback)
{
  if (remainingLayerPathsToUpdate.empty()) {
    return;
  }

  const auto &layer = renderState.getLayerMustCheckIfValid(hierarchy.layerPath);
  if (layer.isValid() && remainingLayerPathsToUpdate.erase(hierarchy.layerPath) > 0) {
    callback(layer, hierarchy);
    if (remainingLayerPathsToUpdate.empty()) {
      return;
    }
  }

  for (const auto &sublayer : hierarchy.sublayers) {
    enumerateHierarchiesToUpdate(sublayer, renderState, remainingLayerPathsToUpdate, callback);
    if (remainingLayerPathsToUpdate.empty()) {
      return;
    }
  }

  for (const auto &maskedLayer : hierarchy.maskedLayers) {
    enumerateHierarchiesToUpdate(maskedLayer, renderState, remainingLayerPathsToUpdate, callback);
    if (remainingLayerPathsToUpdate.empty()) {
      return;
    }
  }
}

#pragma mark - Clone-source helpers

// Selects the hierarchy to render: the canvas render-root (artboard / component) when one is set,
// otherwise the whole render state's root.
static const diamond::engine::RenderLayerHierarchy *
_rootHierarchyForRenderer(const diamond::engine::RenderState &renderState, DRViewRenderer *renderer)
{
  const auto *rootHierarchy = &renderState.rootHierarchy();
  if (renderer.renderRootIdentifier != DRIdentifierInvalid) {
    const auto *const foundHierarchy = renderState.getHierarchyForRenderRootID(renderer.renderRootIdentifier);
    if (foundHierarchy != nullptr) {
      rootHierarchy = foundHierarchy;
    }
  }

  return rootHierarchy;
}

static bool collectNativeViewLayerPaths(const diamond::engine::RenderLayerHierarchy &hierarchy,
                                        const diamond::engine::RenderState &renderState,
                                        folly::F14FastSet<diamond::engine::PatchIndexPath> &nativeViewLayerPaths,
                                        folly::F14FastSet<diamond::engine::PatchIndexPath> &nativeViewHierarchyPaths)
{
  const auto &renderLayer = renderState.getLayerMustCheckIfValid(hierarchy.layerPath);
  bool containsNativeViewInSublayers =
    renderLayer.isValid() && renderLayer.type == diamond::engine::RenderLayerType::MAP_VIEW;
  if (@available(iOS 26.0, macOS 26.0, *)) {
    containsNativeViewInSublayers |=
      renderLayer.isValid() && renderLayer.type == diamond::engine::RenderLayerType::PRIVATE_REFLECTIVE_LAYER;
  }

  for (const auto &sublayer : hierarchy.sublayers) {
    containsNativeViewInSublayers =
      collectNativeViewLayerPaths(sublayer, renderState, nativeViewLayerPaths, nativeViewHierarchyPaths) ||
      containsNativeViewInSublayers;
  }
  bool containsNativeViewInMaskedLayers = false;
  for (const auto &maskedLayer : hierarchy.maskedLayers) {
    containsNativeViewInMaskedLayers =
      collectNativeViewLayerPaths(maskedLayer, renderState, nativeViewLayerPaths, nativeViewHierarchyPaths) ||
      containsNativeViewInMaskedLayers;
  }

  if (containsNativeViewInSublayers) {
    nativeViewLayerPaths.insert(hierarchy.layerPath);
  }
  if (containsNativeViewInSublayers || containsNativeViewInMaskedLayers) {
    nativeViewHierarchyPaths.insert(hierarchy.layerPath);
  }
  return containsNativeViewInSublayers || containsNativeViewInMaskedLayers;
}

static bool _cloneLayerReferenceIsCyclic(const diamond::engine::RenderLayer &renderLayer,
                                         const diamond::engine::IRenderLayerGetter &renderState)
{
  using namespace diamond::engine;

  folly::F14FastSet<PatchIndexPath> visitedPaths;
  visitedPaths.insert(renderLayer.layerPath);

  PatchIndexPath sourcePath = renderLayer.cloneSourceLayerPath;
  while (!sourcePath.empty()) {
    if (!visitedPaths.insert(sourcePath).second) {
      return true;
    }

    const auto &sourceLayer = renderState.getLayerMustCheckIfValid(sourcePath);
    if (!sourceLayer.isValid() || sourceLayer.type != RenderLayerType::CLONE_LAYER ||
        sourceLayer.cloneSourceLayerPath.empty()) {
      return false;
    }

    sourcePath = sourceLayer.cloneSourceLayerPath;
  }

  return false;
}

// Rebinds a loop-agnostic source path to the clone's own loop index so a clone inside a loop
// references the matching source iteration.
static diamond::engine::PatchIndexPath
_resolvedCloneSourcePathForRenderLayer(const diamond::engine::RenderLayer &renderLayer)
{
  using namespace diamond::engine;

  PatchIndexPath sourcePath = renderLayer.cloneSourceLayerPath;
  if (!sourcePath.empty() && sourcePath.lastLoopIndex() == LoopIndexAny &&
      renderLayer.layerPath.lastLoopIndex() != LoopIndexAny) {
    sourcePath = sourcePath.withLastLoopIndex(renderLayer.layerPath.lastLoopIndex());
  }

  return sourcePath;
}

static CALayer *_Nullable _cloneSourceLayerForRenderLayer(const diamond::engine::RenderLayer &renderLayer,
                                                          DRViewRenderer *renderer,
                                                          BOOL *_Nullable outSourceNotReady);

@interface DRViewRenderer (CacheableConfigurationForwardDeclarations)
- (void)markThatLayerNeedsConfiguration:(const diamond::engine::RenderLayer &)renderLayer;
- (void)removeLayerFromNeedsConfiguration:(const diamond::engine::PatchIndexPath &)layerPath;
@end

#pragma mark - Cacheable configuration

// The cacheable half of layer configuration, split out from the non-cacheable media pre-pass. The
// early-return cache gate skips the entire type configuration + default properties +
// wrapper/host/border/shadow/blend/corner-radius topology when nothing that affects rendering changed
// since this layer was last configured. This is what keeps persistent CAAnimations (e.g. the animated
// GIF `contents` keyframe animation added below) from being torn down and restarted every frame.
// CLONE_LAYER is never cache-skipped (it must re-resolve its referenced layer every frame). Only
// cache-key-derived values are used here so the result depends solely on the cache key -- do not
// reach for renderer state that is not captured in the key. The one exception is the `renderer`,
// threaded through solely so the CLONE_LAYER case can resolve its source layer.
static void configureCacheableProperties(CALayer<DRCALayerStorageProtocol> *layer,
                                         const diamond::engine::RenderLayer &renderLayer,
                                         const DRCARenderLayerHostPlan &hostPlan,
                                         DRCARenderLayerHost *host,
                                         DRCAConfigurationCacheKey *cacheKey,
                                         NSMutableDictionary<NSNumber *, DRColor *> *patternColorCache,
                                         const BOOL shouldRasterize,
                                         const BOOL isPreview,
                                         const BOOL forceUpdate,
                                         const diamond::engine::FrameNumber frameNumber,
                                         DRViewRenderer *_Nullable renderer)
{
  if (!forceUpdate && renderLayer.type != RenderLayerType::CLONE_LAYER &&
      [layer.dr_configurationCacheKey isEqual:cacheKey]) {
    return;
  }
  layer.dr_configurationCacheKey = cacheKey;

  CGSize size = cacheKey.adjustedSize;
  const CGFloat screenScale = cacheKey.screenScale;
  const CGSize screenSize = cacheKey.screenSize;
  const BOOL matchesEditingTextLayerIdentifier = cacheKey.matchesEditingTextLayerIdentifier;

  CGFloat activeScale = screenScale;

  BOOL layerShouldRasterize = shouldRasterize;

  BOOL configuresDefaultProperties = YES;

  const BOOL isShape = renderLayer.type == RenderLayerType::SHAPE;
  const BOOL isStandardShape = renderLayer.type == RenderLayerType::STANDARD_SHAPE;
  BOOL isLegacyShape = NO;

  switch (renderLayer.type) {
    case RenderLayerType::STANDARD_SHAPE: {
      DRCAShapeLayer *const shapeLayer = DESafeCastToClass(layer, DRCAShapeLayer);
      if (shapeLayer) {
        const CGRect rect = CGRectMake(0, 0, size.width, size.height);

        // For inside borders with a stroke bigger than twice the current corner radius we clamp the
        // minimum radius to half the stroke to avoid the fill bleeding outside the border.
        CGFloat minRadius = CGFLOAT_MIN;
        if (auto stroke = renderLayer.stroke) {
          if (diamond::engine::BorderPosition::Inside == renderLayer.stroke->borderPosition) {
            minRadius = diamond::toCGFloat(stroke->strokeWidth) / 2.;
          }
        }

        CGPathRef updatedPath = [DRCALayerShapeGeometry updatedPathForLayer:layer
                                                                renderLayer:renderLayer
                                                                       rect:rect
                                                                     radius:renderLayer.cornerRadius
                                                                 adjustment:0
                                                              minimumRadius:minRadius];
        if (updatedPath) {
          shapeLayer.path = updatedPath;
          CGPathRelease(updatedPath);
        }

        configureGradientFillForShapeLayer(shapeLayer, renderLayer.backgroundColor, size);
      }
      break;
    }

    case RenderLayerType::SHAPE: {
      DRCAShapeLayer *const shapeLayer = DESafeCastToClass(layer, DRCAShapeLayer);
      if (shapeLayer) {
        BOOL layerHasPath = NO;

        // If we don't have a size it's because we're rendering a legacy Shape.
        const bool isLegacy = CGSizeEqualToSize(CGSizeZero, size);
        isLegacyShape = isLegacy;

        if (renderLayer.path) {
          const diamond::engine::Path &renderPath = *renderLayer.path;

          if ([shapeLayer.dr_shapePathKey isEqualToRenderPathIdentifier:renderPath.identifier] &&
              (CGSizeEqualToSize(layer.frame.size, size) || isLegacy)) {
            layerHasPath = YES;
          } else if (!renderPath.elements.empty()) {
            layerHasPath = YES;

            const auto rect = renderPath.boundingBox();
            const CGRect r = CGRectMake(rect.xPos(), rect.yPos(), rect.width(), rect.height());
            CGPathRef path = NULL;

            if (isLegacy) {
              size = r.size;
              path = diamond::renderer::CGPathFromPath(renderPath);
            } else {
              // Stretch the path to the layer size and normalize its (possibly negative) origin.
              CGAffineTransform t = CGAffineTransformMakeScale(size.width / r.size.width, size.height / r.size.height);
              t = CGAffineTransformTranslate(t, -r.origin.x, -r.origin.y);
              const CGPathRef tmpPath = diamond::renderer::CGPathFromPath(renderPath);
              path = CGPathCreateCopyByTransformingPath(tmpPath, &t);
              CGPathRelease(tmpPath);
            }

            shapeLayer.path = path;
            if (path) {
              CGPathRelease(path);
            }

            layer.dr_shapePathKey = [DRShapePathKey newWithRenderPathIdentifier:renderPath.identifier];
          }

          configureGradientFillForShapeLayer(shapeLayer, renderLayer.foregroundColor, size);
        }

        if (shapeLayer.path && !layerHasPath) {
          shapeLayer.path = NULL;
          shapeLayer.dr_shapePathKey = nil;
        }
      }
      break;
    }

    case RenderLayerType::TEXT: {
      DRTextLayer *const textLayer = DESafeCastToClass(layer, DRTextLayer);
      if (textLayer && renderLayer.text) {
        const diamond::engine::TextSettings &settings = *renderLayer.text;

        textLayer.platformName = DNativePlatform();

        textLayer.textSettings = settings;

        const auto &fgColor = renderLayer.foregroundColor;
        const auto &bgColor = renderLayer.backgroundColor;
        const bool hasStroke = renderLayer.stroke.has_value() && renderLayer.stroke->strokeWidth > 0;
        const auto &strokeColor = hasStroke ? renderLayer.stroke->strokeColor : fgColor;
        const bool isFillGradient = fgColor.gradientStops.size() > 1;
        const bool isStrokeGradient = hasStroke && strokeColor.gradientStops.size() > 1;
        const bool isBackgroundGradient = bgColor.gradientStops.size() > 1;
        const bool needsGradientMode = isFillGradient || isStrokeGradient || isBackgroundGradient;
        setTextColor(textLayer, fgColor.getFirstColor());
        if (renderLayer.stroke.has_value()) {
          setStrokeTextColor(textLayer, renderLayer.stroke->strokeColor.getFirstColor());
          textLayer.strokeWidth = renderLayer.stroke->strokeWidth;
        } else {
          textLayer.strokeWidth = 0.0;
        }

        const BOOL wasGradientMode = textLayer.gradientMode;
        if (needsGradientMode) {
          textLayer.gradientMode = YES;
          configureTextGradientBackground(textLayer, bgColor, size, screenScale);
          configureTextGradientFill(textLayer, fgColor, size, screenScale);
          if (hasStroke) {
            configureTextGradientStroke(textLayer, strokeColor, size, screenScale);
          } else {
            clearTextGradientStrokeLayer(textLayer);
          }
        } else {
          textLayer.gradientMode = NO;
          clearAllTextGradientLayers(textLayer);
          setBackgroundTextColor(textLayer, bgColor.getFirstColor());
        }

        if (wasGradientMode && !textLayer.gradientMode) {
          [textLayer setNeedsDisplay];
        }

        textLayer.borderWidth = 0;
        textLayer.borderColor = nil;
      }
      break;
    }

    case RenderLayerType::GRADIENT: {
      if (renderLayer.gradient) {
        DRGradientLayer *const gradientLayer = DESafeCastToClass(layer, DRGradientLayer);
        if (gradientLayer) {
          const diamond::engine::GradientSettings gradientSettings = *renderLayer.gradient;
          const auto &gradient = gradientSettings.gradient;
          _configureGradientLayerFromGradientColor(gradientLayer, gradient);
        }
      }
      break;
    }

    case RenderLayerType::VIDEO:
    case RenderLayerType::HLS: {
      DRVideoLayer *const videoLayer = DESafeCastToClass(layer, DRVideoLayer);
      if (videoLayer) {
        if (cacheKey.image) {
          layer.contents = (__bridge id)cacheKey.image.CGImage;
        }
        if (layer.contents && isPreview) {
          layer.contentsGravity = DRContentModeToContentsGravity(renderLayer.contentMode);
        } else {
          videoLayer.contentMode = renderLayer.contentMode;
        }

        setBackgroundColor(layer, renderLayer.backgroundColor.getFirstColor());
      }
      break;
    }

    case RenderLayerType::PRIVATE_BLUR: {
      // Background blur renders as a plain layer in the open-source build.
      break;
    }

    case RenderLayerType::STATIC_MAP: {
      if (renderLayer.mapSnapshot) {
        DRMapLayer *const mapLayer = DESafeCastToClass(layer, DRMapLayer);
        if (mapLayer) {
          const auto mapSnapshot = *renderLayer.mapSnapshot;
          mapLayer.mapCenter = (CLLocationCoordinate2D) {mapSnapshot.center.x, mapSnapshot.center.y};
          mapLayer.mapSpan = (MKCoordinateSpan) {mapSnapshot.span.x, mapSnapshot.span.y};
        }
      }
      break;
    }

    case RenderLayerType::MAP_VIEW: {
      break;
    }

    case RenderLayerType::PARTICLE: {
      configuresDefaultProperties = NO;
      break;
    }

    case RenderLayerType::KEYFRAMES1:
    case RenderLayerType::KEYFRAMES:
    case RenderLayerType::LOTTIE: {
      break;
    }

    case RenderLayerType::CLONE_LAYER: {
      DRCloneLayer *const cloneLayer = DESafeCastToClass(layer, DRCloneLayer);
      if (cloneLayer && renderer) {
        BOOL sourceNotReady = NO;
        CALayer *const sourceLayer = _cloneSourceLayerForRenderLayer(renderLayer, renderer, &sourceNotReady);
        [cloneLayer setReferencedLayer:sourceLayer hidesReferencedLayer:NO];
        // The source subtree may not be built yet on early frames; revisit until it resolves rather than
        // re-resolving every clone every frame. Once linked, the portal live-mirrors its source.
        if (sourceNotReady) {
          [renderer markThatLayerNeedsConfiguration:renderLayer];
        } else {
          [renderer removeLayerFromNeedsConfiguration:renderLayer.layerPath];
        }
      }
      layerShouldRasterize = NO;
      break;
    }

    case RenderLayerType::SHADER: {
      DRShaderLayer *const shaderLayer = DESafeCastToClass(layer, DRShaderLayer);
      if (shaderLayer) {
        if (renderLayer.shader.has_value()) {
          shaderLayer.shaderSource = diamond::toNSString(renderLayer.shader->metalSource);
          shaderLayer.uniforms = renderLayer.shader->uniforms;
          shaderLayer.usesBuiltinImageInput = renderLayerUsesBuiltinImageInput(renderLayer);
        } else {
          shaderLayer.usesBuiltinImageInput = NO;
        }
        shaderLayer.layerSize = renderLayer.size;
      }
      layerShouldRasterize = NO;
      break;
    }

    case RenderLayerType::VIEW_3D: {
      layerShouldRasterize = NO;
      break;
    }

    case RenderLayerType::MODEL_3D:
    case RenderLayerType::GROUP_3D: {
      layerShouldRasterize = NO;
      break;
    }

    case RenderLayerType::PRIVATE_REFLECTIVE_LAYER: {
      DRReflectiveLayer *const reflectiveLayer = DESafeCastToClass(layer, DRReflectiveLayer);
      if (reflectiveLayer) {
        reflectiveLayer.tintColor = renderLayer.backgroundColor.getFirstColor();
        JSONObj *const props = DESafeDictionary(diamond::engine::objectFromUnstructured(renderLayer.reflectiveProps));
        reflectiveLayer.props = props ?: @ {};
      }
      if (@available(iOS 26.0, macOS 26.0, *)) {
        layerShouldRasterize = NO;
      } else {
        [reflectiveLayer applyFallbackFill];
      }
      break;
    }

    case RenderLayerType::PRIVATE_REFLECTIVE_CONTAINER:
    case RenderLayerType::PRIVATE_REFLECTIVE_ELEMENT: {
      // Neither configures anything cacheable beyond the shared default properties: the container's
      // merged glass is driven from the child-shape hook in _configureLayer:, and the element only
      // contributes its silhouette. Fall through to the shared default-properties tail with
      // rasterization forced off. They must NOT reach the image/gradient path.
      layerShouldRasterize = NO;
      break;
    }

    case RenderLayerType::ILLUSTRATION:
    case RenderLayerType::MODEL:
    case RenderLayerType::DEFAULT:
    case RenderLayerType::IMAGE:
    case RenderLayerType::COLOR_FILL:
    case RenderLayerType::SCENE_GROUP:
    case RenderLayerType::EMBODIMENT_LAYER: // Deprecated, for now behaves like the default.
    default: {
      const BOOL resolvesImage = renderLayer.type == RenderLayerType::IMAGE ||
        renderLayer.type == RenderLayerType::DEFAULT || renderLayer.type == RenderLayerType::SCENE_GROUP;

      DRImage *const image = cacheKey.image;

      if (image) {
        // The image carries its own scale (e.g. @2x/@3x assets); prefer it over the screen scale so
        // the bitmap maps to the correct point size.
        if (image.scale > 0.0) {
          activeScale = image.scale;
        }

        if (renderLayer.contentMode == diamond::engine::ContentMode::TILE) {
          if (cacheKey.imageStatus == diamond::media::ImageRequestStatus::Ready) {
            const CGSize imageSize = CGSizeMake(static_cast<CGFloat>(CGImageGetWidth(image.CGImage)) / activeScale,
                                                static_cast<CGFloat>(CGImageGetHeight(image.CGImage)) / activeScale);
            DRColor *const pattern =
              colorWithPatternImageForImage(renderLayer.contents, image, imageSize, activeScale, patternColorCache);
            if (pattern) {
              setBackgroundColor(layer, pattern.CGColor);
            }
            layer.contents = nil;
          }
        } else {
          layer.contentsGravity = DRContentModeToContentsGravity(renderLayer.contentMode);
          layer.contents = (__bridge id)image.CGImage;

          DRCALayer *const defaultLayer = DESafeCastToClass(layer, DRCALayer);
          if (defaultLayer) {
            configureGradientBackgroundForLayer(defaultLayer, renderLayer.backgroundColor, size);
          } else {
            setBackgroundColor(layer, renderLayer.backgroundColor.getFirstColor());
          }

          // This animated-image `contents` animation is added in the cacheable path so it runs once
          // and is not removed+re-added each frame (which would reset the GIF to frame 0).
          CAKeyframeAnimation *const animation = image.animatedImageAnimation;
          if (!isPreview && animation) {
            [layer addAnimation:animation forKey:@"contents"];
          } else {
            [layer removeAnimationForKey:@"contents"];
          }
        }
      } else {
        DRCALayer *const defaultLayer = DESafeCastToClass(layer, DRCALayer);
        if (defaultLayer) {
          configureGradientBackgroundForLayer(defaultLayer, renderLayer.backgroundColor, size);
        } else {
          setBackgroundColor(layer, renderLayer.backgroundColor.getFirstColor());
        }
        if (resolvesImage) {
          layer.contents = nil;
        }
      }
      break;
    }
  }

  if (configuresDefaultProperties) {
    configureDefaultLayerPropertiesForLayer(
      layer, size, renderLayer, matchesEditingTextLayerIdentifier, layerShouldRasterize, activeScale, screenSize);
  }

  if (isShape || isStandardShape) {
    // Shapes draw their fill via the path, so they must not clip to bounds.
    layer.masksToBounds = NO;
    if (isLegacyShape) {
      layer.anchorPoint = CGPointZero;
    }
  }

  // Set before the corner-radius applier: the corner-radius mask layer copies dr_renderLayerInfo
  // from the content layer.
  updateRenderLayerInfo(layer, renderLayer);

  // Wrapper/host/continuity topology. An OUTER wrapper owns effects and decorations while an INNER
  // content layer owns clipping, corner radius, fill, and children. The DRCARenderLayerHost owns
  // this arrangement. hostPlan/host are built in the non-cacheable pre-pass and passed in.
  CALayer<DRCALayerStorageProtocol> *const resolvedWrapperLayer = host.wrapperLayer;
  if (resolvedWrapperLayer) {
    configureDefaultLayerPropertiesForLayer(resolvedWrapperLayer,
                                            layer.bounds.size,
                                            renderLayer,
                                            matchesEditingTextLayerIdentifier,
                                            shouldRasterize,
                                            screenScale,
                                            screenSize);

    resolvedWrapperLayer.dr_patchIndexPath = renderLayer.layerPath;
    resolvedWrapperLayer.dr_lastChangeFrameNumber = frameNumber;
    resolvedWrapperLayer.dr_renderLayerInfo = layer.dr_renderLayerInfo;
    resolvedWrapperLayer.masksToBounds = NO;

    layer.opacity = 1.0;
    setTransform(layer, CATransform3DIdentity);
    layer.anchorPoint = CGPointZero;
    layer.anchorPointZ = 0;
    layer.position = CGPointZero;
    layer.zPosition = 0;

    clearBorder(layer);
    clearShadow(layer);
    [DRCALayerCornerRadiusApplier clearCornerRadiusForLayer:layer];
    clearBlendMode(resolvedWrapperLayer);
    clearContentLayerEffects(resolvedWrapperLayer);

    DRCAHostLayer *const hostLayer = host.hostLayer;
    if (hostLayer != nil) {
      hostLayer.bounds = layer.bounds;
      hostLayer.anchorPoint = CGPointZero;
      hostLayer.anchorPointZ = 0;
      hostLayer.position = CGPointZero;
      hostLayer.zPosition = 0;
      hostLayer.opacity = 1.0;
      hostLayer.hidden = NO;
      hostLayer.contentsScale = screenScale;
      hostLayer.masksToBounds = renderLayer.masksToBounds;

      clearBorder(hostLayer);
      clearShadow(hostLayer);
      clearBlendMode(hostLayer);
      clearContentLayerEffects(hostLayer);
      layer.masksToBounds = NO;
    }

    // The corner radius goes on the content-children layer, never the wrapper.
    [DRCALayerCornerRadiusApplier applyCornerRadiusToLayer:host.contentChildrenLayer
                                               renderLayer:renderLayer
                                                  hostPlan:hostPlan
                                               frameNumber:frameNumber];

    applyBorderToLayer(resolvedWrapperLayer, renderLayer, hostPlan);
    applyShadowToLayer(resolvedWrapperLayer, cacheKey.hasChildren, renderLayer);
    applyBlendModeToLayer(resolvedWrapperLayer, renderLayer);

    // Effects that need a not-yet-loaded resource (e.g. a displacement/LUT image) request it and
    // nil the cache key so this layer reconfigures once the resource is ready; then the ready block
    // clears the pending flag.
    {
      const diamond::engine::RenderLayer renderLayerCopy = renderLayer;
      const diamond::engine::PatchIndexPath layerPathCopy = renderLayer.layerPath;
      applyEffectsToLayerContents(
        resolvedWrapperLayer,
        renderLayer,
        renderer.mediaManager,
        ^(diamond::engine::ID resourceId) {
          [renderer.mediaManager requireResource:resourceId];
          [renderer markThatLayerNeedsConfiguration:renderLayerCopy];
          layer.dr_configurationCacheKey = nil;
        },
        ^{
          [renderer removeLayerFromNeedsConfiguration:layerPathCopy];
        });
    }
    [host applyEffectTopology];
  } else {
    DRCAHostLayer *const hostLayer = host.hostLayer;
    if (hostLayer != nil) {
      configureDefaultLayerPropertiesForLayer(hostLayer,
                                              layer.bounds.size,
                                              renderLayer,
                                              matchesEditingTextLayerIdentifier,
                                              shouldRasterize,
                                              screenScale,
                                              screenSize);

      hostLayer.dr_patchIndexPath = renderLayer.layerPath;
      hostLayer.dr_lastChangeFrameNumber = frameNumber;
      hostLayer.dr_renderLayerInfo = layer.dr_renderLayerInfo;

      layer.opacity = 1.0;
      setTransform(layer, CATransform3DIdentity);
      layer.anchorPoint = CGPointZero;
      layer.anchorPointZ = 0;
      layer.position = CGPointZero;
      layer.zPosition = 0;
      layer.hidden = NO;
      layer.masksToBounds = NO;

      clearBorder(layer);
      clearShadow(layer);
      [DRCALayerCornerRadiusApplier clearCornerRadiusForLayer:layer];
      clearBlendMode(layer);
      clearContentLayerEffects(layer);

      [host applyEffectTopology];
    }

    [DRCALayerCornerRadiusApplier applyCornerRadiusToLayer:host.contentChildrenLayer
                                               renderLayer:renderLayer
                                                  hostPlan:hostPlan
                                               frameNumber:frameNumber];

    applyBorderToLayer(host.effectsLayer, renderLayer, hostPlan);
    applyShadowToLayer(host.effectsLayer, cacheKey.hasChildren, renderLayer);
    applyBlendModeToLayer(host.effectsLayer, renderLayer);

    const diamond::engine::RenderLayer renderLayerCopy = renderLayer;
    const diamond::engine::PatchIndexPath layerPathCopy = renderLayer.layerPath;
    applyEffectsToLayerContents(
      host.effectsLayer,
      renderLayer,
      renderer.mediaManager,
      ^(diamond::engine::ID resourceId) {
        [renderer.mediaManager requireResource:resourceId];
        [renderer markThatLayerNeedsConfiguration:renderLayerCopy];
        layer.dr_configurationCacheKey = nil;
      },
      ^{
        [renderer removeLayerFromNeedsConfiguration:layerPathCopy];
      });
  }
}

@interface DRViewRenderer () <DRNativeViewTouchObserverDelegate>
- (BOOL)needsRendererReset;
- (void)reset;
- (void)markThatLayerNeedsConfiguration:(const diamond::engine::RenderLayer &)renderLayer;
- (void)removeLayerFromNeedsConfiguration:(const diamond::engine::PatchIndexPath &)layerPath;
- (BOOL)shouldSkipLayerHierarchy:(const diamond::engine::RenderLayerHierarchy &)layerHierarchy;
- (void)updateWithRenderState:(const diamond::engine::RenderState &)renderState
        withSparseRenderState:(const diamond::engine::RenderState &)sparseRenderState;
- (void)updateRenderStateHierarchy:(const diamond::engine::RenderState &)renderState
                     rootHierarchy:(const diamond::engine::RenderLayerHierarchy &)rootHierarchy
                         rootLayer:(const diamond::engine::RenderLayer &)rootLayer;
- (void)reconcileNativeViewPathsForHierarchy:(const diamond::engine::RenderLayerHierarchy &)rootHierarchy
                                 renderState:(const diamond::engine::RenderState &)renderState;
- (void)enumerateRenderLayersFromRenderState:(const diamond::engine::RenderState &)renderState
                               rootHierarchy:(const diamond::engine::RenderLayerHierarchy &)rootHierarchy
                                    callback:
                                      (const std::function<void(const diamond::engine::RenderLayer &renderLayer)> &)
                                        callback;
- (void)_updateChangedLayer:(const diamond::engine::RenderLayer &)renderLayer
                  hierarchy:(const diamond::engine::RenderLayerHierarchy &)hierarchy
                renderState:(const diamond::engine::RenderState &)renderState
                     atPath:(const diamond::engine::PatchIndexPath &)path;
- (void)_buildSublayersForHierarchy:(const diamond::engine::RenderLayerHierarchy &)hierarchy
                        renderState:(const diamond::engine::RenderState &)renderState
                        parentLayer:(CALayer<DRCALayerStorageProtocol> *)parentLayer
                         parentView:(nullable DRNativeViewContainer *)parentView;
- (CALayer<DRCALayerStorageProtocol> *)_layerWithReuseKey:(const DRCALayerReuseKey &)reuseKey
                                                  andType:(const RenderLayerType)layerType;
- (nullable CALayer<DRCALayerStorageProtocol> *)_findLayerWithReuseKey:(const DRCALayerReuseKey &)reuseKey;
- (CALayer<DRCALayerStorageProtocol> *)_configureLayer:(CALayer<DRCALayerStorageProtocol> *)layer
                                           renderLayer:(const diamond::engine::RenderLayer &)renderLayer
                                             hierarchy:(const diamond::engine::RenderLayerHierarchy &)hierarchy
                                           renderState:(const diamond::engine::RenderState &)renderState
                                           hasChildren:(BOOL)hasChildren;
- (nullable CALayer<DRCALayerStorageProtocol> *)_buildMask:(const diamond::engine::RenderLayerHierarchy &)sub
                                               renderState:(const diamond::engine::RenderState &)renderState
                                                parentView:(nullable DRNativeViewContainer *)parentView
                                            nativeSubviews:(NSMutableArray<DRView *> *)nativeSubviews;
- (CALayer<DRCALayerStorageProtocol> *)_maskSublayerForRenderLayer:(const diamond::engine::RenderLayer &)renderLayer
                                               withRenderHierarchy:
                                                 (const diamond::engine::RenderLayerHierarchy &)renderHierarchy
                                                       renderState:(const diamond::engine::RenderState &)renderState
                                                        parentView:(nullable DRNativeViewContainer *)parentView
                                                    nativeSubviews:(NSMutableArray<DRView *> *)nativeSubviews;
- (void)_updateVideoLayer:(CALayer<DRCALayerStorageProtocol> *)layer
          withRenderLayer:(const diamond::engine::RenderLayer &)renderLayer;
- (void)_updateNextTimedAsset:(const diamond::engine::TimedAssetInfo &)info
                     forLayer:(CALayer<DRCALayerStorageProtocol> *)layer;
- (void)_updateNextTimedAsset:(const diamond::engine::TimedAssetInfo &)info
            forPatchIndexPath:(diamond::engine::PatchIndexPath)patchIndexPath;
- (BOOL)_needsAudioMetering:(const diamond::engine::PatchIndexPath &)patch;
- (void)_updateAudioMeteringInfo:(const std::optional<diamond::engine::AudioMeteringInfo> &)info
                        forLayer:(CALayer<DRCALayerStorageProtocol> *)layer;
- (void)_updateAudioStreamingInfo:(diamond::engine::AudioStreamingInfo)audioStreamingInfo
                     recorderPath:(diamond::engine::PatchIndexPath)recorderPath;
- (nullable DRAudioPlayer *)_audioPlayerForSettings:(const diamond::engine::SoundSettings &)settings;
- (DRStreamAudioPlayer *)_audioPlayerForStreamSettings:(const diamond::engine::SoundSettings &)settings;
- (nullable DRImage *)_generateImageFromRootLayer;
- (nullable DRImage *)_generateImageFromRootFirstSublayer;
- (void)_restoreStateAfterImageSnapshot:(BOOL)shouldPauseExecution
                              rootLayer:(CALayer<DRCALayerStorageProtocol> *)rootLayer
                           shouldResume:(BOOL)shouldResume;
- (nullable DRImage *)_imageFromLayer:(CALayer<DRCALayerStorageProtocol> *)layer
                                scale:(CGFloat)scale
                              flipped:(BOOL)flipped
                        updateShadows:(BOOL)shadowNeedsUpdate
                 shouldPauseExecution:(BOOL)shouldPauseExecution
                               opaque:(BOOL)opaque
                              maxSize:(CGSize)maxSize;
- (void)_saveImage:(DRImage *)image
         resourceID:(DRIdentifier)imageId
            andSize:(CGSize)imageSize
       recorderPath:(const diamond::engine::PatchIndexPath &)recorderPath
  captureRequestNum:(uint16_t)captureRequestNum;
- (void)updateCalloutLayers;
- (void)publishNativeViewTouches;
- (void)removeNativeTouchesForObserver:(DRNativeViewTouchObserver *)observer;
@end

// Returns the transforms from the layer up to (but excluding) the root, with the layer's own
// transform first.
static const std::vector<CATransform3D> _transformsFromRootToLayer(CALayer<DRCALayerStorageProtocol> *layer,
                                                                   CALayer<DRCALayerStorageProtocol> *root)
{
  std::vector<CATransform3D> stack;
  while (layer && layer != root) {
    stack.push_back(layer.transform);
    layer = DESafeCastToClassAndProtocol(layer.superlayer, CALayer, DRCALayerStorageProtocol);
  }
  return stack;
}

// Concatenates the transforms from the root down to the layer to get its transform relative to the
// root. Can be a non-finite transform if any intermediate layer has a zero size.
static const CATransform3D _transformFromLayerToRoot(CALayer<DRCALayerStorageProtocol> *layer,
                                                     CALayer<DRCALayerStorageProtocol> *root)
{
  const auto transforms = _transformsFromRootToLayer(layer, root);
  CATransform3D transformFromRoot = root.transform;
  for (const auto &transform : std::ranges::reverse_view(transforms)) {
    transformFromRoot = CATransform3DConcat(transformFromRoot, transform);
  }
  return transformFromRoot;
}

@implementation DRViewRenderer {
  DRViewRendererRootView *_rootView;
  CALayer<DRCALayerStorageProtocol> *_root;
  DRNativeViewContainer *_nativeRootView;
  folly::F14FastSet<diamond::engine::PatchIndexPath> _nativeViewLayerPaths;
  folly::F14FastSet<diamond::engine::PatchIndexPath> _nativeViewHierarchyPaths;
  folly::F14FastMap<diamond::engine::PatchIndexPath, DRNativeViewContainer *> _nativeViewContainers;
  folly::F14FastMap<diamond::engine::PatchIndexPath, DRMapView *> _mapViews;
  diamond::engine::MapViewOutputMap _mapViewOutputs;
  NSMutableDictionary<NSNumber *, DRAbstractTouch *> *_nativeTouches;
  NSMapTable<NSNumber *, DRNativeViewTouchObserver *> *_nativeTouchObserversByIdentifier;
  NSArray<NSNumber *> *_calloutLayerIDs;
  NSArray<DRCACalloutLayer *> *_calloutLayers;
  DEPatchIndexPathModel *_topObservedInstancePath;
  folly::F14FastMap<DRCALayerReuseKey, __weak CALayer<DRCALayerStorageProtocol> *> _layerReuseMap;

  NSMutableDictionary<NSNumber *, DRColor *> *_imageTileColors;

  // Keyed by DEPatchIndexPathModel so each loop iteration of a sound/haptic patch gets its own player.
  NSMutableDictionary<DEPatchIndexPathModel *, DRAudioPlayer *> *_soundPlayers;
  NSMutableDictionary<DEPatchIndexPathModel *, DRStreamAudioPlayer *> *_streamPlayers;
  NSMutableDictionary<DEPatchIndexPathModel *, DRHapticPlayer *> *_hapticPlayers;

  // Live camera capture and the stream controller that routes camera frames into video layers.
  DRMediaCapture *_mediaCapture;
  DRStreamController *_streamController;

  DRImageDetector *_imageDetector;

  // Delta set of layer paths that must be revisited on later frames even when the sparse hierarchy
  // walk would skip them (multi-frame media: unresolved images, videos).
  folly::F14FastSet<diamond::engine::PatchIndexPath> _layerPathsThatNeedConfiguration;

  BOOL _forceRefreshLayersNextFrame;

  // Per-frame timed-asset outputs (video current time / duration / natural size). Accumulated into
  // _nextTimedAssetInfos while the frame is built, then swapped into the readable _timedAssetInfos at
  // the frame boundary (requestsHaveFinishedForFrame:). Time-driven prototypes (scrubbers) read these
  // back so the video advances with the graph.
  diamond::engine::TimedAssetInfoMap _timedAssetInfos;
  diamond::engine::TimedAssetInfoMap _nextTimedAssetInfos;

  // Metering levels fed by sound players and video/HLS layers (via _updateAudioMeteringInfo:) plus the
  // capture delegate. Accumulated into _nextAudioMeteringInfos, then swapped at the frame boundary.
  diamond::engine::AudioMeteringInfoMap _audioMeteringInfos;
  diamond::engine::AudioMeteringInfoMap _nextAudioMeteringInfos;

  // Recorded audio samples streamed back from the capture delegate; same accumulate-then-swap lifecycle.
  diamond::engine::AudioStreamingInfoMap _audioStreamingInfos;
  diamond::engine::AudioStreamingInfoMap _nextAudioStreamingInfos;

  diamond::engine::DetectedFeatureMap _detectedFeatures;

  // Paths the graph currently wants metering for; drives needsAudioMetering on players/video/capture.
  folly::F14FastSet<diamond::engine::PatchIndexPath> _audioMeteringRequests;

  // Whether the renderer must fully reconfigure this frame (first frame or a backwards frame jump).
  BOOL _needsRendererReset;

  // De-dupes snapshot ("record layer as image") requests: the last captureRequestNum successfully
  // captured per recorder, so a repeated request for the same number is ignored.
  folly::F14FastMap<diamond::engine::PatchIndexPath, NSUInteger> _lastSnapshotRequestPerRecorder;

  BOOL _needsGPS;
  NSString *_urlStringToOpen;

  dispatch_queue_t _backgroundQueue;
}

- (BOOL)outputViewSupportsNativeInteraction
{
  return YES;
}

// Resolves the CALayer a clone should mirror from the clone's cloneSourceLayerPath. Defined inside
// @implementation so it can read the renderer's _root ivar. It is a file-static function -- not a
// method -- specifically so it cannot accidentally depend on renderer state that is not captured in
// the configuration cache key.
static CALayer *_Nullable _cloneSourceLayerForRenderLayer(const diamond::engine::RenderLayer &renderLayer,
                                                          DRViewRenderer *renderer,
                                                          BOOL *_Nullable outSourceNotReady)
{
  using namespace diamond::engine;
  if (outSourceNotReady) {
    *outSourceNotReady = NO;
  }
  const auto &renderState = [renderer.evaluator renderState];
  const PatchIndexPath resolvedSourcePath = _resolvedCloneSourcePathForRenderLayer(renderLayer);

  if (renderLayer.cloneSourceLayerPath.empty() || renderLayer.cloneSourceLayerPath == renderLayer.layerPath ||
      resolvedSourcePath == renderLayer.layerPath || _cloneLayerReferenceIsCyclic(renderLayer, renderState)) {
    return nil;
  }

  CALayer<DRCALayerStorageProtocol> *sourceContentLayer = nil;
  if (renderer->_root.dr_patchIndexPath == resolvedSourcePath) {
    sourceContentLayer = renderer->_root;
  } else {
    sourceContentLayer = DRCASemanticFindLayerByPatchIndexPath(renderer->_root, resolvedSourcePath);
  }

  if (!sourceContentLayer) {
    if (outSourceNotReady) {
      *outSourceNotReady = YES;
    }
    return nil;
  }

  const auto *const rootHierarchy = _rootHierarchyForRenderer(renderState, renderer);
  auto sourceHierarchy = rootHierarchy->subHierarchyFrom(resolvedSourcePath);
  if (!sourceHierarchy.has_value()) {
    return sourceContentLayer;
  }

  const BOOL needsContinuityLayer =
    [DRCACompositingContinuityPlanner shouldUseContinuityForHierarchy:sourceHierarchy->subHierarchy
                                                          renderState:renderState
                                                       isRenderedRoot:(sourceContentLayer == renderer->_root)];
  DRCARenderLayerHost *const sourceHost =
    [DRCARenderLayerHostCoordinator hostForContentLayer:sourceContentLayer
                                   needsContinuityLayer:needsContinuityLayer
                                           wrapperLayer:sourceContentLayer.dr_configurationCacheKey.wrapperLayer];
  return sourceHost.layerToInsert ?: sourceContentLayer;
}

- (instancetype)init
{
  self = [super init];
  if (!self) {
    return nil;
  }

  _rootView = [[DRViewRendererRootView alloc] initWithFrame:CGRectZero];
#if TARGET_OS_IPHONE
  _rootView.userInteractionEnabled = YES;
  _rootView.multipleTouchEnabled = YES;
#endif

  self.zoomScale = 1.f;

  _imageTileColors = [NSMutableDictionary new];
  _soundPlayers = [NSMutableDictionary new];
  _streamPlayers = [NSMutableDictionary new];
  _hapticPlayers = [NSMutableDictionary new];
  _nativeTouches = [NSMutableDictionary dictionary];
  _nativeTouchObserversByIdentifier = [NSMapTable strongToWeakObjectsMapTable];

  _backgroundQueue = dispatch_queue_create(
    "com.facebook.DRViewRenderer.background",
    dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));

  // Build an all-nil stream controller up front so the VIDEO branch can always safely call
  // -isStream: even before media playback/capture is enabled.
  _streamController = [[DRStreamController alloc] initWithMediaCapture:nil
                                                          mediaManager:nil
                                                  worldTrackingManager:nullptr];

  _imageDetector = [[DRImageDetector alloc] init];

  _root = [DRCALayer layer];
  _root.dr_propertyState = [DRCALayerPropertyState new];
  _root.dr_isRootLayer = YES;
  [_rootView.layer addSublayer:_root];

#if TARGET_OS_IPHONE
  UIImage *const patternImage = [UIImage imageNamed:@"CheckeredBackground"];
#else
  NSImage *patternImage = [[NSBundle bundleForClass:self.class] imageForResource:@"CheckeredBackground"];
#endif
  self.transparentBackgroundColor = [DRColor colorWithPatternImage:patternImage];

  return self;
}

- (void)dealloc
{
  [_mediaCapture shutdown]; // Must be done before mediaCapture is released
  [[DRLocationManager sharedInstance] removeObserver:self];
}

- (void)setTransparentBackgroundColor:(DRColor *)transparentBackgroundColor
{
  [super setTransparentBackgroundColor:transparentBackgroundColor];
  setBackgroundColor(_root, transparentBackgroundColor.CGColor);
}

// A screen size/scale change invalidates every layer's cached configuration (all layers depend on
// screenSize/screenScale via the cache key), so force a full refresh next frame.
- (void)setScreenSize:(CGSize)screenSize
{
  if (CGSizeEqualToSize(self.screenSize, screenSize)) {
    return;
  }

  [super setScreenSize:screenSize];
  self.mediaManager.screenSize = screenSize;

  _forceRefreshLayersNextFrame = YES;
}

- (void)setScreenScale:(CGFloat)screenScale
{
  if (self.screenScale == screenScale) {
    return;
  }

  [super setScreenScale:screenScale];

  _forceRefreshLayersNextFrame = YES;
}

// The edited text layer is hidden, so a change flips matchesEditingTextLayerIdentifier on the
// affected layer -- force a full refresh so the sparse walk cannot skip it.
- (void)setEditingTextLayerIdentifier:(DRIdentifier)editingTextLayerIdentifier
{
  if (self.editingTextLayerIdentifier == editingTextLayerIdentifier) {
    return;
  }

  [super setEditingTextLayerIdentifier:editingTextLayerIdentifier];
  _forceRefreshLayersNextFrame = YES;
}

- (void)setShouldHandleMediaPlaybackAndCapture:(BOOL)shouldHandleMediaPlaybackAndCapture
{
  [super setShouldHandleMediaPlaybackAndCapture:shouldHandleMediaPlaybackAndCapture];

  // Synchronize on _mediaCapture since we check it to decide whether to (re)create it; this setter can
  // be invoked multiple times (e.g. when disconnecting from a remote viewer).
  @synchronized(_mediaCapture) {
    if (self.shouldHandleMediaPlaybackAndCapture && !_mediaCapture) {
      _mediaCapture = [[DRMediaCapture alloc] init];
      _mediaCapture.delegate = self;
      [[DRPhotoLibrary sharedLibrary] setDelegate:self];
    } else if (!self.shouldHandleMediaPlaybackAndCapture && _mediaCapture) {
      [_mediaCapture shutdown];
      _mediaCapture = nil;
      [[DRPhotoLibrary sharedLibrary] setDelegate:nil];
    }
    _streamController = [[DRStreamController alloc] initWithMediaCapture:_mediaCapture
                                                            mediaManager:self.mediaManager
                                                    worldTrackingManager:self.evaluator.worldTrackingManager];
  }
}

- (DRView *)outputView
{
  return _rootView;
}

// The base class auto-synthesizes mediaManager to a nil backing ivar; override it to reach the
// evaluator's media manager. Without this, image resource requests (requireResource:/imageWithId:)
// would no-op and IMAGE layers would render blank.
- (id<DRMediaManager>)mediaManager
{
  return self.evaluator.mediaManager;
}

- (CGSize)naturalSize
{
  return self.screenSize;
}

#pragma mark - Frame updates

- (void)updateWithEngineFrameNumber:(int64_t)frameNumber
{
  // If we're on the first frame (the first frame is 1, not 0), we mark a reset required for the
  // current frame.
  _needsRendererReset = (self.frameNumber > frameNumber) || (frameNumber == 1);

  [super updateWithEngineFrameNumber:frameNumber];

  if (_needsRendererReset) {
    [self reset];
  }
}

- (BOOL)needsRendererReset
{
  return _needsRendererReset;
}

- (void)setCalloutLayers:(nullable NSArray<NSNumber *> *)calloutLayers
{
  _calloutLayerIDs = calloutLayers;
}

- (void)setTopObservedInstancePath:(nullable DEPatchIndexPathModel *)topObservedInstancePath
{
  _topObservedInstancePath = [topObservedInstancePath copy];
}

- (void)reset
{
  _lastSnapshotRequestPerRecorder.clear();
  _layerPathsThatNeedConfiguration.clear();
  _nativeViewLayerPaths.clear();
  _nativeViewHierarchyPaths.clear();

  [_nativeTouches removeAllObjects];
  [_nativeTouchObserversByIdentifier removeAllObjects];
  [self publishNativeViewTouches];

  for (const auto &entry : _nativeViewContainers) {
    [entry.second removeFromSuperview];
  }
  _nativeViewContainers.clear();
  for (const auto &[path, mapView] : _mapViews) {
    [mapView prepareForRendererReset];
  }

  if (_nativeRootView) {
    [_nativeRootView removeFromSuperview];
    _nativeRootView = nil;
    _root = [DRCALayer layer];
    _root.dr_propertyState = [DRCALayerPropertyState new];
    _root.dr_isRootLayer = YES;
    [_rootView.layer addSublayer:_root];
  }

  if (@available(macOS 26, iOS 26, *)) {
    _layerReuseMap.clear();
  } else {
    for (const auto &[k, v] : _layerReuseMap) {
      if (DRVideoLayer *videoLayer = DESafeCastToClass(v, DRVideoLayer)) {
        [videoLayer.playerLayer reset];
      }
    }
  }

  [_mediaCapture reset];

  if (self.evaluator.worldTrackingManager) {
    self.evaluator.worldTrackingManager->reset();
  }
}

- (void)reconcileNativeViewPathsForHierarchy:(const diamond::engine::RenderLayerHierarchy &)rootHierarchy
                                 renderState:(const diamond::engine::RenderState &)renderState
{
  folly::F14FastSet<diamond::engine::PatchIndexPath> nativeViewLayerPaths;
  folly::F14FastSet<diamond::engine::PatchIndexPath> nativeViewHierarchyPaths;
  collectNativeViewLayerPaths(rootHierarchy, renderState, nativeViewLayerPaths, nativeViewHierarchyPaths);
  if (nativeViewLayerPaths == _nativeViewLayerPaths && nativeViewHierarchyPaths == _nativeViewHierarchyPaths) {
    return;
  }

  const BOOL hadNativeViews = !_nativeViewLayerPaths.empty();
  const BOOL hasNativeViews = !nativeViewLayerPaths.empty();
  _nativeViewLayerPaths = nativeViewLayerPaths;
  _nativeViewHierarchyPaths = nativeViewHierarchyPaths;
  _forceRefreshLayersNextFrame = YES;

  for (auto iterator = _nativeViewContainers.begin(); iterator != _nativeViewContainers.end();) {
    if (_nativeViewLayerPaths.contains(iterator->first)) {
      ++iterator;
      continue;
    }
    DRMapView *const mapView = folly::get_default(_mapViews, iterator->first, nil);
    [self removeNativeTouchesForObserver:mapView.touchObserver];
    [iterator->second removeFromSuperview];
    _mapViews.erase(iterator->first);
    iterator = _nativeViewContainers.erase(iterator);
  }

  for (auto iterator = _mapViews.begin(); iterator != _mapViews.end();) {
    if (_nativeViewLayerPaths.contains(iterator->first)) {
      ++iterator;
      continue;
    }
    [self removeNativeTouchesForObserver:iterator->second.touchObserver];
    iterator = _mapViews.erase(iterator);
  }

  if (hadNativeViews == hasNativeViews) {
    return;
  }

  [_root removeFromSuperlayer];
  _layerReuseMap.clear();
  _nativeViewContainers.clear();

  if (hasNativeViews) {
    _nativeRootView = [[DRNativeViewContainer alloc] initWithFrame:_rootView.bounds];
    _root = _nativeRootView.renderLayer;
    [_rootView addSubview:_nativeRootView];
  } else {
    [_nativeRootView removeFromSuperview];
    _nativeRootView = nil;
    _root = [DRCALayer layer];
    [_rootView.layer addSublayer:_root];
  }

  _root.dr_propertyState = [DRCALayerPropertyState new];
  _root.dr_isRootLayer = YES;
  setBackgroundColor(_root, self.transparentBackgroundColor.CGColor);
}

- (void)markThatLayerNeedsConfiguration:(const diamond::engine::RenderLayer &)renderLayer
{
  _layerPathsThatNeedConfiguration.emplace(renderLayer.layerPath);
}

- (void)removeLayerFromNeedsConfiguration:(const diamond::engine::PatchIndexPath &)layerPath
{
  _layerPathsThatNeedConfiguration.erase(layerPath);
}

- (BOOL)shouldSkipLayerHierarchy:(const diamond::engine::RenderLayerHierarchy &)layerHierarchy
{
  return !_forceRefreshLayersNextFrame && !_nativeViewHierarchyPaths.contains(layerHierarchy.layerPath) &&
    self.lastProcessedFrame > 0 && layerHierarchy.recursiveChildAddedOrDeletedFrame < self.lastProcessedFrame;
}

- (void)updateWithLayersResponse:(const diamond::engine::WireGetLayersResponse &)layersResponse
                     renderState:(const diamond::engine::RenderState &)renderState
{
  [self updateWithEngineFrameNumber:layersResponse.engineFrameNumber];
  [self updateWithRenderState:renderState withSparseRenderState:layersResponse.getRenderState()];
  [self updateInfo:layersResponse.info];
  [self updateTextField:layersResponse.textInput];
  [self updateDeviceOrientationState:layersResponse.deviceOrientationState];
}

- (void)updateWithRenderState:(const diamond::engine::RenderState &)renderState
        withSparseRenderState:(const diamond::engine::RenderState &)sparseRenderState
{
  [CATransaction begin];
  [CATransaction setDisableActions:YES];

  // Select the root hierarchy via the shared file-static helper (also used by the clone-source path).
  const diamond::engine::RenderLayerHierarchy *const rootHierarchy = _rootHierarchyForRenderer(renderState, self);

  const auto &rootLayer = renderState.getLayerMustCheckIfValid(rootHierarchy->layerPath);

  // The state might have been deleted but not yet cleaned up -- bail until it goes away.
  if (!rootLayer.isValid()) {
    [CATransaction commit];
    return;
  }

  [self reconcileNativeViewPathsForHierarchy:*rootHierarchy renderState:renderState];

  // First pass: reconcile the parent/child relationships on the FULL render state. When a subtree's
  // structure hasn't changed, shouldSkipLayerHierarchy prunes it, so we no longer rely on this pass
  // to visit every layer.
  [self updateRenderStateHierarchy:renderState rootHierarchy:*rootHierarchy rootLayer:rootLayer];

  // Second pass: visit the layers that have property updates but weren't visited above because their
  // hierarchy didn't change. Sparse render state is preferred (fewer layers) when it's valid for this
  // frame.
  const BOOL useSparseRenderState =
    !self.needsRendererReset && sparseRenderState.getIsSparseUpdateAfterFrame() <= self.lastProcessedFrame;

  const auto &selectedRenderState = useSparseRenderState ? sparseRenderState : renderState;
  const auto renderRootLayerPath = rootHierarchy->layerPath;
  folly::F14FastSet<diamond::engine::PatchIndexPath> layerPathsToUpdate;
  folly::F14FastSet<diamond::engine::PatchIndexPath> shaderLayerPathsToRefresh;
  auto unseenLayerPathsThatNeedConfiguration = _layerPathsThatNeedConfiguration;
  const auto addLayerAndParentsToUpdateSet =
    [&layerPathsToUpdate, &renderState, renderRootLayerPath](const diamond::engine::RenderLayer &renderLayer) {
      auto layer = renderLayer;
      while (layer.isValid() && !layer.layerPath.empty() && layer.layerPath != renderRootLayerPath &&
             !layerPathsToUpdate.contains(layer.layerPath)) {
        layerPathsToUpdate.insert(layer.layerPath);
        if (!layer.maskLayerPath.empty()) {
          layer = renderState.getLayerMustCheckIfValid(layer.maskLayerPath);
        } else {
          layer = renderState.getLayerMustCheckIfValid(layer.parentLayerPath);
        }
      }
    };

  // Walk up from a changed layer and flag every shader ancestor that uses the built-in iImage1
  // input: its offscreen child texture must be recaptured because one of its captured children
  // changed this frame.
  const auto addShaderAncestorsToRefreshForLayer = [&shaderLayerPathsToRefresh,
                                                    &renderState](const diamond::engine::RenderLayer &renderLayer) {
    auto layer = renderLayer;
    if (!layer.maskLayerPath.empty()) {
      layer = renderState.getLayerMustCheckIfValid(layer.maskLayerPath);
    } else {
      layer = renderState.getLayerMustCheckIfValid(layer.parentLayerPath);
    }

    while (layer.isValid() && !layer.layerPath.empty()) {
      if (renderLayerUsesBuiltinImageInput(layer)) {
        shaderLayerPathsToRefresh.insert(layer.layerPath);
      }
      if (!layer.maskLayerPath.empty()) {
        layer = renderState.getLayerMustCheckIfValid(layer.maskLayerPath);
      } else {
        layer = renderState.getLayerMustCheckIfValid(layer.parentLayerPath);
      }
    }
  };

  // A removed child no longer exists in the render state, so seed the shader-ancestor walk from its
  // nearest still-valid ancestor path instead.
  const auto addShaderAncestorsToRefreshForRemovedHierarchyPath =
    [&renderState, &addShaderAncestorsToRefreshForLayer](const diamond::engine::PatchIndexPath &layerPath) {
      auto parentLayerPath = layerPath.parent();
      while (parentLayerPath.has_value()) {
        const auto &parentLayer = renderState.getLayerMustCheckIfValid(*parentLayerPath);
        if (parentLayer.isValid()) {
          addShaderAncestorsToRefreshForLayer(parentLayer);
          break;
        }
        parentLayerPath = parentLayerPath->parent();
      }
    };

  const auto addView3DAncestorsToUpdateForLayer = [&addLayerAndParentsToUpdateSet,
                                                   &renderState](const diamond::engine::RenderLayer &renderLayer) {
    auto layer = renderLayer;
    if (!layer.maskLayerPath.empty()) {
      layer = renderState.getLayerMustCheckIfValid(layer.maskLayerPath);
    } else {
      layer = renderState.getLayerMustCheckIfValid(layer.parentLayerPath);
    }

    while (layer.isValid() && !layer.layerPath.empty()) {
      if (layer.type == RenderLayerType::VIEW_3D) {
        addLayerAndParentsToUpdateSet(layer);
      }
      if (!layer.maskLayerPath.empty()) {
        layer = renderState.getLayerMustCheckIfValid(layer.maskLayerPath);
      } else {
        layer = renderState.getLayerMustCheckIfValid(layer.parentLayerPath);
      }
    }
  };

  const auto addView3DAncestorsToUpdateForRemovedHierarchyPath =
    [&renderState, &addLayerAndParentsToUpdateSet, &addView3DAncestorsToUpdateForLayer](
      const diamond::engine::PatchIndexPath &layerPath) {
      auto parentLayerPath = layerPath.parent();
      while (parentLayerPath.has_value()) {
        const auto &parentLayer = renderState.getLayerMustCheckIfValid(*parentLayerPath);
        if (parentLayer.isValid()) {
          if (parentLayer.type == RenderLayerType::VIEW_3D) {
            addLayerAndParentsToUpdateSet(parentLayer);
          } else {
            addView3DAncestorsToUpdateForLayer(parentLayer);
          }
          break;
        }
        parentLayerPath = parentLayerPath->parent();
      }
    };

  // Enumerate render layers that have changed or are multi-frame processing layers (video, or an
  // image layer still requesting its bitmap). NB: with sparse render state these multi-frame layers
  // are unlikely to be enumerated unless they actually changed.
  [self enumerateRenderLayersFromRenderState:selectedRenderState
                               rootHierarchy:*rootHierarchy
                                    callback:[&addLayerAndParentsToUpdateSet,
                                              &addShaderAncestorsToRefreshForLayer,
                                              &addView3DAncestorsToUpdateForLayer](const auto &layer) {
                                      addLayerAndParentsToUpdateSet(layer);
                                      addShaderAncestorsToRefreshForLayer(layer);
                                      addView3DAncestorsToUpdateForLayer(layer);
                                    }];

  // Fold in every still-unseen needs-configuration layer (and its parents so parent-owned continuity
  // state updates when only a child changed); drop any that no longer exist.
  for (const auto &layerPath : unseenLayerPathsThatNeedConfiguration) {
    const auto &layer = renderState.getLayerMustCheckIfValid(layerPath);
    if (layer.isValid()) {
      addLayerAndParentsToUpdateSet(layer);
      addShaderAncestorsToRefreshForLayer(layer);
      addView3DAncestorsToUpdateForLayer(layer);
      continue;
    }
    _layerPathsThatNeedConfiguration.erase(layerPath);
  }

  // Hierarchy changes can remove the very child that would otherwise seed the shader-child refresh,
  // so also walk up from every changed (or removed) hierarchy root.
  const auto hierarchiesChanged =
    sparseRenderState.rootHierarchy().changedHierarchiesSinceFrame(self.lastProcessedFrame);
  for (const auto &layerPath : hierarchiesChanged) {
    const auto &layer = renderState.getLayerMustCheckIfValid(layerPath);
    if (layer.isValid()) {
      addShaderAncestorsToRefreshForLayer(layer);
      addView3DAncestorsToUpdateForLayer(layer);
      continue;
    }
    addShaderAncestorsToRefreshForRemovedHierarchyPath(layerPath);
    addView3DAncestorsToUpdateForRemovedHierarchyPath(layerPath);
  }

  auto remainingLayerPathsToUpdate = layerPathsToUpdate;
  enumerateHierarchiesToUpdate(
    *rootHierarchy,
    renderState,
    remainingLayerPathsToUpdate,
    [self, &unseenLayerPathsThatNeedConfiguration, &renderState](const auto &layer, const auto &hierarchy) {
      [self _updateChangedLayer:layer hierarchy:hierarchy renderState:renderState atPath:layer.layerPath];
      unseenLayerPathsThatNeedConfiguration.erase(layer.layerPath);
    });

  // The reconcile pass above reassigns _root's sublayers from the render state, dropping any callout
  // layers added last frame, so they must be re-added here after both passes have run.
  [self updateCalloutLayers];

  // Recapture the offscreen iImage1 child texture for every shader whose captured children changed
  // this frame; DRShaderLayer no-ops the refresh when it has no work to do.
  for (const auto &layerPath : shaderLayerPathsToRefresh) {
    const DRCALayerReuseKey reuseKey {
      .layerPath = layerPath,
      .isMaskParent = NO,
      .isOuterShadowContainer = NO,
    };
    DRShaderLayer *const shaderLayer = DESafeCastToClass([self _findLayerWithReuseKey:reuseKey], DRShaderLayer);
    [shaderLayer requestChildTextureRefresh];
  }

  [CATransaction commit];

  _forceRefreshLayersNextFrame = NO;
}

- (void)updateRenderStateHierarchy:(const diamond::engine::RenderState &)renderState
                     rootHierarchy:(const diamond::engine::RenderLayerHierarchy &)rootHierarchy
                         rootLayer:(const diamond::engine::RenderLayer &)rootLayer
{
  const CGSize screenSize = self.forceScreenSizeOnRootLayer ? self.screenSize : diamond::toCGSize(rootLayer.size);
  _nativeRootView.frame = CGRectMake(0, 0, screenSize.width, screenSize.height);
  _root.frame = CGRectMake(0, 0, screenSize.width, screenSize.height);

  // When rendering a render-root (canvas artboard / component), we don't render the placeholder
  // itself, only its children, so the root layer takes on the placeholder's background + info.
  if (self.renderRootIdentifier != DRIdentifierInvalid) {
    setBackgroundColor(_root, rootLayer.backgroundColor.getFirstColor());
    _root.dr_patchIndexPath = diamond::engine::PatchIndexPath(self.rootIdentifier, 0);
    updateRenderLayerInfo(_root, rootLayer);
  }

  [self _buildSublayersForHierarchy:rootHierarchy renderState:renderState parentLayer:_root parentView:_nativeRootView];
}

- (void)updateCalloutLayers
{
  [_calloutLayers makeObjectsPerformSelector:@selector(removeFromSuperlayer)];

  // Only one callout is shown, for the first resolvable layer ID: it lives either in the main
  // hierarchy or in the observed instance, never both.
  for (NSNumber *calloutLayer in _calloutLayerIDs) {
    const DRIdentifier calloutLayerId = calloutLayer.drIdentifierValue;
    if (calloutLayerId == DRIdentifierInvalid) {
      continue;
    }

    // Resolve the callout ID against the observed instance path when there is one (appending the ID
    // unless it is the instance itself), otherwise from the root.
    diamond::engine::PatchIndexPath layerToFind;
    if (_topObservedInstancePath) {
      if (calloutLayerId == _topObservedInstancePath.enginePatchIndexPath.lastPatchID()) {
        layerToFind = _topObservedInstancePath.enginePatchIndexPath;
      } else {
        layerToFind = _topObservedInstancePath.enginePatchIndexPath.child(calloutLayerId, 0);
      }
    } else {
      layerToFind = diamond::engine::PatchIndexPath(calloutLayerId, 0);
    }

    NSArray<CALayer<DRCALayerStorageProtocol> *> *const layers = DRCASemanticFindLoopedLayersOf(_root, layerToFind);
    _calloutLayers = @[];

    for (CALayer<DRCALayerStorageProtocol> *layer in layers.reverseObjectEnumerator) {
      DREditingLayerInfo *const info =
        [self.evaluator.renderStateInspector layerInfoForEditingForLayerPath:layer.dr_patchIndexPath
                                                              rootIdentifier:self.renderRootIdentifier
                                                                    rootSize:self.screenSize];
      if (info) {
        const CATransform3D transformToRoot = _transformFromLayerToRoot(layer, _root);
        // A zero-size or zero-scale layer yields a singular transform whose inverse is
        // non-finite, giving NaN bounds that crash CoreAnimation at commit time.
        if (CATransform3DIsFinite(transformToRoot) && !CGRectHasNaNs(info.boundingRectInRoot) &&
            !CGRectHasNaNs(info.untransformedBoundingRectInRoot)) {
          DRCACalloutLayer *const l =
            [DRCACalloutLayer layerWithIdentifier:calloutLayerId
                                 editingLayerInfo:info
                                             type:_calloutLayers.count == 0 ? self.calloutType : DRCalloutTypeLoop
                                     calloutWidth:calloutBorderWidth / self.zoomScale
                                transformFromRoot:transformToRoot];
          _calloutLayers = [_calloutLayers arrayByAddingObject:l];
          [_root addSublayer:l];
        }
      }
    }

    if (layers.count > 0) {
      break;
    }
  }
}

- (void)enumerateRenderLayersFromRenderState:(const diamond::engine::RenderState &)renderState
                               rootHierarchy:(const diamond::engine::RenderLayerHierarchy &)rootHierarchy
                                    callback:
                                      (const std::function<void(const diamond::engine::RenderLayer &renderLayer)> &)
                                        callback
{
  if (self.renderRootIdentifier != DRIdentifierInvalid) {
    renderState.enumerateRenderRootSubLayers(
      rootHierarchy, self.lastProcessedFrame, _layerPathsThatNeedConfiguration, callback);
  } else {
    renderState.enumerateRenderLayers(self.lastProcessedFrame, _layerPathsThatNeedConfiguration, callback);
  }
}

- (void)_updateChangedLayer:(const diamond::engine::RenderLayer &)renderLayer
                  hierarchy:(const diamond::engine::RenderLayerHierarchy &)hierarchy
                renderState:(const diamond::engine::RenderState &)renderState
                     atPath:(const diamond::engine::PatchIndexPath &)path
{
  const DRCALayerReuseKey reuseKey {
    .layerPath = renderLayer.layerPath,
    .isMaskParent = NO,
    .isOuterShadowContainer = NO,
  };

  CALayer<DRCALayerStorageProtocol> *const layer = [self _findLayerWithReuseKey:reuseKey];
  if (layer == nil) {
    return;
  }

  if (layer.dr_lastChangeFrameNumber == self.frameNumber) {
    // We can potentially configure the layer twice in one frame because every frame we:
    // - Rebuild the layer hierarchy that changed and configure those layers
    // - Find all the changed layers and configure them
    // These two things can overlap and configure the same layer.
    return;
  }

  const BOOL needsContinuityLayer = [DRCACompositingContinuityPlanner shouldUseContinuityForHierarchy:hierarchy
                                                                                          renderState:renderState
                                                                                       isRenderedRoot:(layer == _root)];
  DRCARenderLayerHost *const currentHost =
    [DRCARenderLayerHostCoordinator hostForContentLayer:layer
                                   needsContinuityLayer:needsContinuityLayer
                                           wrapperLayer:layer.dr_configurationCacheKey.wrapperLayer];
  auto parent = currentHost.layerToInsert.superlayer;
  NSUInteger indexForNewLayer = NSNotFound;
  CALayer *previousWrapperLayer = nil;
  const DRCARenderLayerHostPlan hostPlan(renderLayer);
  if (hostPlan.needsWrapperLayer()) {
    indexForNewLayer = [parent.sublayers indexOfObject:currentHost.layerToInsert];
  } else if (layer.dr_configurationCacheKey.wrapperLayer != nil) {
    previousWrapperLayer = currentHost.layerToInsert;
    parent = previousWrapperLayer.superlayer;
  }

  CALayer<DRCALayerStorageProtocol> *const newLayer = [self _configureLayer:layer
                                                                renderLayer:renderLayer
                                                                  hierarchy:hierarchy
                                                                renderState:renderState
                                                                hasChildren:!hierarchy.sublayers.empty()];

  if (layer != newLayer && parent != newLayer) {
    if (indexForNewLayer == NSNotFound) {
      return;
    }
    [parent insertSublayer:newLayer atIndex:(unsigned)indexForNewLayer];
  } else if (previousWrapperLayer) {
    [parent replaceSublayer:previousWrapperLayer with:newLayer];
  }
}

- (void)_buildSublayersForHierarchy:(const diamond::engine::RenderLayerHierarchy &)hierarchy
                        renderState:(const diamond::engine::RenderState &)renderState
                        parentLayer:(CALayer<DRCALayerStorageProtocol> *)parentLayer
                         parentView:(nullable DRNativeViewContainer *)parentView
{
  // Sparse walk: prune subtrees whose structure hasn't changed since lastProcessedFrame. Their
  // property-only updates are picked up in the second pass (see updateWithRenderState:withSparseRenderState:).
  if ([self shouldSkipLayerHierarchy:hierarchy]) {
    return;
  }

  const auto &parentRenderLayer = renderState.getLayerMustCheckIfValid(hierarchy.layerPath);
  NSMutableArray<CALayer<DRCALayerStorageProtocol> *> *const sublayers = [NSMutableArray array];
  NSMutableArray<DRView *> *const nativeSubviews = [NSMutableArray array];

  if (parentView && parentRenderLayer.type == RenderLayerType::MAP_VIEW) {
    DRMapView *const mapView = folly::get_default(_mapViews, parentRenderLayer.layerPath, nil);
    if (mapView) {
      mapView.frame = parentLayer.bounds;
      [nativeSubviews addObject:mapView];
      [parentView placeNativeSubview:mapView atIndex:0];
      [sublayers addObject:mapView.renderLayer];
    }
  }

  for (const auto &sub : hierarchy.sublayers) {
    const auto &subLayer = renderState.getLayerMustCheckIfValid(sub.layerPath);
    if (!subLayer.isValid()) {
      continue;
    }

    if (!sub.maskedLayers.empty()) {
      CALayer<DRCALayerStorageProtocol> *const maskedLayerParent = [self _buildMask:sub
                                                                        renderState:renderState
                                                                         parentView:parentView
                                                                     nativeSubviews:nativeSubviews];
      if (maskedLayerParent) {
        [sublayers addObject:maskedLayerParent];
      }
      continue;
    }

    const DRCALayerReuseKey reuseKey = {
      .layerPath = subLayer.layerPath,
      .isMaskParent = NO,
      .isOuterShadowContainer = NO,
    };

    CALayer<DRCALayerStorageProtocol> *const layer = [self _layerWithReuseKey:reuseKey andType:subLayer.type];
    DRNativeViewContainer *const nativeSubview = folly::get_default(_nativeViewContainers, subLayer.layerPath, nil);
    if (nativeSubview) {
      [nativeSubview prepareForPosition:diamond::toCGPoint(subLayer.origin)
                                   size:diamond::toCGSize(subLayer.size)
                                  pivot:diamond::toCGPoint(subLayer.pivot)];
      [nativeSubviews addObject:nativeSubview];
      [parentView placeNativeSubview:nativeSubview atIndex:nativeSubviews.count - 1];
    }

    // Configuration may return a wrapper layer to insert into the parent (border/shadow container),
    // while children still get built into the content layer.
    CALayer<DRCALayerStorageProtocol> *const layerToInsert = [self _configureLayer:layer
                                                                       renderLayer:subLayer
                                                                         hierarchy:sub
                                                                       renderState:renderState
                                                                       hasChildren:!sub.sublayers.empty()];

    if (viewRendererShouldRecurse(subLayer)) {
      [self _buildSublayersForHierarchy:sub renderState:renderState parentLayer:layer parentView:nativeSubview];
    }

    [sublayers addObject:layerToInsert];
  }

  [parentView reconcileNativeSubviews:nativeSubviews];

  // A shader layer captures its model children into the offscreen iImage1 texture instead of showing
  // them as visible sublayers, so it takes them as shaderChildLayers and never routes them through
  // applyModelSublayers.
  DRShaderLayer *const shaderLayer = DESafeCastToClass(parentLayer, DRShaderLayer);
  if (shaderLayer != nil) {
    shaderLayer.shaderChildLayers = [sublayers copy];
    return;
  }

  // Route the model children through the parent's host so wrapper/host/continuity layers and the
  // parent's own private content sublayers (gradient/text/border) are re-included correctly.
  const BOOL needsContinuityLayer = parentRenderLayer.isValid()
    ? [DRCACompositingContinuityPlanner shouldUseContinuityForHierarchy:hierarchy
                                                            renderState:renderState
                                                         isRenderedRoot:(parentLayer == _root)]
    : NO;

  CALayer<DRCALayerStorageProtocol> *wrapperLayer = nil;
  if (parentRenderLayer.isValid()) {
    const DRCARenderLayerHostPlan parentHostPlan(parentRenderLayer);
    if (parentHostPlan.needsWrapperLayer()) {
      const DRCALayerReuseKey wrapperReuseKey = {
        .layerPath = parentRenderLayer.layerPath,
        .isMaskParent = NO,
        .isOuterShadowContainer = YES,
      };
      wrapperLayer = [self _findLayerWithReuseKey:wrapperReuseKey];
    }
  }

  DRCARenderLayerHost *const host = [DRCARenderLayerHostCoordinator hostForContentLayer:parentLayer
                                                                   needsContinuityLayer:needsContinuityLayer
                                                                           wrapperLayer:wrapperLayer];
  [host applyModelSublayers:sublayers];
#if !TARGET_OS_IPHONE
  [parentView preserveSublayerOrder];
#endif
}

- (nullable CALayer<DRCALayerStorageProtocol> *)_findLayerWithReuseKey:(const DRCALayerReuseKey &)reuseKey
{
  return folly::get_default(_layerReuseMap, reuseKey, nil);
}

- (CALayer<DRCALayerStorageProtocol> *)_layerWithReuseKey:(const DRCALayerReuseKey &)reuseKey
                                                  andType:(const RenderLayerType)layerType
{
  const BOOL needsNativeViewContainer =
    !reuseKey.isMaskParent && !reuseKey.isOuterShadowContainer && _nativeViewLayerPaths.contains(reuseKey.layerPath);
  if (needsNativeViewContainer) {
    DRNativeViewContainer *container = folly::get_default(_nativeViewContainers, reuseKey.layerPath, nil);
    if (!container) {
      Class containerClass = DRNativeViewContainer.class;
      if (@available(iOS 26.0, macOS 26.0, *)) {
        if (layerType == RenderLayerType::PRIVATE_REFLECTIVE_LAYER) {
          containerClass = DRGlassViewContainer.class;
        }
      }
      container = [[containerClass alloc] initWithFrame:CGRectZero];
      container.renderLayer.dr_reuseKey = reuseKey;
      container.renderLayer.dr_propertyState = [DRCALayerPropertyState new];
      _nativeViewContainers[reuseKey.layerPath] = container;
    }

    if (layerType == RenderLayerType::MAP_VIEW && !_mapViews.contains(reuseKey.layerPath)) {
      DRMapView *const mapView = [[DRMapView alloc] initWithFrame:CGRectZero];
      mapView.renderLayer.dr_propertyState = [DRCALayerPropertyState new];
      mapView.touchObserver.delegate = self;
      _mapViews[reuseKey.layerPath] = mapView;
    }

    _layerReuseMap[reuseKey] = container.renderLayer;
    return container.renderLayer;
  }

  CALayer<DRCALayerStorageProtocol> *layer = folly::get_default(_layerReuseMap, reuseKey, nil);

  if (!layer) {
    // The outer border/shadow container is always a DRCAWrapperLayer, so the host coordinator can
    // recognize and drive it.
    if (reuseKey.isOuterShadowContainer) {
      layer = [DRCAWrapperLayer layer];
    } else if (self.isPreview && layerType == RenderLayerType::VIEW_3D) {
      // Previews get a plain layer instead of a live SceneKit renderer. A
      // preview is a still thumbnail, so standing up a Metal device and
      // driving a render loop for one buys nothing.
      layer = [[DRCALayer alloc] init];
    } else {
      layer = layerWithType(layerType);
    }
    if (supportsImageDetection(layerType)) {
      DRVideoLayer *const videoLayer = DESafeCastToClass(layer, DRVideoLayer);
      videoLayer.imageDetector = _imageDetector;
    }
    layer.dr_reuseKey = reuseKey;
    layer.dr_propertyState = [DRCALayerPropertyState new];
    _layerReuseMap[reuseKey] = layer;
  }

  return layer;
}

#pragma mark - Native view touches

- (void)nativeViewTouchObserver:(DRNativeViewTouchObserver *)observer
                     identifier:(DRIdentifier)identifier
                          point:(CGPoint)point
                          force:(CGFloat)force
                         button:(diamond::engine::MouseButton)button
                          phase:(DRNativeViewTouchPhase)phase
{
  NSNumber *const key = @(identifier);
  if (phase == DRNativeViewTouchPhaseEnded || phase == DRNativeViewTouchPhaseCancelled) {
    [_nativeTouches removeObjectForKey:key];
    [_nativeTouchObserversByIdentifier removeObjectForKey:key];
    [self publishNativeViewTouches];
    return;
  }

  DRView *const observedView = observer.view;
  DRRenderStateInspector *const inspector = self.evaluator.renderStateInspector;
  if (!observedView || !inspector) {
    [_nativeTouches removeObjectForKey:key];
    [_nativeTouchObserversByIdentifier removeObjectForKey:key];
    [self publishNativeViewTouches];
    return;
  }

  const CGPoint outputPoint = [observedView convertPoint:point toView:self.outputView];
  NSArray<DEPatchIndexPathModel *> *const hitLayers = [inspector hitLayerAndInteractiveAncestorsForPoint:outputPoint];
  if (hitLayers.count == 0) {
    [_nativeTouches removeObjectForKey:key];
    [_nativeTouchObserversByIdentifier removeObjectForKey:key];
    [self publishNativeViewTouches];
    return;
  }

  _nativeTouches[key] = [DRAbstractTouch touchForHitLayers:hitLayers
                                                   atPoint:outputPoint
                                                 withForce:force
                                                    button:button
                                           touchIdentifier:identifier
                                         rendererInspector:inspector];
  [_nativeTouchObserversByIdentifier setObject:observer forKey:key];
  [self publishNativeViewTouches];
}

- (void)removeNativeTouchesForObserver:(DRNativeViewTouchObserver *)observer
{
  if (!observer) {
    return;
  }

  NSMutableArray<NSNumber *> *const identifiersToRemove = [NSMutableArray array];
  for (NSNumber *const identifier in _nativeTouches) {
    if ([_nativeTouchObserversByIdentifier objectForKey:identifier] == observer) {
      [identifiersToRemove addObject:identifier];
    }
  }
  [_nativeTouches removeObjectsForKeys:identifiersToRemove];
  for (NSNumber *const identifier in identifiersToRemove) {
    [_nativeTouchObserversByIdentifier removeObjectForKey:identifier];
  }
  if (identifiersToRemove.count > 0) {
    [self publishNativeViewTouches];
  }
}

- (void)publishNativeViewTouches
{
  NSArray<DRAbstractTouch *> *const touches = _nativeTouches.allValues;
  [self.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> input) {
    input.nativeViewTouches = touches;
  }];
}

- (CALayer<DRCALayerStorageProtocol> *)_configureLayer:(CALayer<DRCALayerStorageProtocol> *)layer
                                           renderLayer:(const diamond::engine::RenderLayer &)renderLayer
                                             hierarchy:(const diamond::engine::RenderLayerHierarchy &)hierarchy
                                           renderState:(const diamond::engine::RenderState &)renderState
                                           hasChildren:(BOOL)hasChildren
{
  // NON-CACHEABLE pre-pass: resolve async media (image bitmaps / video poster frames) and drive the
  // needs-configuration set, then build the wrapper/host/cache-key and hand off to
  // configureCacheableProperties (which skips the expensive per-type configuration when nothing
  // changed). This is the split that keeps persistent CAAnimations (animated GIFs) from restarting
  // every frame.
  using namespace diamond::engine;
  using namespace diamond::media;

  const CGFloat screenScale = self.screenScale;
  const CGSize screenSize = self.screenSize;
  CGSize size = diamond::toCGSize(renderLayer.size);

  // Set basic dr properties before the cache gate so reused layers are re-anchored every frame and
  // dr_lastChangeFrameNumber advances even on a cache hit (so _updateChangedLayer's double-configure
  // guard works).
  layer.dr_patchIndexPath = renderLayer.layerPath;
  layer.dr_lastChangeFrameNumber = self.frameNumber;

  const ID contentsId = renderLayer.contents;
  DRImage *image = nil;
  ImageRequestStatus imageStatus = ImageRequestStatus::NotFound;

  const BOOL resolvesImage = renderLayer.type == RenderLayerType::IMAGE ||
    renderLayer.type == RenderLayerType::DEFAULT || renderLayer.type == RenderLayerType::SCENE_GROUP;
  const BOOL isVideoLayer = renderLayer.type == RenderLayerType::VIDEO || renderLayer.type == RenderLayerType::HLS;
  const BOOL isParticleLayer = renderLayer.type == RenderLayerType::PARTICLE;
  const BOOL isStaticMapLayer = renderLayer.type == RenderLayerType::STATIC_MAP;
  const BOOL isMapViewLayer = renderLayer.type == RenderLayerType::MAP_VIEW;
  const BOOL isLottieLayer = renderLayer.type == RenderLayerType::LOTTIE;
  const BOOL isKeyframesLayer = renderLayer.type == RenderLayerType::KEYFRAMES;
  const BOOL isKeyframes1Layer = renderLayer.type == RenderLayerType::KEYFRAMES1;
  const BOOL isView3DLayer = renderLayer.type == RenderLayerType::VIEW_3D;
  const BOOL isModel3DLayer = renderLayer.type == RenderLayerType::MODEL_3D;
  const BOOL isGroup3DLayer = renderLayer.type == RenderLayerType::GROUP_3D;

  if (resolvesImage) {
    // Drive the needs-config set by image status so unresolved images are revisited on later frames
    // until Ready.
    if (contentsId != IDInvalid) {
      const folly::not_null_unique_ptr<diamond::renderer::DRImageResponse> imageResponse =
        [self.mediaManager imageWithId:contentsId forSize:size withScale:screenScale];
      imageStatus = imageResponse->status();
      if (imageStatus == ImageRequestStatus::NotFound) {
        [self.mediaManager requireResource:contentsId];
        [self markThatLayerNeedsConfiguration:renderLayer];
        // Reuse last frame's image so we don't flicker to blank while the resource loads.
        image = layer.dr_configurationCacheKey.image;
        [_imageDetector clearDetectedFeaturesForLayerPath:renderLayer.layerPath];
      } else if (imageStatus == ImageRequestStatus::RequestingPhotoLibrary) {
        [self markThatLayerNeedsConfiguration:renderLayer];
        image = imageResponse->image();
      } else if (imageStatus == ImageRequestStatus::Ready) {
        image = imageResponse->image();
        if ([_imageDetector needsImageDetectionForLayerPath:renderLayer.layerPath]) {
          if (CGImageRef img = image.CGImage) {
            [_imageDetector runDetectorOnImage:[CIImage imageWithCGImage:img] forLayerPath:renderLayer.layerPath];
          }
          [self markThatLayerNeedsConfiguration:renderLayer];
        } else {
          [self removeLayerFromNeedsConfiguration:renderLayer.layerPath];
        }
      }
    }
  } else if (isVideoLayer) {
    // Video/HLS are re-visited every frame (live playback / poster retry), so keep them in the
    // needs-config set unconditionally. DRVideoLayer owns private playback sublayers, so it is on the
    // viewRendererShouldRecurse NO-list; we never recurse into it.
    [self markThatLayerNeedsConfiguration:renderLayer];
    if (self.isPreview) {
      // Preview (the only mode the snapshot exporter runs in): resolve a synchronously-fetched first
      // frame instead of a live AVPlayer surface; the still is painted onto contents in the cacheable
      // part. Only fetch it once per layer.
      if (!layer.contents) {
        NSURL *videoURL = nil;
        if (renderLayer.type == RenderLayerType::HLS) {
          if (renderLayer.video) {
            NSString *const stringURL = [NSString stringWithUTF8String:renderLayer.video->HLSURL.c_str()];
            NSURL *const parsedURL = DEURLFromStringEncodingInvalidCharacters(stringURL);
            if (parsedURL && parsedURL.scheme && parsedURL.host) {
              videoURL = parsedURL;
            }
          }
        } else {
          videoURL = [self.mediaManager videoURLWithId:contentsId];
          if (!videoURL && contentsId != IDInvalid) {
            [self.mediaManager requireResource:contentsId];
          }
        }

        if (videoURL) {
          DRImage *const posterImage = [[DRAVPlayerItemCreator sharedCreator] getDRImageSyncFromURL:videoURL
                                                                                             atTime:kCMTimeInvalid];
          if (posterImage) {
            image = posterImage;
          }
        }
      }
    } else {
      // Live playback: DRVideoLayer's lazily-created playerLayer owns a single AVPlayer, and
      // setVideoURL:/updateVideoSettings: are idempotent, so playback continues across frames on the
      // reused layer instead of restarting.
      DRVideoLayer *const videoLayer = DESafeCastToClass(layer, DRVideoLayer);
      if (videoLayer) {
        if (renderLayer.type == RenderLayerType::HLS) {
          DRAVPlayerLayer *const playerLayer = videoLayer.playerLayer;
          NSURL *videoURL = nil;
          if (renderLayer.video) {
            NSString *const stringURL = [NSString stringWithUTF8String:renderLayer.video->HLSURL.c_str()];
            NSURL *const parsedURL = DEURLFromStringEncodingInvalidCharacters(stringURL);
            if (parsedURL && parsedURL.scheme && parsedURL.host) {
              videoURL = parsedURL;
            }
          }
          if (videoURL) {
            playerLayer.videoURL = videoURL;
            if (renderLayer.video && [playerLayer isReadyToPlay]) {
              [playerLayer updateVideoSettings:*renderLayer.video
                                  audioEnabled:self.shouldHandleMediaPlaybackAndCapture
                                     isRunning:self.isRunning
                            needsAudioMetering:[self _needsAudioMetering:layer.dr_patchIndexPath]
                                         reset:self.needsRendererReset];
              [self _updateAudioMeteringInfo:playerLayer.audioMeteringInfo forLayer:layer];
            }
            [self _updateNextTimedAsset:{
                                          .currentTime = playerLayer.currentTime,
                                          .duration = playerLayer.length,
                                          .naturalSize = playerLayer.naturalSize,
            }
                               forLayer:layer];
          } else if (contentsId != IDInvalid) {
            [self.mediaManager requireResource:contentsId];
          }
        } else {
          if ([_streamController isStream:contentsId]) {
            // Camera streams live on DRVideoLayer's stream layer. Do NOT read videoLayer.playerLayer on
            // this path: its getter tears down the stream layer, so it would be recreated empty every
            // frame and present its drawable a frame late (flicker).
            const VideoSettings &settings = *renderLayer.video;
            const bool freeze = !settings.playing;

            const CGSize naturalSize = [videoLayer updateForStream:contentsId
                                                  streamController:_streamController
                                                            freeze:freeze
                                                             scale:screenScale];

            if (renderLayer.widthIsAuto || renderLayer.heightIsAuto) {
              const CGSize videoSize = CGSizeMake(naturalSize.width / screenScale, naturalSize.height / screenScale);
              size = adjustLayerSize(renderLayer, size, videoSize, diamond::engine::ContentMode::RESIZE);
            }
            [self _updateNextTimedAsset:{
                                          .naturalSize = FloatVec2 {naturalSize.width, naturalSize.height},
            }
                               forLayer:layer];
          } else if ([[DRPhotoLibrary sharedLibrary] resourceIsVideoFromPhotoLibrary:contentsId]) {
            DRAVPlayerLayer *const playerLayer = videoLayer.playerLayer;
            playerLayer.libraryAsset = contentsId;
            [self _updateVideoLayer:layer withRenderLayer:renderLayer];
          } else {
            DRAVPlayerLayer *const playerLayer = videoLayer.playerLayer;
            NSURL *const videoURL = [self.mediaManager videoURLWithId:contentsId];
            if (videoURL) {
              playerLayer.videoURL = videoURL;
              [self _updateVideoLayer:layer withRenderLayer:renderLayer];
            } else {
              playerLayer.videoURL = nil;
              playerLayer.libraryAsset = IDInvalid;
              if (contentsId != IDInvalid) {
                [self.mediaManager requireResource:contentsId];
              }
            }
          }
        }
      }
    }
  } else if (isView3DLayer) {
    DRView3DLayer *const view3DLayer = DESafeCastToClass(layer, DRView3DLayer);
    if (view3DLayer) {
      BOOL resourcePending = NO;
      NSArray<DRView3DNodeDescriptor *> *const nodeDescriptors =
        DRView3DNodeDescriptorsForHierarchy(hierarchy, renderState, self.mediaManager, &resourcePending);
      view3DLayer.nodeDescriptors = nodeDescriptors;
      if (DRApplyView3DSettingsToLayer(view3DLayer, renderLayer, self.mediaManager, screenScale)) {
        resourcePending = YES;
      }
      // Unlike the CoreAnimation path, descriptors and settings are applied
      // together here, so this is the only pass with an opinion about the layer
      // and it can clear the flag as well as set it.
      if (resourcePending) {
        [self markThatLayerNeedsConfiguration:renderLayer];
      } else {
        [self removeLayerFromNeedsConfiguration:renderLayer.layerPath];
      }
    }
  } else if (isModel3DLayer || isGroup3DLayer) {
    // 3D Model and 3D Group layers are consumed by a parent 3D Scene layer as
    // SceneKit scene inputs. They do not draw into the 2D Core Animation tree
    // on their own.
  } else if (isParticleLayer) {
    // Particle effects don't start in preview (the still first frame isn't representative and sampling
    // more frames isn't ideal), so the whole per-frame configuration is skipped there.
    if (!self.isPreview) {
      DRCAEmitterLayer *const el = DESafeCastToClass(layer, DRCAEmitterLayer);
      if (el && renderLayer.particles) {
        el.opacity = diamond::toFloat(renderLayer.opacity);

        // Reset emitterPosition every frame so the emitter layer is always marked dirty (not cacheable).
        el.emitterPosition = CGPointZero;
        el.emitterPosition = diamond::toCGPoint(renderLayer.origin);

        el.seed = renderLayer.particles->randomSeed;

        CAEmitterCell *const cell = el.emitterCells[0];
        if (contentsId != IDInvalid) {
          DRImage *emitterImage = nil;
          const folly::not_null_unique_ptr<diamond::renderer::DRImageResponse> imageResponse =
            [self.mediaManager imageWithId:contentsId forSize:size withScale:screenScale];
          if (imageResponse->status() == ImageRequestStatus::NotFound) {
            [self.mediaManager requireResource:contentsId];
            [self markThatLayerNeedsConfiguration:renderLayer];
          } else if (imageResponse->status() == ImageRequestStatus::RequestingPhotoLibrary) {
            [self markThatLayerNeedsConfiguration:renderLayer];
          } else {
            emitterImage = imageResponse->image();
          }
          cell.contents = (__bridge id)emitterImage.CGImage;
        } else {
          cell.contents = (__bridge id)defaultParticleImage();
        }

        const ParticleLayer &params = *renderLayer.particles;

        setCellColor(el, cell, renderLayer.foregroundColor.getFirstColor());
        cell.birthRate = diamond::toFloat(params.birthrate);
        cell.lifetime = diamond::toFloat(params.lifetime);

        cell.velocity = params.velocity;
        cell.velocityRange = params.velocityRange;

        cell.emissionLongitude = toRadians(params.angle);
        cell.emissionRange = toRadians(params.angleRange);
        // Cell only takes a scalar scale, so always use x from the renderLayer scale.
        cell.scale = renderLayer.scale.x;
        cell.scaleSpeed = params.scaleChange;
        cell.xAcceleration = params.acceleration.x;
        cell.yAcceleration = params.acceleration.y;
        cell.zAcceleration = params.acceleration.z;

        const FloatVec4 delta =
          (params.colorChange.getFirstColor() - renderLayer.foregroundColor.getFirstColor()) * (1.0 / params.lifetime);
        cell.redSpeed = diamond::toFloat(delta.x);
        cell.greenSpeed = diamond::toFloat(delta.y);
        cell.blueSpeed = diamond::toFloat(delta.z);
        cell.alphaSpeed = diamond::toFloat(delta.w);

        size = {300, 300};
      }
    }
  } else if (isStaticMapLayer) {
    DRMapLayer *const mapLayer = DESafeCastToClass(layer, DRMapLayer);
    if (mapLayer) {
      mapLayer.appearance =
        renderLayer.mapSnapshot.has_value() ? renderLayer.mapSnapshot->appearance : AppearanceTheme::Default;
      if (mapLayer.bounds.size.width > 0 && mapLayer.bounds.size.height > 0) {
        mapLayer.contentMode = renderLayer.contentMode;
        if (renderLayer.mapSnapshot) {
          const auto mapSnapshot = *renderLayer.mapSnapshot;
          mapLayer.mapCenter = (CLLocationCoordinate2D) {mapSnapshot.center.x, mapSnapshot.center.y};
          mapLayer.mapSpan = (MKCoordinateSpan) {mapSnapshot.span.x, mapSnapshot.span.y};
          mapLayer.showPointsOfInterest = mapSnapshot.showPointsOfInterest;
        } else {
          mapLayer.mapCenter = (CLLocationCoordinate2D) {0, 0};
          mapLayer.mapSpan = (MKCoordinateSpan) {0, 0};
          mapLayer.showPointsOfInterest = YES;
        }
      }
    }
  } else if (isLottieLayer) {
    [self markThatLayerNeedsConfiguration:renderLayer];
    NSURL *const lottieURL = [self.mediaManager lottieAnimationURLWithId:contentsId];
    if (lottieURL) {
      DRLottieLayer *const lottieLayer = DESafeCastToClass(layer, DRLottieLayer);
      if (lottieLayer && renderLayer.video) {
        const VideoSettings &settings = *renderLayer.video;
        if (lottieLayer.bounds.size.width > 0 && lottieLayer.bounds.size.height > 0) {
          if (!self.isPreview) {
            if (self.isRunning) {
              [lottieLayer setFileURL:lottieURL withBackgroundQueue:_backgroundQueue];
              if (self.needsRendererReset) {
                [lottieLayer restart];
              }

              [lottieLayer setLoop:settings.loop];
              if (settings.scrubbing) {
                [lottieLayer seekToTime:settings.scrubTime];
              } else if (settings.playing) {
                [lottieLayer play];
                lottieLayer.rate = settings.rate;
              } else {
                [lottieLayer pause];
              }

              [self _updateNextTimedAsset:{
                                            .currentTime = lottieLayer.currentTime,
              }
                                 forLayer:layer];
            } else {
              [lottieLayer pause];
            }
          }
          lottieLayer.contentMode = renderLayer.contentMode;
        }
      }
    } else {
      [self.mediaManager requireResource:contentsId];
    }
  } else if (isKeyframesLayer) {
    [self markThatLayerNeedsConfiguration:renderLayer];
    NSURL *const keyframesURL = [self.mediaManager keyframesURLWithId:contentsId];
    if (keyframesURL) {
      DRKeyframesLayer *const kfLayer = DESafeCastToClass(layer, DRKeyframesLayer);
      if (kfLayer && renderLayer.video && kfLayer.bounds.size.width > 0 && kfLayer.bounds.size.height > 0) {
        const VideoSettings &settings = *renderLayer.video;
        [kfLayer setFileURL:keyframesURL withBackgroundQueue:_backgroundQueue];
        if (!self.isPreview) {
          if (self.isRunning) {
            if (self.needsRendererReset) {
              [kfLayer restart];
            }

            [kfLayer setLoop:settings.loop];
            if (settings.scrubbing) {
              [kfLayer seekToTime:settings.scrubTime];
            } else if (settings.playing) {
              [kfLayer play];
            } else {
              [kfLayer pause];
            }

            [self _updateNextTimedAsset:{
                                          .currentTime = kfLayer.currentTime,
            }
                               forLayer:layer];
          } else {
            [kfLayer pause];
          }
        }
        kfLayer.contentMode = renderLayer.contentMode;
      }
    } else {
      [self.mediaManager requireResource:contentsId];
    }
  } else if (isKeyframes1Layer) {
    [self markThatLayerNeedsConfiguration:renderLayer];
    DRKeyframes1Layer *const kfLayer = DESafeCastToClass(layer, DRKeyframes1Layer);
    if (kfLayer && renderLayer.video && kfLayer.bounds.size.width > 0 && kfLayer.bounds.size.height > 0) {
      const VideoSettings &settings = *renderLayer.video;
      kfLayer.vectorData = diamond::jsonFromUnstructured(settings.vectorData);
      if (!self.isPreview) {
        if (self.isRunning) {
          if (self.needsRendererReset) {
            [kfLayer restart];
          }

          [kfLayer setLoop:settings.loop];
          if (settings.scrubbing) {
            [kfLayer seekToTime:settings.scrubTime];
          } else if (settings.playing) {
            [kfLayer play];
          } else {
            [kfLayer pause];
          }

          [self _updateNextTimedAsset:{
                                        .currentTime = kfLayer.currentTime,
          }
                             forLayer:layer];
        } else {
          [kfLayer pause];
        }
      }
      kfLayer.contentMode = renderLayer.contentMode;
    }
  }

  const DRCARenderLayerHostPlan hostPlan(renderLayer);
  const BOOL needsContinuityLayer = [DRCACompositingContinuityPlanner shouldUseContinuityForHierarchy:hierarchy
                                                                                          renderState:renderState
                                                                                       isRenderedRoot:NO];
  CALayer<DRCALayerStorageProtocol> *wrapperLayer = nil;
  if (hostPlan.needsWrapperLayer()) {
    const DRCALayerReuseKey wrapperReuseKey = {
      .layerPath = renderLayer.layerPath,
      .isMaskParent = NO,
      .isOuterShadowContainer = YES,
    };
    wrapperLayer = [self _layerWithReuseKey:wrapperReuseKey andType:RenderLayerType::DEFAULT];
  }

  DRCARenderLayerHost *const host = [DRCARenderLayerHostCoordinator hostForContentLayer:layer
                                                                   needsContinuityLayer:needsContinuityLayer
                                                                           wrapperLayer:wrapperLayer];

  DRCAConfigurationCacheKey *const cacheKey = [[DRCAConfigurationCacheKey alloc]
       initWithLastDirtiedEngineFrame:renderLayer.lastDirtiedEngineFrame
                           screenSize:screenSize
                          screenScale:screenScale
                                image:image
                          imageStatus:imageStatus
                          hasChildren:hasChildren
    matchesEditingTextLayerIdentifier:(renderLayer.layerPath.legacyPatchID() == self.editingTextLayerIdentifier)
                         adjustedSize:size
                         wrapperLayer:wrapperLayer];

  configureCacheableProperties(layer,
                               renderLayer,
                               hostPlan,
                               host,
                               cacheKey,
                               _imageTileColors,
                               self.shouldRasterize,
                               self.isPreview,
                               self.needsRendererReset,
                               self.frameNumber,
                               self);

  if (@available(iOS 26.0, macOS 26.0, *)) {
    if (renderLayer.type == RenderLayerType::PRIVATE_REFLECTIVE_LAYER) {
      DRNativeViewContainer *const container = folly::get_default(_nativeViewContainers, renderLayer.layerPath, nil);
      [DESafeCastToClass(container, DRGlassViewContainer) updateGlassWithCornerRadius:renderLayer.cornerRadius];
    }
  }

  if (isMapViewLayer) {
    DRMapView *const mapView = folly::get_default(_mapViews, renderLayer.layerPath, nil);
    if (mapView) {
      mapView.frame = layer.bounds;
      mapView.mediaManager = self.mediaManager;
      const MapViewSettings settings = renderLayer.mapView.value_or(MapViewSettings {});
      [mapView updateWithSettings:settings interactionEnabled:!self.paused && !self.isPreview];
      if (mapView.hasUnresolvedAnnotationImages) {
        [self markThatLayerNeedsConfiguration:renderLayer];
      } else {
        [self removeLayerFromNeedsConfiguration:renderLayer.layerPath];
      }
    }
  }

  // Liquid Glass container: its silhouette is the merged (metaball) union of its element children.
  // Gather each element child's frame from the render state (children's origin/size/pivot are already in
  // the container's coordinate space) and hand them to the container to rebuild the shared SDF. Done
  // here, not in configureCacheableProperties(), because only this method has the hierarchy + render
  // state needed to reach the children.
  if (renderLayer.type == RenderLayerType::PRIVATE_REFLECTIVE_CONTAINER) {
    DRReflectiveContainerLayer *const container = DESafeCastToClass(layer, DRReflectiveContainerLayer);
    if (container) {
      container.smoothness = renderLayer.reflectiveContainerSmoothness;
      container.gaussianRadius = renderLayer.reflectiveContainerGaussianRadius;
      container.tintColor = renderLayer.backgroundColor.getFirstColor();
      JSONObj *const props =
        DESafeDictionary(diamond::engine::objectFromUnstructured(renderLayer.reflectiveContainerProps));
      if (props) {
        container.props = props;
      }

      NSMutableArray<NSDictionary<NSString *, id> *> *const shapes = [NSMutableArray array];
      for (const auto &childHierarchy : hierarchy.sublayers) {
        const diamond::engine::RenderLayer &child = renderState.getLayerMustCheckIfValid(childHierarchy.layerPath);
        if (!child.isValid() || child.type != RenderLayerType::PRIVATE_REFLECTIVE_ELEMENT) {
          continue;
        }
        [shapes addObject:reflectiveElementShapeForChild(child)];
      }
      container.childShapes = shapes;
    }
  }

  return host.layerToInsert;
}

#pragma mark - Explicit masks

// A node with explicit masks (hierarchy.maskedLayers) is built into a plain mask-parent container:
// its masked children become the parent's sublayers, and the node's own layer becomes the parent's
// `mask`. The mask-parent uses the isMaskParent reuse-key variant so it never collides with the
// node's content layer.
- (nullable CALayer<DRCALayerStorageProtocol> *)_buildMask:(const diamond::engine::RenderLayerHierarchy &)sub
                                               renderState:(const diamond::engine::RenderState &)renderState
                                                parentView:(nullable DRNativeViewContainer *)parentView
                                            nativeSubviews:(NSMutableArray<DRView *> *)nativeSubviews
{
  const auto &subLayer = renderState.getLayerMustCheckIfValid(sub.layerPath);
  if (!subLayer.isValid()) {
    return nil;
  }

  const DRCALayerReuseKey maskedLayerParentReuseKey = {
    .layerPath = subLayer.layerPath,
    .isMaskParent = YES,
    .isOuterShadowContainer = NO,
  };
  CALayer<DRCALayerStorageProtocol> *const maskedLayerParent = [self _layerWithReuseKey:maskedLayerParentReuseKey
                                                                                andType:RenderLayerType::DEFAULT];

  maskedLayerParent.dr_patchIndexPath = subLayer.layerPath;

  // Sparse walk: prune this masked subtree if its structure hasn't changed. Property-only updates
  // are picked up in the second pass.
  if ([self shouldSkipLayerHierarchy:sub]) {
    return maskedLayerParent;
  }

  maskedLayerParent.dr_lastChangeFrameNumber = self.frameNumber;

  NSMutableArray<CALayer<DRCALayerStorageProtocol> *> *const maskedLayers = [NSMutableArray array];
  for (const auto &maskedHierarchy : sub.maskedLayers) {
    const auto &masked = renderState.getLayerMustCheckIfValid(maskedHierarchy.layerPath);
    if (!masked.isValid()) {
      continue;
    }

    CALayer<DRCALayerStorageProtocol> *const layerToInsert = [self _maskSublayerForRenderLayer:masked
                                                                           withRenderHierarchy:maskedHierarchy
                                                                                   renderState:renderState
                                                                                    parentView:parentView
                                                                                nativeSubviews:nativeSubviews];

    [maskedLayers addObject:layerToInsert];
  }
  setSublayers(maskedLayers, maskedLayerParent);

  CALayer<DRCALayerStorageProtocol> *const layerToInsert = [self _maskSublayerForRenderLayer:subLayer
                                                                         withRenderHierarchy:sub
                                                                                 renderState:renderState
                                                                                  parentView:parentView
                                                                              nativeSubviews:nativeSubviews];

  if (maskedLayerParent.mask != layerToInsert) {
    maskedLayerParent.mask = layerToInsert;
  }

  return maskedLayerParent;
}

- (CALayer<DRCALayerStorageProtocol> *)_maskSublayerForRenderLayer:(const diamond::engine::RenderLayer &)renderLayer
                                               withRenderHierarchy:
                                                 (const diamond::engine::RenderLayerHierarchy &)renderHierarchy
                                                       renderState:(const diamond::engine::RenderState &)renderState
                                                        parentView:(nullable DRNativeViewContainer *)parentView
                                                    nativeSubviews:(NSMutableArray<DRView *> *)nativeSubviews
{
  const DRCALayerReuseKey maskLayerReuseKey = {
    .layerPath = renderLayer.layerPath,
    .isMaskParent = NO,
    .isOuterShadowContainer = NO,
  };

  CALayer<DRCALayerStorageProtocol> *const maskLayer = [self _layerWithReuseKey:maskLayerReuseKey
                                                                        andType:renderLayer.type];
  DRNativeViewContainer *const nativeSubview = folly::get_default(_nativeViewContainers, renderLayer.layerPath, nil);
  if (nativeSubview) {
    [nativeSubview prepareForPosition:diamond::toCGPoint(renderLayer.origin)
                                 size:diamond::toCGSize(renderLayer.size)
                                pivot:diamond::toCGPoint(renderLayer.pivot)];
    [nativeSubviews addObject:nativeSubview];
    [parentView placeNativeSubview:nativeSubview atIndex:nativeSubviews.count - 1];
  }

  CALayer<DRCALayerStorageProtocol> *const layerToInsert = [self _configureLayer:maskLayer
                                                                     renderLayer:renderLayer
                                                                       hierarchy:renderHierarchy
                                                                     renderState:renderState
                                                                     hasChildren:!renderHierarchy.sublayers.empty()];

  if (viewRendererShouldRecurse(renderLayer)) {
    [self _buildSublayersForHierarchy:renderHierarchy
                          renderState:renderState
                          parentLayer:maskLayer
                           parentView:nativeSubview];
  }

  return layerToInsert;
}

#pragma mark - Live video

- (void)_updateVideoLayer:(CALayer<DRCALayerStorageProtocol> *)layer
          withRenderLayer:(const diamond::engine::RenderLayer &)renderLayer
{
  DRVideoLayer *const videoLayer = DESafeCastToClass(layer, DRVideoLayer);
  DRAVPlayerLayer *const playerLayer = videoLayer.playerLayer;

  if (renderLayer.video && [playerLayer isReadyForDisplay]) {
    [playerLayer updateVideoSettings:*renderLayer.video
                        audioEnabled:self.shouldHandleMediaPlaybackAndCapture
                           isRunning:self.isRunning
                  needsAudioMetering:[self _needsAudioMetering:layer.dr_patchIndexPath]
                               reset:self.needsRendererReset];
    [self _updateAudioMeteringInfo:playerLayer.audioMeteringInfo forLayer:layer];
  }

  [self _updateNextTimedAsset:{
                                .currentTime = playerLayer.currentTime,
                                .duration = playerLayer.length,
                                .naturalSize = playerLayer.naturalSize,
  }
                     forLayer:layer];
}

- (void)_updateNextTimedAsset:(const diamond::engine::TimedAssetInfo &)info
                     forLayer:(CALayer<DRCALayerStorageProtocol> *)layer
{
  [self _updateNextTimedAsset:info forPatchIndexPath:layer.dr_patchIndexPath];
}

- (void)_updateNextTimedAsset:(const diamond::engine::TimedAssetInfo &)info
            forPatchIndexPath:(diamond::engine::PatchIndexPath)patchIndexPath
{
  if (!patchIndexPath.empty()) {
    _nextTimedAssetInfos[patchIndexPath] = info;
  }
}

- (void)requestsHaveFinishedForFrame:(int64_t)frameNumber
{
  [super requestsHaveFinishedForFrame:frameNumber];

  std::swap(_timedAssetInfos, _nextTimedAssetInfos);
  _nextTimedAssetInfos.clear();

  std::swap(_audioMeteringInfos, _nextAudioMeteringInfos);
  _nextAudioMeteringInfos.clear();

  std::swap(_audioStreamingInfos, _nextAudioStreamingInfos);
  _nextAudioStreamingInfos.clear();

  _mapViewOutputs.clear();
  for (const auto &[path, mapView] : _mapViews) {
    if (const auto output = [mapView takeOutputIfDirty]) {
      _mapViewOutputs[path] = *output;
    }
  }
}

#pragma mark - DREvaluatorRenderer

- (const diamond::engine::TimedAssetInfoMap)timedAssetInfos
{
  return _timedAssetInfos;
}

- (const diamond::engine::MapViewOutputMap)mapViewOutputs
{
  return _mapViewOutputs;
}

- (const diamond::engine::DetectedFeatureMap)detectedFeatures
{
  return _detectedFeatures;
}

- (const diamond::engine::AudioMeteringInfoMap)audioMeteringInfos
{
  return _audioMeteringInfos;
}

- (const diamond::engine::AudioStreamingInfoMap)audioStreamingInfos
{
  return _audioStreamingInfos;
}

- (void)updateWithSounds:(const diamond::engine::PlayingSounds &)sounds
{
  if (self.shouldHandleMediaPlaybackAndCapture) {
    const NSInteger frameNumber = self.nextFrameNumber;

    for (const diamond::engine::SoundSettings &settings : sounds.settings) {
      if (settings.type == diamond::engine::SoundPlaybackType::SOUND_RESOURCE) {
        DRAudioPlayer *const player = [self _audioPlayerForSettings:settings];
        if (player) {
          [player updateSoundSettings:settings
                              enabled:self.isRunning
                      withFrameNumber:frameNumber
                   needsAudioMetering:[self _needsAudioMetering:settings.playerPath]
                                reset:self.needsRendererReset];
          [self _updateNextTimedAsset:{
                                        .currentTime = player.currentTime,
                                        .duration = player.duration,
          }
                    forPatchIndexPath:settings.playerPath];
        } else {
          [self.mediaManager requireResource:settings.sound];
        }
      } else if (settings.type == diamond::engine::SoundPlaybackType::RAW_DATA) {
        DRStreamAudioPlayer *const player = [self _audioPlayerForStreamSettings:settings];
        if (player) {
          [player updateSoundSettings:settings
                              enabled:self.isRunning
                      withFrameNumber:frameNumber
                   needsAudioMetering:[self _needsAudioMetering:settings.playerPath]
                                reset:self.needsRendererReset];
        }
      }
    }

    if (_soundPlayers.count) {
      NSSet<DEPatchIndexPathModel *> *const unusedPlayerKeys =
        [_soundPlayers keysOfEntriesPassingTest:^BOOL(DEPatchIndexPathModel *key, DRAudioPlayer *player, BOOL *stop) {
          return player.updatedFrameNumber != frameNumber;
        }];
      [_soundPlayers removeObjectsForKeys:[unusedPlayerKeys allObjects]];

      [unusedPlayerKeys enumerateObjectsUsingBlock:^(DEPatchIndexPathModel *key, BOOL *stop) {
        self->_nextAudioMeteringInfos.erase(key.enginePatchIndexPath);
      }];
    }
    if (_streamPlayers.count) {
      NSSet<DEPatchIndexPathModel *> *const unusedPlayerKeys = [_streamPlayers
        keysOfEntriesPassingTest:^BOOL(DEPatchIndexPathModel *key, DRStreamAudioPlayer *player, BOOL *stop) {
          return player.updatedFrameNumber != frameNumber;
        }];
      [_streamPlayers removeObjectsForKeys:[unusedPlayerKeys allObjects]];

      [unusedPlayerKeys enumerateObjectsUsingBlock:^(DEPatchIndexPathModel *key, BOOL *stop) {
        self->_nextAudioMeteringInfos.erase(key.enginePatchIndexPath);
      }];
    }
  } else {
    [_soundPlayers removeAllObjects];
    [_streamPlayers removeAllObjects];
  }

  [_soundPlayers
    enumerateKeysAndObjectsUsingBlock:^(DEPatchIndexPathModel *key, DRAudioPlayer *soundPlayer, BOOL *stop) {
      if (soundPlayer.audioMeteringInfo.has_value()) {
        self->_nextAudioMeteringInfos[key.enginePatchIndexPath] = soundPlayer.audioMeteringInfo.value();
      } else {
        self->_nextAudioMeteringInfos.erase(key.enginePatchIndexPath);
      }
    }];

  [_streamPlayers
    enumerateKeysAndObjectsUsingBlock:^(DEPatchIndexPathModel *key, DRStreamAudioPlayer *streamPlayer, BOOL *stop) {
      if (streamPlayer.audioMeteringInfo.has_value()) {
        self->_nextAudioMeteringInfos[key.enginePatchIndexPath] = streamPlayer.audioMeteringInfo.value();
      } else {
        self->_nextAudioMeteringInfos.erase(key.enginePatchIndexPath);
      }
    }];
}

- (void)updateWithHaptics:(const diamond::engine::ReadyAndPlayingHaptics &)haptics
{
  if (self.needsRendererReset) {
    [_hapticPlayers removeAllObjects];
  }

  if (self.shouldHandleMediaPlaybackAndCapture) {
    for (const auto &haptic : haptics) {
      DEPatchIndexPathModel *const playerKey = [DEPatchIndexPathModel modelWithEnginePatchIndexPath:haptic.playerPath];
      DRHapticPlayer *player = _hapticPlayers[playerKey];
      if (!player) {
        player = [[DRHapticPlayer alloc] init];
        _hapticPlayers[playerKey] = player;
      }
      player.hapticType = haptic.type;
      player.customPattern = haptic.customPattern;

      if (haptic.lastPlayFrameNumber > player.lastPlayFrameNumber) {
        // Play with the haptic's own frame number (what the next update compares against), not the
        // renderer's current frame, since the two can be off by one.
        [player playWithFrameNumber:haptic.lastPlayFrameNumber];
      }
    }
  } else {
    [_hapticPlayers removeAllObjects];
  }
}

- (void)updateWithMediaCaptures:(const diamond::engine::MediaCaptures &)mediaCaptures
{
  [_mediaCapture updateWithMediaCaptures:mediaCaptures];
}

- (void)updateWithImageDetectorRequests:
  (const folly::F14FastMap<diamond::engine::PatchIndexPath, diamond::engine::ImageDetectorRequest> &)
    imageDetectorRequests
{
  if (!self.shouldHandleMediaPlaybackAndCapture) {
    return;
  }

  if (self.needsRendererReset) {
    [_imageDetector reset];
  }

  _detectedFeatures = _imageDetector.detectedFeatures;

  _imageDetector.imageRequests = imageDetectorRequests;
}

- (void)updateWithAudioMeteringRequests:
  (const folly::F14FastSet<diamond::engine::PatchIndexPath> &)audioMeteringRequests
{
  _audioMeteringRequests = audioMeteringRequests;
}

- (void)updateNeedsPhotoLibrary:(BOOL)needsPhotoLibrary
{
  if (needsPhotoLibrary && !self.isPreview) {
    [[DRPhotoLibrary sharedLibrary] fetchAndAuthorize];
  }
}

- (void)updateNeedsGPS:(BOOL)needsGPS
{
  DSetterReturnIfSameValue(_needsGPS, needsGPS);
  _needsGPS = needsGPS;

  if (!self.isPreview) {
    if (_needsGPS) {
      [[DRLocationManager sharedInstance] addObserver:self];
    } else {
      [[DRLocationManager sharedInstance] removeObserver:self];
    }
  }
}

- (void)updateOpenURL:(NSString *)urlString
{
  if (urlString.length == 0) {
    return;
  }
  DSetterReturnIfEqualObjects(_urlStringToOpen, urlString);
  _urlStringToOpen = urlString;
  __block diamond::engine::OpenURLResponse openURLResponse = {.url =
                                                                [urlString cStringUsingEncoding:NSUTF8StringEncoding]};

  BOOL appIsActive = NO;
#if TARGET_OS_IPHONE
  appIsActive = [[UIApplication sharedApplication] applicationState] == UIApplicationStateActive;
#elif TARGET_OS_OSX
  appIsActive = [NSApplication sharedApplication].isActive;
#endif
  if (!appIsActive) {
    [self.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> _Nonnull input) {
      openURLResponse.success = false;
      input.openURLResponse = openURLResponse;
    }];
    return;
  }

#if TARGET_OS_IPHONE
  NSURL *const url = DEURLFromStringEncodingInvalidCharacters(urlString);
  if (url && [url scheme] && [url host]) {
    auto __weak weakSelf = self;
    [[UIApplication sharedApplication]
                openURL:url
                options:@{}
      completionHandler:^(BOOL success) {
        [[weakSelf evaluator] threadSafeAccessUserInput:^(id<DRRendererUserInput> _Nonnull input) {
          openURLResponse.success = success;
          input.openURLResponse = openURLResponse;
        }];
        if (auto strongSelf = weakSelf) {
          strongSelf->_urlStringToOpen = nil;
        }
      }];
  }
#elif TARGET_OS_OSX
  bool result = false;
  NSURL *const url = DEURLFromStringEncodingInvalidCharacters(urlString);
  if (url && [url scheme] && [url host]) {
    result = [[NSWorkspace sharedWorkspace] openURL:url];
  }
  [self.evaluator threadSafeAccessUserInput:^(id<DRRendererUserInput> _Nonnull input) {
    openURLResponse.success = result;
    input.openURLResponse = openURLResponse;
  }];
  _urlStringToOpen = nil;
#endif
}

#pragma mark - Audio

- (BOOL)_needsAudioMetering:(const diamond::engine::PatchIndexPath &)patch
{
  return _audioMeteringRequests.contains(patch);
}

- (void)_updateAudioMeteringInfo:(const std::optional<diamond::engine::AudioMeteringInfo> &)info
                        forLayer:(CALayer<DRCALayerStorageProtocol> *)layer
{
  const auto patchIndexPath = layer.dr_patchIndexPath;
  if (patchIndexPath.empty()) {
    return;
  }

  if (info.has_value()) {
    _nextAudioMeteringInfos[patchIndexPath] = info.value();
  } else {
    _nextAudioMeteringInfos.erase(patchIndexPath);
  }
}

- (DRStreamAudioPlayer *)_audioPlayerForStreamSettings:(const diamond::engine::SoundSettings &)settings
{
  DEPatchIndexPathModel *const playerKey = [DEPatchIndexPathModel modelWithEnginePatchIndexPath:settings.playerPath];

  DRStreamAudioPlayer *player = _streamPlayers[playerKey];
  if (!player) {
    player = [DRStreamAudioPlayer new];
    _streamPlayers[playerKey] = player;
  }

  return player;
}

- (nullable DRAudioPlayer *)_audioPlayerForSettings:(const diamond::engine::SoundSettings &)settings
{
  NSURL *const soundURL = [self.mediaManager soundURLWithId:settings.sound];
  if (!soundURL) {
    return nil;
  }

  DEPatchIndexPathModel *const playerKey = [DEPatchIndexPathModel modelWithEnginePatchIndexPath:settings.playerPath];

  DRAudioPlayer *player = _soundPlayers[playerKey];

  // Recreate the player if the sound resource changed under the same path.
  if (player && player.resourceIdentifier != settings.sound) {
    [_soundPlayers removeObjectForKey:playerKey];
    player = nil;
  }

  if (!player) {
    player = [[DRAudioPlayer alloc] initWithResourceId:settings.sound soundURL:soundURL];
    _soundPlayers[playerKey] = player;
  }

  return player;
}

- (void)mediaCapture:(DRMediaCapture *)mediaCapture
  updateAudioMeteringInfo:(const std::optional<diamond::engine::AudioMeteringInfo> &)audioMeteringInfo
             recorderPath:(const diamond::engine::PatchIndexPath &)recorderPath
{
  const diamond::engine::PatchIndexPath copyRecorderPath = recorderPath;
  const std::optional<diamond::engine::AudioMeteringInfo> copyAudioMeteringInfo = audioMeteringInfo;

  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    auto strongSelf = weakSelf;
    if (strongSelf == nil) {
      return;
    }

    if (copyAudioMeteringInfo.has_value()) {
      strongSelf->_nextAudioMeteringInfos[copyRecorderPath] = copyAudioMeteringInfo.value();
    } else {
      strongSelf->_nextAudioMeteringInfos.erase(copyRecorderPath);
    }
  });
}

- (BOOL)mediaCapture:(DRMediaCapture *)mediaCapture
  needsAudioMeteringForRecorderPath:(const diamond::engine::PatchIndexPath &)recorderPath
{
  return [self _needsAudioMetering:recorderPath];
}

- (void)mediaCapture:(DRMediaCapture *)mediaCapture
  updateAudioStreamingInfo:(const std::optional<diamond::engine::AudioStreamingInfo> &)audioStreamingInfo
              recorderPath:(const diamond::engine::PatchIndexPath &)recorderPath
{
  // Skip empty samples: the previous frame's info is flushed at the frame boundary, so ignoring an
  // empty sample here preserves an earlier real sample instead of clearing it.
  if (!audioStreamingInfo.has_value()) {
    return;
  }

  __block diamond::engine::PatchIndexPath copyRecorderPath = recorderPath;
  __block diamond::engine::AudioStreamingInfo copyAudioStreamingInfo = *audioStreamingInfo;

  auto __weak weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf _updateAudioStreamingInfo:std::move(copyAudioStreamingInfo) recorderPath:std::move(copyRecorderPath)];
  });
}

- (void)_updateAudioStreamingInfo:(diamond::engine::AudioStreamingInfo)audioStreamingInfo
                     recorderPath:(diamond::engine::PatchIndexPath)recorderPath
{
  auto it = _nextAudioStreamingInfos.find(recorderPath);
  if (it == _nextAudioStreamingInfos.end() || it->second.format != audioStreamingInfo.format) {
    _nextAudioStreamingInfos[std::move(recorderPath)] = std::move(audioStreamingInfo);
  } else {
    // Same recorder and same format this frame: concatenate the newer samples onto the buffered ones.
    it->second.rawData.appendWithMove(std::move(audioStreamingInfo.rawData));
  }
}

#pragma mark - Snapshot

- (void)mediaCapture:(DRMediaCapture *)mediaCapture
  prepareSnapshotForLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
                 recorderPath:(const diamond::engine::PatchIndexPath &)recorderPath
            captureRequestNum:(uint16_t)captureRequestNum
{
  DEReportMustFixIfNotMainThread();

  NSUInteger lastSnapshotRequestNum = 0;
  auto recorderRequest = _lastSnapshotRequestPerRecorder.find(recorderPath);
  if (recorderRequest != _lastSnapshotRequestPerRecorder.end()) {
    lastSnapshotRequestNum = recorderRequest->second;
  }

  if (captureRequestNum && captureRequestNum != lastSnapshotRequestNum && self.shouldHandleMediaPlaybackAndCapture) {
    const CGFloat scale = self.screenScale;
    DRImage *const img = [self imageFromLayerPath:layerPath
                                            scale:scale
                                          flipped:YES
                                    updateShadows:YES
                             shouldPauseExecution:NO
                                           opaque:NO
                                          maxSize:CGSizeZero];

    if (img != nil) {
      // Record the request as handled only on a successful capture, so a failed one retries.
      _lastSnapshotRequestPerRecorder[recorderPath] = captureRequestNum;

      const DRIdentifier imageId = DIdentifierCreate();
      [self _saveImage:img
               resourceID:imageId
                  andSize:img.size
             recorderPath:recorderPath
        captureRequestNum:captureRequestNum];
    }
  }
}

- (void)_saveImage:(DRImage *)image
         resourceID:(DRIdentifier)imageId
            andSize:(CGSize)imageSize
       recorderPath:(const diamond::engine::PatchIndexPath &)recorderPath
  captureRequestNum:(uint16_t)captureRequestNum
{
  CGImageRef cgimage = image.CGImage;
  if (cgimage == nullptr) {
    return;
  }
  NSMutableData *const imageData = [NSMutableData data];
  CGImageDestinationRef destination = CGImageDestinationCreateWithData(
    (__bridge CFMutableDataRef)imageData, (__bridge CFStringRef)UTTypePNG.identifier, 1, NULL);
  if (destination == nullptr) {
    return;
  }
  CGImageDestinationAddImage(destination, cgimage, nil);
  if (CGImageDestinationFinalize(destination)) {
    [self mediaCapture:nil
      capturedImageData:imageData
              imageSize:imageSize
             resourceID:imageId
           recorderPath:recorderPath
      captureRequestNum:captureRequestNum];
  }
  CFRelease(destination);
}

#pragma mark - Preview

- (void)getPreviewFromRoot:(void (^)(DRImage *_Nullable))completion
{
  if (!completion) {
    return;
  }
  // Frame 0 while stopped means nothing has been rendered yet; step to the first frame first.
  if (0 == self.frameNumber && !self.isRunning) {
    [self updateRendererForPreview:^{
      dispatch_async(dispatch_get_main_queue(), ^{
        completion([self _generateImageFromRootLayer]);
      });
    }];
  } else {
    completion([self _generateImageFromRootLayer]);
  }
}

- (void)getPreviewFromRootFirstSublayer:(void (^)(DRImage *_Nullable))completion
{
  if (!completion) {
    return;
  }
  if (0 == self.frameNumber && !self.isRunning) {
    [self updateRendererForPreview:^{
      dispatch_async(dispatch_get_main_queue(), ^{
        completion([self _generateImageFromRootFirstSublayer]);
      });
    }];
  } else {
    completion([self _generateImageFromRootFirstSublayer]);
  }
}

- (void)drawPreviewInContext:(CGContextRef)context completion:(void (^)(void))completion
{
  if (0 == self.frameNumber && !self.isRunning) {
    auto __weak weakSelf = self;
    [self updateRendererForPreview:^{
      if (auto strongSelf = weakSelf) {
        CGContextSaveGState(context);
        const CGAffineTransform flipVertical = CGAffineTransformMake(1, 0, 0, -1, 0, strongSelf.screenSize.height);
        CGContextConcatCTM(context, flipVertical);
        [strongSelf->_root renderInContext:context];
        CGContextRestoreGState(context);
        completion();
      }
    }];
  }
}

- (nullable DRImage *)_generateImageFromRootLayer
{
  return [self imageFromRendererWithScale:self.screenScale
                                  flipped:YES
                            updateShadows:NO
                     shouldPauseExecution:NO
                                   opaque:YES
                                  maxSize:self.screenSize];
}

- (nullable DRImage *)_generateImageFromRootFirstSublayer
{
  CALayer<DRCALayerStorageProtocol> *const firstSublayer =
    DESafeCastToClassAndProtocol(_root.sublayers.firstObject, CALayer, DRCALayerStorageProtocol);
  return [self imageFromLayerPath:firstSublayer.dr_patchIndexPath
                            scale:self.screenScale
                          flipped:YES
                    updateShadows:NO
             shouldPauseExecution:NO
                           opaque:NO
                          maxSize:CGSizeZero];
}

NS_INLINE void
_renderLayer(CALayer<DRCALayerStorageProtocol> *layer, CGContextRef context, int height, CGFloat scale, BOOL flipped)
{
  CGContextSaveGState(context);
  if (flipped) {
    CGContextTranslateCTM(context, 0.0, height);
    CGContextScaleCTM(context, scale, -scale);
  }
  [layer renderInContext:context];
  CGContextRestoreGState(context);
}

// renderInContext: cannot capture a DRVideoLayer's live surface, so paint the current video frame onto
// its contents before rasterizing and clear it again afterward.
static void _showVideoFramesOfSource(CALayer *layer, CALayer<DRCALayerStorageProtocol> *sourceRoot)
{
  if (DRVideoLayer *const videoLayer = DESafeCastToClass(layer, DRVideoLayer)) {
    DRVideoLayer *const source =
      DESafeCastToClass(DRCASemanticFindLayerByPatchIndexPath(sourceRoot, videoLayer.dr_patchIndexPath), DRVideoLayer);
    if (DRImage *const frame = [source snapshot]) {
      videoLayer.contents = (__bridge id)frame.CGImage;
      videoLayer.contentsGravity = DRContentModeToContentsGravity(videoLayer.contentMode);
    }
  }
  for (CALayer *sublayer in layer.sublayers) {
    _showVideoFramesOfSource(sublayer, sourceRoot);
  }
}

NS_INLINE void _updateVideosForSnapshot(CALayer<DRCALayerStorageProtocol> *layer)
{
  if (DRVideoLayer *videoLayer = DESafeCastToClass(layer, DRVideoLayer)) {
    DRImage *const image = [videoLayer snapshot];
    videoLayer.contents = (__bridge id)image.CGImage;
    videoLayer.contentsGravity = DRContentModeToContentsGravity(videoLayer.contentMode);
  }
  for (CALayer<DRCALayerStorageProtocol> *sub in layer.sublayers) {
    _updateVideosForSnapshot(sub);
  }
}

static void _restoreVideosAfterSnapshot(CALayer<DRCALayerStorageProtocol> *layer)
{
  if (DESafeCastToClass(layer, DRVideoLayer)) {
    layer.contents = nil;
  }
  for (CALayer<DRCALayerStorageProtocol> *sub in layer.sublayers) {
    _restoreVideosAfterSnapshot(sub);
  }
}

- (void)_restoreStateAfterImageSnapshot:(BOOL)shouldPauseExecution
                              rootLayer:(CALayer<DRCALayerStorageProtocol> *)rootLayer
                           shouldResume:(BOOL)shouldResume
{
  _restoreVideosAfterSnapshot(rootLayer);

  if (shouldPauseExecution) {
    [self setPaused:!shouldResume];
  }
}

- (nullable DRImage *)imageFromRendererWithScale:(CGFloat)scale
                                         flipped:(BOOL)flipped
                                   updateShadows:(BOOL)shadowNeedsUpdate
                            shouldPauseExecution:(BOOL)shouldPauseExecution
                                          opaque:(BOOL)opaque
                                         maxSize:(CGSize)maxSize
{
  return [self imageFromLayerPath:_root.dr_patchIndexPath
                            scale:scale
                          flipped:flipped
                    updateShadows:shadowNeedsUpdate
             shouldPauseExecution:shouldPauseExecution
                           opaque:opaque
                          maxSize:maxSize];
}

- (nullable DRImage *)imageFromLayerPath:(const diamond::engine::PatchIndexPath &)layerPath
                                   scale:(CGFloat)scale
                                 flipped:(BOOL)flipped
                           updateShadows:(BOOL)shadowNeedsUpdate
                    shouldPauseExecution:(BOOL)shouldPauseExecution
                                  opaque:(BOOL)opaque
                                 maxSize:(CGSize)maxSize
{
  CALayer<DRCALayerStorageProtocol> *layer;
  if (_root.dr_patchIndexPath == layerPath) {
    layer = _root;
  } else {
    layer = DRCASemanticFindLayerByPatchIndexPath(_root, layerPath);
  }

  return [self _imageFromLayer:layer
                         scale:scale
                       flipped:flipped
                 updateShadows:shadowNeedsUpdate
          shouldPauseExecution:shouldPauseExecution
                        opaque:opaque
                       maxSize:maxSize];
}

- (void)showVideoFramesOfRenderer:(DRRenderer *)renderer
{
  DRViewRenderer *const source = DESafeCastToClass(renderer, DRViewRenderer);
  if (source && source->_root && _root) {
    _showVideoFramesOfSource(_root, source->_root);
  }
}

- (void)showMapsOfRenderer:(DRRenderer *)renderer completion:(void (^)(void))completion
{
  DRViewRenderer *const source = DESafeCastToClass(renderer, DRViewRenderer);
  dispatch_group_t const group = dispatch_group_create();
  for (const auto &entry : source ? source->_mapViews : decltype(_mapViews) {}) {
    DRMapView *const copy = folly::get_default(_mapViews, entry.first, nil);
    if (!copy) {
      continue;
    }
    // MapKit does not draw a map that is not in a window; the copy shows the picture instead.
    copy.mapView.hidden = YES;
    dispatch_group_enter(group);
    [entry.second snapshotWithCompletion:^(CGImageRef _Nullable image) {
      copy.renderLayer.contents = (__bridge id)image;
      copy.renderLayer.contentsGravity = kCAGravityResize;
      dispatch_group_leave(group);
    }];
  }
  dispatch_group_notify(group, dispatch_get_main_queue(), completion);
}

- (nullable DRImage *)compositedImageWithScale:(CGFloat)scale
{
  return _root ? DRCompositedLayerImage(_root, scale) : nil;
}

- (nullable DRImage *)imageFromLegacyLayerID:(DRIdentifier)legacyLayerID
                                       scale:(CGFloat)scale
                                     flipped:(BOOL)flipped
                               updateShadows:(BOOL)shadowNeedsUpdate
                        shouldPauseExecution:(BOOL)shouldPauseExecution
                                      opaque:(BOOL)opaque
                                     maxSize:(CGSize)maxSize
{
  CALayer<DRCALayerStorageProtocol> *layer;
  if (_root.dr_patchIndexPath.legacyPatchID() == legacyLayerID) {
    layer = _root;
  } else {
    layer = DRCASemanticFindLayerByLegacyIdentifier(_root, legacyLayerID, 0);
  }

  return [self _imageFromLayer:layer
                         scale:scale
                       flipped:flipped
                 updateShadows:shadowNeedsUpdate
          shouldPauseExecution:shouldPauseExecution
                        opaque:opaque
                       maxSize:maxSize];
}

- (nullable DRImage *)_imageFromLayer:(CALayer<DRCALayerStorageProtocol> *)layer
                                scale:(CGFloat)scale
                              flipped:(BOOL)flipped
                        updateShadows:(BOOL)shadowNeedsUpdate
                 shouldPauseExecution:(BOOL)shouldPauseExecution
                               opaque:(BOOL)opaque
                              maxSize:(CGSize)maxSize
{
  BOOL shouldResume = NO;
  if (self.isRunning && shouldPauseExecution) {
    shouldResume = YES;
    [self setPaused:YES];
  }

  if (!self.isPreview) {
    _updateVideosForSnapshot(layer);
  }

  const CGSize currentSize = CGSizeEqualToSize(CGSizeZero, maxSize) ? layer.bounds.size : maxSize;

  const int pixelsHigh = static_cast<int>(currentSize.height * scale);

  DRImage *_Nullable snapshotImage = nil;

  if (currentSize.width <= 1. || currentSize.height <= 1.) {
    [self _restoreStateAfterImageSnapshot:shouldPauseExecution rootLayer:layer shouldResume:shouldResume];
    return nil;
  }

#if TARGET_OS_IPHONE
  UIGraphicsImageRenderer *const renderer = [[UIGraphicsImageRenderer alloc] initWithSize:currentSize];
  UIImage *const tmpImg = [renderer imageWithActions:^(UIGraphicsImageRendererContext *_Nonnull context) {
    _renderLayer(layer, context.CGContext, pixelsHigh, scale, !flipped);
  }];
  CGImageRef const image = tmpImg.CGImage;
  if (image) {
    snapshotImage = [DRImage imageWithCGImage:image scale:tmpImg.scale];
  }
#else
  int pixelsWide = static_cast<int>(currentSize.width * scale);
  CGContextRef context = NULL;
  CGColorSpaceRef colorSpace;
  int bitmapBytesPerRow = (pixelsWide * 4);

  colorSpace = [[DRMainColorSpace deviceColorSpace] colorSpace].CGColorSpace;
  context = CGBitmapContextCreate(
    NULL, pixelsWide, pixelsHigh, 8, bitmapBytesPerRow, colorSpace, kCGImageAlphaPremultipliedLast);

  if (context == NULL) {
    [self _restoreStateAfterImageSnapshot:shouldPauseExecution rootLayer:layer shouldResume:shouldResume];
    return nil;
  }

  _renderLayer(layer, context, pixelsHigh, scale, flipped);

  CGImageRef imgRef = CGBitmapContextCreateImage(context);
  if (imgRef) {
    snapshotImage = [DRImage imageWithCGImage:imgRef scale:scale];
    CGImageRelease(imgRef);
  }
  CGContextRelease(context);
#endif

  [self _restoreStateAfterImageSnapshot:shouldPauseExecution rootLayer:layer shouldResume:shouldResume];
  return snapshotImage;
}

@end

NS_ASSUME_NONNULL_END
