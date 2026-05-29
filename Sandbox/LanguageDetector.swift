//
//  LanguageDetector.swift
//  Private Viewer
//
//  Detects programming language from file extension and content
//

import Foundation
import SwiftUI

enum CodeLanguage: String, CaseIterable {
    case c = "c"
    case ruby = "ruby"
    case python = "python"
    case kotlin = "kotlin"
    case csharp = "csharp"
    case r = "r"
    case dart = "dart"
    case go = "go"
    case cpp = "cpp"
    case rust = "rust"
    case swift = "swift"
    case javascript = "javascript"
    case typescript = "typescript"
    case html = "html"
    case css = "css"
    case jsx = "jsx"
    case json = "json"
    case markdown = "markdown"
    case mermaid = "mermaid"
    case plaintext = "plaintext"
    
    var highlightJSLanguage: String {
        switch self {
        case .csharp: return "csharp"
        case .cpp: return "cpp"
        case .jsx: return "javascript"
        case .swift: return "swift"
        default: return self.rawValue
        }
    }
    
    var displayName: String {
        switch self {
        case .csharp: return "C#"
        case .cpp: return "C++"
        case .jsx: return "JSX"
        case .typescript: return "TypeScript"
        case .javascript: return "JavaScript"
        case .swift: return "Swift"
        case .json: return "JSON"
        case .markdown: return "Markdown"
        case .plaintext: return "Plain Text"
        default: return rawValue.capitalized
        }
    }
}

class LanguageDetector {
    static func detectLanguage(fileName: String, content: String) -> CodeLanguage {
        // First check file extension
        let ext = (fileName as NSString).pathExtension.lowercased()
        
        // Extension-based detection
        switch ext {
        case "c": return .c
        case "rb": return .ruby
        case "py": return .python
        case "kt", "kts": return .kotlin
        case "cs": return .csharp
        case "r": return .r
        case "dart": return .dart
        case "go": return .go
        case "cpp", "cxx", "cc", "c++": return .cpp
        case "rs": return .rust
        case "swift": return .swift
        case "js": return .javascript
        case "ts": return .typescript
        case "jsx": return .jsx
        case "tsx": return .typescript
        case "html", "htm": return .html
        case "css": return .css
        case "json": return .json
        case "md", "markdown": return .markdown
        case "mmd", "mermaid": return .mermaid
        default: break
        }
        
        // Content-based detection for frameworks and special cases
        let lowerContent = content.lowercased()
        _ = content.components(separatedBy: .newlines)
        
        // Angular detection
        if lowerContent.contains("@angular/core") ||
           lowerContent.contains("from '@angular") ||
           lowerContent.contains("angular.module") ||
           lowerContent.contains("@angular/") {
            return .typescript // Highlight as TypeScript
        }
        
        // Vue detection
        if lowerContent.contains("vue.component") ||
           lowerContent.contains("from 'vue'") ||
           lowerContent.contains("from \"vue\"") ||
           (lowerContent.contains("export default") && lowerContent.contains("vue")) {
            return .javascript // Highlight as JavaScript
        }
        
        // Express detection
        if lowerContent.contains("require('express')") ||
           lowerContent.contains("require(\"express\")") ||
           lowerContent.contains("from 'express'") ||
           lowerContent.contains("from \"express\"") ||
           lowerContent.contains("express()") {
            return .javascript // Highlight as JavaScript
        }
        
        // Mermaid detection in HTML/text files
        if content.contains("```mermaid") ||
           content.contains("<script type=\"text/mermaid\">") ||
           content.contains("<script type='text/mermaid'>") ||
           (content.contains("graph") && (content.contains("-->") || content.contains("---"))) ||
           content.contains("sequenceDiagram") ||
           content.contains("classDiagram") ||
           content.contains("flowchart") ||
           content.contains("gantt") ||
           content.contains("pie") {
            // If it's an HTML file with Mermaid, keep HTML but note Mermaid presence
            if ext == "html" || ext == "htm" {
                return .html // Will handle Mermaid separately in HTMLWebView
            }
            return .mermaid
        }
        
        // JSX detection
        if content.contains("className=") ||
           content.contains("onClick=") ||
           content.contains("React.createElement") ||
           content.contains("ReactDOM.render") ||
           content.contains("ReactDOM.createRoot") {
            return .jsx
        }
        
        // TypeScript detection (type annotations, interfaces)
        if content.contains(": ") && (content.contains("interface ") || content.contains("type ") || content.contains("enum ")) {
            return .typescript
        }
        
        // Default fallback
        return .plaintext
    }
}

