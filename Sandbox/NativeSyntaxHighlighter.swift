//
//  NativeSyntaxHighlighter.swift
//  Private Viewer
//
//  Native Swift-based syntax highlighting with line numbers and embedded language support
//

import SwiftUI
import UIKit

struct NativeSyntaxHighlightedEditor: UIViewRepresentable {
    @Binding var text: String
    let language: CodeLanguage
    var showLineNumbers: Bool = true
    var allowSmartInput: Bool = false
    var plainMode: Bool = false
    var fileExtension: String = ""
    var fileId: UUID
    var searchText: String? = nil
    /// When set, the editor will select + scroll to this range (gated by `selectionTrigger`)
    var selectedRange: NSRange? = nil
    /// Change this value to trigger selection/scroll (prevents stealing cursor on every update)
    var selectionTrigger: UUID? = nil
    
    func makeUIView(context: Context) -> LineNumberTextView {
        let textView = LineNumberTextView()
        textView.configure(showLineNumbers: showLineNumbers)
        textView.configureInputOptions(allowSmartInput: allowSmartInput)
        textView.currentFileExtension = fileExtension
        EditorExportRegistry.shared.register(fileId: fileId) {
            textView.exportTextForSave(fileExtension: fileExtension)
        }
        EditorExportRegistry.shared.registerInserter(fileId: fileId) { snippet in
            textView.insertTextAtCursor(snippet)
        }
        EditorExportRegistry.shared.registerUndoRedo(
            fileId: fileId,
            undo: { [weak textView] in textView?.mainTextView.undoManager?.undo() },
            redo: { [weak textView] in textView?.mainTextView.undoManager?.redo() },
            canUndo: { [weak textView] in textView?.mainTextView.undoManager?.canUndo ?? false },
            canRedo: { [weak textView] in textView?.mainTextView.undoManager?.canRedo ?? false }
        )
        textView.onTextChange = { newText in
            DispatchQueue.main.async {
                self.text = newText
            }
        }
        return textView
    }
    
    func updateUIView(_ textView: LineNumberTextView, context: Context) {
        EditorExportRegistry.shared.register(fileId: fileId) {
            textView.exportTextForSave(fileExtension: fileExtension)
        }
        EditorExportRegistry.shared.registerInserter(fileId: fileId) { snippet in
            textView.insertTextAtCursor(snippet)
        }
        EditorExportRegistry.shared.registerUndoRedo(
            fileId: fileId,
            undo: { [weak textView] in textView?.mainTextView.undoManager?.undo() },
            redo: { [weak textView] in textView?.mainTextView.undoManager?.redo() },
            canUndo: { [weak textView] in textView?.mainTextView.undoManager?.canUndo ?? false },
            canRedo: { [weak textView] in textView?.mainTextView.undoManager?.canRedo ?? false }
        )
        textView.configureInputOptions(allowSmartInput: allowSmartInput)
        textView.currentFileExtension = fileExtension
        // Avoid resetting attributed text while the user is composing (e.g., Genmoji/IME).
        if textView.mainTextView.isFirstResponder, textView.mainTextView.markedTextRange != nil {
            return
        }
        if plainMode {
            if !textView.mainTextView.isFirstResponder && textView.mainTextView.text != text {
                textView.mainTextView.text = text
                textView.updateLineNumbers()
            }
            return
        }
        // When smart input is enabled, avoid re-highlighting to preserve attachments.
        if allowSmartInput {
            if !textView.mainTextView.isFirstResponder && textView.mainTextView.text != text {
                textView.mainTextView.text = text
                textView.updateLineNumbers()
            }
            return
        }
        // Preserve attachments (Genmoji) by skipping re-highlight once attachments exist.
        if textView.hasTextAttachments() {
            return
        }

        // Highlight (and optionally overlay "current match" highlight)
        func applyHighlight() {
            let base = SyntaxHighlighter.highlight(
                text: text,
                language: language,
                searchText: searchText
            )
            let highlighted = NSMutableAttributedString(attributedString: base)

            if let r = selectedRange,
               r.location != NSNotFound,
               r.length > 0,
               NSMaxRange(r) <= highlighted.length {
                highlighted.addAttribute(
                    .backgroundColor,
                    value: UIColor.systemOrange.withAlphaComponent(0.45),
                    range: r
                )
            }

            textView.mainTextView.attributedText = highlighted
            textView.updateLineNumbers()
        }

        if textView.mainTextView.text != text {
            applyHighlight()
        } else if let search = searchText, !search.isEmpty {
            // Update search highlighting without full re-highlight
            applyHighlight()
        } else if textView.consumeNeedsRehighlight() {
            applyHighlight()
        }

        // Selection + scroll (only when trigger changes)
        if let trigger = selectionTrigger,
           trigger != context.coordinator.lastSelectionTrigger,
           let r = selectedRange,
           r.location != NSNotFound,
           r.length > 0,
           r.location + r.length <= (textView.mainTextView.text as NSString).length {
            context.coordinator.lastSelectionTrigger = trigger
            textView.mainTextView.selectedRange = r
            textView.mainTextView.scrollRangeToVisible(r)
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    static func dismantleUIView(_ uiView: LineNumberTextView, coordinator: Coordinator) {
        EditorExportRegistry.shared.unregister(fileId: coordinator.parent.fileId)
    }
    
    class Coordinator: NSObject {
        var parent: NativeSyntaxHighlightedEditor
        var lastSelectionTrigger: UUID = UUID()
        
        init(_ parent: NativeSyntaxHighlightedEditor) {
            self.parent = parent
        }
    }
}

// MARK: - Line Number Text View
class LineNumberTextView: UIView, UITextViewDelegate {
    let mainTextView = UITextView()
    let lineNumberView = UITextView()
    var onTextChange: ((String) -> Void)?
    private var showingLineNumbers = true
    private var allowSmartInput = false
    private var hasAttachments = false
    private var lastAttributedWithAttachments: NSAttributedString?
    private var needsRehighlight = false
    var currentFileExtension: String = ""
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    func configure(showLineNumbers: Bool) {
        self.showingLineNumbers = showLineNumbers
        lineNumberView.isHidden = !showLineNumbers
        setNeedsLayout()
    }

    func configureInputOptions(allowSmartInput: Bool) {
        guard self.allowSmartInput != allowSmartInput else { return }
        self.allowSmartInput = allowSmartInput
        mainTextView.autocorrectionType = allowSmartInput ? .yes : .no
        mainTextView.spellCheckingType = allowSmartInput ? .yes : .no
        mainTextView.smartQuotesType = allowSmartInput ? .yes : .no
        mainTextView.smartDashesType = allowSmartInput ? .yes : .no
        mainTextView.smartInsertDeleteType = allowSmartInput ? .yes : .no
        mainTextView.keyboardType = .default
        mainTextView.textContentType = nil
        mainTextView.allowsEditingTextAttributes = true
    }
    
    private func setup() {
        // Line number view setup
        lineNumberView.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        lineNumberView.backgroundColor = UIColor.systemGray6
        lineNumberView.textColor = UIColor.systemGray
        lineNumberView.isEditable = false
        lineNumberView.isSelectable = false
        lineNumberView.textAlignment = .right
        lineNumberView.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 8)
        lineNumberView.showsVerticalScrollIndicator = false
        addSubview(lineNumberView)
        
        // Main text view setup
        mainTextView.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        mainTextView.backgroundColor = .systemBackground
        mainTextView.textColor = .label
        mainTextView.delegate = self
        mainTextView.autocapitalizationType = .none
        mainTextView.autocorrectionType = .no
        mainTextView.smartQuotesType = .no
        mainTextView.smartDashesType = .no
        mainTextView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        addSubview(mainTextView)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        
        let lineNumberWidth: CGFloat = showingLineNumbers ? 50 : 0
        lineNumberView.frame = CGRect(x: 0, y: 0, width: lineNumberWidth, height: bounds.height)
        mainTextView.frame = CGRect(x: lineNumberWidth, y: 0, width: bounds.width - lineNumberWidth, height: bounds.height)
    }
    
    func updateLineNumbers() {
        guard showingLineNumbers else { return }
        
        let text = mainTextView.text ?? ""
        let lines = text.components(separatedBy: "\n")
        let lineNumbers = (1...lines.count).map { String($0) }.joined(separator: "\n")
        
        lineNumberView.text = lineNumbers
        
        // Sync scroll position
        lineNumberView.contentOffset = mainTextView.contentOffset
    }
    
    // MARK: - UITextViewDelegate
    func textViewDidChange(_ textView: UITextView) {
        updateLineNumbers()
        if self.detectAndStoreAttachments() {
            hasAttachments = true
            if shouldInlineAttachments() {
                inlineAttachmentsIntoHTML()
            }
        }
        needsRehighlight = true
        onTextChange?(textView.text)
    }
    
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView == mainTextView {
            lineNumberView.contentOffset = mainTextView.contentOffset
        }
    }
    
    // MARK: - Export with attachments (Genmoji)
    func exportTextForSave(fileExtension: String) -> String {
        let attributed = lastAttributedWithAttachments
            ?? mainTextView.attributedText
            ?? NSAttributedString(string: mainTextView.text ?? "")
        let fullRange = NSRange(location: 0, length: attributed.length)
        var output = ""
        let ext = fileExtension.lowercased()
        _ = ext == "html" || ext == "htm"
        let isMarkdown = ext == "md" || ext == "markdown"

        attributed.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
            if let attachment = attrs[.attachment] as? NSTextAttachment {
                guard let src = self.storeAttachmentAndReturnURL(attachment) else {
                    output += "[genmoji]"
                    return
                }
                if isMarkdown {
                    output += "![genmoji](\(src))"
                } else {
                    output += "[genmoji](\(src))"
                }
            } else {
                let substring = (attributed.string as NSString).substring(with: range)
                output += substring
            }
        }
        return output
    }

    func insertTextAtCursor(_ text: String) {
        let textView = mainTextView
        if let range = textView.selectedTextRange {
            textView.replace(range, withText: text)
        } else {
            textView.insertText(text)
        }
        updateLineNumbers()
        onTextChange?(textView.text)
    }

    func hasTextAttachments() -> Bool {
        if hasAttachments { return true }
        return detectAndStoreAttachments()
    }

    func consumeNeedsRehighlight() -> Bool {
        let value = needsRehighlight
        needsRehighlight = false
        return value
    }

    private func detectAndStoreAttachments() -> Bool {
        let attributed = mainTextView.attributedText ?? NSAttributedString(string: "")
        var found = false
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length), options: []) { attrs, _, stop in
            if attrs[.attachment] != nil {
                found = true
                stop.pointee = true
            }
        }
        if found {
            lastAttributedWithAttachments = attributed.copy() as? NSAttributedString
        }
        return found
    }

    private func shouldInlineAttachments() -> Bool {
        let ext = currentFileExtension.lowercased()
        return ext == "html" || ext == "htm"
    }

    private func inlineAttachmentsIntoHTML() {
        guard let attributed = mainTextView.attributedText else { return }
        let mutable = NSMutableAttributedString(attributedString: attributed)
        let fullRange = NSRange(location: 0, length: mutable.length)
        var replacements: [(NSRange, String)] = []

        mutable.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
            if let attachment = attrs[.attachment] as? NSTextAttachment,
               let src = self.storeAttachmentAndReturnURL(attachment) {
                let token = "[genmoji](\(src))"
                replacements.append((range, token))
            }
        }

        guard !replacements.isEmpty else { return }
        for (range, html) in replacements.reversed() {
            mutable.replaceCharacters(in: range, with: html)
        }
        mainTextView.text = mutable.string
        lastAttributedWithAttachments = mutable.copy() as? NSAttributedString
        hasAttachments = false
    }

    private func storeAttachmentAndReturnURL(_ attachment: NSTextAttachment) -> String? {
        let filename = "genmoji_\(UUID().uuidString).png"
        let destination = AppAssetsSchemeHandler.appAssetsDirectory.appendingPathComponent(filename)

        var data: Data? = nil
        if let image = attachment.image {
            data = image.pngData()
        } else if let fileData = attachment.fileWrapper?.regularFileContents {
            data = fileData
        } else if let image = attachment.image(forBounds: attachment.bounds, textContainer: nil, characterIndex: 0) {
            data = image.pngData()
        }

        guard let out = data else { return nil }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try out.write(to: destination)
            return "appassets://localhost/\(filename)"
        } catch {
            return nil
        }
    }

}

// MARK: - Syntax Highlighter
class SyntaxHighlighter {
    
    static func highlight(text: String, language: CodeLanguage, searchText: String? = nil) -> NSAttributedString {
        let attributedString = NSMutableAttributedString(string: text)
        let fullRange = NSRange(location: 0, length: text.utf16.count)
        
        // Base formatting
        let font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        attributedString.addAttribute(.font, value: font, range: fullRange)
        attributedString.addAttribute(.foregroundColor, value: UIColor.label, range: fullRange)
        
        // Language-specific highlighting
        switch language {
        case .javascript, .typescript, .jsx:
            highlightJavaScript(attributedString: attributedString, text: text)
        case .python:
            highlightPython(attributedString: attributedString, text: text)
        case .html:
            highlightHTML(attributedString: attributedString, text: text)
        case .css:
            highlightCSS(attributedString: attributedString, text: text)
        case .c, .cpp:
            highlightC(attributedString: attributedString, text: text)
        case .swift:
            highlightSwift(attributedString: attributedString, text: text)
        case .rust:
            highlightRust(attributedString: attributedString, text: text)
        case .go:
            highlightGo(attributedString: attributedString, text: text)
        case .ruby:
            highlightRuby(attributedString: attributedString, text: text)
        case .kotlin:
            highlightKotlin(attributedString: attributedString, text: text)
        case .csharp:
            highlightCSharp(attributedString: attributedString, text: text)
        case .dart:
            highlightDart(attributedString: attributedString, text: text)
        case .r:
            highlightR(attributedString: attributedString, text: text)
        case .json:
            highlightJSON(attributedString: attributedString, text: text)
        case .markdown:
            highlightMarkdown(attributedString: attributedString, text: text)
        default:
            break
        }
        
        // Search highlighting (yellow background)
        if let search = searchText, !search.isEmpty {
            highlightSearchMatches(attributedString: attributedString, text: text, searchText: search)
        }
        
        return attributedString
    }
    
    // MARK: - Search Highlighting
    private static func highlightSearchMatches(attributedString: NSMutableAttributedString, text: String, searchText: String) {
        var searchRange = text.startIndex..<text.endIndex
        while let range = text.range(of: searchText, options: .caseInsensitive, range: searchRange) {
            let nsRange = NSRange(range, in: text)
            attributedString.addAttribute(.backgroundColor, value: UIColor.systemYellow, range: nsRange)
            searchRange = range.upperBound..<text.endIndex
        }
    }
    
    // MARK: - Swift Highlighting
    private static func highlightSwift(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["func", "var", "let", "class", "struct", "enum", "protocol", "extension",
                       "if", "else", "guard", "switch", "case", "default", "for", "while", "repeat",
                       "return", "break", "continue", "throw", "throws", "rethrows", "try", "catch",
                       "import", "typealias", "associatedtype", "init", "deinit", "subscript",
                       "static", "override", "final", "open", "public", "internal", "fileprivate", "private",
                       "lazy", "weak", "unowned", "mutating", "nonmutating", "convenience", "required",
                       "self", "Self", "super", "nil", "true", "false", "as", "is", "in", "where",
                       "@State", "@Binding", "@Published", "@ObservedObject", "@StateObject", "@Environment",
                       "@EnvironmentObject", "@MainActor", "@escaping", "@autoclosure", "@available",
                       "some", "any", "async", "await", "actor", "isolated", "nonisolated"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemPink)
        
        // Types (capitalized words)
        let typePattern = #"\b[A-Z][a-zA-Z0-9]*\b"#
        highlightPattern(attributedString: attributedString, text: text, pattern: typePattern, color: .systemTeal)
        
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - HTML with Embedded Languages
    private static func highlightHTML(attributedString: NSMutableAttributedString, text: String) {
        // HTML tags (purple)
        let tagPattern = #"</?[a-zA-Z][a-zA-Z0-9]*"#
        highlightPattern(attributedString: attributedString, text: text, pattern: tagPattern, color: .systemPurple)
        
        // HTML attributes (orange)
        let attrPattern = #"\s+[a-zA-Z-]+="#
        highlightPattern(attributedString: attributedString, text: text, pattern: attrPattern, color: .systemOrange)
        
        // Closing brackets
        let bracketPattern = #"/?>"#
        highlightPattern(attributedString: attributedString, text: text, pattern: bracketPattern, color: .systemPurple)
        
        // External file references (src, href) - cyan for links
        let linkPattern = #"(src|href)="[^"]*""#
        highlightPattern(attributedString: attributedString, text: text, pattern: linkPattern, color: .systemCyan)
        
        // Embedded <script> content - JavaScript colors (yellow keywords)
        highlightEmbeddedScript(attributedString: attributedString, text: text)
        
        // Embedded <style> content - CSS colors (blue properties)
        highlightEmbeddedStyle(attributedString: attributedString, text: text)
        
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
    }
    
    private static func highlightEmbeddedScript(attributedString: NSMutableAttributedString, text: String) {
        let scriptPattern = #"<script[^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: scriptPattern, options: [.caseInsensitive]) else { return }
        
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
        for match in matches {
            if match.numberOfRanges > 1 {
                let contentRange = match.range(at: 1)
                // Apply JavaScript keyword highlighting within script tags
                let jsKeywords = ["function", "const", "let", "var", "if", "else", "return", "for", "while",
                                 "class", "import", "export", "async", "await", "true", "false", "null"]
                for keyword in jsKeywords {
                    let keywordPattern = "\\b\(keyword)\\b"
                    if let keywordRegex = try? NSRegularExpression(pattern: keywordPattern, options: []) {
                        let keywordMatches = keywordRegex.matches(in: text, options: [], range: contentRange)
                        for km in keywordMatches {
                            attributedString.addAttribute(.foregroundColor, value: UIColor.systemYellow, range: km.range)
                        }
                    }
                }
            }
        }
    }
    
    private static func highlightEmbeddedStyle(attributedString: NSMutableAttributedString, text: String) {
        let stylePattern = #"<style[^>]*>([\s\S]*?)</style>"#
        guard let regex = try? NSRegularExpression(pattern: stylePattern, options: [.caseInsensitive]) else { return }
        
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
        for match in matches {
            if match.numberOfRanges > 1 {
                let contentRange = match.range(at: 1)
                // Apply CSS property highlighting within style tags
                let propertyPattern = #"[a-zA-Z-]+:"#
                if let propRegex = try? NSRegularExpression(pattern: propertyPattern, options: []) {
                    let propMatches = propRegex.matches(in: text, options: [], range: contentRange)
                    for pm in propMatches {
                        attributedString.addAttribute(.foregroundColor, value: UIColor.systemBlue, range: pm.range)
                    }
                }
            }
        }
    }
    
    // MARK: - JavaScript/TypeScript Highlighting
    private static func highlightJavaScript(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["function", "const", "let", "var", "if", "else", "for", "while",
                       "return", "class", "import", "export", "async", "await", "try", "catch",
                       "finally", "throw", "new", "this", "super", "extends", "implements",
                       "interface", "type", "enum", "namespace", "module", "default", "from",
                       "as", "of", "in", "typeof", "instanceof", "void", "null", "undefined",
                       "true", "false", "break", "continue", "switch", "case", "do", "with"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - Python Highlighting
    private static func highlightPython(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["def", "class", "if", "elif", "else", "for", "while", "try", "except",
                       "finally", "with", "as", "import", "from", "return", "yield", "pass",
                       "break", "continue", "lambda", "and", "or", "not", "in", "is", "None",
                       "True", "False", "async", "await", "raise", "assert", "del", "global",
                       "nonlocal"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        
        // Python comments (#)
        let hashCommentPattern = #"#.*"#
        highlightPattern(attributedString: attributedString, text: text, pattern: hashCommentPattern, color: .systemGray)
        
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - CSS Highlighting
    private static func highlightCSS(attributedString: NSMutableAttributedString, text: String) {
        // CSS selectors (before {)
        let selectorPattern = #"[^{}]+(?=\{)"#
        highlightPattern(attributedString: attributedString, text: text, pattern: selectorPattern, color: .systemPurple)
        
        // CSS properties
        let propertyPattern = #"[a-zA-Z-]+(?=:)"#
        highlightPattern(attributedString: attributedString, text: text, pattern: propertyPattern, color: .systemBlue)
        
        // CSS values (after :)
        let valuePattern = #":\s*[^;{}]+"#
        highlightPattern(attributedString: attributedString, text: text, pattern: valuePattern, color: .systemTeal)
        
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - C/C++ Highlighting
    private static func highlightC(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["if", "else", "for", "while", "do", "switch", "case", "break",
                       "continue", "return", "goto", "typedef", "struct", "union", "enum",
                       "const", "static", "extern", "volatile", "register", "auto", "void",
                       "char", "short", "int", "long", "float", "double", "signed", "unsigned",
                       "bool", "true", "false", "NULL", "include", "define", "ifdef", "ifndef",
                       "endif", "pragma", "class", "public", "private", "protected", "virtual",
                       "template", "namespace", "using", "new", "delete", "this", "operator"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        
        // Preprocessor directives
        let preprocessorPattern = #"#\s*\w+"#
        highlightPattern(attributedString: attributedString, text: text, pattern: preprocessorPattern, color: .systemPurple)
        
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - Rust Highlighting
    private static func highlightRust(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["fn", "let", "mut", "const", "static", "if", "else", "match", "for",
                       "while", "loop", "break", "continue", "return", "struct", "enum",
                       "impl", "trait", "mod", "use", "pub", "crate", "super", "self",
                       "Self", "async", "await", "move", "ref", "unsafe", "extern", "type",
                       "where", "dyn", "box", "true", "false", "None", "Some", "Ok", "Err"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - Go Highlighting
    private static func highlightGo(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["package", "import", "func", "var", "const", "type", "struct",
                       "interface", "if", "else", "for", "range", "switch", "case",
                       "default", "break", "continue", "return", "go", "defer", "select",
                       "chan", "map", "nil", "true", "false", "iota", "fallthrough"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - Ruby Highlighting
    private static func highlightRuby(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["def", "end", "class", "module", "if", "elsif", "else", "unless",
                       "while", "until", "for", "in", "do", "begin", "rescue", "ensure",
                       "return", "yield", "break", "next", "redo", "retry", "self", "nil",
                       "true", "false", "and", "or", "not", "alias", "undef", "super",
                       "require", "include", "extend", "attr", "attr_reader", "attr_writer"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        
        // Ruby comments (#)
        let hashCommentPattern = #"#.*"#
        highlightPattern(attributedString: attributedString, text: text, pattern: hashCommentPattern, color: .systemGray)
        
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - Kotlin Highlighting
    private static func highlightKotlin(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["fun", "val", "var", "class", "interface", "object", "enum",
                       "if", "else", "when", "for", "while", "do", "try", "catch",
                       "finally", "throw", "return", "break", "continue", "as", "is", "in",
                       "package", "import", "typealias", "this", "super", "null", "true",
                       "false", "abstract", "open", "final", "override", "private",
                       "protected", "public", "internal", "sealed", "data", "suspend"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - C# Highlighting
    private static func highlightCSharp(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["using", "namespace", "class", "struct", "interface", "enum",
                       "public", "private", "protected", "internal", "static", "readonly",
                       "const", "var", "void", "int", "string", "bool", "double", "float",
                       "if", "else", "for", "foreach", "while", "do", "switch", "case",
                       "default", "break", "continue", "return", "try", "catch", "finally",
                       "throw", "new", "this", "base", "null", "true", "false", "async", "await"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - Dart Highlighting
    private static func highlightDart(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["import", "export", "part", "library", "class", "abstract", "extends",
                       "implements", "with", "mixin", "enum", "typedef", "void", "var", "final",
                       "const", "static", "late", "required", "if", "else", "for", "in",
                       "while", "do", "switch", "case", "default", "break", "continue",
                       "return", "try", "catch", "finally", "throw", "rethrow", "assert",
                       "new", "this", "super", "null", "true", "false", "async", "await"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        highlightComments(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - R Highlighting
    private static func highlightR(attributedString: NSMutableAttributedString, text: String) {
        let keywords = ["function", "if", "else", "for", "while", "repeat", "next", "break",
                       "return", "TRUE", "FALSE", "NULL", "NA", "Inf", "NaN", "library", "require"]
        
        highlightKeywords(attributedString: attributedString, text: text, keywords: keywords, color: .systemBlue)
        highlightStrings(attributedString: attributedString, text: text)
        
        // R comments (#)
        let hashCommentPattern = #"#.*"#
        highlightPattern(attributedString: attributedString, text: text, pattern: hashCommentPattern, color: .systemGray)
        
        highlightNumbers(attributedString: attributedString, text: text)
    }
    
    // MARK: - JSON Highlighting
    private static func highlightJSON(attributedString: NSMutableAttributedString, text: String) {
        // JSON keys (before :)
        let keyPattern = #""[^"]+"\s*:"#
        highlightPattern(attributedString: attributedString, text: text, pattern: keyPattern, color: .systemBlue)
        
        // JSON values
        highlightStrings(attributedString: attributedString, text: text)
        highlightNumbers(attributedString: attributedString, text: text)
        
        // true, false, null
        let boolPattern = #"\b(true|false|null)\b"#
        highlightPattern(attributedString: attributedString, text: text, pattern: boolPattern, color: .systemOrange)
    }
    
    // MARK: - Markdown Highlighting
    private static func highlightMarkdown(attributedString: NSMutableAttributedString, text: String) {
        // Headers (# ## ###)
        let headerPattern = #"^#{1,6}\s+.*$"#
        highlightPattern(attributedString: attributedString, text: text, pattern: headerPattern, color: .systemPurple, options: .anchorsMatchLines)
        
        // Bold (**text** or __text__)
        let boldPattern = #"\*\*[^*]+\*\*|__[^_]+__"#
        highlightPattern(attributedString: attributedString, text: text, pattern: boldPattern, color: .systemOrange)
        
        // Italic (*text* or _text_)
        let italicPattern = #"\*[^*]+\*|_[^_]+_"#
        highlightPattern(attributedString: attributedString, text: text, pattern: italicPattern, color: .systemTeal)
        
        // Code blocks (```...```)
        let codeBlockPattern = #"```[\s\S]*?```"#
        highlightPattern(attributedString: attributedString, text: text, pattern: codeBlockPattern, color: .systemGreen)
        
        // Inline code (`code`)
        let inlineCodePattern = #"`[^`]+`"#
        highlightPattern(attributedString: attributedString, text: text, pattern: inlineCodePattern, color: .systemGreen)
        
        // Links [text](url)
        let linkPattern = #"\[[^\]]+\]\([^)]+\)"#
        highlightPattern(attributedString: attributedString, text: text, pattern: linkPattern, color: .systemBlue)
    }
    
    // MARK: - Common Highlighting Helpers
    private static func highlightKeywords(attributedString: NSMutableAttributedString, text: String,
                                   keywords: [String], color: UIColor) {
        for keyword in keywords {
            let pattern = "\\b\(keyword)\\b"
            highlightPattern(attributedString: attributedString, text: text, pattern: pattern, color: color)
        }
    }
    
    private static func highlightPattern(attributedString: NSMutableAttributedString, text: String,
                                         pattern: String, color: UIColor, options: NSRegularExpression.Options = []) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
                for match in matches {
            attributedString.addAttribute(.foregroundColor, value: color, range: match.range)
        }
    }
    
    private static func highlightStrings(attributedString: NSMutableAttributedString, text: String) {
        // Double-quoted strings
        let doubleQuotePattern = #""(?:[^"\\]|\\.)*""#
        highlightPattern(attributedString: attributedString, text: text, pattern: doubleQuotePattern, color: .systemGreen)
        
        // Single-quoted strings
        let singleQuotePattern = #"'(?:[^'\\]|\\.)*'"#
        highlightPattern(attributedString: attributedString, text: text, pattern: singleQuotePattern, color: .systemGreen)
        
        // Template literals (backticks)
        let templatePattern = #"`(?:[^`\\]|\\.)*`"#
        highlightPattern(attributedString: attributedString, text: text, pattern: templatePattern, color: .systemGreen)
    }
    
    private static func highlightComments(attributedString: NSMutableAttributedString, text: String) {
        // Single-line comments (//)
        let singleLinePattern = #"//.*"#
        highlightPattern(attributedString: attributedString, text: text, pattern: singleLinePattern, color: .systemGray)
        
        // Multi-line comments (/* */)
        let multiLinePattern = #"/\*[\s\S]*?\*/"#
        highlightPattern(attributedString: attributedString, text: text, pattern: multiLinePattern, color: .systemGray)
        
        // HTML comments (<!-- -->)
        let htmlCommentPattern = #"<!--[\s\S]*?-->"#
        highlightPattern(attributedString: attributedString, text: text, pattern: htmlCommentPattern, color: .systemGray)
    }
    
    private static func highlightNumbers(attributedString: NSMutableAttributedString, text: String) {
        let numberPattern = #"\b\d+\.?\d*\b"#
        highlightPattern(attributedString: attributedString, text: text, pattern: numberPattern, color: .systemOrange)
            }
        }
