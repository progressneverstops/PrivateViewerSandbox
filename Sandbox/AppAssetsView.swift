//
//  AppAssetsView.swift
//  Private Viewer
//
//  Interface to add images and assets for PWA/webpage rendering. Files are stored in
//  Documents/AppAssets and served via appassets:// so pages can reference them.
//

import SwiftUI
import UniformTypeIdentifiers

struct AppAssetsView: View {
    @State private var assetURLs: [URL] = []
    @State private var showingImporter = false
    @State private var errorMessage: String?
    @State private var copiedName: String?
    @Environment(\.dismiss) private var dismiss

    private let appAssetsDir = AppAssetsSchemeHandler.appAssetsDirectory
    private static let supportedTypes: [UTType] = [
        .image, .png, .jpeg, .gif, .svg, .webP,
        .movie, .quickTimeMovie, .mpeg4Movie,
        .font, .fileURL,
        UTType(filenameExtension: "glb"),
        UTType(filenameExtension: "gltf"),
        UTType(filenameExtension: "bin"),
        UTType(filenameExtension: "obj"),
        UTType(filenameExtension: "mtl"),
        UTType(filenameExtension: "ktx"),
        UTType(filenameExtension: "ktx2"),
        UTType(filenameExtension: "hdr"),
        UTType(filenameExtension: "exr"),
        UTType(filenameExtension: "basis")
    ]
    .compactMap { $0 }

    var body: some View {
      if #available(iOS 16.0, *) {
        NavigationStack {
          List {
            Section {
              Text("Add images and assets here so your PWA or webpage can use them. In HTML, reference as:")
                .font(.caption)
                .foregroundColor(.secondary)
              Text("appassets://localhost/YourFile.png")
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            }
            Section("Assets (\(assetURLs.count))") {
              if assetURLs.isEmpty {
                Text("No assets yet. Tap Add to import images or videos.")
                  .foregroundColor(.secondary)
                  .font(.subheadline)
              } else {
                ForEach(assetURLs, id: \.self) { url in
                  HStack {
                    assetIcon(for: url)
                    Text(url.lastPathComponent)
                      .lineLimit(1)
                    Spacer()
                    if copiedName == url.lastPathComponent {
                      Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption)
                    }
                  }
                  .contextMenu {
                    Button("Copy URL") {
                      let urlString = "appassets://localhost/\(url.lastPathComponent)"
                      UIPasteboard.general.string = urlString
                      copiedName = url.lastPathComponent
                      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedName = nil
                      }
                    }
                    Button("Delete", role: .destructive) {
                      try? FileManager.default.removeItem(at: url)
                      refreshList()
                    }
                  }
                }
              }
            }
          }
          .navigationTitle("App Assets")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Done") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
              Button(action: { showingImporter = true }) {
                Image(systemName: "plus.circle.fill")
              }
            }
          }
          .onAppear { refreshList() }
          .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: Self.supportedTypes,
            allowsMultipleSelection: true
          ) { result in
            switch result {
            case .success(let urls):
              for url in urls {
                guard url.startAccessingSecurityScopedResource() else { continue }
                defer { url.stopAccessingSecurityScopedResource() }
                let dest = appAssetsDir.appendingPathComponent(url.lastPathComponent)
                do {
                  if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                  }
                  try FileManager.default.copyItem(at: url, to: dest)
                } catch {
                  errorMessage = "Could not copy \(url.lastPathComponent): \(error.localizedDescription)"
                }
              }
              refreshList()
            case .failure(let error):
              errorMessage = error.localizedDescription
            }
          }
          .alert("Error", isPresented: .init(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { errorMessage = nil }
          } message: {
            if let msg = errorMessage { Text(msg) }
          }
        }
      } else {
        // Fallback on earlier versions
      }
    }

    private func refreshList() {
        assetURLs = (try? FileManager.default.contentsOfDirectory(at: appAssetsDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        assetURLs.sort { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func assetIcon(for url: URL) -> some View {
        let ext = url.pathExtension.lowercased()
        let icon: String
        if ["png", "jpg", "jpeg", "gif", "webp", "svg"].contains(ext) { icon = "photo" }
        else if ["mov", "mp4", "webm"].contains(ext) { icon = "video" }
        else { icon = "doc" }
        return Image(systemName: icon)
            .foregroundColor(.blue)
            .frame(width: 24, alignment: .center)
    }
}
