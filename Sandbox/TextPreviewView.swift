//
//  TextPreviewView.swift
//  Private Viewer
//
//  Read-only preview for text-like files (md/txt/csv/tsv).
//

import SwiftUI

@available(iOS 16.0, *)
struct TextPreviewView: View {
    let file: HTMLFile
    
    // MARK: - State
    @State private var zoom: CGFloat = 1.0 // Allows user to enlarge text (0.5x‑2.0x)
    
    private var ext: String {
        (file.fileName as NSString).pathExtension.lowercased()
    }
    
    private var content: String {
        file.content ?? ""
    }
    
    /// Base font size for body text (17pt is the default iOS body font size)
    private var baseFontSize: CGFloat {
        17.0 * zoom
    }
    
    /// Print-style layout: max reading width ~8.5" @ 72dpi ≈ 612pt
    private var maxReadingWidth: CGFloat { 612 }
    
    @Environment(\.colorScheme) private var colorScheme
    
    /// Paper color adapts to light/dark mode
    private var paperColor: Color {
        colorScheme == .dark ? Color(white: 0.15) : Color.white
    }
    
    /// Background color for the surrounding area
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(uiColor: .systemGray6) : Color(uiColor: .systemGray5)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Zoom control – placed above the preview, similar to a print view toolbar
            Slider(value: $zoom, in: 0.5...2.0, step: 0.1) {
                Text("Zoom")
            } minimumValueLabel: {
                Text("0.5x")
            } maximumValueLabel: {
                Text("2.0x")
            }
            .padding(.horizontal)
            .padding(.top, 8)
            
            // Paper-like preview area
            ScrollView {
                VStack {
                    // Paper with margins (60pt sides ≈ 0.83" print margin)
                    VStack(alignment: .leading, spacing: 12) {
                        if ext == "md" || ext == "markdown" {
                            Text(.init(content))
                                .font(.system(size: baseFontSize))
                                .multilineTextAlignment(.leading)
                                .lineSpacing(baseFontSize * 0.4)
                                .foregroundColor(colorScheme == .dark ? .white : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(content)
                                .font(.system(size: baseFontSize, design: .monospaced))
                                .textSelection(.enabled)
                                .lineSpacing(baseFontSize * 0.5)
                                .foregroundColor(colorScheme == .dark ? .white : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 40)
                    .background(paperColor)
                    .cornerRadius(2)
                    .shadow(color: colorScheme == .dark ? .black.opacity(0.3) : .black.opacity(0.15), radius: 4, x: 0, y: 2)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: maxReadingWidth)
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
        }
        .background(backgroundColor)
    }
}
