//
//  AIStudioView.swift
//  Private Viewer
//
//  Standalone AI workspace (chat + image prompts + history)
//

import SwiftUI
import UIKit
import Photos

struct AIStudioView: View {
    private let closeNotificationName = NSNotification.Name("CloseAIStudio")
    
    enum StudioTab: String, CaseIterable {
        case chat = "Chat"
        case images = "Images"
        case history = "History"
        
        var icon: String {
            switch self {
            case .chat: return "message"
            case .images: return "photo"
            case .history: return "clock"
            }
        }
    }
    
    struct StudioMessage: Identifiable {
        let id = UUID()
        let content: String
        let isUser: Bool
        let timestamp: Date
    }
    
    struct StudioImage: Identifiable {
        let id: UUID
        let prompt: String
        let createdAt: Date
        var status: String
        /// Populated after Core ML generation succeeds.
        var generatedImage: UIImage?
    }
    
    @Environment(\.dismiss) private var dismiss
    @StateObject private var aiManager = AIManager.shared
    @StateObject private var logger = AIInteractionLogger.shared
    
    @State private var selectedModel: AIModel = .mistralMedium
    @State private var selectedTab: StudioTab = .chat
    @State private var userInput: String = ""
    @FocusState private var isStudioChatFocused: Bool
    @State private var isGenerating: Bool = false
    @State private var messages: [StudioMessage] = []
    @State private var studioHistoryInteractions: [AIInteraction] = []
    /// Forces view update when history refreshes.
    @State private var historyRefreshToken: Int = 0
    
    // History tab UI from AIAssistantView
    @State private var historySessions: [AIInteractionLogger.SessionInfo] = []
    @State private var historySearchText: String = ""
    @State private var showingRenameAlertForSession: AIInteractionLogger.SessionInfo? = nil
    @State private var renameSessionText: String = ""
    @State private var showingArchiveConfirmation: AIInteractionLogger.SessionInfo? = nil
    
    @State private var wantsStudioFocus = false
    @State private var imagePrompt: String = ""
    @State private var imageGallery: [StudioImage] = []
    @State private var isImageGenerating: Bool = false
    @State private var showingStableDiffusionImport = false
    @State private var stableDiffusionUIRefresh = 0
    @State private var showingStableDiffusionAlert = false
    @State private var stableDiffusionAlertTitle = ""
    @State private var stableDiffusionAlertMessage = ""
    
    @State private var showingAPIKeyConfig = false
    @State private var showingShareSheet = false
    @State private var shareItems: [Any] = []
    /// Full-screen export preview (avoids nested share sheet with empty preview + guarantees UIImage is set before presentation).
    @State private var exportableStudioImage: ExportableStudioImage?
    @State private var showingExportAlert = false
    @State private var exportAlertMessage = ""
    @State private var showingSaveDialog = false
    @State private var fileNameToSave: String = "ai_studio.txt"
    @State private var contentToSave: String = ""
    @State private var showingAITroubleshooting = false
    @State private var showingCustomRoutingConfig = false

    private var lastAssistantMessage: String? {
        messages.last(where: { !$0.isUser })?.content
    }
    
    /// Caption for the latest on-device image, else last chat reply, else the current image prompt.
    private var lastExportableStudioText: String? {
        if let item = imageGallery.first, item.generatedImage != nil {
            return exportCaption(for: item)
        }
        if let chat = lastAssistantMessage { return chat }
        if let p = imageGallery.first?.prompt, !p.isEmpty { return p }
        return nil
    }

    /// On-device SD needs converted weights in Application Support; iOS < 16.2 cannot run the pipeline.
    private var coreMLGenerateAllowed: Bool {
        if #available(iOS 16.2, *) {
            return StudioStableDiffusionEngine.modelsAreReady
        }
        return false
    }

    private var canUseStudioExportToolbar: Bool {
        if imageGallery.first?.generatedImage != nil { return true }
        return lastExportableStudioText != nil
    }
    
    var body: some View {
        ZStack {
            NavigationView {
                VStack(spacing: 0) {
                    headerView
                    Divider()
                    tabBarView
                    Divider()
                    tabContentView
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("AI Studio")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Close") { handleClose() }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: copyLatest) {
                            Image(systemName: "doc.on.doc")
                        }
                        .disabled(!canUseStudioExportToolbar)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: shareLatest) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .disabled(!canUseStudioExportToolbar)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: saveLatestToFile) {
                            Image(systemName: "square.and.arrow.down")
                        }
                        .disabled(!canUseStudioExportToolbar)
                    }
                    // Consolidated "..." menu: explicit, labeled items instead of relying on
                    // iOS auto-overflow (which renders the icons unlabeled and was being read as
                    // a broken / non-functional button).
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                showingAPIKeyConfig = true
                            } label: {
                                Label("AI Providers / API Keys", systemImage: "key")
                            }
                            Button {
                                showingAITroubleshooting = true
                            } label: {
                                Label("Provider troubleshooting…", systemImage: "stethoscope")
                            }
                            Button {
                                showingCustomRoutingConfig = true
                            } label: {
                                Label("Custom routing… (Advanced)", systemImage: "slider.horizontal.3")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .onAppear {
                    restoreStudioChatDraftIfNeeded()
                    clampStudioModelSelectionIfNeeded()
                    refreshStudioHistory()
                }
                .onChange(of: selectedTab) { oldTab, newTab in
                    clampStudioModelSelectionIfNeeded()
                    if newTab == .history {
                        refreshStudioHistory()
                    }
                }
                .onDisappear { saveStudioChatDraft() }
                .sheet(isPresented: $showingAPIKeyConfig) {
                    NavigationStack {
                        AIProvidersSettingsView()
                    }
                }
            }
            .navigationViewStyle(.stack)

            // Sheets and Alerts (outside NavigationView)
            // (AIProvidersSettingsView is presented via a proper .sheet(isPresented:) modifier
            // attached to the NavigationView above — its Done button dismisses cleanly.
            // The old single-model APIKeyConfigView lightbox was deleted; provider/key
            // configuration now flows through the same AI Providers UI accessible from AI Config.)

            if showingShareSheet {
                ShareSheet(items: shareItems)
                    .transition(.move(edge: .bottom))
            }

            if let payload = exportableStudioImage {
                StudioImageExportSheet(
                    payload: payload,
                    onShare: {
                        let img = payload.image
                        exportableStudioImage = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            shareItems = [img]
                            showingShareSheet = true
                        }
                    }
                )
                .transition(.move(edge: .bottom))
            }

            if showingSaveDialog {
                SaveHTMLView(
                    htmlContent: $contentToSave,
                    fileName: $fileNameToSave,
                    contentSectionHeader: "Text to save",
                    fileNamePlaceholder: "filename.txt",
                    navigationTitle: "Save to workspace",
                    onSave: { content, name in
                        HTMLFileManager.shared.saveHTMLFile(content: content, fileName: name)
                        showingSaveDialog = false
                    }
                )
                .transition(.move(edge: .bottom))
            }

            if showingStableDiffusionImport {
                StableDiffusionImportFolderPicker { url in
                    showingStableDiffusionImport = false
                    guard let url else { return }
                    DispatchQueue.global(qos: .userInitiated).async {
                        if #available(iOS 16.2, *) {
                            do {
                                try StudioStableDiffusionEngine.importModels(from: url)
                                DispatchQueue.main.async {
                                    stableDiffusionUIRefresh += 1
                                    stableDiffusionAlertTitle = "Core ML import"
                                    stableDiffusionAlertMessage = "Models copied. You can tap Generate."
                                    showingStableDiffusionAlert = true
                                }
                            } catch {
                                DispatchQueue.main.async {
                                    stableDiffusionAlertTitle = "Import failed"
                                    stableDiffusionAlertMessage = error.localizedDescription
                                    showingStableDiffusionAlert = true
                                }
                            }
                        } else {
                            DispatchQueue.main.async {
                                stableDiffusionAlertTitle = "Not supported"
                                stableDiffusionAlertMessage = "Core ML import requires iOS 16.2 or later."
                                showingStableDiffusionAlert = true
                            }
                        }
                    }
                }
                .transition(.move(edge: .bottom))
            }

            if showingAITroubleshooting {
                AITroubleshootingLightboxView()
                    .transition(.move(edge: .bottom))
            }

            if showingCustomRoutingConfig {
                CustomRoutingConfigSheet()
                    .transition(.move(edge: .bottom))
            }
        }
        .alert(stableDiffusionAlertTitle, isPresented: $showingStableDiffusionAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(stableDiffusionAlertMessage)
        }
        .alert("Export", isPresented: $showingExportAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportAlertMessage)
        }
        .alert("Rename Session", isPresented: Binding(
            get: { showingRenameAlertForSession != nil },
            set: { if !$0 { showingRenameAlertForSession = nil } }
        )) {
            TextField("New name", text: $renameSessionText)
            Button("Cancel", role: .cancel) {
                showingRenameAlertForSession = nil
            }
            Button("Rename") {
                if let session = showingRenameAlertForSession {
                    logger.renameSession(sessionId: session.id, newName: renameSessionText)
                    refreshStudioHistory()
                }
                showingRenameAlertForSession = nil
            }
        } message: {
            if let session = showingRenameAlertForSession {
                Text("Rename session: \(session.firstPrompt.prefix(30))...")
            }
        }
        .alert("Archive Session", isPresented: Binding(
            get: { showingArchiveConfirmation != nil },
            set: { if !$0 { showingArchiveConfirmation = nil } }
        )) {
            Button("Cancel", role: .cancel) {
                showingArchiveConfirmation = nil
            }
            Button("Archive", role: .destructive) {
                if let session = showingArchiveConfirmation {
                    logger.archiveSession(sessionId: session.id)
                    refreshStudioHistory()
                }
                showingArchiveConfirmation = nil
            }
        } message: {
            if let session = showingArchiveConfirmation {
                Text("Archive session: \(session.firstPrompt.prefix(30))? This will hide it from the history list.")
            }
        }
    }

    /// Drop removed / deprecated picker entries (e.g. legacy OpenRouter vision).
    private func clampStudioModelSelectionIfNeeded() {
        if !AIModel.aiStudioChatPickerCases.contains(selectedModel) {
            selectedModel = .mistralMedium
        }
    }
    
    private func refreshStudioHistory() {
        let all = logger.getAllInteractions(includeHidden: true)
        print("[AIStudioView] refreshStudioHistory: total interactions = \(all.count)")
        let filtered = all.filter { $0.fileName == "AI Studio" }
        print("[AIStudioView] refreshStudioHistory: filtered (AI Studio) = \(filtered.count)")
        if let first = filtered.first {
            print("[AIStudioView] First interaction: id=\(first.id), fileName=\(first.fileName), prompt=\(String(first.prompt.prefix(60)))")
        }
        studioHistoryInteractions = filtered
        historySessions = logger.getAllSessions().filter { $0.fileName == "AI Studio" }
        historyRefreshToken += 1
    }
    
    @ViewBuilder
    private var headerView: some View {
        switch selectedTab {
        case .images:
            imagesTabHeaderView
        case .chat:
            chatModelHeaderView
        case .history:
            historyTabHeaderView
        }
    }

    /// History is read-only log; model choice only affects Chat (and logged rows already store their model).
    private var historyTabHeaderView: some View {
        HStack(alignment: .center, spacing: 8) {
            Label("History", systemImage: "clock.arrow.circlepath")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .labelStyle(.titleAndIcon)
            Spacer(minLength: 8)
            Text("Open Chat to choose a model.")
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemGray6))
    }

    /// Images tab uses only Core ML SD; API / OpenRouter models do not drive generation here.
    private var imagesTabHeaderView: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Stable Diffusion (Core ML)")
                    .font(.caption)
                    .fontWeight(.semibold)
                Text("This tab is on-device only. Open the Chat tab to choose a model for workspace chat.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            stableDiffusionHeaderBadge
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemGray6))
    }

    private var stableDiffusionHeaderBadge: some View {
        Group {
            if #available(iOS 16.2, *), StudioStableDiffusionEngine.modelsAreReady {
                Label("Weights ready", systemImage: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundColor(.green)
                    .labelStyle(.titleAndIcon)
            } else {
                Label("Import weights", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundColor(.orange)
                    .labelStyle(.titleAndIcon)
            }
        }
        .multilineTextAlignment(.trailing)
    }

    private var chatModelHeaderView: some View {
        // Compact two-row layout. The previous Picker-based version showed the selected model's
        // full aiStudioMenuLabel (e.g. "🧠 On-Device (Phi-3): Phi-3 (On-Device)") which wrapped
        // to 5 lines and ate the screen. Using a Menu lets us show a short label in the trigger
        // while keeping the full label inside the menu items. Status pill is now icon-only.
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Role:")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Picker("Role", selection: Binding(
                    get: { aiManager.currentRole },
                    set: { aiManager.currentRole = $0 }
                )) {
                    ForEach(AIRole.allCases, id: \.self) { role in
                        Text(role.displayName).tag(role)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption2)
                .labelsHidden()
                Spacer(minLength: 4)
                compactStatusIndicator
            }

            HStack(spacing: 8) {
                Text("Model:")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Menu {
                    ForEach(AIModel.aiStudioChatPickerCases, id: \.self) { model in
                        Button {
                            selectedModel = model
                        } label: {
                            // Inside the menu we can afford the verbose label; users want
                            // disambiguation when picking.
                            Text(model.aiStudioMenuLabel)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(shortSelectedModelLabel)
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundColor(.accentColor)
                }
                Spacer(minLength: 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemGray6))
    }

    /// Short form of the selected model for the Menu trigger. Drops the redundant provider
    /// prefix that made the previous Picker wrap (e.g. "On-Device (Phi-3):" before the model
    /// rawValue which already contains "(On-Device)"). Just emoji + rawValue.
    private var shortSelectedModelLabel: String {
        "\(selectedModel.capability.emoji) \(selectedModel.rawValue)"
    }

    /// Icon-only status. Tooltip-equivalent text now lives in AI Providers settings; the
    /// header pill was burning a header row's worth of vertical space for a single word.
    @ViewBuilder
    private var compactStatusIndicator: some View {
        if selectedModel.isLocal {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
                .font(.caption)
                .help("On-Device")
        } else if aiManager.getAPIKey(for: selectedModel) != nil {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
                .font(.caption)
                .help("Key configured")
        } else {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.caption)
                .help("API key required")
        }
    }

    private var apiKeyStatusView: some View {
        Group {
            if selectedModel.isLocal {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption2)
                    Text("On-Device")
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            } else if aiManager.getAPIKey(for: selectedModel) != nil {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption2)
                    Text("Ready")
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.caption2)
                    Text("API Key Required")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    
    private var tabBarView: some View {
        HStack(spacing: 0) {
            ForEach(StudioTab.allCases, id: \.self) { tab in
                Button(action: { selectedTab = tab }) {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16))
                        Text(tab.rawValue)
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundColor(selectedTab == tab ? .blue : .secondary)
                    .background(selectedTab == tab ? Color.blue.opacity(0.1) : Color.clear)
                }
            }
        }
        .background(Color(uiColor: .systemGray6))
    }
    
    @ViewBuilder
    private var tabContentView: some View {
        switch selectedTab {
        case .chat:
            chatView
        case .images:
            imagesView
        case .history:
            historyView
        }
    }
    
    private var chatView: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if messages.isEmpty {
                        VStack(spacing: 8) {
                            Image("bird-icon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 20)
                                .foregroundColor(.blue.opacity(0.5))
                            Text("AI Studio")
                                .font(.headline)
                            Text("Chat with full workspace context")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    }
                    
                    ForEach(messages) { message in
                        StudioMessageBubble(message: message)
                    }
                    
                    if isGenerating {
                        HStack(spacing: 8) {
                            GIFView(gifName: "bird-animation", width: 16, height: 16)
                            Text(toolStatus ?? "Generating...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding()
                    }
                }
                .padding()
            }
            .modifier(AIStudioScrollDismissesKeyboard())
            
            Divider()


            VStack(spacing: 0) {
                let expanded = isStudioChatFocused || !userInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(alignment: .bottom, spacing: 8) {
                    PlaceholderTextEditor(
                        text: $userInput,
                        placeholder: "Ask AI about your workspace…",
                        minHeight: expanded ? 36 : 0,
                        maxHeight: expanded ? 100 : 0
                    )
                    .focused($isStudioChatFocused)
                    .disabled(isGenerating)
                    .frame(height: expanded ? nil : 0)
                    .clipped()
                    .onChange(of: wantsStudioFocus) { oldWants, newWants in
                        if newWants {
                            wantsStudioFocus = false
                            isStudioChatFocused = true
                        }
                    }

                    if expanded {
                        Button(action: sendMessage) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                                .foregroundColor(userInput.isEmpty || isGenerating ? .gray : .blue)
                        }
                        .disabled(userInput.isEmpty || isGenerating)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, expanded ? 8 : 0)
                .frame(height: expanded ? nil : 0)
                .clipped()

                if !expanded {
                    Button { wantsStudioFocus = true } label: {
                        HStack {
                            Image(systemName: "text.cursor")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text("Tap to type…")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                    }
                }
            }
            .background(Color(uiColor: .systemBackground))
            .animation(.easeOut(duration: 0.2), value: isStudioChatFocused)
        }
    }
    
    private var imagesView: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("On-device image (Core ML)")
                    .font(.headline)
                Text(modelSetupHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .id(stableDiffusionUIRefresh)
                if #available(iOS 16.2, *) {
                    HStack(spacing: 10) {
                        Button("Import Core ML folder…") {
                            showingStableDiffusionImport = true
                        }
                        .buttonStyle(.bordered)
                        Button("Copy models path") {
                            UIPasteboard.general.string = StudioStableDiffusionEngine.modelsDirectoryURL.path
                            stableDiffusionAlertTitle = "Path copied"
                            stableDiffusionAlertMessage = "Use Xcode → Window → Devices and Simulators → your device → Private Viewer → gear → Download Container, or drag files into Library/Application Support/…/StableDiffusion on Mac."
                            showingStableDiffusionAlert = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.caption)
                }
                HStack(alignment: .center, spacing: 8) {
                    TextField("Describe an image...", text: $imagePrompt)
                        .textFieldStyle(.roundedBorder)
                    Button("Generate") {
                        generateStudioImage()
                    }
                    .disabled(
                        imagePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || isImageGenerating
                            || isGenerating
                            || !coreMLGenerateAllowed
                    )
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
            .background(Color(uiColor: .systemBackground))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if imageGallery.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 40))
                                .foregroundColor(.blue.opacity(0.5))
                            Text("No images yet")
                                .font(.headline)
                            Text("Uses Stable Diffusion Core ML weights you place in Application Support (see hint above). Requires iOS 16.2+.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(imageGallery) { item in
                                studioImageCard(item)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 16)
                    }
                }
            }
            .modifier(AIStudioScrollDismissesKeyboard())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var modelSetupHint: String {
        if #available(iOS 16.2, *) {
            return StudioStableDiffusionEngine.modelBundleStatusMessage()
        }
        return "On-device generation requires iOS 16.2 or later."
    }
    
    @ViewBuilder
    private func studioImageCard(_ item: StudioImage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.prompt)
                .font(.subheadline)
                .fontWeight(.semibold)
                .lineLimit(3)
            Text(item.status)
                .font(.caption2)
                .foregroundColor(.secondary)
            
            if let uiImage = item.generatedImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 320)
                    .cornerRadius(8)
                HStack(spacing: 12) {
                    Button("Share") {
                        shareItems = [uiImage]
                        showingShareSheet = true
                    }
                    .font(.caption)
                    Button("Save PNG") {
                        presentStudioImageExport(image: uiImage, prompt: item.prompt)
                    }
                    .font(.caption)
                }
            } else if item.status.hasPrefix("Failed") || item.status.hasPrefix("Requires") {
                EmptyView()
            } else {
                ProgressView()
                    .padding(.vertical, 8)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemGray6))
        .cornerRadius(12)
    }
    
    // MARK: - History View (from AIAssistantView)
    private var historyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Search conversations…", text: $historySearchText)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                    .autocorrectionDisabled()
                
                if !historySearchText.isEmpty {
                    searchResultsSection
                } else {
                    sessionsSection
                }
            }
            .padding(.vertical)
        }
    }
    
    @ViewBuilder private var searchResultsSection: some View {
        let list = filteredHistory
        if list.isEmpty {
            Text("No matches for \"\(historySearchText)\"")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
        } else {
            ForEach(list, id: \.id) { interaction in
                HistoryRow(interaction: interaction) {
                    let sid = interaction.sessionId ?? interaction.id
                    loadSession(sid)
                }
            }
            .padding(.horizontal)
        }
    }
    
    @ViewBuilder private var sessionsSection: some View {
        if historySessions.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "clock")
                    .font(.system(size: 40))
                    .foregroundColor(.blue.opacity(0.5))
                Text("No conversations yet")
                    .font(.headline)
                Text("Your conversation history will appear here")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        } else {
            ForEach(historySessions) { session in
                HStack {
                    Button(action: { loadSession(session.id) }) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(session.fileName)
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.primary)
                                Spacer()
                                Text(session.lastDate, style: .date)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Text(session.firstPrompt)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(session.interactionCount) message\(session.interactionCount == 1 ? "" : "s")")
                                .font(.caption2)
                                .foregroundColor(.blue)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .systemGray6))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    
                    // Context menu for rename and archive
                    Menu {
                        Button(action: { 
                            showingRenameAlertForSession = session
                            renameSessionText = session.firstPrompt
                        }) {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(role: .destructive, action: { 
                            showingArchiveConfirmation = session
                        }) {
                            Label("Archive", systemImage: "archivebox")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(8)
                    }
                }
            }
            .padding(.horizontal)
        }
    }
    
    private var filteredHistory: [AIInteraction] {
        guard !historySearchText.trimmingCharacters(in: .whitespaces).isEmpty else { return studioHistoryInteractions }
        return logger.searchInteractions(query: historySearchText).filter { $0.fileName == "AI Studio" }
    }
    
    private func loadSession(_ sessionId: String) {
        let interactions = logger.getInteractions(sessionId: sessionId)
        guard interactions.isEmpty == false else { return }
        var result: [StudioMessage] = []
        for item in interactions {
            result.append(StudioMessage(content: item.prompt, isUser: true, timestamp: item.timestamp))
            let responseText = item.response
            if responseText.isEmpty == false {
                result.append(StudioMessage(content: responseText, isUser: false, timestamp: item.timestamp.addingTimeInterval(1)))
            }
        }
        messages = result
        selectedTab = .chat
    }
    
    @State private var toolStatus: String? = nil

    private func sendMessage() {
        let trimmed = userInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        userInput = ""
        saveStudioChatDraft()

        let attachmentSuffix = attachedFileNames.isEmpty ? "" : " [+\(attachedFileNames.count) files]"

        let userMsg = StudioMessage(content: trimmed + attachmentSuffix, isUser: true, timestamp: Date())
        messages.append(userMsg)

        // Build RAG-augmented prompt if context is attached
        let finalPrompt: String
            finalPrompt = augmented
        } else {
            finalPrompt = trimmed
        }

        // Build multimodal content array when images are attached
            if selectedModel.provider == .anthropic {
            } else {
            }
        }()

        isGenerating = true
        toolStatus = nil
        let tree = AIManager.buildWorkspaceFileTree()
        let started = Date()
        aiManager.sendAgenticStudioRequest(
            prompt: finalPrompt,
            model: selectedModel,
            fileTreeSummary: tree,
            multimodalUserContent: multimodalContent,
            onStreamUpdate: { status in
                DispatchQueue.main.async { toolStatus = status }
            }
        ) { result in
            DispatchQueue.main.async {
                isGenerating = false
                toolStatus = nil
                switch result {
                case .success(let response):
                    let cleaned = AIManager.stripToolCallBlocks(response)
                    let msg = StudioMessage(content: cleaned, isUser: false, timestamp: Date())
                    messages.append(msg)
                    // Log successful chat interaction
                    _ = logger.logInteraction(
                        model: self.selectedModel,
                        fileName: "AI Studio",
                        prompt: trimmed,
                        fileContent: tree,
                        truncatedContent: nil,
                        truncationInfo: self.studioTruncationInfoNone(),
                        response: cleaned,
                        codeSuggestion: nil,
                        tokensUsed: 0,
                        responseTime: Date().timeIntervalSince(started),
                        error: nil,
                        sessionId: nil,
                        modelDisplayName: self.selectedModel.rawValue
                    )
                    self.refreshStudioHistory()
                case .failure(let error):
                    let msg = StudioMessage(content: "Error: \(error.localizedDescription)", isUser: false, timestamp: Date())
                    messages.append(msg)
                    // Log failed chat interaction
                    _ = logger.logInteraction(
                        model: self.selectedModel,
                        fileName: "AI Studio",
                        prompt: trimmed,
                        fileContent: tree,
                        truncatedContent: nil,
                        truncationInfo: self.studioTruncationInfoNone(),
                        response: "",
                        codeSuggestion: nil,
                        tokensUsed: 0,
                        responseTime: Date().timeIntervalSince(started),
                        error: error.localizedDescription,
                        sessionId: nil,
                        modelDisplayName: self.selectedModel.rawValue
                    )
                    self.refreshStudioHistory()
                }
            }
        }
    }

    private func generateStudioImage() {
        let trimmed = imagePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let itemId = UUID()
        let newItem = StudioImage(
            id: itemId,
            prompt: trimmed,
            createdAt: Date(),
            status: "Preparing…",
            generatedImage: nil
        )
        imageGallery.insert(newItem, at: 0)
        imagePrompt = ""

        let summary = "\(StudioImageGeneration.historyPromptPrefix) \(trimmed)"
        let noneTrunc = studioTruncationInfoNone()
        let started = Date()

        guard #available(iOS 16.2, *) else {
            if let idx = imageGallery.firstIndex(where: { $0.id == itemId }) {
                imageGallery[idx].status = "Requires iOS 16.2+"
            }
            return
        }

        isImageGenerating = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let image = try StudioStableDiffusionEngine.generateImage(prompt: trimmed) { fraction in
                    DispatchQueue.main.async {
                        guard let idx = imageGallery.firstIndex(where: { $0.id == itemId }) else { return }
                        imageGallery[idx].status = String(format: "Generating… %.0f%%", fraction * 100)
                    }
                }
                DispatchQueue.main.async {
                    isImageGenerating = false
                    guard let idx = imageGallery.firstIndex(where: { $0.id == itemId }) else { return }
                    imageGallery[idx].generatedImage = image
                    imageGallery[idx].status = "Ready"
                    let caption = exportCaption(for: imageGallery[idx])
                    let pngData = pngDataForExport(from: image)
                    _ = logger.logInteraction(
                        model: selectedModel,
                        fileName: "AI Studio",
                        prompt: summary,
                        fileContent: "",
                        truncatedContent: nil,
                        truncationInfo: noneTrunc,
                        response: caption,
                        codeSuggestion: nil,
                        tokensUsed: 0,
                        responseTime: Date().timeIntervalSince(started),
                        error: nil,
                        sessionId: nil,
                        studioImagePNGData: pngData,
                        modelDisplayName: "Stable Diffusion (Core ML)"
                    )
                    self.refreshStudioHistory()
                }
            } catch {
                DispatchQueue.main.async {
                    isImageGenerating = false
                    guard let idx = imageGallery.firstIndex(where: { $0.id == itemId }) else { return }
                    imageGallery[idx].status = "Failed: \(error.localizedDescription)"
                    _ = logger.logInteraction(
                        model: selectedModel,
                        fileName: "AI Studio",
                        prompt: summary,
                        fileContent: "",
                        truncatedContent: nil,
                        truncationInfo: noneTrunc,
                        response: "",
                        codeSuggestion: nil,
                        tokensUsed: 0,
                        responseTime: Date().timeIntervalSince(started),
                        error: error.localizedDescription,
                        sessionId: nil,
                        modelDisplayName: "Stable Diffusion (Core ML)"
                    )
                    self.refreshStudioHistory()
                }
            }
        }
    }
    
    private func studioTruncationInfoNone() -> AIInteraction.TruncationInfo {
        AIInteraction.TruncationInfo(
            wasTruncated: false,
            originalSize: 0,
            truncatedSize: 0,
            keptBoundaries: true,
            keptCenterpoint: true,
            keptRecentContext: true,
            keptDependencies: true,
            strategy: "none"
        )
    }
    
    /// Core ML / `UIImage(cgImage:)` outputs sometimes return nil from `pngData()`; redraw then encode.
    private func pngDataForExport(from image: UIImage) -> Data? {
        if let d = image.pngData() { return d }
        let scale = max(image.scale, 1)
        let w = max(image.size.width * scale, 1)
        let h = max(image.size.height * scale, 1)
        let size = CGSize(width: w, height: h)
        let renderer = UIGraphicsImageRenderer(size: size)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.pngData()
    }

    private func exportCaption(for item: StudioImage) -> String {
        "## AI Studio image (on-device Core ML)\n\n**Prompt:** \(item.prompt)\n"
    }

    /// Opens enlarged preview + export footer (Share, Save to Photos, Copy). System share sheet is opened from there so the activity controller is not stacked oddly on AI Studio.
    private func presentStudioImageExport(image: UIImage, prompt: String) {
        guard pngDataForExport(from: image) != nil else {
            exportAlertMessage = "Could not encode this image for export."
            showingExportAlert = true
            return
        }
        exportableStudioImage = ExportableStudioImage(image: image, prompt: prompt)
    }
    
    private func copyLatest() {
        if let img = imageGallery.first?.generatedImage {
            UIPasteboard.general.image = img
            return
        }
        if let text = lastExportableStudioText {
            UIPasteboard.general.string = text
        }
    }
    
    private func shareLatest() {
        if let img = imageGallery.first?.generatedImage {
            shareItems = [img]
            showingShareSheet = true
            return
        }
        if let text = lastExportableStudioText {
            shareItems = [text]
            showingShareSheet = true
        }
    }
    
    private func saveLatestToFile() {
        if let first = imageGallery.first, let img = first.generatedImage {
            presentStudioImageExport(image: img, prompt: first.prompt)
            return
        }
        guard let text = lastExportableStudioText else { return }
        contentToSave = text
        fileNameToSave = "ai_studio.txt"
        showingSaveDialog = true
    }
    
    private func handleClose() {
        saveStudioChatDraft()
        NotificationCenter.default.post(name: closeNotificationName, object: nil)
        dismiss()
    }
    
    private static let studioChatDraftKey = "AIStudio.ChatDraft"
    
    private func restoreStudioChatDraftIfNeeded() {
        guard userInput.isEmpty,
              let saved = UserDefaults.standard.string(forKey: Self.studioChatDraftKey),
              !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        userInput = saved
    }
    
    private func saveStudioChatDraft() {
        UserDefaults.standard.set(userInput, forKey: Self.studioChatDraftKey)
    }
}

// MARK: - Generated image export (preview + footer; avoids blank nested share sheet)

private struct ExportableStudioImage: Identifiable {
    let id = UUID()
    let image: UIImage
    let prompt: String
}

private struct StudioImageExportSheet: View {
    let payload: ExportableStudioImage
    let onShare: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var photosAlertTitle = ""
    @State private var photosAlertMessage = ""
    @State private var showingPhotosAlert = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    Image(uiImage: payload.image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal)
                        .padding(.vertical, 12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Prompt")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                    Text(payload.prompt)
                        .font(.caption)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.image = payload.image
                            photosAlertTitle = "Copied"
                            photosAlertMessage = "Image copied to the clipboard."
                            showingPhotosAlert = true
                        } label: {
                            Label("Copy image", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button(action: onShare) {
                            Label("Share…", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            saveImageToPhotoLibrary(payload.image)
                        } label: {
                            Label("Save to Photos", systemImage: "photo.on.rectangle.angled")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .labelStyle(.titleAndIcon)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .systemGray6))
            }
            .navigationTitle("Export image")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert(photosAlertTitle, isPresented: $showingPhotosAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(photosAlertMessage)
            }
        }
    }

    private func saveImageToPhotoLibrary(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                switch status {
                case .authorized, .limited:
                    PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAsset(from: image)
                    } completionHandler: { success, error in
                        DispatchQueue.main.async {
                            if success {
                                photosAlertTitle = "Saved"
                                photosAlertMessage = "Image saved to your photo library."
                            } else {
                                photosAlertTitle = "Could not save"
                                photosAlertMessage = error?.localizedDescription ?? "Unknown error."
                            }
                            showingPhotosAlert = true
                        }
                    }
                case .denied, .restricted, .notDetermined:
                    photosAlertTitle = "Photos access"
                    photosAlertMessage = "Allow access in Settings → Privacy → Photos to save images."
                    showingPhotosAlert = true
                @unknown default:
                    photosAlertTitle = "Photos access"
                    photosAlertMessage = "Photo library access is required to save."
                    showingPhotosAlert = true
                }
            }
        }
    }
}

private struct AIStudioScrollDismissesKeyboard: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollDismissesKeyboard(.interactively)
        } else {
            content
        }
    }
}

struct StudioMessageBubble: View {
    let message: AIStudioView.StudioMessage
    
    private var isError: Bool {
        message.content.hasPrefix("Error:")
    }
    
    var body: some View {
        HStack {
            if message.isUser {
                Spacer()
            }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                Text(message.content)
                    .font(.body)
                    .padding(12)
                    .background(
                        isError
                            ? Color.red.opacity(0.1)
                            : (message.isUser
                                ? Color.blue.opacity(0.2)
                                : Color(uiColor: .systemGray5))
                    )
                    .foregroundColor(isError ? .red : .primary)
                    .cornerRadius(12)
            }
        }
    }
}

// MARK: - HistoryRow (from AIAssistantView)
private struct HistoryRow: View {
    let interaction: AIInteraction
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(interaction.model)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(interaction.model.contains("Gemini") || interaction.model.contains("GPT") ? .purple : .primary)
                    Spacer()
                    Text(interaction.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Text(interaction.prompt)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .systemGray6))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}
