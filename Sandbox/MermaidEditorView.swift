//
//  MermaidEditorView.swift
//  Private Viewer
//
//  Split-view editor for Mermaid diagrams with live preview
//

import SwiftUI

struct MermaidEditorView: View {
    let file: HTMLFile
    @StateObject private var fileManager = HTMLFileManager.shared
    @State private var mermaidCode: String = ""
    @State private var renderedHTML: String = ""
    @State private var isRendering = false
    @State private var previewFile: HTMLFile?
    
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                // Left: Editor
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Mermaid Diagram")
                            .font(.headline)
                        Spacer()
                        Button(action: saveMermaid) {
                            Label("Save", systemImage: "square.and.arrow.down")
                                .font(.caption)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .systemGray6))
                    
                    TextEditor(text: $mermaidCode)
                        .font(.system(.body, design: .monospaced))
                        .padding(8)
                        .onChange(of: mermaidCode) { _ in
                            renderMermaid()
                        }
                }
                .frame(width: geometry.size.width / 2)
                
                Divider()
                
                // Right: Preview
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Preview")
                            .font(.headline)
                        Spacer()
                        if isRendering {
                            ProgressView()
                                .scaleEffect(0.8)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .systemGray6))
                    
                    if let previewFile = previewFile {
                        HTMLWebView(
                            file: previewFile,
                            isReactEnabled: false,
                            errorMessage: .constant(nil)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Text("Enter Mermaid code to see preview")
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: geometry.size.width / 2)
            }
        }
        .onAppear {
            loadMermaidCode()
        }
    }
    
    private func loadMermaidCode() {
        guard let content = file.content else {
            mermaidCode = ""
            return
        }
        mermaidCode = content
        renderMermaid()
    }
    
    private func renderMermaid() {
        guard !mermaidCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            previewFile = nil
            return
        }
        
        isRendering = true
        
        // Use cached Mermaid if available, otherwise use CDN
        let cacheManager = CDNCacheManager.shared
        let mermaidCDN = "https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.min.js"
        
        let mermaidScript: String
        if let cachedMermaid = cacheManager.getCachedContent(mermaidCDN) {
            let escaped = cachedMermaid.replacingOccurrences(of: "</script>", with: "<\\/script>")
            mermaidScript = """
            <script>
            \(escaped)
            </script>
            """
        } else {
            mermaidScript = """
            <script src="\(mermaidCDN)"></script>
            """
        }
        
        // Create HTML wrapper with Mermaid
        let normalizedCode = normalizeMermaidCode(mermaidCode)
        let escapedCode = escapeHTML(normalizedCode)
        
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            \(mermaidScript)
            <style>
                * { margin: 0; padding: 0; box-sizing: border-box; }
                body { 
                    margin: 20px; 
                    font-family: -apple-system, BlinkMacSystemFont, sans-serif;
                    background: white;
                }
                #error {
                    display: none;
                    padding: 12px 14px;
                    border: 1px solid #f1c0c0;
                    background: #fff5f5;
                    color: #7a1a1a;
                    font-size: 13px;
                    border-radius: 8px;
                    margin-bottom: 12px;
                    white-space: pre-wrap;
                }
                pre.mermaid {
                    background: transparent;
                    border: none;
                    font-family: inherit;
                    white-space: pre-wrap;
                }
            </style>
        </head>
        <body>
            <div id="error"></div>
            <pre id="diagram" class="mermaid">\(escapedCode)</pre>
            <script>
                mermaid.initialize({
                    startOnLoad: false,
                    theme: 'default',
                    flowchart: { 
                        useMaxWidth: true, 
                        htmlLabels: true,
                        curve: 'basis',
                        defaultRenderer: 'elk'
                    },
                    securityLevel: 'loose',
                    logLevel: 'error'
                });
                
                (async () => {
                    const errorEl = document.getElementById('error');
                    const diagramEl = document.getElementById('diagram');
                    const code = diagramEl.textContent || '';
                    try {
                        await mermaid.parse(code);
                        await mermaid.run({ nodes: [diagramEl] });
                    } catch (e) {
                        const msg = (e && (e.str || e.message)) ? (e.str || e.message) : String(e);
                        let loc = '';
                        if (e && e.hash && e.hash.loc) {
                            const line = (e.hash.loc.first_line ?? 0) + 1;
                            const col = (e.hash.loc.first_column ?? 0) + 1;
                            loc = `\\nLine ${line}, Column ${col}`;
                        }
                        errorEl.textContent = `Mermaid syntax error: ${msg}${loc}`;
                        errorEl.style.display = 'block';
                    }
                })();
            </script>
        </body>
        </html>
        """
        
        renderedHTML = html
        
        // Create temporary HTML file for preview
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("mermaid_preview_\(UUID().uuidString).html")
        do {
            try renderedHTML.write(to: tempURL, atomically: true, encoding: .utf8)
            previewFile = HTMLFile(
                id: UUID(),
                fileName: "mermaid_preview.html",
                fileURL: tempURL,
                lastModified: Date(),
                isStarred: false,
                itemType: .file,
                parentPath: ""
            )
        } catch {
            print("Failed to create preview file: \(error)")
        }
        
        isRendering = false
    }
    
    private func saveMermaid() {
        // Save the mermaid code back to the file using file manager
        fileManager.updateFileContent(file: file, content: mermaidCode)
    }
    
    private func normalizeMermaidCode(_ code: String) -> String {
        let lines = code.components(separatedBy: .newlines)
        let starters = [
            "graph", "flowchart", "sequenceDiagram", "classDiagram", "stateDiagram",
            "stateDiagram-v2", "erDiagram", "journey", "gantt", "pie", "mindmap",
            "timeline", "sankey-beta", "quadrantChart", "block-beta", "gitGraph",
            "requirementDiagram", "c4context", "c4container", "c4component",
            "c4dynamic", "c4deployment", "xychart-beta", "packet", "architecture",
            "zenuml"
        ]
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("%%") { continue }
            let lower = trimmed.lowercased()
            for starter in starters {
                if lower.hasPrefix(starter.lowercased()) {
                    return code
                }
            }
            break
        }
        
        return "flowchart TD\n" + code
    }
    
    private func escapeHTML(_ text: String) -> String {
        var escaped = text
        escaped = escaped.replacingOccurrences(of: "&", with: "&amp;")
        escaped = escaped.replacingOccurrences(of: "<", with: "&lt;")
        escaped = escaped.replacingOccurrences(of: ">", with: "&gt;")
        return escaped
    }
}
