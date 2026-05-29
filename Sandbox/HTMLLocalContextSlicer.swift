//
//  HTMLLocalContextSlicer.swift
//  Private Viewer
//
//  For on-device Phi-3: narrow large .html files by intent (CSS / JS / body markup)
//  before token budget truncation. Tag-bounded extraction; external <script src> skipped.
//  Governance: layout / "where on the page" questions force `<body>` markup (see `needsDomOrLayoutContext`);
//  skipped for clear edit requests (`likelyModificationRequest`) so phrases like "on screen" don't hide `<head>` CSS.
//  Sticky slice reuse is skipped for those governance prompts so a prior CSS excerpt is not reused.
//

import Foundation

enum HTMLLocalContextSlicer {

    struct Result {
        /// Pass this to `truncateFileContentWithInfo` instead of raw file text.
        let contentForTruncation: String
        /// Insert above the code fence when non-nil.
        let contextBanner: String?
        /// True when we replaced full file with a region slice.
        let usedRegionSlice: Bool
        let intentLabel: String
    }

    static func isHTMLFileName(_ fileName: String) -> Bool {
        let n = fileName.lowercased()
        return n.hasSuffix(".html") || n.hasSuffix(".htm")
    }

    /// Forced region for guided multi-step pipeline (ignores user prompt classification).
    enum ForcedPipelineIntent {
        case css
        case js
        case bodyMarkup
    }

    static func prepareForcedPipelineIntent(fileName: String, fileContent: String, intent: ForcedPipelineIntent) -> Result {
        guard isHTMLFileName(fileName) else {
            return Result(contentForTruncation: fileContent, contextBanner: nil, usedRegionSlice: false, intentLabel: "n/a")
        }
        switch intent {
        case .css:
            let styles = extractStyleBlocks(from: fileContent)
            if !styles.isEmpty {
                let wrapped = "<!-- Local context: concatenated inline <style> block(s) — not the full HTML file. -->\n\(styles)"
                return Result(
                    contentForTruncation: wrapped,
                    contextBanner: "[Guided pipeline: **CSS only** — inline `<style>` excerpt. Output CSS rules only.]",
                    usedRegionSlice: true,
                    intentLabel: "pipeline-css"
                )
            }
            return fallbackFull(fileContent, reason: "pipeline CSS step but no inline `<style>` found")

        case .js:
            if let script = extractMostRelevantScript(from: fileContent, for: "JavaScript") {
                let wrapped = "<!-- Local context: most relevant inline <script> — not the full HTML file. -->\n\(script)"
                return Result(
                    contentForTruncation: wrapped,
                    contextBanner: "[Guided pipeline: **JavaScript only** — most relevant inline `<script>` excerpt. Output JS only.]",
                    usedRegionSlice: true,
                    intentLabel: "pipeline-js"
                )
            }
            return fallbackFull(fileContent, reason: "pipeline JS step but no inline `<script>` found")

        case .bodyMarkup:
            if let body = extractBodyInner(from: fileContent) {
                let wrapped = "<!-- Local context: <body> inner HTML only — head/CSS/scripts may be omitted. -->\n\(body)"
                return Result(
                    contentForTruncation: wrapped,
                    contextBanner: "[Guided pipeline: **Body markup only** — inside `<body>`. Output HTML fragment only (no full document).]",
                    usedRegionSlice: true,
                    intentLabel: "pipeline-body"
                )
            }
            return fallbackFull(fileContent, reason: "pipeline body step but no `<body>` found")
        }
    }

    /// Build a result that reuses a prior region slice (e.g. CSS) for short follow-ups that classify as `full`.
    static func resultReusingStickySlice(
        stickySlice: String,
        stickyBanner: String?,
        baseIntentLabel: String,
        followUpNote: String
    ) -> Result {
        let banner = [stickyBanner, followUpNote].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        return Result(
            contentForTruncation: stickySlice,
            contextBanner: banner.isEmpty ? followUpNote : banner,
            usedRegionSlice: true,
            intentLabel: "\(baseIntentLabel)+sticky"
        )
    }

    // MARK: - Governance (on-device context + prompt mode)

    /// True when the user is asking about **where** something appears or other layout/DOM questions.
    /// Forces `<body>` markup (or full-file fallback) instead of CSS/JS slices or sticky CSS reuse.
    static func needsDomOrLayoutContext(_ userPrompt: String) -> Bool {
        let p = userPrompt.lowercased()

        let layoutPhrases = [
            "where on the page", "where on page", "where in the page", "where in this page",
            "which part of the page", "which area of the page", "which corner",
            "where is it on the page", "where does it appear", "where does this appear",
            "position on the page", "position on screen", "location on the page",
            "top-left", "top left", "top-right", "top right",
            "bottom-left", "bottom left", "bottom-right", "bottom right",
            "upper left", "upper right", "lower left", "lower right",
            "corner of the page", "corner of the screen",
            "where on the screen", "where on screen",
            "placement of the",
            "located on the page",
        ]
        if layoutPhrases.contains(where: { p.contains($0) }) { return true }

        let elementHints = [
            "button", "toggle", "dropdown", "hamburger", "menu bar", "navbar", "nav bar",
            "sidebar", "header", "footer", "modal", "dialog", "tab bar", "toolbar",
        ]
        if (p.contains("where is ") || p.contains("where are ") || p.contains("where's ") || p.contains("where's ")),
           elementHints.contains(where: { p.contains($0) }) {
            return true
        }

        if p.contains("where ") && (p.contains("element") || p.contains("div") || p.contains("component")) {
            return true
        }

        return false
    }

    /// True when the user is asking to change the file (vs pure Q&A). Used to avoid forcing a body-only slice
    /// for implementation prompts that accidentally match layout substrings (e.g. "on screen", "modal").
    static func likelyModificationRequest(_ userPrompt: String) -> Bool {
        let p = userPrompt.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if startsWithEditIntent(p) { return true }
        if p.contains("how do i ") || p.contains("how can i ") { return true }
        if p.contains("please change") || p.contains("please add") || p.contains("please fix")
            || p.contains("please update") || p.contains("please remove") || p.contains("please delete") {
            return true
        }
        if p.contains("can you add") || p.contains("could you add") || p.contains("can we add") { return true }
        if p.contains("i want to add") || p.contains("i need to add") || p.contains("i'd like to add") { return true }
        return false
    }

    /// Use the short Q&A system prompt for local Phi (not the MODIFY-file template).
    static func prefersReadOnlyLocalPrompt(_ userPrompt: String) -> Bool {
        let p = userPrompt.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return false }
        if startsWithEditIntent(p) { return false }
        if p.contains("how do i ") || p.contains("how can i ") { return false }
        if p.contains("please change") || p.contains("please add") || p.contains("please fix")
            || p.contains("please update") || p.contains("please remove") || p.contains("please delete") {
            return false
        }
        if p.contains("can you add") || p.contains("could you add") || p.contains("can we add") { return false }
        if p.contains("i want to add") || p.contains("i need to add") || p.contains("i'd like to add") { return false }

        if needsDomOrLayoutContext(userPrompt) { return true }

        if p.hasPrefix("explain ") || p.hasPrefix("describe ") || p.hasPrefix("list ") { return true }
        if p.hasPrefix("what ") || p.hasPrefix("where ") || p.hasPrefix("why ") || p.hasPrefix("which ") { return true }
        if p.hasPrefix("how does ") || p.hasPrefix("how is ") || p.hasPrefix("what does ") { return true }
        if p.hasPrefix("is ") || p.hasPrefix("are ") || p.hasPrefix("does ") || p.hasPrefix("do ") { return true }
        if p.hasPrefix("can you explain") || p.hasPrefix("can you describe") { return true }

        return false
    }

    private static func startsWithEditIntent(_ p: String) -> Bool {
        let prefixes = [
            "add ", "change ", "fix ", "update ", "remove ", "delete ", "refactor", "implement ",
            "create ", "replace ", "rewrite ", "insert ", "modify ", "move ", "rename ", "convert ",
            "make ", "apply ", "edit ", "patch ", "style ", "restyle ", "theme ",
        ]
        return prefixes.contains { p.hasPrefix($0) }
    }

    /// When not HTML, returns original content with no banner.
    static func prepare(fileName: String, fileContent: String, userPrompt: String) -> Result {
        guard isHTMLFileName(fileName) else {
            return Result(contentForTruncation: fileContent, contextBanner: nil, usedRegionSlice: false, intentLabel: "n/a")
        }

        if needsDomOrLayoutContext(userPrompt), !likelyModificationRequest(userPrompt) {
            AIInferenceTrace.info("HTMLLocalContextSlicer governance: layout/DOM → body slice")
            return bodyRegionForLayoutQuestion(fileContent)
        }
        if needsDomOrLayoutContext(userPrompt), likelyModificationRequest(userPrompt) {
            AIInferenceTrace.info("HTMLLocalContextSlicer governance: layout phrases ignored — modification request (use normal intent slicing)")
        }

        if likelyModificationRequest(userPrompt), modificationTouchesMultipleSurfaces(userPrompt) {
            AIInferenceTrace.info("HTMLLocalContextSlicer: multi-surface modification → full file context")
            return Result(
                contentForTruncation: fileContent,
                contextBanner: "[On-device: **full file** — your edit mentions markup, styles, and/or behavior together. Return the **complete** modified HTML document (`<!DOCTYPE` … `</html>`), not CSS or JS alone.]",
                usedRegionSlice: false,
                intentLabel: "full-multi"
            )
        }

        let intent = classifyIntent(userPrompt)
        switch intent {
        case .css:
            let styles = extractStyleBlocks(from: fileContent)
            if !styles.isEmpty {
                let wrapped = "<!-- Local context: concatenated inline <style> block(s) — not the full HTML file. -->\n\(styles)"
                return Result(
                    contentForTruncation: wrapped,
                    contextBanner: "[On-device: **CSS only** — inline `<style>` content below. The rest of the HTML is not shown. Return updated CSS or describe changes; merge into your real file.]",
                    usedRegionSlice: true,
                    intentLabel: "css"
                )
            }
            return fallbackFull(fileContent, reason: "CSS intent but no inline `<style>` found")

        case .js:
            if let script = extractMostRelevantScript(from: fileContent, for: userPrompt) {
                let wrapped = "<!-- Local context: most relevant inline <script> — not the full HTML file. -->\n\(script)"
                return Result(
                    contentForTruncation: wrapped,
                    contextBanner: "[On-device: **JavaScript only** — most relevant inline `<script>` block below (external `src` scripts omitted). Full HTML is not shown.]",
                    usedRegionSlice: true,
                    intentLabel: "js"
                )
            }
            return fallbackFull(fileContent, reason: "JS intent but no inline `<script>` found")

        case .htmlMarkup:
            if let body = extractBodyInner(from: fileContent) {
                let wrapped = "<!-- Local context: <body> inner HTML only — head/CSS/scripts may be omitted. -->\n\(body)"
                return Result(
                    contentForTruncation: wrapped,
                    contextBanner: "[On-device: **Body markup only** — content inside `<body>` below. `<head>` / styles / scripts are not shown.]",
                    usedRegionSlice: true,
                    intentLabel: "body"
                )
            }
            return fallbackFull(fileContent, reason: "markup intent but no `<body>` found")

        case .unknown:
            return Result(
                contentForTruncation: fileContent,
                contextBanner: "[On-device: full file — for huge HTML, mention **CSS**, **JavaScript**, or **HTML/body** in your request to load only that region.]",
                usedRegionSlice: false,
                intentLabel: "full"
            )
        }
    }

    // MARK: - Intent

    private enum Intent { case css, js, htmlMarkup, unknown }

    private static let cssTerms: [String] = [
        "css", "stylesheet", "style sheet", "style", "<style", "color", "theme", "design token", "token", ":root",
        "variable", "typography", "font", "margin", "padding", "flexbox", "flex ", " grid", "gradient",
        "background", "border", "box-shadow", "shadow", "hover", "accent", "dark mode", "light mode",
        "spacing", "rem", "em ", "px ", "var(--", "--"
    ]

    private static let jsTerms: [String] = [
        "javascript", "js ", " script", "<script", "onclick", "addEventListener", "function", " event", "handler",
        "console.", "fetch(", "async", "await", "callback", "babel", "jsx", "react", "state", "listener",
        "dom", "document.", "window.", "querySelector", "getElementById"
    ]

    private static let htmlTerms: [String] = [
        "heading", "section", "semantic", "paragraph", "markup", " html ", "div", "aria-", "accessibility",
        "copy", "text content", "hero", "navbar", "nav ", "footer", "header ", "body ", "<body", "link text",
        "button text", "placeholder", "title tag", "h1", "h2", "h3", "ul ", "li ",
        "modal", "checklist", "drawer", "accordion", "carousel", "dialog", "toast", "tooltip",
    ]

    private static func intentScores(_ prompt: String) -> (c: Int, j: Int, h: Int) {
        let p = prompt.lowercased()
        func score(_ terms: [String]) -> Int {
            terms.reduce(0) { acc, t in acc + (p.contains(t) ? 1 : 0) }
        }
        return (score(cssTerms), score(jsTerms), score(htmlTerms))
    }

    /// Modification prompts that clearly span structure + style and/or behavior — CSS-only slices hide markup/JS and invite wrong answers.
    private static func modificationTouchesMultipleSurfaces(_ userPrompt: String) -> Bool {
        let (c, j, h) = intentScores(userPrompt)
        var buckets = 0
        if c > 0 { buckets += 1 }
        if j > 0 { buckets += 1 }
        if h > 0 { buckets += 1 }
        if buckets >= 2 { return true }
        let p = userPrompt.lowercased()
        if p.contains(" and also ") || p.contains(" as well as ") || p.contains("in addition") { return true }
        return false
    }

    /// Prepended to on-device modify banners when the user mixes style / markup / script (any variation).
    static func multiSurfaceWorkflowBanner(_ userPrompt: String) -> String? {
        guard likelyModificationRequest(userPrompt), modificationTouchesMultipleSurfaces(userPrompt) else { return nil }
        return "[**Multi-surface edit** — your message likely touches **CSS**, **HTML/body**, and/or **script**. On-device Phi may only see part of a huge file. Prefer **Guided pipeline** (CSS → body → JS) or a **cloud model** for reliable one-shot changes.]\n\n"
    }

    private static func classifyIntent(_ prompt: String) -> Intent {
        let (c, j, h) = intentScores(prompt)
        let top = max(c, j, h)
        if top == 0 { return .unknown }
        // Strict winner: must beat others (ties → unknown to avoid wrong slice)
        if c == top, c > j, c > h { return .css }
        if j == top, j > c, j > h { return .js }
        if h == top, h > c, h > j { return .htmlMarkup }
        return .unknown
    }

    private static func fallbackFull(_ fileContent: String, reason: String) -> Result {
        AIInferenceTrace.info("HTMLLocalContextSlicer fallback: \(reason)")
        return Result(
            contentForTruncation: fileContent,
            contextBanner: "[On-device: \(reason). Showing full file (may truncate further).]",
            usedRegionSlice: false,
            intentLabel: "fallback"
        )
    }

    private static func bodyRegionForLayoutQuestion(_ fileContent: String) -> Result {
        if let body = extractBodyInner(from: fileContent) {
            let wrapped = "<!-- Local context: <body> inner HTML only (layout question) — head/CSS/scripts may be omitted. -->\n\(body)"
            return Result(
                contentForTruncation: wrapped,
                contextBanner: "[On-device: **Body markup** — you asked about layout or where something appears. Only `<body>` inner HTML is below; `<head>` / styles / scripts are not shown. Answer from structure (e.g. header, first row, sidebar). If position isn't defined in markup/CSS you can see, say you can't tell.]",
                usedRegionSlice: true,
                intentLabel: "body"
            )
        }
        return fallbackFull(fileContent, reason: "layout question but no `<body>` found")
    }

    // MARK: - Enhanced Extraction (indices from original string)

    private static func extractStyleBlocks(from html: String) -> String {
        let lower = html.lowercased()
        var parts: [String] = []
        var search = html.startIndex..<html.endIndex
        while let open = lower.range(of: "<style", range: search) {
            guard let gt = html.range(of: ">", range: open.upperBound..<html.endIndex) else { break }
            guard let close = lower.range(of: "</style>", range: gt.upperBound..<html.endIndex) else { break }
            let inner = String(html[gt.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty { parts.append(inner) }
            search = close.upperBound..<html.endIndex
        }
        return parts.joined(separator: "\n\n/* --- next <style> block --- */\n\n")
    }

    private static func extractLastInlineScript(from html: String) -> String? {
        let lower = html.lowercased()
        var lastInner: String?
        var search = html.startIndex..<html.endIndex
        while let open = lower.range(of: "<script", range: search) {
            guard let gt = html.range(of: ">", range: open.upperBound..<html.endIndex) else { break }
            let openTag = String(html[open.lowerBound..<gt.upperBound])
            if openTag.range(of: #"\bsrc\s*="#, options: .regularExpression) != nil {
                search = gt.upperBound..<html.endIndex
                continue
            }
            guard let close = lower.range(of: "</script>", range: gt.upperBound..<html.endIndex) else { break }
            let inner = String(html[gt.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty { lastInner = inner }
            search = close.upperBound..<html.endIndex
        }
        return lastInner
    }
    
    private static func extractMostRelevantScript(from html: String, for userQuery: String) -> String? {
        let lower = html.lowercased()
        var scripts: [(String, NSRange, Int)] = [] // (content, range, relevanceScore)
        var search = html.startIndex..<html.endIndex
        
        while let open = lower.range(of: "<script", range: search) {
            guard let gt = html.range(of: ">", range: open.upperBound..<html.endIndex) else { break }
            let openTag = String(html[open.lowerBound..<gt.upperBound])
            if openTag.range(of: #"\bsrc\s*="#, options: .regularExpression) != nil {
                search = gt.upperBound..<html.endIndex
                continue
            }
            guard let close = lower.range(of: "</script>", range: gt.upperBound..<html.endIndex) else { break }
            let inner = String(html[gt.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty {
                let range = NSRange(location: gt.upperBound.utf16Offset(in: html), 
                                  length: close.lowerBound.utf16Offset(in: html) - gt.upperBound.utf16Offset(in: html))
                let score = calculateScriptRelevance(inner, userQuery: userQuery)
                scripts.append((inner, range, score))
            }
            search = close.upperBound..<html.endIndex
        }
        
        // Return script with highest relevance score
        return scripts.max { $0.2 < $1.2 }?.0
    }
    
    private static func calculateScriptRelevance(_ scriptContent: String, userQuery: String) -> Int {
        let query = userQuery.lowercased()
        let script = scriptContent.lowercased()
        
        var score = 0
        
        // Boost score for function definitions that match query intent
        let functionPatterns = [
            "function\\s+\\w*",
            "const\\s+\\w*\\s*=",
            "let\\s+\\w*\\s*=",
            "var\\s+\\w*\\s*=",
            "addEventListener",
            "onclick",
            "onchange"
        ]
        
        for pattern in functionPatterns {
            if script.range(of: pattern, options: .regularExpression) != nil {
                score += 2
            }
        }
        
        // Boost score for query keywords in script
        let queryWords = query.split { $0.isWhitespace || $0.isPunctuation }
        for word in queryWords {
            if word.count > 2 && script.contains(word) {
                score += 1
            }
        }
        
        // Boost score for event handlers if query suggests interactivity
        if query.contains("click") || query.contains("button") || query.contains("interactive") {
            if script.contains("onclick") || script.contains("addEventListener") || script.contains("click") {
                score += 3
            }
        }
        
        // Boost score for DOM manipulation if query suggests UI changes
        if query.contains("show") || query.contains("hide") || query.contains("display") || query.contains("visible") {
            if script.contains("style") || script.contains("class") || script.contains("display") || script.contains("hidden") {
                score += 2
            }
        }
        
        return score
    }

    private static func extractBodyInner(from html: String) -> String? {
        let lower = html.lowercased()
        guard let bodyOpen = lower.range(of: "<body") else { return nil }
        guard let gt = html.range(of: ">", range: bodyOpen.upperBound..<html.endIndex) else { return nil }
        guard let bodyClose = lower.range(of: "</body>", range: gt.upperBound..<html.endIndex) else { return nil }
        return String(html[gt.upperBound..<bodyClose.lowerBound])
    }
}

// MARK: - On-device HTML assistant policy (guided default, safe apply)

enum HTMLLocalAssistantPolicy {
    /// UX: "small" HTML for copy (median/mode in user data ~38–50 KB).
    static let smallHTMLByteThreshold = 30_000
    /// Auto-offer Guided HTML sheet when opening Assistant with a local model.
    static let largeHTMLByteThreshold = 70_000

    /// When non-nil, replacing the **entire** file from chat/Diff Apply is unsafe for local HTML.
    static func fullFileApplyBlockedReason(
        fileName: String,
        usedRegionSlice: Bool,
        excerptTruncated: Bool,
        mlxUserPromptClamped: Bool
    ) -> String? {
        guard HTMLLocalContextSlicer.isHTMLFileName(fileName) else { return nil }
        if usedRegionSlice {
            return "Only part of this HTML file was sent to the model (e.g. CSS, body, or script—not the full document). Replacing the whole file is turned off. Use Guided HTML pipeline (⋯ menu) or follow the Manual edit guide / copy patches."
        }
        if excerptTruncated {
            return "The HTML was truncated for the on-device context window, so the model did not see the entire file. Replacing the whole file is turned off. Use Guided HTML pipeline or switch to a cloud model in AI Providers."
        }
        if mlxUserPromptClamped {
            return "The on-device prompt was clamped (middle omitted), so Phi-3 did not see your full instructions and file. Replacing the whole file is turned off. Use Guided HTML pipeline or a cloud model."
        }
        return nil
    }
}
