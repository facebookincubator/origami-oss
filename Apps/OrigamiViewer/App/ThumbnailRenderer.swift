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

import OrigamiPlayer
import UIKit

/// Prototype thumbnails: the preview Origami Studio stored in the document, else the first
/// rendered frame, drawn inside the phone frame (iphone7_mask) like the Origami Viewer did.
@MainActor
enum ThumbnailRenderer {
  static func load(_ url: URL, completion: @escaping @MainActor (UIImage?) -> Void) {
    Task {
      let stored = await Task.detached(priority: .utility) {
        DVPrototypeFiles.storedPreviewImage(forPrototypeAt: url)
      }.value
      if let stored {
        completion(framed(stored))
        return
      }
      let rendered = await DVPrototypeFiles.renderPreviewImage(forPrototypeAt: url)
      completion(rendered.map(framed))
    }
  }

  nonisolated private static func framed(_ image: UIImage) -> UIImage {
    guard let phone = UIImage(named: "iphone7_mask") else {
      return image
    }
    let renderer = UIGraphicsImageRenderer(size: phone.size)
    return renderer.image { _ in
      phone.draw(in: CGRect(origin: .zero, size: phone.size))
      image.draw(in: CGRect(x: 11, y: 28, width: 70, height: 124))
    }
  }
}
