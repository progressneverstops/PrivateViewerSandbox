//
//  CodeEditorView.swift
//  Private Viewer
//
//  Code editor with dual syntax highlighting (Native Swift + Highlight.js)
//  Includes find/replace, line numbers, and language-aware icons
//

import SwiftUI

struct CodeEditorView: View {
    @ObservedObject var file: HTMLFile
    @State private var editedContent: String
    @State private var hasUnsavedChanges = false
    @State private var detectedLanguage: CodeLanguage = .plaintext
    @EnvironmentObject private var editorState: EditorState
    @StateObject private var fileManager = HTMLFileManager.shared
    
    // Use EditorState for search functionality instead of local state
    @State private var pasteError: String? = nil
    
    private var editorMode: EditorMode {
        editorState.mode
    }
    
    init(file: HTMLFile) {
        self.file = file
        _editedContent = State(initialValue: file.content ?? "")
    }
    
    var body: some View {
        VStack(spacing: 0) {
            toolbarView
            
            if editorState.showFindReplace {
                findReplaceView
            }
            
            editorContentView
        }
        .onAppear {
            editedContent = file.content ?? ""
            hasUnsavedChanges = false
            detectedLanguage = LanguageDetector.detectLanguage(
                fileName: file.fileName,
                content: editedContent
            )
        }
        .onChange(of: editedContent) { newContent in
            hasUnsavedChanges = true
            if abs(newContent.count - (file.content?.count ?? 0)) > 100 {
                detectedLanguage = LanguageDetector.detectLanguage(
                    fileName: file.fileName,
                    content: newContent
                )
            }
            if editorState.showFindReplace && !editorState.searchText.isEmpty {
                updateMatchCount()
                updateSelectedMatch()
            }
        }
        .onChange(of: editorState.searchText) { _ in
            updateMatchCount()
            updateSelectedMatch(resetIndexIfNeeded: true)
        }
        .onChange(of: editorState.caseSensitive) { _ in
            updateMatchCount()
            updateSelectedMatch(resetIndexIfNeeded: true)
        }
        .onChange(of: editorState.currentMatchIndex) { _ in
            if editorState.showFindReplace {
                updateSelectedMatch()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ApplyAICode"))) { notification in
            guard let code = notification.userInfo?["code"] as? String else { return }
            let nameMatch = (notification.userInfo?["fileName"] as? String).map { $0 == file.fileName } ?? false
            let idMatch = (notification.userInfo?["fileId"] as? String).map { $0 == file.id.uuidString } ?? false
            guard nameMatch || idMatch else { return }
            editedContent = code
            DispatchQueue.main.async {
                hasUnsavedChanges = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("FileContentUpdated"))) { notification in
            guard let updatedId = notification.userInfo?["fileId"] as? UUID, updatedId == file.id else { return }
            editedContent = file.content ?? ""
            DispatchQueue.main.async {
                hasUnsavedChanges = false
            }
        }
        .onChange(of: editorState.showFindReplace) { isShown in
            if isShown {
                if editorState.mode != .native {
                    editorState.mode = .native
                }
                updateMatchCount()
                updateSelectedMatch(resetIndexIfNeeded: true)
            }
        }
        .alert("Genmoji Insert", isPresented: Binding(get: { pasteError != nil }, set: { if !$0 { pasteError = nil } })) {
            Button("OK", role: .cancel) { pasteError = nil }
        } message: {
            if let msg = pasteError { Text(msg) }
        }
    }
    
    private var toolbarView: some View {
        HStack {
            Text(file.fileName)
                .font(.headline)
                .padding(.leading)
            
            Text(detectedLanguage.displayName)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.blue.opacity(0.2))
                .cornerRadius(4)
            
            Spacer()
            
            Button(action: {
                withAnimation {
                    editorState.showFindReplace.toggle()
                }
            }) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(editorState.showFindReplace ? .blue : .primary)
            }
            .padding(.trailing, 8)
            
            Menu {
                Picker("Editor Mode", selection: $editorState.mode) {
                    ForEach(EditorMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                
                Divider()
                
                Button("Insert Genmoji From Clipboard") {
                    Task {
                        await insertGenmojiFromClipboard()
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: iconForEditorMode())
                    Text(editorMode.rawValue)
                        .font(.caption)
                    if editorState.mode == .highlight {
                        Text("(View)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.trailing, 8)
            
            if hasUnsavedChanges {
                Text("Unsaved changes")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.trailing)
            }
            
            Button(action: saveFile) {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .padding(.trailing)
            .disabled(!hasUnsavedChanges)
        }
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemGray6))
    }
    
    private var findReplaceView: some View {
        FindReplaceBar(
            searchText: $editorState.searchText,
            replaceText: $editorState.replaceText,
            content: $editedContent,
            matchCount: $editorState.matchCount,
            currentMatchIndex: $editorState.currentMatchIndex,
            caseSensitive: $editorState.caseSensitive,
            onNavigate: {
                updateSelectedMatch()
            },
            onMutateContent: {
                updateMatchCount()
                updateSelectedMatch()
            },
            onClose: {
                withAnimation {
                    editorState.showFindReplace = false
                }
            }
        )
    }
    
    private var editorContentView: some View {
        Group {
            if editorMode == .highlight {
                HighlightJSEditor(
                    text: $editedContent,
                    language: detectedLanguage
                )
            } else {
                NativeSyntaxHighlightedEditor(
                    text: $editedContent,
                    language: detectedLanguage,
                    plainMode: editorState.mode == .plain,
                    fileExtension: (file.fileName as NSString).pathExtension.lowercased(),
                    fileId: file.id,
                    searchText: editorState.showFindReplace ? editorState.searchText : nil,
                    selectedRange: editorState.showFindReplace ? editorState.selectedMatchNSRange : nil,
                    selectionTrigger: editorState.showFindReplace ? editorState.selectionTrigger : nil
                )
            }
        }
    }
    
    private func iconForEditorMode() -> String {
        switch editorMode {
        case .plain:
            return "textformat"
        case .native:
            switch detectedLanguage {
            case .swift:
                return "swift"
            case .javascript, .jsx, .typescript:
                return "curlybraces"
            case .python:
                return "chevron.left.forwardslash.chevron.right"
            case .html:
                return "chevron.left.forwardslash.chevron.right"
            case .css:
                return "paintbrush"
            default:
                return "chevron.left.forwardslash.chevron.right"
            }
        case .highlight:
            return "globe"
        }
    }
    
    private func saveFile() {
        let contentToSave = EditorExportRegistry.shared.export(for: file.id) ?? editedContent
        fileManager.updateFileContent(file: file, content: contentToSave)
        hasUnsavedChanges = false
    }

    @MainActor
    private func insertGenmojiFromClipboard() async {
        let pasteboard = UIPasteboard.general
        if editorMode == .highlight {
            editorState.mode = .plain
        }
        if let data = await GenmojiClipboardSupport.loadImageDataFromPasteboardWithRetry(pasteboard) {
            await insertGenmojiImageData(data)
            return
        }
        let isEmpty = pasteboard.items.isEmpty && pasteboard.itemProviders.isEmpty
        if isEmpty {
            pasteError = "Paste blocked. Tap \"Allow Paste\" when prompted, then try again."
        } else {
            pasteError = "Clipboard does not contain a Genmoji image. Copy it again and retry."
        }
    }

    @MainActor
    private func insertGenmojiImageData(_ data: Data) async {
        do {
            let url = try GenmojiClipboardSupport.writePNGDataToAppAssets(data)
            let ext = (file.fileName as NSString).pathExtension.lowercased()
            let tag: String
            if ext == "md" || ext == "markdown" {
                tag = "![genmoji](\(url))"
            } else {
                tag = "[genmoji](\(url))"
            }
            EditorExportRegistry.shared.insert(text: tag, for: file.id)
        } catch {
            pasteError = "Could not save Genmoji image: \(error.localizedDescription)"
        }
    }
    
    private func updateMatchCount() {
        guard !editorState.searchText.isEmpty else {
            editorState.matchCount = 0
            editorState.currentMatchIndex = 0
            return
        }
        let options: String.CompareOptions = editorState.caseSensitive ? [] : .caseInsensitive
        var count = 0
        var searchRange = editedContent.startIndex..<editedContent.endIndex
        
        while let range = editedContent.range(of: editorState.searchText, options: options, range: searchRange) {
            count += 1
            searchRange = range.upperBound..<editedContent.endIndex
        }
        
        editorState.matchCount = count
        if editorState.currentMatchIndex > count {
            editorState.currentMatchIndex = count > 0 ? 1 : 0
        }
    }

    private func updateSelectedMatch(resetIndexIfNeeded: Bool = false) {
        guard editorState.showFindReplace, !editorState.searchText.isEmpty else {
            editorState.selectedMatchNSRange = nil
            return
        }
        let options: String.CompareOptions = editorState.caseSensitive ? [] : .caseInsensitive
        let matches = matchRanges(in: editedContent, searchText: editorState.searchText, options: options)
        
        editorState.matchCount = matches.count
        if matches.isEmpty {
            editorState.currentMatchIndex = 0
            editorState.selectedMatchNSRange = nil
            return
        }
        
        if resetIndexIfNeeded, editorState.currentMatchIndex == 0 {
            editorState.currentMatchIndex = 1
        }
        if editorState.currentMatchIndex < 1 { editorState.currentMatchIndex = 1 }
        if editorState.currentMatchIndex > matches.count { editorState.currentMatchIndex = matches.count }
        
        let range = matches[editorState.currentMatchIndex - 1]
        editorState.selectedMatchNSRange = range
        editorState.selectionTrigger = UUID()
    }
    
    private func matchRanges(in text: String, searchText: String, options: String.CompareOptions) -> [NSRange] {
        guard !searchText.isEmpty else { return [] }
        var ranges: [NSRange] = []
        
        let nsText = text as NSString
        var searchRange = NSRange(location: 0, length: nsText.length)
        
        while true {
            let found = nsText.range(of: searchText, options: options.toNSStringOptions, range: searchRange)
            if found.location == NSNotFound { break }
            ranges.append(found)
            let nextLocation = found.location + max(found.length, 1)
            if nextLocation >= nsText.length { break }
            searchRange = NSRange(location: nextLocation, length: nsText.length - nextLocation)
        }
        
        return ranges
    }
}

private extension String.CompareOptions {
    var toNSStringOptions: NSString.CompareOptions {
        var out: NSString.CompareOptions = []
        if contains(.caseInsensitive) { out.insert(.caseInsensitive) }
        if contains(.diacriticInsensitive) { out.insert(.diacriticInsensitive) }
        if contains(.anchored) { out.insert(.anchored) }
        if contains(.backwards) { out.insert(.backwards) }
        if contains(.forcedOrdering) { out.insert(.forcedOrdering) }
        if contains(.literal) { out.insert(.literal) }
        if contains(.numeric) { out.insert(.numeric) }
        if contains(.regularExpression) { out.insert(.regularExpression) }
        if contains(.widthInsensitive) { out.insert(.widthInsensitive) }
        return out
    }
}

// MARK: - Find and Replace Bar
struct FindReplaceBar: View {
    @Binding var searchText: String
    @Binding var replaceText: String
    @Binding var content: String
    @Binding var matchCount: Int
    @Binding var currentMatchIndex: Int
    @Binding var caseSensitive: Bool
    var onNavigate: () -> Void
    var onMutateContent: () -> Void
    var onClose: () -> Void
    
    var body: some View {
        VStack(spacing: 8) {
            // Find row
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                
                TextField("Find", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                
                if !searchText.isEmpty {
                    Text("\(matchCount) found")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Button(action: findPrevious) {
                        Image(systemName: "chevron.up")
                    }
                    .disabled(matchCount == 0)
                    
                    Button(action: findNext) {
                        Image(systemName: "chevron.down")
                    }
                    .disabled(matchCount == 0)
                }
                
                // Case sensitive toggle
                Button(action: {
                    caseSensitive.toggle()
                }) {
                    Text("Aa")
                        .font(.caption.bold())
                        .foregroundColor(caseSensitive ? .blue : .secondary)
                        .padding(4)
                        .background(caseSensitive ? Color.blue.opacity(0.2) : Color.clear)
                        .cornerRadius(4)
                }
                
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
            }
            
            // Replace row
            HStack {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundColor(.secondary)
                
                TextField("Replace with", text: $replaceText)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                
                Button(action: replaceCurrentMatch) {
                    Text("Replace")
                        .font(.caption)
                }
                .disabled(searchText.isEmpty || matchCount == 0)
                
                Button(action: replaceAllMatches) {
                    Text("All")
                        .font(.caption)
                }
                .disabled(searchText.isEmpty || matchCount == 0)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemGray5))
    }
    
    private func findNext() {
        currentMatchIndex = currentMatchIndex < matchCount ? currentMatchIndex + 1 : 1
        onNavigate()
    }
    
    private func findPrevious() {
        currentMatchIndex = currentMatchIndex > 1 ? currentMatchIndex - 1 : matchCount
        onNavigate()
    }
    
    private func replaceCurrentMatch() {
        guard !searchText.isEmpty, matchCount > 0 else { return }
        
        let options: String.CompareOptions = caseSensitive ? [] : .caseInsensitive
        let nsText = content as NSString
        
        // Find nth match (1-based currentMatchIndex)
        var foundRanges: [NSRange] = []
        var searchRange = NSRange(location: 0, length: nsText.length)
        while true {
            let found = nsText.range(of: searchText, options: options.toNSStringOptions, range: searchRange)
            if found.location == NSNotFound { break }
            foundRanges.append(found)
            let nextLocation = found.location + max(found.length, 1)
            if nextLocation >= nsText.length { break }
            searchRange = NSRange(location: nextLocation, length: nsText.length - nextLocation)
        }
        
        guard !foundRanges.isEmpty else { return }
        let idx = max(1, min(currentMatchIndex, foundRanges.count)) - 1
        let target = foundRanges[idx]
        
        content = nsText.replacingCharacters(in: target, with: replaceText)
        onMutateContent()
    }
    
    private func replaceAllMatches() {
        guard !searchText.isEmpty else { return }
        
        if caseSensitive {
            content = content.replacingOccurrences(of: searchText, with: replaceText)
        } else {
            content = content.replacingOccurrences(of: searchText, with: replaceText, options: .caseInsensitive)
        }
        onMutateContent()
    }
}