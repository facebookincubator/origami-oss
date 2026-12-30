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

#include "DRPixelBuffer.h"

#include <diamond/MediaCore/PixelBuffer.h>

namespace diamond::media {
static diamond::media::CameraFacing _toFXCamera(
    const engine::CameraType camera) {
  switch (camera) {
    case engine::CameraType::FrontFacing:
      return diamond::media::CameraFacing::Front;
    case engine::CameraType::RearFacing:
      return diamond::media::CameraFacing::Back;
    case engine::CameraType::None:
      return diamond::media::CameraFacing::Unspecified;
  }
}

DRPixelBuffer::DRPixelBuffer(
    const diamond::engine::Integer frame,
    std::shared_ptr<diamond::media::IPixelBuffer> buffer,
    const engine::CameraType camera,
    const bool needsMirroring)
    : frame_(frame),
      buffer_(std::move(buffer)),
      cameraFacing_(_toFXCamera(camera)),
      needsMirroring_(needsMirroring) {}

DRPixelBuffer::DRPixelBuffer(
    const diamond::engine::Integer frame,
    std::shared_ptr<diamond::media::IPixelBuffer> buffer,
    const diamond::media::CameraFacing camera,
    const bool needsMirroring)
    : frame_(frame),
      buffer_(std::move(buffer)),
      cameraFacing_(camera),
      needsMirroring_(needsMirroring) {}

#if __APPLE__
DRPixelBuffer::DRPixelBuffer(
    const diamond::engine::Integer frame,
    const diamond::engine::CameraType camera,
    CVPixelBufferRef _Nonnull pixelBuffer,
    CVPixelBufferLockFlags lockFlags,
    const diamond::media::ImageMetadata& imageMetadata,
    CMTime presentationTime,
    std::shared_ptr<diamond::media::BufferPool> bufferPool,
    bool wantChromaData,
    bool needsMirroring)
    : frame_(frame),
      buffer_(
          std::make_shared<diamond::media::LockedPixelBuffer>(
              pixelBuffer,
              lockFlags,
              imageMetadata,
              presentationTime,
              bufferPool,
              wantChromaData)),
      cameraFacing_(_toFXCamera(camera)),
      needsMirroring_(needsMirroring) {}

static diamond::media::ImageMetadata _imageMetadataFromCVImageBufferRef(
    CVImageBufferRef _Nonnull imageBufferRef,
    const bool needsMirroring,
    const int rotation) {
  diamond::media::ImageMetadata imageMetadata;
  imageMetadata.width =
      static_cast<int>(CVPixelBufferGetWidthOfPlane(imageBufferRef, 0));
  imageMetadata.height =
      static_cast<int>(CVPixelBufferGetHeightOfPlane(imageBufferRef, 0));
  imageMetadata.rotation = rotation;
  imageMetadata.flipVertically = needsMirroring;
  imageMetadata.fieldOfViewRadians = diamond::media::kDefaultFieldOfViewRadians;
  return imageMetadata;
}

DRPixelBuffer::DRPixelBuffer(
    const diamond::engine::Integer frame,
    const diamond::engine::CameraType camera,
    CVImageBufferRef _Nonnull imageBufferRef,
    CMTime presentationTime,
    std::shared_ptr<diamond::media::BufferPool> bufferPool,
    bool needsMirroring,
    int rotation)
    : frame_(frame),
      buffer_(
          std::make_shared<diamond::media::LockedPixelBuffer>(
              imageBufferRef,
              kCVPixelBufferLock_ReadOnly,
              _imageMetadataFromCVImageBufferRef(
                  imageBufferRef,
                  needsMirroring,
                  rotation),
              presentationTime,
              bufferPool,
              true)),
      cameraFacing_(_toFXCamera(camera)),
      needsMirroring_(needsMirroring) {}
#endif

std::shared_ptr<diamond::media::IPixelBuffer> DRPixelBuffer::pixelBuffer()
    const {
  return buffer_;
}

diamond::media::CameraFacing DRPixelBuffer::cameraOrigin() const {
  return cameraFacing_;
}

bool DRPixelBuffer::needsMirroring() const {
  return needsMirroring_;
}

diamond::engine::Integer DRPixelBuffer::frame() const {
  return frame_;
}

diamond::engine::Size DRPixelBuffer::size() const {
  const auto imgMetaData = buffer_->getImageMetadata();
  return {
      static_cast<diamond::engine::Float>(imgMetaData.width),
      static_cast<diamond::engine::Float>(imgMetaData.height)};
}
} // namespace diamond::media
