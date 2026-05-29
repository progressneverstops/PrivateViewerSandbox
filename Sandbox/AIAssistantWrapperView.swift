import SwiftUI

/// Wrapper view that adds UI enhancements around the existing ``AIAssistantView``.
/// It introduces accordion panels, snap‑cards, tag‑filter pills and callout rows
/// inspired by ``codeblock_ui_options.html`` while keeping the original assistant
/// logic untouched.
struct AIAssistantWrapperView: View {
    // MARK: - State shared with the inner editor
    @ObservedObject var file: HTMLFile
    @State private var editorMode: EditorMode = .native
    @State private var showFindReplace = false
    @State private var selectedTag: TagFilter = .all

    // Tag filter options matching the HTML UI
    enum TagFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case language = "Language"
        case findReplace = "Find/Replace"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            // MARK: - Tag Filter Pills
            HStack(spacing: 8) {
                ForEach(TagFilter.allCases) { tag in
                    Button(action: { selectedTag = tag }) {
                        Text(tag.rawValue)
                            .font(.caption)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(selectedTag == tag ? Color.blue.opacity(0.2) : Color.clear)
                            .cornerRadius(6)
                    }
                }
            }
            .padding(.vertical, 6)
            .background(Color(uiColor: .systemGray6))

            // MARK: - Accordion for code block options
            if selectedTag == .all || selectedTag == .language {
                DisclosureGroup("Code Block Options") {
                    VStack(alignment: .leading, spacing: 8) {
                        // Language selector
                        Picker("Language", selection: $editorMode) {
                            ForEach(EditorMode.allCases, id: \ .self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        // Insert Genmoji button
                        Button("Insert Genmoji From Clipboard") {
                            // Forward to the inner view via Notification
                            NotificationCenter.default.post(name: NSNotification.Name("InsertGenmoji"), object: nil)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .padding(.horizontal)
                .background(Color(uiColor: .systemGray5))
                .cornerRadius(8)
                .padding(.horizontal)
            }

            // MARK: - Snap Cards for quick toggles
            if selectedTag == .all || selectedTag == .findReplace {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        CardView(title: "Toggle Find/Replace", icon: "magnifyingglass") {
                            withAnimation { showFindReplace.toggle() }
                        }
                        CardView(title: "Native Mode", icon: "textformat") {
                            editorMode = .native
                        }
                        CardView(title: "Highlight Mode", icon: "globe") {
                            editorMode = .highlight
                        }
                    }
                    .padding(.horizontal)
                }
                .frame(height: 80)
            }

        // MARK: - Embedded original assistant view
            AIAssistantView(file: file)
        }
    }
}
 
// Simple card used in the snap‑card row
struct CardView: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack {
                Image(systemName: icon)
                    .font(.title2)
                Text(title)
                    .font(.caption)
            }
            .frame(width: 70, height: 70)
            .background(Color(uiColor: .systemGray5))
            .cornerRadius(8)
        }
    }
}

// MARK: - Preview
struct AIAssistantWrapperView_Previews: PreviewProvider {
    static var previews: some View {
        // Provide a dummy HTMLFile for preview purposes
        let dummy = HTMLFile(id: UUID(), fileName: "example.swift", content: "// code")
        AIAssistantWrapperView(file: dummy)
            .environmentObject(EditorState.default)
    }
}
