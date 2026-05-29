//
//  AIFeedbackSettings.swift
//  Private Viewer
//
//  Shared UserDefaults keys for AI Assistant + AI Studio (speak replies, etc.).
//

import Foundation

enum AIFeedbackSettings {
    /// When true, assistant replies are spoken automatically after generation (file Assistant + AI Studio Chat).
    static let speakRepliesEnabledKey = "AI.speakRepliesEnabled"
    
    /// When true, TTS controls remain visible after speech stops.
    static let showTTSControlsKey = "AI.showTTSControls"

    static var speakRepliesEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: speakRepliesEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: speakRepliesEnabledKey) }
    }
    
    static var showTTSControls: Bool {
        get { UserDefaults.standard.bool(forKey: showTTSControlsKey) }
        set { UserDefaults.standard.set(newValue, forKey: showTTSControlsKey) }
    }
}