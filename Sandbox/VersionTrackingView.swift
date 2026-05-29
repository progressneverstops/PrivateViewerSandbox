//
//  VersionTrackingView.swift
//  Private Viewer
//
//  Part B (UI): Scratch-level "Save Points" interface
//

import SwiftUI

final class VersionTrackingViewModel: ObservableObject {
    @Published var snapshots: [VTSnapshot] = []
    @Published var selectedSnapshot: VTSnapshot? = nil
    @Published var changes: [VTFileChange] = []
    @Published var selectedChange: VTFileChange? = nil  // Track selected change for diff
    
    @Published var isWorking: Bool = false
    @Published var statusText: String = ""
    @Published var errorText: String? = nil
    
    @Published var showingNewSavePointPrompt: Bool = false
    @Published var newSavePointName: String = ""
    
    @Published var showingRestoreConfirm: Bool = false
    @Published var pendingRestoreScope: RestoreScope = .openFile
    @Published var openFileRelativePath: String?
    
    @Published var diff: FileDiff? = nil  // Store diff for selected change
    @Published var diffLoading: Bool = false

    enum RestoreScope: String {
        case openFile
        case entireWorkspace
    }
    
    func refreshSnapshots(workspaceRoot: URL) {
        snapshots = VersionTrackingManager.shared.listSnapshots(workspaceRoot: workspaceRoot)
        if selectedSnapshot == nil, let first = snapshots.first {
            selectedSnapshot = first
        }
    }
    
    func createSavePoint(workspaceRoot: URL, rootDisplayName: String) {
        isWorking = true
        errorText = nil
        statusText = "Creating Save Point…"
        
        VersionTrackingManager.shared.createSnapshot(
            workspaceRoot: workspaceRoot,
            rootDisplayName: rootDisplayName,
            name: newSavePointName.trimmingCharacters(in: .whitespacesAndNewlines),
            allowedExtensions: HTMLFileManager.supportedExtensions
        ) { result in
            self.isWorking = false
            switch result {
            case .success(let snap):
                self.statusText = "Saved: \(snap.name)"
                self.newSavePointName = ""
                self.refreshSnapshots(workspaceRoot: workspaceRoot)
                self.selectedSnapshot = snap
            case .failure(let err):
                self.errorText = err.localizedDescription
                self.statusText = ""
            }
        }
    }
    
    func computeChanges(workspaceRoot: URL) {
        guard let snap = selectedSnapshot else { return }
        isWorking = true
        errorText = nil
        statusText = "Checking Changes…"
        
        VersionTrackingManager.shared.computeChanges(
            workspaceRoot: workspaceRoot,
            snapshot: snap,
            allowedExtensions: HTMLFileManager.supportedExtensions
        ) { result in
            self.isWorking = false
            switch result {
            case .success(let changes):
                self.changes = changes
                let modified = changes.filter { $0.kind == .modified }.count
                let added = changes.filter { $0.kind == .added }.count
                let deleted = changes.filter { $0.kind == .deleted }.count
                self.statusText = "Changes: \(modified) modified, \(added) added, \(deleted) deleted"
            case .failure(let err):
                self.errorText = err.localizedDescription
                self.statusText = ""
            }
        }
    }
    
    func computeDiff(for change: VTFileChange, workspaceRoot: URL) {
        guard let snap = selectedSnapshot else { return }
        diffLoading = true
        diff = nil

        let currentFileURL = workspaceRoot.appendingPathComponent(change.relativePath)
        guard FileManager.default.fileExists(atPath: currentFileURL.path) else {
            diffLoading = false
            return
        }

        let snapshotDir = VersionTrackingManager.shared.snapshotDirectory(workspaceRoot: workspaceRoot, snapshotId: snap.id)
        let snapshotFileURL = snapshotDir?.appendingPathComponent(change.relativePath)
        
        guard let snapURL = snapshotFileURL, FileManager.default.fileExists(atPath: snapURL.path) else {
            diffLoading = false
            return
        }
        
        do {
            let currentContent = try String(contentsOf: currentFileURL, encoding: .utf8)
            let snapContent = try String(contentsOf: snapURL, encoding: .utf8)
            diff = FileDiffUtility.computeDiff(oldText: snapContent, newText: currentContent)
        } catch {
            print("Error reading file for diff: \(error)")
        }
        diffLoading = false
    }
    
    func restore(fileManager: HTMLFileManager, currentOpenFileRelativePath: String?) {
        let workspaceRoot = fileManager.workspaceRootDirectory
        guard let snap = selectedSnapshot else { return }
        
        let toRestore: [String]
        switch pendingRestoreScope {
        case .openFile:
            let liveOpenPath = currentOpenFileRelativePath?.trimmingCharacters(in: .whitespacesAndNewlines)
            openFileRelativePath = liveOpenPath
            guard let rel = liveOpenPath, !rel.isEmpty else {
                statusText = "Open a file first, then restore."
                return
            }
            guard snap.files.contains(where: { $0.relativePath == rel }) else {
                statusText = "Selected Save Point has no copy of the open file."
                return
            }
            toRestore = [rel]
        case .entireWorkspace:
            toRestore = snap.files.map { $0.relativePath }
        }
        
        if toRestore.isEmpty {
            statusText = "Nothing to restore."
            return
        }
        
        isWorking = true
        errorText = nil
        statusText = "Restoring…"
        
        VersionTrackingManager.shared.restoreFiles(workspaceRoot: workspaceRoot, snapshotId: snap.id, relativePaths: toRestore) { result in
            self.isWorking = false
            switch result {
            case .success:
                if self.pendingRestoreScope == .openFile {
                    self.statusText = "Restore complete (open file)."
                } else {
                    self.statusText = "Restore complete (\(toRestore.count) file(s))."
                }
                fileManager.notifyContentUpdatedAfterRestore(relativePaths: toRestore)
                self.computeChanges(workspaceRoot: workspaceRoot)
            case .failure(let err):
                self.errorText = err.localizedDescription
                self.statusText = ""
            }
        }
    }
    
    /// Paths that would be written for a given restore scope (for UI summary).
    func pathsToRestore(for scope: RestoreScope) -> [String] {
        guard let snap = selectedSnapshot else { return [] }
        switch scope {
        case .openFile:
            guard let rel = openFileRelativePath,
                  snap.files.contains(where: { $0.relativePath == rel }) else { return [] }
            return [rel]
        case .entireWorkspace:
            return snap.files.map { $0.relativePath }
        }
    }
    
    func pathsToRestoreForCurrentScope() -> [String] {
        pathsToRestore(for: pendingRestoreScope)
    }
}

struct VersionTrackingView: View {
    @ObservedObject var fileManager: HTMLFileManager
    let currentOpenFileRelativePath: () -> String?
    @StateObject private var vm = VersionTrackingViewModel()
    @Environment(\.dismiss) private var dismiss
    
    @State private var tab: Tab = .savePoints
    
    enum Tab: String, CaseIterable, Identifiable {
        case savePoints = "Save Points"
        case changes = "Changes"
        case restore = "Restore"
        case history = "History"  // New tab for timeline view
        var id: String { rawValue }
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Big, simple header
                VStack(alignment: .leading, spacing: 6) {
                    Text("Version Tracking")
                        .font(.title2.bold())
                    Text("Workspace: \(fileManager.workspaceRootDisplayName)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("Save Point Store: \(VersionTrackingManager.shared.resolvedStoreDirectoryPath(workspaceRoot: fileManager.workspaceRootDirectory))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                
                Picker("Tab", selection: $tab) {
                    ForEach(Tab.allCases) { t in
                        Text(t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                
                if vm.isWorking {
                    ProgressView(vm.statusText.isEmpty ? "Working…" : vm.statusText)
                        .padding()
                } else if !vm.statusText.isEmpty {
                    Text(vm.statusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 8)
                        .padding(.horizontal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                
                if let err = vm.errorText {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                        .padding(.top, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                
                Divider().padding(.top, 8)
                
                content
                    .onAppear {
                        vm.openFileRelativePath = currentOpenFileRelativePath()
                        vm.refreshSnapshots(workspaceRoot: fileManager.workspaceRootDirectory)
                    }
                    .onChange(of: vm.selectedSnapshot?.id) {
                        vm.openFileRelativePath = currentOpenFileRelativePath()
                        vm.computeChanges(workspaceRoot: fileManager.workspaceRootDirectory)
                    }
                    .onChange(of: tab) {
                        vm.openFileRelativePath = currentOpenFileRelativePath()
                        if tab == .restore, vm.selectedSnapshot != nil {
                            vm.computeChanges(workspaceRoot: fileManager.workspaceRootDirectory)
                        }
                    }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        vm.refreshSnapshots(workspaceRoot: fileManager.workspaceRootDirectory)
                        vm.computeChanges(workspaceRoot: fileManager.workspaceRootDirectory)
                    }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(vm.isWorking)
                }
            }
            .alert("New Save Point", isPresented: $vm.showingNewSavePointPrompt) {
                TextField("Name (optional)", text: $vm.newSavePointName)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    vm.createSavePoint(workspaceRoot: fileManager.workspaceRootDirectory, rootDisplayName: fileManager.workspaceRootDisplayName)
                }
            } message: {
                Text("This makes a copy of your workspace files (trackable types only).")
            }
            .alert("Restore files?", isPresented: $vm.showingRestoreConfirm) {
                Button("Cancel", role: .cancel) {}
                Button(vm.pendingRestoreScope == .openFile ? "Restore Open File" : "Restore Entire Workspace", role: .destructive) {
                    vm.restore(
                        fileManager: fileManager,
                        currentOpenFileRelativePath: currentOpenFileRelativePath()
                    )
                }
            } message: {
                if vm.pendingRestoreScope == .openFile {
                    Text("Restore open file from “\(vm.selectedSnapshot?.name ?? "Save Point")”. Only this file will be overwritten.")
                } else {
                    Text("Restore ENTIRE workspace from “\(vm.selectedSnapshot?.name ?? "Save Point")” — \(vm.pathsToRestoreForCurrentScope().count) file(s) will be overwritten.")
                }
            }
        }
    }
    
    @ViewBuilder
    private var content: some View {
        switch tab {
        case .savePoints:
            savePointsTab
        case .changes:
            changesTab
        case .restore:
            restoreTab
        case .history:
            historyTab
        }
    }
    
    private var savePointsTab: some View {
        VStack(spacing: 12) {
            Button(action: { vm.showingNewSavePointPrompt = true }) {
                HStack {
                    Image(systemName: "bookmark.fill")
                    Text("Create Save Point")
                        .font(.headline)
                    Spacer()
                }
                .padding()
                .background(Color.blue.opacity(0.15))
                .cornerRadius(12)
            }
            .disabled(vm.isWorking)
            .padding(.horizontal)
            .padding(.top, 12)
            
            List {
                Section(header: Text("Your Save Points")) {
                    if vm.snapshots.isEmpty {
                        Text("No save points yet. Tap “Create Save Point”.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(vm.snapshots) { snap in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(snap.name)
                                        .font(.headline)
                                    Text("\(snap.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if vm.selectedSnapshot?.id == snap.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { vm.selectedSnapshot = snap }
                        }
                    }
                }
            }
        }
    }
    
    private var changesTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Compared to:")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(vm.selectedSnapshot?.name ?? "None")
                    .font(.caption.bold())
                Spacer()
                Button(action: { vm.computeChanges(workspaceRoot: fileManager.workspaceRootDirectory) }) {
                    Label("Check", systemImage: "list.bullet.rectangle")
                }
                .disabled(vm.isWorking || vm.selectedSnapshot == nil)
            }
            .padding()
            
            List {
                if vm.selectedSnapshot == nil {
                    Text("Pick a Save Point first.")
                        .foregroundColor(.secondary)
                } else if vm.changes.isEmpty {
                    Text("No changes detected (or not checked yet).")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(vm.changes) { change in
                        HStack {
                            Image(systemName: icon(for: change.kind))
                                .foregroundColor(color(for: change.kind))
                                .frame(width: 20)
                            Text(change.relativePath)
                                .font(.system(.body, design: .monospaced))
                                .lineLimit(1)
                            Spacer()
                            Text(label(for: change.kind))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
    }
    
    private var restoreTab: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Restore")
                    .font(.headline)
                Text("Default restore only affects the file you currently have open. Use the full-workspace button only when you explicitly want everything from a Save Point.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            
            List {
                Section(header: Text("Save Point to restore from")) {
                    if vm.snapshots.isEmpty {
                        Text("No save points yet. Use the Save Points tab first.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(vm.snapshots) { snap in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(snap.name)
                                        .font(.headline)
                                    Text("\(snap.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(snap.files.count) file(s)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if vm.selectedSnapshot?.id == snap.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { vm.selectedSnapshot = snap }
                        }
                    }
                }
            }
            .frame(maxHeight: 220)
            
            VStack(alignment: .leading, spacing: 10) {
                let openFileCount = vm.pathsToRestore(for: .openFile).count
                let openFileLabel = vm.openFileRelativePath ?? "No file open"

                Text("Open file: \(openFileLabel)")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Button(role: .destructive, action: {
                    vm.pendingRestoreScope = .openFile
                    vm.showingRestoreConfirm = true
                }) {
                    HStack {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                        Text("Restore Open File")
                            .font(.headline)
                        Spacer()
                    }
                    .padding()
                    .background(Color.red.opacity(0.12))
                    .cornerRadius(12)
                }
                .disabled(vm.isWorking || vm.selectedSnapshot == nil || openFileCount == 0)

                let allCount = vm.pathsToRestore(for: .entireWorkspace).count
                Button(role: .destructive, action: {
                    vm.pendingRestoreScope = .entireWorkspace
                    vm.showingRestoreConfirm = true
                }) {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("Restore Entire Workspace State")
                            .font(.headline)
                        Spacer()
                    }
                    .padding()
                    .background(Color.orange.opacity(0.12))
                    .cornerRadius(12)
                }
                .disabled(vm.isWorking || vm.selectedSnapshot == nil || allCount == 0)
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
    }

    // MARK: - History Tab (Timeline View)

    private var historyTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Timeline")
                    .font(.headline)
                Spacer()
                Button(action: {
                    vm.refreshSnapshots(workspaceRoot: fileManager.workspaceRootDirectory)
                }) {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(vm.isWorking)
            }
            .padding()
            
            List {
                if vm.snapshots.isEmpty {
                    Text("No save points yet. Create one to see history.")
                        .foregroundColor(.secondary)
                } else {
                    // Show save points in reverse chronological order (newest first)
                    ForEach(vm.snapshots) { snap in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Circle()
                                    .fill(Color.blue)
                                    .frame(width: 12, height: 12)
                                    .padding(.leading, 4)
                                Text(snap.name)
                                    .font(.headline)
                                Spacer()
                                Text(snap.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vm.selectedSnapshot = snap
                                tab = .changes
                            }
                            
                            // Show changes from previous save point
                            if let prevSnap = vm.snapshots.first(where: { $0.id != snap.id }) {
                                // Find changes between previous and current
                                let changes = Self.diffSnapshots(snap, prevSnap)
                                if !changes.isEmpty {
                                    HStack {
                                        Text("\(changes.count) change(s) from previous save point:")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        Spacer()
                                    }
                                    
                                    ForEach(changes) { change in
                                        HStack {
                                            Image(systemName: icon(for: change.kind))
                                                .foregroundColor(color(for: change.kind))
                                                .frame(width: 16)
                                            Text(change.relativePath)
                                                .font(.system(.body, design: .monospaced))
                                                .lineLimit(1)
                                            Spacer()
                                            Text(label(for: change.kind))
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.bottom, 4)
                                    }
                                } else {
                                    HStack {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.green)
                                        Text("No changes from previous save point")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                        Spacer()
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
    }

    private static func diffSnapshots(_ current: VTSnapshot, _ previous: VTSnapshot) -> [VTFileChange] {
        let prevMap = Dictionary(uniqueKeysWithValues: previous.files.map { ($0.relativePath, $0.sha256) })
        var changes: [VTFileChange] = []
        for file in current.files {
            if let prevHash = prevMap[file.relativePath] {
                if file.sha256 != prevHash {
                    changes.append(VTFileChange(id: file.relativePath, relativePath: file.relativePath, kind: .modified))
                }
            } else {
                changes.append(VTFileChange(id: file.relativePath, relativePath: file.relativePath, kind: .added))
            }
        }
        let currentPaths = Set(current.files.map(\.relativePath))
        for rel in prevMap.keys where !currentPaths.contains(rel) {
            changes.append(VTFileChange(id: rel, relativePath: rel, kind: .deleted))
        }
        return changes.sorted { $0.relativePath < $1.relativePath }
    }

    private func icon(for kind: VTChangeKind) -> String {
        switch kind {
        case .modified: return "pencil.circle.fill"
        case .added: return "plus.circle.fill"
        case .deleted: return "minus.circle.fill"
        case .unchanged: return "checkmark.circle"
        }
    }
    
    private func color(for kind: VTChangeKind) -> Color {
        switch kind {
        case .modified: return .orange
        case .added: return .green
        case .deleted: return .red
        case .unchanged: return .secondary
        }
    }
    
    private func label(for kind: VTChangeKind) -> String {
        switch kind {
        case .modified: return "Modified"
        case .added: return "Added"
        case .deleted: return "Deleted"
        case .unchanged: return "Same"
        }
    }
}


