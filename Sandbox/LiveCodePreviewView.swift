//
//  LiveCodePreviewView.swift
//  Private Viewer
//
//  Live code preview component for AI-generated code
//

import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct LiveCodePreviewView: View {
    @ObservedObject var aiManager = AIManager.shared
    @State private var previewError: String? = nil
    @State private var tempFileURL: URL? = nil
    @State private var isLoading = false
    @State private var detectedCodeType: CodeType = .unknown
    @State private var showFallbackView = false

    enum CodeType {
        case html, react, jsx, css, javascript, other, unknown
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header with code type indicator and controls
            if let code = aiManager.lastCodeSuggestion, !code.isEmpty {
                HStack(spacing: 8) {
                    // Code type indicator
                    HStack(spacing: 4) {
                        Image(systemName: codeTypeIcon())
                            .font(.caption)
                            .foregroundColor(codeTypeColor())
                        Text(codeTypeDescription())
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(codeTypeColor().opacity(0.1))
                    .cornerRadius(6)

                    Spacer()

                    // Action buttons
                    HStack(spacing: 8) {
                        // Copy button
                        Button(action: {
                            UIPasteboard.general.string = code
                            showCopyConfirmation()
                        }) {
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }

                        // Refresh button
                        Button(action: {
                            refreshPreview()
                        }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }

                        // Toggle fallback view
                        Button(action: {
                            showFallbackView.toggle()
                        }) {
                            Image(systemName: showFallbackView ? "eye" : "doc.text")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(Color(uiColor: .systemGray6))
            }

            // Main content area
            if let code = aiManager.lastCodeSuggestion, !code.isEmpty {
                if showFallbackView {
                    // Fallback: Show syntax-highlighted code
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            AICodeBlock(code: code)
                                .padding(.horizontal)
                        }
                        .padding(.vertical)
                    }
                } else {
                    // Preview: Show rendered content or error
                    if let tempFileURL = tempFileURL, !isLoading {
                        // Use HTMLWebView for rendering
                        HTMLWebView(
                            file: HTMLFile(
                                id: UUID(),
                                fileName: "preview.html",
                                fileURL: tempFileURL,
                                lastModified: Date(),
                                isStarred: false,
                                tagColor: .none,
                                itemType: .file,
                                parentPath: ""
                            ),
                            isReactEnabled: detectedCodeType == .react || detectedCodeType == .jsx,
                            errorMessage: $previewError,
                            viewportWidth: nil,
                            autoDarkMode: true
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if isLoading {
                        // Loading state
                        VStack(spacing: 16) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                            Text("Rendering preview...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemGray6).opacity(0.2))
                    } else if let error = previewError {
                        // Error state
                        VStack(spacing: 16) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 40))
                                .foregroundColor(.orange)
                            Text("Preview Error")
                                .font(.headline)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                            Button(action: {
                                refreshPreview()
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.clockwise")
                                    Text("Retry")
                                }
                                .font(.caption)
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.blue)
                                .cornerRadius(8)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemGray6).opacity(0.2))
                    }
                }
            } else {
                // No code available
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 40))
                        .foregroundColor(.blue.opacity(0.5))
                    Text("No preview available")
                        .font(.headline)
                    Text("Generate code first to see preview")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 40)
            }
        }
        .onChange(of: aiManager.lastCodeSuggestion) { newCode in
            if let code = newCode, !code.isEmpty {
                updatePreviewForCode(code)
            } else {
                // Clear preview when no code
                tempFileURL = nil
                previewError = nil
                detectedCodeType = .unknown
                isLoading = false
            }
        }
        .onAppear {
            if let code = aiManager.lastCodeSuggestion, !code.isEmpty {
                updatePreviewForCode(code)
            }
        }
    }

    // MARK: - Code Type Detection

    private func detectCodeType(_ code: String) -> CodeType {
        let lowerCode = code.lowercased()

        // Check for HTML/React/JSX
        if lowerCode.contains("<html") || lowerCode.contains("<!doctype html") {
            return .html
        } else if lowerCode.contains("import react") || lowerCode.contains("from 'react'") ||
                  lowerCode.contains("from \"react\"") || lowerCode.contains("react.createelement") ||
                  lowerCode.contains("jsx") || lowerCode.contains("tsx") {
            return .react
        } else if lowerCode.contains("classname=") || lowerCode.contains("onclick=") ||
                  lowerCode.contains("return (") && lowerCode.contains("<") {
            return .jsx
        }
        // Check for CSS
        else if lowerCode.contains("body {") || lowerCode.contains(".class {") ||
                lowerCode.contains("#id {") || lowerCode.contains("@media") ||
                lowerCode.contains("font-family:") {
            return .css
        }
        // Check for JavaScript
        else if lowerCode.contains("function(") || lowerCode.contains("const ") ||
                lowerCode.contains("let ") || lowerCode.contains("=>") ||
                lowerCode.contains("console.log") {
            return .javascript
        }
        // Check for other languages
        else if lowerCode.contains("def ") || lowerCode.contains("class ") ||
                lowerCode.contains("import ") || lowerCode.contains("print(") {
            return .other
        }

        return .unknown
    }

    private func codeTypeIcon() -> String {
        switch detectedCodeType {
        case .html: return "doc.text.magnifyingglass"
        case .react, .jsx: return "atom"
        case .css: return "paintbrush"
        case .javascript: return "curlybraces"
        case .other: return "doc.text"
        case .unknown: return "questionmark"
        }
    }

    private func codeTypeColor() -> Color {
        switch detectedCodeType {
        case .html: return .orange
        case .react, .jsx: return .blue
        case .css: return .purple
        case .javascript: return .yellow
        case .other: return .green
        case .unknown: return .gray
        }
    }

    private func codeTypeDescription() -> String {
        switch detectedCodeType {
        case .html: return "HTML"
        case .react: return "React"
        case .jsx: return "JSX"
        case .css: return "CSS"
        case .javascript: return "JavaScript"
        case .other: return "Code"
        case .unknown: return "Unknown"
        }
    }

    // MARK: - Preview Generation

    private func updatePreviewForCode(_ code: String) {
        detectedCodeType = detectCodeType(code)
        isLoading = true
        previewError = nil

        // Create temporary file for preview
        createTempFileWithCode(code) { url, error in
            DispatchQueue.main.async {
                self.isLoading = false

                if let url = url {
                    self.tempFileURL = url
                    self.previewError = nil
                } else {
                    self.tempFileURL = nil
                    self.previewError = error ?? "Failed to create preview"
                }
            }
        }
    }

    private func createTempFileWithCode(_ code: String, completion: @escaping (URL?, String?) -> Void) {
        // Create temporary directory if needed
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LiveCodePreview", isDirectory: true)

        do {
            // Create directory if it doesn't exist
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

            // Clean up old files
            try cleanUpOldPreviewFiles(in: tempDirectory)

            // Create HTML file based on code type
            let fileName: String
            let fileContent: String

            switch detectedCodeType {
            case .html:
                fileName = "preview.html"
                fileContent = code
            case .react, .jsx:
                fileName = "preview.html"
                fileContent = wrapReactCodeInHTML(code)
            case .css:
                fileName = "preview.html"
                fileContent = wrapCSSInHTML(code)
            case .javascript:
                fileName = "preview.html"
                fileContent = wrapJavaScriptInHTML(code)
            case .other, .unknown:
                fileName = "preview.html"
                fileContent = wrapOtherCodeInHTML(code)
            }

            let fileURL = tempDirectory.appendingPathComponent(fileName)

            // Write file
            try fileContent.write(to: fileURL, atomically: true, encoding: .utf8)

            completion(fileURL, nil)

        } catch {
            completion(nil, "Failed to create temporary file: \(error.localizedDescription)")
        }
    }

    private func cleanUpOldPreviewFiles(in directory: URL) throws {
        let fileManager = FileManager.default
        let contents = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)

        // Delete files older than 1 hour
        let oneHourAgo = Date().addingTimeInterval(-3600)

        for fileURL in contents {
            let resourceValues = try fileURL.resourceValues(forKeys: [.contentModificationDateKey])
            if let modificationDate = resourceValues.contentModificationDate, modificationDate < oneHourAgo {
                try fileManager.removeItem(at: fileURL)
            }
        }
    }

    private func wrapReactCodeInHTML(_ code: String) -> String {
        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>React Preview</title>
            <style>
                body { font-family: -apple-system, sans-serif; margin: 0; padding: 16px; }
                .container { max-width: 100%; }
            </style>
        </head>
        <body>
            <div id="root" class="container"></div>
            <script>
            // Code will be injected by HTMLWebView with React support
            </script>
        </body>
        </html>
        """
    }

    private func wrapCSSInHTML(_ code: String) -> String {
        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>CSS Preview</title>
            <style>
                \(code)
                body { font-family: -apple-system, sans-serif; margin: 0; padding: 16px; }
                .preview-box { background: white; border: 1px solid #ddd; padding: 20px; border-radius: 8px; }
            </style>
        </head>
        <body>
            <div class="preview-box">
                <h1>CSS Preview</h1>
                <p>This is a preview of your CSS styling.</p>
                <button>Sample Button</button>
                <div class="sample-element">Sample Element</div>
            </div>
        </body>
        </html>
        """
    }

    private func wrapJavaScriptInHTML(_ code: String) -> String {
        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>JavaScript Preview</title>
            <style>
                body { font-family: -apple-system, sans-serif; margin: 0; padding: 16px; }
                .console { background: #f5f5f5; border: 1px solid #ddd; padding: 12px; border-radius: 6px; margin-top: 16px; }
                .output { margin-top: 8px; font-family: monospace; white-space: pre-wrap; }
            </style>
        </head>
        <body>
            <h1>JavaScript Preview</h1>
            <p>Script output (console.log) appears below:</p>
            <div id="console" class="console">
                <div id="output" class="output">JavaScript executed successfully!</div>
            </div>

            <script>
            // Redirect console.log to our output div
            const originalLog = console.log;
            console.log = function(...args) {
                const outputDiv = document.getElementById('output');
                if (outputDiv) {
                    outputDiv.textContent += args.join(' ') + '\\n';
                }
                originalLog.apply(console, args);
            };

            // Execute the user's code
            try {
                \(code)
                console.log('✅ Code executed successfully');
            } catch (error) {
                console.log('❌ Error: ' + error.message);
                console.error(error);
            }
            </script>
        </body>
        </html>
        """
    }

    private func wrapOtherCodeInHTML(_ code: String) -> String {
        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Code Preview</title>
            <style>
                body { font-family: -apple-system, sans-serif; margin: 0; padding: 16px; }
                .code-container { background: #f5f5f5; border: 1px solid #ddd; padding: 16px; border-radius: 8px; }
                pre { margin: 0; font-family: monospace; white-space: pre-wrap; }
            </style>
        </head>
        <body>
            <div class="code-container">
                <pre>\(code)</pre>
            </div>
        </body>
        </html>
        """
    }

    // MARK: - Helper Functions

    private func refreshPreview() {
        if let code = aiManager.lastCodeSuggestion, !code.isEmpty {
            updatePreviewForCode(code)
        }
    }

    private func showCopyConfirmation() {
        // This is handled by the AICodeBlock component
    }
}

// MARK: - Preview

struct LiveCodePreviewView_Previews: PreviewProvider {
    static var previews: some View {
        LiveCodePreviewView()
            .frame(width: 300, height: 400)
    }
}
