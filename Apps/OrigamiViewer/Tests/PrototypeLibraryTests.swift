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
import OrigamiViewerCore
import Testing

@MainActor
@Suite struct PrototypeLibraryTests {
  let root: URL
  let documents: URL
  let defaults: UserDefaults

  init() throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    documents = root.appendingPathComponent("Documents")
    try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
    defaults = UserDefaults(suiteName: UUID().uuidString)!
  }

  private func makeLibrary(extractor: @escaping PrototypeLibrary.ArchiveExtractor = { _, _ in [] }) -> PrototypeLibrary {
    PrototypeLibrary(documentsURL: documents, samplesURL: nil, defaults: defaults, extractArchive: extractor)
  }

  private func makeFile(_ name: String) throws -> URL {
    let url = root.appendingPathComponent(name)
    try Data("zip".utf8).write(to: url)
    return url
  }

  private func makeBundle(_ name: String) throws -> URL {
    let url = root.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    try Data("graph".utf8).write(to: url.appendingPathComponent("graph"))
    return url
  }

  @Test func importCopiesPrototypesAndRejectsOtherFiles() throws {
    let library = makeLibrary()
    let source = try makeFile("Feed.origami")
    let imported = try library.importFile(at: source)
    #expect(imported.map(\.name) == ["Feed"])
    #expect(FileManager.default.fileExists(atPath: source.path))
    #expect(library.prototypes.map(\.fileName) == ["Feed.origami"])

    let bundle = try makeBundle("Cards.diamond")
    try library.importFile(at: bundle, move: true)
    #expect(!FileManager.default.fileExists(atPath: bundle.path))
    #expect(Set(library.prototypes.map(\.fileName)) == ["Feed.origami", "Cards.diamond"])

    #expect(throws: PrototypeLibraryError.notAPrototype("notes.txt")) {
      try library.importFile(at: try makeFile("notes.txt"))
    }
  }

  @Test func importReplacesSameName() throws {
    let library = makeLibrary()
    try library.importFile(at: try makeFile("Feed.origami"))
    try library.importFile(at: try makeFile("Feed.origami"))
    #expect(library.prototypes.count == 1)
  }

  @Test func importExtractsArchives() throws {
    let library = makeLibrary { _, directory in
      let url = directory.appendingPathComponent("FromZip.origami")
      try Data("zip".utf8).write(to: url)
      return [url]
    }
    let imported = try library.importFile(at: try makeFile("Shared.zip"))
    #expect(imported.map(\.name) == ["FromZip"])
  }

  @Test func renameKeepsExtensionAndRejectsBadNames() throws {
    let library = makeLibrary()
    let prototype = try #require(try library.importFile(at: try makeFile("Feed.origami")).first)
    let renamed = try library.rename(prototype, to: "  News Feed ")
    #expect(renamed.fileName == "News Feed.origami")
    #expect(library.prototypes.map(\.fileName) == ["News Feed.origami"])

    #expect(throws: PrototypeLibraryError.invalidName) { try library.rename(renamed, to: "a/b") }
    #expect(throws: PrototypeLibraryError.invalidName) { try library.rename(renamed, to: " ") }
    let other = try #require(try library.importFile(at: try makeFile("Other.origami")).first)
    #expect(throws: PrototypeLibraryError.nameTaken("News Feed")) { try library.rename(other, to: "News Feed") }
  }

  @Test func deleteRemovesTheFile() throws {
    let library = makeLibrary()
    let prototype = try #require(try library.importFile(at: try makeBundle("Cards.diamond")).first)
    try library.delete(prototype)
    #expect(library.prototypes.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: prototype.url.path))
  }

  @Test func sortsByLastViewedOrName() throws {
    let library = makeLibrary()
    let a = try #require(try library.importFile(at: try makeFile("Alpha.origami")).first)
    let b = try #require(try library.importFile(at: try makeFile("Beta.origami")).first)
    library.markViewed(a, at: Date(timeIntervalSince1970: 100))
    library.markViewed(b, at: Date(timeIntervalSince1970: 200))
    #expect(library.prototypes.map(\.name) == ["Beta", "Alpha"])
    library.sortOrder = .name
    #expect(library.prototypes.map(\.name) == ["Alpha", "Beta"])
  }

  @Test func thumbnailsReuseUnchangedImagesAndReleaseOldVersions() throws {
    let library = makeLibrary()
    let original = try #require(try library.importFile(at: try makeFile("Feed.origami")).first)
    var loads = 0
    let cache = ThumbnailCache<NSObject> { _, finish in
      loads += 1
      finish(NSObject())
    }
    weak var first: NSObject?
    autoreleasepool {
      first = cache.image(for: original)
      #expect(first != nil)
      #expect(cache.image(for: original) === first)
      #expect(loads == 1)
    }

    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: original.url.path)
    library.reload()
    let updated = try #require(library.prototypes.first)
    weak var second: NSObject?
    autoreleasepool {
      second = cache.image(for: updated)
      #expect(second != nil)
    }
    #expect(first == nil)
    #expect(loads == 2)

    try library.delete(updated)
    cache.retainOnly(library.prototypes)
    #expect(second == nil)
  }

  @Test func lateThumbnailCannotReplaceANewerSave() throws {
    let library = makeLibrary()
    let original = try #require(try library.importFile(at: try makeFile("Feed.origami")).first)
    var requests: [@MainActor (NSObject?) -> Void] = []
    let cache = ThumbnailCache<NSObject> { _, finish in requests.append(finish) }
    #expect(cache.image(for: original) == nil)
    #expect(cache.image(for: original) == nil)
    #expect(requests.count == 1)

    try Data("updated".utf8).write(to: original.url)
    library.reload()
    let updated = try #require(library.prototypes.first)
    #expect(cache.image(for: updated) == nil)
    try #require(requests.count == 2)
    let latest = NSObject()
    requests[1](latest)
    requests[0](NSObject())
    #expect(cache.image(for: updated) === latest)
  }

  @Test func removingAPrototypeInvalidatesItsPendingThumbnail() throws {
    let library = makeLibrary()
    let prototype = try #require(try library.importFile(at: try makeFile("Feed.origami")).first)
    var requests: [@MainActor (NSObject?) -> Void] = []
    let cache = ThumbnailCache<NSObject> { _, finish in requests.append(finish) }
    #expect(cache.image(for: prototype) == nil)
    cache.retainOnly([])
    #expect(cache.image(for: prototype) == nil)
    try #require(requests.count == 2)
    requests[0](NSObject())
    #expect(cache.image(for: prototype) == nil)
    let replacement = NSObject()
    requests[1](replacement)
    #expect(cache.image(for: prototype) === replacement)
  }

  @Test func failedThumbnailCanRetryAndNotifyTheRow() async throws {
    let library = makeLibrary()
    let prototype = try #require(try library.importFile(at: try makeFile("Feed.origami")).first)
    var requests: [@MainActor (NSObject?) -> Void] = []
    let cache = ThumbnailCache<NSObject> { _, finish in requests.append(finish) }
    #expect(cache.image(for: prototype) == nil)
    try #require(requests.count == 1)
    requests[0](nil)
    try await confirmation("Thumbnail loaded") { changed in
      withObservationTracking {
        #expect(cache.image(for: prototype) == nil)
      } onChange: {
        changed()
      }
      try #require(requests.count == 2)
      requests[1](NSObject())
    }
    #expect(cache.image(for: prototype) != nil)
  }
}
