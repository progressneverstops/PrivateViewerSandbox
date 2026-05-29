//
//  AIProvidersSettingsView.swift
//  Private Viewer
//
//  Hybrid Tabbed + Visual Flow AI configuration (Mockup 1 × 4).
//  Three tabs: Providers (visual grid + key entry), Roles (flow diagram),
//  OpenRouter (dedicated hub with model browsing & favorites).
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Favorite Models Persistence

final class FavoriteModelsStore: ObservableObject {
    static let shared = FavoriteModelsStore()
    private let key = "AI.favoriteModelSlugs"

    @Published var slugs: Set<String> {
        didSet { UserDefaults.standard.set(Array(slugs), forKey: key) }
    }

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: key) ?? []
        self.slugs = Set(saved)
    }

    func toggle(_ slug: String) {
        if slugs.contains(slug) { slugs.remove(slug) } else { slugs.insert(slug) }
    }
    func isFavorite(_ slug: String) -> Bool { slugs.contains(slug) }
}

// MARK: - Main View

struct AIProvidersSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var aiManager = AIManager.shared
    @StateObject private var favorites = FavoriteModelsStore.shared
    @AppStorage("AI.allowFreeFallback") private var allowFreeFallback: Bool = true

    @State private var selectedTab: ConfigTab = .providers
    @State private var expandedProvider: AIProvider? = nil
    @State private var showProfileImporter = false
    @State private var showProfileShare = false
    @State private var profileExportURL: URL?
    @State private var profileImportExportError: String?

    enum ConfigTab: String, CaseIterable {
        case providers = "Providers"
        case roles = "Roles"
        case onDeviceModels = "On-Device Models"
    }

    /// Providers shown in the visual grid & key-entry list (no Replicate/Tabnine).
    private var directProviders: [AIProvider] {
        [.mistral, .googleGemini, .openAI, .anthropic, .huggingFace]
    }

    var body: some View {
        VStack(spacing: 0) {
            // ── Tab Bar ──
            tabBar
            // ── Content ──
            ScrollView {
                switch selectedTab {
                case .providers: providersTab
                case .roles:     rolesTab
                case .onDeviceModels:
                    if #available(iOS 18.0, *) {
                        OnDeviceModelsView()
                    } else {
                        Text("On-device models require iOS 18 or later.")
                            .foregroundStyle(.secondary)
                            .padding()
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("AI Config")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarItems }
        .fileImporter(
            isPresented: $showProfileImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { importResult(result: $0) }
        .sheet(isPresented: $showProfileShare, onDismiss: cleanupExport) {
            if let url = profileExportURL { ShareSheet(items: [url]) }
        }
        .alert("Profile import / export", isPresented: Binding(
            get: { profileImportExportError != nil },
            set: { if !$0 { profileImportExportError = nil } }
        )) {
            Button("OK", role: .cancel) { profileImportExportError = nil }
        } message: {
            Text(profileImportExportError ?? "")
        }
    }

    // MARK: - Tab Bar

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(ConfigTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedTab = tab }
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(selectedTab == tab ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            selectedTab == tab
                                ? RoundedRectangle(cornerRadius: 8).fill(Color.accentColor)
                                : RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .tertiarySystemFill))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: ═══════════════════════════════════════
    // MARK: TAB 1 — Providers
    // MARK: ═══════════════════════════════════════

    private var providersTab: some View {
        VStack(spacing: 20) {
            // ── Visual Connection Grid (Mockup 4 style) ──
            connectionGrid

            // ── Direct Provider Key Entry Cards ──
            VStack(spacing: 0) {
                sectionHeader("Direct API Keys")
                ForEach(directProviders, id: \.self) { provider in
                    ProviderKeyCard(
                        provider: provider,
                        isExpanded: expandedProvider == provider,
                        onToggle: { toggleExpanded(provider) },
                        openInBrowser: openInBrowser(for: provider)
                    )
                }
            }

            // ── On-Device ──
            VStack(spacing: 0) {
                sectionHeader("On-Device")
                onDeviceCard
            }

            // ── Routing toggle ──
            routingToggle

            // ── Profile Import/Export ──
            profileSection
        }
        .padding(.bottom, 20)
    }

    // Visual grid of provider connection nodes
    private var connectionGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Status")
            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ], spacing: 8) {
                ForEach(gridProviders, id: \.provider) { info in
                    ConnectionNode(
                        name: info.name,
                        icon: info.icon,
                        modelCount: info.modelCount,
                        status: info.status,
                        isFeatured: false
                    )
                    .onTapGesture {
                        if info.provider != .local {
                            withAnimation { expandedProvider = info.provider }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private struct ProviderGridInfo {
        let provider: AIProvider
        let name: String
        let icon: String
        let modelCount: String
        let status: ConnectionStatus
    }

    enum ConnectionStatus {
        case active, noKey, featured
    }

    private var gridProviders: [ProviderGridInfo] {
        [
            ProviderGridInfo(provider: .mistral, name: "Mistral", icon: "🟠", modelCount: "5 models",
                             status: hasKey(.mistral) ? .active : .noKey),
            ProviderGridInfo(provider: .googleGemini, name: "Gemini", icon: "🔵", modelCount: "2 models",
                             status: hasKey(.googleGemini) ? .active : .noKey),
            ProviderGridInfo(provider: .openAI, name: "OpenAI", icon: "🟢", modelCount: "1 model",
                             status: hasKey(.openAI) ? .active : .noKey),
            ProviderGridInfo(provider: .anthropic, name: "Anthropic", icon: "🟤", modelCount: "1 model",
                             status: hasKey(.anthropic) ? .active : .noKey),
            ProviderGridInfo(provider: .local, name: "On-Device", icon: "🧠", modelCount: "Local",
                             status: .active),
        ]
    }

    private func hasKey(_ provider: AIProvider) -> Bool {
        let key = aiManager.getAPIKey(provider: provider) ?? ""
        return !key.isEmpty
    }

    private var onDeviceCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [.purple.opacity(0.6), .blue.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 36, height: 36)
                Text("🧠").font(.system(size: 18))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Phi-3 (On-Device)").font(.subheadline.weight(.semibold))
                Text("No API key needed · 4K context · Runs locally")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Circle().fill(Color.green).frame(width: 10, height: 10)
                .shadow(color: .green.opacity(0.5), radius: 3)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(14)
        .padding(.horizontal, 16)
    }

    private var routingToggle: some View {
        VStack(spacing: 0) {
            sectionHeader("Routing")
            Toggle(isOn: $allowFreeFallback) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Free-vendor fallback").font(.subheadline.weight(.medium))
                    Text("Retry with another free provider on failure")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .cornerRadius(14)
            .padding(.horizontal, 16)
        }
    }

    private var profileSection: some View {
        VStack(spacing: 0) {
            sectionHeader("Profile")
            VStack(spacing: 0) {
                Button {
                    exportProfileToShare()
                } label: {
                    Label("Export profile (JSON)", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                Divider().padding(.leading, 14)
                Button {
                    showProfileImporter = true
                } label: {
                    Label("Import profile (JSON)…", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .cornerRadius(14)
            .padding(.horizontal, 16)

            Text("JSON contains routing and model choices only. API keys stay in Keychain and are never exported.")
                .font(.caption2).foregroundColor(.secondary)
                .padding(.horizontal, 20).padding(.top, 6)
        }
    }

    // MARK: ═══════════════════════════════════════
    // MARK: TAB 2 — Roles (Visual Flow)
    // MARK: ═══════════════════════════════════════

    private var rolesTab: some View {
        VStack(spacing: 20) {
            // Explanation
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill").foregroundColor(.accentColor)
                Text("Each role routes to a provider + model. The AI picks the right one based on your task.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .cornerRadius(10)
            .padding(.horizontal, 16)

            // Flow diagram
            VStack(spacing: 12) {
                sectionHeader("Role → Provider")
                VStack(spacing: 8) {
                    ForEach(AIRole.allCases) { role in
                        RoleFlowRow(role: role, aiManager: aiManager)
                            .padding(.vertical, 4)
                        if role != AIRole.allCases.last {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
                .padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(14)
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 20)
    }

    // MARK: ═══════════════════════════════════════
    // MARK: TAB 3 — OpenRouter Hub
    // MARK: ═══════════════════════════════════════

    private var openRouterTab: some View {
        VStack(spacing: 20) {
            // Key entry
            openRouterKeyEntry

            // Favorites section (if any)
            if !favorites.slugs.isEmpty {
                openRouterFavoritesSection
            }

            // Free models
            openRouterModelSection(title: "Free Tier", models: Self.freeORModels)

            // Paid models
            openRouterModelSection(title: "Premium", models: Self.paidORModels)

            // Browse link
            Button {
                openInBrowser(for: .openRouter)()
            } label: {
                HStack {
                    Image(systemName: "magnifyingglass")
                    Text("Browse all 300+ models")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.purple)
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(Color.purple.opacity(0.08))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5]))
                        .foregroundColor(.purple.opacity(0.3))
                )
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 20)
    }

    private var openRouterKeyEntry: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.purple)
                    .frame(width: 36, height: 36)
                    .overlay(Text("OR").font(.caption.weight(.heavy)).foregroundColor(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text("OpenRouter").font(.headline)
                    Text("One key, 300+ models").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if hasKey(.openRouter) {
                    Label("Active", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold)).foregroundColor(.green)
                } else {
                    Text("No Key").font(.caption.weight(.semibold)).foregroundColor(.orange)
                }
            }

            OpenRouterKeyField()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.purple.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color.purple.opacity(0.3), lineWidth: 1)
                )
        )
        .padding(.horizontal, 16)
    }

    private var openRouterFavoritesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("★ Favorites")
            let allModels = Self.freeORModels + Self.paidORModels
            let favModels = allModels.filter { favorites.isFavorite($0.slug) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(favModels, id: \.slug) { model in
                        OpenRouterModelTile(model: model, isFavorite: true) {
                            favorites.toggle(model.slug)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func openRouterModelSection(title: String, models: [ORModelInfo]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(models, id: \.slug) { model in
                        OpenRouterModelTile(
                            model: model,
                            isFavorite: favorites.isFavorite(model.slug)
                        ) {
                            favorites.toggle(model.slug)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - OpenRouter Model Data

    struct ORModelInfo {
        let name: String
        let slug: String
        let context: String
        let isFree: Bool
    }

    static let freeORModels: [ORModelInfo] = [
        ORModelInfo(name: "DeepSeek V3", slug: "deepseek/deepseek-chat-v3-0324:free", context: "64K", isFree: true),
        ORModelInfo(name: "Llama 3.3 70B", slug: "meta-llama/llama-3.3-70b-instruct:free", context: "128K", isFree: true),
        ORModelInfo(name: "Qwen3 235B", slug: "qwen/qwen3-235b-a22b:free", context: "32K", isFree: true),
        ORModelInfo(name: "Gemini Flash", slug: "google/gemini-2.0-flash-exp:free", context: "1M", isFree: true),
    ]

    static let paidORModels: [ORModelInfo] = [
        ORModelInfo(name: "Claude Sonnet 4.5", slug: "anthropic/claude-sonnet-4-5", context: "200K", isFree: false),
        ORModelInfo(name: "GPT-4o", slug: "openai/gpt-4o", context: "128K", isFree: false),
        ORModelInfo(name: "DeepSeek R1", slug: "deepseek/deepseek-r1", context: "64K", isFree: false),
    ]

    // MARK: - Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundColor(.secondary)
            .tracking(0.5)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggleExpanded(_ provider: AIProvider) {
        withAnimation(.easeInOut(duration: 0.2)) {
            expandedProvider = (expandedProvider == provider) ? nil : provider
        }
    }

    private func openInBrowser(for provider: AIProvider) -> () -> Void {
        {
            guard !provider.apiKeyPageURL.isEmpty else { return }
            let url = provider.apiKeyPageURL
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                BrowserManager.shared.presentBrowserWithURL = url
            }
        }
    }

    // MARK: - Profile Import/Export

    private func exportProfileToShare() {
        do {
            let doc = aiManager.exportAIProfileDocument()
            let data = try AIProfileExporter.encode(doc)
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent(AIProfileExporter.suggestedFileName)
            try data.write(to: temp, options: .atomic)
            profileExportURL = temp
            showProfileShare = true
        } catch {
            profileImportExportError = error.localizedDescription
        }
    }

    private func importResult(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let gotAccess = url.startAccessingSecurityScopedResource()
            defer { if gotAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                try aiManager.applyAIProfileJSON(data)
            } catch {
                profileImportExportError = error.localizedDescription
            }
        case .failure(let error):
            profileImportExportError = error.localizedDescription
        }
    }

    private func cleanupExport() {
        if let u = profileExportURL {
            try? FileManager.default.removeItem(at: u)
            profileExportURL = nil
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }
        }
    }
}

// MARK: ═══════════════════════════════════════════════
// MARK: Connection Node (Visual Grid Cell)
// MARK: ═══════════════════════════════════════════════

private struct ConnectionNode: View {
    let name: String
    let icon: String
    let modelCount: String
    let status: AIProvidersSettingsView.ConnectionStatus
    let isFeatured: Bool

    var body: some View {
        VStack(spacing: 4) {
            Text(icon).font(.title2)
            Text(name)
                .font(.caption.weight(.bold))
                .lineLimit(1)
            Text(modelCount)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(isFeatured
                      ? Color.purple.opacity(0.08)
                      : Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(borderColor, lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            statusDot
                .padding(6)
        }
    }

    private var borderColor: Color {
        switch status {
        case .active: return .green.opacity(0.4)
        case .noKey: return Color(uiColor: .separator)
        case .featured: return .purple.opacity(0.5)
        }
    }

    @ViewBuilder
    private var statusDot: some View {
        switch status {
        case .active:
            Circle().fill(Color.green).frame(width: 8, height: 8)
                .shadow(color: .green.opacity(0.6), radius: 3)
        case .noKey:
            Circle().fill(Color.red.opacity(0.6)).frame(width: 8, height: 8)
        case .featured:
            EmptyView()
        }
    }
}

// MARK: ═══════════════════════════════════════════════
// MARK: Provider Key Card (Expandable)
// MARK: ═══════════════════════════════════════════════

private struct ProviderKeyCard: View {
    let provider: AIProvider
    let isExpanded: Bool
    let onToggle: () -> Void
    let openInBrowser: () -> Void

    @StateObject private var aiManager = AIManager.shared
    @State private var selectedSlot: Int = 1
    @State private var apiKey: String = ""
    @State private var secretKey: String = ""

    private var showsSecretField: Bool { provider == .mistral }
    private var hasKey: Bool { !(aiManager.getAPIKey(provider: provider) ?? "").isEmpty }

    private var iconInfo: (color: Color, letter: String) {
        switch provider {
        case .mistral:      return (.orange, "M")
        case .googleGemini: return (Color(red: 0.26, green: 0.52, blue: 0.96), "G")
        case .openAI:       return (Color(red: 0.06, green: 0.64, blue: 0.50), "O")
        case .anthropic:    return (Color(red: 0.85, green: 0.47, blue: 0.02), "A")
        case .huggingFace:  return (.yellow, "H")
        default:            return (.gray, "?")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header row
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(iconInfo.color)
                        .frame(width: 32, height: 32)
                        .overlay(Text(iconInfo.letter).font(.caption.weight(.heavy)).foregroundColor(.white))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(provider.displayName).font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    if hasKey {
                        Text("Active")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.green)
                    } else {
                        Text("No Key")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red.opacity(0.7))
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(14)

            // Expanded body
            if isExpanded {
                Divider().padding(.leading, 14)
                VStack(alignment: .leading, spacing: 10) {
                    // Slot picker
                    HStack {
                        Text("Slot").font(.caption).foregroundColor(.secondary)
                        Picker("Slot", selection: $selectedSlot) {
                            ForEach(1...5, id: \.self) { n in Text("#\(n)").tag(n) }
                        }
                        .pickerStyle(.segmented)
                    }

                    SecureField("API key (slot \(selectedSlot))", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: apiKey) {
                            aiManager.setAPIKey(apiKey, provider: provider, slot: selectedSlot)
                        }

                    if showsSecretField {
                        SecureField("Secret key (slot \(selectedSlot))", text: $secretKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: secretKey) {
                                aiManager.setProviderSecret(secretKey, provider: provider, slot: selectedSlot)
                            }
                    }

                    HStack {
                        Button(action: openInBrowser) {
                            Label("Dashboard", systemImage: "safari")
                                .font(.caption)
                        }
                        Spacer()
                        Button("Use slot \(selectedSlot)") {
                            aiManager.setProviderActiveSlot(selectedSlot, provider: provider)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
                .onAppear {
                    selectedSlot = aiManager.providerActiveSlot(provider: provider)
                    loadSlotKeys()
                }
                .onChange(of: selectedSlot) { loadSlotKeys() }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(14)
        .padding(.horizontal, 16)
    }

    private func loadSlotKeys() {
        apiKey = aiManager.getAPIKey(provider: provider, slot: selectedSlot) ?? ""
        secretKey = aiManager.getProviderSecret(provider: provider, slot: selectedSlot) ?? ""
    }
}

// MARK: ═══════════════════════════════════════════════
// MARK: Role Flow Row (Mockup 4 style)
// MARK: ═══════════════════════════════════════════════

private struct RoleFlowRow: View {
    let role: AIRole
    @ObservedObject var aiManager: AIManager

    private var currentProvider: AIProvider { aiManager.roleProvider(for: role) }

    private var roleIcon: String {
        switch role {
        case .coder: return "</>"
        case .uiDesign: return "🎨"
        case .heavyRefactor: return "💪"
        case .imageUploadVision: return "📷"
        case .quickChat: return "💬"
        }
    }

    private var providerColor: Color {
        let key = aiManager.getAPIKey(provider: currentProvider) ?? ""
        if currentProvider == .local || currentProvider == .openRouter { return .green }
        return key.isEmpty ? .orange : .green
    }

    var body: some View {
        HStack(spacing: 0) {
            // Role
            VStack(alignment: .leading, spacing: 2) {
                Text(roleIcon).font(.caption)
                Text(role.displayName)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .frame(width: 90, alignment: .leading)
            .padding(.leading, 14)

            // Arrow
            Image(systemName: "arrow.right")
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(width: 24)

            // Provider picker + model
            VStack(alignment: .leading, spacing: 2) {
                Picker("", selection: Binding(
                    get: { currentProvider },
                    set: { aiManager.setRoleProvider($0, for: role) }
                )) {
                    ForEach(AIProvider.allCases, id: \.self) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(providerColor)

                Text(aiManager.defaultRoleCloudModelId(for: role, provider: currentProvider))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.trailing, 14)
        }
        .padding(.vertical, 10)
    }
}

// MARK: ═══════════════════════════════════════════════
// MARK: OpenRouter Key Field
// MARK: ═══════════════════════════════════════════════

private struct OpenRouterKeyField: View {
    @StateObject private var aiManager = AIManager.shared
    @State private var orKey: String = ""

    var body: some View {
        HStack(spacing: 8) {
            SecureField("sk-or-… (free at openrouter.ai/keys)", text: $orKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            Button("Save") {
                aiManager.setAPIKey(orKey, provider: .openRouter)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        }
        .onAppear {
            orKey = aiManager.getAPIKey(provider: .openRouter) ?? ""
        }
    }
}

// MARK: ═══════════════════════════════════════════════
// MARK: OpenRouter Model Tile
// MARK: ═══════════════════════════════════════════════

private struct OpenRouterModelTile: View {
    let model: AIProvidersSettingsView.ORModelInfo
    let isFavorite: Bool
    let onToggleFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(model.name)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Spacer()
                Button(action: onToggleFavorite) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.caption)
                        .foregroundColor(isFavorite ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
            }

            Text(model.isFree ? "FREE" : "PAID")
                .font(.system(size: 9, weight: .heavy))
                .foregroundColor(model.isFree ? .green : .orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    (model.isFree ? Color.green : Color.orange).opacity(0.15)
                )
                .cornerRadius(4)

            Text("\(model.context) context")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(12)
        .frame(width: 140)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
        )
    }
}

// MARK: ═══════════════════════════════════════════════
// MARK: Shared AI UX (Custom Routing + Troubleshooting)
// MARK: ═══════════════════════════════════════════════

enum AICustomRoutingStorageKey {
    static let enabled = "AI.customRouting.enabled"
    static let providerRaw = "AI.customRouting.provider"
    static let modelId = "AI.customRouting.modelId"
}

/// "Custom" slot (6th) config sheet.
struct CustomRoutingConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var aiManager = AIManager.shared

    @AppStorage(AICustomRoutingStorageKey.enabled) private var enabled: Bool = false
    @AppStorage(AICustomRoutingStorageKey.providerRaw) private var providerRaw: String = AIProvider.mistral.rawValue
    @AppStorage(AICustomRoutingStorageKey.modelId) private var modelId: String = ""

    @State private var apiKey: String = ""
    @State private var secretKey: String = ""

    private var provider: AIProvider { AIProvider(rawValue: providerRaw) ?? .mistral }
    private var showsSecretField: Bool { provider == .mistral }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Toggle("Enable Custom routing", isOn: $enabled)
                } footer: {
                    Text("When enabled, AI Assistant / AI Studio can use this provider/model as a manual override (slot 6).")
                        .font(.caption)
                }

                Section {
                    Picker("Provider", selection: $providerRaw) {
                        ForEach([AIProvider.mistral, .openAI, .googleGemini, .huggingFace, .anthropic, .openRouter], id: \.self) { p in
                            Text(p.displayName).tag(p.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("Provider")
                }

                Section {
                    TextField("Model id (optional)", text: $modelId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Leave blank to use the role/vendor default.")
                        .font(.caption)
                }

                Section {
                    SecureField("API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if showsSecretField {
                        SecureField("Secret key (optional)", text: $secretKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Button("Open provider dashboard") {
                        let url = provider.apiKeyPageURL
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            BrowserManager.shared.presentBrowserWithURL = url
                        }
                    }
                } header: {
                    Text("Credentials (slot 6)")
                } footer: {
                    Text("Stored in Keychain as a Custom slot.")
                        .font(.caption)
                }
            }
            .navigationTitle("Custom routing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        aiManager.setCustomSlotAPIKey(apiKey, provider: provider)
                        aiManager.setCustomSlotSecret(secretKey, provider: provider)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                apiKey = aiManager.getCustomSlotAPIKey(provider: provider) ?? ""
                secretKey = aiManager.getCustomSlotSecret(provider: provider) ?? ""
            }
            .onChange(of: providerRaw) {
                apiKey = aiManager.getCustomSlotAPIKey(provider: provider) ?? ""
                secretKey = aiManager.getCustomSlotSecret(provider: provider) ?? ""
            }
        }
    }
}

/// Provider troubleshooting reference (cleaned — no Replicate/Tabnine).
struct AITroubleshootingLightboxView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    troubleshootingGroup(
                        title: "Mistral",
                        lines: [
                            "401 / invalid key: create a new key in the Mistral console and paste it under AI Providers → Mistral.",
                            "Model id must exist for your plan (e.g. mistral-small, mistral-medium).",
                            "If requests stall, check account limits and try again after a short wait."
                        ]
                    )
                    troubleshootingGroup(
                        title: "Hugging Face",
                        lines: [
                            "Use a token with Inference permission; create it at huggingface.co/settings/tokens.",
                            "Cold start: the first call after idle may fail with 503 — retry once.",
                            "Role model id should be the Hub model id (e.g. Qwen/Qwen2.5-Coder-7B-Instruct).",
                            "Tool-heavy turns may fail on some models; try another HF model or use Mistral/OpenAI for agentic tools."
                        ]
                    )
                    troubleshootingGroup(
                        title: "OpenRouter",
                        lines: [
                            "Get a free API key at openrouter.ai/keys — no credit card required for free-tier models.",
                            "Model slugs use provider/name format (e.g. deepseek/deepseek-chat-v3-0324:free).",
                            "Free models may have rate limits; paid models require OpenRouter credit balance.",
                            "401: regenerate the key at openrouter.ai/keys."
                        ]
                    )
                    troubleshootingGroup(
                        title: "Anthropic",
                        lines: [
                            "Get an API key at console.anthropic.com/settings/keys.",
                            "Claude models use the Messages API format (handled automatically).",
                            "401: verify the key has the correct permissions and hasn't been revoked."
                        ]
                    )
                }
                .padding()
            }
            .navigationTitle("Provider troubleshooting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func troubleshootingGroup(title: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text("• \(line)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .systemGray6))
        .cornerRadius(12)
    }
}
