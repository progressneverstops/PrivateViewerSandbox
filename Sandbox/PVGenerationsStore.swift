//
//  PVGenerationsStore.swift
//  Private Viewer
//
//  App-sandbox folder `pV-generations` for AI Studio committed outputs (text, markdown, images).
//

import Foundation

/// Sidecar metadata written next to a committed generation file (`*.pvmeta.json`).
struct PVGenerationMeta: Codable {
    let sessionId: String?
    let sourcePromptPreview: String
    let committedAt: Date
    let savedFileName: String
}
// Removed stray characters that caused syntax errors
enum PVGenerationsStore {
    static let folderName = "pV-generations"

    static var rootURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(folderName, isDirectory: true)
    }

    static func ensureFolder() throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    }

    /// Slug from first line of prompt for default filenames (safe ASCII, no path components).
    static func slugBaseName(from prompt: String, maxLen: Int = 48) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstLine = trimmed.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? trimmed
        var s = firstLine.lowercased()
        s = s.replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if s.isEmpty { s = "generation" }
        if s.count > maxLen {
            s = String(s.prefix(maxLen)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        }
        return s.isEmpty ? "generation" : s
    }

    /// Strips path components and dangerous characters from a user-provided file name.
    static func sanitizeFileName(_ name: String) -> String {
        var n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        n = (n as NSString).lastPathComponent
        n = n.replacingOccurrences(of: "..", with: "")
        let bad = CharacterSet(charactersIn: "/:\u{0}")
        n = String(n.unicodeScalars.filter { !bad.contains($0) })
        return n.isEmpty ? "untitled.txt" : n
    }

    /// Returns `name.ext`, `name-2.ext`, … avoiding collisions under `pV-generations`.
    static func uniqueFileURL(preferredFileName: String) -> URL {
        let base = sanitizeFileName(preferredFileName)
        let url = rootURL.appendingPathComponent(base)
        if !FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let ns = base as NSString
        let stem = ns.deletingPathExtension
        let ext = ns.pathExtension
        var n = 2
        while n < 10_000 {
            let candidate = ext.isEmpty ? "\(stem)-\(n)" : "\(stem)-\(n).\(ext)"
            let u = rootURL.appendingPathComponent(candidate)
            if !FileManager.default.fileExists(atPath: u.path) {
                return u
            }
            n += 1
        }
        return rootURL.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(8)).\(ext.isEmpty ? "txt" : ext)")
    }

    static func metaURL(forSavedFile saved: URL) -> URL {
        let dir = saved.deletingLastPathComponent()
        let base = saved.deletingPathExtension().lastPathComponent
        return dir.appendingPathComponent("\(base).pvmeta.json")
    }

    /// Writes UTF-8 text, sidecar metadata, and returns the file URL.
    static func commitText(
        _ text: String,
        preferredFileName: String,
        sourcePromptPreview: String,
        sessionId: String?
    ) throws -> URL {
        try ensureFolder()
        let dest = uniqueFileURL(preferredFileName: preferredFileName)
        try text.write(to: dest, atomically: true, encoding: .utf8)
        let meta = PVGenerationMeta(
            sessionId: sessionId,
            sourcePromptPreview: String(sourcePromptPreview.prefix(500)),
            committedAt: Date(),
            savedFileName: dest.lastPathComponent
        )
        let metaData = try JSONEncoder.pretty.encode(meta)
        try metaData.write(to: metaURL(forSavedFile: dest), options: .atomic)
        return dest
    }

    /// Writes binary data (e.g. PNG) with metadata.
    static func commitData(
        _ data: Data,
        preferredFileName: String,
        sourcePromptPreview: String,
        sessionId: String?
    ) throws -> URL {
        try ensureFolder()
        let dest = uniqueFileURL(preferredFileName: preferredFileName)
        try data.write(to: dest, options: .atomic)
        let meta = PVGenerationMeta(
            sessionId: sessionId,
            sourcePromptPreview: String(sourcePromptPreview.prefix(500)),
            committedAt: Date(),
            savedFileName: dest.lastPathComponent
        )
        let metaData = try JSONEncoder.pretty.encode(meta)
        try metaData.write(to: metaURL(forSavedFile: dest), options: .atomic)
        return dest
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}
