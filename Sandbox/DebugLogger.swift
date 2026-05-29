//
//  DebugLogger.swift
//  Private Viewer
//
//  DEBUG MODE: NDJSON logger to .cursor/debug.log
//

import Foundation
import os

enum DebugLogger {
    static let logPath = "/Users/jpro/brew-4.6.20/CODE/workspaces/MY TOOLS-r-N-d/private_viewer/.cursor/debug.log"
    static let sessionId = "debug-session"
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PrivateViewer", category: "debug")

    static func log(runId: String, hypothesisId: String, location: String, message: String, data: [String: Any] = [:]) {
        // NOTE: On a physical iPhone, the workspace path above is not writable.
        // Always emit a console line so we have runtime evidence in Xcode.
        let line = "[DBG][\(runId)][\(hypothesisId)] \(location) — \(message) data=\(data)"
        print(line)
        NSLog("%@", line)
        logger.info("\(line, privacy: .public)")

        #if targetEnvironment(simulator)
        let payload: [String: Any] = [
            "sessionId": sessionId,
            "runId": runId,
            "hypothesisId": hypothesisId,
            "location": location,
            "message": message,
            "data": data,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000)
        ]

        guard let json = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let line = String(data: json, encoding: .utf8) else {
            return
        }

        // Best-effort append; never crash.
        do {
            let url = URL(fileURLWithPath: logPath)
            if !FileManager.default.fileExists(atPath: url.path) {
                try "".write(to: url, atomically: true, encoding: .utf8)
            }
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            if let data = (line + "\n").data(using: .utf8) {
                try handle.write(contentsOf: data)
            }
            try handle.close()
        } catch {
            // ignore
        }
        #endif
    }
}

