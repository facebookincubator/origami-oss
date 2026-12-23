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

import Foundation
import Observation

/// Keeps one thumbnail per prototype URL. Only NSCache retains the images.
@MainActor
@Observable
public final class ThumbnailCache<Image: AnyObject> {
  private final class Entry {
    let prototype: Prototype
    var isLoading = true

    init(_ prototype: Prototype) {
      self.prototype = prototype
    }
  }

  private let images = NSCache<NSURL, Image>()
  @ObservationIgnored private var entries: [URL: Entry] = [:]
  private let load: (URL, @escaping @MainActor (Image?) -> Void) -> Void

  public init(load: @escaping (URL, @escaping @MainActor (Image?) -> Void) -> Void) {
    self.load = load
  }

  public func image(for prototype: Prototype) -> Image? {
    access(keyPath: \.images)
    let url = prototype.url
    if let entry = entries[url], entry.prototype == prototype {
      if entry.isLoading { return nil }
      if let image = images.object(forKey: url as NSURL) { return image }
    }

    images.removeObject(forKey: url as NSURL)
    let entry = Entry(prototype)
    entries[url] = entry
    load(url) { [weak self, weak entry] image in
      // Replacing or removing the entry invalidates its pending load, even if the URL is reused.
      guard let self, let entry else { return }
      entry.isLoading = false
      if let image {
        self.withMutation(keyPath: \.images) {
          self.images.setObject(image, forKey: url as NSURL)
        }
      }
    }
    return images.object(forKey: url as NSURL)
  }

  public func retainOnly(_ prototypes: [Prototype]) {
    let current = Set(prototypes)
    for (url, entry) in entries where !current.contains(entry.prototype) {
      entries.removeValue(forKey: url)
      images.removeObject(forKey: url as NSURL)
    }
  }
}
