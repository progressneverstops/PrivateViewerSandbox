//
//  AIDebugProviderView.swift
//  Private Viewer
//
//  Debug view to diagnose provider routing and UserDefaults persistence issues.
//

import SwiftUI

struct AIDebugProviderView: View {
    @ObservedObject var aiManager = AIManager.shared
    @State private var debugInfo: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("AI Provider Debug Console")
                .font(.title2.weight(.bold))

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Current state
                    Section(header: Text("Current State").font(.subheadline.weight(.semibold))) {
                        debugRow("Current Role", aiManager.currentRole.displayName)

                        let (provider, modelId) = aiManager.resolveProviderAndModelForCurrentRole()
                        debugRow("Resolved Provider", provider.displayName)
                        debugRow("Resolved Model ID", modelId)
                    }

                    Divider()

                    // All role providers
                    Section(header: Text("Providers per Role").font(.subheadline.weight(.semibold))) {
                        ForEach(AIRole.allCases, id: \.self) { role in
                            let savedProvider = aiManager.roleProvider(for: role)
                            let savedModelId = aiManager.roleModelId(for: role)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(role.displayName)
                                    .font(.caption.weight(.semibold))
                                debugRow("Provider", savedProvider.displayName)
                                debugRow("Model ID", savedModelId)
                            }
                            .padding(8)
                            .background(Color.gray.opacity(0.1))
                            .cornerRadius(6)
                        }
                    }

                    Divider()

                    // Raw UserDefaults
                    Section(header: Text("Raw UserDefaults").font(.subheadline.weight(.semibold))) {
                        let roleProviderKey = "air_role_provider"
                        let roleModelKey = "air_role_model"

                        ForEach(AIRole.allCases, id: \.self) { role in
                            let provKey = "\(roleProviderKey)_\(role.rawValue)"
                            let modelKey = "\(roleModelKey)_\(role.rawValue)"
                            let provValue = UserDefaults.standard.string(forKey: provKey) ?? "(not set)"
                            let modelValue = UserDefaults.standard.string(forKey: modelKey) ?? "(not set)"

                            VStack(alignment: .leading, spacing: 2) {
                                Text(role.displayName).font(.caption.weight(.bold))
                                HStack(spacing: 0) {
                                    Text("\(provKey): ")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Text("\(provValue)")
                                        .font(.caption2.monospaced())
                                        .foregroundColor(provValue == "(not set)" ? .red : .green)
                                }
                                HStack(spacing: 0) {
                                    Text("\(modelKey): ")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Text("\(modelValue)")
                                        .font(.caption2.monospaced())
                                        .lineLimit(1)
                                }
                            }
                            .padding(6)
                            .background(Color.gray.opacity(0.08))
                            .cornerRadius(4)
                        }
                    }

                    Divider()

                    // Actions
                    Section(header: Text("Debug Actions").font(.subheadline.weight(.semibold))) {
                        Button(action: dumpAllDefaults) {
                            HStack {
                                Image(systemName: "doc.text")
                                Text("Print All UserDefaults")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.blue.opacity(0.1))
                            .cornerRadius(6)
                        }

                        Button(action: clearAllProviders) {
                            HStack {
                                Image(systemName: "trash")
                                Text("Clear All Provider Settings")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.red.opacity(0.1))
                            .cornerRadius(6)
                        }

                        Button(action: setAllToLocal) {
                            HStack {
                                Image(systemName: "checkmark.circle")
                                Text("Set ALL Roles to Local")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.green.opacity(0.1))
                            .cornerRadius(6)
                        }
                    }
                }
                .padding(12)
            }
            .background(Color(uiColor: .systemGray6))
            .cornerRadius(8)

            // Console output
            if !debugInfo.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Console Output")
                        .font(.caption.weight(.semibold))
                    ScrollView(.vertical) {
                        Text(debugInfo)
                            .font(.caption.monospaced())
                            .foregroundColor(.secondary)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 200)
                    .background(Color(uiColor: .systemGray6))
                    .cornerRadius(6)
                }
            }
        }
        .padding(16)
    }

    private func debugRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .monospaced()
        }
    }

    private func dumpAllDefaults() {
        var output = "=== All UserDefaults ===\n"
        if let dict = UserDefaults.standard.dictionaryRepresentation() as? [String: Any] {
            let filtered = dict.filter { key, _ in
                key.contains("air_") || key.contains("phi3") || key.contains("AIAssistant")
            }
            for (key, value) in filtered.sorted(by: { $0.key < $1.key }) {
                output += "\(key): \(value)\n"
            }
        }
        debugInfo = output
        print(output)
    }

    private func clearAllProviders() {
        let roleProviderKey = "air_role_provider"
        for role in AIRole.allCases {
            let key = "\(roleProviderKey)_\(role.rawValue)"
            UserDefaults.standard.removeObject(forKey: key)
        }
        debugInfo = "Cleared all provider settings"
        aiManager.objectWillChange.send()
    }

    private func setAllToLocal() {
        debugInfo = "Setting all roles to LOCAL...\n"
        for role in AIRole.allCases {
            aiManager.setRoleProvider(.local, for: role)
            debugInfo += "✅ \(role.displayName) -> local\n"
        }
        aiManager.objectWillChange.send()
    }
}

#if DEBUG
#Preview {
    if #available(iOS 18.0, *) {
        AIDebugProviderView()
    }
}
#endif
