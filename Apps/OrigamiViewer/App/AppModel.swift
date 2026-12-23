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
import OrigamiViewerCore
import SwiftUI
import UIKit
import os

private let log = Logger(subsystem: "com.origami.viewer", category: "Viewer")

/// App state: the prototype library, the player and USB/Simulator mirroring from Origami Studio.
@MainActor
@Observable
final class AppModel {
  let library: PrototypeLibrary
  let thumbnails = ThumbnailCache<UIImage>(load: ThumbnailRenderer.load)
  var alertMessage: String?

  @ObservationIgnored private var mirroring: MirroringService?
  @ObservationIgnored private let presenter = PlayerPresenter()
  @ObservationIgnored private var started = false

  init() {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    library = PrototypeLibrary(
      documentsURL: documents,
      samplesURL: Bundle.main.url(forResource: "Samples", withExtension: nil),
      extractArchive: { archive, directory in
        try DVPrototypeFiles.extractPrototypes(fromArchiveAt: archive, toDirectory: directory)
      })
  }

  func start() {
    guard !started else {
      return
    }
    started = true
    library.cleanUpInbox()
    let service = MirroringService(directory: library.documentsURL)
    service.onStart = { [weak self] controller in
      log.notice("Mirroring started from Origami Studio")
      self?.presenter.presentMirroring(controller)
    }
    service.onStop = { [weak self] in
      log.notice("Mirroring stopped")
      self?.presenter.dismissMirroring()
    }
    service.onReceive = { [weak self] url in
      log.notice("Received \(url.lastPathComponent, privacy: .public) from Origami Studio")
      self?.library.reload()
    }
    service.start()
    mirroring = service
    openFromLaunchArguments()
  }

  func open(_ prototype: Prototype) {
    log.notice("Opening \(prototype.fileName, privacy: .public)")
    library.markViewed(prototype)
    presenter.presentPrototype(at: prototype.url)
  }

  /// "Open in" / AirDrop / Files: the system hands over a copy (Documents/Inbox) or a security-scoped URL.
  func handleIncomingURL(_ url: URL) {
    guard url.isFileURL else {
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let inInbox = url.path.contains("/Documents/Inbox/")
    do {
      let imported = try library.importFile(at: url, move: inInbox)
      library.cleanUpInbox()
      if let first = imported.first {
        open(first)
      }
    } catch {
      alertMessage = error.localizedDescription
    }
  }

  func importFiles(_ urls: [URL]) {
    for url in urls {
      let scoped = url.startAccessingSecurityScopedResource()
      do {
        try library.importFile(at: url)
      } catch {
        alertMessage = error.localizedDescription
      }
      if scoped {
        url.stopAccessingSecurityScopedResource()
      }
    }
  }

  func shareableURL(for prototype: Prototype) -> URL? {
    do {
      return try DVPrototypeFiles.shareableURL(forPrototypeAt: prototype.url)
    } catch {
      alertMessage = error.localizedDescription
      return nil
    }
  }

  /// `-DVOpenPrototype <name>` opens a prototype (sample or document) at launch and
  /// `-DVSkipTips YES` turns off the exit tip; used by the CI smoke test.
  private func openFromLaunchArguments() {
    if UserDefaults.standard.bool(forKey: "DVSkipTips") {
      DVPlayerEnvironment.showsExitTip = false
    }
    guard let name = UserDefaults.standard.string(forKey: "DVOpenPrototype"), !name.isEmpty else {
      return
    }
    let all = library.samples + library.prototypes
    if let prototype = all.first(where: { $0.name == name || $0.fileName == name }) {
      // Let the first frame of the library appear before presenting.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        self?.open(prototype)
      }
    }
  }
}

/// Presents the player full screen with UIKit, so the prototype controls orientation and the status bar.
@MainActor
final class PlayerPresenter: NSObject, DVRendererViewControllerDelegate {
  private weak var player: DVRendererViewController?

  func presentPrototype(at url: URL) {
    present(DVRendererViewController(prototypeURL: url))
  }

  func presentMirroring(_ controller: DVRendererViewController) {
    if let current = player {
      current.closePrototype()
      current.presentingViewController?.dismiss(animated: false) { [weak self] in
        self?.present(controller)
      }
      return
    }
    present(controller)
  }

  func dismissMirroring() {
    guard let current = player, current.isMirroring else {
      return
    }
    dismiss(current)
  }

  func playerViewControllerDidRequestExit(_ controller: DVRendererViewController) {
    dismiss(controller)
  }

  private func present(_ controller: DVRendererViewController) {
    guard let root = Self.topViewController() else {
      return
    }
    controller.delegate = self
    player = controller
    root.present(controller, animated: true)
  }

  private func dismiss(_ controller: DVRendererViewController) {
    controller.closePrototype()
    controller.presentingViewController?.dismiss(animated: true)
    if player === controller {
      player = nil
    }
  }

  private static func topViewController() -> UIViewController? {
    let scene =
      UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
    var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}

/// Bridges the Objective-C mirroring listener to closures.
@MainActor
final class MirroringService: NSObject, DVMirroringListenerDelegate {
  var onStart: ((DVRendererViewController) -> Void)?
  var onStop: (() -> Void)?
  var onReceive: ((URL) -> Void)?
  private let listener: DVMirroringListener

  init(directory: URL) {
    listener = DVMirroringListener(prototypesDirectory: directory)
    super.init()
    listener.delegate = self
  }

  func start() {
    listener.startListening()
  }

  func mirroringListener(
    _ listener: DVMirroringListener, didStartMirroringWith controller: DVRendererViewController
  ) {
    onStart?(controller)
  }

  func mirroringListenerDidStopMirroring(_ listener: DVMirroringListener) {
    onStop?()
  }

  func mirroringListener(_ listener: DVMirroringListener, didReceivePrototypeAt url: URL) {
    onReceive?(url)
  }
}
