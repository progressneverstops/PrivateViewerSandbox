//
//  SurgicalBlockExtractor.swift
//  Private Viewer (iOS)
//
//  Extracts the minimum relevant block from a file for on-device Phi context,
//  then splices Phi's modified output back into the full original.
//
//  Strategy: keyword-match the user query against function/class/block signatures,
//  pull the best-scoring block ± `contextPadding` lines, return with line range
//  so the splice step knows exactly where to put the modified content back.
//

import Foundation

struct SurgicalExtraction {
    /// The slice of the file sent to the model (a subset of lines).
    let slice: String
    /// 0-based index of the first line in `slice` within the original file.
    let startLine: Int
    /// 0-based index of the last line in `slice` within the original file (inclusive).
    let endLine: Int
    /// True when the slice covers the whole file (extraction found no focused block).
    let isFullFile: Bool
}

struct SurgicalBlockExtractor {
    /// Lines of context to include before and after the matched block.
    static let contextPadding = 35

    /// Minimum file length (characters) before we bother with surgical extraction.
    /// Below this threshold the whole file fits comfortably in Phi's context anyway.
    static let triggerThreshold = 1800

    // MARK: - Public API

    /// Extract the most query-relevant block from `content`.
    /// Returns the full file as a single extraction when the file is small or no
    /// clear block anchor can be found.
    static func extract(from content: String, query: String) -> SurgicalExtraction {
        let lines = content.components(separatedBy: "\n")

        // Short file — skip extraction overhead.
        guard content.count >= triggerThreshold, lines.count > 10 else {
            return SurgicalExtraction(slice: content, startLine: 0,
                                      endLine: lines.count - 1, isFullFile: true)
        }

        let keywords = extractKeywords(from: query)
        let anchorLine = bestAnchorLine(in: lines, keywords: keywords)

        guard let anchor = anchorLine else {
            // No confident anchor — fall back to full file.
            return SurgicalExtraction(slice: content, startLine: 0,
                                      endLine: lines.count - 1, isFullFile: true)
        }

        // Walk backwards from anchor to find the block start (the opening signature line).
        let blockStart = blockOpeningLine(lines: lines, from: anchor)

        // Walk forward to find the matching block close.
        let blockEnd = blockClosingLine(lines: lines, from: blockStart)

        // Pad with surrounding context.
        let sliceStart = max(0, blockStart - contextPadding)
        let sliceEnd   = min(lines.count - 1, blockEnd + contextPadding)

        let slice = lines[sliceStart...sliceEnd].joined(separator: "\n")
        return SurgicalExtraction(slice: slice, startLine: sliceStart,
                                  endLine: sliceEnd, isFullFile: false)
    }

    /// Splice `modifiedSlice` back into `original`, replacing lines
    /// `extraction.startLine...extraction.endLine`.
    /// Returns the full file with the modification applied.
    static func splice(original: String, extraction: SurgicalExtraction,
                       modifiedSlice: String) -> String {
        guard !extraction.isFullFile else { return modifiedSlice }

        var lines = original.components(separatedBy: "\n")
        let replacementLines = modifiedSlice.components(separatedBy: "\n")

        let safeStart = min(extraction.startLine, lines.count)
        let safeEnd   = min(extraction.endLine, lines.count - 1)

        let removeCount = safeEnd - safeStart + 1
        lines.replaceSubrange(safeStart ..< (safeStart + removeCount), with: replacementLines)
        return lines.joined(separator: "\n")
    }

    // MARK: - Keyword extraction

    private static func extractKeywords(from query: String) -> [String] {
        // Strip punctuation, lowercase, drop short/common words.
        let stopWords: Set<String> = [
            "a", "an", "the", "to", "in", "of", "for", "and", "or", "is",
            "it", "i", "my", "me", "do", "can", "please", "add", "make",
            "update", "change", "fix", "help", "with", "this", "that",
            "how", "why", "what", "where", "when"
        ]
        return query
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !stopWords.contains($0) }
    }

    // MARK: - Block anchor search

    /// Returns the index of the line most likely to be the body of the block
    /// relevant to the query (highest keyword hit count).
    private static func bestAnchorLine(in lines: [String], keywords: [String]) -> Int? {
        guard !keywords.isEmpty else { return nil }

        // Score each line by how many query keywords it contains.
        var bestScore = 0
        var bestIdx: Int? = nil

        for (i, line) in lines.enumerated() {
            let lower = line.lowercased()
            // Give extra weight to block-header lines (func/class/var declarations).
            let isHeader = isBlockHeader(line)
            let hits = keywords.filter { lower.contains($0) }.count
            let score = hits * (isHeader ? 3 : 1)
            if score > bestScore {
                bestScore = score
                bestIdx = i
            }
        }

        // Require at least 1 keyword match on a header, or 2 matches anywhere.
        guard let idx = bestIdx else { return nil }
        let lower = lines[idx].lowercased()
        let hits = keywords.filter { lower.contains($0) }.count
        let isHeader = isBlockHeader(lines[idx])
        if isHeader && hits >= 1 { return idx }
        if hits >= 2 { return idx }
        return nil
    }

    // MARK: - Block boundary walkers

    /// Walk backward from `from` to find the nearest preceding block-header line.
    private static func blockOpeningLine(lines: [String], from index: Int) -> Int {
        var i = index
        while i > 0 {
            if isBlockHeader(lines[i]) { return i }
            i -= 1
        }
        return 0
    }

    /// Walk forward from `from` to find the line that closes the block (matched braces
    /// or end of indented section). Falls back to `from + 60` if no close is found.
    private static func blockClosingLine(lines: [String], from start: Int) -> Int {
        var depth = 0
        var foundOpen = false

        for i in start ..< lines.count {
            let opens  = lines[i].filter { $0 == "{" }.count
            let closes = lines[i].filter { $0 == "}" }.count
            depth += opens - closes
            if opens > 0 { foundOpen = true }
            if foundOpen && depth <= 0 { return i }
        }
        // No closing brace found — cap at 60 lines past start.
        return min(start + 60, lines.count - 1)
    }

    // MARK: - Helpers

    private static func isBlockHeader(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces).lowercased()
        // Swift / ObjC / JS / Python block headers
        let prefixes = ["func ", "class ", "struct ", "enum ", "extension ",
                        "var ", "let ", "def ", "function ", "const ", "async func",
                        "private func", "public func", "internal func",
                        "override func", "static func", "@objc func"]
        return prefixes.contains { t.hasPrefix($0) }
    }
}
