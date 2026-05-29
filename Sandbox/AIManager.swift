//
//  AIManager.swift
//  Private Viewer
//
//  Manages AI coding agent interactions (direct vendors + local)
//

import Foundation
import SwiftUI

struct AIMessage: Identifiable {
    let id = UUID()
    let content: String
    let code: String?
    let isUser: Bool
    let timestamp: Date
    /// Tool/action log row (Assistant agentic loop); not the final model reply.
    var isAgentAction: Bool = false
    /// Logged interaction id for ratings / History (nil for errors or non-persisted rows).
    var interactionId: String? = nil
}

enum AIProvider: String, CaseIterable {
    case mistral
    case openAI
    case googleGemini
    case huggingFace
    case anthropic
    /// Phase A: On-device inference via MLX (iOS 18+). No API key.
    case local

    var displayName: String {
        switch self {
        case .mistral: return "Mistral"
        case .openAI: return "OpenAI"
        case .googleGemini: return "Google (Gemini)"
        case .huggingFace: return "Hugging Face (Inference)"
        case .anthropic: return "Anthropic"
        case .local: return "On-Device"
        }
    }

    var apiEndpoint: String {
        switch self {
        case .mistral:
            return "https://api.mistral.ai/v1/chat/completions"
        case .openAI:
            return "https://api.openai.com/v1/chat/completions"
        case .googleGemini:
            return "https://generativelanguage.googleapis.com/v1beta/models"
        case .huggingFace:
            return "https://router.huggingface.co/v1/chat/completions"
        case .anthropic:
            return "https://api.anthropic.com/v1/messages"
        case .local:
            return ""
        }
    }

    var defaultKeychainKey: String {
        switch self {
        case .mistral: return "apiKey_Mistral"
        case .openAI: return "apiKey_OpenAI"
        case .googleGemini: return "apiKey_Google_Gemini"
        case .huggingFace: return "apiKey_HuggingFace"
        case .anthropic: return "apiKey_Anthropic"
        case .local: return ""
        }
    }

    /// URL to open in browser for API key / dashboard (generic in-app browser).
    var apiKeyPageURL: String {
        switch self {
        case .mistral: return "https://console.mistral.ai/api-keys/"
        case .openAI: return "https://platform.openai.com/api-keys"
        case .googleGemini: return "https://aistudio.google.com/app/apikey"
        case .huggingFace: return "https://huggingface.co/settings/tokens"
        case .anthropic: return "https://console.anthropic.com/settings/keys"
        case .local: return ""
        }
    }

    var isLocal: Bool { self == .local }
}

/// Role used for model selection: choose a direct vendor (or on-device).
enum AIRole: String, CaseIterable, Identifiable {
    case coder = "Coder"
    case uiDesign = "UI/Design"
    case heavyRefactor = "Heavy Refactor"
    case imageUploadVision = "Image Upload / Vision"
    case quickChat = "Quick Chat"
    
    var id: String { rawValue }
    var displayName: String { rawValue }
    
    /// User-facing description for mode selection UI
    var description: String {
        switch self {
        case .coder: return "Code generation, editing & debugging"
        case .uiDesign: return "UI/HTML/CSS work"
        case .heavyRefactor: return "Large-scale refactoring"
        case .imageUploadVision: return "Image analysis, upload & generation"
        case .quickChat: return "General Q&A, no tools"
        }
    }
    
    /// System prompt hint for this role
    var systemPromptHint: String? {
        switch self {
        case .coder:
            return "You are a coding expert. Focus on clean, working code with proper error handling."
        case .uiDesign:
            return "You are a UI/UX expert. Focus on design, layout, accessibility, and user experience."
        case .heavyRefactor:
            return "You are a refactoring expert. Analyze deeply before making changes. Consider performance, readability, and maintainability."
        case .imageUploadVision:
            return "You are a vision expert. Analyze uploaded images carefully and describe or generate images as needed."
        case .quickChat:
            return nil
        }
    }
    
    /// Whether this role supports image upload
    var supportsImageUpload: Bool {
        switch self {
        case .imageUploadVision: return true
        default: return false
        }
    }
}

enum AIModel: String, CaseIterable {
    // Self-custody (Mistral)
    case mistralSmall = "mistral-small"
    case devstral2512 = "devstral-2512"
    case labsSmallDevstral2512 = "labs-small-devstral-2512"
    case mistralMedium = "mistral-medium"
    case mistralVibeCLI = "mistral-vibe-cli"
    
    // Cloud (OpenAI / Gemini / Anthropic)
    case gpt4Nano = "GPT-4.1 Nano"
    case geminiFlashLite = "Gemini 2.5 Flash Lite"
    case geminiFlash001 = "Gemini 2.0 Flash 001"
    case claudeSonnet = "Claude Sonnet"

    /// Phase A: On-device inference via MLX (iOS 18+).
    case phi3Local = "On-Device (Local)"

    /// Hugging Face Inference Providers (OpenAI-compatible router). Model id must match HF hub id.
    case hfRouterCoder = "HF Qwen2.5 Coder 7B"

    var isLocal: Bool {
        self == .phi3Local
    }

    /// Indicates whether the model can accept image inputs.
    /// Currently, on‑device Phi models and Gemini models support images.
    var supportsImages: Bool {
        switch self {
        case .phi3Local,
             .geminiFlashLite,
             .geminiFlash001:
            return true
        default:
            return false
        }
    }

    var apiEndpoint: String? {
        return provider.apiEndpoint
    }

    var provider: AIProvider {
        switch self {
        case .phi3Local:
            return .local
        case .mistralSmall, .devstral2512, .labsSmallDevstral2512, .mistralMedium, .mistralVibeCLI:
            return .mistral
        case .hfRouterCoder:
            return .huggingFace
        case .gpt4Nano:
            return .openAI
        case .geminiFlashLite, .geminiFlash001:
            return .googleGemini
        case .claudeSonnet:
            return .anthropic
        }
    }
    
    var modelName: String {
        switch self {
        // Self-custody (Mistral)
        case .mistralSmall:
            return "mistral-small"
        case .devstral2512:
            return "devstral-2512"
        case .labsSmallDevstral2512:
            return "labs-small-devstral-2512"
        case .mistralMedium:
            return "mistral-medium"
        case .mistralVibeCLI:
            return "mistral-vibe-cli"
        // Cloud (OpenAI / Gemini / Anthropic)
        case .gpt4Nano:
            return "gpt-4.1-nano"
        case .geminiFlashLite:
            return "gemini-2.5-flash-lite"
        case .geminiFlash001:
            return "gemini-2.0-flash"
        case .claudeSonnet:
            return "claude-3-5-sonnet-latest"
        case .phi3Local:
            return "On-Device (Local)"
        case .hfRouterCoder:
            return "Qwen/Qwen2.5-Coder-7B-Instruct"
        }
    }

    struct RequestPolicy {
        let bestEffort: Bool
        let noAgents: Bool
        let noToolCalls: Bool
        let singleShot: Bool
        let nonJSON: Bool
        let allowedUseCases: [String]
    }

    var requestPolicy: RequestPolicy {
        return RequestPolicy(
            bestEffort: false,
            noAgents: false,
            noToolCalls: false,
            singleShot: false,
            nonJSON: false,
            allowedUseCases: []
        )
    }
    
    // Model-specific context window limits (in tokens)
    var maxContextTokens: Int {
        switch self {
        case .mistralSmall, .devstral2512, .labsSmallDevstral2512, .mistralMedium, .mistralVibeCLI:
            return 32768   // Conservative default for Mistral API models
        case .geminiFlashLite:
            return 1000000 // Gemini 2.5 Flash Lite supports 1M tokens
        case .gpt4Nano:
            return 1000000 // GPT-4.1 Nano supports 1M tokens
        case .geminiFlash001:
            return 1000000 // Gemini 2.0 Flash 001 supports 1M tokens
        case .claudeSonnet:
            return 200000
        case .phi3Local:
            return 4096 // On-device context; keep prompt small
        case .hfRouterCoder:
            return 32768
        }
    }
    /// Best for nongraphical code, UI code, or design (not for images/graphics generation).
    var isForNongraphicalOrUICode: Bool {
        switch self {
        case .hfRouterCoder: return true
        default: return false
        }
    }
    
    enum Capability {
        case code
        case general
        case vision
        case tools
        
        var emoji: String {
            switch self {
            case .code:
                return "</>"
            case .general:
                return "🧠"
            case .vision:
                return "🎨"
            case .tools:
                return "🧰"
            }
        }
    }
    
    var capability: Capability {
        switch self {
        case .hfRouterCoder:
            return .code
        default:
            return .general
        }
    }

    /// Models listed in AI Studio’s chat picker.
    static var aiStudioChatPickerCases: [AIModel] {
        allCases
    }

    /// Single-line label for menu pickers (no `Section` — avoids empty selection display on iOS).
    var aiStudioMenuLabel: String {
        "\(capability.emoji) \(provider.displayName): \(rawValue)"
    }

    // Premium model indicator
    var isPremium: Bool {
        switch self {
        case .geminiFlashLite, .gpt4Nano, .geminiFlash001, .claudeSonnet:
            return true
        case .phi3Local:
            return false
        default:
            return false
        }
    }
    
    // Maximum tokens to use for file content (leaves room for prompt + response)
    var maxFileContentTokens: Int {
        if case .phi3Local = self {
            // File slice budget only; AIManager adds a large instruction template, MLX clamps again.
            // Keep well under Phi-3’s 2048-token total context (incl. generation).
            return 1280
        }
        return max(0, maxContextTokens - 62000)
    }
}

struct APIUsage {
    let promptTokens: Int
    let completionTokens: Int
    let totalTokens: Int
    let cost: Double? // Some models are free, cost might be null
}

/// Chooses text for Apply / full-file replace: fenced block if present, otherwise unfenced output only when it looks like code (not instruction prose).
enum AIApplySuggestion {
    /// - Parameter baselineFullFile: When the model returns CSS/JS only for an `.html` file, merged into this document via `HTMLPatchInjector` instead of wiping the page.
    static func textForApply(code: String?, content: String, fileName: String, baselineFullFile: String? = nil) -> String? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let resolved: String?
        if let c = code?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            resolved = sanitizeCodeForFileApply(c, fileName: fileName)
        } else {
            let t = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.count >= 40 else { return nil }
            guard !responseContainsModelPreamble(t) else { return nil }
            guard unfencedLooksLikeApplyableCode(t, fileName: fileName) else { return nil }
            resolved = sanitizeCodeForFileApply(t, fileName: fileName)
        }
        guard let toApply = resolved?.trimmingCharacters(in: .whitespacesAndNewlines), !toApply.isEmpty else { return nil }

        if ext == "html" || ext == "htm" {
            if htmlSnippetLooksLikeMarkup(toApply) {
                return toApply
            }
            let base = baselineFullFile?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if looksLikeStandaloneCss(toApply) {
                if !base.isEmpty, let merged = try? HTMLPatchInjector.appendThemeStyleBlock(into: base, css: toApply) {
                    return merged
                }
                return nil
            }
            if looksLikeStandaloneJavaScript(toApply) {
                if !base.isEmpty, let merged = try? HTMLPatchInjector.appendPipelineScript(into: base, js: toApply) {
                    return merged
                }
                return nil
            }
            if toApply.contains("<"), toApply.contains(">") {
                return toApply
            }
            return nil
        }
        return toApply
    }

    private static func htmlSnippetLooksLikeMarkup(_ s: String) -> Bool {
        if s.range(of: "<!DOCTYPE", options: .caseInsensitive) != nil { return true }
        let tags = [
            "<html", "<body", "<head", "<main", "<section", "<article", "<div", "<nav", "<footer", "<header",
            "<style", "<script", "<table", "<ul", "<ol", "<form", "<svg", "<p>", "<p ", "<span", "<a ", "<h1", "<h2",
            "<h3", "<h4", "<li", "<button", "<label", "<input", "<img", "<br", "<hr", "<!--",
        ]
        return tags.contains { s.range(of: $0, options: .caseInsensitive) != nil }
    }

    private static func looksLikeStandaloneCss(_ s: String) -> Bool {
        let braceCount = s.filter { $0 == "{" }.count
        if braceCount >= 2 { return true }
        if braceCount == 1, s.contains(":"), s.contains("}") || s.contains(";") { return true }
        let lines = s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count >= 2 else { return false }
        let cssish = lines.filter { ln in
            ln.contains("{") || ln.contains("}") || (ln.contains(":") && !ln.hasPrefix("//") && !ln.contains("function"))
        }
        return cssish.count >= max(2, lines.count * 2 / 3)
    }

    private static func looksLikeStandaloneJavaScript(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("import ") || t.hasPrefix("export ") { return true }
        if t.contains("function ") && !htmlSnippetLooksLikeMarkup(t) { return true }
        if t.contains("const ") && t.contains("="), !t.contains("<") { return true }
        if t.contains("let ") && t.contains("="), !t.contains("<") { return true }
        if t.contains("=>"), !t.contains("<") { return true }
        return false
    }

    /// True when the model mixed instructions with code — never treat as raw file content.
    static func responseContainsModelPreamble(_ s: String) -> Bool {
        let head = String(s.prefix(1200)).lowercased()
        if head.contains("you are an expert") { return true }
        if head.contains("you are a helpful") { return true }
        if head.contains("critical instructions") { return true }
        if head.contains("manual edit guide") { return true }
        if head.contains("you are modifying") { return true }
        if head.contains("return the complete modified file") { return true }
        return false
    }

    /// Drop accidental prose / duplicate fences inside an extracted block; start at real document root for HTML.
    static func sanitizeCodeForFileApply(_ raw: String, fileName: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip a leading fenced wrapper if the model nested ``` inside the block.
        while s.hasPrefix("```") {
            s.removeFirst(3)
            if let nl = s.firstIndex(of: "\n") {
                let langLine = String(s[..<nl]).trimmingCharacters(in: .whitespaces)
                if langLine.isEmpty || langLine.range(of: #"^[\w+#.-]+$"#, options: .regularExpression) != nil {
                    s = String(s[s.index(after: nl)...])
                }
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.hasSuffix("```") {
            s = String(s.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "html" || ext == "htm" {
            if let r = s.range(of: "<!DOCTYPE", options: .caseInsensitive) {
                return String(s[r.lowerBound...])
            }
            if let r = s.range(of: "<html", options: .caseInsensitive) {
                return String(s[r.lowerBound...])
            }
            // Fragment (e.g. CSS-in-html) but preamble still leaked: cut from first markup-looking line.
            if responseContainsModelPreamble(s) {
                let lines = s.components(separatedBy: "\n")
                if let i = lines.firstIndex(where: {
                    let t = $0.trimmingCharacters(in: .whitespaces)
                    return t.hasPrefix("<") && !t.hasPrefix("</")
                }) {
                    return lines[i...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        return s
    }

    static func unfencedLooksLikeApplyableCode(_ s: String, fileName: String) -> Bool {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let codeishExts: Set<String> = ["html", "htm", "css", "js", "ts", "jsx", "tsx", "swift", "json", "md", "xml", "txt"]
        guard codeishExts.contains(ext) else { return false }
        return contentLooksLikeCodeOrMarkup(s)
    }

    /// Heuristic shared with `MessageBubble.codeForApply` for unfenced model output.
    static func contentLooksLikeCodeOrMarkup(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return false }
        if ".#@*{[</`$".contains(first) { return true }
        if trimmed.hasPrefix("import ") || trimmed.hasPrefix("export ") || trimmed.hasPrefix("const ")
            || trimmed.hasPrefix("let ") || trimmed.hasPrefix("function ") {
            return true
        }
        let nonEmptyLines = s.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if nonEmptyLines.count >= 2 {
            let codey = nonEmptyLines.filter {
                $0.contains("{") || $0.contains("}") || $0.contains(":") || $0.hasPrefix(".")
                    || $0.hasPrefix("#") || $0.hasPrefix("@")
            }
            return codey.count >= 2
        }
        return false
    }
}

final class AIManager: ObservableObject, @unchecked Sendable {
    nonisolated static let shared = AIManager()

    @Published var messages: [AIMessage] = [] {
    didSet {
        print("[AIManager] messages changed: count=\(messages.count)")
    }
}
    @Published var lastCodeSuggestion: String? = nil {
    didSet {
        print("[AIManager] lastCodeSuggestion changed: \(lastCodeSuggestion ?? "nil")")
    }
}
    /// Full file contents at the time the current `lastCodeSuggestion` was produced (Diff / Preview “before” side).
    @Published var lastDiffBaselineContent: String? = nil {
    didSet {
        print("[AIManager] lastDiffBaselineContent changed: \(lastDiffBaselineContent ?? "nil")")
    }
}
    @Published var isGenerating: Bool = false {
    didSet {
        print("[AIManager] isGenerating changed: \(isGenerating)")
    }
}
    @Published var lastUsage: APIUsage? = nil {
    didSet {
        print("[AIManager] lastUsage changed: \(lastUsage != nil ? "APIUsage(pf=\(lastUsage!.promptTokens), ct=\(lastUsage!.completionTokens), tt=\(lastUsage!.totalTokens))" : "nil")")
    }
}
    
    // Rate limiting tracking
    @Published var rateLimitRemaining: Int = 50 {
    didSet {
        print("[AIManager] rateLimitRemaining changed: \(rateLimitRemaining)")
    }
}
    @Published var rateLimitTotal: Int = 50 {
    didSet {
        print("[AIManager] rateLimitTotal changed: \(rateLimitTotal)")
    }
}
    @Published var rateLimitResetTime: Date? = nil {
    didSet {
        print("[AIManager] rateLimitResetTime changed: \(rateLimitResetTime != nil ? rateLimitResetTime!.description : "nil")")
    }
}
    
    // Session cost tracking
    @Published var sessionCost: Double = 0.0 {
    didSet {
        print("[AIManager] sessionCost changed: \(sessionCost)")
    }
}
    @Published var sessionTokenCount: Int = 0 {
    didSet {
        print("[AIManager] sessionTokenCount changed: \(sessionTokenCount)")
    }
}
    
    // Truncation info for current request
    @Published var currentTruncationInfo: TruncationInfo? = nil {
    didSet {
        print("[AIManager] currentTruncationInfo changed: \(currentTruncationInfo != nil ? "TruncationInfo(wt=\(currentTruncationInfo!.wasTruncated), os=\(currentTruncationInfo!.originalSize), ts=\(currentTruncationInfo!.truncatedSize))" : "nil")")
    }
}
    @Published var lastInteractionId: String? = nil {
    didSet {
        print("[AIManager] lastInteractionId changed: \(lastInteractionId ?? "nil")")
    }
}
    @Published var lastRequestContext: RequestContext = .file {
    didSet {
        print("[AIManager] lastRequestContext changed: \(lastRequestContext)")
    }
}
    
    /// Phase 3.3: Current conversation session for grouping and load
    @Published var currentSessionId: String? = nil {
    didSet {
        print("[AIManager] currentSessionId changed: \(currentSessionId ?? "nil")")
    }
}
    
    /// Live content while streaming (Phase 3.1)
    @Published var streamingContent: String = "" {
    didSet {
        print("[AIManager] streamingContent changed: \(streamingContent.count) chars")
    }
}
    @Published var streamingCode: String? = nil {
    didSet {
        print("[AIManager] streamingCode changed: \(streamingCode ?? "nil")")
    }
}
    /// Shown while AI Assistant runs workspace tools (agentic loop).
    @Published var agenticToolStatus: String? = nil {
    didSet {
        print("[AIManager] agenticToolStatus changed: \(agenticToolStatus ?? "nil")")
    }
}
    /// When on-device Phi-3’s prompt exceeds MLX’s character budget, set so the UI can show an alert (start + end only are sent).
    @Published var localPhiPromptClampNotice: String? = nil {
    didSet {
        print("[AIManager] localPhiPromptClampNotice changed: \(localPhiPromptClampNotice ?? "nil")")
    }
}
    /// When set, Diff / toolbar must not write the model’s output as a full-file replace (local HTML + incomplete context).
    @Published var localHTMLFullFileApplyBlockedReason: String? = nil {
    didSet {
        print("[AIManager] localHTMLFullFileApplyBlockedReason changed: \(localHTMLFullFileApplyBlockedReason ?? "nil")")
    }
}
    /// File name the current `lastCodeSuggestion` / baseline pair belongs to (avoids sticky Diff when switching documents).
    @Published private(set) var lastDiffAssociatedFileName: String? = nil {
    didSet {
        print("[AIManager] lastDiffAssociatedFileName changed: \(lastDiffAssociatedFileName ?? "nil")")
    }
}
    
    // MARK: - On-Device Model Selection

    /// Selected on-device model identifier
    @AppStorage("selectedLocalModel") var selectedLocalModel: String = "default"

    /// Get token/character budget for current selected local model
    var localModelTokenBudget: Int {
        return 4200
    }

    /// Determine if a role must use a specific local model.
    /// Returns the forced model name or nil if user can choose.
    func forcedLocalModelForRole(_ role: AIRole) -> String? {
        return nil
    }

    /// Get effective local model for a role (respecting forced models)
    func effectiveLocalModel(forRole role: AIRole) -> String {
        if let forced = forcedLocalModelForRole(role) {
            return forced
        }
        return selectedLocalModel
    }

    // MARK: - Message Limit Management (FIX for freeze after 3+ responses)
    
    /// Maximum number of messages to keep in memory (prevents freeze from unbounded growth)
    /// Each exchange = 1 user + 1 assistant message = 2 messages
    /// 50 messages = ~25 exchanges, which is generous for mobile
    internal let maxMessagesInMemory = 50
    
    /// Warn user when message count approaches the limit
    var isApproachingMessageLimit: Bool {
        messages.count >= maxMessagesInMemory - 10
    }
    
    var messageCountWarning: String? {
        if messages.count >= maxMessagesInMemory {
            return "Message history limit reached (\(messages.count)/\(maxMessagesInMemory)). Older messages will be automatically removed."
        } else if isApproachingMessageLimit {
            return "Approaching message limit (\(messages.count)/\(maxMessagesInMemory)). Consider resetting the session."
        }
        return nil
    }
    
    // Role-based routing: direct vendor selection; UI shows warnings when credentials are missing.
    @Published var currentRole: AIRole = .coder
    @Published var headerWarning: String? = nil
    /// When non-nil, "Fix in browser" opens this provider's API key page.

    /// Phase A: In-app status for Phi-3 model download (no console needed). Progress 0...1; nil = not downloading.
    @Published var localModelDownloadProgress: Double? = nil
    @Published var localModelDownloadStatus: String? = nil
    @Published var fallbackProviderForBrowser: AIProvider? = nil
    
    private var currentTask: URLSessionDataTask? = nil

    /// When set, the last Phi response for a non-HTML file should be spliced back into
    /// the full original rather than applied as a whole-file replace.
    /// Cleared after every request (success or failure).
    var pendingSurgicalExtraction: SurgicalExtraction? = nil
    /// Original full content paired with the pending surgical extraction (needed for splice).
    var pendingSurgicalOriginalContent: String? = nil

    /// Default `URLRequest.timeoutInterval` is 60s; cloud LLM calls (especially agentic tool loops + large HTML) often exceed that.
    private static let aiHTTPRequestTimeout: TimeInterval = 300

    private static func configureAIHTTPRequest(_ request: inout URLRequest) {
        request.timeoutInterval = aiHTTPRequestTimeout
    }

    /// Friendlier copy than raw `NSURLErrorTimedOut` for in-chat error rows.
    private static func mapAIURLSessionErrorForDisplay(_ error: Error) -> Error {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain, ns.code == NSURLErrorTimedOut else { return error }
        return NSError(
            domain: "AIManager",
            code: NSURLErrorTimedOut,
            userInfo: [NSLocalizedDescriptionKey: "Request timed out. Large files or slow networks may need more time — try again or reduce context."]
        )
    }

    /// Mirrors `HTMLWebView` sanitization: `JSONSerialization` can throw ObjC exceptions on nested `UInt64`, etc.
    private static func sanitizeJSONObjectForJSONSerialization(_ object: Any) -> Any {
        switch object {
        case let u as UInt64:
            return NSNumber(value: u)
        case let u as UInt:
            return NSNumber(value: u)
        case let u as UInt32:
            return NSNumber(value: u)
        case let i as Int64:
            return NSNumber(value: i)
        case let d as Double:
            return d.isFinite ? d : NSNull()
        case let f as Float:
            return f.isFinite ? f : NSNull()
        case let dict as [String: Any]:
            var out: [String: Any] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                out[k] = sanitizeJSONObjectForJSONSerialization(v)
            }
            return out
        case let arr as [Any]:
            return arr.map { sanitizeJSONObjectForJSONSerialization($0) }
        case let arr as NSArray:
            return arr.map { sanitizeJSONObjectForJSONSerialization($0 as Any) }
        case let dict as NSDictionary:
            var out: [String: Any] = [:]
            for key in dict.allKeys {
                guard let ks = key as? String, let v = dict.object(forKey: key) else { continue }
                out[ks] = sanitizeJSONObjectForJSONSerialization(v as Any)
            }
            return out
        default:
            return object
        }
    }

    /// Short follow-ups that classify as `full` can reuse the last HTML region slice (CSS/JS/body) for the same file size.
    private static let htmlStickyMaxPromptChars = 320

    private struct HTMLLocalStickyState {
        let fileName: String
        let fileCharCount: Int
        let intentLabel: String
        let slice: String
        let banner: String?
    }

    private var htmlLocalSticky: HTMLLocalStickyState?
    private let htmlStickyLock = NSLock()
    // Non-streaming vendor calls + agentic tool loop where supported.

    /// Instructs models to spell out where to paste / what to delete when the user copies instead of Apply to editor.
    private static let assistantManualEditGuideInstructions = """
        Manual edit guide (required by default): After your main answer—and after any fenced code—add a short section titled **Manual edit guide** for copy/paste workflows:
        - **Insert at:** Line numbers counted from **line 1 of the code excerpt in this message** (not the whole file unless the full file was shown), and/or clear anchors (e.g. inside the first `<style>` block, before `</style>`, or after a named selector/rule).
        - **Remove / replace:** If the user must delete existing text first, list the line range **within this excerpt** or quote the first and last line to remove; say “replace the block between … and …”.
        - If the excerpt is truncated or intent-sliced (e.g. CSS-only), say line numbers are **relative to the excerpt** and full-file positions may differ.
        """

    /// Instructs the model to confirm before reading files beyond the primary file unless the user already named or granted them in chat.
    private static let relatedWorkspaceFilesAccessPrompt = """

    ## Related files & workspace access
    - You usually receive only the **primary file** in full. Paths referenced in code (`import`, `<script src>`, `<link href>`, `fetch`, images, CSS URLs) or **mentioned in chat** are not automatically readable.
    - Before using tools to read another file, **ask briefly** for permission or ask the user to list relative paths they want included—unless they already named or confirmed those paths in this conversation.
    - After the user grants access (names paths or confirms), use `read_file`, `search`, or `list_directory` only within the workspace sandbox.
    """

    /// Local Phi-3: Q&A / layout questions — avoids MODIFY + CRITICAL INSTRUCTIONS leakage and hallucinated URLs.
    private static func buildLocalPhiReadOnlyContext(
        fileName: String,
        fileExt: String,
        htmlBannerLine: String,
        wasTruncated: Bool,
        truncatedContent: String,
        userPrompt: String,
        trailingRequestLabel: String,
        designBiasPrefix: String
    ) -> String {
        let note = wasTruncated ? "\n[Note: Excerpt may be truncated for on-device limits.]\n" : ""
        return """
        You are helping with one open file. Answer the user's question using ONLY the excerpt below.

        Rules:
        - Prefer a short, direct answer (e.g. top-left, top-right, in the header, first row, sidebar). If markup does not define placement and you cannot infer it, say you cannot tell from this excerpt.
        - Do NOT invent URLs, links, or placeholders like [URL]. Do NOT repeat long bullet lists labeled CRITICAL INSTRUCTIONS or Manual edit guide unless the user asked for editing steps.
        - Only include fenced code if the user explicitly asked for code changes.

        \(designBiasPrefix)File: \(fileName)
        \(htmlBannerLine)\(note)
        Excerpt:
        ```\(fileExt)
        \(truncatedContent)
        ```

        \(trailingRequestLabel): \(userPrompt)
        """
    }

    private static func buildLocalPhiModifyContextWithRequirements(
        fileName: String,
        fileExt: String,
        htmlBannerLine: String,
        wasTruncated: Bool,
        truncatedContent: String,
        userPrompt: String,
        designBiasPrefix: String
    ) -> String {
        let truncNote = wasTruncated ? "\n[Note: File was truncated to fit context limits - preserving core structure, boundaries, and recent changes]\n" : ""
        return """
        You are an expert coding assistant. MODIFY the existing \(fileExt) file to \(userPrompt).

        CRITICAL INSTRUCTIONS:
        - You are MODIFYING existing code, NOT creating a new file or page
        - Keep ALL existing code that doesn't need to change
        - Only add, modify, or remove the specific parts requested
        - Maintain the existing file structure, imports, classes, functions, and overall architecture
        - If adding a feature, integrate it seamlessly into the existing code structure
        - Preserve all existing functionality unless explicitly asked to change it
        - Return the COMPLETE modified file, not just the changed parts

        \(Self.assistantManualEditGuideInstructions)

        \(designBiasPrefix)File: \(fileName)
        \(htmlBannerLine)\(truncNote)

        Current code (MODIFY this, don't replace it):
        ```\(fileExt)
        \(truncatedContent)
        ```

        Requirements:
        - MODIFY the existing code to add/change what was requested
        - Keep all unchanged code exactly as it is
        - Only change what's necessary for the requested modification
        - Maintain code style, formatting, and structure
        - Ensure the modification integrates seamlessly with existing code
        - Return the complete file with your modifications

        Request: \(userPrompt)
        """
    }

    private static func buildLocalPhiModifyContextWithRole(
        fileName: String,
        fileExt: String,
        htmlBannerLine: String,
        wasTruncated: Bool,
        truncatedContent: String,
        userPrompt: String,
        designBiasPrefix: String
    ) -> String {
        let truncNote = wasTruncated ? "\n[Note: File was truncated to fit context limits.]\n" : ""
        return """
        You are an expert coding assistant. MODIFY the existing \(fileExt) file to \(userPrompt).

        CRITICAL INSTRUCTIONS:
        - You are MODIFYING existing code, NOT creating a new file or page
        - Keep ALL existing code that doesn't need to change
        - Only add, modify, or remove the specific parts requested
        - Maintain the existing file structure, imports, classes, functions, and overall architecture
        - Preserve all existing functionality unless explicitly asked to change it
        - Return the COMPLETE modified file, not just the changed parts

        \(Self.assistantManualEditGuideInstructions)

        \(designBiasPrefix)File: \(fileName)
        \(htmlBannerLine)\(truncNote)

        Current code (MODIFY this, don't replace it):
        ```\(fileExt)
        \(truncatedContent)
        ```

        Request: \(userPrompt)
        """
    }

    // Managers
    private let logger = AIInteractionLogger.shared
    private let metrics = AIPerformanceMetrics.shared
    private let qualityScorer = AIQualityScorer.shared
    
    struct TruncationInfo {
        let wasTruncated: Bool
        let originalSize: Int
        let truncatedSize: Int
        let keptBoundaries: Bool
        let keptCenterpoint: Bool
        let keptRecentContext: Bool
        let keptDependencies: Bool
        let strategy: String
    }
    
    enum RequestContext {
        case file
        case standalone
    }
    
    // API Key storage (using Keychain)
    private var apiKeys: [AIModel: String] {
        var keys: [AIModel: String] = [:]
        for model in AIModel.allCases {
            if let key = KeychainHelper.load(key: "apiKey_\(model.rawValue)") {
                keys[model] = key
                continue
            }
            let providerKey = KeychainHelper.load(key: model.provider.defaultKeychainKey)
            if let providerKey {
                keys[model] = providerKey
            }
        }
        return keys
    }
    
    private init() {
        migrateKeysToKeychain()

        // Step 3: Sanitize UserDefaults routing to prevent legacy cloud slugs
        sanitizeRoleRoutingDefaults()

        // (Proprietary framework setup removed)
    }
    
    // Step 3: Legacy dead model IDs that should never be sent to cloud APIs
    private static let legacyDeadModelIds: Set<String> = [
        "arcee-ai/trinity-large-thinking:free"
    ]

    // Step 3: Sanitize UserDefaults to prevent stale cloud model IDs leaking into local provider selection
    private func sanitizeRoleRoutingDefaults() {
        for role in AIRole.allCases {
            let provKey = "\(roleProviderKey)_\(role.rawValue)"
            let modelKey = "\(roleModelKey)_\(role.rawValue)"

            // Read current values
            let providerStr = UserDefaults.standard.string(forKey: provKey)
            let storedModelId = UserDefaults.standard.string(forKey: modelKey)

            guard let providerStr = providerStr, let provider = AIProvider(rawValue: providerStr) else {
                continue
            }

            var needsProviderRewrite = false
            var needsModelRewrite = false
            var newProvider = provider
            var newModelId = storedModelId

            // CRITICAL: If model ID is in the legacy dead list, FORCE switch to local + Phi-3
            if let modelId = storedModelId, Self.legacyDeadModelIds.contains(modelId) {
                print("[AIManager.sanitizeRoleRoutingDefaults] 🚨 CRITICAL: Found legacy dead model ID for role \(role.rawValue): \(modelId) — forcing .local")
                newProvider = .local
                newModelId = AIModel.phi3Local.modelName
                needsProviderRewrite = true
                needsModelRewrite = true
            }

            // If provider is .local but model ID is not the canonical Phi-3 name, rewrite it
            if provider.isLocal && storedModelId != AIModel.phi3Local.modelName {
                print("[AIManager.sanitizeRoleRoutingDefaults] ⚠️ Found non-canonical local model for role \(role.rawValue): \(storedModelId ?? "nil")")
                newModelId = AIModel.phi3Local.modelName
                needsModelRewrite = true
            }

            // Apply rewrites
            if needsProviderRewrite {
                UserDefaults.standard.set(newProvider.rawValue, forKey: provKey)
                print("[AIManager.sanitizeRoleRoutingDefaults] ✅ Rewrote provider for role \(role.rawValue) to: \(newProvider.rawValue)")
            }
            if needsModelRewrite, let newModelId = newModelId {
                UserDefaults.standard.set(newModelId, forKey: modelKey)
                print("[AIManager.sanitizeRoleRoutingDefaults] ✅ Rewrote model ID for role \(role.rawValue) to: \(newModelId)")
            }
        }

        // Step 3b: Sanitize Custom Routing (slot 6) — same dead-slug list. This is the
        // override path used by sendAgenticStudioRequest *before* it checks model.provider == .local,
        // so a stale value here silently overrides the user's Studio picker selection.
        let customModelKey = AICustomRoutingStorageKey.modelId
        if let storedCustomModel = UserDefaults.standard.string(forKey: customModelKey),
           Self.legacyDeadModelIds.contains(storedCustomModel) {
            print("[AIManager.sanitizeRoleRoutingDefaults] 🚨 Found legacy dead model ID in Custom Routing: \(storedCustomModel) — clearing modelId and disabling override")
            UserDefaults.standard.removeObject(forKey: customModelKey)
            UserDefaults.standard.set(false, forKey: AICustomRoutingStorageKey.enabled)
        }

        UserDefaults.standard.synchronize()
    }

    private func migrateKeysToKeychain() {
        let defaults = UserDefaults.standard
        // Previously shipped builds stored an OpenRouter default key in UserDefaults.
        
        // Check if we need to migrate or set default
        var needsDefault = true
        for model in AIModel.allCases {
            let keyName = "apiKey_\(model.rawValue)"
            // Check Keychain first
            if KeychainHelper.load(key: keyName) != nil {
                needsDefault = false
                continue
            }
            // Migrate from UserDefaults if exists
            if let oldKey = defaults.string(forKey: keyName) {
                _ = KeychainHelper.save(key: keyName, value: oldKey)
                defaults.removeObject(forKey: keyName)
                needsDefault = false
            }
        }
        
        _ = needsDefault // keep for old migrations; no default keys are set anymore.
    }
    
    func getAPIKey(for model: AIModel) -> String? {
        return apiKeys[model]
    }
    
    func setAPIKey(_ key: String, for model: AIModel) {
        let success = KeychainHelper.save(key: "apiKey_\(model.rawValue)", value: key)
        if !success {
            print("[AIManager] Warning: Failed to save API key to Keychain")
        } else {
            objectWillChange.send()
        }
        if model.provider == .mistral,
           KeychainHelper.load(key: AIProvider.mistral.defaultKeychainKey) == nil {
            _ = KeychainHelper.save(key: AIProvider.mistral.defaultKeychainKey, value: key)
        }
    }

    // MARK: - Provider-level keys (for role-based routing and AI Providers settings)
    func getAPIKey(provider: AIProvider) -> String? {
        // Slot-based credentials: prefer the active slot (1...5); fall back to legacy single-key storage.
        let slot = providerActiveSlot(provider: provider)
        if let k = getAPIKey(provider: provider, slot: slot), !k.isEmpty { return k }
        return KeychainHelper.load(key: provider.defaultKeychainKey)
    }
    
    func setAPIKey(_ key: String, provider: AIProvider) {
        // Write into the active slot; do not overwrite legacy keys.
        setAPIKey(key, provider: provider, slot: providerActiveSlot(provider: provider))
    }

    // MARK: - Provider credential slots (1...5)
    private static let providerSlotKeyPrefix = "ai_provider_active_slot"

    func providerActiveSlot(provider: AIProvider) -> Int {
        let key = "\(Self.providerSlotKeyPrefix)_\(provider.rawValue)"
        let v = UserDefaults.standard.integer(forKey: key)
        // integer(forKey:) returns 0 when missing; default to 1.
        if (1...5).contains(v) { return v }
        return 1
    }

    func setProviderActiveSlot(_ slot: Int, provider: AIProvider) {
        let clamped = min(max(slot, 1), 5)
        let key = "\(Self.providerSlotKeyPrefix)_\(provider.rawValue)"
        UserDefaults.standard.set(clamped, forKey: key)
        objectWillChange.send()
    }

    private func providerSlotKeychainKey(provider: AIProvider, slot: Int) -> String {
        "apiKey_\(provider.rawValue)_slot\(min(max(slot, 1), 5))"
    }

    private func providerSlotSecretKeychainKey(provider: AIProvider, slot: Int) -> String {
        "apiSecret_\(provider.rawValue)_slot\(min(max(slot, 1), 5))"
    }

    func getAPIKey(provider: AIProvider, slot: Int) -> String? {
        KeychainHelper.load(key: providerSlotKeychainKey(provider: provider, slot: slot))
    }

    func setAPIKey(_ key: String, provider: AIProvider, slot: Int) {
        let ok = KeychainHelper.save(key: providerSlotKeychainKey(provider: provider, slot: slot), value: key)
        if !ok {
            print("[AIManager] Warning: Failed to save API key to Keychain for \(provider.displayName) slot \(slot)")
        } else {
            print("[AIManager] API key saved for \(provider.displayName) slot \(slot)")
            objectWillChange.send()
        }
    }

    func getProviderSecret(provider: AIProvider, slot: Int) -> String? {
        KeychainHelper.load(key: providerSlotSecretKeychainKey(provider: provider, slot: slot))
    }

    func setProviderSecret(_ secret: String, provider: AIProvider, slot: Int) {
        let ok = KeychainHelper.save(key: providerSlotSecretKeychainKey(provider: provider, slot: slot), value: secret)
        if ok {
            objectWillChange.send()
        }
    }

    // MARK: - Custom slot (6th) credentials
    private func customSlotKeychainKey(provider: AIProvider) -> String {
        "apiKey_Custom_\(provider.rawValue)"
    }

    private func customSlotSecretKeychainKey(provider: AIProvider) -> String {
        "apiSecret_Custom_\(provider.rawValue)"
    }

    func getCustomSlotAPIKey(provider: AIProvider) -> String? {
        KeychainHelper.load(key: customSlotKeychainKey(provider: provider))
    }

    func setCustomSlotAPIKey(_ key: String, provider: AIProvider) {
        let ok = KeychainHelper.save(key: customSlotKeychainKey(provider: provider), value: key)
        if ok {
            objectWillChange.send()
        }
    }

    func getCustomSlotSecret(provider: AIProvider) -> String? {
        KeychainHelper.load(key: customSlotSecretKeychainKey(provider: provider))
    }

    func setCustomSlotSecret(_ secret: String, provider: AIProvider) {
        let ok = KeychainHelper.save(key: customSlotSecretKeychainKey(provider: provider), value: secret)
        if ok {
            objectWillChange.send()
        }
    }
    
    // MARK: - Role config (provider + model id per role; stored in UserDefaults)
    private let roleProviderKey = "air_role_provider"
    private let roleModelKey = "air_role_model"
    
    func roleProvider(for role: AIRole) -> AIProvider {
        let key = "\(roleProviderKey)_\(role.rawValue)"
        guard let raw = UserDefaults.standard.string(forKey: key),
              let p = AIProvider(rawValue: raw) else {
            let defaultProv = defaultProvider(for: role)
            print("[AIManager.roleProvider] ⚠️ No saved provider for role \(role.rawValue) (key=\(key)), using default: \(defaultProv.displayName)")
            return defaultProv
        }
        print("[AIManager.roleProvider] ✅ Found saved provider for role \(role.rawValue): \(p.displayName)")
        return p
    }
    
    func setRoleProvider(_ provider: AIProvider, for role: AIRole) {
        let provKey = "\(roleProviderKey)_\(role.rawValue)"
        let modelKey = "\(roleModelKey)_\(role.rawValue)"
        UserDefaults.standard.set(provider.rawValue, forKey: provKey)
        print("[AIManager.setRoleProvider] 📝 SAVING: key=\(provKey), provider=\(provider.rawValue)")

        if provider.isLocal {
            UserDefaults.standard.set(AIModel.phi3Local.modelName, forKey: modelKey)
            print("[AIManager.setRoleProvider] 📝 SAVING LOCAL: modelKey=\(modelKey), modelName=\(AIModel.phi3Local.modelName)")
            // Step 2: Remove legacy combined-model key when switching to local
            UserDefaults.standard.removeObject(forKey: "air_role_model_legacy_\(role.rawValue)")
        } else {
            let modelId = Self.defaultRoleCloudModelId(provider: provider, role: role)
            UserDefaults.standard.set(modelId, forKey: modelKey)
            print("[AIManager.setRoleProvider] 📝 SAVING CLOUD: modelKey=\(modelKey), modelId=\(modelId)")
        }

        // Verify the save immediately
        if let savedProvider = UserDefaults.standard.string(forKey: provKey) {
            print("[AIManager.setRoleProvider] ✅ VERIFIED SAVE: key=\(provKey) now equals \(savedProvider)")
        } else {
            print("[AIManager.setRoleProvider] ❌ VERIFICATION FAILED: key=\(provKey) not found after save!")
        }

        // Step 2: Synchronize to ensure writes are persisted immediately
        UserDefaults.standard.synchronize()

        // Dispatch on main thread for reliable view notification
        DispatchQueue.main.async {
            self.objectWillChange.send()
        }
    }
    
    /// Stored API model id for the role. When provider is `.local`, always the canonical Phi-3 label (never a cloud id like `mistral-small`).
    func roleModelId(for role: AIRole) -> String {
        let provider = roleProvider(for: role)
        let key = "\(roleModelKey)_\(role.rawValue)"
        let stored = UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 }

        if provider.isLocal {
            let canonical = AIModel.phi3Local.modelName
            if stored != canonical {
                UserDefaults.standard.set(canonical, forKey: key)
            }
            return canonical
        }

        if let stored {
            if stored == AIModel.phi3Local.modelName {
                let fallback = defaultModelId(for: role)
                UserDefaults.standard.set(fallback, forKey: key)
                return fallback
            }
            return stored
        }
        return defaultModelId(for: role)
    }
    
    func setRoleModelId(_ modelId: String, for role: AIRole) {
        UserDefaults.standard.set(modelId, forKey: "\(roleModelKey)_\(role.rawValue)")
        // Dispatch on main thread for reliable view notification
        DispatchQueue.main.async {
            self.objectWillChange.send()
        }
    }

    /// Assistant header: never show "On-Device (Phi-3) / mistral-small" — local is Phi-3 only; cloud shows vendor + model id.
    func assistantModelLine(for role: AIRole) -> String {
        let p = roleProvider(for: role)
        if p.isLocal {
            return AIModel.phi3Local.rawValue
        }
        return "\(p.displayName) · \(roleModelId(for: role))"
    }

    /// Context meter in Assistant (matches truncation in `sendRequestWithRole`).
    func maxContextTokensForAssistantRole(_ role: AIRole) -> Int {
        let p = roleProvider(for: role)
        if p.isLocal { return AIModel.phi3Local.maxContextTokens }
        if getAPIKey(provider: p) != nil { return 128_000 }
        return 128_000
    }
    
    private func defaultProvider(for role: AIRole) -> AIProvider {
        switch role {
        case .coder: return .mistral
        case .uiDesign: return .googleGemini
        case .heavyRefactor: return .mistral
        default: return .mistral
        }
    }
    
    private func defaultModelId(for role: AIRole) -> String {
        Self.defaultRoleCloudModelId(provider: defaultProvider(for: role), role: role)
    }

    /// Public accessor for the settings view to show the current model id for a role+provider.
    func defaultRoleCloudModelId(for role: AIRole, provider: AIProvider) -> String {
        Self.defaultRoleCloudModelId(provider: provider, role: role)
    }

    /// Default remote model id when a role’s provider is set (every vendor has valid ids).
    private static func defaultRoleCloudModelId(provider: AIProvider, role: AIRole) -> String {
        switch provider {
        case .local:
            return AIModel.phi3Local.modelName
        case .mistral:
            switch role {
            case .coder: return "mistral-small"
            case .uiDesign: return "mistral-small"
            case .heavyRefactor: return "mistral-medium"
            default: return "mistral-small"
            }
        case .openAI:
            return "gpt-4o-mini"
        case .googleGemini:
            switch role {
            case .coder: return "gemini-2.0-flash"
            case .uiDesign: return "gemini-2.0-flash"
            case .heavyRefactor: return "gemini-2.5-flash-preview-05-20"
            default: return "gemini-2.0-flash"
            }
        case .huggingFace:
            return "Qwen/Qwen2.5-Coder-7B-Instruct"
        case .anthropic:
            return "claude-3-5-sonnet-latest"
        }
    }

    // MARK: - Custom routing (slot 6)
    private func customRoutingOverrideIfEnabled() -> (provider: AIProvider, modelId: String?)? {
        let enabled = UserDefaults.standard.bool(forKey: AICustomRoutingStorageKey.enabled)
        guard enabled else { return nil }
        guard let raw = UserDefaults.standard.string(forKey: AICustomRoutingStorageKey.providerRaw),
              let provider = AIProvider(rawValue: raw) else { return nil }
        let modelId = UserDefaults.standard.string(forKey: AICustomRoutingStorageKey.modelId)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (provider, (modelId?.isEmpty == false) ? modelId : nil)
    }
    
    /// Resolve current role to (provider, modelId). If primary provider has no key, stays on the primary provider and sets headerWarning so the UI can explain what to fix. Local provider does not require a key.
    func resolveProviderAndModelForCurrentRole() -> (provider: AIProvider, modelId: String) {
        print("[AIManager.resolveProviderAndModelForCurrentRole] 🔍 RESOLVING...")
        print("[AIManager.resolveProviderAndModelForCurrentRole] 🎯 currentRole: \(currentRole.displayName)")

        // Picker-wins guard: if the user explicitly set this role's provider to .local,
        // do NOT let the persisted Custom Routing override (slot 6) hijack the request to a
        // cloud endpoint. Custom Routing's provider picker does not include .local, so its
        // override is always cloud-bound — honoring the role here keeps on-device on-device.
        let roleSavedAsLocal = roleProvider(for: currentRole).isLocal

        if !roleSavedAsLocal, let custom = customRoutingOverrideIfEnabled() {
            print("[AIManager.resolveProviderAndModelForCurrentRole] 🔀 CUSTOM ROUTING ENABLED")
            let provider = custom.provider
            let modelId = custom.modelId ?? Self.defaultRoleCloudModelId(provider: provider, role: currentRole)
            print("[AIManager.resolveProviderAndModelForCurrentRole] 🔀 Custom provider: \(provider.displayName), modelId: \(modelId)")
            if provider.isLocal {
                DispatchQueue.main.async {
                    self.headerWarning = nil
                    self.fallbackProviderForBrowser = nil
                }
                return (provider, modelId)
            }
            if getAPIKey(provider: provider) != nil {
                DispatchQueue.main.async {
                    self.headerWarning = "Custom routing enabled"
                    self.fallbackProviderForBrowser = nil
                }
            } else {
                DispatchQueue.main.async {
                    self.headerWarning = "Custom routing: missing key for \(provider.displayName)"
                    self.fallbackProviderForBrowser = provider
                }
            }
            return (provider, modelId)
        }

        let role = currentRole
        print("[AIManager.resolveProviderAndModelForCurrentRole] 📋 Using role: \(role.displayName)")
        let primary = roleProvider(for: role)
        let modelId = roleModelId(for: role)
        print("[AIManager.resolveProviderAndModelForCurrentRole] 📋 Resolved to provider: \(primary.displayName), modelId: \(modelId)")

        if primary.isLocal {
            print("[AIManager.resolveProviderAndModelForCurrentRole] ✅ LOCAL PROVIDER SELECTED - Will use on-device Phi-3")
            DispatchQueue.main.async {
                self.headerWarning = nil
                self.fallbackProviderForBrowser = nil
            }
            return (primary, modelId)
        }

        print("[AIManager.resolveProviderAndModelForCurrentRole] 🌐 CLOUD PROVIDER: \(primary.displayName)")
        if getAPIKey(provider: primary) != nil {
            print("[AIManager.resolveProviderAndModelForCurrentRole] 🔑 Found API key for \(primary.displayName)")
            DispatchQueue.main.async {
                self.headerWarning = nil
                self.fallbackProviderForBrowser = nil
            }
            return (primary, modelId)
        }

        print("[AIManager.resolveProviderAndModelForCurrentRole] ❌ NO API KEY for \(primary.displayName)")
        // No key configured for the current provider: stay on the same provider, surface a header warning,
        // and let the user fix credentials or switch providers manually. There is no hidden OpenRouter fallback.
        DispatchQueue.main.async {
            self.headerWarning = "\(primary.displayName) key missing – open AI Providers to add a key or switch provider."
            self.fallbackProviderForBrowser = primary
        }
        return (primary, modelId)
    }
    
    func sendRequest(
        prompt: String,
        fileContent: String,
        fileName: String,
        model: AIModel,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        lastRequestContext = .file
        cancelCurrentRequest()
        let startTime = Date()
        
        DispatchQueue.main.async {
            self.isGenerating = true
            self.lastUsage = nil
            self.currentTruncationInfo = nil
            self.localPhiPromptClampNotice = nil
            self.localHTMLFullFileApplyBlockedReason = nil
        }
        
        // Add user message
        let userMessage = AIMessage(
            content: prompt,
            code: nil,
            isUser: true,
            timestamp: Date()
        )
        DispatchQueue.main.async {
            self.messages.append(userMessage)
            self.trimMessagesIfNeeded()  // FIX: Trim old messages to prevent unbounded growth
        }

        let apiPrompt = BuildDiagnosticsRunner.augmentedPrompt(for: prompt)
        
        if model.provider == .local {
            let phiMax = model.maxFileContentTokens
            AIInferenceTrace.info("[AIManager.sendRequest] 🚀 LOCAL PROVIDER SELECTED: model=\(model.modelName)")
            print("[AIManager.sendRequest] 🚀 LOCAL PROVIDER SELECTED: model=\(model.modelName)")

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else {
                    AIInferenceTrace.error("[AIManager.sendRequest] ❌ Self released during local processing")
                    print("[AIManager.sendRequest] ❌ Self released during local processing")
                    return
                }

                print("[AIManager.sendRequest] 📝 Processing local request: fileName=\(fileName) promptLen=\(prompt.count)")

                let r: HTMLLocalContextSlicer.Result
                if HTMLLocalContextSlicer.isHTMLFileName(fileName) {
                    print("[AIManager.sendRequest] 📄 HTML file detected, using region slicing")
                    r = self.htmlPrepareForLocalTurn(fileName: fileName, fileContent: fileContent, prompt: prompt)
                } else {
                    // Non-HTML: use surgical extraction to focus Phi on the relevant block.
                    let surgical = SurgicalBlockExtractor.extract(from: fileContent, query: prompt)
                    if surgical.isFullFile {
                        print("[AIManager.sendRequest] 📝 Non-HTML (small/no anchor), using full content")
                    } else {
                        print("[AIManager.sendRequest] ✂️ Surgical extraction: lines \(surgical.startLine)–\(surgical.endLine) of \(fileContent.components(separatedBy: "\n").count)")
                    }
                    // Store extraction info so the completion handler can splice back.
                    DispatchQueue.main.async {
                        self.pendingSurgicalExtraction = surgical.isFullFile ? nil : surgical
                        self.pendingSurgicalOriginalContent = surgical.isFullFile ? nil : fileContent
                    }
                    r = HTMLLocalContextSlicer.Result(
                        contentForTruncation: surgical.slice,
                        contextBanner: surgical.isFullFile ? nil : "⚡ Surgical context: lines \(surgical.startLine + 1)–\(surgical.endLine + 1)",
                        usedRegionSlice: !surgical.isFullFile,
                        intentLabel: surgical.isFullFile ? "n/a" : "surgical"
                    )
                }
                let sliceInput = r.contentForTruncation
                let htmlBanner = r.contextBanner
                AIInferenceTrace.info("[AIManager.sendRequest] HTMLLocalContext intent=\(r.intentLabel) regionSlice=\(r.usedRegionSlice) chars \(fileContent.count)→\(sliceInput.count)")
                print("[AIManager.sendRequest] 📊 Context: intent=\(r.intentLabel) regionSlice=\(r.usedRegionSlice) chars \(fileContent.count)→\(sliceInput.count)")
                let truncatedContent: String
                let truncationInfo: TruncationInfo
                if r.usedRegionSlice {
                    (truncatedContent, truncationInfo) = self.simpleTruncateForLocalRegionSlice(sliceInput, maxTokens: phiMax)
                } else {
                    (truncatedContent, truncationInfo) = self.truncateFileContentWithInfo(sliceInput, maxTokens: phiMax)
                }
                DispatchQueue.main.async {
                    self.currentTruncationInfo = truncationInfo
                }
                let fileExt = self.fileExtension(fileName)
                var htmlBannerLine = htmlBanner.map { "\($0)\n\n" } ?? ""
                if let ms = HTMLLocalContextSlicer.multiSurfaceWorkflowBanner(prompt) {
                    htmlBannerLine = ms + htmlBannerLine
                }
                let wasTruncated = truncatedContent != sliceInput
                let revolver = RevolverGamifiedTokens.promptInjection(
                    fileName: fileName,
                    userPrompt: prompt,
                    htmlIntentLabel: HTMLLocalContextSlicer.isHTMLFileName(fileName) ? r.intentLabel : nil,
                    localExcerptCharCount: HTMLLocalContextSlicer.isHTMLFileName(fileName) ? truncatedContent.count : nil
                )
                let context: String
                if HTMLLocalContextSlicer.prefersReadOnlyLocalPrompt(prompt) {
                    context = Self.buildLocalPhiReadOnlyContext(
                        fileName: fileName,
                        fileExt: fileExt,
                        htmlBannerLine: htmlBannerLine,
                        wasTruncated: wasTruncated,
                        truncatedContent: truncatedContent,
                        userPrompt: apiPrompt,
                        trailingRequestLabel: "Question",
                        designBiasPrefix: revolver
                    )
                } else {
                    context = Self.buildLocalPhiModifyContextWithRequirements(
                        fileName: fileName,
                        fileExt: fileExt,
                        htmlBannerLine: htmlBannerLine,
                        wasTruncated: wasTruncated,
                        truncatedContent: truncatedContent,
                        userPrompt: apiPrompt,
                        designBiasPrefix: revolver
                    )
                }
                self.callAPI(
                    prompt: context,
                    model: model,
                    fileName: fileName,
                    originalFileContent: fileContent,
                    truncatedContent: truncatedContent,
                    truncationInfo: truncationInfo,
                    startTime: startTime,
                    retryCount: 0,
                    usedRegionSlice: r.usedRegionSlice,
                    excerptTruncated: wasTruncated,
                    completion: completion
                )
            }
            return
        }

        let sliceInput = fileContent
        let htmlBanner: String? = nil
        let (truncatedContent, truncationInfo) = truncateFileContentWithInfo(sliceInput, maxTokens: model.maxFileContentTokens)
        let wasTruncated = truncatedContent != sliceInput

        DispatchQueue.main.async {
            self.currentTruncationInfo = truncationInfo
        }

        let fileExt = fileExtension(fileName)
        let htmlBannerLine = htmlBanner.map { "\($0)\n\n" } ?? ""
        let context = """
        You are an expert coding assistant. MODIFY the existing \(fileExt) file to \(apiPrompt).

        CRITICAL INSTRUCTIONS:
        - You are MODIFYING existing code, NOT creating a new file or page
        - Keep ALL existing code that doesn't need to change
        - Only add, modify, or remove the specific parts requested
        - Maintain the existing file structure, imports, classes, functions, and overall architecture
        - If adding a feature, integrate it seamlessly into the existing code structure
        - Preserve all existing functionality unless explicitly asked to change it
        - Return the COMPLETE modified file, not just the changed parts

        \(Self.assistantManualEditGuideInstructions)

        File: \(fileName)
        \(htmlBannerLine)\(wasTruncated ? "\n[Note: File was truncated to fit context limits - preserving core structure, boundaries, and recent changes]\n" : "")

        Current code (MODIFY this, don't replace it):
        ```\(fileExt)
        \(truncatedContent)
        ```

        Requirements:
        - MODIFY the existing code to add/change what was requested
        - Keep all unchanged code exactly as it is
        - Only change what's necessary for the requested modification
        - Maintain code style, formatting, and structure
        - Ensure the modification integrates seamlessly with existing code
        - Return the complete file with your modifications

        Request: \(apiPrompt)
        """

        callAPI(
            prompt: context,
            model: model,
            fileName: fileName,
            originalFileContent: fileContent,
            truncatedContent: truncatedContent,
            truncationInfo: truncationInfo,
            startTime: startTime,
            retryCount: 0,
            completion: completion
        )
    }
    
    /// Send using current role (Default/UI/Heavy) or Custom routing override (slot 6).
    func sendRequestWithRole(
        prompt: String,
        fileContent: String,
        fileName: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        lastRequestContext = .file
        cancelCurrentRequest()
        let startTime = Date()
        print("\n[AIManager.sendRequestWithRole] 🚀 STARTING REQUEST")
        print("[AIManager.sendRequestWithRole] 📝 Current role: \(currentRole.displayName)")
        let (provider, modelId) = resolveProviderAndModelForCurrentRole()
        print("[AIManager.sendRequestWithRole] ✅ RESOLVED: provider=\(provider.displayName), modelId=\(modelId)")
        if currentSessionId == nil {
            currentSessionId = UUID().uuidString
        }
        
        DispatchQueue.main.async {
            self.isGenerating = true
            self.lastUsage = nil
            self.currentTruncationInfo = nil
            self.localPhiPromptClampNotice = nil
            self.localHTMLFullFileApplyBlockedReason = nil
        }
        
        let userMessage = AIMessage(content: prompt, code: nil, isUser: true, timestamp: Date())
        DispatchQueue.main.async {
            self.messages.append(userMessage)
            self.trimMessagesIfNeeded()  // FIX: Trim old messages to prevent unbounded growth
        }

        let apiPrompt = BuildDiagnosticsRunner.augmentedPrompt(for: prompt)
        
        // Local Phi-3: slice + truncate off the main thread (large HTML + semantic truncation was freezing UI on follow-ups).
        if provider == .local {
            let phiMax = AIModel.phi3Local.maxFileContentTokens
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                let r: HTMLLocalContextSlicer.Result
                if HTMLLocalContextSlicer.isHTMLFileName(fileName) {
                    r = self.htmlPrepareForLocalTurn(fileName: fileName, fileContent: fileContent, prompt: prompt)
                } else {
                    r = HTMLLocalContextSlicer.Result(
                        contentForTruncation: fileContent,
                        contextBanner: nil,
                        usedRegionSlice: false,
                        intentLabel: "n/a"
                    )
                }
                let sliceInput = r.contentForTruncation
                let htmlBanner = r.contextBanner
                AIInferenceTrace.info("HTMLLocalContext sendRequestWithRole intent=\(r.intentLabel) regionSlice=\(r.usedRegionSlice) chars \(fileContent.count)→\(sliceInput.count)")
                let truncatedContent: String
                let truncationInfo: TruncationInfo
                if r.usedRegionSlice {
                    (truncatedContent, truncationInfo) = self.simpleTruncateForLocalRegionSlice(sliceInput, maxTokens: phiMax)
                } else {
                    (truncatedContent, truncationInfo) = self.truncateFileContentWithInfo(sliceInput, maxTokens: phiMax)
                }
                DispatchQueue.main.async {
                    self.currentTruncationInfo = truncationInfo
                }
                let fileExt = self.fileExtension(fileName)
                var htmlBannerLine = htmlBanner.map { "\($0)\n\n" } ?? ""
                if let ms = HTMLLocalContextSlicer.multiSurfaceWorkflowBanner(prompt) {
                    htmlBannerLine = ms + htmlBannerLine
                }
                let wasTruncated = truncatedContent != sliceInput
                let revolver = RevolverGamifiedTokens.promptInjection(
                    fileName: fileName,
                    userPrompt: prompt,
                    htmlIntentLabel: HTMLLocalContextSlicer.isHTMLFileName(fileName) ? r.intentLabel : nil,
                    localExcerptCharCount: HTMLLocalContextSlicer.isHTMLFileName(fileName) ? truncatedContent.count : nil
                )
                let context: String
                if HTMLLocalContextSlicer.prefersReadOnlyLocalPrompt(prompt) {
                    context = Self.buildLocalPhiReadOnlyContext(
                        fileName: fileName,
                        fileExt: fileExt,
                        htmlBannerLine: htmlBannerLine,
                        wasTruncated: wasTruncated,
                        truncatedContent: truncatedContent,
                        userPrompt: apiPrompt,
                        trailingRequestLabel: "Question",
                        designBiasPrefix: revolver
                    )
                } else {
                    context = Self.buildLocalPhiModifyContextWithRole(
                        fileName: fileName,
                        fileExt: fileExt,
                        htmlBannerLine: htmlBannerLine,
                        wasTruncated: wasTruncated,
                        truncatedContent: truncatedContent,
                        userPrompt: apiPrompt,
                        designBiasPrefix: revolver
                    )
                }
                AIInferenceTrace.info("sendRequestWithRole → local Phi-3 file=\(fileName) promptChars=\(context.count)")
                self.runLocalInference(
                    prompt: context,
                    fileName: fileName,
                    originalFileContent: fileContent,
                    truncatedContent: truncatedContent,
                    truncationInfo: truncationInfo,
                    startTime: startTime,
                    usedRegionSlice: r.usedRegionSlice,
                    excerptTruncated: wasTruncated,
                    completion: completion
                )
            }
            return
        }

        // Cloud path: truncation + workspace tree + multi-KB prompt strings must not run on the main thread (freezes follow-ups on large HTML).
        let maxTokens = 128_000
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "AIManager", code: -6, userInfo: [NSLocalizedDescriptionKey: "Assistant closed before the request could start."])))
                }
                return
            }
            let sliceInput = fileContent
            let htmlBanner: String? = nil
            let (truncatedContent, truncationInfo) = self.truncateFileContentWithInfo(sliceInput, maxTokens: maxTokens)
            DispatchQueue.main.async {
                self.currentTruncationInfo = truncationInfo
            }

            let fileExt = self.fileExtension(fileName)
            let htmlBannerLine = htmlBanner.map { "\($0)\n\n" } ?? ""
            let wasTruncated = truncatedContent != sliceInput
            let revolverCloud = RevolverGamifiedTokens.promptInjection(
                fileName: fileName,
                userPrompt: prompt,
                htmlIntentLabel: nil,
                localExcerptCharCount: nil
            )
            let context = """
            You are an expert coding assistant. MODIFY the existing \(fileExt) file to \(apiPrompt).

            CRITICAL INSTRUCTIONS:
            - You are MODIFYING existing code, NOT creating a new file or page
            - Keep ALL existing code that doesn't need to change
            - Only add, modify, or remove the specific parts requested
            - Maintain the existing file structure, imports, classes, functions, and overall architecture
            - Preserve all existing functionality unless explicitly asked to change it
            - Return the COMPLETE modified file, not just the changed parts

            \(Self.assistantManualEditGuideInstructions)

            \(revolverCloud)File: \(fileName)
            \(htmlBannerLine)\(wasTruncated ? "\n[Note: File was truncated to fit context limits.]\n" : "")

            Current code (MODIFY this, don't replace it):
            ```\(fileExt)
            \(truncatedContent)
            ```
            \(Self.relatedWorkspaceFilesAccessPrompt)

            Request: \(apiPrompt)
            """

            // Agentic tool loop: only vendors that speak OpenAI-style chat completions.
            let agenticProviders: Set<AIProvider> = [.mistral, .openAI, .huggingFace]
            if agenticProviders.contains(provider), let key = self.getAPIKey(provider: provider), !key.isEmpty {
                let tree = Self.buildWorkspaceFileTree()
                let codingAddendum = """

                ## Mode: AI Assistant (edit-primary)
                - Your main job is to **edit the primary file** listed below. Use workspace tools only when you must read or search **other** paths.
                - When you have enough context, respond with the **complete updated primary file** in a single fenced code block (unless the user asked for analysis only).
                - Avoid long plans with no code: either call tools, or deliver the file.

                ## Coding assistant mode
                You are editing the user's open file. Use workspace tools (search, read_file, list_directory) when you need other files.

                CRITICAL INSTRUCTIONS:
                - MODIFY existing code; keep unchanged parts intact.
                - Maintain structure, imports, and architecture unless the user asks otherwise.
                - Return the COMPLETE modified file in a fenced code block when you supply code.

                \(Self.assistantManualEditGuideInstructions)

                \(revolverCloud)
                ## Primary file: \(fileName)
                \(wasTruncated ? "\n[Note: File was truncated to fit context limits.]\n" : "")

                Current code (MODIFY this; do not discard arbitrarily):
                ```\(fileExt)
                \(truncatedContent)
                ```

                ## Workspace file tree
                ```
                \(tree)
                ```

                The user's next message is their request.
                """
                let useNativeTools = Self.supportsNativeOpenAITools(for: provider)
                self.runAgenticToolUseLoop(
                    provider: provider,
                    modelId: modelId,
                    systemContent: systemContent,
                    firstUserContent: apiPrompt,
                    publishToolStatusToManager: true,
                    onStreamUpdate: { _ in },
                    surface: .assistantEditPrimary,
                    useNativeToolDefinitions: useNativeTools,
                    completion: { [weak self] result in
                        guard let self = self else { return }
                        DispatchQueue.main.async {
                            self.agenticToolStatus = nil
                            switch result {
                            case .success(let outcome):
                                self.isGenerating = false
                                let raw = outcome.finalText
                                let responseText = Self.stripToolCallBlocks(raw)
                                guard !responseText.isEmpty else {
                                    let err = NSError(domain: "AIManager", code: -4, userInfo: [NSLocalizedDescriptionKey: "Empty response from API"])
                                    completion(.failure(err))
                                    return
                                }
                                let responseTime = Date().timeIntervalSince(startTime)
                                let logModel = self.aimodelForLogging(provider: provider, modelId: modelId)
                                let assembled = self.assembleAssistantMessage(
                                    responseText: responseText,
                                    fileName: fileName,
                                    baselineFullFile: fileContent
                                )
                                let tokensUsed = max(0, outcome.totalTokens)
                                let truncationInfoForLog = AIInteraction.TruncationInfo(
                                    wasTruncated: truncationInfo.wasTruncated,
                                    originalSize: truncationInfo.originalSize,
                                    truncatedSize: truncationInfo.truncatedSize,
                                    keptBoundaries: truncationInfo.keptBoundaries,
                                    keptCenterpoint: truncationInfo.keptCenterpoint,
                                    keptRecentContext: truncationInfo.keptRecentContext,
                                    keptDependencies: truncationInfo.keptDependencies,
                                    strategy: truncationInfo.strategy
                                )
                                ])
                                let interactionId = self.logger.logInteraction(
                                    model: logModel,
                                    fileName: fileName,
                                    prompt: prompt,
                                    fileContent: fileContent,
                                    truncatedContent: truncatedContent,
                                    truncationInfo: truncationInfoForLog,
                                    response: responseText,
                                    codeSuggestion: assembled.applySuggestion,
                                    tokensUsed: tokensUsed,
                                    responseTime: responseTime,
                                    error: nil,
                                    sessionId: self.currentSessionId,
                                )
                                self.lastInteractionId = interactionId
                                self.metrics.recordInteraction(model: logModel, success: true, responseTime: responseTime, tokensUsed: tokensUsed)
                                self.trimMessagesIfNeeded()  // FIX: Trim after adding response
                                let aiMessage = AIMessage(
                                    content: assembled.bubble,
                                    code: assembled.messageCode,
                                    isUser: false,
                                    timestamp: Date(),
                                    interactionId: interactionId
                                )
                                self.messages.append(aiMessage)
                                self.applyLastCodeSuggestion(
                                    assembled.applySuggestion,
                                    baselineFullFile: fileContent,
                                    associatedFileName: fileName
                                )
                                completion(.success(responseText))
                            case .failure(let agenticError):
                                // Agentic loop failed — fall through to non-agentic callAPIWithProvider
                                // instead of surfacing the error to the user (e.g. provider guard mismatch).
                                print("⚠️ Agentic loop failed, falling back to non-agentic API call: \(agenticError.localizedDescription)")
                                self.callAPIWithProvider(
                                    provider: provider,
                                    modelId: modelId,
                                    prompt: context,
                                    fileName: fileName,
                                    originalFileContent: fileContent,
                                    truncatedContent: truncatedContent,
                                    truncationInfo: truncationInfo,
                                    startTime: startTime,
                                    retryWithOpenRouterOnAuthFailure: false,
                                    mutateAssistantState: true,
                                    completion: completion
                                )
                            }
                        }
                    }
                )
                return
            }

            self.callAPIWithProvider(
                provider: provider,
                modelId: modelId,
                prompt: context,
                fileName: fileName,
                originalFileContent: fileContent,
                truncatedContent: truncatedContent,
                truncationInfo: truncationInfo,
                startTime: startTime,
                retryWithOpenRouterOnAuthFailure: false,
                mutateAssistantState: true,
                completion: completion
            )
        }
    }
    
    // Estimate tokens (rough: 1 token ≈ 4 characters)
    private func estimateTokens(_ text: String) -> Int {
        return text.count / 4
    }
    
    // Enhanced truncation with semantic awareness
    // Based on centerpoint preservation, boundary integrity, and guest-host relationship principles
    private func truncateFileContent(_ content: String, maxTokens: Int = 200000) -> String {
        let (truncated, _) = truncateFileContentWithInfo(content, maxTokens: maxTokens)
        return truncated
    }
    
    private func truncateFileContentWithInfo(_ content: String, maxTokens: Int = 200000) -> (String, TruncationInfo) {
        let estimatedTokens = estimateTokens(content)
        let originalSize = content.count
        
        if estimatedTokens <= maxTokens {
            let info = TruncationInfo(
                wasTruncated: false,
                originalSize: originalSize,
                truncatedSize: originalSize,
                keptBoundaries: true,
                keptCenterpoint: true,
                keptRecentContext: true,
                keptDependencies: true,
                strategy: "none"
            )
            return (content, info)
        }
        
        let maxChars = maxTokens * 4
        if content.count <= maxChars {
            let info = TruncationInfo(
                wasTruncated: false,
                originalSize: originalSize,
                truncatedSize: originalSize,
                keptBoundaries: true,
                keptCenterpoint: true,
                keptRecentContext: true,
                keptDependencies: true,
                strategy: "none"
            )
            return (content, info)
        }
        
        // Extract semantic components
        let boundaries = extractBoundaries(content) // 10% - imports, exports, class definitions
        let centerpoint = extractCenterpoint(content) // 20% - core elements
        let recentContext = extractRecentContext(content) // 20% - last portion
        let dependencies = extractCriticalDependencies(content) // 10% - critical dependencies
        
        // Calculate what we're keeping
        let keptContent = boundaries + centerpoint + dependencies + recentContext
        let truncatedCount = content.count - keptContent.count
        
        // If we still exceed limits, prioritize boundaries and recent context
        if estimateTokens(keptContent) > maxTokens {
            // Prioritize: boundaries > recent context > centerpoint > dependencies
            let priorityContent = boundaries + recentContext
            if estimateTokens(priorityContent) <= maxTokens {
                let remaining = maxChars - priorityContent.count
                let centerpointTruncated = String(centerpoint.prefix(remaining / 2))
                let dependenciesTruncated = String(dependencies.prefix(remaining / 2))
                let finalContent = boundaries + centerpointTruncated + dependenciesTruncated + recentContext
                let finalTruncated = content.count - finalContent.count
                let result = "\(boundaries)\n\n\(centerpointTruncated)\n\n[... \(finalTruncated) characters truncated - showing boundaries, core structure, and recent changes ...]\n\n\(dependenciesTruncated)\n\n\(recentContext)"
                let info = TruncationInfo(
                    wasTruncated: true,
                    originalSize: originalSize,
                    truncatedSize: result.count,
                    keptBoundaries: true,
                    keptCenterpoint: !centerpointTruncated.isEmpty,
                    keptRecentContext: true,
                    keptDependencies: !dependenciesTruncated.isEmpty,
                    strategy: "priority"
                )
                return (result, info)
            } else {
                // Last resort: just boundaries and recent context
                let finalTruncated = content.count - priorityContent.count
                let result = "\(boundaries)\n\n[... \(finalTruncated) characters truncated - showing boundaries and recent changes ...]\n\n\(recentContext)"
                let info = TruncationInfo(
                    wasTruncated: true,
                    originalSize: originalSize,
                    truncatedSize: result.count,
                    keptBoundaries: true,
                    keptCenterpoint: false,
                    keptRecentContext: true,
                    keptDependencies: false,
                    strategy: "minimal"
                )
                return (result, info)
            }
        }
        
        // Ideal case: all components fit
        let result = "\(boundaries)\n\n\(centerpoint)\n\n[... \(truncatedCount) characters truncated - showing core structure, boundaries, and recent changes ...]\n\n\(dependencies)\n\n\(recentContext)"
        let info = TruncationInfo(
            wasTruncated: true,
            originalSize: originalSize,
            truncatedSize: result.count,
            keptBoundaries: true,
            keptCenterpoint: true,
            keptRecentContext: true,
            keptDependencies: true,
            strategy: "full"
        )
        return (result, info)
    }
    
    // Extract boundaries: imports, exports, module headers, class/struct definitions
    private func extractBoundaries(_ content: String) -> String {
        let lines = content.components(separatedBy: .newlines)
        var boundaries: [String] = []
        var inBoundary = false
        
        // Get first 15% of lines (typically contains imports and class definitions)
        let boundaryLines = Int(Double(lines.count) * 0.15)
        
        for (_, line) in lines.prefix(boundaryLines).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            // Capture imports, exports, module declarations
            if trimmed.hasPrefix("import ") ||
               trimmed.hasPrefix("export ") ||
               trimmed.hasPrefix("module ") ||
               trimmed.hasPrefix("package ") ||
               trimmed.hasPrefix("using ") {
                boundaries.append(line)
                inBoundary = true
            }
            // Capture class/struct/enum/interface definitions
            else if trimmed.hasPrefix("class ") ||
                    trimmed.hasPrefix("struct ") ||
                    trimmed.hasPrefix("enum ") ||
                    trimmed.hasPrefix("interface ") ||
                    trimmed.hasPrefix("protocol ") ||
                    trimmed.hasPrefix("extension ") {
                boundaries.append(line)
                inBoundary = true
            }
            // Capture namespace/module declarations
            else if trimmed.hasPrefix("namespace ") ||
                    trimmed.hasPrefix("@") {
                boundaries.append(line)
                inBoundary = true
            }
            // Keep related lines (opening braces, comments before definitions)
            else if inBoundary && (trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed == "{" || trimmed.isEmpty) {
                boundaries.append(line)
            } else {
                inBoundary = false
            }
        }
        
        return boundaries.joined(separator: "\n")
    }
    
    // Extract centerpoint: core elements (function signatures, main logic, entry points)
    private func extractCenterpoint(_ content: String) -> String {
        let lines = content.components(separatedBy: .newlines)
        var centerpoint: [String] = []
        
        // Get middle 20% of lines (core logic area)
        let totalLines = lines.count
        let startLine = Int(Double(totalLines) * 0.4)
        let endLine = Int(Double(totalLines) * 0.6)
        
        for (index, line) in lines.enumerated() {
            if index >= startLine && index < endLine {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                
                // Capture function/method definitions
                if trimmed.contains("func ") ||
                   trimmed.contains("function ") ||
                   trimmed.contains("def ") ||
                   trimmed.contains("public ") ||
                   trimmed.contains("private ") ||
                   trimmed.contains("static ") {
                    centerpoint.append(line)
                }
                // Capture main logic patterns
                else if trimmed.contains("if ") ||
                        trimmed.contains("switch ") ||
                        trimmed.contains("for ") ||
                        trimmed.contains("while ") ||
                        trimmed.contains("return ") {
                    centerpoint.append(line)
                }
            }
        }
        
        // If centerpoint is too small, include more context
        if centerpoint.count < 10 {
            centerpoint = Array(lines[startLine..<min(endLine, startLine + 50)])
        }
        
        return centerpoint.joined(separator: "\n")
    }
    
    // Extract recent context: last 20% of file (most relevant for current work)
    private func extractRecentContext(_ content: String) -> String {
        let lines = content.components(separatedBy: .newlines)
        let totalLines = lines.count
        let startLine = Int(Double(totalLines) * 0.8)
        
        if startLine >= totalLines {
            return ""
        }
        
        return lines[startLine..<totalLines].joined(separator: "\n")
    }
    
    // Extract critical dependencies: functions/classes that are called/imported
    private func extractCriticalDependencies(_ content: String) -> String {
        let lines = content.components(separatedBy: .newlines)
        var dependencies: [String] = []
        
        // Look for dependency patterns throughout the file
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            // Capture dependency declarations
            if trimmed.contains("require(") ||
               trimmed.contains("import ") ||
               trimmed.contains("from ") ||
               trimmed.contains("include ") ||
               trimmed.contains("using ") {
                dependencies.append(line)
            }
            // Capture interface/contract definitions
            else if trimmed.contains("interface ") ||
                    trimmed.contains("protocol ") ||
                    trimmed.contains("abstract ") {
                dependencies.append(line)
            }
        }
        
        // Limit to avoid too much content
        if dependencies.count > 20 {
            dependencies = Array(dependencies.prefix(20))
        }
        
        return dependencies.joined(separator: "\n")
    }

    /// HTML slice + sticky state for on-device turns (call from a background queue for large files).
    private func htmlPrepareForLocalTurn(fileName: String, fileContent: String, prompt: String) -> HTMLLocalContextSlicer.Result {
        htmlStickyLock.lock()
        let sticky = htmlLocalSticky
        htmlStickyLock.unlock()
        var r = HTMLLocalContextSlicer.prepare(fileName: fileName, fileContent: fileContent, userPrompt: prompt)
        let shortFollowUp = prompt.count <= Self.htmlStickyMaxPromptChars
        /// Layout/DOM questions may yield `fallback` (e.g. no `<body>`); without this we would still reuse a prior CSS slice.
        let skipStickyForGovernance = HTMLLocalContextSlicer.needsDomOrLayoutContext(prompt)
            && !HTMLLocalContextSlicer.likelyModificationRequest(prompt)
        if (r.intentLabel == "full" || r.intentLabel == "fallback"),
           shortFollowUp,
           let s = sticky,
           s.fileName == fileName,
           s.fileCharCount == fileContent.count {
            if skipStickyForGovernance {
                AIInferenceTrace.info("HTMLLocalContext sticky skipped — layout/DOM governance (would have reused \(s.intentLabel))")
            } else {
                r = HTMLLocalContextSlicer.resultReusingStickySlice(
                    stickySlice: s.slice,
                    stickyBanner: s.banner,
                    baseIntentLabel: s.intentLabel,
                    followUpNote: "[Follow-up: reusing the same on-device excerpt as your last request for this file — not the full document.]"
                )
                AIInferenceTrace.info("HTMLLocalContext sticky reuse baseIntent=\(s.intentLabel) promptChars=\(prompt.count)")
            }
        }
        if r.usedRegionSlice, !r.intentLabel.contains("+sticky") {
            htmlStickyLock.lock()
            htmlLocalSticky = HTMLLocalStickyState(
                fileName: fileName,
                fileCharCount: fileContent.count,
                intentLabel: r.intentLabel,
                slice: r.contentForTruncation,
                banner: r.contextBanner
            )
            htmlStickyLock.unlock()
        }
        return r
    }

    /// Cheap cap for already region-sliced HTML (skip semantic `truncateFileContentWithInfo` on huge CSS strings).
    private func simpleTruncateForLocalRegionSlice(_ content: String, maxTokens: Int) -> (String, TruncationInfo) {
        let maxChars = max(512, maxTokens * 4)
        let originalSize = content.count
        if originalSize <= maxChars {
            let info = TruncationInfo(
                wasTruncated: false,
                originalSize: originalSize,
                truncatedSize: originalSize,
                keptBoundaries: true,
                keptCenterpoint: true,
                keptRecentContext: true,
                keptDependencies: true,
                strategy: "none"
            )
            return (content, info)
        }
        let half = max(400, (maxChars - 120) / 2)
        let result = String(content.prefix(half))
            + "\n\n/* … on-device region cap (\(originalSize) chars → \(maxChars) budget) … */\n\n"
            + String(content.suffix(half))
        let info = TruncationInfo(
            wasTruncated: true,
            originalSize: originalSize,
            truncatedSize: result.count,
            keptBoundaries: true,
            keptCenterpoint: true,
            keptRecentContext: true,
            keptDependencies: false,
            strategy: "region-cap"
        )
        return (result, info)
    }

    // MARK: - Guided pipeline (silent Phi, no chat side effects)

    private static func buildGuidedPipelinePrompt(
        fileName: String,
        intentBanner: String,
        truncatedExcerpt: String,
        stepInstruction: String
    ) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let lang = ext.isEmpty ? "text" : ext
        return """
        Guided multi-step edit for file \(fileName). One excerpt below (not the full file).

        \(intentBanner)

        Context excerpt:
        ```\(lang)
        \(truncatedExcerpt)
        ```

        YOUR TASK FOR THIS STEP ONLY:
        \(stepInstruction)

        OUTPUT RULES (mandatory):
        - Return ONLY what this step produces. No preamble or explanation.
        - Do NOT output a full HTML document unless this step explicitly asks for inner body markup — then still NO <!DOCTYPE and NO <html> wrapper.
        - Wrap your output in one markdown fenced code block (html, css, or javascript).
        """
    }

    /// Phi-3 path without nested unstructured `Task` (nested tasks + MLX/Hub have triggered `unsafeForcedSync` warnings).
    private static func runSilentLocalPhiGenerate(prompt: String) async throws -> String {
        guard #available(iOS 18.0, *) else {
            throw NSError(domain: "AIManager", code: -5, userInfo: [NSLocalizedDescriptionKey: "On-device Phi-3 requires iOS 18 or later."])
        }
        let engine = MLXLocalEngine.shared
        if !engine.isReady {
            try await engine.loadModel { _ in }
        }
        return try await engine.generate(prompt: prompt, systemPrompt: nil, streamToken: nil)
    }

    /// Phi-3 generate only: no `isGenerating`, no chat messages, no interaction log.
    func performSilentLocalGenerate(prompt: String, completion: @escaping (Result<String, Error>) -> Void) {
        guard #available(iOS 18.0, *) else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "AIManager", code: -5, userInfo: [NSLocalizedDescriptionKey: "On-device Phi-3 requires iOS 18 or later."])))
            }
            return
        }

        Task.detached(priority: .userInitiated) {
            do {
                let out = try await Self.runSilentLocalPhiGenerate(prompt: prompt)
                await MainActor.run { completion(.success(out)) }
            } catch {
                await MainActor.run { completion(.failure(error)) }
            }
        }
    }

    /// Slice → truncate → fragment prompt → silent local generate. `strictRetry` tightens instructions on validation retry.
    /// Uses a Swift `Task` (not `DispatchQueue.global`) so callers can `await` without blocking a GCD worker;
    /// blocking + MLX `Task` caused deadlocks / `unsafeForcedSync` in the guided pipeline.
    func runGuidedPipelineModelStep(
        fileContent: String,
        fileName: String,
        intent: HTMLLocalContextSlicer.ForcedPipelineIntent,
        stepInstruction: String,
        strictRetry: Bool,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        Task(priority: .userInitiated) { [weak self] in
            guard let self else {
                await MainActor.run {
                    completion(.failure(NSError(domain: "AIManager", code: -6, userInfo: [NSLocalizedDescriptionKey: "Assistant unavailable"])))
                }
                return
            }
            let r = HTMLLocalContextSlicer.prepareForcedPipelineIntent(fileName: fileName, fileContent: fileContent, intent: intent)
            let sliceInput = r.contentForTruncation
            let phiMax = AIModel.phi3Local.maxFileContentTokens
            let truncated: String
            if r.usedRegionSlice {
                truncated = self.simpleTruncateForLocalRegionSlice(sliceInput, maxTokens: phiMax).0
            } else {
                truncated = self.truncateFileContentWithInfo(sliceInput, maxTokens: phiMax).0
            }
            var instruction = stepInstruction
            if strictRetry {
                instruction += "\n\nSTRICT RETRY: Previous output failed validation. Output ONLY the artifact inside one fence. No <!DOCTYPE, no <html> wrapper for fragments.\n"
            }
            let banner = r.contextBanner ?? ""
            let prompt = Self.buildGuidedPipelinePrompt(
                fileName: fileName,
                intentBanner: banner,
                truncatedExcerpt: truncated,
                stepInstruction: instruction
            )
            do {
                let out = try await Self.runSilentLocalPhiGenerate(prompt: prompt)
                await MainActor.run { completion(.success(out)) }
            } catch {
                await MainActor.run { completion(.failure(error)) }
            }
        }
    }

    /// Phase A: On-device inference via MLX (Phi-3). Requires iOS 18+ and MLX package.
    /// Uses a plain `Task` with `await` only — no `Task.detached` + semaphore wait on a GCD queue,
    /// which can deadlock with MLX/Hub (`unsafeForcedSync`) and stall after `generate start`.
    private func runLocalInference(
        prompt: String,
        fileName: String,
        originalFileContent: String,
        truncatedContent: String,
        truncationInfo: TruncationInfo,
        startTime: Date,
        usedRegionSlice: Bool = false,
        excerptTruncated: Bool = false,
        maxNewTokens: Int? = nil,
        logPrompt: String? = nil,
        suppressInteractionLog: Bool = false,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard #available(iOS 18.0, *) else {
            DispatchQueue.main.async {
                self.isGenerating = false
                completion(.failure(NSError(domain: "AIManager", code: -5, userInfo: [NSLocalizedDescriptionKey: "On-device Phi-3 requires iOS 18 or later."])))
            }
            return
        }
        DispatchQueue.main.async {
            self.streamingContent = ""
            self.streamingCode = nil
        }
        AIInferenceTrace.info("[AIManager.runLocalInference] 🚀 Task started: file=\(fileName) promptChars=\(prompt.count)")
        print("[AIManager.runLocalInference] 🚀 Task started: file=\(fileName) promptChars=\(prompt.count) iOS18Available=\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 18)")

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else {
                AIInferenceTrace.error("[AIManager.runLocalInference] ❌ Self released")
                print("[AIManager.runLocalInference] ❌ Self released")
                return
            }

            let engine = MLXLocalEngine.shared
            AIInferenceTrace.info("[AIManager.runLocalInference] 📌 Engine state: isReady=\(engine.isReady) isLoading=\(engine.isLoading)")
            print("[AIManager.runLocalInference] 📌 Engine state: isReady=\(engine.isReady) isLoading=\(engine.isLoading)")

            if !engine.isReady {
                AIInferenceTrace.info("[AIManager.runLocalInference] 📦 Model not ready, attempting load...")
                print("[AIManager.runLocalInference] 📦 Model not ready, attempting load...")
                do {
                    try await engine.loadModel { frac in
                        Task { @MainActor in
                            self.localModelDownloadProgress = frac
                            print("[AIManager.runLocalInference] 📥 Download progress: \(String(format: "%.1f", frac * 100))%")
                        }
                    }
                    UserDefaults.standard.set(true, forKey: "phi3ModelDownloadedOnce")
                    await MainActor.run {
                        self.localModelDownloadProgress = nil
                        self.localModelDownloadStatus = nil
                    }
                    AIInferenceTrace.info("[AIManager.runLocalInference] ✅ Model loaded successfully")
                    print("[AIManager.runLocalInference] ✅ Model loaded successfully")
                } catch {
                    AIInferenceTrace.error("[AIManager.runLocalInference] ❌ Load failed: \(error)")
                    print("[AIManager.runLocalInference] ❌ Load failed: \(error)")
                    print("[AIManager.runLocalInference] ❌ Error description: \(error.localizedDescription)")
                    await MainActor.run {
                        self.isGenerating = false
                        if self.lastRequestContext != .standalone {
                            let msg = AIMessage(content: "Phi-3 load failed: \(error.localizedDescription). Switch to a cloud model or retry on Wi‑Fi.", code: nil, isUser: false, timestamp: Date())
                            self.messages.append(msg)
                        }
                        completion(.failure(error))
                    }
                    return
                }
                AIInferenceTrace.info("[AIManager.runLocalInference] ✅ Ready to generate: isReady=\(engine.isReady)")
                print("[AIManager.runLocalInference] ✅ Ready to generate: isReady=\(engine.isReady)")
            }

            AIInferenceTrace.info("[AIManager.runLocalInference] 🎯 Calling generate with promptChars=\(prompt.count)")
            print("[AIManager.runLocalInference] 🎯 Calling generate with promptChars=\(prompt.count)")
            if prompt.count > MLXLocalEngine.maxUserPromptCharacterBudget {
                let notice = """
                On-device Phi-3 only receives about the first \(MLXLocalEngine.clampHeadCharacterBudget) characters and the last portion of this prompt (total user payload capped at \(MLXLocalEngine.maxUserPromptCharacterBudget) characters). The middle is omitted.

                For whole-file or multi-part edits, use **Guided HTML pipeline** (⋯ menu) or switch to a **cloud model** in AI Providers.
                """
                await MainActor.run {
                    self.localPhiPromptClampNotice = notice
                    if self.lastRequestContext != .standalone {
                        self.messages.append(AIMessage(
                            content: "ℹ️ **On-device:** Prompt is large—Phi-3 sees only the **start** and **end** of this message (see alert). For reliable full-file or multi-part edits, use **Guided HTML pipeline** or a **cloud** model.",
                            code: nil,
                            isUser: false,
                            timestamp: Date()
                        ))
                    }
                }
            }
            let generateOutcome: Result<String, Error>
            do {
                AIInferenceTrace.info("[AIManager.runLocalInference] ⏳ Waiting for generation...")
                print("[AIManager.runLocalInference] ⏳ Waiting for generation...")
                let text = try await engine.generate(prompt: prompt, systemPrompt: nil, maxNewTokens: maxNewTokens) { [weak self] chunk in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.streamingContent += chunk
                        let (_, code) = self.extractCodeFromResponse(self.streamingContent)
                        self.streamingCode = (code != nil && !code!.isEmpty) ? code : nil
                    }
                }
                AIInferenceTrace.info("[AIManager.runLocalInference] ✅ Generation succeeded: \(text.count) chars")
                print("[AIManager.runLocalInference] ✅ Generation succeeded: \(text.count) chars")
                generateOutcome = .success(text)
            } catch {
                AIInferenceTrace.error("[AIManager.runLocalInference] ❌ Generation failed: \(error)")
                print("[AIManager.runLocalInference] ❌ Generation failed: \(error)")
                generateOutcome = .failure(error)
            }

            let responseTime = Date().timeIntervalSince(startTime)

            await MainActor.run {
                let responseText: String
                switch generateOutcome {
                case .failure(let err):
                    AIInferenceTrace.error("[AIManager.runLocalInference] ❌ Generate error: \(err.localizedDescription)")
                    print("[AIManager.runLocalInference] ❌ Generate error: \(err.localizedDescription) time=\(String(format: "%.2f", responseTime))s")
                    self.isGenerating = false
                    self.streamingContent = ""
                    self.streamingCode = nil
                    if self.lastRequestContext != .standalone {
                        self.messages.append(AIMessage(content: "Phi-3 error: \(err.localizedDescription)", code: nil, isUser: false, timestamp: Date()))
                    }
                    completion(.failure(err))
                    return
                case .success(let text):
                    responseText = text
                    AIInferenceTrace.info("[AIManager.runLocalInference] ✅ Success: \(text.count) chars in \(String(format: "%.2f", responseTime))s")
                    print("[AIManager.runLocalInference] ✅ Success: \(text.count) chars in \(String(format: "%.2f", responseTime))s")
                }

                let assembled = self.assembleAssistantMessage(
                    responseText: responseText,
                    fileName: fileName,
                    baselineFullFile: originalFileContent
                )
                let truncationInfoForLog = AIInteraction.TruncationInfo(
                    wasTruncated: truncationInfo.wasTruncated,
                    originalSize: truncationInfo.originalSize,
                    truncatedSize: truncationInfo.truncatedSize,
                    keptBoundaries: truncationInfo.keptBoundaries,
                    keptCenterpoint: truncationInfo.keptCenterpoint,
                    keptRecentContext: truncationInfo.keptRecentContext,
                    keptDependencies: truncationInfo.keptDependencies,
                    strategy: truncationInfo.strategy
                )
                let promptForLog = logPrompt ?? prompt
                let mlxClampedForTrace = prompt.count > MLXLocalEngine.maxUserPromptCharacterBudget
                var loggedInteractionId: String?
                if !suppressInteractionLog {
                        truncationInfo: truncationInfoForLog,
                        usedRegionSlice: usedRegionSlice,
                        excerptTruncated: excerptTruncated,
                        mlxUserPromptClamped: mlxClampedForTrace,
                        generateOutcome: "ok"
                    )
                    let interactionId = self.logger.logInteraction(
                        model: .phi3Local,
                        fileName: fileName,
                        prompt: promptForLog,
                        fileContent: originalFileContent,
                        truncatedContent: truncatedContent,
                        truncationInfo: truncationInfoForLog,
                        response: responseText,
                        codeSuggestion: assembled.applySuggestion,
                        tokensUsed: 0,
                        responseTime: responseTime,
                        error: nil,
                        sessionId: self.currentSessionId,
                    )
                    self.lastInteractionId = interactionId
                    loggedInteractionId = interactionId
                }
                self.metrics.recordInteraction(model: .phi3Local, success: true, responseTime: responseTime, tokensUsed: 0)
                self.lastUsage = nil
                if self.lastRequestContext != .standalone {
                    let aiMessage = AIMessage(
                        content: assembled.bubble,
                        code: assembled.messageCode,
                        isUser: false,
                        timestamp: Date(),
                        interactionId: loggedInteractionId
                    )
                    self.messages.append(aiMessage)
                    let blockDecision = Self.localPhiWholeFileApplyPolicy(
                        fileName: fileName,
                        originalFileContent: originalFileContent,
                        usedRegionSlice: usedRegionSlice,
                        excerptTruncated: excerptTruncated,
                        mlxUserPromptClamped: mlxClampedForTrace
                    )
                    if let code = blockDecision.code {
                        AIInferenceTrace.info("local apply blocked code=\(code)")
                    }

                    // Surgical splice-back: if Phi operated on an extracted block,
                    // weave its output back into the full file before offering Apply.
                    var finalSuggestion = blockDecision.code == nil ? assembled.applySuggestion : nil
                    if let extraction = self.pendingSurgicalExtraction,
                       let phiSliceOutput = finalSuggestion,
                       !HTMLLocalContextSlicer.isHTMLFileName(fileName) {
                        let spliced = SurgicalBlockExtractor.splice(
                            original: originalFileContent,
                            extraction: extraction,
                            modifiedSlice: phiSliceOutput
                        )
                        AIInferenceTrace.info("surgical splice applied lines \(extraction.startLine)–\(extraction.endLine)")
                        finalSuggestion = spliced
                    }
                    self.pendingSurgicalExtraction = nil
                    self.pendingSurgicalOriginalContent = nil

                    self.applyLastCodeSuggestion(
                        finalSuggestion,
                        baselineFullFile: originalFileContent,
                        localHTMLFullFileApplyBlockedReason: blockDecision.message,
                        associatedFileName: fileName
                    )
                }
                self.streamingContent = ""
                self.streamingCode = nil
                self.localModelDownloadProgress = nil
                self.localModelDownloadStatus = nil
                self.isGenerating = false
                AIInferenceTrace.info("runLocalInference success responseChars=\(responseText.count) time=\(String(format: "%.2f", responseTime))s")
                completion(.success(responseText))
            }
        }
    }

    /// Local Phi safety gate: if context is incomplete or file is large, never whole-file apply.
    private static func localPhiWholeFileApplyPolicy(
        fileName: String,
        originalFileContent: String,
        usedRegionSlice: Bool,
        excerptTruncated: Bool,
        mlxUserPromptClamped: Bool
    ) -> (code: String?, message: String?) {
        let lineCount = max(1, originalFileContent.split(separator: "\n", omittingEmptySubsequences: false).count)
        let overLineCap = lineCount > 500

        if HTMLLocalContextSlicer.isHTMLFileName(fileName) {
            if overLineCap {
                return (
                    code: "line_cap_exceeded",
                    message: "This file has \(lineCount) lines (>500) on on-device Phi-3. Whole-file Apply is turned off for safety. Use Guided HTML pipeline or the manual insertion sections below."
                )
            }
            if usedRegionSlice {
                return (
                    code: "region_slice_only",
                    message: "Only part of this HTML file was sent to the model (e.g. CSS/body/script). Whole-file Apply is turned off. Use Guided HTML pipeline or manual insertion sections."
                )
            }
            if excerptTruncated {
                return (
                    code: "excerpt_truncated",
                    message: "This HTML was truncated for on-device context, so Phi-3 did not see the whole document. Whole-file Apply is turned off. Use Guided HTML pipeline or manual insertion sections."
                )
            }
            if mlxUserPromptClamped {
                return (
                    code: "prompt_clamped",
                    message: "On-device prompt clamping occurred (middle omitted). Whole-file Apply is turned off. Use Guided HTML pipeline or manual insertion sections."
                )
            }
            return (nil, nil)
        }

        if overLineCap {
            return (
                code: "line_cap_exceeded",
                message: "This file has \(lineCount) lines (>500) on on-device Phi-3. Auto-apply is turned off for safety. Use the manual patch block below."
            )
        }
        if excerptTruncated || mlxUserPromptClamped {
            return (
                code: excerptTruncated ? "excerpt_truncated" : "prompt_clamped",
                message: "Context was incomplete for safe on-device whole-file edits. Auto-apply is turned off. Use the manual patch block below."
            )
        }
        return (nil, nil)
    }

    private func callAPI(
        prompt: String,
        model: AIModel,
        fileName: String,
        originalFileContent: String,
        truncatedContent: String,
        truncationInfo: TruncationInfo,
        startTime: Date,
        retryCount: Int = 0,
        recordInMemory: Bool = true,
        logPrompt: String? = nil,
        suppressInteractionLog: Bool = false,
        usedRegionSlice: Bool = false,
        excerptTruncated: Bool = false,
        maxNewTokens: Int? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        // AI Studio / standalone: route On-Device (Phi-3) to local inference
        if model.provider == .local {
            AIInferenceTrace.info("callAPI → local Phi-3 file=\(fileName) promptChars=\(prompt.count)")
            runLocalInference(
                prompt: prompt,
                fileName: fileName,
                originalFileContent: originalFileContent,
                truncatedContent: truncatedContent,
                truncationInfo: truncationInfo,
                startTime: startTime,
                usedRegionSlice: usedRegionSlice,
                excerptTruncated: excerptTruncated,
                maxNewTokens: maxNewTokens,
                logPrompt: logPrompt,
                suppressInteractionLog: suppressInteractionLog,
                completion: completion
            )
            return
        }
        // Use provider-specific API gateway
        guard let url = model.apiEndpoint.flatMap({ URL(string: $0) }) else {
            DispatchQueue.main.async {
                self.isGenerating = false
                completion(.failure(NSError(domain: "AIManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid API endpoint"])))
            }
            return
        }
        
        var request = URLRequest(url: url)
        Self.configureAIHTTPRequest(&request)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Add API key if available
        if let apiKey = getAPIKey(for: model) {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        // Use the model id directly (vendor-specific).
            let modelId = model.modelName
        
        let policy = model.requestPolicy
        var messages: [[String: String]] = []
        if let policyMessage = policySystemMessage(for: policy) {
            messages.append(["role": "system", "content": policyMessage])
        }
        messages.append(["role": "user", "content": prompt])

        let body: [String: Any] = [
            "model": modelId,
            "messages": messages,
            "temperature": 0.7
        ]
        
        guard JSONSerialization.isValidJSONObject(body),
              let bodyData = try? JSONSerialization.data(withJSONObject: body, options: []) else {
            DispatchQueue.main.async {
                self.isGenerating = false
                completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Request body is not JSON-serializable."])))
            }
            return
        }
        request.httpBody = bodyData
        
        // Local usage counter (filled when API returns usage info)
        var totalTokensLocal = 0
        
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            self.currentTask = nil
            
            // Handle HTTP response errors
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 429 {
                    // Retry with exponential backoff (max 3 retries)
                    if retryCount < 3 {
                        let delay = pow(2.0, Double(retryCount)) // 1s, 2s, 4s
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            self.callAPI(
                                prompt: prompt,
                                model: model,
                                fileName: fileName,
                                originalFileContent: originalFileContent,
                                truncatedContent: truncatedContent,
                                truncationInfo: truncationInfo,
                                startTime: startTime,
                                retryCount: retryCount + 1,
                                recordInMemory: recordInMemory,
                                logPrompt: logPrompt,
                                suppressInteractionLog: suppressInteractionLog,
                                usedRegionSlice: usedRegionSlice,
                                excerptTruncated: excerptTruncated,
                                maxNewTokens: maxNewTokens,
                                completion: completion
                            )
                        }
                        return
                    } else {
                        let retryAfter = httpResponse.value(forHTTPHeaderField: "Retry-After") ?? "unknown"
                        DispatchQueue.main.async {
                            self.isGenerating = false
                            completion(.failure(NSError(
                                domain: "AIManager",
                                code: 429,
                                userInfo: [NSLocalizedDescriptionKey: "Rate limit exceeded. Retry after: \(retryAfter) seconds"]
                            )))
                        }
                        return
                    }
                }
                
                if httpResponse.statusCode == 401 {
                    let responseTime = Date().timeIntervalSince(startTime)
                    let errorMsg = "Invalid API key. Please configure your API key in settings."
                    
                    // Log failed interaction
                    let truncationInfoForLog = AIInteraction.TruncationInfo(
                        wasTruncated: truncationInfo.wasTruncated,
                        originalSize: truncationInfo.originalSize,
                        truncatedSize: truncationInfo.truncatedSize,
                        keptBoundaries: truncationInfo.keptBoundaries,
                        keptCenterpoint: truncationInfo.keptCenterpoint,
                        keptRecentContext: truncationInfo.keptRecentContext,
                        keptDependencies: truncationInfo.keptDependencies,
                        strategy: truncationInfo.strategy
                    )
                    
                    if !suppressInteractionLog {
                            model: model,
                            policy: model.requestPolicy,
                            truncationInfo: truncationInfoForLog,
                            usedRegionSlice: usedRegionSlice,
                            excerptTruncated: excerptTruncated,
                            httpOutcome: "error_401",
                            httpDetail: errorMsg
                        )
                        _ = self.logger.logInteraction(
                            model: model,
                            fileName: fileName,
                            prompt: logPrompt ?? prompt,
                            fileContent: originalFileContent,
                            truncatedContent: truncatedContent,
                            truncationInfo: truncationInfoForLog,
                            response: "",
                            codeSuggestion: nil,
                            tokensUsed: 0,
                            responseTime: responseTime,
                            error: errorMsg,
                            sessionId: self.currentSessionId,
                        )
                    }
                    
                    // Record failed metric
                    self.metrics.recordInteraction(
                        model: model,
                        success: false,
                        responseTime: responseTime,
                        tokensUsed: 0
                    )
                    
                    DispatchQueue.main.async {
                        self.isGenerating = false
                        completion(.failure(NSError(
                            domain: "AIManager",
                            code: 401,
                            userInfo: [NSLocalizedDescriptionKey: errorMsg]
                        )))
                    }
                    return
                }
            }
            
            DispatchQueue.main.async {
                self.isGenerating = false
            }
            
            if let error = error {
                let responseTime = Date().timeIntervalSince(startTime)
                let errorMsg = error.localizedDescription
                
                // Log failed interaction
                let truncationInfoForLog = AIInteraction.TruncationInfo(
                    wasTruncated: truncationInfo.wasTruncated,
                    originalSize: truncationInfo.originalSize,
                    truncatedSize: truncationInfo.truncatedSize,
                    keptBoundaries: truncationInfo.keptBoundaries,
                    keptCenterpoint: truncationInfo.keptCenterpoint,
                    keptRecentContext: truncationInfo.keptRecentContext,
                    keptDependencies: truncationInfo.keptDependencies,
                    strategy: truncationInfo.strategy
                )
                
                if !suppressInteractionLog {
                        model: model,
                        policy: model.requestPolicy,
                        truncationInfo: truncationInfoForLog,
                        usedRegionSlice: usedRegionSlice,
                        excerptTruncated: excerptTruncated,
                        httpOutcome: "error_network",
                        httpDetail: errorMsg
                    )
                    _ = self.logger.logInteraction(
                        model: model,
                        fileName: fileName,
                        prompt: logPrompt ?? prompt,
                        fileContent: originalFileContent,
                        truncatedContent: truncatedContent,
                        truncationInfo: truncationInfoForLog,
                        response: "",
                        codeSuggestion: nil,
                        tokensUsed: 0,
                        responseTime: responseTime,
                        error: errorMsg,
                        sessionId: self.currentSessionId,
                    )
                }
                
                // Record failed metric
                self.metrics.recordInteraction(
                    model: model,
                    success: false,
                    responseTime: responseTime,
                    tokensUsed: 0
                )
                
                DispatchQueue.main.async {
                    completion(.failure(Self.mapAIURLSessionErrorForDisplay(error)))
                }
                return
            }
            
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Invalid API response"])))
                }
                return
            }
            
            // Extract response from OpenAI-style chat completions format
            var responseText = ""
            if let choices = json["choices"] as? [[String: Any]],
               let firstChoice = choices.first,
               let message = firstChoice["message"] as? [String: Any],
               let content = message["content"] as? String {
                responseText = content
            } else if let error = json["error"] as? [String: Any],
                      let errorMessage = error["message"] as? String {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "AIManager", code: -3, userInfo: [NSLocalizedDescriptionKey: errorMessage])))
                }
                return
            }
            
            // Extract usage information
            if let usage = json["usage"] as? [String: Any] {
                let promptTokens = usage["prompt_tokens"] as? Int ?? 0
                let completionTokens = usage["completion_tokens"] as? Int ?? 0
                let totalTokens = usage["total_tokens"] as? Int ?? 0
                
                // Propagate to local counter used for logging
                totalTokensLocal = totalTokens
                
                // Calculate cost (rough estimate: $0.0001 per 1K tokens for free models)
                let estimatedCost = Double(totalTokens) / 1000.0 * 0.0001
                
                DispatchQueue.main.async {
                    self.lastUsage = APIUsage(
                        promptTokens: promptTokens,
                        completionTokens: completionTokens,
                        totalTokens: totalTokens,
                        cost: estimatedCost
                    )
                    
                    // Update session tracking
                    self.sessionTokenCount += totalTokens
                    self.sessionCost += estimatedCost
                }
            }
            
            // Extract rate limit information from headers
            if let httpResponse = response as? HTTPURLResponse {
                if let remaining = httpResponse.value(forHTTPHeaderField: "x-ratelimit-remaining"),
                   let remainingInt = Int(remaining) {
                    DispatchQueue.main.async {
                        self.rateLimitRemaining = remainingInt
                    }
                }
                if let limit = httpResponse.value(forHTTPHeaderField: "x-ratelimit-limit"),
                   let limitInt = Int(limit) {
                    DispatchQueue.main.async {
                        self.rateLimitTotal = limitInt
                    }
                }
                if let reset = httpResponse.value(forHTTPHeaderField: "x-ratelimit-reset"),
                   let resetTime = TimeInterval(reset) {
                    DispatchQueue.main.async {
                        self.rateLimitResetTime = Date(timeIntervalSince1970: resetTime)
                    }
                }
            }
            
            // Validate response
            guard !responseText.isEmpty else {
                DispatchQueue.main.async {
                    self.isGenerating = false
                    completion(.failure(NSError(domain: "AIManager", code: -4, userInfo: [NSLocalizedDescriptionKey: "Empty response from API"])))
                }
                return
            }
            
            let assembled = self.assembleAssistantMessage(
                responseText: responseText,
                fileName: fileName,
                baselineFullFile: originalFileContent
            )
            
            // Log the successful interaction (background thread)
            let responseTime = Date().timeIntervalSince(startTime)
            let truncationInfoForLog = AIInteraction.TruncationInfo(
                wasTruncated: truncationInfo.wasTruncated,
                originalSize: truncationInfo.originalSize,
                truncatedSize: truncationInfo.truncatedSize,
                keptBoundaries: truncationInfo.keptBoundaries,
                keptCenterpoint: truncationInfo.keptCenterpoint,
                keptRecentContext: truncationInfo.keptRecentContext,
                keptDependencies: truncationInfo.keptDependencies,
                strategy: truncationInfo.strategy
            )
            
            let interactionId: String?
            if suppressInteractionLog {
                interactionId = nil
            } else {
                    model: model,
                    policy: policy,
                    truncationInfo: truncationInfoForLog,
                    usedRegionSlice: usedRegionSlice,
                    excerptTruncated: excerptTruncated,
                    httpOutcome: "ok"
                )
                interactionId = self.logger.logInteraction(
                    model: model,
                    fileName: fileName,
                    prompt: logPrompt ?? prompt,
                    fileContent: originalFileContent,
                    truncatedContent: truncatedContent,
                    truncationInfo: truncationInfoForLog,
                    response: responseText,
                    codeSuggestion: assembled.applySuggestion,
                    tokensUsed: totalTokensLocal,
                    responseTime: responseTime,
                    error: nil,
                    sessionId: self.currentSessionId,
                )
            }
            
            DispatchQueue.main.async {
                if let interactionId {
                    print("[AIManager] Logged interaction id: \(interactionId) for model: \(model.rawValue)")
                    self.lastInteractionId = interactionId
                }
                
                if recordInMemory {
                    let aiMessage = AIMessage(
                        content: assembled.bubble,
                        code: assembled.messageCode,
                        isUser: false,
                        timestamp: Date(),
                        interactionId: interactionId
                    )
                    self.messages.append(aiMessage)
                    self.applyLastCodeSuggestion(
                        assembled.applySuggestion,
                        baselineFullFile: originalFileContent,
                        associatedFileName: fileName
                    )
                }
                
                completion(.success(responseText))
            }
        }
        task.resume()
        currentTask = task
    }

    private func callAPIWithProvider(
        provider: AIProvider,
        modelId: String,
        prompt: String,
        fileName: String,
        originalFileContent: String,
        truncatedContent: String,
        truncationInfo: TruncationInfo,
        startTime: Date,
        retryWithOpenRouterOnAuthFailure: Bool,
        mutateAssistantState: Bool = true,
        attempt: Int = 0,
        didFreeFallback: Bool = false,
        multimodalUserContent: [[String: Any]]? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        // Step 4: Defense in depth — reject .local provider (should never reach here)
        if provider.isLocal {
            AIInferenceTrace.error("callAPIWithProvider called with .local — refusing to make HTTP request")
            assertionFailure("On-device provider must never reach callAPIWithProvider")
            DispatchQueue.main.async {
                self.isGenerating = false
                completion(.failure(NSError(
                    domain: "AIManager",
                    code: -7,
                    userInfo: [NSLocalizedDescriptionKey: "Internal: on-device model was routed to a cloud endpoint. Please reselect On-Device in AI Config."]
                )))
            }
            return
        }

        _ = retryWithOpenRouterOnAuthFailure
        let body: [String: Any]
        let apiKey = getAPIKey(provider: provider)
        let userContent: Any = multimodalUserContent ?? prompt

        var urlString: String
        switch provider {
        case .mistral, .openAI:
            urlString = provider.apiEndpoint
            let messages: [[String: Any]] = [["role": "user", "content": userContent]]
            body = [
                "model": modelId,
                "messages": messages,
                "temperature": 0.7
            ]
        case .huggingFace:
            urlString = provider.apiEndpoint
            let messages: [[String: Any]] = [["role": "user", "content": userContent]]
            body = [
                "model": modelId,
                "messages": messages,
                "temperature": 0.7,
                "max_tokens": 8192
            ]
        case .anthropic:
            urlString = provider.apiEndpoint
            body = [
                "model": modelId,
                "max_tokens": 4096,
                "messages": [["role": "user", "content": userContent]]
            ]
        case .googleGemini:
            let geminiModelId = modelId.hasPrefix("google/") ? String(modelId.dropFirst(7)) : modelId
            urlString = "\(provider.apiEndpoint)/\(geminiModelId):generateContent"
            if let key = apiKey {
                urlString += "?key=\(key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key)"
            }
            body = [
                "contents": [["parts": [["text": prompt]]]],
                "generationConfig": ["temperature": 0.7]
            ]
        case .local:
            fatalError("Local provider should not reach callAPIWithProvider")
        }
        
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async {
                self.isGenerating = false
                completion(.failure(NSError(domain: "AIManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid API endpoint"])))
            }
            return
        }
        
        var request = URLRequest(url: url)
        Self.configureAIHTTPRequest(&request)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if provider == .anthropic, let key = apiKey {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if provider != .googleGemini, provider != .anthropic, let key = apiKey {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        // (Provider-specific header injection removed)
        guard JSONSerialization.isValidJSONObject(body),
              let bodyData = try? JSONSerialization.data(withJSONObject: body, options: []) else {
            DispatchQueue.main.async {
                self.isGenerating = false
                completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Request body is not JSON-serializable."])))
            }
            return
        }
        request.httpBody = bodyData
        
        var totalTokensLocal = 0
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            self.currentTask = nil
            
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 401 {
                DispatchQueue.main.async {
                    self.isGenerating = false
                    completion(.failure(NSError(domain: "AIManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Invalid API key. Configure in Settings → AI Providers."])))
                }
                return
            }
            
            DispatchQueue.main.async { self.isGenerating = false }

            // Retry once on transient network errors, then optionally switch free vendor once (HF ↔︎ Mistral).
            if let error = error as NSError? {
                let isTransientNetwork = (error.domain == NSURLErrorDomain)
                if isTransientNetwork, attempt == 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        self.callAPIWithProvider(
                            provider: provider,
                            modelId: modelId,
                            prompt: prompt,
                            fileName: fileName,
                            originalFileContent: originalFileContent,
                            truncatedContent: truncatedContent,
                            truncationInfo: truncationInfo,
                            startTime: startTime,
                            retryWithOpenRouterOnAuthFailure: false,
                            mutateAssistantState: mutateAssistantState,
                            attempt: attempt + 1,
                            didFreeFallback: didFreeFallback,
                            completion: completion
                        )
                    }
                    return
                }

                if UserDefaults.standard.bool(forKey: "AI.allowFreeFallback"),
                   !didFreeFallback,
                   (provider == .huggingFace || provider == .mistral) {
                    let other: AIProvider = (provider == .huggingFace) ? .mistral : .huggingFace
                    if self.getAPIKey(provider: other) != nil {
                        let fallbackModelId = Self.defaultRoleCloudModelId(provider: other, role: self.currentRole)
                        DispatchQueue.main.async {
                            self.headerWarning = "\(provider.displayName) failed twice — trying \(other.displayName)"
                        }
                        self.callAPIWithProvider(
                            provider: other,
                            modelId: fallbackModelId,
                            prompt: prompt,
                            fileName: fileName,
                            originalFileContent: originalFileContent,
                            truncatedContent: truncatedContent,
                            truncationInfo: truncationInfo,
                            startTime: startTime,
                            retryWithOpenRouterOnAuthFailure: false,
                            mutateAssistantState: mutateAssistantState,
                            attempt: 0,
                            didFreeFallback: true,
                            completion: completion
                        )
                        return
                    }
                }

                completion(.failure(Self.mapAIURLSessionErrorForDisplay(error)))
                return
            }

            if let http = response as? HTTPURLResponse {
                if (http.statusCode == 429 || (500...599).contains(http.statusCode)), attempt == 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self.callAPIWithProvider(
                            provider: provider,
                            modelId: modelId,
                            prompt: prompt,
                            fileName: fileName,
                            originalFileContent: originalFileContent,
                            truncatedContent: truncatedContent,
                            truncationInfo: truncationInfo,
                            startTime: startTime,
                            retryWithOpenRouterOnAuthFailure: false,
                            mutateAssistantState: mutateAssistantState,
                            attempt: attempt + 1,
                            didFreeFallback: didFreeFallback,
                            completion: completion
                        )
                    }
                    return
                }

                if UserDefaults.standard.bool(forKey: "AI.allowFreeFallback"),
                   !didFreeFallback,
                   attempt >= 1,
                   (provider == .huggingFace || provider == .mistral),
                   (http.statusCode == 429 || (500...599).contains(http.statusCode) || http.statusCode == 0) {
                    let other: AIProvider = (provider == .huggingFace) ? .mistral : .huggingFace
                    if self.getAPIKey(provider: other) != nil {
                        let fallbackModelId = Self.defaultRoleCloudModelId(provider: other, role: self.currentRole)
                        DispatchQueue.main.async {
                            self.headerWarning = "\(provider.displayName) failed twice — trying \(other.displayName)"
                        }
                        self.callAPIWithProvider(
                            provider: other,
                            modelId: fallbackModelId,
                            prompt: prompt,
                            fileName: fileName,
                            originalFileContent: originalFileContent,
                            truncatedContent: truncatedContent,
                            truncationInfo: truncationInfo,
                            startTime: startTime,
                            retryWithOpenRouterOnAuthFailure: false,
                            mutateAssistantState: mutateAssistantState,
                            attempt: 0,
                            didFreeFallback: true,
                            completion: completion
                        )
                        return
                    }
                }
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Invalid API response"])))
                return
            }
            
            var responseText = ""
            if provider == .googleGemini {
                if let candidates = json["candidates"] as? [[String: Any]],
                   let first = candidates.first,
                   let content = first["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]],
                   let part = parts.first,
                   let text = part["text"] as? String {
                    responseText = text
                }
            } else if provider == .anthropic {
                if let content = json["content"] as? [[String: Any]] {
                    let parts = content.compactMap { $0["text"] as? String }
                    responseText = parts.joined(separator: "\n")
                }
                if responseText.isEmpty, let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                    responseText = msg
                }
            } else if [.mistral, .openAI, .huggingFace].contains(provider) {
                if let choices = json["choices"] as? [[String: Any]],
                   let firstChoice = choices.first,
                   let message = firstChoice["message"] as? [String: Any],
                   let content = message["content"] as? String {
                    responseText = content
                }
            }

            if responseText.isEmpty, let err = json["error"] as? String, !err.isEmpty {
                responseText = err
            } else if responseText.isEmpty,
                      let errObj = json["error"] as? [String: Any],
                      let msg = errObj["message"] as? String {
                responseText = msg
            }
            
            if let usage = json["usage"] as? [String: Any] {
                totalTokensLocal = usage["total_tokens"] as? Int ?? 0
                DispatchQueue.main.async {
                    self.lastUsage = APIUsage(
                        promptTokens: usage["prompt_tokens"] as? Int ?? 0,
                        completionTokens: usage["completion_tokens"] as? Int ?? 0,
                        totalTokens: totalTokensLocal,
                        cost: Double(totalTokensLocal) / 1000.0 * 0.0001
                    )
                    self.sessionTokenCount += totalTokensLocal
                }
            }
            
            guard !responseText.isEmpty else {
                completion(.failure(NSError(domain: "AIManager", code: -4, userInfo: [NSLocalizedDescriptionKey: "Empty response from API"])))
                return
            }
            
            let assembled = self.assembleAssistantMessage(
                responseText: responseText,
                fileName: fileName,
                baselineFullFile: originalFileContent
            )
            let responseTime = Date().timeIntervalSince(startTime)
            let truncationInfoForLog = AIInteraction.TruncationInfo(
                wasTruncated: truncationInfo.wasTruncated,
                originalSize: truncationInfo.originalSize,
                truncatedSize: truncationInfo.truncatedSize,
                keptBoundaries: truncationInfo.keptBoundaries,
                keptCenterpoint: truncationInfo.keptCenterpoint,
                keptRecentContext: truncationInfo.keptRecentContext,
                keptDependencies: truncationInfo.keptDependencies,
                strategy: truncationInfo.strategy
            )
            let logModel = self.aimodelForLogging(provider: provider, modelId: modelId)
                provider: provider,
                modelId: modelId,
                truncationInfo: truncationInfoForLog,
                httpOutcome: "ok"
            )
            let interactionId = self.logger.logInteraction(
                model: logModel,
                fileName: fileName,
                prompt: prompt,
                fileContent: originalFileContent,
                truncatedContent: truncatedContent,
                truncationInfo: truncationInfoForLog,
                response: responseText,
                codeSuggestion: assembled.applySuggestion,
                tokensUsed: totalTokensLocal,
                responseTime: responseTime,
                error: nil,
                sessionId: self.currentSessionId,
            )
            self.metrics.recordInteraction(model: logModel, success: true, responseTime: responseTime, tokensUsed: totalTokensLocal)
            
            DispatchQueue.main.async {
                self.lastInteractionId = interactionId
                if mutateAssistantState {
                    let aiMessage = AIMessage(
                        content: assembled.bubble,
                        code: assembled.messageCode,
                        isUser: false,
                        timestamp: Date(),
                        interactionId: interactionId
                    )
                    self.messages.append(aiMessage)
                    self.applyLastCodeSuggestion(
                        assembled.applySuggestion,
                        baselineFullFile: originalFileContent,
                        associatedFileName: fileName
                    )
                }
                completion(.success(responseText))
            }
        }
        task.resume()
        currentTask = task
    }

    private func policySystemMessage(for policy: AIModel.RequestPolicy) -> String? {
        guard policy.bestEffort || policy.noAgents || policy.noToolCalls || policy.singleShot || policy.nonJSON else {
            return nil
        }

        var lines: [String] = []

        if policy.bestEffort {
            if policy.allowedUseCases.isEmpty {
                lines.append("You are operating in best-effort mode for non-critical tasks.")
            } else {
                let useCases = policy.allowedUseCases.joined(separator: ", ")
                lines.append("You are operating in best-effort mode for non-critical tasks only (" + useCases + ").")
            }
        }

        if policy.noAgents {
            lines.append("Do not act as an autonomous agent. Provide a single response only.")
        }

        if policy.singleShot {
            lines.append("Single-shot only: do not ask follow-up questions or request more input. Make reasonable assumptions and proceed.")
        }

        if policy.noToolCalls {
            lines.append("Do not call tools or suggest tool calls. No function/tool call outputs.")
        }

        if policy.nonJSON {
            lines.append("Do not output JSON. Use plain text (and code fences when needed).")
        }

        return lines.joined(separator: " ")
    }
    
    private func extractCodeFromResponse(_ response: String) -> (content: String, code: String?) {
        // Try several fence shapes: Phi/small models often put ```html on its own line OR inline after "Solution:".
        let patterns: [String] = [
            "```(?:[\\w+#-]+)?\\s*\\n([\\s\\S]*?)```",           // newline after opening fence
            "```(?:[\\w+#-]+)?\\s+([\\s\\S]*?)```",              // space then body (same line after lang)
            "```(?:[\\w+#-]+)?\\s*\\n?([\\s\\S]*?)```",         // optional newline (greedy-safe via non-greedy inner)
        ]
        for codeBlockPattern in patterns {
            if let regex = try? NSRegularExpression(pattern: codeBlockPattern, options: []),
               let match = regex.firstMatch(in: response, options: [], range: NSRange(response.startIndex..., in: response)),
               let codeRange = Range(match.range(at: 1), in: response) {
                let code = String(response[codeRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !code.isEmpty else { continue }
                var content = response.replacingOccurrences(of: codeBlockPattern, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if content.isEmpty { content = response }
                return (content, code)
            }
        }

        // Unclosed fence: model stopped before ``` — still extract HTML/CSS body if it clearly follows an opening fence.
        let openPattern = "```(?:[\\w+#-]+)?"
        if let regex = try? NSRegularExpression(pattern: openPattern, options: []),
           let match = regex.firstMatch(in: response, options: [], range: NSRange(response.startIndex..., in: response)),
           let fullOpenRange = Range(match.range, in: response) {
            var tail = String(response[fullOpenRange.upperBound...])
            if tail.first == "\n" { tail.removeFirst() }
            tail = tail.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty, !tail.contains("```"),
               tail.range(of: "<!DOCTYPE", options: .caseInsensitive) != nil
                || tail.range(of: "<html", options: .caseInsensitive) != nil
                || tail.range(of: "<style", options: .caseInsensitive) != nil {
                let before = String(response[..<fullOpenRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                return (before.isEmpty ? response : before, tail)
            }
        }

        return (response, nil)
    }

    /// Chat bubble: use text outside ``` fences when present; otherwise show the full raw reply so the UI is never blank when the model only returns a fenced file.
    private func assistantBubbleDisplayText(responseText: String, extractedOutsideFence: String) -> String {
        let outside = extractedOutsideFence.trimmingCharacters(in: .whitespacesAndNewlines)
        if !outside.isEmpty { return extractedOutsideFence }
        let raw = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? extractedOutsideFence : responseText
    }

    /// Builds chat bubble + optional fenced `code` attachment. Omits a separate code block when a fence is not applyable (e.g. suggestions / “enhancements” prose with a tiny example fence).
    /// - Returns: `(bubble, messageCode, applySuggestion)` — use `applySuggestion` for `applyLastCodeSuggestion`; `messageCode` is non-nil only when a fenced block is worth showing.
    private func assembleAssistantMessage(
        responseText: String,
        fileName: String,
        baselineFullFile: String
    ) -> (bubble: String, messageCode: String?, applySuggestion: String?) {
        let (content, rawCode) = extractCodeFromResponse(responseText)
        let applySuggestion = AIApplySuggestion.textForApply(
            code: rawCode,
            content: content,
            fileName: fileName,
            baselineFullFile: baselineFullFile
        )
        if applySuggestion != nil,
           let rc = rawCode?.trimmingCharacters(in: .whitespacesAndNewlines), !rc.isEmpty {
            let bubble = assistantBubbleDisplayText(responseText: responseText, extractedOutsideFence: content)
            return (bubble, rc, applySuggestion)
        }
        if let rc = rawCode?.trimmingCharacters(in: .whitespacesAndNewlines), !rc.isEmpty {
            return (responseText, nil, nil)
        }
        let bubble = assistantBubbleDisplayText(responseText: responseText, extractedOutsideFence: content)
        return (bubble, nil, applySuggestion)
    }

    private func fileExtension(_ fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return ext.isEmpty ? "text" : ext
    }
    
    /// Keeps applyable suggestion and the on-disk file snapshot for that request in sync for Apply / history reload.
    private func applyLastCodeSuggestion(
        _ suggestion: String?,
        baselineFullFile: String,
        localHTMLFullFileApplyBlockedReason: String? = nil,
        associatedFileName: String? = nil
    ) {
        lastCodeSuggestion = suggestion
        if let s = suggestion?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            lastDiffBaselineContent = baselineFullFile
            self.localHTMLFullFileApplyBlockedReason = localHTMLFullFileApplyBlockedReason
            if let name = associatedFileName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                lastDiffAssociatedFileName = name
            }
        } else {
            lastDiffBaselineContent = nil
            if let block = localHTMLFullFileApplyBlockedReason, !block.isEmpty {
                self.localHTMLFullFileApplyBlockedReason = block
            } else {
                self.localHTMLFullFileApplyBlockedReason = nil
            }
            lastDiffAssociatedFileName = nil
        }
    }

    /// Clears the last suggestion snapshot when the user opens a different document than the one tied to it (named mismatch only).
    func clearStaleDiffIfNeeded(forAssistantFileNamed fileName: String) {
        guard lastCodeSuggestion != nil || lastDiffBaselineContent != nil else { return }
        guard let assoc = lastDiffAssociatedFileName else { return }
        guard assoc != fileName else { return }
        applyLastCodeSuggestion(nil, baselineFullFile: "", associatedFileName: nil)
    }

    /// Call when the assistant is bound to a different `HTMLFile` (identity changed) so suggestions never stick across files.
    func clearDiffSnapshotForAssistantFileChange() {
        applyLastCodeSuggestion(nil, baselineFullFile: "", associatedFileName: nil)
    }

    /// After guided HTML pipeline succeeds: register merged HTML for Apply / overflow menu (baseline = pre-run file, revised = merged HTML already written).
    func registerGuidedPipelineMerge(baselineHTML: String, mergedHTML: String, fileName: String) {
        let merged = mergedHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merged.isEmpty else { return }
        applyLastCodeSuggestion(
            merged,
            baselineFullFile: baselineHTML,
            localHTMLFullFileApplyBlockedReason: nil,
            associatedFileName: fileName
        )
    }
    

    /// Trim messages to keep only the most recent ones when limit is exceeded
    func trimMessagesIfNeeded() {
        guard messages.count > maxMessagesInMemory else { return }
        let excess = messages.count - maxMessagesInMemory
        // Remove oldest messages (keep most recent)
        messages.removeFirst(excess)
        print("[AIManager] Trimmed \(excess) old messages. New count: \(messages.count)")
    }
    
    /// Public method to clear old messages and keep only the most recent N messages
    func trimMessagesToLast(_ count: Int) {
        guard count > 0, messages.count > count else { return }
        let excess = messages.count - count
        messages.removeFirst(excess)
        print("[AIManager] Manually trimmed to last \(count) messages. New count: \(messages.count)")
    }
    
    func resetContextForNewCycle(keepSystemMessages: Bool = false) {
        if keepSystemMessages {
            // Keep only the most recent user-assistant pair for continuity
            let recentPairs = messages.suffix(2)
            messages = Array(recentPairs)
        } else {
            messages.removeAll()
        }
    }
    
    /// Check if we should warn user about context size before sending
    var shouldWarnAboutContext: Bool {
        messageCountWarning != nil
    }
    
    /// Get current context size info for UI display
    var contextSizeInfo: String {
        let count = messages.count
        if count == 0 { return "Empty context" }
        if count < 10 { return "Light context (\(count) messages)" }
        if count < maxMessagesInMemory - 10 { return "Moderate context (\(count) messages)" }
        if count < maxMessagesInMemory { return "⚠️ Approaching limit (\(count)/\(maxMessagesInMemory))" }
        return "⚠️ Limit reached (\(count)/\(maxMessagesInMemory))"
    }
    
    func clearMessages() {
        messages.removeAll()
        lastCodeSuggestion = nil
        lastDiffBaselineContent = nil
        localHTMLFullFileApplyBlockedReason = nil
        lastDiffAssociatedFileName = nil
        currentSessionId = nil
        localPhiPromptClampNotice = nil
        htmlStickyLock.lock()
        htmlLocalSticky = nil
        htmlStickyLock.unlock()
    }
    
    func resetSession() {
        sessionCost = 0.0
        sessionTokenCount = 0
        messages.removeAll()
        lastCodeSuggestion = nil
        lastDiffBaselineContent = nil
        localHTMLFullFileApplyBlockedReason = nil
        lastDiffAssociatedFileName = nil
        lastUsage = nil
        currentSessionId = nil
        localPhiPromptClampNotice = nil
        htmlStickyLock.lock()
        htmlLocalSticky = nil
        htmlStickyLock.unlock()
    }
    
    /// Phase 3.3: Load a past conversation into the chat and set last code suggestion
    func loadSession(interactions: [AIInteraction], fileName: String) {
        var newMessages: [AIMessage] = []
        var lastApplied: String? = nil
        var lastBaseline: String? = nil
        for i in interactions {
            newMessages.append(AIMessage(content: i.prompt, code: nil, isUser: true, timestamp: i.timestamp))
            let assembled = assembleAssistantMessage(
                responseText: i.response,
                fileName: fileName,
                baselineFullFile: i.fileContent
            )
            newMessages.append(AIMessage(
                content: assembled.bubble,
                code: assembled.messageCode,
                isUser: false,
                timestamp: i.timestamp,
                interactionId: i.id
            ))
            if let applied = assembled.applySuggestion,
               !applied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lastApplied = applied
                lastBaseline = i.fileContent
            }
        }
        messages = newMessages
        applyLastCodeSuggestion(
            lastApplied,
            baselineFullFile: lastBaseline ?? "",
            localHTMLFullFileApplyBlockedReason: nil,
            associatedFileName: fileName
        )
        currentSessionId = interactions.first?.sessionId ?? interactions.first?.id
    }

    /// Build a workspace context string (file tree + snippets of text files) that fits within `maxChars`.
    static func buildWorkspaceContext(maxChars: Int = 24000) -> String {
        let fm = FileManager.default
        guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return "" }
        let rootURL = HTMLFileManager.shared.workspaceRootURL ?? docsURL

        var tree = [String]()
        var snippets = [String]()
        var snippetChars = 0
        let snippetBudget = maxChars * 3 / 4
        let textExtensions: Set<String> = ["html", "htm", "css", "js", "json", "md", "txt", "swift", "py", "rb", "sh", "yaml", "yml", "xml", "csv", "toml", "ts", "jsx", "tsx", "c", "h", "cpp", "java"]

        func walk(dir: URL, indent: Int, relPath: String) {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { return }
            let sorted = items.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for item in sorted {
                let name = item.lastPathComponent
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let rel = relPath.isEmpty ? name : "\(relPath)/\(name)"
                let prefix = String(repeating: "  ", count: indent)
                if isDir {
                    tree.append("\(prefix)\(name)/")
                    walk(dir: item, indent: indent + 1, relPath: rel)
                } else {
                    let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    tree.append("\(prefix)\(name)  (\(size) B)")
                    if textExtensions.contains(item.pathExtension.lowercased()),
                       size > 0, size < 200_000,
                       snippetChars < snippetBudget,
                       let data = try? Data(contentsOf: item),
                       let text = String(data: data, encoding: .utf8) {
                        let trimmed = text.count > 2000 ? String(text.prefix(2000)) + "\n… (truncated)" : text
                        let block = "--- \(rel) ---\n\(trimmed)"
                        snippets.append(block)
                        snippetChars += block.count
                    }
                }
            }
        }
        walk(dir: rootURL, indent: 0, relPath: "")

        var ctx = "## Workspace files\n```\n\(tree.joined(separator: "\n"))\n```\n"
        if !snippets.isEmpty {
            ctx += "\n## File contents (text files, possibly truncated)\n\(snippets.joined(separator: "\n\n"))\n"
        }
        if ctx.count > maxChars { ctx = String(ctx.prefix(maxChars)) + "\n… (context truncated)" }
        return ctx
    }

    /// Lightweight file tree (names + sizes, no content) for the agentic system prompt.
    static func buildWorkspaceFileTree() -> String {
        let fm = FileManager.default
        guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return "(empty)" }
        let rootURL = HTMLFileManager.shared.workspaceRootURL ?? docsURL
        var lines = [String]()
        func walk(_ dir: URL, indent: Int, rel: String) {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { return }
            for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = item.lastPathComponent
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let prefix = String(repeating: "  ", count: indent)
                if isDir {
                    lines.append("\(prefix)\(name)/")
                    walk(item, indent: indent + 1, rel: rel.isEmpty ? name : "\(rel)/\(name)")
                } else {
                    let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    lines.append("\(prefix)\(name)  (\(size) B)")
                }
            }
        }
        walk(rootURL, indent: 0, rel: "")
        let result = lines.joined(separator: "\n")
        return result.count > 4000 ? String(result.prefix(4000)) + "\n… (tree truncated)" : result
    }

    func sendStandaloneRequest(
        prompt: String,
        model: AIModel,
        workspaceContext: String? = nil,
        interactionPromptSummary: String? = nil,
        suppressInteractionLog: Bool = false,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        lastRequestContext = .standalone
        cancelCurrentRequest()
        let startTime = Date()
        let truncationInfo = TruncationInfo(
            wasTruncated: false,
            originalSize: 0,
            truncatedSize: 0,
            keptBoundaries: true,
            keptCenterpoint: true,
            keptRecentContext: true,
            keptDependencies: true,
            strategy: "none"
        )
        
        DispatchQueue.main.async {
            self.currentTruncationInfo = nil
            self.localHTMLFullFileApplyBlockedReason = nil
        }

        let augmented = BuildDiagnosticsRunner.augmentedPrompt(for: prompt)
        var fullPrompt = augmented
        if let ctx = workspaceContext, !ctx.isEmpty {
            fullPrompt = """
            You are an AI assistant with access to the user's workspace files. Below is a snapshot of their file tree and contents.
            \(Self.relatedWorkspaceFilesAccessPrompt)

            \(ctx)

            User question: \(augmented)
            """
        }
        
        callAPI(
            prompt: fullPrompt,
            model: model,
            fileName: "AI Studio",
            originalFileContent: "",
            truncatedContent: "",
            truncationInfo: truncationInfo,
            startTime: startTime,
            retryCount: 0,
            recordInMemory: false,
            logPrompt: interactionPromptSummary ?? prompt,
            suppressInteractionLog: suppressInteractionLog,
            completion: completion
        )
    }

    // MARK: - Agentic Studio request (tool-use loop)

    private static let studioToolSystemPrompt = """
    You are an AI assistant with access to the user's workspace. You can use tools to explore files and make deterministic edits.

    ## Available tools

    Call a tool by writing EXACTLY this block (no other text on those lines):

    <tool_call>
    {"tool":"TOOL_NAME", ...params}
    </tool_call>

    ### read_file
    Read a file's contents. Params: `path` (relative to workspace root).
    Example: `{"tool":"read_file","path":"src/index.html"}`

    ### search
    Search file names and text content for a query string (case-insensitive). Params: `query`.
    Example: `{"tool":"search","query":"fetchData"}`

    ### list_directory
    List files and folders at a path (empty string = workspace root). Params: `path`.
    Example: `{"tool":"list_directory","path":"src"}`

    ### execute_dsl
    Run a deterministic code-edit operation. Returns the modified file content for review (does NOT write to disk).
    Prefer this for repetitive, structural edits on HTML/JS/CSS/React files.

    **Ops and their params (all require `"op"` and `"path"` unless noted):**

    | op | extra params | what it does |
    |---|---|---|
    | `replace_text` | `find`, `replace`, `regex?` (bool) | find→replace in file (literal or regex) |
    | `insert_after` | `pattern`, `content` | insert lines after first match |
    | `insert_before` | `pattern`, `content` | insert lines before first match |
    | `delete_lines` | `pattern`, `regex?` (bool) | remove all lines matching pattern |
    | `rename_symbol` | `old_name`, `new_name` | word-boundary rename throughout file |
    | `wrap_block` | `start_pattern`, `end_pattern`, `before`, `after` | wrap lines between two patterns |
    | `apply_template` | `template`, `slots` (dict) | fill `{{key}}` placeholders (no path needed) |
    | `update_css_property` | `selector`, `property`, `value` | change a CSS property value |
    | `add_css_rule` | `rule` | append a CSS rule block |
    | `convert_to_typescript` | (none extra) | JS→TS: adds `: any` stubs, suggests rename |

    Example: `{"tool":"execute_dsl","op":"rename_symbol","path":"app.js","old_name":"btnPrimary","new_name":"btnAction"}`
    Example: `{"tool":"execute_dsl","op":"update_css_property","path":"style.css","selector":".header","property":"color","value":"var(--brand)"}`

    ## Rules
    - You may call ONE tool per response. After the tool result is returned you can call another or give your final answer.
    - When you have enough information, respond normally WITHOUT a tool_call block.
    - Keep tool usage efficient — use search to find what you need rather than reading every file.
    - Prefer execute_dsl for repetitive, deterministic edits (rename, find-replace, CSS changes, TS conversion). Use it instead of returning a manually rewritten file when the operation is simple and structural.
    \(AIManager.relatedWorkspaceFilesAccessPrompt)
    """

    /// Appended to the Studio system prompt when using the agentic tool loop (more exploration than Assistant).
    private static let studioAgenticExploratoryFooter = """

    ## Mode: AI Studio (exploratory)
    - Use workspace tools to explore before answering; multiple search/read steps are OK when they reduce guesswork.
    - Summarize findings clearly; prefer efficient tool use over reading every file.
    """

    /// Cloud providers that speak OpenAI-style chat completions **with** `tools` / function calling (Mistral + OpenAI).
    /// Hugging Face Inference is often hit-or-miss for native tools; those paths keep the legacy `<tool_call>` prompt + text parsing.
    private static func supportsNativeOpenAITools(for provider: AIProvider) -> Bool {
        provider == .openAI || provider == .mistral
    }

    You are an AI coding assistant for this workspace. The API exposes your tools as **functions**—use those calls to read, search, list directories, or run deterministic edits.

    Behavior:
    - Prefer editing the **primary file** the user attached when that is enough; call tools only when you must read or search **other** paths.
    - Do **not** write `<tool_call>` XML or paste raw tool JSON in the message body; use only the registered function calls.
    - Avoid long “I will…” preambles before tools; call a tool or answer directly.
    - When you are done, reply in normal text. For file edits, return the **complete** updated primary file in **one** fenced code block unless the user asked for analysis only.
    - Keep tool use efficient: prefer `search` to locate symbols, then `read_file` if needed; use `execute_dsl` for structural edits (exact op names: `replace_text`, `insert_after`, …—never invent variants).
    \(AIManager.relatedWorkspaceFilesAccessPrompt)
    """

    /// Short prompt for **on-device Phi in AI Studio** only. The full `studioToolSystemPrompt` is huge (tool XML, tables);
    /// sending it with the file tree blew past MLX character + token limits and caused clamping / weak or failed generations.
    /// Assistant stays on a file-focused prompt; Studio cloud paths still use the full tool spec.
    private static let studioLocalPhiCompactPrompt = """
    You are a concise coding assistant for this workspace. Help with explanations, snippets, and design guidance.

    You cannot run workspace tools on-device—use the file tree below only as orientation. Do not emit `<tool_call>` blocks unless the user explicitly asks for that format; prefer plain answers and fenced code when showing code.

    Keep answers short: at most 2–4 short paragraphs unless the user explicitly asks for exhaustive detail. Do not repeat the file tree, these instructions, or a "User request:" header back to the user—answer the question directly.
    Related files: only the primary file is in context unless the user names or confirms other paths (including imports/links mentioned in code or chat).
    """

    static func executeWorkspaceTool(_ json: [String: Any]) -> String {
        let fm = FileManager.default
        guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return "Error: no documents directory" }
        let rootURL = HTMLFileManager.shared.workspaceRootURL ?? docsURL
        let tool = json["tool"] as? String ?? ""

        switch tool {
        case "read_file":
            let path = json["path"] as? String ?? ""
            let fileURL = rootURL.appendingPathComponent(path)
            guard fm.fileExists(atPath: fileURL.path) else { return "Error: file not found — \(path)" }
            guard let data = try? Data(contentsOf: fileURL), let text = String(data: data, encoding: .utf8) else {
                return "Error: could not read file (binary or too large)"
            }
            if text.count > 8000 {
                return String(text.prefix(8000)) + "\n\n… (truncated at 8000 chars; file has \(text.count) total)"
            }
            return text

        case "search":
            let query = (json["query"] as? String ?? "").lowercased()
            guard !query.isEmpty else { return "Error: empty query" }
            var results = [String]()
            let maxResults = 30
            func walk(_ dir: URL, rel: String) {
                guard results.count < maxResults,
                      let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { return }
                for item in items {
                    if results.count >= maxResults { break }
                    let name = item.lastPathComponent
                    let itemRel = rel.isEmpty ? name : "\(rel)/\(name)"
                    let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    if isDir {
                        if name.lowercased().contains(query) { results.append("📁 \(itemRel)/") }
                        walk(item, rel: itemRel)
                    } else {
                        if name.lowercased().contains(query) { results.append("📄 \(itemRel) (name match)") }
                        let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                        if size > 0, size < 500_000,
                           let data = try? Data(contentsOf: item),
                           let text = String(data: data, encoding: .utf8),
                           text.lowercased().contains(query) {
                            if let range = text.lowercased().range(of: query) {
                                let matchStart = max(text.startIndex, text.index(range.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex)
                                let matchEnd = min(text.endIndex, text.index(range.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex)
                                let snippet = text[matchStart..<matchEnd].replacingOccurrences(of: "\n", with: " ")
                                results.append("📄 \(itemRel): …\(snippet)…")
                            }
                        }
                    }
                }
            }
            walk(rootURL, rel: "")
            return results.isEmpty ? "No results for \"\(query)\"." : results.joined(separator: "\n")

        case "list_directory":
            let path = json["path"] as? String ?? ""
            let dirURL = path.isEmpty ? rootURL : rootURL.appendingPathComponent(path)
            guard let items = try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
                return "Error: cannot list directory — \(path)"
            }
            let sorted = items.sorted { $0.lastPathComponent < $1.lastPathComponent }
            var lines = [String]()
            for item in sorted.prefix(100) {
                let name = item.lastPathComponent
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    lines.append("📁 \(name)/")
                } else {
                    let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    lines.append("📄 \(name)  (\(size) B)")
                }
            }
            if sorted.count > 100 { lines.append("… and \(sorted.count - 100) more items") }
            return lines.isEmpty ? "(empty directory)" : lines.joined(separator: "\n")

        case "execute_dsl":
            return WorkspaceDSLExecutor.execute(json)

        default:
            return "Error: unknown tool \"\(tool)\""
        }
    }

    private static let toolCallPattern = try! NSRegularExpression(pattern: #"<tool_call>\s*(\{[\s\S]*?\})\s*</tool_call>"#, options: [])

    private static func parseToolCall(from text: String) -> [String: Any]? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = toolCallPattern.firstMatch(in: text, range: range),
              let jsonRange = Range(match.range(at: 1), in: text),
              let data = String(text[jsonRange]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    /// Maps OpenAI-style `tool_calls[]` entry to our `executeWorkspaceTool` JSON (includes `"tool"`).
    private static func toolCallDictFromOpenAI(_ tc: [String: Any]) -> [String: Any]? {
        guard let fn = tc["function"] as? [String: Any],
              let name = fn["name"] as? String else { return nil }
        var merged: [String: Any] = ["tool": name]
        if let argsStr = fn["arguments"] as? String,
           let data = argsStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (k, v) in obj { merged[k] = v }
        } else if let argsObj = fn["arguments"] as? [String: Any] {
            for (k, v) in argsObj { merged[k] = v }
        }
        return merged
    }

    private static func describeToolAction(_ tool: [String: Any]) -> String {
        let name = tool["tool"] as? String ?? "tool"
        switch name {
        case "read_file":
            return "read_file · \(tool["path"] as? String ?? "?")"
        case "search":
            return "search · \"\(tool["query"] as? String ?? "")\""
        case "list_directory":
            return "list_directory · \(tool["path"] as? String ?? "")"
        case "execute_dsl":
            let op = tool["op"] as? String ?? ""
            let path = tool["path"] as? String ?? ""
            return "execute_dsl · \(op) · \(path)"
        default:
            return name
        }
    }

    private struct AgenticLoopResult {
        let finalText: String
        let totalPromptTokens: Int
        let totalCompletionTokens: Int
        let totalTokens: Int
    }

    private enum AgenticRunSurface {
        /// Edit-primary file; stricter prompts; action rows in Assistant chat.
        case assistantEditPrimary
        /// Exploratory; more tool iterations; status via `onStreamUpdate` only.
        case studioExploratory
    }

    static func stripToolCallBlocks(_ text: String) -> String {
        text.replacingOccurrences(of: #"<tool_call>\s*\{[\s\S]*?\}\s*</tool_call>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits legacy or verbose `<tool_call>...</tool_call>` blocks from the visible body for UI callouts.
    static func splitToolCallBlocksForDisplay(_ text: String) -> (body: String, toolBlocks: [String]) {
        let pattern = #"<tool_call>\s*[\s\S]*?</tool_call>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return (text.trimmingCharacters(in: .whitespacesAndNewlines), [])
        }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: text, options: [], range: full)
        var blocks: [String] = []
        for m in matches {
            blocks.append(ns.substring(with: m.range).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let body = regex.stringByReplacingMatches(in: text, options: [], range: full, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (body, blocks)
    }

    /// OpenAI/Mistral-compatible `tools` array: JSON-schema function definitions for workspace tools (no XML in the prompt).
    private static func openAIWorkspaceToolsDefinition() -> [[String: Any]] {
        let dslOpEnum = [
            "replace_text", "insert_after", "insert_before", "delete_lines", "rename_symbol", "wrap_block",
            "apply_template", "update_css_property", "add_css_rule", "convert_to_typescript"
        ]
        let dslProperties: [String: Any] = [
            "op": [
                "type": "string",
                "description": "DSL operation name (use these exact strings).",
                "enum": dslOpEnum
            ] as [String: Any],
            "path": [
                "type": "string",
                "description": "File path relative to workspace root. Required for all ops (use a real file; for apply_template you may use the primary file path if no file is edited)."
            ] as [String: Any],
            "find": ["type": "string", "description": "replace_text: substring or regex pattern to find."] as [String: Any],
            "replace": ["type": "string", "description": "replace_text: replacement string (may be empty)."] as [String: Any],
            "regex": ["type": "boolean", "description": "replace_text / delete_lines: treat find/pattern as regex."] as [String: Any],
            "pattern": ["type": "string", "description": "insert_*, delete_lines: line match substring."] as [String: Any],
            "content": ["type": "string", "description": "insert_*: text to insert."] as [String: Any],
            "old_name": ["type": "string", "description": "rename_symbol"] as [String: Any],
            "new_name": ["type": "string", "description": "rename_symbol"] as [String: Any],
            "start_pattern": ["type": "string", "description": "wrap_block"] as [String: Any],
            "end_pattern": ["type": "string", "description": "wrap_block"] as [String: Any],
            "before": ["type": "string", "description": "wrap_block: insert before block."] as [String: Any],
            "after": ["type": "string", "description": "wrap_block: insert after block."] as [String: Any],
            "template": ["type": "string", "description": "apply_template: template string with {{key}} slots."] as [String: Any],
            "slots": [
                "type": "object",
                "description": "apply_template: map of slot name to string value.",
                "additionalProperties": ["type": "string"]
            ] as [String: Any],
            "selector": ["type": "string", "description": "update_css_property: CSS selector."] as [String: Any],
            "property": ["type": "string", "description": "update_css_property: property name."] as [String: Any],
            "value": ["type": "string", "description": "update_css_property: new value."] as [String: Any],
            "rule": ["type": "string", "description": "add_css_rule: full rule block to append."] as [String: Any]
        ]
        let executeDslFunc: [String: Any] = [
            "name": "execute_dsl",
            "description": """
            Deterministic edit on one file. Returns modified file text for review (does not write to disk). \
            Required: op (exact enum value), path. Include only parameters needed for that op.
            """,
            "parameters": [
                "type": "object",
                "properties": dslProperties,
                "required": ["op", "path"]
            ] as [String: Any]
        ]
        let readFile: [String: Any] = [
            "type": "function",
            "function": [
                "name": "read_file",
                "description": "Read the full UTF-8 text of a file relative to the workspace root.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Relative path to the file."]
                    ],
                    "required": ["path"]
                ] as [String: Any]
            ] as [String: Any]
        ]
        let search: [String: Any] = [
            "type": "function",
            "function": [
                "name": "search",
                "description": "Search file names and file contents for a query (case-insensitive). Returns matching paths and short snippets.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "Substring to search for."]
                    ],
                    "required": ["query"]
                ] as [String: Any]
            ] as [String: Any]
        ]
        let listDir: [String: Any] = [
            "type": "function",
            "function": [
                "name": "list_directory",
                "description": "List files and folders under a path. Use empty string for workspace root.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Directory relative to workspace root; empty = root."]
                    ],
                    "required": ["path"]
                ] as [String: Any]
            ] as [String: Any]
        ]
        let executeDsl: [String: Any] = [
            "type": "function",
            "function": executeDslFunc
        ]
        return [readFile, search, listDir, executeDsl]
    }

    /// OpenAI-compatible chat completions + workspace tool loop (Studio + Assistant).
    private func runAgenticToolUseLoop(
        provider: AIProvider,
        modelId: String,
        systemContent: String,
        firstUserContent: String,
        publishToolStatusToManager: Bool,
        onStreamUpdate: @escaping (String) -> Void,
        surface: AgenticRunSurface,
        useNativeToolDefinitions: Bool,
        multimodalUserContent: [[String: Any]]? = nil,
        completion: @escaping (Result<AgenticLoopResult, Error>) -> Void
    ) {
        guard provider == .mistral || provider == .openAI || provider == .huggingFace else {
            completion(.failure(NSError(domain: "AIManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Agentic tools require Mistral, OpenAI, or Hugging Face Inference."])))
            return
        }
        guard let apiKey = getAPIKey(provider: provider), !apiKey.isEmpty else {
            completion(.failure(NSError(domain: "AIManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing API key for \(provider.displayName)."])))
            return
        }
        guard let url = URL(string: provider.apiEndpoint) else {
            completion(.failure(NSError(domain: "AIManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid API endpoint"])))
            return
        }

        let maxIterations = surface == .studioExploratory ? 10 : 6
        let userMsgContent: Any = multimodalUserContent ?? firstUserContent
        var conversation: [[String: Any]] = [
            ["role": "system", "content": systemContent],
            ["role": "user", "content": userMsgContent]
        ]

        var promptTokenSum = 0
        var completionTokenSum = 0
        var totalTokenSum = 0

        func accumulateUsage(from json: [String: Any]) {
            guard let usage = json["usage"] as? [String: Any] else { return }
            let pt = usage["prompt_tokens"] as? Int ?? 0
            let ct = usage["completion_tokens"] as? Int ?? 0
            let tt = usage["total_tokens"] as? Int ?? (pt + ct)
            promptTokenSum += pt
            completionTokenSum += ct
            totalTokenSum += tt
        }

        func applyUsageToPublishedState() {
            guard totalTokenSum > 0 else { return }
            let estimatedCost = Double(totalTokenSum) / 1000.0 * 0.0001
            lastUsage = APIUsage(
                promptTokens: promptTokenSum,
                completionTokens: completionTokenSum,
                totalTokens: totalTokenSum,
                cost: estimatedCost
            )
            sessionTokenCount += totalTokenSum
            sessionCost += estimatedCost
        }

        func postActionUI(step: Int, toolJson: [String: Any]) {
            let detail = Self.describeToolAction(toolJson)
            let line = "Step \(step + 1) · \(detail)"
            DispatchQueue.main.async {
                if publishToolStatusToManager {
                    self.agenticToolStatus = line
                }
                onStreamUpdate(line)
                if surface == .assistantEditPrimary {
                    let row = AIMessage(content: line, code: nil, isUser: false, timestamp: Date(), isAgentAction: true)
                    self.messages.append(row)
                }
            }
        }

        func assistantTextSnippets(from conv: [[String: Any]]) -> [String] {
            conv.compactMap { row -> String? in
                guard (row["role"] as? String) == "assistant" else { return nil }
                if let s = row["content"] as? String { return s }
                return nil
            }
        }

        func iterate(step: Int) {
            guard step < maxIterations else {
                let snippets = assistantTextSnippets(from: conversation)
                let combined = snippets.joined(separator: "\n\n")
                let final = combined.isEmpty ? "Reached maximum tool iterations without a final answer." : combined
                let out = AgenticLoopResult(
                    finalText: final,
                    totalPromptTokens: promptTokenSum,
                    totalCompletionTokens: completionTokenSum,
                    totalTokens: max(totalTokenSum, promptTokenSum + completionTokenSum)
                )
                DispatchQueue.main.async {
                    applyUsageToPublishedState()
                    completion(.success(out))
                }
                return
            }

            var request = URLRequest(url: url)
            Self.configureAIHTTPRequest(&request)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

            var body: [String: Any] = [
                "model": modelId,
                "messages": conversation,
                "temperature": 0.4,
                "max_tokens": 4096
            ]
            if useNativeToolDefinitions {
                body["tools"] = Self.openAIWorkspaceToolsDefinition()
                body["tool_choice"] = "auto"
            }
            let sanitizedBody = Self.sanitizeJSONObjectForJSONSerialization(body)
            guard let bodyDict = sanitizedBody as? [String: Any],
                  JSONSerialization.isValidJSONObject(bodyDict) else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "AIManager", code: -5, userInfo: [NSLocalizedDescriptionKey: "API request could not be encoded (invalid JSON types in message history)."])))
                }
                return
            }
            guard let httpBody = try? JSONSerialization.data(withJSONObject: bodyDict) else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "AIManager", code: -5, userInfo: [NSLocalizedDescriptionKey: "Failed to encode API request body."])))
                }
                return
            }
            request.httpBody = httpBody

            let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
                guard let self = self else { return }
                if let error = error {
                    let ns = error as NSError
                    if ns.domain == NSURLErrorDomain, ns.code == NSURLErrorCancelled {
                        completion(.failure(error))
                        return
                    }
                    if ns.domain == NSURLErrorDomain, ns.code == NSURLErrorTimedOut {
                        completion(.failure(Self.mapAIURLSessionErrorForDisplay(error)))
                        return
                    }
                    completion(.failure(error))
                    return
                }
                if let http = response as? HTTPURLResponse {
                    if http.statusCode == 429 {
                        completion(.failure(NSError(
                            domain: "AIManager",
                            code: 429,
                            userInfo: [NSLocalizedDescriptionKey: "Rate limited (HTTP 429). Wait briefly and retry, or try another model."]
                        )))
                        return
                    }
                    if !(200...299).contains(http.statusCode) {
                        let snippet = (data.flatMap { String(data: $0, encoding: .utf8) } ?? "").prefix(800)
                        completion(.failure(NSError(
                            domain: "AIManager",
                            code: http.statusCode,
                            userInfo: [NSLocalizedDescriptionKey: "API error (HTTP \(http.statusCode)): \(snippet)"]
                        )))
                        return
                    }
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = json["choices"] as? [[String: Any]],
                      let firstChoice = choices.first,
                      let message = firstChoice["message"] as? [String: Any] else {
                    if let data = data, let raw = String(data: data, encoding: .utf8) {
                        completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Unexpected API response: \(raw.prefix(500))"])))
                    } else {
                        completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Empty API response"])))
                    }
                    return
                }

                accumulateUsage(from: json)
                DispatchQueue.main.async {
                    applyUsageToPublishedState()
                }

                let contentStr = message["content"] as? String ?? ""
                let toolCalls = message["tool_calls"] as? [[String: Any]]

                if let tcs = toolCalls, !tcs.isEmpty {
                    conversation.append(message)
                    var toolRowsAppended = 0
                    for tc in tcs {
                        guard let merged = Self.toolCallDictFromOpenAI(tc) else { continue }
                        let toolName = merged["tool"] as? String ?? "unknown"
                        let id = tc["id"] as? String ?? UUID().uuidString
                        postActionUI(step: step, toolJson: merged)
                        let result = Self.executeWorkspaceTool(merged)
                        conversation.append([
                            "role": "tool",
                            "tool_call_id": id,
                            "name": toolName,
                            "content": result
                        ])
                        toolRowsAppended += 1
                    }
                    if toolRowsAppended == 0 {
                        DispatchQueue.main.async {
                            applyUsageToPublishedState()
                            completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Could not parse tool_calls from the model response."])))
                        }
                        return
                    }
                    iterate(step: step + 1)
                    return
                }

                if let toolCall = Self.parseToolCall(from: contentStr) {
                    conversation.append(["role": "assistant", "content": contentStr])
                    let toolName = toolCall["tool"] as? String ?? "unknown"
                    postActionUI(step: step, toolJson: toolCall)
                    let result = Self.executeWorkspaceTool(toolCall)
                    conversation.append(["role": "user", "content": "[Tool result for \(toolName)]\n\(result)"])
                    iterate(step: step + 1)
                    return
                }

                if contentStr.isEmpty {
                    DispatchQueue.main.async {
                        applyUsageToPublishedState()
                        completion(.failure(NSError(domain: "AIManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Empty assistant message (no content or tools)."])))
                    }
                    return
                }

                let out = AgenticLoopResult(
                    finalText: contentStr,
                    totalPromptTokens: promptTokenSum,
                    totalCompletionTokens: completionTokenSum,
                    totalTokens: max(totalTokenSum, promptTokenSum + completionTokenSum)
                )
                DispatchQueue.main.async {
                    applyUsageToPublishedState()
                    completion(.success(out))
                }
            }
            self.currentTask = task
            task.resume()
        }

        iterate(step: 0)
    }

    private func aimodelForLogging(provider: AIProvider, modelId: String) -> AIModel {
        if let m = AIModel.allCases.first(where: { $0.provider == provider && $0.modelName == modelId }) {
            return m
        }
        switch provider {
        case .mistral: return .mistralSmall
        case .openAI: return .gpt4Nano
        case .huggingFace: return .hfRouterCoder
        case .anthropic: return .claudeSonnet
        default: return .mistralSmall
        }
    }

    /// Logs AI Studio agentic tool-loop runs. (`callAPIWithProvider` already logs non-agentic Studio paths.)
    private func logStudioExploratoryInteraction(
        prompt: String,
        model: AIModel,
        started: Date,
        result: Result<AgenticLoopResult, Error>
    ) {
        let noneTrunc = AIInteraction.TruncationInfo(
            wasTruncated: false,
            originalSize: 0,
            truncatedSize: 0,
            keptBoundaries: true,
            keptCenterpoint: true,
            keptRecentContext: true,
            keptDependencies: true,
            strategy: "studio_agentic"
        )
        switch result {
        case .success(let out):
            let responseText = Self.stripToolCallBlocks(out.finalText)
            let assembled = assembleAssistantMessage(
                responseText: responseText,
                fileName: "AI Studio",
                baselineFullFile: ""
            )
            let iid = logger.logInteraction(
                model: model,
                fileName: "AI Studio",
                prompt: prompt,
                fileContent: "",
                truncatedContent: nil,
                truncationInfo: noneTrunc,
                response: responseText,
                codeSuggestion: assembled.applySuggestion,
                tokensUsed: out.totalTokens,
                responseTime: Date().timeIntervalSince(started),
                error: nil,
                sessionId: currentSessionId,
            )
            lastInteractionId = iid
        case .failure(let err):
            let iid = logger.logInteraction(
                model: model,
                fileName: "AI Studio",
                prompt: prompt,
                fileContent: "",
                truncatedContent: nil,
                truncationInfo: noneTrunc,
                response: "",
                codeSuggestion: nil,
                tokensUsed: 0,
                responseTime: Date().timeIntervalSince(started),
                error: err.localizedDescription,
                sessionId: currentSessionId,
            )
            lastInteractionId = iid
        }
    }

    /// Agentic Studio request: the model can call workspace tools in a loop (max iterations).
    func sendAgenticStudioRequest(
        prompt: String,
        model: AIModel,
        fileTreeSummary: String,
        multimodalUserContent: [[String: Any]]? = nil,
        onStreamUpdate: @escaping (String) -> Void,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        lastRequestContext = .standalone
        cancelCurrentRequest()
        if currentSessionId == nil { currentSessionId = UUID().uuidString }
        let studioStarted = Date()
        let apiPrompt = BuildDiagnosticsRunner.augmentedPrompt(for: prompt)

        // Picker-wins guard: if the user explicitly chose an on-device model in the Studio picker,
        // do NOT let the persisted Custom Routing override (slot 6) hijack the request to a cloud
        // endpoint. Custom Routing's provider list does not include .local, so its override is
        // always cloud-bound — respecting the picker here keeps on-device truly on-device.
        let skipCustomRoutingBecauseLocal = (model.provider == .local)

        // Custom routing override (slot 6) for Studio.
        if !skipCustomRoutingBecauseLocal, let custom = customRoutingOverrideIfEnabled() {
            let provider = custom.provider
            let useNativeTools = Self.supportsNativeOpenAITools(for: provider)
            let combined = "\(systemContent)\n\nUser request:\n\(apiPrompt)"
            let noneTrunc = TruncationInfo(
                wasTruncated: false,
                originalSize: 0,
                truncatedSize: 0,
                keptBoundaries: true,
                keptCenterpoint: true,
                keptRecentContext: true,
                keptDependencies: true,
                strategy: "studio_custom"
            )
            let modelId = custom.modelId ?? Self.defaultRoleCloudModelId(provider: provider, role: currentRole)
            DispatchQueue.main.async {
                self.isGenerating = true
                self.agenticToolStatus = nil
            }

            let supportsAgentic = (provider == .mistral || provider == .openAI || provider == .huggingFace)
            if supportsAgentic {
                runAgenticToolUseLoop(
                    provider: provider,
                    modelId: modelId,
                    systemContent: systemContent,
                    firstUserContent: apiPrompt,
                    publishToolStatusToManager: false,
                    onStreamUpdate: onStreamUpdate,
                    surface: .studioExploratory,
                    useNativeToolDefinitions: useNativeTools,
                    multimodalUserContent: multimodalUserContent,
                    completion: { result in
                        DispatchQueue.main.async {
                            self.isGenerating = false
                            self.logStudioExploratoryInteraction(prompt: prompt, model: model, started: studioStarted, result: result)
                            switch result {
                            case .success(let out):
                                completion(.success(Self.stripToolCallBlocks(out.finalText)))
                            case .failure(let err):
                                completion(.failure(err))
                            }
                        }
                    }
                )
                return
            }

            callAPIWithProvider(
                provider: provider,
                modelId: modelId,
                prompt: combined,
                fileName: "AI Studio",
                originalFileContent: "",
                truncatedContent: "",
                truncationInfo: noneTrunc,
                startTime: studioStarted,
                retryWithOpenRouterOnAuthFailure: false,
                mutateAssistantState: false,
                multimodalUserContent: multimodalUserContent,
                completion: { result in
                    DispatchQueue.main.async {
                        self.isGenerating = false
                        completion(result.map { Self.stripToolCallBlocks($0) })
                    }
                }
            )
            return
        }

        // On-device Phi: no OpenAI-style tool execution — single-shot prompt (same transport as file Assistant local path).
        if model.provider == .local {
            let localFooter = """

            ## On-device mode
            Workspace tools are not executed on this device. Answer from the tree and your training; avoid `<tool_call>` blocks when possible.
            """
            // Keep tree + instructions small so MLX clamp/token-shrink does not strip the user's question.
            let treeCap = 2_800
            let treeForPhi: String = fileTreeSummary.count > treeCap
                ? String(fileTreeSummary.prefix(treeCap)) + "\n… (tree truncated for on-device context)"
                : fileTreeSummary
            let systemContent = Self.studioLocalPhiCompactPrompt + localFooter + "\n\n## Current workspace file tree\n```\n\(treeForPhi)\n```"
            let combined = "\(systemContent)\n\nUser request:\n\(apiPrompt)"
            AIInferenceTrace.info("sendAgenticStudioRequest local Phi combinedChars=\(combined.count) treeChars=\(treeForPhi.count)")
            let noneTrunc = TruncationInfo(
                wasTruncated: false,
                originalSize: 0,
                truncatedSize: 0,
                keptBoundaries: true,
                keptCenterpoint: true,
                keptRecentContext: true,
                keptDependencies: true,
                strategy: "studio_local_phi"
            )
            DispatchQueue.main.async {
                self.isGenerating = true
                self.agenticToolStatus = nil
            }
            callAPI(
                prompt: combined,
                model: model,
                fileName: "AI Studio",
                originalFileContent: "",
                truncatedContent: "",
                truncationInfo: noneTrunc,
                startTime: studioStarted,
                retryCount: 0,
                recordInMemory: false,
                logPrompt: prompt,
                suppressInteractionLog: false,
                maxNewTokens: 220,
                completion: { result in
                    DispatchQueue.main.async {
                        self.isGenerating = false
                        switch result {
                        case .success(let text):
                            completion(.success(text))
                        case .failure(let err):
                            completion(.failure(err))
                        }
                    }
                }
            )
            return
        }

        DispatchQueue.main.async {
            self.isGenerating = true
            self.agenticToolStatus = nil
        }

        let useNativeTools = Self.supportsNativeOpenAITools(for: model.provider)
        runAgenticToolUseLoop(
            provider: model.provider,
            modelId: model.modelName,
            systemContent: systemContent,
            firstUserContent: apiPrompt,
            publishToolStatusToManager: false,
            onStreamUpdate: onStreamUpdate,
            surface: .studioExploratory,
            useNativeToolDefinitions: useNativeTools,
            multimodalUserContent: multimodalUserContent,
            completion: { result in
                DispatchQueue.main.async {
                    self.isGenerating = false
                    self.logStudioExploratoryInteraction(prompt: prompt, model: model, started: studioStarted, result: result)
                    switch result {
                    case .success(let out):
                        completion(.success(Self.stripToolCallBlocks(out.finalText)))
                    case .failure(let err):
                        completion(.failure(err))
                    }
                }
            }
        )
    }
    
    // OpenRouter streaming removed.
    
    func cancelCurrentRequest() {
        currentTask?.cancel()
        currentTask = nil
        DispatchQueue.main.async {
            self.isGenerating = false
            self.streamingContent = ""
            self.streamingCode = nil
            self.agenticToolStatus = nil
            // Clear any pending surgical extraction so it doesn't bleed into the next request.
            self.pendingSurgicalExtraction = nil
            self.pendingSurgicalOriginalContent = nil
        }
    }
    
    // MARK: - Streaming (Phase 3.1)
    func appendStreamingChunk(_ content: String) {
        guard !content.isEmpty else { return }
        streamingContent += content
        // Extract partial code from ``` blocks for progressive display
        if let code = extractCodeFromResponse(streamingContent).1, !code.isEmpty {
            streamingCode = code
        } else {
            streamingCode = nil
        }
    }
    
    func finishStreaming(
        fullContent: String,
        model: AIModel,
        fileName: String,
        prompt: String,
        originalFileContent: String,
        truncatedContent: String,
        truncationInfo: TruncationInfo,
        startTime: Date,
        totalTokens: Int
    ) {
        let assembled = assembleAssistantMessage(
            responseText: fullContent,
            fileName: fileName,
            baselineFullFile: originalFileContent
        )
        let responseTime = Date().timeIntervalSince(startTime)
        let truncationInfoForLog = AIInteraction.TruncationInfo(
            wasTruncated: truncationInfo.wasTruncated,
            originalSize: truncationInfo.originalSize,
            truncatedSize: truncationInfo.truncatedSize,
            keptBoundaries: truncationInfo.keptBoundaries,
            keptCenterpoint: truncationInfo.keptCenterpoint,
            keptRecentContext: truncationInfo.keptRecentContext,
            keptDependencies: truncationInfo.keptDependencies,
            strategy: truncationInfo.strategy
        )
        ])
        let interactionId = logger.logInteraction(
            model: model,
            fileName: fileName,
            prompt: prompt,
            fileContent: originalFileContent,
            truncatedContent: truncatedContent,
            truncationInfo: truncationInfoForLog,
            response: fullContent,
            codeSuggestion: assembled.applySuggestion,
            tokensUsed: totalTokens,
            responseTime: responseTime,
            error: nil,
            sessionId: currentSessionId,
        )
        metrics.recordInteraction(model: model, success: true, responseTime: responseTime, tokensUsed: totalTokens)
        
        lastUsage = APIUsage(
            promptTokens: max(0, totalTokens - (totalTokens / 4)),
            completionTokens: totalTokens / 4,
            totalTokens: totalTokens,
            cost: Double(totalTokens) / 1000.0 * 0.0001
        )
        sessionTokenCount += totalTokens
        sessionCost += (lastUsage?.cost ?? 0)
        
        let aiMessage = AIMessage(
            content: assembled.bubble,
            code: assembled.messageCode,
            isUser: false,
            timestamp: Date(),
            interactionId: interactionId
        )
        messages.append(aiMessage)
        applyLastCodeSuggestion(
            assembled.applySuggestion,
            baselineFullFile: originalFileContent,
            associatedFileName: fileName
        )
        lastInteractionId = interactionId
        
        isGenerating = false
        streamingContent = ""
        streamingCode = nil
        currentTask = nil
    }
    
    func failStreaming(error: Error) {
        DispatchQueue.main.async {
            self.isGenerating = false
            self.streamingContent = ""
            self.streamingCode = nil
            self.currentTask = nil
            self.messages.append(AIMessage(
                content: "Error: \(error.localizedDescription)",
                code: nil,
                isUser: false,
                timestamp: Date()
            ))
        }
    }
    
    /// Persist any in-memory chat messages that are not already saved to disk.
    /// This pairs user -> AI messages and writes interactions using the provided model.
    /// Use this after app restart or when you want to ensure older in-memory chats are durable.
    func persistInMemoryMessagesIfNeeded(model: AIModel, fileName: String, fileContent: String) {
        // Load existing persisted interactions to avoid duplicates
        let existing = logger.getAllInteractions(includeHidden: true)
        let existingResponses = existing.map { $0.response }
        // Walk through messages and look for AI responses that are not persisted yet
        for index in messages.indices {
            let msg = messages[index]
            guard !msg.isUser else { continue } // only consider AI messages (responses)
            let aiContent = msg.content
            // Skip if a persisted interaction already contains this response
            if existingResponses.contains(where: { $0.contains(aiContent) }) { continue }
            
            // Find the nearest previous user prompt (if any)
            var prompt: String = ""
            var j = index - 1
            while j >= 0 {
                if messages[j].isUser {
                    prompt = messages[j].content
                    break
                }
                j -= 1
            }
            
            // Log a minimal interaction (timestamps, tokens, truncation info are unknown here)
            let responseTime: TimeInterval = 0
            let tokensUsed = 0
            ])
            let interactionId = logger.logInteraction(
                model: model,
                fileName: fileName,
                prompt: prompt,
                fileContent: fileContent,
                truncatedContent: nil,
                truncationInfo: nil,
                response: aiContent,
                codeSuggestion: msg.code,
                tokensUsed: tokensUsed,
                responseTime: responseTime,
                error: nil,
                sessionId: currentSessionId,
            )
            var updated = msg
            updated.interactionId = interactionId
            messages[index] = updated
            
            // Update lastInteractionId so UI can attach quality scores if needed
            DispatchQueue.main.async {
                self.lastInteractionId = interactionId
            }
        }
    }
    
    // Estimate current file token usage
    func estimateFileTokens(_ content: String) -> Int {
        return estimateTokens(content)
    }
    
    /// Persists thumbs + optional note via `AIInteractionLogger`.
    func rateQuality(interactionId: String, score: AIQualityScorer.QualityScore, note: String? = nil) {
        let trimmedId = interactionId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else { return }
        guard let mapped = AIInteraction.QualityScore(rawValue: score.rawValue) else { return }
        logger.updateQualityFeedback(interactionId: trimmedId, score: mapped, note: note)
        qualityScorer.recordScore(interactionId: trimmedId, score: score)
    }
}


private extension AIManager {
        model: AIModel,
        policy: AIModel.RequestPolicy,
        truncationInfo: AIInteraction.TruncationInfo,
        usedRegionSlice: Bool,
        excerptTruncated: Bool,
        httpOutcome: String,
        httpDetail: String? = nil
        if policySystemMessage(for: policy) != nil {
        } else {
        }
        if truncationInfo.wasTruncated {
        } else {
        }
        if usedRegionSlice {
        }
        if excerptTruncated {
        }
    }

        truncationInfo: AIInteraction.TruncationInfo,
        usedRegionSlice: Bool,
        excerptTruncated: Bool,
        mlxUserPromptClamped: Bool,
        generateOutcome: String,
        generateDetail: String? = nil
        ]
        if truncationInfo.wasTruncated {
        }
        if usedRegionSlice {
        }
        if excerptTruncated {
        }
        if mlxUserPromptClamped {
        }
    }

        provider: AIProvider,
        modelId: String,
        truncationInfo: AIInteraction.TruncationInfo,
        httpOutcome: String,
        httpDetail: String? = nil
        if truncationInfo.wasTruncated {
        } else {
        }
        let tail = httpDetail ?? "provider=\(provider.rawValue) model=\(modelId)"
    }

        let detail: String? = success ? "tokens=\(tokenCount)" : errorDetail
        ])
    }
}

// Streaming delegate removed (OpenRouter streaming is no longer used).
