//
//  EditorExportRegistry.swift
//  Private Viewer
//
//  Holds per-file export closures so the editor can serialize attachments.
//

import Foundation

final class EditorExportRegistry {
    static let shared = EditorExportRegistry()
    private var exporters: [UUID: () -> String] = [:]
    private var inserters: [UUID: (String) -> Void] = [:]
    private var undoers: [UUID: () -> Void] = [:]
    private var redoers: [UUID: () -> Void] = [:]
    private var canUndoers: [UUID: () -> Bool] = [:]
    private var canRedoers: [UUID: () -> Bool] = [:]
    private let lock = NSLock()

    /// Full-file snapshots before AI “Apply to editor” (and similar) overwrites, keyed by workspace+relative path.
    private var aiApplyUndoStacks: [String: [String]] = [:]
    private static let maxAIUndoDepth = 50

    private init() {}

    func register(fileId: UUID, exporter: @escaping () -> String) {
        lock.lock()
        exporters[fileId] = exporter
        lock.unlock()
    }

    func registerInserter(fileId: UUID, inserter: @escaping (String) -> Void) {
        lock.lock()
        inserters[fileId] = inserter
        lock.unlock()
    }

    func registerUndoRedo(fileId: UUID,
                          undo: @escaping () -> Void,
                          redo: @escaping () -> Void,
                          canUndo: @escaping () -> Bool,
                          canRedo: @escaping () -> Bool) {
        lock.lock()
        undoers[fileId] = undo
        redoers[fileId] = redo
        canUndoers[fileId] = canUndo
        canRedoers[fileId] = canRedo
        lock.unlock()
    }

    func unregister(fileId: UUID) {
        lock.lock()
        exporters.removeValue(forKey: fileId)
        inserters.removeValue(forKey: fileId)
        undoers.removeValue(forKey: fileId)
        redoers.removeValue(forKey: fileId)
        canUndoers.removeValue(forKey: fileId)
        canRedoers.removeValue(forKey: fileId)
        lock.unlock()
    }

    func export(for fileId: UUID) -> String? {
        lock.lock()
        let exporter = exporters[fileId]
        lock.unlock()
        return exporter?()
    }

    func insert(text: String, for fileId: UUID) {
        lock.lock()
        let inserter = inserters[fileId]
        lock.unlock()
        inserter?(text)
    }

    func undo(for fileId: UUID) {
        lock.lock()
        let undoer = undoers[fileId]
        lock.unlock()
        undoer?()
    }

    /// Prefer restoring a pre–AI-apply snapshot, then fall back to the native editor’s `UndoManager`.
    func undo(for file: HTMLFile) {
        let key = HTMLFileManager.shared.aiUndoStorageKey(for: file)
        if let previous = popAIApplyUndo(storageKey: key) {
            HTMLFileManager.shared.applyFileContentFromUndo(file: file, content: previous)
            return
        }
        undo(for: file.id)
    }

    func redo(for fileId: UUID) {
        lock.lock()
        let redoer = redoers[fileId]
        lock.unlock()
        redoer?()
    }

    func canUndo(for fileId: UUID) -> Bool {
        lock.lock()
        let can = canUndoers[fileId]
        lock.unlock()
        return can?() ?? false
    }

    func canUndo(for file: HTMLFile) -> Bool {
        let key = HTMLFileManager.shared.aiUndoStorageKey(for: file)
        if canAIApplyUndo(storageKey: key) { return true }
        return canUndo(for: file.id)
    }

    func canRedo(for fileId: UUID) -> Bool {
        lock.lock()
        let can = canRedoers[fileId]
        lock.unlock()
        return can?() ?? false
    }

    // MARK: - AI apply undo (full-file snapshots)

    func pushAIApplyUndo(storageKey: String, previousContent: String) {
        lock.lock()
        defer { lock.unlock() }
        var stack = aiApplyUndoStacks[storageKey] ?? []
        stack.append(previousContent)
        if stack.count > Self.maxAIUndoDepth {
            stack.removeFirst(stack.count - Self.maxAIUndoDepth)
        }
        aiApplyUndoStacks[storageKey] = stack
        persistAIUndoSnapshot(storageKey: storageKey, content: stack.last!)
    }

    func popAIApplyUndo(storageKey: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        var stack = aiApplyUndoStacks[storageKey] ?? []
        if !stack.isEmpty {
            let last = stack.removeLast()
            aiApplyUndoStacks[storageKey] = stack
            syncPersistedAIUndoSnapshot(storageKey: storageKey, stack: stack)
            return last
        }
        if let disk = loadPersistedAIUndoSnapshot(storageKey: storageKey) {
            clearPersistedAIUndoSnapshot(storageKey: storageKey)
            return disk
        }
        return nil
    }

    func canAIApplyUndo(storageKey: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if !(aiApplyUndoStacks[storageKey] ?? []).isEmpty { return true }
        return FileManager.default.fileExists(atPath: persistedAIUndoSnapshotURL(storageKey: storageKey).path)
    }

    private func aiUndoSnapshotsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("PrivateViewer/AI_Apply_Undo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func persistedAIUndoSnapshotURL(storageKey: String) -> URL {
        let data = Data(storageKey.utf8)
        let enc = data.base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        return aiUndoSnapshotsDirectory().appendingPathComponent("\(enc).txt")
    }

    private func persistAIUndoSnapshot(storageKey: String, content: String) {
        let url = persistedAIUndoSnapshotURL(storageKey: storageKey)
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            print("[EditorExportRegistry] Failed to persist AI undo snapshot: \(error.localizedDescription)")
        }
    }

    private func syncPersistedAIUndoSnapshot(storageKey: String, stack: [String]) {
        if let last = stack.last {
            persistAIUndoSnapshot(storageKey: storageKey, content: last)
        } else {
            clearPersistedAIUndoSnapshot(storageKey: storageKey)
        }
    }

    private func loadPersistedAIUndoSnapshot(storageKey: String) -> String? {
        let url = persistedAIUndoSnapshotURL(storageKey: storageKey)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func clearPersistedAIUndoSnapshot(storageKey: String) {
        let url = persistedAIUndoSnapshotURL(storageKey: storageKey)
        try? FileManager.default.removeItem(at: url)
    }
}
