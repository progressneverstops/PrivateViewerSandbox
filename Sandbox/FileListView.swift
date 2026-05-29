//
//  FileListView.swift
//  Private Viewer
//
//  List view for browsing saved HTML/React files with folder support
//

import SwiftUI
import WebKit
import UIKit

struct FileListView: View {
    private struct BundledDashboardEntry: Identifiable {
        let id = UUID()
        let name: String
        let relativePath: String
        let isFolder: Bool
        let url: URL
    }

    @StateObject private var fileManager = HTMLFileManager.shared
    @StateObject private var authManager = AuthenticationManager.shared
@Binding var selectedFile: HTMLFile?
@Binding var openFiles: [HTMLFile]
@State private var showingDeleteAlert = false
    @State private var fileToDelete: HTMLFile?
    @State private var showingRenameAlert = false
    @State private var fileToRename: HTMLFile?
    @State private var newFileName: String = ""
    @State private var showingNewFolderAlert = false
    @State private var newFolderName: String = ""
    @State private var showingMovePicker = false
    @State private var fileToMove: HTMLFile?
    @State private var showingAIAssistant = false
    @State private var isAILoading = false
    @State private var showingBundledDashboardBrowser = false
    @State private var bundledDashboardPath: String = ""
    @State private var bundledDashboardEntries: [BundledDashboardEntry] = []
    @State private var searchText: String = ""
    @State private var workspaceSearchResults: [HTMLFile] = []
    /// Query string that `workspaceSearchResults` was built for (lowercased trimmed); empty means no workspace search applied.
    @State private var workspaceSearchAppliedQuery: String = ""
    @State private var searchGeneration: Int = 0
    @State private var workspaceSearchTask: Task<Void, Never>?
    @State private var sortOption: SortOption = .name
    @State private var sortAscending: Bool = true
    @AppStorage("FileListView.sortOption") private var persistedSortOptionRaw: String = "Name"
    @AppStorage("FileListView.sortAscending") private var persistedSortAscending: Bool = true

    private enum SortOption: String, CaseIterable, Identifiable {
        case name = "Name"
        case modified = "Last Modified"
        case created = "Created"
        case lastOpened = "Last Opened"
        case type = "Type"
        case starred = "Starred"

        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .name: return "textformat"
            case .modified: return "clock"
            case .created: return "sparkles"
            case .lastOpened: return "book"
            case .type: return "square.grid.2x2"
            case .starred: return "star"
            }
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Breadcrumb navigation
            if !fileManager.currentPath.isEmpty {
                HStack {
                    Button(action: {
                        fileManager.navigateToRoot()
                    }) {
                        Image(systemName: "house.fill")
                            .foregroundColor(.blue)
                    }
                    
                    ForEach(breadcrumbComponents(), id: \.path) { crumb in
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Button(action: {
                            fileManager.currentPath = crumb.path
                            fileManager.loadFiles()
                        }) {
                            Text(crumb.name)
                                .font(.subheadline)
                                .foregroundColor(.blue)
                        }
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        fileManager.navigateUp()
                    }) {
                        Image(systemName: "arrow.up.circle")
                            .foregroundColor(.blue)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(uiColor: .systemGray6))
            }
            
            // New folder button + AI Assistant + Show Hidden toggle
            HStack {
                Button(action: {
                    newFolderName = ""
                    showingNewFolderAlert = true
                }) {
                    Label("New Folder", systemImage: "folder.badge.plus")
                        .font(.subheadline)
                }
                
                // AI Assistant button
                Button(action: {
                    isAILoading = true
                    // If there's a file, select it first, then open AI
                    if let firstFile = fileManager.files.first(where: { !$0.isFolder }) {
                        selectedFile = firstFile
                    }
                    // Small delay to show animation
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showingAIAssistant = true
                        isAILoading = false
                    }
                }) {
                    HStack(spacing: 4) {
                        if isAILoading {
                            GIFView(gifName: "bird-animation", width: 16, height: 16)
                        } else {
                            Image("bird-icon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 16, height: 16)
                        }
                        Text("AI Assistant")
                    }
                        .font(.subheadline)
                        .foregroundColor(.blue)
                }
                
                Spacer()
                
                Menu {
                    Picker("Sort by", selection: $sortOption) {
                        ForEach(SortOption.allCases) { option in
                            Label(option.rawValue, systemImage: option.systemImage)
                                .tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                    
                    Button {
                        sortAscending.toggle()
                    } label: {
                        Label(sortAscending ? "Ascending" : "Descending",
                              systemImage: sortAscending ? "arrow.up" : "arrow.down")
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle")
                        .foregroundColor(.blue)
                }
                .padding(.trailing, 4)

                // Show Hidden toggle with badge
                Button(action: {
                    fileManager.showHiddenFiles.toggle()
                    fileManager.loadFiles()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: fileManager.showHiddenFiles ? "eye.fill" : "eye.slash")
                            .foregroundColor(fileManager.showHiddenFiles ? .cyan : .secondary)
                        if fileManager.hiddenFilesCount > 0 {
                            Text("\(fileManager.hiddenFilesCount)")
                                .font(.caption2.bold())
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.cyan))
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            
            Divider()
            
            // System `.searchable` needs a NavigationStack ancestor; this screen only uses a custom top bar in ContentView.
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search all files", text: $searchText)
                    .textFieldStyle(.plain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGray6))

            fileListContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: searchText) { newValue in
            workspaceSearchTask?.cancel()
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let query = trimmed.lowercased()
            if query.isEmpty {
                searchGeneration += 1
                workspaceSearchResults = []
                workspaceSearchAppliedQuery = ""
                return
            }
            searchGeneration += 1
            let generation = searchGeneration
            let querySnapshot = query
            workspaceSearchTask = Task {
                try? await Task.sleep(nanoseconds: 280_000_000)
                guard !Task.isCancelled else { return }
                let root = await MainActor.run { fileManager.workspaceRootDirectory }
                let showHidden = await MainActor.run { fileManager.showHiddenFiles }
                let results = await Task.detached(priority: .userInitiated) {
                    HTMLFileManager.searchWorkspaceFiles(
                        rootDirectory: root,
                        query: querySnapshot,
                        showHiddenFiles: showHidden
                    )
                }.value
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard generation == searchGeneration else { return }
                    let current = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard current == querySnapshot else { return }
                    workspaceSearchResults = results
                    workspaceSearchAppliedQuery = querySnapshot
                }
            }
        }
        .onDisappear {
            workspaceSearchTask?.cancel()
        }
        .onAppear {
            sortOption = SortOption(rawValue: persistedSortOptionRaw) ?? .name
            sortAscending = persistedSortAscending
        }
        .onChange(of: sortOption) { newValue in
            persistedSortOptionRaw = newValue.rawValue
        }
        .onChange(of: sortAscending) { newValue in
            persistedSortAscending = newValue
        }
        .alert("Delete \(fileToDelete?.isFolder == true ? "Folder" : "File")", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                if let file = fileToDelete {
                    fileManager.deleteFile(file)
                }
            }
        } message: {
            Text("Are you sure you want to delete \"\(fileToDelete?.fileName ?? "")\"?\(fileToDelete?.isFolder == true ? " All contents will be deleted." : "")")
        }
        .alert("Rename", isPresented: $showingRenameAlert) {
            TextField("New name", text: $newFileName)
            Button("Cancel", role: .cancel) { }
            Button("Rename") {
                if let file = fileToRename, !newFileName.isEmpty {
                    fileManager.renameFile(file, to: newFileName)
                }
            }
        } message: {
            Text("Enter a new name for \"\(fileToRename?.fileName ?? "")\"")
        }
        .alert("New Folder", isPresented: $showingNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) { }
            Button("Create") {
                if !newFolderName.isEmpty {
                    fileManager.createFolder(named: newFolderName)
                }
            }
        } message: {
            Text("Enter a name for the new folder")
        }
        .sheet(isPresented: $showingBundledDashboardBrowser) {
            NavigationView {
                List {
                    if !bundledDashboardPath.isEmpty {
                        Section {
                            Text("Path: /\(bundledDashboardPath)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    ForEach(bundledDashboardEntries) { entry in
                        HStack(spacing: 10) {
                            Image(systemName: entry.isFolder ? "folder.fill" : "doc.text.fill")
                                .foregroundColor(entry.isFolder ? .yellow : .orange)
                            Text(entry.name)
                            Spacer()
                            if entry.isFolder {
                                Image(systemName: "chevron.right")
                                    .foregroundColor(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if entry.isFolder {
                                bundledDashboardPath = entry.relativePath
                                loadBundledDashboardEntries()
                            } else {
                                selectedFile = HTMLFile(
                                    fileName: entry.name,
                                    fileURL: entry.url,
                                    lastModified: Date(),
                                    isStarred: false,
                                    tagColor: .none,
                                    itemType: .file,
                                    parentPath: bundledDashboardPath.isEmpty ? "BundledDashboard" : "BundledDashboard/\(bundledDashboardPath)"
                                )
                                showingBundledDashboardBrowser = false
                            }
                        }
                    }
                }
                .navigationTitle("Bundled Dashboard")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Close") { showingBundledDashboardBrowser = false }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            guard !bundledDashboardPath.isEmpty else { return }
                            var components = bundledDashboardPath.split(separator: "/").map(String.init)
                            _ = components.popLast()
                            bundledDashboardPath = components.joined(separator: "/")
                            loadBundledDashboardEntries()
                        } label: {
                            Image(systemName: "arrow.up.circle")
                        }
                        .disabled(bundledDashboardPath.isEmpty)
                    }
                }
            }
            .onAppear {
                if bundledDashboardEntries.isEmpty {
                    loadBundledDashboardEntries()
                }
            }
        }
        .sheet(isPresented: $showingMovePicker) {
            if let file = fileToMove {
                MoveDestinationPicker(fileToMove: file) { destination in
                    fileManager.moveFile(file, to: destination)
                }
            }
        }
        .fullScreenCover(isPresented: $showingAIAssistant) {
            NavigationView {
                if let file = selectedFile {
                    AIAssistantView(file: file)
                } else {
                    VStack(spacing: 16) {
                        Image("bird-icon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 60, height: 60)
                            .opacity(0.5)
                        Text("AI Assistant")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text("Select a file from the list to use AI Assistant")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle("AI Assistant")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("Close") {
                                showingAIAssistant = false
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            // Floating AI button overlay (only show if there are files)
            if !fileManager.files.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button(action: {
                            isAILoading = true
                            // Select first file if available, then open AI
                            if let firstFile = fileManager.files.first(where: { !$0.isFolder }) {
                                selectedFile = firstFile
                            }
                            // Small delay to show animation
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                showingAIAssistant = true
                                isAILoading = false
                            }
                        }) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.blue, Color.accentColor],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 56, height: 56)
                                    .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)

                                if isAILoading {
                                    GIFView(gifName: "bird-animation", width: 28, height: 28)
                                } else {
                                    Image("bird-icon")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 28, height: 28)
                                }
                            }
                        }
                        .padding(.trailing, 20)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var fileListContent: some View {
        List {
            // Bundled dashboard (loads via file URL so CSS/fonts/assets resolve)
            // Only show if user is authenticated and authorized
            if searchText.isEmpty, fileManager.currentPath.isEmpty, let dashboardFile = HTMLFileManager.bundledDashboardFile() {
                if authManager.canAccess(resource: "BundledDashboard") {
                    HStack(spacing: 8) {
                        dashboardBundledIcon()
                        Text("Dashboard (bundled)")
                    }
                    .foregroundColor(.blue)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        bundledDashboardPath = ""
                        loadBundledDashboardEntries()
                        showingBundledDashboardBrowser = true
                    }
                    .onLongPressGesture(minimumDuration: 0.35) { selectedFile = dashboardFile }
                    .listRowSeparator(.hidden)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .foregroundColor(.secondary)
                        Text("Dashboard (restricted)")
                            .foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Show auth error - user needs to sign in
                        print("🚫 Access denied: \(authManager.authError(for: "BundledDashboard"))")
                    }
                    .listRowSeparator(.hidden)
                }
            }
            if searchText.isEmpty, fileManager.currentPath.isEmpty, let morphFile = HTMLFileManager.bundledBodyMorphViewerFile() {
                if authManager.canAccess(resource: "BundledDashboard") {
                    HStack(spacing: 8) {
                        Image(systemName: "figure.stand")
                            .foregroundColor(.blue)
                        Text("Body 3D morph (bundled)")
                    }
                    .foregroundColor(.blue)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedFile = morphFile }
                    .listRowSeparator(.hidden)
                }
            }
            if filteredFiles.isEmpty {
                VStack(spacing: 20) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 60))
                        .foregroundColor(.gray)
                    Text(emptyListTitle)
                        .font(.headline)
                        .foregroundColor(.gray)
                    Text(emptyListSubtitle)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
                .listRowSeparator(.hidden)
            } else {
                ForEach(filteredFiles) { file in
                        FileRowView(
                            file: file,
                            onStar: {
                            fileManager.toggleStar(for: file)
                            },
                            isHidden: fileManager.isHidden(file),
                            showContainingFolder: !trimmedSearchQuery.isEmpty
                        )
                        .contentShape(Rectangle())
.onTapGesture {
    if file.isFolder {
        fileManager.navigateToFolder(file)
    } else {
        if !openFiles.contains(where: { $0.id == file.id }) {
            openFiles.append(file)
        }
        selectedFile = file
    }
}
                        .contextMenu {
                            // Star/Unstar
                            Button(action: {
                                fileManager.toggleStar(for: file)
                            }) {
                                Label(file.isStarred ? "Unstar" : "Star", 
                                      systemImage: file.isStarred ? "star.slash" : "star.fill")
                            }
                            
                            // Tags submenu (like Files app)
                            Menu {
                                ForEach(FileTagColor.allCases.filter { $0 != .none }, id: \.self) { color in
                                    Button(action: {
                                        fileManager.setTagColor(file.tagColor == color ? .none : color, for: file)
                                    }) {
                                        HStack {
                                            Circle()
                                                .fill(color.displayColor)
                                                .frame(width: 12, height: 12)
                                            Text(color.rawValue.capitalized)
                                            if file.tagColor == color {
                                                Spacer()
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                                
                                if file.tagColor != .none {
                                    Divider()
                                    Button(action: {
                                        fileManager.setTagColor(.none, for: file)
                                    }) {
                                        Label("Remove Tag", systemImage: "tag.slash")
                                    }
                                }
                            } label: {
                                Label("Tags", systemImage: "tag")
                            }
                            
                            // Hide/Unhide
                            Button(action: {
                                fileManager.toggleHidden(for: file)
                            }) {
                                Label(fileManager.isHidden(file) ? "Unhide" : "Hide", 
                                      systemImage: fileManager.isHidden(file) ? "eye" : "eye.slash")
                            }
                            
                            Divider()
                            
                            // Move
                            Button(action: {
                                fileToMove = file
                                showingMovePicker = true
                            }) {
                                Label("Move", systemImage: "folder")
                            }
                            
                            // Rename
                            Button(action: {
                                fileToRename = file
                                newFileName = file.fileName
                                showingRenameAlert = true
                            }) {
                                Label("Rename", systemImage: "pencil")
                            }
                            
                            Divider()
                            
                            // Delete
                            Button(role: .destructive, action: {
                                fileToDelete = file
                                showingDeleteAlert = true
                            }) {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                fileToDelete = file
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            
                            Button {
                                fileToRename = file
                                newFileName = file.fileName
                                showingRenameAlert = true
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .tint(.orange)
                            
                            Button {
                                fileManager.toggleHidden(for: file)
                            } label: {
                                Label(fileManager.isHidden(file) ? "Unhide" : "Hide",
                                      systemImage: fileManager.isHidden(file) ? "eye" : "eye.slash")
                            }
                            .tint(.cyan)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                fileManager.toggleStar(for: file)
                            } label: {
                                Label(file.isStarred ? "Unstar" : "Star",
                                      systemImage: file.isStarred ? "star.slash" : "star.fill")
                            }
                            .tint(.yellow)
                        }
                }
            }
        }
        .listStyle(.plain)
    }

    private var trimmedSearchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isWorkspaceSearchPending: Bool {
        !trimmedSearchQuery.isEmpty && trimmedSearchQuery != workspaceSearchAppliedQuery
    }

    private var emptyListTitle: String {
        if trimmedSearchQuery.isEmpty {
            return "No files saved"
        }
        if isWorkspaceSearchPending {
            return "Searching…"
        }
        return "No results"
    }

    private var emptyListSubtitle: String {
        if trimmedSearchQuery.isEmpty {
            return "Tap the import button to add HTML/React files"
        }
        if isWorkspaceSearchPending {
            return "Searching the whole workspace"
        }
        return "Try a different search term"
    }

    private var filteredFiles: [HTMLFile] {
        let query = trimmedSearchQuery
        if query.isEmpty {
            return sortFiles(fileManager.files)
        }
        guard query == workspaceSearchAppliedQuery else {
            return []
        }
        return sortFiles(workspaceSearchResults)
    }

    private func sortFiles(_ files: [HTMLFile]) -> [HTMLFile] {
        let folders = files.filter { $0.isFolder }
        let items = files.filter { !$0.isFolder }
        let sortedFolders = folders.sorted { a, b in
            a.fileName.localizedCaseInsensitiveCompare(b.fileName) == .orderedAscending
        }

        let sortedItems: [HTMLFile] = {
            switch sortOption {
            case .name:
                return items.sorted { a, b in
                    let cmp = a.fileName.localizedCaseInsensitiveCompare(b.fileName)
                    return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                }
            case .modified:
                return items.sorted { a, b in
                    sortAscending ? (a.lastModified < b.lastModified) : (a.lastModified > b.lastModified)
                }
            case .created:
                return items.sorted { a, b in
                    sortAscending ? (a.dateCreated < b.dateCreated) : (a.dateCreated > b.dateCreated)
                }
            case .lastOpened:
                return items.sorted { a, b in
                    sortAscending ? (a.lastOpened < b.lastOpened) : (a.lastOpened > b.lastOpened)
                }
            case .type:
                return items.sorted { a, b in
                    let extA = (a.fileName as NSString).pathExtension.lowercased()
                    let extB = (b.fileName as NSString).pathExtension.lowercased()
                    if extA == extB {
                        let cmp = a.fileName.localizedCaseInsensitiveCompare(b.fileName)
                        return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                    }
                    return sortAscending ? (extA < extB) : (extA > extB)
                }
            case .starred:
                return items.sorted { a, b in
                    if a.isStarred != b.isStarred {
                        return sortAscending ? (a.isStarred && !b.isStarred) : (!a.isStarred && b.isStarred)
                    }
                    let cmp = a.fileName.localizedCaseInsensitiveCompare(b.fileName)
                    return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                }
            }
        }()

        return sortedFolders + sortedItems
    }
    
    private func breadcrumbComponents() -> [(name: String, path: String)] {
        let components = fileManager.currentPath.components(separatedBy: "/")
        var result: [(name: String, path: String)] = []
        var currentPath = ""
        
        for component in components {
            if !component.isEmpty {
                currentPath = currentPath.isEmpty ? component : "\(currentPath)/\(component)"
                result.append((name: component, path: currentPath))
            }
        }
        
        return result
    }

    @ViewBuilder
    private func dashboardBundledIcon() -> some View {
        if let uiImage = UIImage(named: "lighthouse_icon") {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        } else if let uiImage = UIImage(named: "lighthouse_icon.png") {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        } else if let url = Bundle.main.url(forResource: "lighthouse_icon", withExtension: "png"),
                  let uiImage = UIImage(contentsOfFile: url.path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        } else if let url = Bundle.main.url(forResource: "lighthouse_icon", withExtension: "ico"),
                  let uiImage = UIImage(contentsOfFile: url.path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        } else {
            Text("🏝️")
                .font(.system(size: 18))
        }
    }

    private func bundledDashboardRootURL() -> URL? {
        // Prefer the directory that contains the bundled `user_dashboard.html`,
        // since app-bundle packaging can vary (and `url(forResource:..., withExtension:nil)` is unreliable for folders).
        if let dashboardFile = HTMLFileManager.bundledDashboardFile() {
            return dashboardFile.fileURL.deletingLastPathComponent()
        }

        if let bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("BundledDashboard", isDirectory: true),
           FileManager.default.fileExists(atPath: bundleRoot.path) {
            return bundleRoot
        }
        return nil
    }

    /// Fallback for bundles that flatten or optimize resources where directory enumeration is empty.
    private func bundledDashboardEntriesFromResourceCatalog(path: String) -> [BundledDashboardEntry] {
        guard let bundleRoot = bundledDashboardRootURL() else { return [] }

        let normalized = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let prefix = normalized.isEmpty ? "" : "\(normalized)/"

        var folderNames = Set<String>()
        var fileEntries: [BundledDashboardEntry] = []

        // Walk the whole bundle folder and then select only immediate children for the requested `path`.
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: bundleRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            guard ext == "html" || ext == "htm" else { continue }

            // Compute path relative to bundle root directory.
            let relPath: String
            if fileURL.path.hasPrefix(bundleRoot.path + "/") {
                relPath = String(fileURL.path.dropFirst(bundleRoot.path.count + 1))
            } else {
                continue
            }

            guard relPath.hasPrefix(prefix) else { continue }
            let remainder = String(relPath.dropFirst(prefix.count))
            guard !remainder.isEmpty else { continue }

            if let slashIndex = remainder.firstIndex(of: "/") {
                let directFolder = String(remainder[..<slashIndex])
                if !directFolder.isEmpty {
                    folderNames.insert(directFolder)
                }
            } else {
                // Immediate HTML file under the requested directory.
                let rel = normalized.isEmpty ? remainder : "\(normalized)/\(remainder)"
                fileEntries.append(
                    BundledDashboardEntry(
                        name: fileURL.lastPathComponent,
                        relativePath: rel,
                        isFolder: false,
                        url: fileURL
                    )
                )
            }
        }

        let folderEntries = folderNames.map { folder in
            BundledDashboardEntry(
                name: folder,
                relativePath: normalized.isEmpty ? folder : "\(normalized)/\(folder)",
                isFolder: true,
                // `url` is not used for folders (we only navigate by `relativePath`),
                // but keep it valid enough for debugging.
                url: bundleRoot.appendingPathComponent(normalized.isEmpty ? folder : "\(normalized)/\(folder)", isDirectory: true)
            )
        }

        return (folderEntries + fileEntries).sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder && !b.isFolder }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private func loadBundledDashboardEntries() {
        guard let bundleRoot = bundledDashboardRootURL() else {
            bundledDashboardEntries = []
            return
        }
        let targetDir = bundledDashboardPath.isEmpty
            ? bundleRoot
            : bundleRoot.appendingPathComponent(bundledDashboardPath, isDirectory: true)

        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: targetDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            bundledDashboardEntries = bundledDashboardEntriesFromResourceCatalog(path: bundledDashboardPath)
            return
        }

        var entries: [BundledDashboardEntry] = urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            let isDir = values?.isDirectory ?? false
            if !isDir {
                let ext = url.pathExtension.lowercased()
                guard ext == "html" || ext == "htm" else { return nil }
            }

            let relativePath: String
            if bundledDashboardPath.isEmpty {
                relativePath = url.lastPathComponent
            } else {
                relativePath = "\(bundledDashboardPath)/\(url.lastPathComponent)"
            }

            return BundledDashboardEntry(
                name: url.lastPathComponent,
                relativePath: relativePath,
                isFolder: isDir,
                url: url
            )
        }
        if entries.isEmpty {
            entries = bundledDashboardEntriesFromResourceCatalog(path: bundledDashboardPath)
        }

        bundledDashboardEntries = entries.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder && !b.isFolder }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

struct FileRowView: View {
    @ObservedObject var file: HTMLFile
    var onStar: () -> Void
    var isHidden: Bool = false
    /// When true (workspace search), show the parent folder path under the date.
    var showContainingFolder: Bool = false
    
    var body: some View {
        HStack(spacing: 0) {
            // Tag color bar (like Files app) - left edge
            if file.tagColor != .none {
                Rectangle()
                    .fill(file.tagColor.displayColor)
                    .frame(width: 4)
            } else {
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 4)
            }
            
            // File/Folder icon
            Image(systemName: file.isFolder ? "folder.fill" : iconForFile(file.fileName))
                .font(.title2)
                .foregroundColor(file.isFolder ? .yellow : colorForFile(file.fileName))
                .frame(width: 40)
                .opacity(isHidden ? 0.5 : 1.0)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(file.fileName)
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(isHidden ? 0.6 : 1.0)
                    
                    // Tag color dot (like Files app)
                    if file.tagColor != .none {
                        Circle()
                            .fill(file.tagColor.displayColor)
                            .frame(width: 8, height: 8)
                    }
                    
                    if file.isStarred {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundColor(.yellow)
                    }
                    
                    if isHidden {
                        Image(systemName: "eye.slash")
                            .font(.caption)
                            .foregroundColor(.cyan)
                    }
                }
                
                Text("Modified: \(file.lastModified, style: .relative)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if showContainingFolder, !file.parentPath.isEmpty {
                    Text(file.parentPath)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            // Star button
            Button(action: onStar) {
                Image(systemName: file.isStarred ? "star.fill" : "star")
                    .foregroundColor(file.isStarred ? .yellow : .gray)
            }
            .buttonStyle(.plain)
            
            Image(systemName: file.isFolder ? "chevron.right" : "chevron.right")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
    
    private func iconForFile(_ fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "doc.text.fill"
        case "js", "jsx": return "curlybraces"
        case "ts", "tsx": return "curlybraces.square"
        case "css": return "paintbrush.fill"
        case "swift": return "swift"
        case "py": return "chevron.left.forwardslash.chevron.right"
        case "json": return "curlybraces"
        case "md": return "doc.richtext"
        default: return "doc.text"
        }
    }
    
    private func colorForFile(_ fileName: String) -> Color {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return .orange
        case "js", "jsx": return .yellow
        case "ts", "tsx": return .blue
        case "css": return .pink
        case "swift": return .orange
        case "py": return .green
        case "json": return .purple
        default: return .blue
        }
    }
}

// MARK: - GIF View Component
// GIFView is defined in AnimatedGIFView.swift to avoid duplication
