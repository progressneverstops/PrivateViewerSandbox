//
//  ConsoleLogManager.swift
//  Private Viewer
//
//  Stores JavaScript console lines forwarded from WKWebView (Preview / in-app browser).
//  Not connected to TerminalManager — see TerminalView for workspace shell output.
//

import Foundation
import SwiftUI

/// Where a log line originated — avoids mixing WKWebView `console.log` bridge with Swift-side diagnostics.
enum ConsoleLogSource: String, CaseIterable {
    /// JavaScript in HTML preview (`HTMLWebView`).
    case javaScriptPreview = "WK"
    /// JavaScript in in-app browser tab (`BrowserWebView`).
    case javaScriptBrowser = "Browser"
    /// JavaScript in Governance Audit sheet (`ContextAuditWebView`).
    case javaScriptContextAudit = "Gov"
    /// Swift (navigation failures, native pipeline, SceneKit load, etc.).
    case nativeSwift = "Native"

    var shortLabel: String { rawValue }

    var detailLabel: String {
        switch self {
        case .javaScriptPreview: return "JavaScript · Preview"
        case .javaScriptBrowser: return "JavaScript · In-app browser"
        case .javaScriptContextAudit: return "JavaScript · Context Audit"
        case .nativeSwift: return "Native · Swift"
        }
    }
}

enum ConsoleLogLevel: String {
    case log = "LOG"
    case warn = "WARN"
    case error = "ERROR"
    case info = "INFO"
    
    var color: Color {
        switch self {
        case .log: return .primary
        case .warn: return .yellow
        case .error: return .red
        case .info: return .blue
        }
    }
    
    var icon: String {
        switch self {
        case .log: return "text.bubble"
        case .warn: return "exclamationmark.triangle.fill"
        case .error: return "xmark.circle.fill"
        case .info: return "info.circle.fill"
        }
    }
}

struct ConsoleLogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let level: ConsoleLogLevel
    let source: ConsoleLogSource
    let message: String
    
    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: timestamp)
    }
}

class ConsoleLogManager: ObservableObject {
    static let shared = ConsoleLogManager()
    
    @Published var logs: [ConsoleLogEntry] = []
    @Published var isConsoleVisible: Bool = false
    
    private let maxLogs = 500 // Prevent memory issues
    
    private init() {}
    
    func addLog(_ message: String, level: ConsoleLogLevel = .log, source: ConsoleLogSource = .javaScriptPreview) {
        DispatchQueue.main.async {
            let entry = ConsoleLogEntry(timestamp: Date(), level: level, source: source, message: message)
            self.logs.append(entry)
            
            // Trim old logs if exceeding max
            if self.logs.count > self.maxLogs {
                self.logs.removeFirst(self.logs.count - self.maxLogs)
            }
        }
    }
    
    func parseAndAddLog(_ rawMessage: String, source: ConsoleLogSource = .javaScriptPreview) {
        var level: ConsoleLogLevel = .log
        var message = rawMessage
        
        if rawMessage.hasPrefix("ERROR:") {
            level = .error
            message = String(rawMessage.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        } else if rawMessage.hasPrefix("WARN:") {
            level = .warn
            message = String(rawMessage.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        } else if rawMessage.hasPrefix("INFO:") {
            level = .info
            message = String(rawMessage.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        }
        
        addLog(message, level: level, source: source)
    }

    /// Swift-side line (navigation, scheme handler, etc.) — not from `console.log` bridge.
    func addNativeLog(_ message: String, level: ConsoleLogLevel = .log) {
        addLog(message, level: level, source: .nativeSwift)
    }
    
    func clearLogs() {
        DispatchQueue.main.async {
            self.logs.removeAll()
        }
    }
    
    func toggleConsole() {
        DispatchQueue.main.async {
            self.isConsoleVisible.toggle()
        }
    }
    
    func exportLogs() -> String {
        return logs.map { "[\($0.formattedTime)] [\($0.source.rawValue)] [\($0.level.rawValue)] \($0.message)" }.joined(separator: "\n")
    }
}

