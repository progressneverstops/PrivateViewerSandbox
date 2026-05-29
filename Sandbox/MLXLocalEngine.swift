//
//  MLXLocalEngine.swift
//  Private Viewer
//
//  Phase A: On-device Phi-3 inference via Apple MLX. Requires iOS 18+ and the MLX Swift package.
//

import Foundation

/// One in-flight `ModelContainer.perform` / `generate` at a time. Overlapping calls (e.g. chat + guided pipeline,
/// or back-to-back unstructured `Task`s) have been observed to crash MLX on device.
@available(iOS 18.0, *)
private actor MLXGenerateSerialGate {
    static let shared = MLXGenerateSerialGate()

    func run<T>(_ operation: () async throws -> T) async rethrows -> T {
        try await operation()
    }
}

#if canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon)
import Hub
import MLX
import MLXLLM
import MLXLMCommon
#endif

/// On-device inference engine (Phi-3 4-bit via MLX). Use when AIProvider is .local.
/// Requires: iOS 18+, MLX Swift package (mlx-swift-lm), network for first-time model download.
@available(iOS 18.0, *)
public final class MLXLocalEngine: Sendable {

    public static let shared = MLXLocalEngine()

    #if canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon)
    private nonisolated(unsafe) var modelContainer: ModelContainer?
    #else
    private var _modelContainerPlaceholder: Any?
    #endif

    /// Default max new tokens. Phi-3 total context is 2048 tokens; prompt + this must stay under that or MLX aborts/crashes.
    private static let defaultMaxGenTokens = 384

    /// Phi-3 fixed window; leave slack below hard failures in MLX when prompt+gen overlap.
    private static let phiContextTokenLimit = 2048

    /// Hard cap on the **user** portion (the big coding prompt from AIManager) before System/User/Assistant wrappers.
    /// Character cap alone is insufficient (HTML tokenizes badly); `generateSerialized` also enforces a **token** budget.
    public static let maxUserPromptCharacterBudget = 4_200

    /// When clamping, keep this many chars from the **start** (role + instructions) and fill the rest from the **end** (request + file tail).
    public static let clampHeadCharacterBudget = 1_200

    public var isReady: Bool {
        #if canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon)
        return modelContainer != nil
        #else
        return false
        #endif
    }

    public nonisolated(unsafe) var isLoading: Bool = false

    private init() {}

    /// Load Phi-3 4-bit model. Uses the Hub's offline mode when the model was previously downloaded
    /// to avoid network-triggered DownloadFailed crashes on flaky or cellular connections.
    /// Concurrent callers wait for an in-flight load instead of returning early with no model.
    public func loadModel(progress: @escaping (Double) -> Void) async throws {
        AIInferenceTrace.info("[MLXLocalEngine.loadModel] ⚙️ ENTER: isReady=\(isReady) isLoading=\(isLoading)")
        print("[MLXLocalEngine.loadModel] ⚙️ ENTER: isReady=\(isReady) isLoading=\(isLoading) iOS18=\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 18)")

        #if canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon)
        AIInferenceTrace.info("[MLXLocalEngine.loadModel] ✅ MLX packages FOUND - proceeding with load")
        print("[MLXLocalEngine.loadModel] ✅ MLX packages FOUND - proceeding with load")

        // Wait for any in-flight load to complete
        while isLoading {
            AIInferenceTrace.info("[MLXLocalEngine.loadModel] ⏳ Waiting for in-flight load...")
            print("[MLXLocalEngine.loadModel] ⏳ Waiting for in-flight load...")
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        // Skip if already loaded
        if modelContainer != nil {
            AIInferenceTrace.info("loadModel skip — model already in memory")
            return
        }

        isLoading = true

        defer {
            isLoading = false
            AIInferenceTrace.info("loadModel defer cleared isLoading")
        }

        MLX.Memory.cacheLimit = 20 * 1024 * 1024

        // Note: MLX Swift library configuration for Phi-3 Mini 4-bit quantized
        // Configuration: Phi-3.5 Mini 4-bit (mlx-community/Phi-3.5-mini-instruct-4bit)
        let config = LLMRegistry.phi3_5_4bit

        if UserDefaults.standard.bool(forKey: "phi3ModelDownloadedOnce") {
            // Step 5: Configure offline Hub with correct path structure: Caches/huggingface/hub/
            // HubApi expects models inside this path to follow naming: models--org--repo
            // So files should be at: .../huggingface/hub/models--mlx-community--Phi-3.5-mini-instruct-4bit/
            if let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let hubBasePath = cachesDir.appendingPathComponent("huggingface/hub")
                let offlineHub = HubApi(
                    downloadBase: hubBasePath,
                    useOfflineMode: true
                )
                do {
                    AIInferenceTrace.info("loadModel trying Hub offline (cached Phi-3) from: \(hubBasePath.path)")
                    print("[MLXLocalEngine.loadModel] 🏠 Trying offline mode from: \(hubBasePath.path)")
                    let container = try await LLMModelFactory.shared.loadContainer(
                        hub: offlineHub, configuration: config
                    ) { p in
                        DispatchQueue.main.async { progress(p.fractionCompleted) }
                    }
                    modelContainer = container
                    AIInferenceTrace.info("loadModel offline success")
                    print("[MLXLocalEngine.loadModel] ✅ Offline load successful from device cache")
                    return
                } catch {
                    AIInferenceTrace.error("loadModel offline failed: \(error.localizedDescription) — trying network")
                    print("[MLXLocalEngine.loadModel] ⚠️ Offline load failed: \(error.localizedDescription) — trying network")
                }
            }
        }

        AIInferenceTrace.info("[MLXLocalEngine.loadModel] 🔗 Loading model via Hub...")
        print("[MLXLocalEngine.loadModel] 🔗 Loading model via Hub...")
        let container = try await LLMModelFactory.shared.loadContainer(configuration: config) { p in
            DispatchQueue.main.async { progress(p.fractionCompleted) }
        }
        modelContainer = container

        // CRITICAL: Mark model as downloaded so next launch uses offline mode
        UserDefaults.standard.set(true, forKey: "phi3ModelDownloadedOnce")
        AIInferenceTrace.info("loadModel set phi3ModelDownloadedOnce flag for offline persistence")
        print("[MLXLocalEngine.loadModel] 💾 Set phi3ModelDownloadedOnce flag for offline persistence on next launch")

        AIInferenceTrace.info("[MLXLocalEngine.loadModel] ✅ Model loaded successfully isReady=\(isReady)")
        print("[MLXLocalEngine.loadModel] ✅ Model loaded successfully isReady=\(isReady)")
        #else
        let errorMsg = "[MLXLocalEngine.loadModel] ❌ ERROR: MLX packages NOT linked - canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon) failed"
        AIInferenceTrace.error(errorMsg)
        print(errorMsg)
        print("[MLXLocalEngine.loadModel] ❌ This means MLX Swift packages are not properly linked in the build")
        print("[MLXLocalEngine.loadModel] ❌ Solution: Add MLX dependencies to your Package.swift or Xcode project")
        throw MLXLocalEngineError.packageNotLinked
        #endif
    }

    /// Generate a single reply for the given prompt.
    /// Phi-3 has no chat template, so we tokenize a plain-text prompt directly
    /// (bypassing the processor's applyChatTemplate which would print a warning and fall back).
    public func generate(
        prompt: String,
        systemPrompt: String? = nil,
        maxNewTokens: Int? = nil,
        streamToken: ((String) -> Void)? = nil
    ) async throws -> String {
        AIInferenceTrace.info("[MLXLocalEngine.generate] 🎯 ENTER: isReady=\(isReady) promptLen=\(prompt.count)")
        print("[MLXLocalEngine.generate] 🎯 ENTER: isReady=\(isReady) promptLen=\(prompt.count)")

        #if canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon)
        AIInferenceTrace.info("[MLXLocalEngine.generate] ✅ MLX packages available, proceeding...")
        print("[MLXLocalEngine.generate] ✅ MLX packages available, proceeding...")

        do {
            let result = try await MLXGenerateSerialGate.shared.run {
                try await self.generateSerialized(
                    prompt: prompt,
                    systemPrompt: systemPrompt,
                    maxNewTokens: maxNewTokens,
                    streamToken: streamToken
                )
            }
            AIInferenceTrace.info("[MLXLocalEngine.generate] ✅ SUCCESS: generated \(result.count) chars")
            print("[MLXLocalEngine.generate] ✅ SUCCESS: generated \(result.count) chars")
            return result
        } catch {
            AIInferenceTrace.error("[MLXLocalEngine.generate] ❌ ERROR during generation: \(error)")
            print("[MLXLocalEngine.generate] ❌ ERROR during generation: \(error)")
            throw error
        }
        #else
        let errorMsg = "[MLXLocalEngine.generate] ❌ ERROR: MLX packages NOT linked"
        AIInferenceTrace.error(errorMsg)
        print(errorMsg)
        throw MLXLocalEngineError.packageNotLinked
        #endif
    }

    #if canImport(MLX) && canImport(MLXLLM) && canImport(MLXLMCommon)
    private func generateSerialized(
        prompt: String,
        systemPrompt: String?,
        maxNewTokens: Int?,
        streamToken: ((String) -> Void)?
    ) async throws -> String {
        guard let container = modelContainer else {
            AIInferenceTrace.error("generate aborted — model not loaded")
            throw MLXLocalEngineError.modelNotLoaded
        }

        let system = systemPrompt ?? "You are a helpful coding assistant. Be concise. When returning code, use fenced code blocks."
        let head = "System: \(system)\n\nUser: "
        let tail = "\n\nAssistant:"
        var userPart = prompt
        if userPart.count > Self.maxUserPromptCharacterBudget {
            let marker = "\n…[on-device: middle omitted — start + end preserved for Phi-3]…\n"
            let tailBudget = max(800, Self.maxUserPromptCharacterBudget - Self.clampHeadCharacterBudget - marker.count)
            let head = String(prompt.prefix(Self.clampHeadCharacterBudget))
            let tail = String(prompt.suffix(min(tailBudget, max(0, prompt.count - Self.clampHeadCharacterBudget))))
            userPart = head + marker + tail
            AIInferenceTrace.info("generate clamped user payload chars \(prompt.count)→\(userPart.count) cap=\(Self.maxUserPromptCharacterBudget) head=\(Self.clampHeadCharacterBudget) tailBudget=\(tailBudget)")
        }
        var combinedPrompt = head + userPart + tail
        let genCap = min(max(maxNewTokens ?? Self.defaultMaxGenTokens, 32), Self.defaultMaxGenTokens)
        AIInferenceTrace.info("generate start promptChars=\(combinedPrompt.count) maxGenTokens=\(genCap)")

        let output: String = try await container.perform { context in
            let maxPromptTokens = Self.phiContextTokenLimit - genCap - 64
            var tokens = context.tokenizer.encode(text: combinedPrompt)
            if tokens.count > maxPromptTokens {
                AIInferenceTrace.info("generate token precheck promptTokens=\(tokens.count) max=\(maxPromptTokens) — shrinking user payload")
                userPart = Self.shrinkUserPartForTokenBudget(
                    userPart: userPart,
                    head: head,
                    tail: tail,
                    maxPromptTokens: maxPromptTokens
                ) { context.tokenizer.encode(text: $0).count }
                combinedPrompt = head + userPart + tail
                tokens = context.tokenizer.encode(text: combinedPrompt)
                AIInferenceTrace.info("generate after shrink promptTokens=\(tokens.count) promptChars=\(combinedPrompt.count)")
            }
            let input = LMInput(tokens: MLXArray(tokens))
            let result = try MLXLMCommon.generate(
                input: input,
                parameters: GenerateParameters(temperature: 0.6),
                context: context
            ) { tokens in
                let decoded = context.tokenizer.decode(tokens: tokens)
                if let streamToken = streamToken {
                    DispatchQueue.main.async { streamToken(decoded) }
                }
                return tokens.count >= genCap ? .stop : .more
            }
            return context.tokenizer.decode(tokens: result.tokens)
        }
        // Return pooled GPU/Metal memory to the OS so WKWebView is less likely to lose its WebContent process under pressure.
        MLX.GPU.clearCache()
        AIInferenceTrace.info("generate done outputChars=\(output.count)")
        return output
    }

    /// Phi-3 crashes if `encode(prompt).count + maxGenTokens` exceeds ~2048. HTML/CSS tokenizes much worse than char count suggests.
    private static func shrinkUserPartForTokenBudget(
        userPart: String,
        head: String,
        tail: String,
        maxPromptTokens: Int,
        promptTokenCount: (String) -> Int
    ) -> String {
        let marker = "\n…[on-device: middle omitted — Phi-3 token limit]…\n"
        var u = userPart
        var combined = head + u + tail
        var n = promptTokenCount(combined)
        var iterations = 0
        while n > maxPromptTokens && u.count > 200 && iterations < 48 {
            iterations += 1
            let over = n - maxPromptTokens
            let drop = max(120, min(u.count / 3, over * 5))
            let targetLen = max(200, u.count - drop)
            if u.count > Self.clampHeadCharacterBudget + marker.count + 160 {
                let h = String(u.prefix(Self.clampHeadCharacterBudget))
                let tailBudget = max(160, targetLen - h.count - marker.count)
                let t = String(u.suffix(min(tailBudget, max(0, u.count - Self.clampHeadCharacterBudget))))
                u = h + marker + t
            } else {
                u = String(u.prefix(targetLen))
            }
            combined = head + u + tail
            n = promptTokenCount(combined)
        }
        if n > maxPromptTokens {
            u = String(u.prefix(min(180, u.count)))
            combined = head + u + tail
            n = promptTokenCount(combined)
        }
        if n > maxPromptTokens {
            u = "[context truncated for Phi-3 token limit]"
            combined = head + u + tail
        }
        return u
    }
    #endif
}

public enum MLXLocalEngineError: Error, LocalizedError {
    case packageNotLinked
    case modelNotLoaded

    public var errorDescription: String? {
        switch self {
        case .packageNotLinked:
            return "On-device inference requires the MLX Swift package. Add it in Xcode: File → Add Package Dependencies → https://github.com/ml-explore/mlx-swift-examples"
        case .modelNotLoaded:
            return "Model not loaded. Load the model first (e.g. tap “Load model” or open AI Assistant with On-Device selected)."
        }
    }
}
