import SwiftUI

/// Editor mode for the code editor
enum EditorMode: String, CaseIterable {
    case plain = "Plain"
    case native = "Native"
    case highlight = "Highlight.js"
}

/// Editor state used by ``CodeEditorView`` for managing search functionality.
/// This class coordinates search state across different editor modes and components.
final class EditorState: ObservableObject {
    // The current editor mode – plain, native or highlight.js
    @Published var mode: EditorMode = .plain

    // Show/hide the find‑replace UI
    @Published var showFindReplace: Bool = false

    // Search text used by the find‑replace functionality
    @Published var searchText: String = ""
    
    // Replace text used by the find‑replace functionality
    @Published var replaceText: String = ""
    
    // Number of matches found for current search
    @Published var matchCount: Int = 0
    
    // Index of currently selected match (1-based)
    @Published var currentMatchIndex: Int = 0
    
    // Whether search should be case-sensitive
    @Published var caseSensitive: Bool = false
    
    // Selected match range for highlighting
    @Published var selectedMatchNSRange: NSRange? = nil
    
    // Selection trigger for forcing UI updates
    @Published var selectionTrigger: UUID = UUID()
}

// Provide a default instance for previews or simple usage.
extension EditorState {
    static let `default` = EditorState()
}