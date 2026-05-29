//
//  AIAssistantView.swift
//  Private Viewer
//
//  AI coding assistant interface with tabbed views and enhanced tracking
//

import SwiftUI
import WebKit

enum AITab: String, CaseIterable {
    case chat = "Chat"
    case diff = "Diff"
    case preview = "Preview"
    case history = "History"
    
    var icon: String {
        switch self {
        case .chat: return "message"
        case .diff: return "doc.on.doc"
        case .preview: return "eye"
        case .history: return "clock"
        }
    }
}

/// Single sheet type for AI Assistant so only one sheet presents at a time (avoids "only presenting a single sheet is supported").
enum AIAssistantSheet: Identifiable {
    /// Renamed from `.apiKey(model:)` — the old single-model lightbox (APIKeyConfigView)
    /// was deleted because it saved keys in a different namespace than AIProvidersSettingsView,
    /// causing keys set here to be invisible to role routing. Now both paths share the same UI.
    case aiProviders
    case export
    var id: String {
        switch self {
        case .aiProviders: return "aiProviders"
        case .export: return "export"
        }
    }
}

struct AIAssistantView: View {
    @ObservedObject var file: HTMLFile
    @StateObject private var aiManager = AIManager.shared
    @StateObject private var guidedPipelineRunner = LocalPhiGuidedHTMLPipelineRunner()
    @Environment(\.dismiss) private var dismiss

    @State private var userInput: String = ""
    @State private var selectedModel: AIModel = .mistralMedium
    @State private var selectedAction: AIAction? = nil
    @State private var presentedSheet: AIAssistantSheet? = nil
    @State private var selectedTab: AITab = .chat
    @FocusState private var isInputFocused: Bool
    @StateObject private var metrics = AIPerformanceMetrics.shared
    @StateObject private var logger = AIInteractionLogger.shared
    @State private var dragOffset: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var historyInteractions: [AIInteraction] = []
    @State private var historySessions: [AIInteractionLogger.SessionInfo] = []
    @State private var historySearchText: String = ""
    @State private var diffDisplayMode: DiffDisplayMode = .sideBySide
    /// Token estimate for file payload after HTML intent slice (local Phi-3 only); avoids showing full-file vs 4k mismatch.
    @State private var localContextFileTokens: Int = 0
    @State private var showingGuidedPipelineSheet = false
    /// One-shot auto sheet for large HTML + on-device (policy: >70 KB).
    @State private var didAutoPresentLargeHTMLGuidedSheet = false
    @State private var showApplyWholeFileBlockedAlert = false
    @State private var applyWholeFileBlockedAlertText = ""
    @State private var showingAITroubleshooting = false
    @State private var showingCustomRoutingConfig = false
    @State private var isInitialized = false
    @State private var lastObservedRole: AIRole = .coder
    /// Hidden by default — the multi-line "Guided HTML pipeline" recommendation card was
    /// crowding the header for users who already know about it. Toggle is exposed in the
    /// overflow menu. The pipeline itself remains reachable from the "..." menu items.
    @AppStorage("AIAssistant.showGuidedHTMLBanner") private var showGuidedHTMLBanner: Bool = false

    enum DiffDisplayMode: String, CaseIterable {
        case sideBySide = "Side by side"
        case unified = "Unified"
    }
    
    enum AIAction: String, CaseIterable {
        case generate = "Generate Code"
        case refactor = "Refactor"
        case explain = "Explain"
        case optimize = "Optimize"
        case fixBugs = "Fix Bugs"
        
        var icon: String {
            switch self {
            case .generate: return "plus.circle"
            case .refactor: return "arrow.triangle.2.circlepath"
            case .explain: return "questionmark.circle"
            case .optimize: return "bolt"
            case .fixBugs: return "ant"
            }
        }
        
        var prompt: String {
            switch self {
            case .generate: return "Generate new code for:"
            case .refactor: return "Refactor this code to be cleaner and more maintainable:"
            case .explain: return "Explain what this code does:"
            case .optimize: return "Optimize this code for better performance:"
            case .fixBugs: return "Find and fix any bugs in this code:"
            }
        }
    }
    
    private var assistantMainColumn: some View {
        VStack(spacing: 0) {
            tabContentView
            Divider()
            if selectedTab == .chat {
                inputAreaView
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            statusBarView
        }
    }
    
    private var assistantDismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 30, coordinateSpace: .global)
            .onChanged { value in
                if value.translation.height > 0 && abs(value.translation.width) < abs(value.translation.height) * 0.5 {
                    dragOffset = min(value.translation.height, 200)
                }
            }
            .onEnded { value in
                if value.translation.height > 150 && abs(value.translation.width) < abs(value.translation.height) * 0.5 {
                    let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                    impactFeedback.impactOccurred()
                    withAnimation(.easeOut(duration: 0.25)) {
                        dismiss()
                    }
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        dragOffset = 0
                    }
                }
            }
    }
    
    @ViewBuilder
    private var assistantOverflowMenuContent: some View {
        if HTMLLocalContextSlicer.isHTMLFileName(file.fileName),
           aiManager.roleProvider(for: aiManager.currentRole).isLocal {
            Button(action: {
                guidedPipelineRunner.resetForNewRun()
                showingGuidedPipelineSheet = true
            }) {
                Label("Guided HTML pipeline (recommended)", systemImage: "arrow.triangle.branch")
            }
        }
        Button(action: { presentedSheet = .aiProviders }) {
            Label("AI Providers / API Keys", systemImage: "key")
        }
        Button(action: { aiManager.resetSession() }) {
            Label("Reset Session", systemImage: "arrow.counterclockwise")
        }
        Button(action: { presentedSheet = .export }) {
            Label("Export Interactions", systemImage: "square.and.arrow.up")
        }
        if !aiManager.messages.isEmpty {
            Button(action: applyAICode) {
                Label("Apply to editor", systemImage: "arrow.down.doc")
            }
            .disabled(
                aiManager.lastCodeSuggestion == nil
                    || (aiManager.localHTMLFullFileApplyBlockedReason?.isEmpty == false)
            )
        }
        if HTMLLocalContextSlicer.isHTMLFileName(file.fileName),
           !aiManager.roleProvider(for: aiManager.currentRole).isLocal {
            Button(action: {
                guidedPipelineRunner.resetForNewRun()
                showingGuidedPipelineSheet = true
            }) {
                Label("Guided HTML pipeline (Phi)", systemImage: "arrow.triangle.branch")
            }
        }
        Button { showingAITroubleshooting = true } label: {
            Label("Provider troubleshooting…", systemImage: "stethoscope")
        }
        Button { showingCustomRoutingConfig = true } label: {
            Label("Custom routing… (Advanced)", systemImage: "slider.horizontal.3")
        }
        // Guided HTML hint toggle — only useful when on-device + HTML is the current setup.
        // Hidden under that condition keeps the menu uncluttered for users on other workflows.
        if assistantUsesLocalModelOnHTML {
            Toggle(isOn: $showGuidedHTMLBanner) {
                Label("Show Guided HTML hint", systemImage: "lightbulb")
            }
        }
    }
    
    private var assistantNavigationShell: some View {
        assistantMainColumn
            .overlay(alignment: .top) {
                if showCompactHeader {
                    compactHeaderView
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: showCompactHeader)
            .animation(.easeOut(duration: 0.2), value: selectedTab)
            .navigationTitle("AI Assistant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: { dismiss() }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .medium))
                            Text("Close")
                                .font(.body)
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        assistantOverflowMenuContent
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .gesture(assistantDismissDragGesture)
            .offset(y: dragOffset > 0 ? dragOffset : 0)
            .opacity(dragOffset > 0 ? max(0.7, 1.0 - dragOffset / 300) : 1.0)
    }
    
    var body: some View {
        ZStack {
            assistantNavigationShell
                // Real `.sheet(item:)` so `@Environment(\.dismiss)` inside the presented view
                // (notably AIProvidersSettingsView's `Done` button) actually closes the sheet.
                // The previous ZStack-overlay pattern made dismiss() a no-op for these.
                .sheet(item: $presentedSheet) { sheet in
                    switch sheet {
                    case .aiProviders:
                        NavigationStack {
                            AIProvidersSettingsView()
                        }
                    case .export:
                        ExportInteractionsView()
                    }
                }

            if showingGuidedPipelineSheet {
                GuidedHTMLPipelinePlanView(
                    file: file,
                    fileManager: HTMLFileManager.shared,
                    aiManager: aiManager,
                    runner: guidedPipelineRunner,
                    isPresented: $showingGuidedPipelineSheet,
                    onPipelineSuccessNavigateToDiff: {
                        selectedTab = .diff
                    }
                )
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
        .alert("On-device Phi-3 — prompt size", isPresented: Binding(
            get: { aiManager.localPhiPromptClampNotice != nil },
            set: { if !$0 { aiManager.localPhiPromptClampNotice = nil } }
        )) {
            Button("OK", role: .cancel) {
                aiManager.localPhiPromptClampNotice = nil
            }
        } message: {
            Text(aiManager.localPhiPromptClampNotice ?? "")
        }
        .onAppear {
            // Single initialization point with proper guard to prevent race conditions
            guard !isInitialized else {
                // Already initialized — just refresh state
                aiManager.clearStaleDiffIfNeeded(forAssistantFileNamed: file.fileName)
                aiManager.persistInMemoryMessagesIfNeeded(model: selectedModel, fileName: file.fileName, fileContent: file.content ?? "")
                refreshHistory()
                restoreAssistantDraftIfNeeded()
                return
            }

            // Load last selected model from UserDefaults
            if let savedModelRawValue = UserDefaults.standard.string(forKey: "AIAssistant.selectedModel"),
               let savedModel = AIModel(rawValue: savedModelRawValue) {
                selectedModel = savedModel
            }
            isInitialized = true

            // Cancel any previous streaming before loading new state
            aiManager.cancelCurrentRequest()

            aiManager.clearStaleDiffIfNeeded(forAssistantFileNamed: file.fileName)
            aiManager.persistInMemoryMessagesIfNeeded(model: selectedModel, fileName: file.fileName, fileContent: file.content ?? "")
            refreshHistory()
            restoreAssistantDraftIfNeeded()
        }
        .onChange(of: selectedModel) { _, newModel in
            // Save selected model to UserDefaults
            UserDefaults.standard.set(newModel.rawValue, forKey: "AIAssistant.selectedModel")
        }
        .onChange(of: file.id) { _, _ in
            aiManager.clearDiffSnapshotForAssistantFileChange()
        }
        .onDisappear {
            // Properly cancel requests and cleanup to prevent "Reporter disconnected" crashes
            aiManager.cancelCurrentRequest()
            aiManager.streamingContent = ""
            aiManager.streamingCode = nil
            aiManager.isGenerating = false
            saveAssistantDraft()
        }
        .onChange(of: aiManager.lastInteractionId) { _, _ in
            refreshHistory()
        }
        .onChange(of: aiManager.currentRole) { _, newRole in
            if lastObservedRole != newRole {
                lastObservedRole = newRole
                // Refresh the model selection when role changes
                if let savedModelRawValue = UserDefaults.standard.string(forKey: "AIAssistant.selectedModel"),
                   let savedModel = AIModel(rawValue: savedModelRawValue) {
                    selectedModel = savedModel
                }
                // Force refresh of assistant state from resolved routing
                let (_, modelId) = aiManager.resolveProviderAndModelForCurrentRole()
                if let newModel = AIModel(rawValue: modelId) {
                    selectedModel = newModel
                }
            }
        }
        .onChange(of: showingCustomRoutingConfig) { wasShowing, isShowing in
            if wasShowing && !isShowing {
                // Sheet just closed — force refresh of routing resolution
                let (_, modelId) = aiManager.resolveProviderAndModelForCurrentRole()
                if let newModel = AIModel(rawValue: modelId), newModel != selectedModel {
                    selectedModel = newModel
                }
                aiManager.objectWillChange.send()
            }
        }
    }
    
    // MARK: - Header View
    private var showCompactHeader: Bool {
        selectedTab != .history && scrollOffset < -140
    }

    private var assistantUsesLocalModelOnHTML: Bool {
        HTMLLocalContextSlicer.isHTMLFileName(file.fileName) && aiManager.roleProvider(for: aiManager.currentRole).isLocal
    }

    private var guidedHTMLRecommendationBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            guidedHTMLRecommendationContent
            
            guidedHTMLPipelineButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.blue.opacity(0.08))
    }
    
    private var guidedHTMLRecommendationContent: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "arrow.triangle.branch")
                .foregroundColor(.blue)
            VStack(alignment: .leading, spacing: 4) {
                Text("Guided HTML pipeline — default for on-device")
                    .font(.caption.weight(.semibold))
                Text(guidedHTMLRecommendationDescription)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
    
    private var guidedHTMLRecommendationDescription: String {
        "Use CSS → body → JS steps so Phi-3 never has to \"rewrite\" a huge file from a partial view. Chat below is fine for questions or very small pages (about \(HTMLLocalAssistantPolicy.smallHTMLByteThreshold / 1000) KB or less). Files over \(HTMLLocalAssistantPolicy.largeHTMLByteThreshold / 1000) KB open Guided automatically once per visit."
    }
    
    private var guidedHTMLPipelineButton: some View {
        Button(action: {
            guidedPipelineRunner.resetForNewRun()
            showingGuidedPipelineSheet = true
        }) {
            Text("Open Guided HTML pipeline")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
        .buttonStyle(.borderedProminent)
    }
    
    private var chromeView: some View {
        VStack(spacing: 0) {
            // Role/model/API row — not useful on History (logged rows already record model; change role in Chat).
            if selectedTab != .history {
                headerView
            } else {
                assistantHistoryTabHeaderStrip
            }

            Divider()
            
            // Context Panel (Collapsible)
            contextPanel

            if assistantUsesLocalModelOnHTML && showGuidedHTMLBanner {
                guidedHTMLRecommendationBanner
            }
            
            // Truncation Info Panel
            if let truncationInfo = aiManager.currentTruncationInfo {
                TruncationInfoView(truncationInfo: truncationInfo)
                    .padding(.horizontal)
                    .padding(.vertical, 4)
            }
            
            Divider()
            
            // Quick Actions
            quickActionsView
            
            Divider()
            
            // Tab Bar
            tabBarView
        }
        .frame(maxWidth: .infinity)
    }
    
    private var assistantHistoryTabHeaderStrip: some View {
        HStack(alignment: .center, spacing: 8) {
            Label("History", systemImage: "clock.arrow.circlepath")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .labelStyle(.titleAndIcon)
            Spacer(minLength: 8)
            Text("Switch to Chat to change role or model.")
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemGray6))
    }

    // MARK: - Header View (clean layout: role row, then model/API row to avoid overlap)
    private var headerView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Role:")
                    .font(.caption)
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
                .font(.caption)
                .labelsHidden()
                Spacer(minLength: 4)
            }
            
            HStack(spacing: 8) {
                Text(aiManager.assistantModelLine(for: aiManager.currentRole))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                apiKeyStatusView
            }
            
            if let warning = aiManager.headerWarning {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.caption2)
                    Text(warning)
                        .font(.caption2)
                        .foregroundColor(.orange)
                    Spacer()
                    Button("Fix in browser") {
                        if let provider = aiManager.fallbackProviderForBrowser {
                            let url = provider.apiKeyPageURL
                            DispatchQueue.main.async {
                                BrowserManager.shared.presentBrowserWithURL = url
                            }
                        }
                    }
                    .font(.caption2)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(6)
            }

            if let progress = aiManager.localModelDownloadProgress {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text(aiManager.localModelDownloadStatus ?? "Loading Phi-3 model…")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(Int(progress * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    ProgressView(value: progress)
                        .tint(.accentColor)
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.08))
                .cornerRadius(8)
            }
            if aiManager.localModelDownloadProgress == nil, let status = aiManager.localModelDownloadStatus, !status.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.caption)
                    Text(status)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .systemGray6))
    }
    
    private var compactHeaderView: some View {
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
            Text("· \(aiManager.assistantModelLine(for: aiManager.currentRole))")
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
            apiKeyStatusView
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemGray6).opacity(0.96))
        .overlay(Divider(), alignment: .bottom)
        .frame(maxWidth: .infinity)
    }

    private var apiKeyStatusView: some View {
        Group {
            let provider = aiManager.roleProvider(for: aiManager.currentRole)
            if provider.isLocal {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption2)
                    Text("On-Device")
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            } else if aiManager.getAPIKey(provider: provider) != nil {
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
    
    // MARK: - Context Panel (file + tokens; spaced from header to avoid overlap)
    private var contextPanel: some View {
        let provider = aiManager.roleProvider(for: aiManager.currentRole)
        let maxFileBudget = AIModel.phi3Local.maxFileContentTokens
        let fileTokens = provider.isLocal
            ? localContextFileTokens
            : aiManager.estimateFileTokens(file.content ?? "")
        let maxTokens = provider.isLocal
            ? maxFileBudget
            : aiManager.maxContextTokensForAssistantRole(aiManager.currentRole)
        let tokenPercentage = maxTokens > 0 ? min(Double(fileTokens) / Double(maxTokens), 1.0) : 0.0
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .foregroundColor(.secondary)
                    .font(.caption)
                Text(file.fileName)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0)
                
                Spacer(minLength: 8)
                
                HStack(spacing: 4) {
                    Text("\(fileTokens)/\(maxTokens)")
                        .font(.caption2)
                        .foregroundColor(tokenPercentage > 0.9 ? .red : .secondary)
                    ProgressView(value: tokenPercentage)
                        .frame(width: 56)
                        .tint(tokenPercentage > 0.9 ? .red : .blue)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemGray6).opacity(0.5))
        .task(id: "\(aiManager.currentRole.rawValue)|\(file.fileName)|\(file.content?.count ?? 0)|\(userInput)|\(provider.isLocal)") {
            guard provider.isLocal else {
                localContextFileTokens = 0
                return
            }
            let name = file.fileName
            let body = file.content ?? ""
            let prompt = userInput
            let budget = AIModel.phi3Local.maxFileContentTokens
            let tokens = await Task.detached(priority: .utility) {
                let slice: String
                if HTMLLocalContextSlicer.isHTMLFileName(name) {
                    slice = HTMLLocalContextSlicer.prepare(fileName: name, fileContent: body, userPrompt: prompt).contentForTruncation
                } else {
                    slice = body
                }
                let rough = max(1, slice.count / 4)
                return min(rough, budget)
            }.value
            localContextFileTokens = tokens
        }
    }
    
    // MARK: - Quick Actions
    private var quickActionsView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(AIAction.allCases, id: \.self) { action in
                    Button(action: {
                        selectedAction = action
                        userInput = action.prompt + " "
                        isInputFocused = true
                        selectedTab = .chat
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: action.icon)
                            Text(action.rawValue)
                        }
                        .font(.caption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            selectedAction == action
                                ? Color.blue.opacity(0.2)
                                : Color(uiColor: .systemGray5)
                        )
                        .foregroundColor(
                            selectedAction == action
                                ? .blue
                                : .primary
                        )
                        .cornerRadius(8)
                    }
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }
    
    // MARK: - Tab Bar
    private var tabBarView: some View {
        HStack(spacing: 0) {
            ForEach(AITab.allCases, id: \.self) { tab in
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
    
    // MARK: - Tab Content
    @ViewBuilder
    private var tabContentView: some View {
        switch selectedTab {
        case .chat:
            chatView
        case .diff:
            diffView
        case .preview:
            previewView
        case .history:
            historyView
        }
    }
    
    // MARK: - Chat View
    private var chatView: some View {
        ZStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    scrollOffsetReader
                    
                    chromeView
                        .padding(.bottom, 4)
                    
                    if aiManager.messages.isEmpty {
                        VStack(spacing: 8) {
                            Image("bird-icon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 20)
                                .font(.system(size: 40))
                                .foregroundColor(.blue.opacity(0.5))
                            Text("AI Coding Assistant")
                                .font(.headline)
                            Text("Ask me to generate, refactor, or explain code")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    }
                    
                ForEach(aiManager.messages) { message in
                    MessageBubble(message: message, file: file)
                }
                
                // Phase 3.1: Progressive streaming content
                if aiManager.isGenerating && (!aiManager.streamingContent.isEmpty || aiManager.streamingCode != nil) {
                    StreamingMessageBubble(
                        content: aiManager.streamingContent,
                        code: aiManager.streamingCode
                    )
                }
                }
                .padding()
            }
            .coordinateSpace(name: "aiScroll")
            .onPreferenceChange(ScrollOffsetPreferenceKey.self) { scrollOffset = $0 }
            .modifier(ScrollDismissesKeyboardIfAvailable())
            .onChange(of: scrollOffset) { _, newOffset in
                if newOffset < -24 {
                    isInputFocused = false
                }
            }
            
            if aiManager.isGenerating {
                Color.black.opacity(0.25)
                VStack(spacing: 16) {
                    GIFView(gifName: "bird-animation", width: 156, height: 156)
                    Text(
                        aiManager.agenticToolStatus
                            ?? (aiManager.streamingContent.isEmpty ? "Generating..." : "Streaming...")
                    )
                    .font(.headline)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    Button(action: { aiManager.cancelCurrentRequest() }) {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.circle.fill")
                            Text("Cancel")
                        }
                        .font(.headline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.red.opacity(0.85))
                        .cornerRadius(10)
                    }
                }
                .padding(24)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.55))
                )
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
        }
    }
    
    // MARK: - Diff View
    private var diffView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                scrollOffsetReader
                
                chromeView
                    .padding(.bottom, 4)
                
                if let block = aiManager.localHTMLFullFileApplyBlockedReason, !block.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "hand.raised.fill")
                                .foregroundColor(.orange)
                            Text(block)
                                .font(.caption)
                                .foregroundColor(.primary)
                        }
                        .padding(10)
                        .background(Color.orange.opacity(0.12))
                        .cornerRadius(10)
                        blockedManualInstructionsView
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                } else if let aiCode = aiManager.lastCodeSuggestion {
                    VStack(alignment: .leading, spacing: 10) {
                        Button(action: applyAICode) {
                            Label("Apply to editor", systemImage: "arrow.down.doc")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityHint("Writes the AI version to disk and refreshes the preview. Editor tab syncs when open.")
                        Text("Writes to the file on disk and reloads the preview. Open Editor to inspect; use Save only if you edit further.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        HStack {
                            Picker("Diff", selection: $diffDisplayMode) {
                                ForEach(DiffDisplayMode.allCases, id: \.self) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 200)
                            Spacer()
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Original")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text("Snapshot from when you sent this request")
                                        .font(.caption2)
                                        .foregroundColor(.secondary.opacity(0.85))
                                }
                                Button(action: {
                                    UIPasteboard.general.string = diffBaselineContent
                                }) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                        .foregroundColor(.blue)
                                }
                            }
                            HStack {
                                Text("AI Generated")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Button(action: {
                                    UIPasteboard.general.string = aiCode
                                }) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                        .foregroundColor(.blue)
                                }
                            }
                        }
                    }
                    .padding()
                    .background(Color(uiColor: .systemGray6))
                    
                    if diffDisplayMode == .unified {
                        UnifiedDiffView(original: diffBaselineContent, revised: aiCode)
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            LineNumberedCodeView(code: diffBaselineContent)
                                .frame(maxWidth: .infinity)
                                .background(Color(uiColor: .systemGray6).opacity(0.3))
                            Divider()
                            LineNumberedCodeView(code: aiCode)
                                .frame(maxWidth: .infinity)
                                .background(Color.green.opacity(0.1))
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 40))
                            .foregroundColor(.blue.opacity(0.5))
                        Text("No changes to compare")
                            .font(.headline)
                        Text("Generate code first to see the diff")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 40)
                }
            }
        }
        .coordinateSpace(name: "aiScroll")
        .onPreferenceChange(ScrollOffsetPreferenceKey.self) { scrollOffset = $0 }
    }

    @ViewBuilder
    private var blockedManualInstructionsView: some View {
        if HTMLLocalContextSlicer.isHTMLFileName(file.fileName) {
            Text("Manual insertion sections (HTML)")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            manualSectionCard(
                title: "BODY fragment",
                target: "`<!-- pv:pipeline:body --> ... <!-- /pv:pipeline:body -->` (auto-create under `<body>` if missing)",
                instruction: "Insert control markup only (no `<html>` / `<!DOCTYPE>` wrapper)."
            )
            manualSectionCard(
                title: "CSS rules",
                target: "`<style id=\"pv-pipeline-theme\">` (create before `</head>` if missing)",
                instruction: "Paste theme/toggle styles only (no `<style>` wrapper needed)."
            )
            manualSectionCard(
                title: "JavaScript",
                target: "`<script id=\"pv-pipeline-script\">` before `</body>` (create if missing)",
                instruction: "Paste toggle behavior only (no `<script>` wrapper needed)."
            )
        } else {
            Text("Manual patch block")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            Text("Auto-apply is off for this on-device Phi-3 reply due to incomplete context. Apply changes manually from the suggested block below.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }

        if let suggested = latestResponseText, !suggested.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Suggested content from this reply")
                .font(.caption.weight(.semibold))
                .padding(.top, 4)
            AICodeBlock(code: suggested)
        }
    }

    private func manualSectionCard(title: String, target: String, instruction: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
            Text("Target: \(target)")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(instruction)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color(uiColor: .systemGray6))
        .cornerRadius(10)
    }
    
    // MARK: - Preview View
    private var previewView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                scrollOffsetReader
                
                chromeView
                    .padding(.bottom, 4)
                
                if let aiCode = latestResponseText {
                    Text("Preview")
                        .font(.headline)
                        .padding(.horizontal)
                        .padding(.top)
                    
                    AICodeBlock(code: aiCode)
                        .padding(.horizontal)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "eye")
                            .font(.system(size: 40))
                            .foregroundColor(.blue.opacity(0.5))
                        Text("No preview available")
                            .font(.headline)
                        Text("Generate code first to see preview")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
            }
        }
        .coordinateSpace(name: "aiScroll")
        .onPreferenceChange(ScrollOffsetPreferenceKey.self) { scrollOffset = $0 }
    }
    
    // MARK: - History View (Phase 3.3: sessions, search, load)
    private var historyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                scrollOffsetReader
                
                chromeView
                    .padding(.bottom, 4)
                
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
        .coordinateSpace(name: "aiScroll")
        .onPreferenceChange(ScrollOffsetPreferenceKey.self) { scrollOffset = $0 }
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
            }
            .padding(.horizontal)
        }
    }
    
    private var scrollOffsetReader: some View {
        GeometryReader { proxy in
            Color.clear
                .preference(key: ScrollOffsetPreferenceKey.self, value: proxy.frame(in: .named("aiScroll")).minY)
        }
        .frame(height: 0)
    }
    
    // MARK: - Input Area
    @State private var wantsInputFocus = false

    private var inputAreaView: some View {
        let expanded = isInputFocused || !userInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                PlaceholderTextEditor(
                    text: $userInput,
                    placeholder: "Ask AI to generate or refactor code...",
                    minHeight: expanded ? 36 : 0,
                    maxHeight: expanded ? 100 : 0
                )
                .focused($isInputFocused)
                .frame(height: expanded ? nil : 0)
                .clipped()
                .onChange(of: wantsInputFocus) { _, wants in
                    if wants {
                        wantsInputFocus = false
                        isInputFocused = true
                    }
                }

                if expanded {
                    Button(action: sendMessage) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundColor(userInput.isEmpty ? .gray : .blue)
                    }
                    .disabled(userInput.isEmpty)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, expanded ? 8 : 0)
            .frame(height: expanded ? nil : 0)
            .clipped()

            if !expanded {
                Button { wantsInputFocus = true } label: {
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
        .animation(.easeOut(duration: 0.2), value: isInputFocused)
    }
    
    // MARK: - Status Bar
    private var statusBarView: some View {
        HStack {
            // Rate Limit
            HStack(spacing: 4) {
                Image(systemName: "gauge")
                    .font(.caption2)
                Text("\(aiManager.rateLimitRemaining)/\(aiManager.rateLimitTotal)")
                    .font(.caption2)
            }
            .foregroundColor(aiManager.rateLimitRemaining < 10 ? .red : .secondary)
            
            Divider()
                .frame(height: 12)
            
            // Session Tokens
            HStack(spacing: 4) {
                Image(systemName: "number")
                    .font(.caption2)
                Text("\(aiManager.sessionTokenCount) tokens")
                    .font(.caption2)
            }
            .foregroundColor(.secondary)
            
            Divider()
                .frame(height: 12)
            
            // Session Cost
            HStack(spacing: 4) {
                Image(systemName: "dollarsign.circle")
                    .font(.caption2)
                Text("$\(String(format: "%.4f", aiManager.sessionCost))")
                    .font(.caption2)
            }
            .foregroundColor(.secondary)
            
            Spacer()
            
            // Last usage
            if let usage = aiManager.lastUsage {
                HStack(spacing: 4) {
                    Text("Last: \(usage.totalTokens) tokens")
                        .font(.caption2)
                    if let cost = usage.cost {
                        Text("• $\(String(format: "%.4f", cost))")
                            .font(.caption2)
                    } else {
                        Text("• Free")
                            .font(.caption2)
                            .foregroundColor(.green)
                    }
                }
                .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemGray6))
        .font(.caption2)
    }
    
    // MARK: - Functions
    
    /// Left side of Diff: full file as it was when the current `lastCodeSuggestion` was generated (falls back to disk if needed).
    private var diffBaselineContent: String {
        if let b = aiManager.lastDiffBaselineContent, !b.isEmpty {
            return b
        }
        return file.content ?? ""
    }
    
    private var latestResponseText: String? {
        if let code = aiManager.lastCodeSuggestion,
           !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return code
        }
        if let lastAI = aiManager.messages.last(where: { !$0.isUser }) {
            if let c = lastAI.code?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
                return c
            }
            let t = lastAI.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
        return nil
    }
    
    private func refreshHistory() {
        historyInteractions = logger.getAllInteractions()
        historySessions = logger.getAllSessions()
    }
    
    private func assistantDraftStorageKey() -> String {
        let safe = file.fileName.replacingOccurrences(of: "/", with: "_")
        return "AIAssistantDraft.\(safe)"
    }
    
    private func restoreAssistantDraftIfNeeded() {
        let key = assistantDraftStorageKey()
        guard userInput.isEmpty,
              let saved = UserDefaults.standard.string(forKey: key),
              !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        userInput = saved
    }
    
    private func saveAssistantDraft() {
        UserDefaults.standard.set(userInput, forKey: assistantDraftStorageKey())
    }
    
    private var filteredHistory: [AIInteraction] {
        guard !historySearchText.trimmingCharacters(in: .whitespaces).isEmpty else { return historyInteractions }
        return logger.searchInteractions(query: historySearchText)
    }
    
    private func loadSession(_ sessionId: String) {
        let interactions = logger.getInteractions(sessionId: sessionId)
        guard !interactions.isEmpty else { return }
        aiManager.loadSession(interactions: interactions, fileName: file.fileName)
        selectedTab = .chat
    }
    
    private func sendMessage() {
        guard !userInput.isEmpty else { return }
        
        let prompt = userInput
        userInput = ""
        saveAssistantDraft()
        selectedAction = nil
        
        aiManager.sendRequestWithRole(
            prompt: prompt,
            fileContent: file.content ?? "",
            fileName: file.fileName
        ) { result in
            switch result {
            case .success:
                // Auto-switch to diff view if code was generated
                if aiManager.lastCodeSuggestion != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        selectedTab = .diff
                    }
                }
            case .failure(let error):
                let errorMessage = AIMessage(
                    content: "Error: \(error.localizedDescription)",
                    code: nil,
                    isUser: false,
                    timestamp: Date()
                )
                DispatchQueue.main.async {
                    aiManager.messages.append(errorMessage)
                }
            }
        }
    }
    
    private func applyAICode() {
        guard let raw = aiManager.lastCodeSuggestion?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return }
        if let reason = aiManager.localHTMLFullFileApplyBlockedReason, !reason.isEmpty {
            applyWholeFileBlockedAlertText = reason
            showApplyWholeFileBlockedAlert = true
            return
        }
        let code = AIApplySuggestion.sanitizeCodeForFileApply(raw, fileName: file.fileName)
        guard !code.isEmpty else { return }
        // Persist first so Preview (no CodeEditorView in hierarchy) still updates; WebView listens for FileContentUpdated.
        HTMLFileManager.shared.updateFileContent(file: file, content: code, recordAIApplyUndoSnapshot: true)
        NotificationCenter.default.post(
            name: NSNotification.Name("ApplyAICode"),
            object: nil,
            userInfo: ["code": code, "fileName": file.fileName, "fileId": file.id.uuidString]
        )
    }
}

// Phase 3.3: Single interaction row for history search results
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

// Phase 3.1: Bubble showing live streaming content and partial code
private struct StreamingMessageBubble: View {
    let content: String
    let code: String?
    
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 4) {
            if !content.isEmpty {
                Text(content + "▌")
                    .font(.body)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .systemGray5))
                    .cornerRadius(12)
            }
            if let code = code, !code.isEmpty {
                AICodeBlock(code: code)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
        }
    }
}

// MARK: - Phase 3.2 Unified diff with collapsible sections and word-level highlighting
struct DiffSegment: Identifiable {
    let id = UUID()
    let kind: Kind
    enum Kind {
        case unchanged([String])
        case removed([String])
        case added([String])
    }
    var isUnchanged: Bool {
        if case .unchanged = kind { return true }
        return false
    }
    var unchangedLines: [String] {
        if case .unchanged(let lines) = kind { return lines }
        return []
    }
    var removedLines: [String] {
        if case .removed(let lines) = kind { return lines }
        return []
    }
    var addedLines: [String] {
        if case .added(let lines) = kind { return lines }
        return []
    }
}

private func computeLineDiff(original: String, revised: String) -> [DiffSegment] {
    let a = original.components(separatedBy: .newlines)
    let b = revised.components(separatedBy: .newlines)
    var result: [DiffSegment] = []
    var i = 0, j = 0
    while i < a.count || j < b.count {
        if i < a.count && j < b.count && a[i] == b[j] {
            var unchanged: [String] = []
            while i < a.count && j < b.count && a[i] == b[j] {
                unchanged.append(a[i])
                i += 1
                j += 1
            }
            result.append(DiffSegment(kind: .unchanged(unchanged)))
            continue
        }
        var removed: [String] = []
        var added: [String] = []
        while i < a.count && (j >= b.count || a[i] != b[j]) {
            removed.append(a[i])
            i += 1
        }
        while j < b.count && (i >= a.count || a[i] != b[j]) {
            added.append(b[j])
            j += 1
        }
        if !removed.isEmpty { result.append(DiffSegment(kind: .removed(removed))) }
        if !added.isEmpty { result.append(DiffSegment(kind: .added(added))) }
    }
    return result
}

private func wordDiff(_ oldLine: String, _ newLine: String) -> (removed: [(String, Bool)], added: [(String, Bool)]) {
    let o = oldLine.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    let n = newLine.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    var removed: [(String, Bool)] = []
    var added: [(String, Bool)] = []
    var i = 0, j = 0
    while i < o.count || j < n.count {
        if i < o.count && j < n.count && o[i] == n[j] {
            removed.append((o[i], false))
            added.append((n[j], false))
            i += 1
            j += 1
        } else if j < n.count && (i >= o.count || (i < o.count && j + 1 < n.count && o[i] != n[j] && n[j + 1] == o[i])) {
            added.append((n[j], true))
            j += 1
        } else if i < o.count {
            removed.append((o[i], true))
            i += 1
        } else if j < n.count {
            added.append((n[j], true))
            j += 1
        }
    }
    return (removed, added)
}

private struct UnifiedDiffView: View {
    let original: String
    let revised: String
    private let segments: [DiffSegment]
    @State private var collapsedSegments: Set<UUID> = []
    private let collapseThreshold = 4
    
    init(original: String, revised: String) {
        self.original = original
        self.revised = revised
        self.segments = computeLineDiff(original: original, revised: revised)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(segments) { seg in
                segmentView(seg)
            }
        }
        .font(.system(.caption, design: .monospaced))
    }
    
    @ViewBuilder private func segmentView(_ seg: DiffSegment) -> some View {
        switch seg.kind {
        case .unchanged(let lines):
            if lines.count > collapseThreshold {
                CollapsibleUnchangedView(
                    segmentId: seg.id,
                    lines: lines,
                    isCollapsed: collapsedSegments.contains(seg.id),
                    toggle: {
                        if collapsedSegments.contains(seg.id) {
                            collapsedSegments.remove(seg.id)
                        } else {
                            collapsedSegments.insert(seg.id)
                        }
                    }
                )
            } else {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(" \(line)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(uiColor: .systemGray6).opacity(0.3))
                }
            }
        case .removed(let lines):
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text("−\(line)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .foregroundColor(.red)
                    .background(Color.red.opacity(0.12))
            }
        case .added(let lines):
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text("+\(line)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .foregroundColor(.green)
                    .background(Color.green.opacity(0.12))
            }
        }
    }
}

private struct CollapsibleUnchangedView: View {
    let segmentId: UUID
    let lines: [String]
    let isCollapsed: Bool
    let toggle: () -> Void
    
    var body: some View {
        Group {
            if isCollapsed {
                Button(action: toggle) {
                    HStack {
                        Image(systemName: "chevron.right")
                        Text("\(lines.count) unchanged lines")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color(uiColor: .systemGray6).opacity(0.5))
                }
                .buttonStyle(.plain)
            } else {
                Button(action: toggle) {
                    HStack {
                        Image(systemName: "chevron.down")
                        Text("Collapse \(lines.count) unchanged lines")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
                .buttonStyle(.plain)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(" \(line)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(uiColor: .systemGray6).opacity(0.3))
                }
            }
        }
    }
}

// MARK: - Supporting Views
private struct ScrollDismissesKeyboardIfAvailable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollDismissesKeyboard(.interactively)
        } else {
            content
        }
    }
}

private struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct MessageBubble: View {
    let message: AIMessage
    let file: HTMLFile
    @StateObject private var aiManager = AIManager.shared
    @State private var selectedQuality: AIQualityScorer.QualityScore? = nil
    
    private var isError: Bool {
        message.content.hasPrefix("Error:") || 
        message.content.hasPrefix("Rate limit") || 
        message.content.hasPrefix("Invalid API") ||
        message.content.hasPrefix("Empty response")
    }
    
    var body: some View {
        HStack {
            if message.isUser {
                Spacer()
            }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                if !message.content.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        if message.isAgentAction {
                            Image(systemName: "hammer.fill")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        if isError {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                                .font(.caption)
                        }
                        Text(message.content)
                            .font(message.isAgentAction ? .caption : .body)
                            .padding(12)
                            .background(
                                isError
                                    ? Color.red.opacity(0.1)
                                    : (message.isUser
                                        ? Color.blue.opacity(0.2)
                                        : (message.isAgentAction ? Color(uiColor: .systemGray6) : Color(uiColor: .systemGray5)))
                            )
                            .foregroundColor(isError ? .red : (message.isAgentAction ? .secondary : .primary))
                            .cornerRadius(12)
                    }
                }
                
                if let code = message.code {
                    AICodeBlock(code: code)
                }
                
                if !message.isUser, let codeToApply = codeForApply, !shouldHideApplyForBlockedLocalHTML {
                    Button(action: { applyCode(codeToApply) }) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.doc")
                                .font(.caption)
                            Text("Apply to editor")
                                .font(.caption2)
                        }
                        .foregroundColor(.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(6)
                    }
                    .accessibilityHint("Writes this text to the file on disk and syncs the editor if it is open.")
                }
                
                // Quality scoring (only for final AI replies, not tool action rows)
                if !message.isUser, !message.isAgentAction, let interactionId = aiManager.lastInteractionId {
                    HStack(spacing: 8) {
                        Text("Rate:")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        ForEach(AIQualityScorer.QualityScore.allCases, id: \.self) { score in
                            Button(action: {
                                selectedQuality = score
                                aiManager.rateQuality(interactionId: interactionId, score: score)
                            }) {
                                Image(systemName: score.icon)
                                    .font(.caption)
                                    .foregroundColor(selectedQuality == score ? scoreColor(score) : .gray)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity * 0.75, alignment: message.isUser ? .trailing : .leading)
            if !message.isUser {
                Spacer()
            }
        }
    }

    private var codeForApply: String? {
        AIApplySuggestion.textForApply(
            code: message.code,
            content: message.content,
            fileName: file.fileName,
            baselineFullFile: file.content
        )
    }

    /// Matches the blocked “last suggestion” path so chat doesn’t expose a second Apply for the same unsafe reply.
    private var shouldHideApplyForBlockedLocalHTML: Bool {
        guard HTMLLocalContextSlicer.isHTMLFileName(file.fileName) else { return false }
        guard aiManager.roleProvider(for: aiManager.currentRole).isLocal else { return false }
        guard let reason = aiManager.localHTMLFullFileApplyBlockedReason, !reason.isEmpty else { return false }
        guard let lastAI = aiManager.messages.last(where: { !$0.isUser }) else { return false }
        return lastAI.id == message.id
    }
    
    private func applyCode(_ code: String) {
        if shouldHideApplyForBlockedLocalHTML { return }

        // Language-mismatch guard: if the model returned a scripting code block
        // for a plain-text/markdown file it produced an explanatory "how-to" snippet
        // rather than a direct edit. Surface a warning and skip applying.
        // Uses a line-scan (fraction of code-like lines) rather than a first-line
        // prefix check so responses that start with a comment or blank line are caught too.
        let targetExt = (file.fileName as NSString).pathExtension.lowercased()
        let nonCodeExts: Set<String> = ["md", "txt", "markdown", "text", "rst"]
        if nonCodeExts.contains(targetExt) && Self.looksLikeScriptingCode(code) {
            DispatchQueue.main.async {
                let warn = AIMessage(
                    content: "⚠️ The model returned scripting code instead of a direct text edit for '\(self.file.fileName)'. Try rephrasing, e.g. \"Append the following line to the end of \(self.file.fileName): <text>\"",
                    code: nil,
                    isUser: false,
                    timestamp: Date()
                )
                AIManager.shared.messages.append(warn)
            }
            return
        }

        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()
        let cleaned = AIApplySuggestion.sanitizeCodeForFileApply(code, fileName: file.fileName)
        guard !cleaned.isEmpty else { return }
        HTMLFileManager.shared.updateFileContent(file: file, content: cleaned, recordAIApplyUndoSnapshot: true)
        NotificationCenter.default.post(
            name: NSNotification.Name("ApplyAICode"),
            object: nil,
            userInfo: ["code": cleaned, "fileName": file.fileName, "fileId": file.id.uuidString]
        )
    }
    
    /// Line-scan heuristic: returns true when >40% of non-empty, non-comment lines
    /// look like code statements. More reliable than a first-line prefix check because
    /// model output often starts with a comment or a blank line before the actual code.
    private static func looksLikeScriptingCode(_ text: String) -> Bool {
        let lines = text.components(separatedBy: "\n")
        let nonEmpty = lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("//") && !$0.hasPrefix("--") }
        guard nonEmpty.count >= 2 else { return false }

        // Patterns that strongly indicate a scripting statement rather than prose.
        let scriptingPatterns: [String] = [
            "const ", "let ", "var ", "function ", "def ", "class ",
            "import ", "export ", "require(", "module.",
            "#!/", "echo ", "printf ", "chmod ", "grep ", "sed ",
            "if [", "if (", "elif ", "else {", "} else",
            "return ", "throw ", "await ", "async ",
            "console.", "print(", "println(",
            "= function", "=> {", "() =>",
            ".then(", ".catch(", "new Promise",
        ]

        let codeLineCount = nonEmpty.filter { line in
            scriptingPatterns.contains { line.hasPrefix($0) || line.contains($0) }
        }.count

        let ratio = Double(codeLineCount) / Double(nonEmpty.count)
        return ratio > 0.40
    }

    private func scoreColor(_ score: AIQualityScorer.QualityScore) -> Color {
        switch score {
        case .good: return .green
        case .review: return .orange
        case .poor: return .red
        }
    }
}

struct AICodeBlock: View {
    let code: String
    @State private var showingCopyConfirmation = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Spacer()
                Button(action: {
                    UIPasteboard.general.string = code
                    showingCopyConfirmation = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        showingCopyConfirmation = false
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: showingCopyConfirmation ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                        Text(showingCopyConfirmation ? "Copied!" : "Copy")
                            .font(.caption2)
                    }
                    .foregroundColor(.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(6)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
            
            SelectableCodeView(code: code)
                .frame(maxHeight: 200)
        }
    }
}

// Selectable code view component for chat
struct SelectableCodeView: UIViewRepresentable {
    let code: String
    
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.text = code
        textView.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.backgroundColor = UIColor.systemGray6
        textView.isEditable = false
        textView.isSelectable = true
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        textView.layer.cornerRadius = 8
        textView.showsVerticalScrollIndicator = true
        textView.showsHorizontalScrollIndicator = true
        return textView
    }
    
    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != code {
            uiView.text = code
        }
    }
}

// Line-numbered code view for diff display with selectable text
struct LineNumberedCodeView: UIViewRepresentable {
    let code: String
    
    func makeUIView(context: Context) -> LineNumberedCodeTextView {
        let view = LineNumberedCodeTextView()
        view.code = code
        return view
    }
    
    func updateUIView(_ uiView: LineNumberedCodeTextView, context: Context) {
        if uiView.code != code {
            uiView.code = code
        }
    }
}

// UIKit view for line-numbered selectable code
class LineNumberedCodeTextView: UIView {
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let lineNumberView = UITextView()
    private let codeTextView = UITextView()
    
    var code: String = "" {
        didSet {
            updateCode()
        }
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    private func setup() {
        // Scroll view
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsHorizontalScrollIndicator = true
        scrollView.showsVerticalScrollIndicator = true
        addSubview(scrollView)
        
        // Content view
        contentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentView)
        
        // Line number view
        lineNumberView.translatesAutoresizingMaskIntoConstraints = false
        lineNumberView.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        lineNumberView.textColor = .secondaryLabel
        lineNumberView.backgroundColor = UIColor.systemGray6.withAlphaComponent(0.5)
        lineNumberView.isEditable = false
        lineNumberView.isSelectable = false
        lineNumberView.textAlignment = .right
        lineNumberView.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 8)
        lineNumberView.showsVerticalScrollIndicator = false
        lineNumberView.showsHorizontalScrollIndicator = false
        contentView.addSubview(lineNumberView)
        
        // Code text view (selectable)
        codeTextView.translatesAutoresizingMaskIntoConstraints = false
        codeTextView.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        codeTextView.backgroundColor = .clear
        codeTextView.textColor = .label
        codeTextView.isEditable = false
        codeTextView.isSelectable = true
        codeTextView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        codeTextView.showsVerticalScrollIndicator = false
        codeTextView.showsHorizontalScrollIndicator = false
        contentView.addSubview(codeTextView)
        
        // Sync scrolling
        scrollView.delegate = self
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            contentView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentView.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.widthAnchor),
            
            lineNumberView.topAnchor.constraint(equalTo: contentView.topAnchor),
            lineNumberView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            lineNumberView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            lineNumberView.widthAnchor.constraint(equalToConstant: 50),
            
            codeTextView.topAnchor.constraint(equalTo: contentView.topAnchor),
            codeTextView.leadingAnchor.constraint(equalTo: lineNumberView.trailingAnchor),
            codeTextView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            codeTextView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            codeTextView.heightAnchor.constraint(equalTo: lineNumberView.heightAnchor)
        ])
    }
    
    private func updateCode() {
        let lines = code.components(separatedBy: .newlines)
        let lineNumbers = (1...lines.count).map { String($0) }.joined(separator: "\n")
        
        lineNumberView.text = lineNumbers
        codeTextView.text = code
        
        // Sync content size
        DispatchQueue.main.async {
            let maxHeight = max(self.lineNumberView.contentSize.height, self.codeTextView.contentSize.height)
            self.contentView.frame.size.height = maxHeight
        }
    }
}

extension LineNumberedCodeTextView: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // Sync line number scrolling with code scrolling
        lineNumberView.contentOffset = codeTextView.contentOffset
    }
}

// APIKeyConfigView (the single-model "Configure API Key" lightbox) has been deleted.
// It saved keys to the per-model Keychain namespace ("apiKey_<modelRawValue>") while
// AIProvidersSettingsView saves keys to the per-provider/slot namespace — so keys
// set in the old lightbox were invisible to the role-routing path that reads provider
// keys. Both surfaces (AI Assistant overflow menu + AI Studio "..." menu) now present
// AIProvidersSettingsView, the single source of truth for provider/key configuration.

// iOS 15 compatible TextEditor with placeholder
struct PlaceholderTextEditor: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let minHeight: CGFloat
    let maxHeight: CGFloat
    
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.font = UIFont.systemFont(ofSize: 17)
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 4)
        textView.delegate = context.coordinator
        textView.layer.cornerRadius = 8
        textView.layer.borderWidth = 1
        textView.layer.borderColor = UIColor.separator.cgColor
        return textView
    }
    
    func updateUIView(_ textView: UITextView, context: Context) {
        if textView.text != text && textView.text != placeholder {
            textView.text = text
        }
        context.coordinator.updatePlaceholder(textView: textView)
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UITextViewDelegate {
        let parent: PlaceholderTextEditor
        
        init(_ parent: PlaceholderTextEditor) {
            self.parent = parent
        }
        
        func textViewDidChange(_ textView: UITextView) {
            if textView.text != parent.placeholder {
                parent.text = textView.text
            }
            updatePlaceholder(textView: textView)
        }
        
        func updatePlaceholder(textView: UITextView) {
            if parent.text.isEmpty && !textView.isFirstResponder {
                textView.text = parent.placeholder
                textView.textColor = UIColor.placeholderText
            } else if textView.text == parent.placeholder {
                textView.text = ""
                textView.textColor = UIColor.label
            } else {
                textView.textColor = UIColor.label
            }
        }
        
        func textViewDidBeginEditing(_ textView: UITextView) {
            if textView.text == parent.placeholder {
                textView.text = ""
                textView.textColor = UIColor.label
            }
        }
        
        func textViewDidEndEditing(_ textView: UITextView) {
            if textView.text.isEmpty {
                textView.text = parent.placeholder
                textView.textColor = UIColor.placeholderText
            }
        }
    }
}

// MARK: - Export Interactions View
struct ExportInteractionsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var logger = AIInteractionLogger.shared
    @State private var exportURL: URL? = nil
    @State private var showingShareSheet = false
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Text("Export AI Interactions")
                    .font(.headline)
                    .padding(.top)
                
                Text("Export all AI interactions and file copies for data retention.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                
                let interactions = logger.getAllInteractions()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Total Interactions:")
                            .font(.caption)
                        Spacer()
                        Text("\(interactions.count)")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    
                    HStack {
                        Text("File Copies:")
                            .font(.caption)
                        Spacer()
                        Text("\(interactions.count)")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                }
                .padding()
                .background(Color(uiColor: .systemGray6))
                .cornerRadius(8)
                .padding(.horizontal)
                
                Button(action: {
                    exportURL = logger.exportAllInteractions()
                    if exportURL != nil {
                        showingShareSheet = true
                    }
                }) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Export All Interactions")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .cornerRadius(10)
                }
                .padding(.horizontal)
                
                Spacer()
            }
            .navigationTitle("Export Data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                if let url = exportURL {
                    ShareSheet(items: [url])
                }
            }
        }
    }
}

// MARK: - Guided HTML pipeline (pre-flight plan + Phi multi-step inject)

private struct GuidedHTMLPipelinePlanView: View {
    @ObservedObject var file: HTMLFile
    var fileManager: HTMLFileManager
    @ObservedObject var aiManager: AIManager
    @ObservedObject var runner: LocalPhiGuidedHTMLPipelineRunner
    @Binding var isPresented: Bool
    /// After a successful merge, switch parent assistant to Diff so baseline vs merged is visible.
    var onPipelineSuccessNavigateToDiff: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var preset: GuidedPipelinePreset = .full
    @State private var userGoal: String = ""

    var body: some View {
        NavigationView {
            ScrollViewReader { scrollProxy in
                Form {
                    Section {
                        Picker("Mode", selection: $preset) {
                            ForEach(GuidedPipelinePreset.allCases) { p in
                                Text(p.rawValue).tag(p)
                            }
                        }
                        .pickerStyle(.inline)
                        if let note = preset.limitationNote {
                            Text(note)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } header: {
                        Text("Preset (not editable)")
                    }

                    Section {
                        ForEach(Array(preset.projectedStepDescriptions.enumerated()), id: \.offset) { idx, line in
                            HStack(alignment: .top, spacing: 8) {
                                if runner.isRunning, runner.progressStep > 0, runner.progressTotal > 0 {
                                    Image(systemName: idx + 1 < runner.progressStep ? "checkmark.circle.fill" : (idx + 1 == runner.progressStep ? "circle.fill" : "circle"))
                                        .foregroundColor(idx + 1 <= runner.progressStep ? Color.accentColor : .secondary)
                                        .font(.caption)
                                }
                                Text(line)
                                    .font(.caption)
                                    .foregroundColor(.primary)
                                }
                        }
                    } header: {
                        Text("Projected steps")
                    } footer: {
                        Text("Review only — cancel to avoid using on-device compute. Uses Phi-3 with injection (not full-file replace).")
                            .font(.caption2)
                    }

                    Section {
                        TextField("Optional goal (e.g. light theme + top-left toggle)", text: $userGoal, axis: .vertical)
                            .lineLimit(2...5)
                    } header: {
                        Text("Your wording")
                    }

                    if let summary = runner.lastSummary {
                        Section {
                            Text(summary)
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    }
                    if let err = runner.lastError {
                        Section {
                            Text(err)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }

                    if #unavailable(iOS 18.0) {
                        Section {
                            Text("Guided pipeline requires iOS 18 or later (on-device Phi-3).")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }

                    Section {
                        Color.clear
                            .frame(height: 1)
                            .id("guidedPipelineScrollAnchor")
                            .accessibilityHidden(true)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                .onChange(of: runner.statusLine) { _, _ in
                    scrollGuidedFormToBottom(scrollProxy)
                }
                .onChange(of: runner.isRunning) { _, isRunning in
                    if isRunning { scrollGuidedFormToBottom(scrollProxy) }
                }
                .onChange(of: runner.progressStep) { _, _ in
                    scrollGuidedFormToBottom(scrollProxy)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                guidedPipelineBottomBar
            }
            .navigationTitle("Guided pipeline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        runner.cancel()
                        dismiss()
                    }
                }
            }
        }
    }

    private var guidedPipelineBottomBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if runner.isRunning {
                HStack(alignment: .top, spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 4) {
                        if runner.progressTotal > 0, runner.progressStep > 0 {
                            Text("Step \(runner.progressStep) / \(runner.progressTotal)")
                                .font(.subheadline.weight(.semibold))
                        }
                        Text(runner.statusLine.isEmpty ? "Starting…" : runner.statusLine)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: startGuidedPipeline) {
                Text(runner.isRunning ? "Running…" : "Run")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(runner.isRunning || isGuidedPipelineRunDisabled)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    private func startGuidedPipeline() {
        runner.run(
            preset: preset,
            userGoal: userGoal,
            file: file,
            fileManager: fileManager,
            onWritten: {},
            onSuccessMergedHTML: { baseline, merged in
                Task { @MainActor in
                    aiManager.registerGuidedPipelineMerge(
                        baselineHTML: baseline,
                        mergedHTML: merged,
                        fileName: file.fileName
                    )
                }
            },
            completion: { ok in
                if ok, let text = runner.lastSummary {
                    let msg = AIMessage(
                        content: "Guided pipeline: \(text)",
                        code: nil,
                        isUser: false,
                        timestamp: Date()
                    )
                    aiManager.messages.append(msg)
                    onPipelineSuccessNavigateToDiff?()
                    dismiss()
                }
            }
        )
    }

    private func scrollGuidedFormToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.28)) {
                proxy.scrollTo("guidedPipelineScrollAnchor", anchor: .bottom)
            }
        }
    }

    private var isGuidedPipelineRunDisabled: Bool {
        if #unavailable(iOS 18.0) { return true }
        return false
    }
}

// MARK: - GIF View Component
// GIFView is defined in AnimatedGIFView.swift to avoid duplication
