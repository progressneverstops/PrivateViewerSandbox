//
//  ContentView.swift
//  Private Viewer
//
//  Main view with file list, HTML/React viewer, and editor
//  Restructured: Navigation header at top + Bottom action bar
//

import SwiftUI
import WebKit
import UniformTypeIdentifiers

@available(iOS 16.0, *)
struct ContentView: View {
    @Environment(\.undoManager) private var undoManager
    @StateObject private var fileManager = HTMLFileManager.shared
    @StateObject private var resourceTracker = CDNResourceTracker()
    @StateObject private var consoleManager = ConsoleLogManager.shared
    @StateObject private var threeDScanner = ThreeDReferenceScanner()
    @StateObject private var ttsManager = TTSManager.shared
@State private var openFiles: [HTMLFile] = []
@State private var selectedFile: HTMLFile?
@State private var lastSelectedFile: HTMLFile? = nil
    @State private var showingFilePicker = false
    @State private var showingFolderPicker = false
    @State private var showingVersionTracking = false
    @State private var showingSaveDialog = false
    @State private var showingEditor = false
    @State private var htmlContentToSave = ""
    @State private var fileNameToSave = ""
    @State private var viewMode: ViewMode = .preview
    @State private var webViewError: String? = nil
    @State private var pageWorksOffline: Bool = false
    @State private var showingESMAuth = false
    @State private var pendingESMImport: String?
    @State private var tutorialStep: Int? = nil
    @State private var showingShareSheet = false
    @State private var desktopViewportWidth: CGFloat = 1280
    @State private var swipeGestureEnabled = true
    @State private var showingMoreMenu = false
    @State private var detected3DFileToOpen: URL? = nil
    @State private var showingCDNCacheSettings = false
    @State private var autoDarkModeEnabled = true
    @State private var didAutoBaselineThisWorkspace = false
    @State private var showingTerminal = false
    @State private var showingSettings = false
    @State private var showingAIAssistant = false
    @State private var showingAIStudio = false
    @AppStorage("aiStudioOpenByDefault") private var aiStudioOpenByDefault: Bool = false
    @AppStorage(HTMLWebView.dashboardAPIBaseURLKey) private var dashboardAPIBaseURL: String = "http://127.0.0.1:8080"
    @State private var showingAIStudioPrompt = false
    @State private var isAILoading = false
    @State private var missingAssetPaths: [String] = []
    @State private var showingMissingAssetAlert = false
    @State private var showingMissingAssetImporter = false
    @State private var missingAssetError: String? = nil
    @State private var hasScrolledViewModes = false
    @StateObject private var browserManager = BrowserManager.shared

    @State private var autoSavePointWorkItem: DispatchWorkItem? = nil

    // Tool launcher sheets (from AI Studio long-press menu)
    @State private var showingStandaloneDBViewer = false
    @State private var showingStandaloneMermaid = false
    @State private var showingStandalone3DViewer = false
    @State private var showingStandaloneAIConfig = false
    @State private var showingToolLauncherMenu = false

    private static var lastAutoSavePointTime: Date?
    
    enum ViewMode: String, CaseIterable {
        case preview = "Preview"
        case editor = "Editor"
        case split = "Split"
        case desktop = "Desktop"
        case mermaid = "Mermaid"
        
        var icon: String {
            switch self {
            case .preview: return "eye"
            case .editor: return "pencil"
            case .split: return "rectangle.split.2x1"
            case .desktop: return "desktopcomputer"
            case .mermaid: return "flowchart"
            }
        }
    }

    /// Width presets for Desktop preview (CSS `device-width` / layout breakpoints).
    private enum DesktopViewportPreset: Int, CaseIterable, Identifiable {
        case mobile = 375
        case tablet = 768
        case laptop = 1280
        case desktop = 1440
        case wide = 1920

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .mobile: return "Mobile"
            case .tablet: return "Tablet"
            case .laptop: return "Laptop"
            case .desktop: return "Desktop"
            case .wide: return "Wide"
            }
        }

        var width: CGFloat { CGFloat(rawValue) }
    }
    
    private enum SelectedFileKind {
        case webLike
        case editorOnly
        case threeD
        case sqliteDB
        case mermaid
        case python
    }

    private static let missingAssetImportTypes: [UTType] = {
        var types: [UTType] = []
        if let glb = UTType(filenameExtension: "glb") { types.append(glb) }
        if let gltf = UTType(filenameExtension: "gltf") { types.append(gltf) }
        if let bin = UTType(filenameExtension: "bin") { types.append(bin) }
        if let obj = UTType(filenameExtension: "obj") { types.append(obj) }
        if let mtl = UTType(filenameExtension: "mtl") { types.append(mtl) }
        if let ktx = UTType(filenameExtension: "ktx") { types.append(ktx) }
        if let ktx2 = UTType(filenameExtension: "ktx2") { types.append(ktx2) }
        if let hdr = UTType(filenameExtension: "hdr") { types.append(hdr) }
        if let exr = UTType(filenameExtension: "exr") { types.append(exr) }
        if let basis = UTType(filenameExtension: "basis") { types.append(basis) }
        types.append(.image)
        types.append(.data)
        return types
    }()
    
    private func selectedFileKind(_ file: HTMLFile) -> SelectedFileKind {
        let ext = (file.fileName as NSString).pathExtension.lowercased()
        if ["usdz", "reality", "usdc", "usda", "obj", "dae", "scn", "glb", "gltf", "fbx"].contains(ext) {
            return .threeD
        }
        if ["db", "sqlite", "sqlite3"].contains(ext) {
            return .sqliteDB
        }
        if ["md", "markdown", "txt", "csv", "tsv", "sql", "ddl", "dml", "jsonl", "ndjson"].contains(ext) {
            return .editorOnly
        }
        if ["mmd", "mermaid"].contains(ext) {
            return .mermaid
        }
        if ["py", "python"].contains(ext) {
            return .python
        }
        return .webLike
    }
    
    /// Whether bottom action bar view modes are relevant for current file
    private var showsViewModes: Bool {
        selectedFile != nil
    }

    private func availableViewModes(for file: HTMLFile) -> [ViewMode] {
        switch selectedFileKind(file) {
        case .webLike:
            return [.preview, .editor, .split, .desktop, .mermaid]
        case .mermaid:
            return [.mermaid, .editor]
        case .editorOnly:
            return [.preview, .editor, .mermaid]
        case .python:
            return [.editor, .mermaid]
        case .sqliteDB:
            return [.editor, .mermaid]
        case .threeD:
            return [.editor, .mermaid]
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            topNavigationBar
            errorBanners
            mainContentArea
                .padding(.bottom, (selectedFile != nil && !showingAIStudio) ? 60 : 0)

            if consoleManager.isConsoleVisible {
                ConsoleLogView(logManager: consoleManager)
                    .frame(height: 250)
                    .transition(.move(edge: .bottom))
                    .animation(.easeInOut(duration: 0.3), value: consoleManager.isConsoleVisible)
            }
        }
        .environmentObject(EditorState.default)
        .environmentObject(browserManager)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selectedFile != nil && !showingAIStudio {
                bottomActionBar
            }
        }
        .sheet(isPresented: $showingFilePicker) {
            DocumentPicker { url in
                fileManager.importHTMLFile(from: url)
            }
        }
        .sheet(isPresented: $showingFolderPicker) {
            FolderPicker { folderURL in
                fileManager.setWorkspaceRootFolder(folderURL)
                showingFolderPicker = false
            }
        }
        .sheet(isPresented: $showingVersionTracking) {
            VersionTrackingView(
                fileManager: fileManager,
                currentOpenFileRelativePath: { selectedFile?.relativePath }
            )
        }
        .sheet(isPresented: $showingSaveDialog) {
            SaveHTMLView(
                htmlContent: $htmlContentToSave,
                fileName: $fileNameToSave,
                onSave: { content, name in
                    fileManager.saveHTMLFile(content: content, fileName: name)
                    showingSaveDialog = false
                }
            )
        }
        .sheet(isPresented: $showingESMAuth) {
            if let moduleURL = pendingESMImport {
                ESMAuthorizationView(moduleURL: moduleURL) { authorized in
                    NotificationCenter.default.post(
                        name: NSNotification.Name("ESMAuthorizationResponse"),
                        object: nil,
                        userInfo: [
                            "authorized": authorized,
                            "module": moduleURL
                        ]
                    )
                    showingESMAuth = false
                    pendingESMImport = nil
                }
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            if let file = selectedFile {
                ShareSheet(items: file.shareItems())
            }
        }
        .sheet(isPresented: $showingCDNCacheSettings) {
            CDNCacheSettingsView()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(
                autoDarkModeEnabled: $autoDarkModeEnabled,
                openCDNCacheSettings: {
                    showingSettings = false
                    showingCDNCacheSettings = true
                },
                openWalkthrough: {
                    tutorialStep = 0
                },
                openContextAudit: {
                    showingSettings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    }
                }
            )
        }
        }
        .sheet(isPresented: $showingTerminal) {
            NavigationView {
                TerminalView()
            }
        }
        // Standalone tool launcher sheets (from AI Studio long-press menu)
        .sheet(isPresented: $showingStandaloneDBViewer) {
            NavigationView {
                StandaloneDBViewerPicker(fileManager: fileManager)
            }
        }
        .sheet(isPresented: $showingStandaloneMermaid) {
            NavigationView {
                StandaloneMermaidLauncher(fileManager: fileManager)
            }
        }
        .sheet(isPresented: $showingStandalone3DViewer) {
            NavigationView {
                Standalone3DViewerPicker(fileManager: fileManager)
            }
        }
        .sheet(isPresented: $showingStandaloneAIConfig) {
            NavigationView {
                AIProvidersSettingsView()
            }
            .browserOverlay()
        }
        .browserOverlay()
        .fullScreenCover(isPresented: $showingAIAssistant) {
            NavigationView {
                if let file = selectedFile {
                    AIAssistantView(file: file)
                        .environmentObject(EditorState.default)
                } else {
                    VStack {
                        Text("No file selected")
                            .font(.headline)
                            .padding()
                        Text("Please select a file to use AI Assistant")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemBackground))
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
            .browserOverlay()
        }
        .confirmationDialog(
            "Open AI Studio?",
            isPresented: $showingAIStudioPrompt,
            titleVisibility: .visible
        ) {
            Button("Open AI Studio") {
                showingAIStudio = true
            }
            Button("Open & Set As Default") {
                aiStudioOpenByDefault = true
                showingAIStudio = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will open the standalone AI Studio view. You can set this as the default behavior.")
        }
        .alert("Missing Asset", isPresented: $showingMissingAssetAlert) {
            Button("Import", role: .none) { showingMissingAssetImporter = true }
            Button("Not Now", role: .cancel) { }
        } message: {
            Text(missingAssetAlertMessage)
        }
        .fileImporter(
            isPresented: $showingMissingAssetImporter,
            allowedContentTypes: Self.missingAssetImportTypes,
            allowsMultipleSelection: true
        ) { result in
            handleMissingAssetImport(result)
        }
        .alert("Import Error", isPresented: .init(get: { missingAssetError != nil }, set: { if !$0 { missingAssetError = nil } })) {
            Button("OK", role: .cancel) { missingAssetError = nil }
        } message: {
            if let msg = missingAssetError { Text(msg) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("MissingLocalAsset"))) { note in
            guard let path = note.userInfo?["path"] as? String else { return }
            if !missingAssetPaths.contains(path) {
                missingAssetPaths.append(path)
            }
            if !showingMissingAssetAlert && !showingMissingAssetImporter {
                showingMissingAssetAlert = true
            }
        }
        .onChange(of: viewMode) { _ in
            // Stop TTS when view mode changes
            if ttsManager.isReading || ttsManager.isPaused {
                ttsManager.stop()
            }
        }
        .onChange(of: showingAIStudio) { isShowing in
            if isShowing {
                showingAIAssistant = false
                selectedFile = nil
            }
        }
        .onChange(of: selectedFile?.id) { _ in
            pageWorksOffline = false
            hasScrolledViewModes = false
            // Stop TTS when file changes
            if ttsManager.isReading || ttsManager.isPaused {
                ttsManager.stop()
            }
            
                if let file = selectedFile {
                lastSelectedFile = file
                let ext = (file.fileName as NSString).pathExtension.lowercased()
                if ["md", "markdown", "txt", "csv", "tsv"].contains(ext) {
                    viewMode = .preview
                } else if ["mmd", "mermaid"].contains(ext) {
                    viewMode = .mermaid
                } else if ["html", "htm"].contains(ext) {
                    viewMode = .preview
                }
                
                // Scan for embedded 3D references in web-like files
                let kind = selectedFileKind(file)
                if kind == .webLike || kind == .editorOnly {
                    scanFor3DReferences(in: file)
                } else {
                    threeDScanner.clear()
                }
                
                // Auto-create baseline save point the first time we open any file in this workspace
                ensureInitialSavePointIfNeeded(openedFile: file)
            } else {
                threeDScanner.clear()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("RequestESMAuthorization"))) { notification in
            if let moduleURL = notification.userInfo?["module"] as? String {
                pendingESMImport = moduleURL
                showingESMAuth = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("CloseAIStudio"))) { _ in
            showingAIStudio = false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("FileContentUpdated"))) { notification in
            scheduleAutoSavePointAfterFileSave(notification: notification)
        }
        .overlay {
            GeometryReader { geometry in
                let steps = selectedFile == nil
                    ? defaultHomeTutorialSteps(for: geometry)
                    : defaultPageTutorialSteps(for: geometry)
                TutorialView(currentStep: $tutorialStep, steps: steps)
            }
        }
    }
    
    // MARK: - Top Navigation Bar
    
    private var topNavigationBar: some View {
        HStack(spacing: 12) {
            // Back to file list
            Button(action: {
                withAnimation {
                    selectedFile = nil
                }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .medium))
                    if selectedFile == nil {
                        Text("Files")
                            .font(.headline)
                    }
                }
            }
            .disabled(selectedFile == nil)
            
            // Current file info / Title
            if let file = selectedFile {
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.fileName)
                        .font(.headline)
                        .lineLimit(1)
                    if !fileManager.currentPath.isEmpty {
                        Text(fileManager.currentPath)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Private Viewer")
                        .font(.headline)
                    Text(fileManager.workspaceRootDisplayName)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            if selectedFile == nil {
                // Swipe gesture toggle (Files view only)
                Button(action: {
                    swipeGestureEnabled.toggle()
                }) {
                    Image(systemName: swipeGestureEnabled ? "hand.draw.fill" : "hand.draw")
                        .font(.system(size: 18))
                        .foregroundColor(swipeGestureEnabled ? .accentColor : .secondary)
                }
            } else if viewMode == .editor || viewMode == .split {
                // Editor-only undo/redo
                Button(action: {
                    if let file = selectedFile {
                        EditorExportRegistry.shared.undo(for: file)
                    }
                }) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 18))
                }
                .disabled(!(selectedFile.map { EditorExportRegistry.shared.canUndo(for: $0) } ?? false))
                .foregroundColor((selectedFile.map { EditorExportRegistry.shared.canUndo(for: $0) } ?? false) ? .accentColor : .secondary)
                
                Button(action: {
                    if let file = selectedFile {
                        EditorExportRegistry.shared.redo(for: file.id)
                    }
                }) {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 18))
                }
                .disabled(!(selectedFile.map { EditorExportRegistry.shared.canRedo(for: $0.id) } ?? false))
                .foregroundColor((selectedFile.map { EditorExportRegistry.shared.canRedo(for: $0.id) } ?? false) ? .accentColor : .secondary)
            }
            
            // More menu (overflow)
            Menu {
                Button(action: {
                    let url = "https://duckduckgo.com"
                    DispatchQueue.main.async {
                        browserManager.presentBrowserWithURL = url
                    }
                }) {
                    Label("Browser", systemImage: "safari")
                }

                Divider()
                
                Section("Navigation") {
                    Button(action: {
                        swipeGestureEnabled.toggle()
                    }) {
                        Label(swipeGestureEnabled ? "Swipe Navigation: On" : "Swipe Navigation: Off",
                              systemImage: swipeGestureEnabled ? "hand.draw.fill" : "hand.draw")
                    }
                }
                
                // Workspace section
                Section("Workspace") {
                    Button(action: { showingFolderPicker = true }) {
                        Label("Choose Workspace Folder", systemImage: "folder")
                    }
                    if fileManager.isUsingExternalWorkspace {
                        Button(role: .destructive, action: {
                            fileManager.clearWorkspaceRootFolder()
                        }) {
                            Label("Use App Documents", systemImage: "house")
                        }
                    }
                }
                
                Divider()
                
                // File actions
                Section("Files") {
                    Button(action: { showingFilePicker = true }) {
                        Label("Import File", systemImage: "square.and.arrow.down")
                    }
                    Button(action: { showingSaveDialog = true }) {
                        Label("Create New File", systemImage: "square.and.arrow.up")
                    }
                }
                
                Divider()
                
                // Developer Tools
                Section("Developer Tools") {
                    Button(action: { showingSettings = true }) {
                        Label("Settings", systemImage: "gearshape")
                    }
                    Button(action: { showingTerminal = true }) {
                        Label("Terminal (workspace)", systemImage: "terminal")
                    }
                    Button(action: {
                        tutorialStep = 0
                    }) {
                        Label("Walkthrough", systemImage: "questionmark.circle")
                    }
                }
                
                Divider()
                
                // Accessibility section
                Section("Accessibility") {
                    Button(action: {
                        Task {
                            await ttsManager.toggleReading(entireDocument: true)
                        }
                    }) {
                        Label(
                            ttsManager.isReading ? "Stop Screen Reader" : "Start Screen Reader",
                            systemImage: ttsManager.isReading ? "speaker.slash" : "speaker.wave.3"
                        )
                    }
                    .disabled(selectedFile == nil || viewMode != .preview)
                    
                    Button(action: {
                        Task {
                            await ttsManager.readSelectedText()
                        }
                    }) {
                        Label("Read Selection", systemImage: "text.cursor")
                    }
                    .disabled(selectedFile == nil || viewMode != .preview)
                }
                
                Divider()
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 20))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(uiColor: .systemBackground))
        .overlay(
            Divider(), alignment: .bottom
        )
    }
    
    // MARK: - Error Banners
    
    private var errorBanners: some View {
        VStack(spacing: 0) {
            if let error = fileManager.lastError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.white)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: { fileManager.lastError = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white)
                    }
                }
                .padding(8)
                .background(Color.red)
            }
            
            if let error = webViewError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.white)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: { webViewError = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white)
                    }
                }
                .padding(8)
                .background(Color.orange)
            }
            // Works offline vs Needs network (for web-like preview)
            if selectedFile != nil && (selectedFileKind(selectedFile!) == .webLike || selectedFileKind(selectedFile!) == .mermaid) {
                HStack(spacing: 6) {
                    Image(systemName: pageWorksOffline ? "wifi.slash" : "cloud")
                        .font(.caption)
                        .foregroundColor(pageWorksOffline ? .green : .secondary)
                    Text(pageWorksOffline ? "Works offline" : "Needs network")
                        .font(.caption)
                        .foregroundColor(pageWorksOffline ? .green : .secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(uiColor: .systemGray6))
                .cornerRadius(8)
            }
        }
    }
    
    // MARK: - Main Content Area

private func editorContent(for file: HTMLFile) -> some View {
    ZStack {
        if viewMode == .mermaid {
            MermaidEditorView(file: file)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch selectedFileKind(file) {
            case .threeD:
                ThreeDViewer(file: file)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .sqliteDB:
                DatabaseViewer(file: file)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .editorOnly:
                textLikeContent(file: file)
            case .mermaid:
                webLikeContent(file: file)
            case .python:
                PythonExecutionView(file: file)
                    .frame(maxWidth: CGFloat.infinity, maxHeight: CGFloat.infinity)
            case .webLike:
                webLikeContent(file: file)
            }
        }
        
        // Loading indicators overlay
        if resourceTracker.hasActiveLoads {
            VStack {
                Spacer()
                HStack {
                    ProgressView()
                    Text("Loading resources...")
                        .font(.caption)
                        .padding(.leading, 8)
                }
                .padding()
                .background(Color(.systemBackground).opacity(0.9))
                .cornerRadius(8)
                .shadow(radius: 10)
                .padding()
            }
        }
        
        // Resource status list
        if !resourceTracker.resources.isEmpty {
            VStack {
                HStack {
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        ForEach(Array(resourceTracker.resources.keys.sorted()), id: \.self) { resource in
                            if let state = resourceTracker.resources[resource] {
                                HStack(spacing: 6) {
                                    Image(systemName: state.icon)
                                        .foregroundColor(state.color)
                                        .font(.caption)
                                    Text(resource)
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(.systemBackground).opacity(0.9))
                                .cornerRadius(4)
                            }
                        }
                    }
                    .padding()
                }
                Spacer()
            }
        }
        
        // Detected 3D assets panel (bottom overlay)
        if !threeDScanner.detectedReferences.isEmpty {
            VStack {
                Spacer()
                Detected3DPanelView(
                    scanner: threeDScanner,
                    workspaceURL: fileManager.workspaceRootURL,
                    onOpenFile: { url in
                        open3DFile(at: url)
                    }
                )
            }
        }
        
        // Missing assets panel (bottom overlay)
        if !missingAssetPaths.isEmpty {
            VStack {
                Spacer()
                MissingAssetsPanelView(
                    missingPaths: missingAssetPaths,
                    onImport: { showingMissingAssetImporter = true },
                    onClear: { missingAssetPaths.removeAll() }
                )
            }
        }
        
        // TTS Overlay (only in preview mode for web-like files)
        if viewMode == .preview && (selectedFileKind(file) == .webLike || selectedFileKind(file) == .mermaid) {
            if ttsManager.isReading || ttsManager.isPaused {
                TTSOverlayView(ttsManager: ttsManager)
            }
        }
    }
    .gesture(
        swipeGestureEnabled ?
        DragGesture(minimumDistance: 50, coordinateSpace: .local)
            .onEnded { value in
                if value.translation.width > 100 && abs(value.translation.height) < 50 {
                    withAnimation {
                        selectedFile = nil
                        openFiles.removeAll()
                    }
                }
            }
        : nil
    )
}

private var mainContentArea: some View {
    Group {
        if showingAIStudio {
            AIStudioView()
                .id("AIStudio")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !openFiles.isEmpty, let file = selectedFile {
            VStack(spacing: 0) {
                TabBarView(openFiles: $openFiles, selectedFile: $selectedFile)
                editorContent(for: file)
            }
        } else {
            ZStack {
                FileListView(selectedFile: $selectedFile, openFiles: $openFiles)
                    .gesture(
                        swipeGestureEnabled ?
                        DragGesture(minimumDistance: 60, coordinateSpace: .local)
                            .onEnded { value in
                                if value.translation.width < -120 && abs(value.translation.height) < 60 {
                                    if let last = lastSelectedFile {
                                        withAnimation {
                                            selectedFile = last
                                        }
                                    }
                                }
                            }
                        : nil
                    )
                
                // Floating AI Studio Button (standalone)
                floatingAIAssistantButton
            }
        }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
}
    
    @ViewBuilder
    private func webLikeContent(file: HTMLFile) -> some View {
        switch viewMode {
        case .preview:
            HTMLWebView(file: file, isReactEnabled: true, errorMessage: $webViewError, pageWorksOffline: $pageWorksOffline, resourceTracker: resourceTracker, autoDarkMode: autoDarkModeEnabled, workspaceRoot: fileManager.workspaceRootURL, dashboardAPIBaseURL: dashboardAPIBaseURL)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .editor:
            CodeEditorView(file: file)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .split:
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    CodeEditorView(file: file)
                        .frame(width: geometry.size.width / 2)
                    Divider()
                    HTMLWebView(file: file, isReactEnabled: true, errorMessage: $webViewError, pageWorksOffline: $pageWorksOffline, resourceTracker: resourceTracker, autoDarkMode: autoDarkModeEnabled, workspaceRoot: fileManager.workspaceRootURL, dashboardAPIBaseURL: dashboardAPIBaseURL)
                        .frame(width: geometry.size.width / 2)
                }
            }
        case .desktop:
            DesktopPreviewView(
                file: file,
                viewportWidth: $desktopViewportWidth,
                errorMessage: $webViewError,
                pageWorksOffline: $pageWorksOffline,
                resourceTracker: resourceTracker,
                autoDarkMode: autoDarkModeEnabled,
                workspaceRoot: fileManager.workspaceRootURL,
                dashboardAPIBaseURL: dashboardAPIBaseURL
            )
        case .mermaid:
            MermaidEditorView(file: file)
                .frame(maxWidth: CGFloat.infinity, maxHeight: CGFloat.infinity)
}
    }

    @ViewBuilder
    private func textLikeContent(file: HTMLFile) -> some View {
        switch viewMode {
        case .preview:
            TextPreviewView(file: file)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .editor:
            CodeEditorView(file: file)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .split:
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    CodeEditorView(file: file)
                        .frame(width: geometry.size.width / 2)
                    Divider()
                    TextPreviewView(file: file)
                        .frame(width: geometry.size.width / 2)
                }
            }
        case .desktop:
            TextPreviewView(file: file)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .mermaid:
            CodeEditorView(file: file)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    // MARK: - Bottom Action Bar
    
    private var bottomActionBar: some View {
        VStack(spacing: 0) {
            if viewMode == .desktop {
                HStack(alignment: .center, spacing: 8) {
                    Text("Viewport:")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(DesktopViewportPreset.allCases) { preset in
                                let selected = Int(round(desktopViewportWidth)) == preset.rawValue
                                Button {
                                    desktopViewportWidth = preset.width
                                } label: {
                                    Text(preset.label)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(selected ? Color.blue.opacity(0.25) : Color(uiColor: .systemGray5))
                                        .foregroundColor(selected ? .blue : .primary)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(uiColor: .systemGray6))
                .overlay(Divider(), alignment: .bottom)
            }
            
            HStack(spacing: 0) {
                // View mode picker (only for web-like files)
                if showsViewModes, let file = selectedFile {
                    let modes = availableViewModes(for: file)
                    ZStack(alignment: .trailing) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(modes, id: \.self) { mode in
                                    Button(action: { viewMode = mode }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: mode.icon)
                                                .font(.caption)
                                            Text(mode.rawValue)
                                                .font(.caption)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(viewMode == mode ? Color.blue.opacity(0.2) : Color(uiColor: .systemGray5))
                                        .foregroundColor(viewMode == mode ? .blue : .primary)
                                        .cornerRadius(8)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: HorizontalScrollOffsetPreferenceKey.self,
                                        value: proxy.frame(in: .named("viewModeScroll")).minX
                                    )
                                }
                            )
                        }
                        .coordinateSpace(name: "viewModeScroll")
                        .onPreferenceChange(HorizontalScrollOffsetPreferenceKey.self) { value in
                            if !hasScrolledViewModes && value < -4 {
                                hasScrolledViewModes = true
                            }
                        }
                        
                        if modes.count > 3 && !hasScrolledViewModes {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                Text("More")
                                    .font(.caption2)
                            }
                            .foregroundColor(.secondary)
                            .padding(.trailing, 6)
                            .padding(.vertical, 4)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(uiColor: .systemGray6).opacity(0.0),
                                        Color(uiColor: .systemGray6).opacity(0.9)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: 280)
                } else {
                    Spacer()
                }
                
                Spacer()
                
                // Quick action buttons
                HStack(spacing: 16) {
                // AI Assistant (always visible)
                Button(action: {
                    if selectedFile != nil {
                        showingAIAssistant = true
                    }
                }) {
                    VStack(spacing: 2) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 20))
                        Text("Assistant")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .foregroundColor(selectedFile != nil ? .primary : .gray)
                .disabled(selectedFile == nil)
                
                // Save Points (Version Tracking)
                Button(action: { showingVersionTracking = true }) {
                    VStack(spacing: 2) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 20))
                        Text("Save Points")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .foregroundColor(.primary)
                
                // Preview Web log — JavaScript console mirror from WKWebView (not the in-app Terminal sheet).
                Button(action: {
                    withAnimation {
                        consoleManager.toggleConsole()
                    }
                }) {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 2) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 20))
                            Text("Web log")
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        
                        let errorCount = consoleManager.logs.filter { $0.level == .error }.count
                        if errorCount > 0 {
                            Text("\(errorCount)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(3)
                                .background(Circle().fill(Color.red))
                                .offset(x: 10, y: -4)
                        }
                    }
                }
                .foregroundColor(consoleManager.isConsoleVisible ? .green : .primary)
                .accessibilityLabel("Preview web log")
                .accessibilityHint("Shows JavaScript console output from the preview")

                // Share
                Button(action: { showingShareSheet = true }) {
                    VStack(spacing: 2) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 20))
                        Text("Share")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .foregroundColor(.primary)
            }
                .padding(.trailing, 8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(uiColor: .systemGray6))
            .overlay(
                Divider(), alignment: .top
            )
        }
    }
    
    /// Label for non-web file types in the bottom bar
    private var fileTypeLabel: String {
        guard let file = selectedFile else { return "" }
        let kind = selectedFileKind(file)
        switch kind {
        case .threeD: return "3D Model Viewer"
        case .sqliteDB: return "Database Viewer"
        case .editorOnly: return "Text Editor"
        case .mermaid: return "Mermaid Editor"
        case .python: return "Python Editor"
        case .webLike: return ""
        }
    }

    private struct HorizontalScrollOffsetPreferenceKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = nextValue()
        }
    }
    
    // MARK: - 3D Reference Scanning
    
    private func scanFor3DReferences(in file: HTMLFile) {
        // Read file content and scan for 3D references
        do {
            let content = try String(contentsOf: file.fileURL, encoding: .utf8)
            threeDScanner.scan(content: content)
        } catch {
            threeDScanner.clear()
        }
    }
    
    private func open3DFile(at url: URL) {
        // Create a temporary HTMLFile for the 3D file and select it
        let fileName = url.lastPathComponent
        let file = HTMLFile(
            id: UUID(),
            fileName: fileName,
            fileURL: url,
            lastModified: Date(),
            isStarred: false,
            itemType: .file,
            parentPath: fileManager.currentPath
        )
        selectedFile = file
    }

    // MARK: - Floating AI Assistant Button

    private var floatingAIAssistantButton: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()

                ZStack(alignment: .bottomTrailing) {
                    // Tool launcher menu (shown on long press)
                    if showingToolLauncherMenu {
                        toolLauncherMenu
                            .transition(.scale(scale: 0.5, anchor: .bottomTrailing).combined(with: .opacity))
                    }

                    // Main FAB
                    Button(action: {
                        if showingToolLauncherMenu {
                            withAnimation(.spring(response: 0.3)) { showingToolLauncherMenu = false }
                            return
                        }
                        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                        impactFeedback.impactOccurred()
                        let hadFile = selectedFile != nil
                        isAILoading = true
                        if hadFile && !aiStudioOpenByDefault {
                            showingAIStudioPrompt = true
                        } else {
                            showingAIStudio = true
                        }
                        selectedFile = nil
                        isAILoading = false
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
                                .frame(width: 64, height: 64)
                                .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)

                            Image("bird-icon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 32, height: 32)
                        }
                    }
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.5)
                            .onEnded { _ in
                                let impactFeedback = UIImpactFeedbackGenerator(style: .heavy)
                                impactFeedback.impactOccurred()
                                withAnimation(.spring(response: 0.3)) {
                                    showingToolLauncherMenu.toggle()
                                }
                            }
                    )
                }
                .padding(.trailing, 20)
                .padding(.bottom, 20)
            }
        }
    }

    // MARK: - Tool Launcher Menu

    private var toolLauncherMenu: some View {
        VStack(alignment: .trailing, spacing: 8) {
            toolLauncherButton(title: "DB Viewer", icon: "cylinder.split.1x2", color: .orange) {
                showingToolLauncherMenu = false
                showingStandaloneDBViewer = true
            }
            toolLauncherButton(title: "Mermaid Editor", icon: "flowchart", color: .teal) {
                showingToolLauncherMenu = false
                showingStandaloneMermaid = true
            }
            toolLauncherButton(title: "3D Viewer", icon: "cube", color: .purple) {
                showingToolLauncherMenu = false
                showingStandalone3DViewer = true
            }
            Divider().padding(.horizontal, 8)
            toolLauncherButton(title: "AI Config", icon: "gearshape.2", color: .blue) {
                showingToolLauncherMenu = false
                showingStandaloneAIConfig = true
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.3), radius: 12, x: 0, y: 4)
        )
        .padding(.bottom, 72)
        .padding(.trailing, 0)
    }

    private func toolLauncherButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(color)
                }

                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.primary)

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Auto Save Point (Baseline + after file save)
    
    private func ensureInitialSavePointIfNeeded(openedFile: HTMLFile) {
        if didAutoBaselineThisWorkspace { return }
        
        let rootName = fileManager.workspaceRootDisplayName
        let existing = VersionTrackingManager.shared
            .listSnapshots(workspaceRoot: fileManager.workspaceRootDirectory)
            .contains { $0.rootDisplayName == rootName }
        
        guard !existing else {
            didAutoBaselineThisWorkspace = true
            return
        }
        
        didAutoBaselineThisWorkspace = true
        VersionTrackingManager.shared.createSnapshot(
            workspaceRoot: fileManager.workspaceRootDirectory,
            rootDisplayName: rootName,
            name: "Auto baseline: \(openedFile.fileName)",
            allowedExtensions: HTMLFileManager.supportedExtensions
        ) { result in
            if case .failure = result {
                didAutoBaselineThisWorkspace = false
            }
        }
    }
    
    /// Create a save point shortly after the user saves a file (debounced, rate-limited).
    private func scheduleAutoSavePointAfterFileSave(notification: Notification) {
        guard let fileId = notification.userInfo?["fileId"] as? UUID,
              let file = fileManager.files.first(where: { $0.id == fileId }) ?? selectedFile,
              file.id == fileId else { return }
        
        let root = fileManager.workspaceRootDirectory
        let displayName = fileManager.workspaceRootDisplayName
        let fileName = file.fileName
        
        autoSavePointWorkItem?.cancel()
        let work = DispatchWorkItem {
            let now = Date()
            if let last = ContentView.lastAutoSavePointTime, now.timeIntervalSince(last) < 60 { return }
            ContentView.lastAutoSavePointTime = now
            VersionTrackingManager.shared.createSnapshot(
                workspaceRoot: root,
                rootDisplayName: displayName,
                name: "Auto: \(fileName)",
                allowedExtensions: HTMLFileManager.supportedExtensions
            ) { _ in }
        }
        autoSavePointWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    // MARK: - Missing Asset Import

    private var missingAssetAlertMessage: String {
        guard !missingAssetPaths.isEmpty else {
            return "A required asset could not be found."
        }
        let first = URL(fileURLWithPath: missingAssetPaths[0]).lastPathComponent
        if missingAssetPaths.count == 1 {
            return "Missing asset: \(first). Do you have it in Files?"
        }
        return "Missing assets: \(first) and \(missingAssetPaths.count - 1) more. Do you have them in Files?"
    }

    private func handleMissingAssetImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            importMissingAssets(from: urls)
        case .failure(let error):
            missingAssetError = error.localizedDescription
        }
    }

    private func importMissingAssets(from urls: [URL]) {
        let appAssetsDir = AppAssetsSchemeHandler.appAssetsDirectory
        let missingByName = Dictionary(grouping: missingAssetPaths) { path in
            URL(fileURLWithPath: path).lastPathComponent.lowercased()
        }
        var importedPaths: [String] = []

        for url in urls {
            guard url.startAccessingSecurityScopedResource() else { continue }
            defer { url.stopAccessingSecurityScopedResource() }

            let filename = url.lastPathComponent
            let matchPath = missingByName[filename.lowercased()]?.first
            let relativePath = safeRelativeAssetPath(matchPath) ?? filename
            let destination = appAssetsDir.appendingPathComponent(relativePath)
            do {
                let destinationDir = destination.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: url, to: destination)
                if let matchPath = matchPath, let index = missingAssetPaths.firstIndex(of: matchPath) {
                    missingAssetPaths.remove(at: index)
                }
                importedPaths.append(relativePath)
            } catch {
                missingAssetError = "Could not copy \(filename): \(error.localizedDescription)"
            }
        }

        if !importedPaths.isEmpty {
            if importedPaths.count < missingAssetPaths.count {
                let importedSet = Set(importedPaths.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() })
                missingAssetPaths.removeAll { path in
                    importedSet.contains(URL(fileURLWithPath: path).lastPathComponent.lowercased())
                }
            }
        }
        NotificationCenter.default.post(
            name: NSNotification.Name("AssetsImported"),
            object: nil,
            userInfo: [
                "paths": importedPaths,
                "fileId": selectedFile?.id as Any
            ]
        )
    }

    private func safeRelativeAssetPath(_ path: String?) -> String? {
        guard var path = path, !path.isEmpty else { return nil }
        if path.hasPrefix("/") { return nil }
        if path.contains(":/") { return nil }
        if path.contains("private/var/") { return nil }
        if path.hasPrefix("var/") { return nil }
        while path.hasPrefix("./") { path = String(path.dropFirst(2)) }
        return path.isEmpty ? nil : path
    }
}

// MARK: - Desktop Preview View (Preview-only with viewport controls)
struct DesktopPreviewView: View {
    let file: HTMLFile
    @Binding var viewportWidth: CGFloat
    @Binding var errorMessage: String?
    @Binding var pageWorksOffline: Bool
    var resourceTracker: CDNResourceTracker?
    var autoDarkMode: Bool = true
    var workspaceRoot: URL? = nil
    /// Same as main preview: axios / `fetch('api/…')` origin for bundled dashboards.
    var dashboardAPIBaseURL: String = ""

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    
    var body: some View {
        VStack(spacing: 0) {
            // Zoom controls
            HStack {
                Spacer()
                HStack(spacing: 8) {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = max(scale - 0.25, 0.25)
                        }
                    }) {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.caption)
                    }
                    .disabled(scale <= 0.25)
                    
                    Text("\(Int(scale * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 45)
                    
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = min(scale + 0.25, 3.0)
                        }
                    }) {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.caption)
                    }
                    .disabled(scale >= 3.0)
                    
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = 1.0
                            lastScale = 1.0
                            offset = .zero
                            lastOffset = .zero
                        }
                    }) {
                        Image(systemName: "1.magnifyingglass")
                            .font(.caption)
                    }
                }
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGray6))
            
            GeometryReader { geometry in
                let contentWidth = viewportWidth * scale
                let contentHeight = viewportWidth * 1.5 * scale
                
                ZStack {
                    HTMLWebView(
                        file: file,
                        isReactEnabled: true,
                        errorMessage: $errorMessage,
                        pageWorksOffline: $pageWorksOffline,
                        resourceTracker: resourceTracker,
                        viewportWidth: viewportWidth,
                        autoDarkMode: autoDarkMode,
                        workspaceRoot: workspaceRoot,
                        dashboardAPIBaseURL: dashboardAPIBaseURL
                    )
                    .frame(width: viewportWidth, height: viewportWidth * 1.5)
                    .scaleEffect(scale)
                    .frame(width: contentWidth, height: contentHeight)
                    .offset(offset)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(
                    // Pinch-to-zoom gesture
                    MagnificationGesture()
                        .onChanged { value in
                            let delta = value / lastScale
                            lastScale = value
                            let newScale = scale * delta
                            scale = min(max(newScale, 0.25), 3.0)
                        }
                        .onEnded { _ in
                            lastScale = 1.0
                        }
                )
                .simultaneousGesture(
                    // Pan gesture for dragging when zoomed
                    DragGesture()
                        .onChanged { value in
                            let newOffset = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height
                            )
                            // Constrain offset to prevent over-panning
                            let maxOffsetX = max(0, (contentWidth - geometry.size.width) / 2)
                            let maxOffsetY = max(0, (contentHeight - geometry.size.height) / 2)
                            offset = CGSize(
                                width: min(max(newOffset.width, -maxOffsetX), maxOffsetX),
                                height: min(max(newOffset.height, -maxOffsetY), maxOffsetY)
                            )
                        }
                        .onEnded { _ in
                            lastOffset = offset
                        }
                )
            }
        }
        .onChange(of: viewportWidth) { _ in
            // Reset zoom and offset when viewport changes
            withAnimation(.easeInOut(duration: 0.2)) {
                scale = 1.0
                lastScale = 1.0
                offset = .zero
                lastOffset = .zero
            }
        }
    }
}

// MARK: - Missing Assets Panel
struct MissingAssetsPanelView: View {
    let missingPaths: [String]
    var onImport: () -> Void
    var onClear: () -> Void

    private var title: String {
        "Missing Assets (\(missingPaths.count))"
    }

    private var subtitle: String {
        let names = missingPaths.prefix(3).map { URL(fileURLWithPath: $0).lastPathComponent }
        if missingPaths.count <= 3 {
            return names.joined(separator: ", ")
        }
        return names.joined(separator: ", ") + "…"
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
            }
            HStack {
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Button(action: onImport) {
                    Text("Import")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.blue.opacity(0.15))
                        .cornerRadius(8)
                }
            }
        }
        .padding(12)
        .background(Color(.systemBackground).opacity(0.95))
        .cornerRadius(12)
        .shadow(radius: 8)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
}

// MARK: - CDN Cache Settings View

struct CDNCacheSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = CDNCacheViewModel()

    var body: some View {
        NavigationView {
            List {
                // ── Status ──
                Section {
                    HStack {
                        Label("Installed", systemImage: "externaldrive.fill")
                        Spacer()
                        Text("\(viewModel.stats.knownResourcesCached)/\(viewModel.stats.totalKnownResources)")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Label("Cache Size", systemImage: "internaldrive")
                        Spacer()
                        Text(viewModel.stats.formattedSize)
                            .foregroundColor(.secondary)
                    }
                    if viewModel.stats.cachePercentage == 100 {
                        Label("All libraries cached — works offline", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                } header: {
                    Text("Cache Status")
                } footer: {
                    Text("Cached libraries let HTML files render without internet.")
                }

                // ── Bulk Actions ──
                Section {
                    Button {
                        viewModel.prefetchAll()
                    } label: {
                        HStack {
                            Label("Install All (\(viewModel.stats.totalKnownResources - viewModel.stats.knownResourcesCached) remaining)", systemImage: "arrow.down.circle")
                            Spacer()
                            if viewModel.isLoading { ProgressView() }
                        }
                    }
                    .disabled(viewModel.isLoading || viewModel.stats.cachePercentage == 100)

                    Button(role: .destructive) {
                        viewModel.showClearConfirmation = true
                    } label: {
                        Label("Clear All", systemImage: "trash")
                    }
                    .disabled(viewModel.stats.totalResources == 0)
                } header: {
                    Text("Actions")
                }

                // ── Progress ──
                if viewModel.isLoading {
                    Section("Progress") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(viewModel.currentProgress)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ProgressView(value: viewModel.progressValue)
                                .progressViewStyle(.linear)
                        }
                    }
                }

                // ── Libraries by Category ──
                ForEach(CDNCacheManager.resourceCategories, id: \.self) { category in
                    Section(category) {
                        let resources = CDNCacheManager.knownCDNResources.filter { $0.category == category }
                        ForEach(resources) { resource in
                            CDNLibraryRow(resource: resource, viewModel: viewModel)
                        }
                    }
                }
            }
            .navigationTitle("CDN Libraries")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Clear Cache?", isPresented: $viewModel.showClearConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Clear", role: .destructive) { viewModel.clearCache() }
            } message: {
                Text("This removes all cached libraries. You'll need internet to load them again.")
            }
            .alert("Done", isPresented: $viewModel.showCompletionAlert) {
                Button("OK") { }
            } message: {
                Text(viewModel.completionMessage)
            }
        }
    }
}

/// Individual library row with install / remove controls.
private struct CDNLibraryRow: View {
    let resource: CDNResource
    @ObservedObject var viewModel: CDNCacheViewModel

    private var cached: Bool { viewModel.isCached(resource.url) }
    private var size: String? {
        guard let bytes = viewModel.cachedSize(resource.url) else { return nil }
        if bytes < 1024 { return "\(bytes) B" }
        else if bytes < 1024 * 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        else { return String(format: "%.1f MB", Double(bytes) / (1024 * 1024)) }
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(resource.name)
                    .font(.body)
                if let size = size {
                    Text(size)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            if viewModel.isDownloading(resource.url) {
                ProgressView()
                    .scaleEffect(0.8)
            } else if cached {
                Button {
                    viewModel.removeSingle(resource.url)
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    viewModel.fetchSingle(resource)
                } label: {
                    Image(systemName: "icloud.and.arrow.down")
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - CDN Cache View Model

class CDNCacheViewModel: ObservableObject {
    @Published var stats: CacheStats
    @Published var isLoading = false
    @Published var currentProgress = ""
    @Published var progressValue: Double = 0
    @Published var showClearConfirmation = false
    @Published var showCompletionAlert = false
    @Published var completionMessage = ""
    @Published var activeDownloads: Set<String> = []

    private let cacheManager = CDNCacheManager.shared

    init() {
        stats = cacheManager.getCacheStats()
    }

    func isCached(_ url: String) -> Bool {
        cacheManager.isCached(url)
    }

    func cachedSize(_ url: String) -> Int? {
        cacheManager.cachedSize(for: url)
    }

    func isDownloading(_ url: String) -> Bool {
        activeDownloads.contains(url)
    }

    // MARK: Single library install / remove

    func fetchSingle(_ resource: CDNResource) {
        activeDownloads.insert(resource.url)
        cacheManager.fetchAndCache(resource.url, name: resource.name) { [weak self] _ in
            DispatchQueue.main.async {
                self?.activeDownloads.remove(resource.url)
                self?.stats = self?.cacheManager.getCacheStats() ?? self!.stats
            }
        }
    }

    func removeSingle(_ url: String) {
        cacheManager.removeFromCache(url)
        stats = cacheManager.getCacheStats()
    }

    // MARK: Bulk

    func prefetchAll() {
        isLoading = true
        progressValue = 0
        currentProgress = "Starting download..."

        cacheManager.prefetchAllResources(
            progress: { [weak self] name, current, total in
                self?.currentProgress = "Downloading \(name)..."
                self?.progressValue = Double(current) / Double(total)
            },
            completion: { [weak self] success, failed in
                guard let self = self else { return }
                self.isLoading = false
                self.stats = self.cacheManager.getCacheStats()

                if failed == 0 {
                    self.completionMessage = "Installed \(success) libraries for offline use."
                } else {
                    self.completionMessage = "Installed \(success) libraries. \(failed) failed (check connection)."
                }
                self.showCompletionAlert = true
            }
        )
    }

    func clearCache() {
        cacheManager.clearCache()
        stats = cacheManager.getCacheStats()
    }
}

// MARK: - GIF View Component
// GIFView is defined in AnimatedGIFView.swift to avoid duplication
