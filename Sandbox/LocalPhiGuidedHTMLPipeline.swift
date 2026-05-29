//
//  LocalPhiGuidedHTMLPipeline.swift
//  Private Viewer
//
//  Multi-step on-device Phi pipeline with deterministic HTML injection (body / theme CSS / script).
//

import Foundation

enum GuidedPipelinePreset: String, CaseIterable, Identifiable {
    case full = "Full (HTML + CSS + JS)"
    case cssOnly = "CSS only (limited)"

    var id: String { rawValue }

    var projectedStepDescriptions: [String] {
        switch self {
        case .full:
            return [
                "1 · Body — toggle button injected (deterministic, no model call).",
                "2 · CSS — theme rules in <style id=\"pv-pipeline-theme\"> (Phi).",
                "3 · JavaScript — toggle behavior in <script id=\"pv-pipeline-script\"> (Phi)."
            ]
        case .cssOnly:
            return [
                "1 · CSS only — <style id=\"pv-pipeline-theme\">. No new buttons or scripts in this mode."
            ]
        }
    }

    var limitationNote: String? {
        switch self {
        case .full:
            return nil
        case .cssOnly:
            return "Limited mode: toggles and new controls usually need the Full preset."
        }
    }
}

final class LocalPhiGuidedHTMLPipelineRunner: ObservableObject {
    @Published var isRunning = false
    @Published var statusLine = ""
    /// Current step index while running (1…`progressTotal`); 0 when idle.
    @Published var progressStep: Int = 0
    /// Total steps for the selected preset (3 full, 1 CSS-only).
    @Published var progressTotal: Int = 0
    @Published var lastSummary: String?
    @Published var lastError: String?

    /// Deterministic body fragment — no Phi call needed. Inline styles guarantee visibility even before the CSS step runs.
    static let hardcodedThemeToggleFragment = """
    <div class="pv-pipeline-theme-wrap" style="position:fixed;top:12px;right:12px;z-index:99999;">
      <button type="button" class="pv-pipeline-theme-toggle" aria-label="Toggle theme" \
    style="cursor:pointer;padding:8px 16px;border-radius:8px;font-size:15px;\
    border:1px solid rgba(0,0,0,0.2);background:rgba(255,255,255,0.92);color:#222;\
    box-shadow:0 2px 8px rgba(0,0,0,0.12);">☀️ Theme</button>
    </div>
    """

    private(set) var cancelled = false

    func cancel() {
        cancelled = true
    }

    func resetForNewRun() {
        cancelled = false
        lastError = nil
        lastSummary = nil
        statusLine = ""
        progressStep = 0
        progressTotal = 0
    }

    /// Runs pipeline off the main actor using async/await (no `DispatchSemaphore` on GCD — avoids MLX / Swift concurrency deadlocks).
    func run(
        preset: GuidedPipelinePreset,
        userGoal: String,
        file: HTMLFile,
        fileManager: HTMLFileManager,
        onWritten: @escaping () -> Void,
        onSuccessMergedHTML: (@Sendable (String, String) -> Void)? = nil,
        completion: @escaping (Bool) -> Void
    ) {
        guard HTMLLocalContextSlicer.isHTMLFileName(file.fileName) else {
            Task { @MainActor in
                self.lastError = "Open an .html or .htm file for the guided pipeline."
                completion(false)
            }
            return
        }

        resetForNewRun()
        let totalSteps = (preset == .full) ? 3 : 1
        Task { @MainActor in
            self.isRunning = true
            self.progressTotal = totalSteps
            self.progressStep = 0
            self.statusLine = ""
        }

        let goal = userGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        let goalLine = goal.isEmpty
            ? "Implement a sensible light/dark (or light theme) appearance with a user control to switch."
            : goal

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }

            let updateStatus: (Int, String) -> Void = { step, line in
                Task { @MainActor in
                    self.progressStep = step
                    self.progressTotal = totalSteps
                    self.statusLine = line
                }
            }

            var html = (try? String(contentsOf: file.fileURL, encoding: .utf8)) ?? file.content ?? ""
            let baselineBeforePipeline = html

            let finish: (Bool, String) -> Void = { ok, msg in
                Task { @MainActor in
                    self.isRunning = false
                    self.statusLine = ""
                    self.progressStep = 0
                    self.progressTotal = 0
                    if ok {
                        self.lastSummary = msg
                        self.lastError = nil
                    } else {
                        self.lastError = msg
                        self.lastSummary = nil
                    }
                    completion(ok)
                }
            }

            let checkCancel: () -> Bool = {
                if self.cancelled {
                    finish(false, "Cancelled — no file changes were saved.")
                    return true
                }
                return false
            }

            switch preset {
            case .cssOnly:
                await self.runCSSOnlyStepAsync(
                    html: &html,
                    file: file,
                    goalLine: goalLine,
                    checkCancel: checkCancel,
                    updateStatus: updateStatus,
                    baselineBeforePipeline: baselineBeforePipeline,
                    onSuccessMergedHTML: onSuccessMergedHTML,
                    finish: finish,
                    fileManager: fileManager,
                    onWritten: onWritten
                )
            case .full:
                await self.runFullPipelineAsync(
                    html: &html,
                    file: file,
                    goalLine: goalLine,
                    checkCancel: checkCancel,
                    updateStatus: updateStatus,
                    baselineBeforePipeline: baselineBeforePipeline,
                    onSuccessMergedHTML: onSuccessMergedHTML,
                    finish: finish,
                    fileManager: fileManager,
                    onWritten: onWritten
                )
            }
        }
    }

    private func runFullPipelineAsync(
        html: inout String,
        file: HTMLFile,
        goalLine: String,
        checkCancel: () -> Bool,
        updateStatus: @escaping (Int, String) -> Void,
        baselineBeforePipeline: String,
        onSuccessMergedHTML: (@Sendable (String, String) -> Void)?,
        finish: @escaping (Bool, String) -> Void,
        fileManager: HTMLFileManager,
        onWritten: @escaping () -> Void
    ) async {
        if checkCancel() { return }

        updateStatus(1, "Step 1/3 — body markup…")
        let bodyFragment = Self.hardcodedThemeToggleFragment
        do {
            html = try HTMLPatchInjector.injectBodyFragment(into: html, fragment: bodyFragment)
        } catch {
            finish(false, "Step 1 inject: \(error.localizedDescription)")
            return
        }

        if checkCancel() { return }

        updateStatus(2, "Step 2/3 — CSS (Phi)…")
        let cssInstr = """
        User goal: \(goalLine)
        The page already has a toggle button: <div class="pv-pipeline-theme-wrap"><button class="pv-pipeline-theme-toggle">☀️ Theme</button></div>.
        Write CSS rules for:
        1. Light/dark theme colors — use body.dark { … } selector for the dark variant. Default (no class) = light.
        2. Dark-mode button style — body.dark .pv-pipeline-theme-toggle { background:rgba(30,30,30,0.92); color:#eee; border-color:rgba(255,255,255,0.25); }
        Output ONLY CSS rules (no <style> tags, no HTML).
        """
        let r2: Result<String, Error>
        do {
            r2 = .success(try await runModelStepWithRetry(html: html, fileName: file.fileName, intent: .css, instruction: cssInstr))
        } catch {
            r2 = .failure(error)
        }
        switch r2 {
        case .failure(let e):
            await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
            onSuccessMergedHTML?(baselineBeforePipeline, html)
            finish(false, "Step 2 (CSS) failed: \(e.localizedDescription) — button was still saved to the file.")
            return
        case .success(let raw):
            let art = Self.extractPrimaryArtifact(from: raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let v = Self.validateCSS(art) {
                await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
                onSuccessMergedHTML?(baselineBeforePipeline, html)
                finish(false, "Step 2 (CSS): \(v) — button was still saved to the file.")
                return
            }
            do {
                html = try HTMLPatchInjector.appendThemeStyleBlock(into: html, css: art)
            } catch {
                await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
                onSuccessMergedHTML?(baselineBeforePipeline, html)
                finish(false, "Step 2 inject: \(error.localizedDescription) — button was still saved.")
                return
            }
        }

        if checkCancel() { return }

        updateStatus(3, "Step 3/3 — JavaScript (Phi)…")
        let jsInstr = """
        User goal: \(goalLine)
        The page has: <button class="pv-pipeline-theme-toggle">☀️ Theme</button>.
        CSS uses body.dark { … } for dark mode.
        Write minimal JavaScript:
        - var btn = document.querySelector('.pv-pipeline-theme-toggle');
        - btn.addEventListener('click', function(){ document.body.classList.toggle('dark'); btn.textContent = document.body.classList.contains('dark') ? '🌙 Dark' : '☀️ Theme'; });
        You may expand or improve this, but the toggle MUST use document.body.classList.toggle('dark').
        Output ONLY JavaScript (no <script> tags). One markdown fenced block (js) is OK.
        """
        let r3: Result<String, Error>
        do {
            r3 = .success(try await runModelStepWithRetry(html: html, fileName: file.fileName, intent: .js, instruction: jsInstr))
        } catch {
            r3 = .failure(error)
        }
        switch r3 {
        case .failure(let e):
            await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
            onSuccessMergedHTML?(baselineBeforePipeline, html)
            finish(false, "Step 3 (JS) failed: \(e.localizedDescription) — button + CSS were still saved.")
            return
        case .success(let raw):
            let art = Self.extractPrimaryArtifact(from: raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let v = Self.validateJS(art) {
                await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
                onSuccessMergedHTML?(baselineBeforePipeline, html)
                finish(false, "Step 3 (JS): \(v) — button + CSS were still saved.")
                return
            }
            do {
                html = try HTMLPatchInjector.appendPipelineScript(into: html, js: art)
            } catch {
                await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
                onSuccessMergedHTML?(baselineBeforePipeline, html)
                finish(false, "Step 3 inject: \(error.localizedDescription) — button + CSS were still saved.")
                return
            }
        }

        await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
        onSuccessMergedHTML?(baselineBeforePipeline, html)
        finish(true, "Guided pipeline finished: body, theme CSS, and script were merged into the file.")
    }

    private func runCSSOnlyStepAsync(
        html: inout String,
        file: HTMLFile,
        goalLine: String,
        checkCancel: () -> Bool,
        updateStatus: @escaping (Int, String) -> Void,
        baselineBeforePipeline: String,
        onSuccessMergedHTML: (@Sendable (String, String) -> Void)?,
        finish: @escaping @Sendable (Bool, String) -> Void,
        fileManager: HTMLFileManager,
        onWritten: @escaping @Sendable () -> Void
    ) async {
        if checkCancel() { return }
        updateStatus(1, "Step 1/1 — CSS only (Phi)…")
        let cssInstr = """
        User goal: \(goalLine)
        Output ONLY CSS rules for the requested look (no <style> tags, no HTML document). This mode cannot add buttons or scripts.
        """
        let r: Result<String, Error>
        do {
            r = .success(try await runModelStepWithRetry(html: html, fileName: file.fileName, intent: .css, instruction: cssInstr))
        } catch {
            r = .failure(error)
        }
        switch r {
        case .failure(let e):
            finish(false, e.localizedDescription)
            return
        case .success(let raw):
            let art = Self.extractPrimaryArtifact(from: raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let v = Self.validateCSS(art) {
                finish(false, v)
                return
            }
            do {
                html = try HTMLPatchInjector.appendThemeStyleBlock(into: html, css: art)
            } catch {
                finish(false, error.localizedDescription)
                return
            }
        }

        await persistAsync(html: html, file: file, fileManager: fileManager, onWritten: onWritten)
        onSuccessMergedHTML?(baselineBeforePipeline, html)
        finish(true, "CSS-only pipeline finished: theme rules merged into <style id=\"pv-pipeline-theme\">.")
    }

    private func persistAsync(html: String, file: HTMLFile, fileManager: HTMLFileManager, onWritten: @escaping () -> Void) async {
        await MainActor.run {
            fileManager.updateFileContent(file: file, content: html, recordAIApplyUndoSnapshot: true)
            NotificationCenter.default.post(
                name: NSNotification.Name("ApplyAICode"),
                object: nil,
                userInfo: ["code": html, "fileName": file.fileName, "fileId": file.id.uuidString]
            )
            onWritten()
        }
    }

    /// First Phi attempt; if output fails validation (or first call fails), one strict-retry. Async — no semaphore.
    private func runModelStepWithRetry(
        html: String,
        fileName: String,
        intent: HTMLLocalContextSlicer.ForcedPipelineIntent,
        instruction: String
    ) async throws -> String {
        let first: Result<String, Error> = await withCheckedContinuation { cont in
            AIManager.shared.runGuidedPipelineModelStep(
                fileContent: html,
                fileName: fileName,
                intent: intent,
                stepInstruction: instruction,
                strictRetry: false
            ) { cont.resume(returning: $0) }
        }
        if case .success(let raw) = first {
            var art = Self.extractPrimaryArtifact(from: raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if intent == .bodyMarkup {
                art = HTMLPatchInjector.stripMarkdownFences(art)
            }
            if Self.validationError(artifact: art, intent: intent) == nil {
                return raw
            }
        }
        let second: Result<String, Error> = await withCheckedContinuation { cont in
            AIManager.shared.runGuidedPipelineModelStep(
                fileContent: html,
                fileName: fileName,
                intent: intent,
                stepInstruction: instruction,
                strictRetry: true
            ) { cont.resume(returning: $0) }
        }
        switch second {
        case .success(let raw2):
            var art2 = Self.extractPrimaryArtifact(from: raw2) ?? raw2.trimmingCharacters(in: .whitespacesAndNewlines)
            if intent == .bodyMarkup {
                art2 = HTMLPatchInjector.stripMarkdownFences(art2)
            }
            if let msg = Self.validationError(artifact: art2, intent: intent) {
                throw NSError(domain: "GuidedPipeline", code: 3, userInfo: [NSLocalizedDescriptionKey: "After retry: \(msg)"])
            }
            return raw2
        case .failure(let e):
            throw e
        }
    }

    private static func validationError(artifact: String, intent: HTMLLocalContextSlicer.ForcedPipelineIntent) -> String? {
        switch intent {
        case .bodyMarkup: return Self.validateBody(artifact)
        case .css: return Self.validateCSS(artifact)
        case .js: return Self.validateJS(artifact)
        }
    }
}

// MARK: - Extraction & validation

extension LocalPhiGuidedHTMLPipelineRunner {
    static func extractPrimaryArtifact(from text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = t.range(of: "```") else { return nil }
        var rest = t[open.upperBound...]
        if let nl = rest.firstIndex(of: "\n") {
            rest = rest[rest.index(after: nl)...]
        }
        if let end = rest.range(of: "```") {
            return String(rest[..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let remaining = String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
        return remaining.isEmpty ? nil : remaining
    }

    static func validateBody(_ s: String) -> String? {
        let low = s.lowercased()
        if low.contains("<!doctype") { return "Output must not include <!DOCTYPE>." }
        if low.contains("<html") { return "Output must not include <html>." }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 6 { return "Body fragment too short." }
        if trimmed.contains("```") { return "Body fragment still contains markdown fences — output HTML only inside one fence." }
        if trimmed.range(of: #"<\w"#, options: .regularExpression) == nil {
            return "Body fragment contains no HTML elements — model may have echoed the prompt."
        }
        return nil
    }

    static func validateCSS(_ s: String) -> String? {
        let low = s.lowercased()
        if low.contains("<html") || low.contains("<!doctype") { return "CSS must not include document markup." }
        if s.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 { return "CSS too short." }
        return nil
    }

    static func validateJS(_ s: String) -> String? {
        let low = s.lowercased()
        if low.contains("<!doctype") || low.contains("<html") { return "JavaScript must not include document markup." }
        if s.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 { return "JavaScript too short." }
        return nil
    }
}
