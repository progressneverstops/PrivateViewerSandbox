//
//  BuildDiagnosticsRunner.swift
//  Private Viewer
//
//  Appends real build/compiler output to model prompts. On iOS, paste from Xcode; on macOS,
//  can optionally run `swift build` / `xcodebuild` when the workspace root allows it.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

enum BuildDiagnosticsRunner {

    /// Text appended to the model payload (not shown as a separate chat bubble).
    static func augmentedPrompt(for userPrompt: String) -> String {
        guard AIBuildDiagnosticsSettings.attachEnabled else { return userPrompt }
        let raw = AIBuildDiagnosticsSettings.pastedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return userPrompt }
        let capped = String(raw.prefix(AIBuildDiagnosticsSettings.maxAttachedCharacters))
        return """
        \(userPrompt)

        ## Compiler / build diagnostics (user-provided)
        Use these real errors/warnings to fix code. Do not invent issues not listed here.

        ```text
        \(capped)
        ```
        """
    }

#if os(macOS)
    /// Run `swift build` in a directory containing `Package.swift`. Returns combined stdout+stderr.
    static func runSwiftBuild(packageRoot: URL) async -> Result<String, Error> {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: Self.syncSwiftBuild(packageRoot: packageRoot))
            }
        }
    }

    /// Run `xcodebuild -scheme … build` for a `.xcodeproj` directory. Requires non-empty scheme (see settings).
    static func runXcodeBuild(projectDir: URL, scheme: String) async -> Result<String, Error> {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: Self.syncXcodeBuild(projectDir: projectDir, scheme: scheme))
            }
        }
    }

    private static func syncSwiftBuild(packageRoot: URL) -> Result<String, Error> {
        let pkg = packageRoot.appendingPathComponent("Package.swift")
        guard FileManager.default.fileExists(atPath: pkg.path) else {
            return .failure(NSError(domain: "BuildDiagnostics", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No Package.swift in this folder."
            ]))
        }
        return runProcess(
            executable: "/usr/bin/env",
            arguments: ["swift", "build", "-v"],
            currentDirectoryURL: packageRoot
        )
    }

    private static func syncXcodeBuild(projectDir: URL, scheme: String) -> Result<String, Error> {
        let trimmed = scheme.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(domain: "BuildDiagnostics", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Set an Xcode scheme in AI → Build diagnostics."
            ]))
        }
        let projContents = try? FileManager.default.contentsOfDirectory(at: projectDir, includingPropertiesForKeys: nil)
        let hasProj = projContents?.contains { $0.pathExtension == "xcodeproj" } ?? false
        guard hasProj else {
            return .failure(NSError(domain: "BuildDiagnostics", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "No .xcodeproj in this workspace folder."
            ]))
        }
        return runProcess(
            executable: "/usr/bin/xcodebuild",
            arguments: ["-scheme", trimmed, "build", "-quiet"],
            currentDirectoryURL: projectDir
        )
    }

    private static func runProcess(executable: String, arguments: [String], currentDirectoryURL: URL) -> Result<String, Error> {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.currentDirectoryURL = currentDirectoryURL
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            return .failure(error)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? "(binary output)"
        if p.terminationStatus != 0 {
            return .success(text + "\n[exit code: \(p.terminationStatus)]")
        }
        return .success(text)
    }
#endif
}

// MARK: - SwiftUI (shared Assistant + Studio)

struct BuildDiagnosticsAttachmentSection: View {
    @State private var hostedMessage: String = ""
    @State private var isRunningHosted = false

    private var schemeBinding: Binding<String> {
        Binding(
            get: { AIBuildDiagnosticsSettings.xcodeScheme },
            set: { AIBuildDiagnosticsSettings.xcodeScheme = $0 }
        )
    }

    private var attachBinding: Binding<Bool> {
        Binding(
            get: { AIBuildDiagnosticsSettings.attachEnabled },
            set: { AIBuildDiagnosticsSettings.attachEnabled = $0 }
        )
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { AIBuildDiagnosticsSettings.pastedText },
            set: { AIBuildDiagnosticsSettings.pastedText = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: attachBinding) {
                Label("Attach build diagnostics to next AI request", systemImage: "hammer.fill")
                    .font(.caption)
            }

            Text("Paste Xcode Issue navigator or build log text. On iOS, builds cannot run inside the app—copy from Mac Xcode and paste here.")
                .font(.caption2)
                .foregroundColor(.secondary)

            TextEditor(text: textBinding)
                .frame(minHeight: 72, maxHeight: 140)
                .font(.caption.monospaced())
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

            HStack {
                Button("Paste from clipboard") {
#if canImport(UIKit)
                    if let s = UIPasteboard.general.string {
                        AIBuildDiagnosticsSettings.pastedText = String(s.prefix(AIBuildDiagnosticsSettings.maxAttachedCharacters))
                    }
#elseif os(macOS)
                    if let s = NSPasteboard.general.string(forType: .string) {
                        AIBuildDiagnosticsSettings.pastedText = String(s.prefix(AIBuildDiagnosticsSettings.maxAttachedCharacters))
                    }
#endif
                }
                .font(.caption)

                Button("Clear") {
                    AIBuildDiagnosticsSettings.pastedText = ""
                }
                .font(.caption)

                Spacer()
                Text("\(AIBuildDiagnosticsSettings.pastedText.count) / \(AIBuildDiagnosticsSettings.maxAttachedCharacters)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

#if os(macOS)
            macOSHostedControls(
                scheme: schemeBinding,
                hostedMessage: $hostedMessage,
                isRunning: $isRunningHosted,
                onAppend: { output in
                    AIBuildDiagnosticsSettings.pastedText = String(output.prefix(AIBuildDiagnosticsSettings.maxAttachedCharacters))
                }
            )
#endif
        }
        .padding(.vertical, 4)
    }

#if os(macOS)
    @ViewBuilder
    private func macOSHostedControls(
        scheme: Binding<String>,
        hostedMessage: Binding<String>,
        isRunning: Binding<Bool>,
        onAppend: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Xcode scheme (for xcodebuild)", text: scheme)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            HStack {
                Button("Run swift build (SPM)") {
                    runHosted(isRunning: isRunning, hostedMessage: hostedMessage, onAppend: onAppend) {
                        guard let root = HTMLFileManager.shared.workspaceRootURL else {
                            return .failure(NSError(domain: "BuildDiagnostics", code: 10, userInfo: [
                                NSLocalizedDescriptionKey: "Pick a workspace folder first."
                            ]))
                        }
                        return await BuildDiagnosticsRunner.runSwiftBuild(packageRoot: root)
                    }
                }
                .disabled(isRunning.wrappedValue)

                Button("Run xcodebuild") {
                    runHosted(isRunning: isRunning, hostedMessage: hostedMessage, onAppend: onAppend) {
                        guard let root = HTMLFileManager.shared.workspaceRootURL else {
                            return .failure(NSError(domain: "BuildDiagnostics", code: 10, userInfo: [
                                NSLocalizedDescriptionKey: "Pick a workspace folder first."
                            ]))
                        }
                        return await BuildDiagnosticsRunner.runXcodeBuild(projectDir: root, scheme: scheme.wrappedValue)
                    }
                }
                .disabled(isRunning.wrappedValue || scheme.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .font(.caption)
            if !hostedMessage.wrappedValue.isEmpty {
                Text(hostedMessage.wrappedValue)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func runHosted(
        isRunning: Binding<Bool>,
        hostedMessage: Binding<String>,
        onAppend: @escaping (String) -> Void,
        work: @escaping () async -> Result<String, Error>
    ) {
        isRunning.wrappedValue = true
        hostedMessage.wrappedValue = ""
        Task {
            let result = await work()
            await MainActor.run {
                isRunning.wrappedValue = false
                switch result {
                case .success(let out):
                    onAppend(out)
                    hostedMessage.wrappedValue = "Build finished — output pasted into diagnostics field."
                case .failure(let err):
                    hostedMessage.wrappedValue = err.localizedDescription
                }
            }
        }
    }
#endif
}
