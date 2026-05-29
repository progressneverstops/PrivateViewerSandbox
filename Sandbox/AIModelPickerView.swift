import SwiftUI

/// Custom model picker with sections, search, and visual polish
struct AIModelPickerView: View {
    @Binding var selectedModel: AIModel
    @State private var searchText: String = ""
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Header with search
                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.gray)
                        TextField("Search models...", text: $searchText)
                            .textFieldStyle(.roundedBorder)
                        if !searchText.isEmpty {
                            Button(action: { searchText = "" }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.gray)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    // User discovers models themselves
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass.circle")
                            .foregroundColor(.blue)
                        Text("Discover models: Search below or visit your provider's website")
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                .background(Color(uiColor: .systemGray6))

                // Model list grouped by provider
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(groupedModels, id: \.key) { provider, models in
                            VStack(alignment: .leading, spacing: 8) {
                                // Provider header
                                HStack {
                                    Text(provider)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text("\(models.count)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.gray.opacity(0.2))
                                        .cornerRadius(4)
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 8)

                                // Models in this provider
                                VStack(spacing: 0) {
                                    ForEach(models, id: \.self) { model in
                                        ModelRowView(
                                            model: model,
                                            isSelected: selectedModel == model,
                                            action: {
                                                selectedModel = model
                                                dismiss()
                                            }
                                        )
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)

                                        if model != models.last {
                                            Divider()
                                                .padding(.horizontal, 16)
                                        }
                                    }
                                }
                                .background(Color(uiColor: .systemGray6))
                                .cornerRadius(8)
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Select Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    /// Group models by provider, optionally filtered by search
    private var groupedModels: [(key: String, value: [AIModel])] {
        let allModels = AIModel.aiStudioChatPickerCases

        // Filter by search text
        let filtered = allModels.filter { model in
            searchText.isEmpty ||
            model.aiStudioMenuLabel.localizedCaseInsensitiveContains(searchText) ||
            model.provider.displayName.localizedCaseInsensitiveContains(searchText)
        }

        // Group by provider
        let grouped = Dictionary(grouping: filtered) { $0.provider.displayName }

        // Sort provider names, with free tier at top
        return grouped.sorted { a, b in
            if a.key.contains("Zazu") { return true }
            if b.key.contains("Zazu") { return false }
            return a.key < b.key
        }
    }
}

/// Individual model row with selection state
struct ModelRowView: View {
    let model: AIModel
    let isSelected: Bool
    let action: () -> Void
    @EnvironmentObject var aiManager: AIManager

    var isReady: Bool {
        model.isLocal || aiManager.getAPIKey(for: model) != nil
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                // Provider emoji
                Text(model.capability.emoji)
                    .font(.system(size: 18))

                // Model info
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.rawValue)
                        .font(.body)
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(model.provider.displayName)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        if model.isPremium {
                            Text("Premium")
                                .font(.caption2)
                                .foregroundColor(.orange)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.2))
                                .cornerRadius(3)
                        }
                    }
                }

                Spacer()

                // Status indicator
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.blue)
                        .font(.system(size: 20))
                } else {
                    // Show if ready
                    if isReady {
                        Image(systemName: "checkmark.circle")
                            .foregroundColor(.green)
                            .font(.caption)
                    } else if !model.isLocal {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundColor(.orange)
                            .font(.caption)
                    }
                }
            }
        }
        .contentShape(Rectangle())
    }
}

/// Preview
#Preview {
    struct PreviewWrapper: View {
        @State private var selectedModel = AIModel.claudeSonnet

        var body: some View {
            AIModelPickerView(selectedModel: $selectedModel)
                .environmentObject(AIManager.shared)
        }
    }
    return PreviewWrapper()
}
