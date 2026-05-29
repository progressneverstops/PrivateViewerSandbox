//
//  TTSManager.swift
//  Private Viewer
//
//  Stub — TTS implementation removed for open-source release.
//

import Foundation
import AVFoundation
import SwiftUI

class TTSManager: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = TTSManager()

    @Published var isReading: Bool = false
    @Published var isPaused: Bool = false
    @Published var currentRate: Float = 0.5
    @Published var currentPitch: Float = 1.0
    @Published var currentVolume: Float = 1.0
    @Published var selectedVoice: AVSpeechSynthesisVoice?
    @Published var readingProgress: (current: Int, total: Int) = (0, 0)

    func startReading(entireDocument: Bool = true) async {}
    func readSelectedText() async {}
    func speakAssistantReply(_ raw: String) async {}
    func pause() {}
    func resume() {}
    func stop() {}
    func toggleReading(entireDocument: Bool = true) async {}
    func setRate(_ rate: Float) { currentRate = rate }
    func setPitch(_ pitch: Float) { currentPitch = pitch }
    func setVolume(_ volume: Float) { currentVolume = volume }
    func availableVoices() -> [AVSpeechSynthesisVoice] { [] }
}
