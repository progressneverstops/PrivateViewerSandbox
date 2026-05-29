//
//  HTMLPatchInjector.swift
//  Private Viewer
//
//  Deterministic merge for guided local Phi pipeline (no full-file replace).
//

import Foundation

enum HTMLPatchInjector {

    /// Markers for optional targeted injection; created automatically if missing.
    static let bodyStartMarker = "<!-- pv:pipeline:body -->"
    static let bodyEndMarker = "<!-- /pv:pipeline:body -->"

    /// Trims and removes stray markdown fences so validation / injection never leave ``` visible in the DOM.
    static func stripMarkdownFences(_ raw: String) -> String {
        stripFences(raw.trimmingCharacters(in: .whitespacesAndNewlines))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Body

    /// Injects HTML fragment: prefer region between pipeline markers; else insert markers + fragment before `</body>`.
    static func injectBodyFragment(into html: String, fragment raw: String) throws -> String {
        let fragment = stripMarkdownFences(raw)
        guard !fragment.isEmpty else {
            throw HTMLPatchError.emptyFragment
        }
        let lower = html.lowercased()
        guard lower.contains("</body>") else {
            throw HTMLPatchError.noBody
        }

        let wrapped = "\n" + bodyStartMarker + "\n" + fragment + "\n" + bodyEndMarker + "\n"

        if html.contains(bodyStartMarker), html.contains(bodyEndMarker) {
            // Older builds injected this block just before </body>. Remove it and place under <body> so long pages still show the control.
            var stripped = html
            if let sRange = stripped.range(of: bodyStartMarker),
               let eRange = stripped.range(of: bodyEndMarker, range: sRange.upperBound..<stripped.endIndex) {
                stripped.removeSubrange(sRange.lowerBound..<eRange.upperBound)
            }
            return insertAfterOpeningTag(html: stripped, tag: "body", insertion: wrapped)
                ?? insertBeforeClosingTag(html: stripped, tag: "body", insertion: wrapped)
        }

        // Put the control at the top of the document flow (not before </body>), so long forms still show a theme toggle without scrolling.
        return insertAfterOpeningTag(html: html, tag: "body", insertion: wrapped)
            ?? insertBeforeClosingTag(html: html, tag: "body", insertion: wrapped)
    }

    // MARK: - Style

    /// Appends a dedicated `<style id="pv-pipeline-theme">` before `</head>`, or before `</body>` if no head close.
    static func appendThemeStyleBlock(into html: String, css raw: String) throws -> String {
        var css = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        css = stripWrappingStyleTag(css)
        css = stripFences(css)
        guard !css.isEmpty else { throw HTMLPatchError.emptyFragment }

        if let range = html.range(of: #"<style[^>]*id="pv-pipeline-theme"[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
            let afterOpen = range.upperBound
            guard let close = html.range(of: "</style>", options: .caseInsensitive, range: afterOpen..<html.endIndex) else {
                throw HTMLPatchError.parseFailed
            }
            var out = html
            out.replaceSubrange(afterOpen..<close.lowerBound, with: "\n" + css + "\n")
            return out
        }

        let block = "\n<style id=\"pv-pipeline-theme\">\n" + css + "\n</style>\n"
        if let r = html.range(of: "</head>", options: .caseInsensitive) {
            var out = html
            out.insert(contentsOf: block, at: r.lowerBound)
            return out
        }
        return insertBeforeClosingTag(html: html, tag: "body", insertion: block)
    }

    // MARK: - Script

    /// Appends `<script id="pv-pipeline-script">` before `</body>`.
    static func appendPipelineScript(into html: String, js raw: String) throws -> String {
        var js = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        js = stripWrappingScriptTag(js)
        js = stripFences(js)
        guard !js.isEmpty else { throw HTMLPatchError.emptyFragment }

        if let range = html.range(of: #"<script[^>]*id="pv-pipeline-script"[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
            let afterOpen = range.upperBound
            guard let close = html.range(of: "</script>", options: .caseInsensitive, range: afterOpen..<html.endIndex) else {
                throw HTMLPatchError.parseFailed
            }
            var out = html
            out.replaceSubrange(afterOpen..<close.lowerBound, with: "\n" + js + "\n")
            return out
        }

        let block = "\n<script id=\"pv-pipeline-script\">\n" + js + "\n</script>\n"
        return insertBeforeClosingTag(html: html, tag: "body", insertion: block)
    }

    // MARK: - Internals

    private static func insertBeforeClosingTag(html: String, tag: String, insertion: String) -> String {
        let needle = "</\(tag)>"
        guard let r = html.range(of: needle, options: .caseInsensitive) else { return html }
        var out = html
        out.insert(contentsOf: insertion, at: r.lowerBound)
        return out
    }

    /// Inserts immediately after the first `<tag ...>` opening tag (first `>`). Returns nil if the open tag is not found.
    private static func insertAfterOpeningTag(html: String, tag: String, insertion: String) -> String? {
        let open = "<\(tag)"
        guard let start = html.range(of: open, options: .caseInsensitive) else { return nil }
        guard let gt = html.range(of: ">", range: start.upperBound..<html.endIndex) else { return nil }
        var out = html
        out.insert(contentsOf: insertion, at: gt.upperBound)
        return out
    }

    private static func stripFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasPrefix("```") {
            t.removeFirst(3)
            if let nl = t.firstIndex(of: "\n") {
                t = String(t[t.index(after: nl)...])
            }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if t.hasSuffix("```") {
            t = String(t.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t
    }

    private static func stripWrappingStyleTag(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = t.lowercased()
        if lower.hasPrefix("<style") {
            if let gt = t.firstIndex(of: ">") {
                t = String(t[t.index(after: gt)...])
            }
        }
        if lower.hasSuffix("</style>") || t.lowercased().hasSuffix("</style>") {
            if let r = t.range(of: "</style>", options: .caseInsensitive) {
                t = String(t[..<r.lowerBound])
            }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripWrappingScriptTag(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = t.lowercased()
        if lower.hasPrefix("<script") {
            if let gt = t.firstIndex(of: ">") {
                t = String(t[t.index(after: gt)...])
            }
        }
        if t.lowercased().hasSuffix("</script>") {
            if let r = t.range(of: "</script>", options: .caseInsensitive) {
                t = String(t[..<r.lowerBound])
            }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum HTMLPatchError: LocalizedError {
    case emptyFragment
    case noBody
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .emptyFragment: return "Model returned an empty fragment for this step."
        case .noBody: return "File has no </body> — not valid HTML for injection."
        case .parseFailed: return "Could not locate style/script block to update."
        }
    }
}
