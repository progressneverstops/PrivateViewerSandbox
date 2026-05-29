//
//  AIRatingFeedbackViews.swift
//  Private Viewer
//
//  Shared thumbs + optional note for AI Assistant and AI Studio.
//

import SwiftUI

/// Renders `<tool_call>…</tool_call>` fragments outside the main bubble (secondary background).
struct AIToolCalloutBox: View {
    let blocks: [String]

    var body: some View {
        if blocks.isEmpty { EmptyView() }
        else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Tool call", systemImage: "hammer.fill")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(block)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundColor(.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .tertiarySystemBackground))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.orange.opacity(0.35), lineWidth: 1)
                    )
                }
            }
        }
    }
}

struct AIRatingFeedbackRow: View {
    let interactionId: String
    @ObservedObject var logger: AIInteractionLogger

    @State private var selected: AIQualityScorer.QualityScore?
    @State private var noteDraft: String = ""
    @State private var showNoteField: Bool = false
    @State private var noteJustSaved: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How was this reply?")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                ratingChip(.good, emoji: "👍", title: "Good", subtitle: "Helpful")
                ratingChip(.review, emoji: "🔎", title: "Review", subtitle: "Unclear or risky")
                ratingChip(.poor, emoji: "👎", title: "Poor", subtitle: "Wrong or harmful")
            }

            if showNoteField || selected != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What went wrong? (optional)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("Add a short note…", text: $noteDraft, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    HStack(spacing: 12) {
                        Button("Save note") {
                            guard let s = selected else { return }
                            submit(score: s, note: noteDraft)
                            let impact = UIImpactFeedbackGenerator(style: .light)
                            impact.impactOccurred()
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            noteJustSaved = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                noteJustSaved = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selected == nil)

                        Button("Skip note") {
                            showNoteField = false
                            noteDraft = ""
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.caption)

                    if noteJustSaved {
                        Text("Note saved")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(12)
        .onAppear {
            if let iq = logger.interaction(forId: interactionId) {
                if let q = iq.qualityScore {
                    selected = AIQualityScorer.QualityScore(rawValue: q.rawValue)
                }
                if let n = iq.qualityNote, !n.isEmpty {
                    noteDraft = n
                    showNoteField = true
                }
            }
        }
    }

    private func ratingChip(_ score: AIQualityScorer.QualityScore, emoji: String, title: String, subtitle: String) -> some View {
        let isOn = selected == score
        return Button {
            selected = score
            showNoteField = true
            AIManager.shared.rateQuality(interactionId: interactionId, score: score, note: nil)
        } label: {
            VStack(alignment: .center, spacing: 4) {
                Text(emoji)
                    .font(.title2)
                Text(title)
                    .font(.caption)
                    .fontWeight(.semibold)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .background(isOn ? Color.blue.opacity(0.15) : Color(uiColor: .systemGray6))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isOn ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). \(subtitle)")
    }

    private func submit(score: AIQualityScorer.QualityScore, note: String?) {
        let id = interactionId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        AIManager.shared.rateQuality(interactionId: id, score: score, note: note)
    }
}
