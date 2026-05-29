//
//  HighlightJSEditor.swift
//  Private Viewer
//
//  Web-based syntax highlighting using Highlight.js CDN
//

import SwiftUI
import WebKit

struct HighlightJSEditor: UIViewRepresentable {
    @Binding var text: String
    let language: CodeLanguage
    
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        return webView
    }
    
    func updateUIView(_ webView: WKWebView, context: Context) {
        let html = generateHighlightedHTML(text: text, language: language)
        webView.loadHTMLString(html, baseURL: nil)
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, WKNavigationDelegate {
        var parent: HighlightJSEditor
        
        init(_ parent: HighlightJSEditor) {
            self.parent = parent
        }
    }
    
    private func generateHighlightedHTML(text: String, language: CodeLanguage) -> String {
        let escapedText = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
        
        // Use a dark theme for better visibility
        let theme = "github-dark"
        
        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, user-scalable=no">
            <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/styles/\(theme).min.css">
            <script src="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/highlight.min.js"></script>
            <style>
                * {
                    margin: 0;
                    padding: 0;
                    box-sizing: border-box;
                }
                body {
                    margin: 0;
                    padding: 16px;
                    font-family: -apple-system, 'Menlo', 'Monaco', 'Courier New', monospace;
                    font-size: 14px;
                    background: #0d1117;
                    color: #c9d1d9;
                    line-height: 1.6;
                    overflow-x: auto;
                }
                pre {
                    margin: 0;
                    padding: 0;
                    white-space: pre-wrap;
                    word-wrap: break-word;
                    overflow-wrap: break-word;
                }
                code {
                    font-family: -apple-system, 'Menlo', 'Monaco', 'Courier New', monospace;
                    font-size: 14px;
                }
                .hljs {
                    background: #0d1117 !important;
                    padding: 0;
                }
            </style>
        </head>
        <body>
            <pre><code class="language-\(language.highlightJSLanguage)">\(escapedText)</code></pre>
            <script>
                document.addEventListener('DOMContentLoaded', function() {
                    hljs.highlightAll();
                });
            </script>
        </body>
        </html>
        """
    }
}

