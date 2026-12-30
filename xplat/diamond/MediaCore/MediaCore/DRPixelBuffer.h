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

#pragma once

#if __APPLE__
#include <CoreMedia/CMTime.h>
#include <CoreVideo/CVPixelBuffer.h>
#include <diamond/MediaCore/LockedPixelBuffer.h>
#endif

#include <diamond/MediaCore/BufferPool.h>
#include <diamond/MediaCore/PixelBuffer.h>
#include <diamond/foundation/media_capture_generated.h>
#include <diamond/foundation/types.h>

/// This class is used mainly as a wrapper of the real pixel buffer and to add a
/// few extra properties that we need. For example we need to preserve the
/// camera origin from the buffer or if we need to flip the image.

namespace diamond::media {
class DRPixelBuffer final {
 public:
  DRPixelBuffer(
      const diamond::engine::Integer frame,
      std::shared_ptr<diamond::media::IPixelBuffer> buffer,
      const engine::CameraType camera,
      const bool needsMirroring = false);

  DRPixelBuffer(
      const diamond::engine::Integer frame,
      std::shared_ptr<diamond::media::IPixelBuffer> buffer,
      const diamond::media::CameraFacing camera =
          diamond::media::CameraFacing::Front,
      const bool needsMirroring = false);

#if __APPLE__
  DRPixelBuffer(
      const diamond::engine::Integer frame,
      const engine::CameraType camera,
      CVPixelBufferRef _Nonnull pixelBuffer,
      CVPixelBufferLockFlags lockFlags,
      const diamond::media::ImageMetadata& imageMetadata,
      CMTime presentationTime,
      std::shared_ptr<diamond::media::BufferPool> bufferPool,
      bool wantChromaData = false,
      bool needsMirroring = false);

  DRPixelBuffer(
      const diamond::engine::Integer frame,
      const diamond::engine::CameraType camera,
      CVImageBufferRef _Nonnull imageBufferRef,
      CMTime presentationTime,
      std::shared_ptr<diamond::media::BufferPool> bufferPool,
      bool needsMirroring,
      int rotation);

#endif

  std::shared_ptr<diamond::media::IPixelBuffer> pixelBuffer() const;
  diamond::media::CameraFacing cameraOrigin() const;
  bool needsMirroring() const;
  diamond::engine::Integer frame() const;
  diamond::engine::Size size() const;

 private:
  const diamond::engine::Integer frame_;
  const std::shared_ptr<diamond::media::IPixelBuffer> buffer_;
  const diamond::media::CameraFacing cameraFacing_;
  const bool needsMirroring_;
};
} // namespace diamond::media
