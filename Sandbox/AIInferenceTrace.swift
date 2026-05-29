//
//  AIInferenceTrace.swift
//  Private Viewer
//
//  On-device MLX / Assistant debugging. Search Xcode console or Console.app for: PVAI
//  Subsystem: app bundle id, Category: AIInference
//

import Foundation
import OSLog

enum AIInferenceTrace {
    static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "PrivateViewer",
        category: "AIInference"
    )

    private static let tag = "PVAI"

    static func info(_ message: String) {
        logger.info("\(Self.tag, privacy: .public) \(message, privacy: .public)")
        #if DEBUG
        print("🔬 \(Self.tag) \(message)")
        #endif
    }

    static func error(_ message: String) {
        logger.error("\(Self.tag, privacy: .public) \(message, privacy: .public)")
        #if DEBUG
        print("🔴 \(Self.tag) \(message)")
        #endif
    }
}
