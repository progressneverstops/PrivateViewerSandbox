//
//  VersionTrackingManager.swift
//  Private Viewer
//
//  Part A (Core): pseudo-git "Save Points" engine.
//  - Scans workspace files, computes fingerprints
//  - Creates snapshots (save points) stored in app sandbox
//  - Restores files from a snapshot
//

import Foundation
import CryptoKit

struct VTFileFingerprint: Codable, Hashable {
    let relativePath: String
    let sha256: String
    let modifiedAt: Date
    let size: Int
}

struct VTSnapshot: Codable, Identifiable {
    let id: String              // UUID string
    let createdAt: Date
    let name: String
    let rootDisplayName: String
    let files: [VTFileFingerprint]
}

enum VTChangeKind: String, Codable {
    case added
    case modified
    case deleted
    case unchanged
}

struct VTFileChange: Identifiable, Codable {
    let id: String              // relativePath
    let relativePath: String
    let kind: VTChangeKind
}

final class VersionTrackingManager {
    static let shared = VersionTrackingManager()
    
    private init() {}
    
    // MARK: - Public API
    
    /// Create a save point (snapshot) for the given workspace root.
    func createSnapshot(
        workspaceRoot: URL,
        rootDisplayName: String,
        name: String,
        allowedExtensions: Set<String>,
        completion: @escaping (Result<VTSnapshot, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .utility).async {
            do {
                let snapshotId = UUID().uuidString
                let createdAt = Date()
                
                let store = try self.storeDirectory(workspaceRoot: workspaceRoot)
                let snapshotDir = store.appendingPathComponent(snapshotId, isDirectory: true)
                try FileManager.default.createDirectory(at: snapshotDir, withIntermediateDirectories: true, attributes: nil)
                
                let files = try self.enumerateWorkspaceFiles(root: workspaceRoot, allowedExtensions: allowedExtensions)
                
                var fingerprints: [VTFileFingerprint] = []
                for fileURL in files {
                    let rel = self.relativePath(from: workspaceRoot, to: fileURL)
                    let (sha, size, mod) = try self.fingerprint(fileURL)
                    fingerprints.append(VTFileFingerprint(relativePath: rel, sha256: sha, modifiedAt: mod, size: size))
                    
                    // Copy file content into snapshot directory preserving subfolders
                    let destURL = snapshotDir.appendingPathComponent(rel)
                    try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.copyItem(at: fileURL, to: destURL)
                }
                
                let snapshot = VTSnapshot(
                    id: snapshotId,
                    createdAt: createdAt,
                    name: name.isEmpty ? "Save Point" : name,
                    rootDisplayName: rootDisplayName,
                    files: fingerprints.sorted(by: { $0.relativePath < $1.relativePath })
                )
                
                try self.writeSnapshotMetadata(snapshot, into: snapshotDir)
                try self.upsertSnapshotIndex(snapshot, workspaceRoot: workspaceRoot)
                
                DispatchQueue.main.async { completion(.success(snapshot)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }
    
    /// Compute file changes between current workspace and a snapshot.
    func computeChanges(
        workspaceRoot: URL,
        snapshot: VTSnapshot,
        allowedExtensions: Set<String>,
        completion: @escaping (Result<[VTFileChange], Error>) -> Void
    ) {
        DispatchQueue.global(qos: .utility).async {
            do {
                let currentFiles = try self.enumerateWorkspaceFiles(root: workspaceRoot, allowedExtensions: allowedExtensions)
                var currentMap: [String: VTFileFingerprint] = [:]
                for url in currentFiles {
                    let rel = self.relativePath(from: workspaceRoot, to: url)
                    let (sha, size, mod) = try self.fingerprint(url)
                    currentMap[rel] = VTFileFingerprint(relativePath: rel, sha256: sha, modifiedAt: mod, size: size)
                }
                
                let snapshotMap = Dictionary(uniqueKeysWithValues: snapshot.files.map { ($0.relativePath, $0) })
                
                var changes: [VTFileChange] = []
                
                // Added / modified / unchanged
                for (rel, cur) in currentMap {
                    if let prev = snapshotMap[rel] {
                        changes.append(VTFileChange(
                            id: rel,
                            relativePath: rel,
                            kind: (cur.sha256 == prev.sha256) ? .unchanged : .modified
                        ))
                    } else {
                        changes.append(VTFileChange(id: rel, relativePath: rel, kind: .added))
                    }
                }
                
                // Deleted
                for rel in snapshotMap.keys where currentMap[rel] == nil {
                    changes.append(VTFileChange(id: rel, relativePath: rel, kind: .deleted))
                }
                
                let ordered = changes.sorted { a, b in
                    if a.kind == b.kind { return a.relativePath < b.relativePath }
                    // show modified first, then added, then deleted, then unchanged
                    let rank: (VTChangeKind) -> Int = { kind in
                        switch kind {
                        case .modified: return 0
                        case .added: return 1
                        case .deleted: return 2
                        case .unchanged: return 3
                        }
                    }
                    return rank(a.kind) < rank(b.kind)
                }
                
                DispatchQueue.main.async { completion(.success(ordered)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }
    
    /// Restore a single file from a snapshot into the workspace root.
    /// - Important: For sandboxed workspaces, copying into `workspaceRoot` must run on the main thread
    ///   so security-scoped resource access matches where the app started folder access.
    func restoreFile(
        workspaceRoot: URL,
        snapshotId: String,
        relativePath: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        DispatchQueue.main.async {
            do {
                try self.copySnapshotFileToWorkspace(
                    workspaceRoot: workspaceRoot,
                    snapshotId: snapshotId,
                    relativePath: relativePath
                )
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    /// Restore multiple files from a snapshot into the workspace root (overwrites existing).
    func restoreFiles(
        workspaceRoot: URL,
        snapshotId: String,
        relativePaths: [String],
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        DispatchQueue.main.async {
            do {
                for rel in relativePaths {
                    try self.copySnapshotFileToWorkspace(
                        workspaceRoot: workspaceRoot,
                        snapshotId: snapshotId,
                        relativePath: rel
                    )
                }
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    private func copySnapshotFileToWorkspace(
        workspaceRoot: URL,
        snapshotId: String,
        relativePath: String
    ) throws {
        let store = try storeDirectory(workspaceRoot: workspaceRoot)
        let snapshotDir = store.appendingPathComponent(snapshotId, isDirectory: true)
        let source = snapshotDir.appendingPathComponent(relativePath)
        let dest = workspaceRoot.appendingPathComponent(relativePath)
        
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw NSError(domain: "VersionTracking", code: 404, userInfo: [NSLocalizedDescriptionKey: "Snapshot file not found: \(relativePath)"])
        }
        
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.copyItem(at: source, to: dest)
    }
    
    /// List snapshots (metadata only). Prefers workspace-local store, falls back to app-local.
    func listSnapshots(workspaceRoot: URL? = nil) -> [VTSnapshot] {
        (try? readSnapshotIndex(workspaceRoot: workspaceRoot)) ?? []
    }

    /// Resolved save point store location for the active workspace (or fallback app-local store).
    func resolvedStoreDirectoryPath(workspaceRoot: URL?) -> String {
        (try? storeDirectory(workspaceRoot: workspaceRoot)).map(\.path) ?? "Unavailable"
    }
    
    func snapshotDirectory(workspaceRoot: URL, snapshotId: String) -> URL? {
        guard let store = try? storeDirectory(workspaceRoot: workspaceRoot) else { return nil }
        return store.appendingPathComponent(snapshotId, isDirectory: true)
    }

    // MARK: - Internals

    private func storeDirectory(workspaceRoot: URL? = nil) throws -> URL {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let appLocalDir = docs.appendingPathComponent(".privateviewer_savepoints", isDirectory: true)

        // Preferred: save points live with the chosen workspace so they survive app uninstall.
        if let workspaceRoot {
            let workspaceDir = workspaceRoot.appendingPathComponent(".privateviewer_savepoints", isDirectory: true)
            do {
                if !fm.fileExists(atPath: workspaceDir.path) {
                    try fm.createDirectory(at: workspaceDir, withIntermediateDirectories: true, attributes: nil)
                }
                return workspaceDir
            } catch {
                // Fall through to app-local fallback below.
            }
        }

        if !fm.fileExists(atPath: appLocalDir.path) {
            try fm.createDirectory(at: appLocalDir, withIntermediateDirectories: true, attributes: nil)
        }
        return appLocalDir
    }
    
    private func enumerateWorkspaceFiles(root: URL, allowedExtensions: Set<String>) throws -> [URL] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        
        var results: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            let ext = url.pathExtension.lowercased()
            guard allowedExtensions.contains(ext) else { continue }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                results.append(url)
            }
        }
        return results
    }
    
    private func relativePath(from root: URL, to file: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        if filePath.hasPrefix(rootPath + "/") {
            return String(filePath.dropFirst(rootPath.count + 1))
        }
        return file.lastPathComponent
    }
    
    private func fingerprint(_ fileURL: URL) throws -> (sha256: String, size: Int, modifiedAt: Date) {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)
        let sha = digest.map { String(format: "%02x", $0) }.joined()
        
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? data.count
        let mod = (attrs[.modificationDate] as? Date) ?? Date()
        
        return (sha, size, mod)
    }
    
    private func writeSnapshotMetadata(_ snapshot: VTSnapshot, into snapshotDir: URL) throws {
        let url = snapshotDir.appendingPathComponent("snapshot.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: [.atomic])
    }
    
    private func snapshotIndexURL(workspaceRoot: URL? = nil) throws -> URL {
        try storeDirectory(workspaceRoot: workspaceRoot).appendingPathComponent("index.json")
    }
    
    private func readSnapshotIndex(workspaceRoot: URL? = nil) throws -> [VTSnapshot] {
        let url = try snapshotIndexURL(workspaceRoot: workspaceRoot)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([VTSnapshot].self, from: data)
    }
    
    private func upsertSnapshotIndex(_ snapshot: VTSnapshot, workspaceRoot: URL? = nil) throws {
        var snapshots = (try? readSnapshotIndex(workspaceRoot: workspaceRoot)) ?? []
        snapshots.removeAll(where: { $0.id == snapshot.id })
        snapshots.insert(snapshot, at: 0)
        
        let url = try snapshotIndexURL(workspaceRoot: workspaceRoot)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshots)
        try data.write(to: url, options: [.atomic])
    }
}


