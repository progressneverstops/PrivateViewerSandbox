//
//  WorkspaceSearchView.swift
//  Private Viewer
//

import SwiftUI

struct WorkspaceSearchResult: Identifiable {
    let id = UUID()
    let url: URL
    let relativePath: String
}

struct WorkspaceSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var fileManager = HTMLFileManager.shared

    @State private var query: String
    @State private var isSearching: Bool = false
    @State private var results: [WorkspaceSearchResult] = []

    let onOpenFileURL: (URL) -> Void

    init(initialQuery: String? = nil, onOpenFileURL: @escaping (URL) -> Void) {
        _query = State(initialValue: initialQuery ?? "")
        self.onOpenFileURL = onOpenFileURL
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Search files…", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .onSubmit { performSearch() }
                    if !query.isEmpty {
                        Button(action: { query = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider()

                if isSearching {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Searching…")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 44))
                            .foregroundColor(.secondary)
                        Text(query.isEmpty ? "Search your workspace" : "No matches")
                            .font(.headline)
                        Text("Matches file names across your workspace folder.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(results) { item in
                        Button(action: {
                            onOpenFileURL(item.url)
                            dismiss()
                        }) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.url.lastPathComponent)
                                    .font(.body)
                                    .lineLimit(1)
                                Text(item.relativePath)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Search Workspace")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Search") { performSearch() }
                        .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    performSearch()
                }
            }
        }
    }

    private func performSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            results = []
            return
        }

        isSearching = true
        results = []

        let root = fileManager.workspaceRootDirectory
        let showHidden = fileManager.showHiddenFiles

        DispatchQueue.global(qos: .userInitiated).async {
            var found: [WorkspaceSearchResult] = []
            let maxResults = 300

            let skipDirNames: Set<String> = ["node_modules", ".git", "Pods", "DerivedData", ".build"]

            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: showHidden ? [] : [.skipsHiddenFiles]
            )

            while let url = enumerator?.nextObject() as? URL {
                if found.count >= maxResults { break }

                let name = url.lastPathComponent
                if !showHidden && name.hasPrefix(".") {
                    continue
                }

                // Skip common heavy directories
                if skipDirNames.contains(name) {
                    enumerator?.skipDescendants()
                    continue
                }

                // Only include supported file types
                let ext = url.pathExtension.lowercased()
                guard HTMLFileManager.supportedExtensions.contains(ext) else { continue }

                if name.localizedCaseInsensitiveContains(q) {
                    let rel = url.path.replacingOccurrences(of: root.path + "/", with: "")
                    found.append(WorkspaceSearchResult(url: url, relativePath: rel))
                }
            }

            DispatchQueue.main.async {
                self.results = found
                self.isSearching = false
            }
        }
    }
}

