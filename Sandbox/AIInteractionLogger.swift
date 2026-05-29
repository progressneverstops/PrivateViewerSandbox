//
//  AIInteractionLogger.swift
//  Private Viewer
//
//  Logging infrastructure for interaction tracking.
//

import Foundation

final class AIInteractionLogger: ObservableObject {
    static let shared = AIInteractionLogger()

    struct SessionInfo: Identifiable {
        let id: String
        var name: String
        let date: Date
    }

    // MARK: - Public API (no-op stubs)

    @discardableResult
    func logInteraction(
        model: String = "",
        fileName: String? = nil,
        prompt: String = "",
        fileContent: String? = nil,
        truncatedContent: String? = nil,
        truncationInfo: [[String: Any]]? = nil,
        response: String = "",
        codeSuggestion: String? = nil,
        tokensUsed: Int? = nil,
        responseTime: TimeInterval? = nil,
        error: Error? = nil,
        sessionId: String? = nil
    ) -> String {
        UUID().uuidString
    }

    func getAllInteractions(includeHidden: Bool = false) -> [Any] { [] }

    func updateQualityFeedback(interactionId: String, score: AIInteraction.QualityScore, note: String?) {}
}
