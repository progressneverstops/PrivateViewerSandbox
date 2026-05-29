//
//  SettingsView.swift
//  Private Viewer
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("leftThumbMode") private var leftThumbMode: Bool = false
    @AppStorage("VerboseWebViewLogs") private var verboseWebViewLogs: Bool = false
    @AppStorage(RevolverGamifiedTokens.enabledKey) private var revolverGamifiedTokens: Bool = true
    @AppStorage(HTMLWebView.dashboardAPIBaseURLKey) private var dashboardAPIBaseURL: String = "http://127.0.0.1:8080"
    @Binding var autoDarkModeEnabled: Bool
    @State private var dbBridgeGrants: [DBBridgeGrant] = []

    let openCDNCacheSettings: () -> Void
    let openWalkthrough: () -> Void

    var body: some View {
        NavigationView {
            Form {
                Section("Appearance & Interaction") {
                    Toggle(isOn: $leftThumbMode) {
                        Label("Left-thumb mode", systemImage: "hand.raised")
                    }

                    Toggle(isOn: $autoDarkModeEnabled) {
                        Label("Auto Dark Mode", systemImage: autoDarkModeEnabled ? "moon.fill" : "moon")
                    }
                }

                Section {
                    TextField("Base URL", text: $dashboardAPIBaseURL)
                        .textContentType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                } header: {
                    Text("Bundled dashboard API")
                } footer: {
                    Text("HTTP origin for axios and API fetch calls from bundled HTML (e.g. http://127.0.0.1:8080 on Simulator, or your Mac's LAN IP and port on a physical device).")
                }

                Section {
                    Button(action: {
                        dismiss()
                        openCDNCacheSettings()
                    }) {
                        HStack {
                            Label("CDN Libraries", systemImage: "shippingbox")
                            Spacer()
                            let stats = CDNCacheManager.shared.getCacheStats()
                            Text("\(stats.knownResourcesCached)/\(stats.totalKnownResources)")
                                .font(.caption)
                                .foregroundColor(stats.cachePercentage == 100 ? .green : .secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("Offline & Performance")
                } footer: {
                    Text("Install libraries (React, Tailwind, D3, etc.) so HTML files render without internet.")
                }
                
                // Only show Optional Resources to authenticated admin user
                if AuthenticationManager.shared.isAuthenticated && AuthenticationManager.shared.userRole == .admin {
                    Section {
                        // Server URL configuration
                        TextField("Server URL", text: Binding(
                            get: { ResourceDownloadManager.shared.serverURL },
                            set: { ResourceDownloadManager.shared.serverURL = $0 }
                        ))
                        .textContentType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        
                        // BundledDashboard (362MB)
                        HStack {
                            Label("BundledDashboard", systemImage: "folder.fill")
                                .foregroundColor(.blue)
                            Spacer()
                            if ResourceDownloadManager.shared.isResourceDownloaded("BundledDashboard") {
                                Button(role: .destructive) {
                                    try? ResourceDownloadManager.shared.deleteResource("BundledDashboard")
                                } label: {
                                    Text("Delete")
                                        .font(.caption)
                                }
                            } else {
                                Button {
                                    Task {
                                        try? await ResourceDownloadManager.shared.downloadBundledDashboard()
                                    }
                                } label: {
                                    if ResourceDownloadManager.shared.isDownloading {
                                        ProgressView()
                                            .scaleEffect(0.7)
                                    } else {
                                        Text("Download (362MB)")
                                            .font(.caption)
                                    }
                                }
                                .disabled(ResourceDownloadManager.shared.isDownloading)
                            }
                        }
                        
                        // BundledDashboardCore (26MB)
                        HStack {
                            Label("BundledDashboardCore", systemImage: "folder.fill")
                                .foregroundColor(.green)
                            Spacer()
                            if ResourceDownloadManager.shared.isResourceDownloaded("BundledDashboardCore") {
                                Button(role: .destructive) {
                                    try? ResourceDownloadManager.shared.deleteResource("BundledDashboardCore")
                                } label: {
                                    Text("Delete")
                                        .font(.caption)
                                }
                            } else {
                                Button {
                                    Task {
                                        try? await ResourceDownloadManager.shared.downloadBundledDashboardCore()
                                    }
                                } label: {
                                    if ResourceDownloadManager.shared.isDownloading {
                                        ProgressView()
                                            .scaleEffect(0.7)
                                    } else {
                                        Text("Download (26MB)")
                                            .font(.caption)
                                    }
                                }
                                .disabled(ResourceDownloadManager.shared.isDownloading)
                            }
                        }
                        
                        if ResourceDownloadManager.shared.isDownloading {
                            ProgressView(value: ResourceDownloadManager.shared.downloadProgress) {
                                Text("Downloading...")
                            } currentValueLabel: {
                                Text("\(Int(ResourceDownloadManager.shared.downloadProgress * 100))%")
                            }
                        }
                        
                        if let error = ResourceDownloadManager.shared.downloadError {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    } header: {
                        Text("Large Resources")
                    } footer: {
                        Text("These resources are excluded from the app bundle to reduce download size. Download them to enable full dashboard functionality.")
                    }
                }
                
            Section("AI") {
                NavigationLink {
                    AIProvidersSettingsView()
                } label: {
                    Label("AI Providers", systemImage: "key.fill")
                }
                Toggle(isOn: $revolverGamifiedTokens) {
                    Label("Revolver gamified tokens", systemImage: "paintpalette.fill")
                }
            }
            
            Section("AI Mode Preferences") {
                ForEach(AIRole.allCases, id: \.self) { role in
                    NavigationLink {
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(role.displayName)
                                .font(.body)
                            Text(role.description)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            if !role.preferences.memories.isEmpty {
                                Text("\(role.preferences.memories.count) memories")
                                    .font(.caption2)
                                    .foregroundColor(.blue)
                            }
                        }
                    }
                }
            }
                
                Section("Help") {
                    Button(action: {
                        dismiss()
                        openWalkthrough()
                    }) {
                        HStack {
                            Label("Walkthrough", systemImage: "questionmark.circle")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                Section("Debug") {
                    Toggle(isOn: $verboseWebViewLogs) {
                        Label("Verbose WebView Logs", systemImage: "waveform.path.ecg")
                    }
                }
                
                Section {
                    if dbBridgeGrants.isEmpty {
                        Text("No DB bridge grants stored.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(dbBridgeGrants) { grant in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(grant.page)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                Text(grant.databasePath)
                                    .font(.footnote)
                                    .lineLimit(1)
                                Button(role: .destructive) {
                                    revoke(grant)
                                } label: {
                                    Text("Revoke")
                                }
                                .font(.caption)
                            }
                            .padding(.vertical, 2)
                        }
                        Button(role: .destructive) {
                            revokeAllDBBridgeGrants()
                        } label: {
                            Label("Revoke all DB bridge grants", systemImage: "trash")
                        }
                    }
                } header: {
                    Text("DB Bridge Permissions")
                } footer: {
                    Text("Applies to per-page + per-database grants used by the JavaScript DB bridge.")
                }

                Section {
                    Picker("Context Audit UI", selection: $governanceAuditPanelRaw) {
                            Text(panel.pickerTitle).tag(panel.rawValue)
                        }
                    }
                    Button(action: {
                        dismiss()
                    }) {
                        HStack {
                            Label("Open governance audit", systemImage: "brain")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } footer: {
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: loadDBBridgeGrants)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Helper Functions
extension SettingsView {
    func loadDBBridgeGrants() {
        let prefix = "DBBridgeGrant::"
        let values = UserDefaults.standard.dictionaryRepresentation()
        dbBridgeGrants = values.keys.compactMap { key in
            guard key.hasPrefix(prefix), UserDefaults.standard.bool(forKey: key) else { return nil }
            let payload = String(key.dropFirst(prefix.count))
            let parts = payload.components(separatedBy: "::")
            guard parts.count >= 2 else { return nil }
            let page = parts[0]
            let dbPath = parts.dropFirst().joined(separator: "::")
            return DBBridgeGrant(id: key, page: page, databasePath: dbPath)
         }
        .sorted { $0.page < $1.page }
    }
    
    func revoke(_ grant: DBBridgeGrant) {
        UserDefaults.standard.removeObject(forKey: grant.id)
        loadDBBridgeGrants()
    }
    
    func revokeAllDBBridgeGrants() {
        let prefix = "DBBridgeGrant::"
        let keys = UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        loadDBBridgeGrants()
    }
}

struct DBBridgeGrant: Identifiable {
    let id: String
    let page: String
    let databasePath: String
}
