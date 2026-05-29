//
//  HTMLFileManager.swift
//  Private Viewer
//
//  Manages HTML/React file storage and retrieval with folder support
//

import Foundation
import SwiftUI

// MARK: - File Item (File or Folder)
enum FileItemType: Codable {
    case file
    case folder
}

// MARK: - File Tag Colors (like iOS Files app)
enum FileTagColor: String, CaseIterable, Codable {
    case red = "red"
    case orange = "orange"
    case yellow = "yellow"
    case green = "green"
    case blue = "blue"
    case purple = "purple"
    case gray = "gray"
    case none = "none"
    
    var displayColor: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .purple: return .purple
        case .gray: return .gray
        case .none: return .clear
        }
    }
    
    var systemColor: UIColor {
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        case .none: return .clear
        }
    }
}

class HTMLFile: Identifiable, ObservableObject, Equatable, Codable {
    let id: UUID
    @Published var fileName: String
    let fileURL: URL
    @Published var lastModified: Date
    @Published var dateCreated: Date
    @Published var lastOpened: Date
    @Published var isStarred: Bool
    @Published var tagColor: FileTagColor
    let itemType: FileItemType
    let parentPath: String // Relative path from documents root

    init(id: UUID = UUID(), fileName: String, fileURL: URL, lastModified: Date = Date(), dateCreated: Date = Date(), lastOpened: Date = Date(), isStarred: Bool = false, tagColor: FileTagColor = .none, itemType: FileItemType = .file, parentPath: String = "") {
        self.id = id
        self.fileName = fileName
        self.fileURL = fileURL
        self.lastModified = lastModified
        self.dateCreated = dateCreated
        self.lastOpened = lastOpened
        self.isStarred = isStarred
        self.tagColor = tagColor
        self.itemType = itemType
        self.parentPath = parentPath
    }
    
    var content: String? {
        guard itemType == .file else { return nil }
        guard let data = try? Data(contentsOf: fileURL),
              let content = String(data: data, encoding: .utf8) else {
            return nil
        }
        return content
    }
    
    var isFolder: Bool {
        return itemType == .folder
    }
    
    var relativePath: String {
        if parentPath.isEmpty {
            return fileName
        }
        return "\(parentPath)/\(fileName)"
    }
    
    // Equatable conformance
    static func == (lhs: HTMLFile, rhs: HTMLFile) -> Bool {
        return lhs.id == rhs.id
    }
    
    // Codable conformance
    enum CodingKeys: String, CodingKey {
        case id, fileName, fileURL, lastModified, dateCreated, lastOpened, isStarred, tagColor, itemType, parentPath
    }
    
    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        fileName = try container.decode(String.self, forKey: .fileName)
        fileURL = try container.decode(URL.self, forKey: .fileURL)
        let decodedLastModified = try container.decode(Date.self, forKey: .lastModified)
        lastModified = decodedLastModified
        // Backwards compatible: fall back to lastModified for files saved before these fields existed
        dateCreated = try container.decodeIfPresent(Date.self, forKey: .dateCreated) ?? decodedLastModified
        lastOpened = try container.decodeIfPresent(Date.self, forKey: .lastOpened) ?? decodedLastModified
        isStarred = try container.decode(Bool.self, forKey: .isStarred)
        tagColor = try container.decode(FileTagColor.self, forKey: .tagColor)
        itemType = try container.decode(FileItemType.self, forKey: .itemType)
        parentPath = try container.decode(String.self, forKey: .parentPath)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(fileName, forKey: .fileName)
        try container.encode(fileURL, forKey: .fileURL)
        try container.encode(lastModified, forKey: .lastModified)
        try container.encode(dateCreated, forKey: .dateCreated)
        try container.encode(lastOpened, forKey: .lastOpened)
        try container.encode(isStarred, forKey: .isStarred)
        try container.encode(tagColor, forKey: .tagColor)
        try container.encode(itemType, forKey: .itemType)
        try container.encode(parentPath, forKey: .parentPath)
    }
}

class HTMLFileManager: ObservableObject {
    static let shared = HTMLFileManager()
    
    /// File extensions considered "trackable/editable" by the app (used for file list + version tracking).
    static let supportedExtensions: Set<String> = [
        "html", "htm", "js", "jsx", "ts", "tsx", "txt", "css",
        // Programming languages
        "c", "cpp", "cxx", "cc", "c++", "swift",
        "rb", "py", "kt", "kts",
        "cs", "r", "dart", "go", "rs",
        // Shell scripts
        "sh", "bash", "zsh", "fish",
        // Mermaid diagrams
        "mmd", "mermaid",
        // 3D formats (view-only)
        "usdz", "usdc", "usda", "reality", "obj", "dae", "scn", "glb", "gltf", "fbx",
        // Databases + SQL scripts
        "db", "sqlite", "sqlite3", "sql", "ddl", "dml",
        // Data formats
        "csv", "tsv", "jsonl", "ndjson",
        // Framework-ish files (detected by content)
        "angular", "vue", "express",
        // Common config/docs
        "json", "xml", "md", "markdown",
        // Config files
        "yaml", "yml", "toml", "ini", "conf", "env"
    ]
    
    @Published var files: [HTMLFile] = []
    @Published var currentPath: String = "" // Current folder path relative to documents
    @Published var workspaceRootDisplayName: String = "App Documents"
    @Published var isUsingExternalWorkspace: Bool = false
    @Published var lastError: String? = nil
    @Published var showHiddenFiles: Bool = false // Toggle to show/hide hidden files
    
    private let documentsDirectory: URL
    private let starredFilesKey = "StarredFiles"
    private let hiddenFilesKey = "HiddenFiles"
    private let fileTagsKey = "FileTags"
    private let workspaceBookmarkKey = "WorkspaceRootBookmark"
    private(set) var workspaceRootURL: URL? = nil
    private var isAccessingWorkspace = false
    
    private init() {
        // IMMEDIATE: Only set up non-blocking state
        documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        
        // DEFER ALL BLOCKING WORK to background thread
        // This prevents black screen on launch when ContentView accesses HTMLFileManager.shared
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            // 1. Restore workspace (can block on security-scoped resource access)
            var (url, displayName, isExternal, accessing) = self.restoreWorkspaceFromBookmarkSync()
            var rootDir = url ?? self.documentsDirectory
            
            // 2. Load files (can block on large directories)
            let (loadedFiles, permissionDenied) = self.loadFilesSync(rootDirectory: rootDir, currentPath: "")
            
            // If we thought we had an external workspace but got permission denied, clear bookmark and use App Documents
            if permissionDenied && isExternal {
                if accessing, let u = url {
                    u.stopAccessingSecurityScopedResource()
                }
                UserDefaults.standard.removeObject(forKey: self.workspaceBookmarkKey)
                url = nil
                displayName = "App Documents"
                isExternal = false
                accessing = false
                rootDir = self.documentsDirectory
                let (reloaded, _) = self.loadFilesSync(rootDirectory: rootDir, currentPath: "")
                DispatchQueue.main.async {
                    self.workspaceRootURL = nil
                    self.workspaceRootDisplayName = "App Documents"
                    self.isUsingExternalWorkspace = false
                    self.isAccessingWorkspace = false
                    self.files = reloaded
                    self.lastError = "Previous folder is no longer accessible. Using App Documents. You can pick a folder again from the menu."
                }
                return
            }
            
            // Update @Published properties on MAIN thread only
            DispatchQueue.main.async {
                self.workspaceRootURL = url
                self.workspaceRootDisplayName = displayName
                self.isUsingExternalWorkspace = isExternal
                self.isAccessingWorkspace = accessing
                self.files = loadedFiles
            }
        }
    }
    
    deinit {
        if isAccessingWorkspace {
            workspaceRootURL?.stopAccessingSecurityScopedResource()
        }
    }
    
    private var rootDirectory: URL {
        return workspaceRootURL ?? documentsDirectory
    }

    /// Returns an HTMLFile for the bundled user_dashboard.html when loaded via `loadFileURL` so CSS, JS, and assets resolve correctly.
    static func bundledDashboardFile() -> HTMLFile? {
        guard let url = Bundle.main.url(forResource: "user_dashboard", withExtension: "html", subdirectory: "BundledDashboard") else { return nil }
        return HTMLFile(
            fileName: "user_dashboard.html",
            fileURL: url,
            lastModified: Date(),
            isStarred: false,
            tagColor: .none,
            itemType: .file,
            parentPath: "BundledDashboard"
        )
    }

    /// Bundled Phase 2 body visualizer (`vite build` output under `BundledDashboard/3D-v2-morph-choose/dist`).
    static func bundledBodyMorphViewerFile() -> HTMLFile? {
        guard let url = Bundle.main.url(
            forResource: "index",
            withExtension: "html",
            subdirectory: "BundledDashboard/3D-v2-morph-choose/dist"
        ) else { return nil }
        return HTMLFile(
            fileName: "index.html",
            fileURL: url,
            lastModified: Date(),
            isStarred: false,
            tagColor: .none,
            itemType: .file,
            parentPath: "BundledDashboard/3D-v2-morph-choose/dist"
        )
    }

    /// Workspace root directory (for background services like version tracking).
    /// Note: when using an external Files workspace, this points at the security-scoped folder URL.
    var workspaceRootDirectory: URL {
        return rootDirectory
    }
    
    var currentDirectory: URL {
        if currentPath.isEmpty {
            return rootDirectory
        }
        return rootDirectory.appendingPathComponent(currentPath)
    }
    
    // MARK: - Starred Files Persistence (UserDefaults only; no iCloud KVS to avoid entitlement requirement)
    private var starredFiles: Set<String> {
        get {
            let localArray = UserDefaults.standard.stringArray(forKey: starredFilesKey) ?? []
            return Set(localArray)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: starredFilesKey)
        }
    }
    
    // MARK: - Hidden Files Persistence
    private var hiddenFiles: Set<String> {
        get {
            let localArray = UserDefaults.standard.stringArray(forKey: hiddenFilesKey) ?? []
            return Set(localArray)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: hiddenFilesKey)
        }
    }
    
    func isHidden(_ file: HTMLFile) -> Bool {
        return hiddenFiles.contains(file.relativePath)
    }
    
    func toggleHidden(for file: HTMLFile) {
        var hidden = hiddenFiles
        if hidden.contains(file.relativePath) {
            hidden.remove(file.relativePath)
        } else {
            hidden.insert(file.relativePath)
        }
        hiddenFiles = hidden
        
        // Reload files to reflect change (may filter out if showHiddenFiles is off)
        loadFiles()
    }
    
    func unhideAll() {
        hiddenFiles = []
        loadFiles()
    }
    
    // MARK: - File Tags Persistence
    private var fileTags: [String: String] {
        get {
            return UserDefaults.standard.dictionary(forKey: fileTagsKey) as? [String: String] ?? [:]
        }
        set {
            UserDefaults.standard.set(newValue, forKey: fileTagsKey)
        }
    }
    
    func getTagColor(for file: HTMLFile) -> FileTagColor {
        let tagString = fileTags[file.relativePath] ?? "none"
        return FileTagColor(rawValue: tagString) ?? .none
    }
    
    func setTagColor(_ color: FileTagColor, for file: HTMLFile) {
        var tags = fileTags
        if color == .none {
            tags.removeValue(forKey: file.relativePath)
        } else {
            tags[file.relativePath] = color.rawValue
        }
        fileTags = tags
        file.tagColor = color
        
        // Re-sort files to reflect tag priority
        sortFiles()
    }
    
    func toggleStar(for file: HTMLFile) {
        var starred = starredFiles
        if starred.contains(file.relativePath) {
            starred.remove(file.relativePath)
            file.isStarred = false
        } else {
            starred.insert(file.relativePath)
            file.isStarred = true
        }
        starredFiles = starred
        
        // Re-sort files
        sortFiles()
    }
    
    private func sortFiles() {
        files.sort { a, b in
            // Folders first
            if a.isFolder && !b.isFolder { return true }
            if !a.isFolder && b.isFolder { return false }
            // Tagged files next (like Files app)
            if a.tagColor != .none && b.tagColor == .none { return true }
            if a.tagColor == .none && b.tagColor != .none { return false }
            // Starred next
            if a.isStarred && !b.isStarred { return true }
            if !a.isStarred && b.isStarred { return false }
            // Then by modification date
            return a.lastModified > b.lastModified
        }
    }
    
    // MARK: - Navigation
    func navigateToFolder(_ folder: HTMLFile) {
        guard folder.isFolder else { return }
        currentPath = folder.relativePath
        loadFiles()
    }
    
    func navigateUp() {
        if currentPath.isEmpty { return }
        let components = currentPath.components(separatedBy: "/")
        if components.count <= 1 {
            currentPath = ""
        } else {
            currentPath = components.dropLast().joined(separator: "/")
        }
        loadFiles()
    }
    
    func navigateToRoot() {
        currentPath = ""
        loadFiles()
    }
    
    // MARK: - Workspace Root (Files App mirroring)
    func setWorkspaceRootFolder(_ folderURL: URL) {
        // Stop existing access
        if isAccessingWorkspace {
            workspaceRootURL?.stopAccessingSecurityScopedResource()
            isAccessingWorkspace = false
        }
        
        do {
            let bookmark = try folderURL.bookmarkData(
                // iOS-compatible bookmark option (security scope is implied by the document picker grant)
                options: [.minimalBookmark],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmark, forKey: workspaceBookmarkKey)
        } catch {
            DispatchQueue.main.async {
                self.lastError = "Failed to save workspace folder permission: \(error.localizedDescription)"
            }
        }
        
        workspaceRootURL = folderURL
        isAccessingWorkspace = folderURL.startAccessingSecurityScopedResource()
        
        workspaceRootDisplayName = folderURL.lastPathComponent.isEmpty ? "Workspace" : folderURL.lastPathComponent
        isUsingExternalWorkspace = true
        currentPath = ""
        loadFiles()
    }
    
    func clearWorkspaceRootFolder() {
        if isAccessingWorkspace {
            workspaceRootURL?.stopAccessingSecurityScopedResource()
            isAccessingWorkspace = false
        }
        workspaceRootURL = nil
        UserDefaults.standard.removeObject(forKey: workspaceBookmarkKey)
        
        workspaceRootDisplayName = "App Documents"
        isUsingExternalWorkspace = false
        currentPath = ""
        loadFiles()
    }
    
    /// Returns tuple instead of mutating @Published directly (for async init)
    private func restoreWorkspaceFromBookmarkSync() -> (url: URL?, displayName: String, isExternal: Bool, accessing: Bool) {
        guard let bookmark = UserDefaults.standard.data(forKey: workspaceBookmarkKey) else {
            return (nil, "App Documents", false, false)
        }
        
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            if isStale {
                // Re-save fresh bookmark
                let fresh = try url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
                UserDefaults.standard.set(fresh, forKey: workspaceBookmarkKey)
            }
            let accessing = url.startAccessingSecurityScopedResource()
            let displayName = url.lastPathComponent.isEmpty ? "Workspace" : url.lastPathComponent
            return (url, displayName, true, accessing)
        } catch {
            // If restore fails, fall back to app documents
            return (nil, "App Documents", false, false)
        }
    }
    
    /// Legacy method kept for compatibility (now calls sync version)
    private func restoreWorkspaceFromBookmark() {
        let (url, displayName, isExternal, accessing) = restoreWorkspaceFromBookmarkSync()
        workspaceRootURL = url
        workspaceRootDisplayName = displayName
        isUsingExternalWorkspace = isExternal
        isAccessingWorkspace = accessing
    }
    
    // MARK: - Folder Operations
    func createFolder(named name: String) {
        let folderURL = currentDirectory.appendingPathComponent(name)
        
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true, attributes: nil)
            loadFiles()
            DispatchQueue.main.async {
                self.lastError = nil
            }
        } catch {
            let errorMsg = "Failed to create folder: \(error.localizedDescription)"
            print("Error creating folder: \(errorMsg)")
            DispatchQueue.main.async {
                self.lastError = errorMsg
            }
        }
    }
    
    // MARK: - File Loading
    
    /// Returns (files, permissionDenied). When permissionDenied is true, caller should clear workspace bookmark and use App Documents.
    /// - Parameters:
    ///   - rootDirectory: The root directory to load from (workspaceRootURL ?? documentsDirectory)
    ///   - currentPath: The current folder path relative to root
    private func loadFilesSync(rootDirectory: URL, currentPath: String) -> (files: [HTMLFile], permissionDenied: Bool) {
        do {
            let dir = rootDirectory.appendingPathComponent(currentPath)
            
            // Ensure current directory exists (skip for external workspace; creation would fail without permission)
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
            }
            
            let fileURLs = try FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            
            let starred = starredFiles
            let hidden = hiddenFiles
            let tags = fileTags
            
            let loaded = fileURLs
                .compactMap { url -> HTMLFile? in
                    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                          let modificationDate = attributes[.modificationDate] as? Date else {
                        return nil
                    }
                    
                    // Check if it's a directory
                    var isDirectory: ObjCBool = false
                    FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                    
                    let itemType: FileItemType = isDirectory.boolValue ? .folder : .file
                    
                    // For files, filter by extension
                    if itemType == .file {
                        let ext = url.pathExtension.lowercased()
                        guard HTMLFileManager.supportedExtensions.contains(ext) else { return nil }
                    }
                    
                    let relativePath = currentPath.isEmpty ? url.lastPathComponent : "\(currentPath)/\(url.lastPathComponent)"
                    
                    // Filter hidden files unless showHiddenFiles is enabled
                    if !showHiddenFiles && hidden.contains(relativePath) {
                        return nil
                    }
                    
                    let isStarred = starred.contains(relativePath)
                    let tagString = tags[relativePath] ?? "none"
                    let tagColor = FileTagColor(rawValue: tagString) ?? .none
                    
                    return HTMLFile(
                        fileName: url.lastPathComponent,
                        fileURL: url,
                        lastModified: modificationDate,
                        isStarred: isStarred,
                        tagColor: tagColor,
                        itemType: itemType,
                        parentPath: currentPath
                    )
                }
            
            // Sort files
            let sorted = loaded.sorted { a, b in
                // Folders first
                if a.isFolder && !b.isFolder { return true }
                if !a.isFolder && b.isFolder { return false }
                // Tagged files next (like Files app)
                if a.tagColor != .none && b.tagColor == .none { return true }
                if a.tagColor == .none && b.tagColor != .none { return false }
                // Starred next
                if a.isStarred && !b.isStarred { return true }
                if !a.isStarred && b.isStarred { return false }
                // Then by modification date
                return a.lastModified > b.lastModified
            }
            
            return (sorted, false)
            
        } catch {
            let permissionDenied = isPermissionError(error)
            if !permissionDenied {
                print("Error loading files: \(error.localizedDescription)")
            }
            return ([], permissionDenied)
        }
    }

    // MARK: - Workspace-wide search (recursive)

    /// Recursively finds files and folders under `rootDirectory` whose name or relative path contains `query` (case-insensitive).
    /// Uses the same extension, hidden, star, and tag rules as the file list. Safe to call from a background queue; does not touch `@Published` state.
    static func searchWorkspaceFiles(rootDirectory: URL, query rawQuery: String, showHiddenFiles: Bool) -> [HTMLFile] {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        let starred = Set(UserDefaults.standard.stringArray(forKey: "StarredFiles") ?? [])
        let hidden = Set(UserDefaults.standard.stringArray(forKey: "HiddenFiles") ?? [])
        let tags = (UserDefaults.standard.dictionary(forKey: "FileTags") as? [String: String]) ?? [:]

        var results: [HTMLFile] = []
        recurseSearchWorkspace(
            directory: rootDirectory,
            parentRelativePath: "",
            query: q,
            showHiddenFiles: showHiddenFiles,
            hiddenPaths: hidden,
            starredPaths: starred,
            tagMap: tags,
            results: &results
        )
        return results
    }

    private static func recurseSearchWorkspace(
        directory dir: URL,
        parentRelativePath: String,
        query: String,
        showHiddenFiles: Bool,
        hiddenPaths: Set<String>,
        starredPaths: Set<String>,
        tagMap: [String: String],
        results: inout [HTMLFile]
    ) {
        let childURLs: [URL]
        do {
            childURLs = try FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return
        }

        for url in childURLs {
            let name = url.lastPathComponent
            let relativePath = parentRelativePath.isEmpty ? name : "\(parentRelativePath)/\(name)"

            if !showHiddenFiles && hiddenPaths.contains(relativePath) {
                continue
            }

            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let modificationDate = attributes[.modificationDate] as? Date else {
                continue
            }

            let tagString = tagMap[relativePath] ?? "none"
            let tagColor = FileTagColor(rawValue: tagString) ?? .none
            let isStarred = starredPaths.contains(relativePath)

            if isDirectory.boolValue {
                let folderMatches = name.lowercased().contains(query) || relativePath.lowercased().contains(query)
                if folderMatches {
                    let folderFile = HTMLFile(
                        fileName: name,
                        fileURL: url,
                        lastModified: modificationDate,
                        isStarred: isStarred,
                        tagColor: tagColor,
                        itemType: .folder,
                        parentPath: parentRelativePath
                    )
                    results.append(folderFile)
                }
                recurseSearchWorkspace(
                    directory: url,
                    parentRelativePath: relativePath,
                    query: query,
                    showHiddenFiles: showHiddenFiles,
                    hiddenPaths: hiddenPaths,
                    starredPaths: starredPaths,
                    tagMap: tagMap,
                    results: &results
                )
            } else {
                let ext = url.pathExtension.lowercased()
                guard supportedExtensions.contains(ext) else { continue }
                if !name.lowercased().contains(query), !relativePath.lowercased().contains(query) {
                    continue
                }
                let file = HTMLFile(
                    fileName: name,
                    fileURL: url,
                    lastModified: modificationDate,
                    isStarred: isStarred,
                    tagColor: tagColor,
                    itemType: .file,
                    parentPath: parentRelativePath
                )
                results.append(file)
            }
        }
    }

    private func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && (ns.code == 257 || ns.code == 256) { return true }
        if ns.domain == NSPOSIXErrorDomain && ns.code == 13 { return true } // EACCES
        let desc = error.localizedDescription.lowercased()
        if desc.contains("permission") || desc.contains("couldn't be opened") || desc.contains("don't have permission") { return true }
        return false
    }
    
    /// Public method that updates @Published on main thread
    func loadFiles(completion: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else {
                DispatchQueue.main.async { completion?() }
                return
            }
            let rootDir = self.rootDirectory
            let path = self.currentPath
            let (loaded, permissionDenied) = self.loadFilesSync(rootDirectory: rootDir, currentPath: path)
            DispatchQueue.main.async {
                if permissionDenied && self.isUsingExternalWorkspace {
                    if self.isAccessingWorkspace, let url = self.workspaceRootURL {
                        url.stopAccessingSecurityScopedResource()
                    }
                    self.isAccessingWorkspace = false
                    self.workspaceRootURL = nil
                    self.workspaceRootDisplayName = "App Documents"
                    self.isUsingExternalWorkspace = false
                    UserDefaults.standard.removeObject(forKey: self.workspaceBookmarkKey)
                    self.currentPath = ""
                    self.lastError = "Previous folder is no longer accessible. Using App Documents. You can pick a folder again from the menu."
                    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                        guard let self = self else {
                            DispatchQueue.main.async { completion?() }
                            return
                        }
                        let (reloaded, _) = self.loadFilesSync(rootDirectory: self.documentsDirectory, currentPath: "")
                        DispatchQueue.main.async {
                            self.files = reloaded
                            completion?()
                        }
                    }
                } else {
                    self.files = loaded
                    completion?()
                }
            }
        }
    }
    
    /// Refresh listing and notify open previews after Version Tracking restore.
    func notifyContentUpdatedAfterRestore(relativePaths: [String]) {
        loadFiles { [weak self] in
            guard let self = self else { return }
            for rel in relativePaths {
                guard let file = self.files.first(where: { $0.relativePath == rel }) else { continue }
                NotificationCenter.default.post(
                    name: NSNotification.Name("FileContentUpdated"),
                    object: nil,
                    userInfo: ["fileId": file.id]
                )
            }
        }
    }
    
    /// Count of hidden files in current directory (for UI badge)
    var hiddenFilesCount: Int {
        let hidden = hiddenFiles
        let prefix = currentPath.isEmpty ? "" : currentPath + "/"
        return hidden.filter { path in
            if currentPath.isEmpty {
                return !path.contains("/")
            } else {
                return path.hasPrefix(prefix) && !path.dropFirst(prefix.count).contains("/")
            }
        }.count
    }
    
    // MARK: - Rename
    // MARK: - Move File
    func moveFile(_ file: HTMLFile, to destinationFolder: HTMLFile) {
        guard destinationFolder.isFolder else {
            DispatchQueue.main.async {
                self.lastError = "Destination must be a folder"
            }
            return
        }
        
        // Prevent moving folder into itself or its subfolders
        if file.isFolder {
            let destinationPath = destinationFolder.relativePath
            if destinationPath.hasPrefix(file.relativePath + "/") || destinationPath == file.relativePath {
                DispatchQueue.main.async {
                    self.lastError = "Cannot move folder into itself or its subfolders"
                }
                return
            }
        }
        
        let destinationURL = destinationFolder.fileURL.appendingPathComponent(file.fileName)
        let newRelativePath = destinationFolder.relativePath.isEmpty 
            ? file.fileName 
            : "\(destinationFolder.relativePath)/\(file.fileName)"
        
        // Check if file with same name already exists at destination
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            DispatchQueue.main.async {
                self.lastError = "A file with this name already exists in the destination folder"
            }
            return
        }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            do {
                // Move the file/folder
                try FileManager.default.moveItem(at: file.fileURL, to: destinationURL)
                
                // Update metadata for the moved file
                self.updateMetadataForMovedFile(
                    oldPath: file.relativePath,
                    newPath: newRelativePath,
                    isFolder: file.isFolder
                )
                
                DispatchQueue.main.async {
                    self.loadFiles()
                    self.lastError = nil
                }
            } catch {
                let errorMsg = "Failed to move file: \(error.localizedDescription)"
                print("Error moving file: \(errorMsg)")
                DispatchQueue.main.async {
                    self.lastError = errorMsg
                }
            }
        }
    }
    
    /// Updates all metadata (starred, hidden, tags) for a moved file and its children
    private func updateMetadataForMovedFile(oldPath: String, newPath: String, isFolder: Bool) {
        // Update starred files
        var starred = starredFiles
        if starred.contains(oldPath) {
            starred.remove(oldPath)
            starred.insert(newPath)
        }
        // Update all children if it's a folder
        if isFolder {
            let children = starred.filter { $0.hasPrefix(oldPath + "/") }
            for childPath in children {
                let newChildPath = newPath + childPath.dropFirst(oldPath.count)
                starred.remove(childPath)
                starred.insert(newChildPath)
            }
        }
        starredFiles = starred
        
        // Update hidden files
        var hidden = hiddenFiles
        if hidden.contains(oldPath) {
            hidden.remove(oldPath)
            hidden.insert(newPath)
        }
        if isFolder {
            let children = hidden.filter { $0.hasPrefix(oldPath + "/") }
            for childPath in children {
                let newChildPath = newPath + childPath.dropFirst(oldPath.count)
                hidden.remove(childPath)
                hidden.insert(newChildPath)
            }
        }
        hiddenFiles = hidden
        
        // Update tags
        var tags = fileTags
        if let tagColor = tags[oldPath] {
            tags.removeValue(forKey: oldPath)
            tags[newPath] = tagColor
        }
        if isFolder {
            let children = tags.keys.filter { $0.hasPrefix(oldPath + "/") }
            for childPath in children {
                if let tagColor = tags[childPath] {
                    let newChildPath = newPath + childPath.dropFirst(oldPath.count)
                    tags.removeValue(forKey: childPath)
                    tags[newChildPath] = tagColor
                }
            }
        }
        fileTags = tags
    }
    
    func renameFile(_ file: HTMLFile, to newName: String) {
        let newURL = file.fileURL.deletingLastPathComponent().appendingPathComponent(newName)
        let newRelativePath = currentPath.isEmpty ? newName : "\(currentPath)/\(newName)"
        
        do {
            // Update starred files if needed
            if file.isStarred {
                var starred = starredFiles
                starred.remove(file.relativePath)
                starred.insert(newRelativePath)
                starredFiles = starred
            }
            
            // Update hidden files if needed
            if hiddenFiles.contains(file.relativePath) {
                var hidden = hiddenFiles
                hidden.remove(file.relativePath)
                hidden.insert(newRelativePath)
                hiddenFiles = hidden
            }
            
            // Update tags if needed
            if file.tagColor != .none {
                var tags = fileTags
                if let tagColor = tags[file.relativePath] {
                    tags.removeValue(forKey: file.relativePath)
                    tags[newRelativePath] = tagColor
                    fileTags = tags
                }
            }
            
            try FileManager.default.moveItem(at: file.fileURL, to: newURL)
            loadFiles()
            DispatchQueue.main.async {
                self.lastError = nil
            }
        } catch {
            let errorMsg = "Failed to rename: \(error.localizedDescription)"
            print("Error renaming file: \(errorMsg)")
            DispatchQueue.main.async {
                self.lastError = errorMsg
            }
        }
    }
    
    // MARK: - Import
    func importHTMLFile(from sourceURL: URL) {
        let sanitizedName = sourceURL.lastPathComponent.removingPercentEncoding ?? sourceURL.lastPathComponent
        let destinationURL = currentDirectory.appendingPathComponent(sanitizedName)
        
        let isTempFile = sourceURL.path.contains("/tmp/") || 
                        sourceURL.path.contains("/Temporary/") ||
                        sourceURL.path.contains("/tmp/com.")
        var accessing = false
        
        if !isTempFile {
            accessing = sourceURL.startAccessingSecurityScopedResource()
        }
        defer {
            if accessing {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        
        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            
            guard let fileData = try? Data(contentsOf: sourceURL) else {
                let errorMsg = "Could not read file: \(sourceURL.lastPathComponent)"
                print("❌ Error: \(errorMsg)")
                DispatchQueue.main.async {
                    self.lastError = errorMsg
                }
                return
            }
            
            try fileData.write(to: destinationURL)
            
            if isTempFile {
                try? FileManager.default.removeItem(at: sourceURL)
            }
            
            loadFiles()
            print("✅ Successfully imported file: \(sourceURL.lastPathComponent)")
            DispatchQueue.main.async {
                self.lastError = nil
            }
        } catch {
            let errorMsg = "Failed to import file: \(error.localizedDescription)"
            print("❌ Error importing file: \(errorMsg)")
            DispatchQueue.main.async {
                self.lastError = errorMsg
            }
        }
    }
    
    func saveHTMLFile(content: String, fileName: String) {
        let fileURL = currentDirectory.appendingPathComponent(fileName)
        
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            loadFiles()
            if let file = files.first(where: { $0.fileName == fileName }) {
                NotificationCenter.default.post(
                    name: NSNotification.Name("FileContentUpdated"),
                    object: nil,
                    userInfo: ["fileId": file.id]
                )
            }
            DispatchQueue.main.async {
                self.lastError = nil
            }
        } catch {
            let errorMsg = "Failed to save file: \(error.localizedDescription)"
            print("Error saving file: \(errorMsg)")
            DispatchQueue.main.async {
                self.lastError = errorMsg
            }
        }
    }
    
    func deleteFile(_ file: HTMLFile) {
        do {
            // Remove from starred if needed
            if file.isStarred {
                var starred = starredFiles
                starred.remove(file.relativePath)
                starredFiles = starred
            }
            
            // Remove from tags if needed
            if file.tagColor != .none {
                var tags = fileTags
                tags.removeValue(forKey: file.relativePath)
                fileTags = tags
            }
            
            try FileManager.default.removeItem(at: file.fileURL)
            loadFiles()
        } catch {
            print("Error deleting file: \(error)")
        }
    }
    
    /// Stable key for AI-apply undo stacks (workspace root + file path within workspace).
    func aiUndoStorageKey(for file: HTMLFile) -> String {
        let root = (workspaceRootURL ?? documentsDirectory).standardizedFileURL.path
        return root + "\u{1e}" + file.relativePath
    }

    /// Writes file contents and refreshes listings / notifications. Optionally records a full-file snapshot for toolbar Undo after AI apply.
    func updateFileContent(file: HTMLFile, content: String, recordAIApplyUndoSnapshot: Bool = false) {
        if recordAIApplyUndoSnapshot {
            let previous = (try? String(contentsOf: file.fileURL, encoding: .utf8)) ?? file.content ?? ""
            let key = aiUndoStorageKey(for: file)
            EditorExportRegistry.shared.pushAIApplyUndo(storageKey: key, previousContent: previous)
        }
        applyFileContentToDisk(file: file, content: content)
    }

    /// Used when restoring a pre–AI-apply snapshot (does not push another undo frame).
    func applyFileContentFromUndo(file: HTMLFile, content: String) {
        applyFileContentToDisk(file: file, content: content)
    }

    private func applyFileContentToDisk(file: HTMLFile, content: String) {
        do {
            try content.write(to: file.fileURL, atomically: true, encoding: .utf8)
            loadFiles()

            NotificationCenter.default.post(
                name: NSNotification.Name("FileContentUpdated"),
                object: nil,
                userInfo: ["fileId": file.id]
            )
            DispatchQueue.main.async {
                self.lastError = nil
            }
        } catch {
            let errorMsg = "Failed to save changes: \(error.localizedDescription)"
            print("Error updating file: \(errorMsg)")
            DispatchQueue.main.async {
                self.lastError = errorMsg
            }
        }
    }
}