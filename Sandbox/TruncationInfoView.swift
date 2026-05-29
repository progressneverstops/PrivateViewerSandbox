//
//  TruncationInfoView.swift
//  Private Viewer
//
//  Shows truncation details and visibility into what was kept/removed
//

import SwiftUI

struct TruncationInfoView: View {
    let truncationInfo: AIManager.TruncationInfo?
    
    var body: some View {
        if let info = truncationInfo, info.wasTruncated {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "scissors")
                        .foregroundColor(.orange)
                    Text("File Truncated")
                        .font(.caption)
                        .fontWeight(.semibold)
                }
                
                // Size comparison
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(formatSize(info.originalSize))
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sent to AI")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(formatSize(info.truncatedSize))
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    
                    Spacer()
                    
                    Text("\(Int(reductionPercentage(for: info)))% reduced")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
                
                Divider()
                
                // What was kept
                Text("Preserved Components:")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                
                VStack(alignment: .leading, spacing: 4) {
                    ComponentRow(
                        name: "Boundaries",
                        description: "Imports, exports, class definitions",
                        kept: info.keptBoundaries
                    )
                    ComponentRow(
                        name: "Centerpoint",
                        description: "Core logic, function signatures",
                        kept: info.keptCenterpoint
                    )
                    ComponentRow(
                        name: "Recent Context",
                        description: "Last 20% of file",
                        kept: info.keptRecentContext
                    )
                    ComponentRow(
                        name: "Dependencies",
                        description: "Critical imports and interfaces",
                        kept: info.keptDependencies
                    )
                }
                
                // Strategy
                HStack {
                    Text("Strategy:")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(info.strategy.capitalized)
                        .font(.caption2)
                        .fontWeight(.medium)
                }
            }
            .padding()
            .background(Color.orange.opacity(0.1))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.orange.opacity(0.3), lineWidth: 1)
            )
        } else if truncationInfo != nil {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("Full file sent (no truncation)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color.green.opacity(0.1))
            .cornerRadius(8)
        }
    }
    
    private func formatSize(_ bytes: Int) -> String {
        if bytes < 1024 {
            return "\(bytes) B"
        } else if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        } else {
            return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0))
        }
    }
    
    private func reductionPercentage(for info: AIManager.TruncationInfo) -> Double {
        return Double(info.originalSize - info.truncatedSize) / Double(info.originalSize) * 100
    }
}

struct ComponentRow: View {
    let name: String
    let description: String
    let kept: Bool
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: kept ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundColor(kept ? .green : .red)
                .font(.caption2)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.caption2)
                    .fontWeight(.medium)
                Text(description)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
}
