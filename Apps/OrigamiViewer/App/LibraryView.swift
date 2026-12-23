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

import OrigamiViewerCore
import SwiftUI
import UniformTypeIdentifiers

/// The home screen: header, mirroring banner, the sample and the prototypes on this device.
struct LibraryView: View {
  @Environment(AppModel.self) private var model
  @Environment(PrototypeLibrary.self) private var library
  @State private var showingSettings = false
  @State private var showingImporter = false
  @State private var renaming: Prototype?
  @State private var newName = ""
  @State private var deleting: Prototype?
  @State private var sharing: ShareItem?

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      List {
        Section {
          MirroringBanner()
        }
        if !library.samples.isEmpty {
          Section("Sample") {
            ForEach(library.samples) { row($0) }
          }
        }
        Section("Prototypes") {
          if library.prototypes.isEmpty {
            EmptyPrototypesRow()
          } else {
            ForEach(library.prototypes) { prototype in
              row(prototype)
                .swipeActions {
                  Button("Delete", role: .destructive) { deleting = prototype }
                }
            }
          }
        }
      }
      .listStyle(.insetGrouped)
      .refreshable { library.reload() }
      .accessibilityIdentifier("PrototypeList")
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .onChange(of: library.prototypes + library.samples) { _, prototypes in
      model.thumbnails.retainOnly(prototypes)
    }
    .sheet(isPresented: $showingSettings) { SettingsView() }
    .sheet(item: $sharing) { item in ActivityView(items: [item.url]) }
    .fileImporter(
      isPresented: $showingImporter,
      allowedContentTypes: ImportTypes.all,
      allowsMultipleSelection: true
    ) { result in
      if case .success(let urls) = result {
        model.importFiles(urls)
      }
    }
    .alert("Rename Prototype", isPresented: renamingBinding, presenting: renaming) { prototype in
      TextField("Name", text: $newName)
      Button("Cancel", role: .cancel) {}
      Button("Rename") { rename(prototype) }
    }
    .alert("Remove from Device?", isPresented: deletingBinding, presenting: deleting) { prototype in
      Button("Cancel", role: .cancel) {}
      Button("Remove", role: .destructive) { delete(prototype) }
    } message: { prototype in
      Text("\(prototype.name) will be deleted from this device.")
    }
    .alert("Origami Viewer", isPresented: alertBinding) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(model.alertMessage ?? "")
    }
  }

  private var header: some View {
    HStack(spacing: 12) {
      Theme.image("Origami-Icon-Public")
        .resizable()
        .scaledToFit()
        .frame(width: 36, height: 36)
      Text("Origami")
        .font(.system(size: 28, weight: .bold))
        .foregroundStyle(Theme.text)
      Spacer()
      CircleButton(systemImage: "plus", label: "Import Prototype") { showingImporter = true }
      CircleButton(image: Theme.glyph("ic-Home-Settings"), label: "Settings") { showingSettings = true }
        .accessibilityIdentifier("SettingsButton")
    }
    .padding(.horizontal, 16)
    .padding(.top, 6)
    .frame(height: 54)
  }

  private func row(_ prototype: Prototype) -> some View {
    PrototypeRow(prototype: prototype, thumbnail: model.thumbnails.image(for: prototype)) {
      menu(prototype)
    }
    .contentShape(Rectangle())
    .onTapGesture { model.open(prototype) }
    .contextMenu { menu(prototype) }
    .accessibilityIdentifier("Prototype-\(prototype.name)")
  }

  @ViewBuilder
  private func menu(_ prototype: Prototype) -> some View {
    Button {
      if let url = model.shareableURL(for: prototype) {
        sharing = ShareItem(url: url)
      }
    } label: {
      Label("Share Prototype", systemImage: "square.and.arrow.up")
    }
    if prototype.source == .documents {
      Button {
        newName = prototype.name
        renaming = prototype
      } label: {
        Label("Rename", systemImage: "pencil")
      }
      Button(role: .destructive) {
        deleting = prototype
      } label: {
        Label("Remove from Device", systemImage: "trash")
      }
    }
  }

  private func rename(_ prototype: Prototype) {
    do {
      try library.rename(prototype, to: newName)
    } catch {
      model.alertMessage = error.localizedDescription
    }
  }

  private func delete(_ prototype: Prototype) {
    do {
      try library.delete(prototype)
    } catch {
      model.alertMessage = error.localizedDescription
    }
  }

  private var renamingBinding: Binding<Bool> {
    Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
  }

  private var deletingBinding: Binding<Bool> {
    Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
  }

  private var alertBinding: Binding<Bool> {
    Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })
  }
}

struct ShareItem: Identifiable {
  let url: URL
  var id: URL { url }
}

enum ImportTypes {
  static let origami = UTType(importedAs: "com.facebook.origami.composition", conformingTo: .data)
  static let diamond = UTType(importedAs: "com.facebook.diamond.composition", conformingTo: .package)
  static let all: [UTType] = [origami, diamond, .zip]
}

private struct CircleButton: View {
  var image: Image?
  var systemImage: String?
  let label: String
  let action: () -> Void

  init(image: Image, label: String, action: @escaping () -> Void) {
    self.image = image
    self.label = label
    self.action = action
  }

  init(systemImage: String, label: String, action: @escaping () -> Void) {
    self.systemImage = systemImage
    self.label = label
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Group {
        if let image {
          image.resizable().scaledToFit().frame(width: 20, height: 20)
        } else if let systemImage {
          Image(systemName: systemImage).font(.system(size: 17, weight: .semibold))
        }
      }
      .foregroundStyle(Theme.text)
      .frame(width: 36, height: 36)
      .background(Circle().fill(Color(uiColor: .systemGray5)))
    }
    .accessibilityLabel(label)
  }
}

private struct MirroringBanner: View {
  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Theme.image("cable-icon")
        .resizable()
        .scaledToFit()
        .frame(width: 32, height: 32)
      VStack(alignment: .leading, spacing: 4) {
        Text("Mirror from Origami Studio by connecting your device via a USB cable.")
          .font(.subheadline)
          .foregroundStyle(Theme.text)
        Link("Origami Studio", destination: Theme.origamiWebsiteURL)
          .font(.subheadline.weight(.semibold))
      }
    }
    .padding(.vertical, 4)
  }
}

private struct EmptyPrototypesRow: View {
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "square.and.arrow.down")
        .font(.system(size: 24))
        .foregroundStyle(Theme.secondaryText)
        .frame(width: 32)
      Text("Run prototypes without the device connected by exporting from Studio or opening a shared file.")
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
    }
    .padding(.vertical, 6)
  }
}
