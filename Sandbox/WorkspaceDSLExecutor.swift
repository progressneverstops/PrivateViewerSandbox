//
//  WorkspaceDSLExecutor.swift
//  Private Viewer
//
//  Deterministic DSL for repetitive code edits (HTML/JS/CSS/TS).
//  Called as a tool from the agentic loop — returns modified file text for review.
//

import Foundation

enum WorkspaceDSLExecutor {

    // MARK: - Public entry point

    /// Execute a DSL program dict (parsed from JSON the model emitted).
    /// Returns a human-readable result: the modified file content or an error description.
    static func execute(_ program: [String: Any]) -> String {
        guard let op = program["op"] as? String else {
            return "Error: missing \"op\" field"
        }
        guard let path = program["path"] as? String, !path.isEmpty else {
            return "Error: missing \"path\" field"
        }

        let fm = FileManager.default
        guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return "Error: no documents directory"
        }
        let rootURL = HTMLFileManager.shared.workspaceRootURL ?? docsURL
        let fileURL = rootURL.appendingPathComponent(path)

        switch op {

        // ── Text transforms ──────────────────────────────────────────────

        case "replace_text":
            return replaceText(fileURL: fileURL, path: path, program: program)

        case "insert_after":
            return insertRelative(fileURL: fileURL, path: path, program: program, position: .after)

        case "insert_before":
            return insertRelative(fileURL: fileURL, path: path, program: program, position: .before)

        case "delete_lines":
            return deleteLines(fileURL: fileURL, path: path, program: program)

        case "rename_symbol":
            return renameSymbol(fileURL: fileURL, path: path, program: program)

        case "wrap_block":
            return wrapBlock(fileURL: fileURL, path: path, program: program)

        case "apply_template":
            return applyTemplate(program: program)

        // ── CSS-specific ─────────────────────────────────────────────────

        case "update_css_property":
            return updateCSSProperty(fileURL: fileURL, path: path, program: program)

        case "add_css_rule":
            return addCSSRule(fileURL: fileURL, path: path, program: program)

        // ── TypeScript conversion ────────────────────────────────────────

        case "convert_to_typescript":
            return convertToTypeScript(fileURL: fileURL, path: path, rootURL: rootURL)

        default:
            return "Error: unknown op \"\(op)\""
        }
    }

    // MARK: - Ops

    private static func readFile(_ url: URL, _ path: String) -> (String, String)? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return (text, path)
    }

    // replace_text: { path, find, replace, regex? }
    private static func replaceText(fileURL: URL, path: String, program: [String: Any]) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let find = program["find"] as? String else { return "Error: missing \"find\"" }
        let replacement = program["replace"] as? String ?? ""
        let useRegex = program["regex"] as? Bool ?? false

        let result: String
        if useRegex {
            guard let regex = try? NSRegularExpression(pattern: find) else { return "Error: invalid regex" }
            let range = NSRange(text.startIndex..., in: text)
            result = regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
        } else {
            result = text.replacingOccurrences(of: find, with: replacement)
        }
        if result == text { return "No changes: \"\(find)\" not found in \(path)" }
        return "--- Modified \(path) ---\n\(result)"
    }

    private enum InsertPosition { case before, after }

    // insert_after / insert_before: { path, pattern, content }
    private static func insertRelative(fileURL: URL, path: String, program: [String: Any], position: InsertPosition) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let pattern = program["pattern"] as? String else { return "Error: missing \"pattern\"" }
        guard let content = program["content"] as? String else { return "Error: missing \"content\"" }

        var lines = text.components(separatedBy: "\n")
        var inserted = false
        for i in (0..<lines.count).reversed() {
            if lines[i].contains(pattern) {
                let idx = position == .after ? i + 1 : i
                lines.insert(content, at: idx)
                inserted = true
                break
            }
        }
        guard inserted else { return "No changes: pattern \"\(pattern)\" not found in \(path)" }
        return "--- Modified \(path) ---\n\(lines.joined(separator: "\n"))"
    }

    // delete_lines: { path, pattern, regex? }
    private static func deleteLines(fileURL: URL, path: String, program: [String: Any]) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let pattern = program["pattern"] as? String else { return "Error: missing \"pattern\"" }
        let useRegex = program["regex"] as? Bool ?? false

        let lines = text.components(separatedBy: "\n")
        let filtered: [String]
        if useRegex, let regex = try? NSRegularExpression(pattern: pattern) {
            filtered = lines.filter { line in
                regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) == nil
            }
        } else {
            filtered = lines.filter { !$0.contains(pattern) }
        }
        if filtered.count == lines.count { return "No changes: pattern not found in \(path)" }
        let removed = lines.count - filtered.count
        return "--- Modified \(path) (removed \(removed) lines) ---\n\(filtered.joined(separator: "\n"))"
    }

    // rename_symbol: { path, old_name, new_name }
    private static func renameSymbol(fileURL: URL, path: String, program: [String: Any]) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let oldName = program["old_name"] as? String else { return "Error: missing \"old_name\"" }
        guard let newName = program["new_name"] as? String else { return "Error: missing \"new_name\"" }

        // Word-boundary replacement to avoid partial matches
        guard let regex = try? NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: oldName))\\b") else {
            return "Error: could not build regex for \"\(oldName)\""
        }
        let range = NSRange(text.startIndex..., in: text)
        let count = regex.numberOfMatches(in: text, range: range)
        if count == 0 { return "No changes: \"\(oldName)\" not found in \(path)" }
        let result = regex.stringByReplacingMatches(in: text, range: range, withTemplate: newName)
        return "--- Modified \(path) (renamed \(count) occurrences) ---\n\(result)"
    }

    // wrap_block: { path, start_pattern, end_pattern, before, after }
    private static func wrapBlock(fileURL: URL, path: String, program: [String: Any]) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let startPattern = program["start_pattern"] as? String else { return "Error: missing \"start_pattern\"" }
        guard let endPattern = program["end_pattern"] as? String else { return "Error: missing \"end_pattern\"" }
        let wrapBefore = program["before"] as? String ?? ""
        let wrapAfter = program["after"] as? String ?? ""

        var lines = text.components(separatedBy: "\n")
        var startIdx: Int?
        var endIdx: Int?
        for (i, line) in lines.enumerated() {
            if startIdx == nil && line.contains(startPattern) { startIdx = i }
            if startIdx != nil && line.contains(endPattern) { endIdx = i; break }
        }
        guard let s = startIdx, let e = endIdx else {
            return "No changes: could not find block bounded by \"\(startPattern)\" … \"\(endPattern)\" in \(path)"
        }
        lines.insert(wrapBefore, at: s)
        lines.insert(wrapAfter, at: e + 2) // +2 because we just inserted one line before
        return "--- Modified \(path) ---\n\(lines.joined(separator: "\n"))"
    }

    // apply_template: { template, slots: { key: value } }
    private static func applyTemplate(program: [String: Any]) -> String {
        guard let template = program["template"] as? String else { return "Error: missing \"template\"" }
        guard let slots = program["slots"] as? [String: String] else { return "Error: missing \"slots\" dict" }
        var result = template
        for (key, value) in slots {
            result = result.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
        return "--- Template output ---\n\(result)"
    }

    // MARK: - CSS ops

    // update_css_property: { path, selector, property, value }
    private static func updateCSSProperty(fileURL: URL, path: String, program: [String: Any]) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let selector = program["selector"] as? String else { return "Error: missing \"selector\"" }
        guard let property = program["property"] as? String else { return "Error: missing \"property\"" }
        guard let newValue = program["value"] as? String else { return "Error: missing \"value\"" }

        // Strategy: find the selector block, then find the property line within it
        let escapedSel = NSRegularExpression.escapedPattern(for: selector)
        let blockPattern = "\(escapedSel)\\s*\\{[^}]*\\}"
        guard let blockRegex = try? NSRegularExpression(pattern: blockPattern, options: [.dotMatchesLineSeparators]) else {
            return "Error: invalid selector pattern"
        }
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard let blockMatch = blockRegex.firstMatch(in: text, range: fullRange) else {
            return "No changes: selector \"\(selector)\" not found in \(path)"
        }

        let blockStr = nsText.substring(with: blockMatch.range)
        let escapedProp = NSRegularExpression.escapedPattern(for: property)
        let propPattern = "(\(escapedProp)\\s*:\\s*)([^;]+)(;)"
        guard let propRegex = try? NSRegularExpression(pattern: propPattern) else {
            return "Error: invalid property pattern"
        }
        let nsBlock = blockStr as NSString
        let propRange = NSRange(location: 0, length: nsBlock.length)
        guard propRegex.firstMatch(in: blockStr, range: propRange) != nil else {
            return "No changes: property \"\(property)\" not found in selector \"\(selector)\" in \(path)"
        }
        let newBlock = propRegex.stringByReplacingMatches(in: blockStr, range: propRange, withTemplate: "$1\(newValue)$3")
        let result = nsText.replacingCharacters(in: blockMatch.range, with: newBlock)
        return "--- Modified \(path) ---\n\(result)"
    }

    // add_css_rule: { path, rule } — appends a CSS rule block to end of file
    private static func addCSSRule(fileURL: URL, path: String, program: [String: Any]) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard let rule = program["rule"] as? String else { return "Error: missing \"rule\"" }
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n\(rule)\n"
        return "--- Modified \(path) ---\n\(result)"
    }

    // MARK: - TypeScript conversion

    // convert_to_typescript: { path } — deterministic JS → TS pass (renames + adds `: any` stubs)
    private static func convertToTypeScript(fileURL: URL, path: String, rootURL: URL) -> String {
        guard let (text, _) = readFile(fileURL, path) else { return "Error: cannot read \(path)" }
        guard path.hasSuffix(".js") || path.hasSuffix(".jsx") else {
            return "Error: convert_to_typescript requires a .js or .jsx file, got \(path)"
        }

        var result = text

        // 1. Add `: any` to untyped function params: function foo(a, b) → function foo(a: any, b: any)
        if let paramRegex = try? NSRegularExpression(pattern: #"(function\s+\w+\s*\()([^)]+)(\))"#) {
            let range = NSRange(result.startIndex..., in: result)
            let matches = paramRegex.matches(in: result, range: range)
            for match in matches.reversed() {
                guard let paramsRange = Range(match.range(at: 2), in: result) else { continue }
                let params = String(result[paramsRange])
                let typed = params.split(separator: ",").map { p -> String in
                    let trimmed = p.trimmingCharacters(in: .whitespaces)
                    if trimmed.contains(":") { return String(p) }
                    return " \(trimmed): any"
                }.joined(separator: ",")
                result.replaceSubrange(paramsRange, with: typed)
            }
        }

        // 2. Arrow function params: (a, b) => → (a: any, b: any) =>
        if let arrowRegex = try? NSRegularExpression(pattern: #"\(([^)]+)\)\s*=>"#) {
            let range = NSRange(result.startIndex..., in: result)
            let matches = arrowRegex.matches(in: result, range: range)
            for match in matches.reversed() {
                guard let paramsRange = Range(match.range(at: 1), in: result) else { continue }
                let params = String(result[paramsRange])
                if params.contains(":") { continue }
                let typed = params.split(separator: ",").map { p -> String in
                    let trimmed = p.trimmingCharacters(in: .whitespaces)
                    return "\(trimmed): any"
                }.joined(separator: ", ")
                result.replaceSubrange(paramsRange, with: typed)
            }
        }

        // 3. Compute new filename
        let newExt = path.hasSuffix(".jsx") ? ".tsx" : ".ts"
        let newPath = (path as NSString).deletingPathExtension + newExt

        return """
        --- Converted \(path) → \(newPath) ---
        Note: Rename the file to \(newPath). Types are stubbed as `any` — refine them in a follow-up.

        \(result)
        """
    }
}
