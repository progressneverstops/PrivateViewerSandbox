//
//  ConsoleLogView.swift
//  Private Viewer
//
//  Panel for JavaScript console output forwarded from WKWebView (log/warn/error).
//  Distinct from TerminalView / TerminalManager (sandboxed workspace shell).
//

import SwiftUI

/// Limits the log list by origin: bridged `console.*` vs Swift-native lines.
private enum ConsoleLogStreamFilter: String, CaseIterable {
    case all = "All"
    case javaScript = "JS"
    case native = "Native"
}

struct ConsoleLogView: View {
    @ObservedObject var logManager: ConsoleLogManager
    @State private var filterLevel: ConsoleLogLevel? = nil
    @State private var streamFilter: ConsoleLogStreamFilter = .all
    @State private var searchText: String = ""
    
    var filteredLogs: [ConsoleLogEntry] {
        var result = logManager.logs
        
        switch streamFilter {
        case .all:
            break
        case .javaScript:
            result = result.filter {
                $0.source == .javaScriptPreview
                    || $0.source == .javaScriptBrowser
                    || $0.source == .javaScriptContextAudit
            }
        case .native:
            result = result.filter { $0.source == .nativeSwift }
        }
        
        if let level = filterLevel {
            result = result.filter { $0.level == level }
        }
        
        if !searchText.isEmpty {
            result = result.filter { $0.message.localizedCaseInsensitiveContains(searchText) }
        }
        
        return result
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Preview web log header (JS console mirror — not Terminal)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: "text.bubble")
                        .foregroundColor(.green)
                    Text("Console")
                        .font(.headline)
                    Spacer()
                
                    HStack(spacing: 4) {
                        ForEach(ConsoleLogStreamFilter.allCases, id: \.self) { stream in
                            FilterButton(label: stream.rawValue, isSelected: streamFilter == stream) {
                                streamFilter = stream
                            }
                        }
                    }
                
                    // Filter buttons (level)
                    HStack(spacing: 4) {
                        FilterButton(label: "Lv·All", isSelected: filterLevel == nil) {
                            filterLevel = nil
                        }
                        FilterButton(label: "⚠️", isSelected: filterLevel == .warn) {
                            filterLevel = filterLevel == .warn ? nil : .warn
                        }
                        FilterButton(label: "❌", isSelected: filterLevel == .error) {
                            filterLevel = filterLevel == .error ? nil : .error
                        }
                    }

                    // Clear button
                    Button(action: {
                        logManager.clearLogs()
                    }) {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }
                    .padding(.leading, 8)

                    // Close button
                    Button(action: {
                        logManager.isConsoleVisible = false
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .padding(.leading, 4)
                }
                Text("JS = Preview + Browser + Governance sheet. Native = Swift (navigation, SceneKit, schemes). Terminal (⋯) is workspace shell.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGray5))
            
            // Search bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Filter logs...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(.caption, design: .monospaced))
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(uiColor: .systemGray6))
            
            Divider()
            
            // Log entries
            if filteredLogs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text(logManager.logs.isEmpty ? "No lines yet — open a page or trigger navigation" : "No matching logs")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(filteredLogs) { entry in
                                LogEntryRow(entry: entry)
                                    .id(entry.id)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    }
                    .background(Color(uiColor: .systemBackground))
                    .onChange(of: logManager.logs.count) { _ in
                        // Auto-scroll to bottom on new logs
                        if let lastLog = filteredLogs.last {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(lastLog.id, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            
            // Status bar
            HStack {
                Text("\(filteredLogs.count) entries")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                let errorCount = logManager.logs.filter { $0.level == .error }.count
                let warnCount = logManager.logs.filter { $0.level == .warn }.count
                
                if errorCount > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.red)
                        Text("\(errorCount)")
                    }
                    .font(.caption2)
                }
                
                if warnCount > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.yellow)
                        Text("\(warnCount)")
                    }
                    .font(.caption2)
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color(uiColor: .systemGray6))
        }
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: -5)
    }
}

struct LogEntryRow: View {
    let entry: ConsoleLogEntry
    
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            // Timestamp
            Text(entry.formattedTime)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 70, alignment: .leading)
            
            Text(entry.source.shortLabel)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(sourceBadgeBackground(entry.source))
                .foregroundColor(sourceBadgeForeground(entry.source))
                .cornerRadius(4)
                .frame(minWidth: 52, alignment: .center)
            
            // Level icon
            Image(systemName: entry.level.icon)
                .foregroundColor(entry.level.color)
                .font(.caption2)
                .frame(width: 16)
            
            // Message
            Text(entry.message)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(entry.level == .error ? .red : (entry.level == .warn ? .orange : .primary))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(
            entry.level == .error ? Color.red.opacity(0.1) :
            (entry.level == .warn ? Color.yellow.opacity(0.1) : Color.clear)
        )
        .cornerRadius(4)
    }
}

private func sourceBadgeBackground(_ source: ConsoleLogSource) -> Color {
    switch source {
    case .nativeSwift: return Color.purple.opacity(0.25)
    case .javaScriptContextAudit: return Color.orange.opacity(0.22)
    default: return Color.green.opacity(0.2)
    }
}

private func sourceBadgeForeground(_ source: ConsoleLogSource) -> Color {
    switch source {
    case .nativeSwift: return .purple
    case .javaScriptContextAudit: return .orange
    default: return .green
    }
}

struct FilterButton: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(isSelected ? Color.blue : Color(uiColor: .systemGray4))
                .foregroundColor(isSelected ? .white : .primary)
                .cornerRadius(4)
        }
    }
}

