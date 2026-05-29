//
//  AIBuildDiagnosticsSettings.swift
//  Private Viewer
//
//  Optional compiler / build log text appended to AI prompts (paste from Xcode, or macOS runner).
//

import Foundation

enum AIBuildDiagnosticsSettings {
    static let attachEnabledKey = "AI.buildDiagnostics.attachEnabled"
    static let pastedTextKey = "AI.buildDiagnostics.pastedText"
    /// Optional scheme for macOS `xcodebuild` when a `.xcodeproj` is present (no default).
    static let xcodeSchemeKey = "AI.buildDiagnostics.xcodeScheme"

    /// Max characters stored and sent (keeps prompts bounded).
    static let maxAttachedCharacters = 14_000

    static var attachEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: attachEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: attachEnabledKey) }
    }

    static var pastedText: String {
        get { UserDefaults.standard.string(forKey: pastedTextKey) ?? "" }
        set {
            let t = String(newValue.prefix(maxAttachedCharacters))
            UserDefaults.standard.set(t, forKey: pastedTextKey)
        }
    }

    static var xcodeScheme: String {
        get { UserDefaults.standard.string(forKey: xcodeSchemeKey) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: xcodeSchemeKey) }
    }

    static var hasContentToAttach: Bool {
        !pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
