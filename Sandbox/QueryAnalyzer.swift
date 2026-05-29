//
//  QueryAnalyzer.swift
//  Private Viewer (iOS)
//
//  Open-source query analysis and context detection.
//  Replaces QueryAnalyzer functionality with simple, transparent keyword-based analysis.
//

import Foundation

struct QueryAnalyzer {
    /// Analyze query activation level (0.0 - 1.0)
    /// Simple keyword matching-based activation score
    static func activate(query: String) -> Double {
        let lowercased = query.lowercased()
        let words = lowercased.split(separator: " ").map(String.init)
        
        // Count technical keywords as activation indicator
        let technicalKeywords = [
            "code", "function", "class", "variable", "debug", "error",
            "algorithm", "data", "structure", "performance", "optimize",
            "swift", "python", "javascript", "typescript", "rust"
        ]
        
        let matches = words.filter { word in
            technicalKeywords.contains { keyword in
                word.contains(keyword)
            }
        }.count
        
        let activation = min(Double(matches) / Double(words.count + 1), 1.0)
        return activation
    }
    
    /// Categorize query domain based on keywords
    static func categorize(_ text: String) -> String {
        let lowercased = text.lowercased()
        
        // Simple keyword-based categorization
        if lowercased.contains("code") || lowercased.contains("function") || lowercased.contains("variable") {
            return "coding"
        } else if lowercased.contains("math") || lowercased.contains("algorithm") || lowercased.contains("compute") {
            return "math"
        } else if lowercased.contains("health") || lowercased.contains("medical") || lowercased.contains("disease") {
            return "healthcare"
        } else if lowercased.contains("write") || lowercased.contains("essay") || lowercased.contains("story") {
            return "writing"
        } else if lowercased.contains("research") || lowercased.contains("study") || lowercased.contains("analysis") {
            return "research"
        }
        
        return "general"
    }
    
    /// Get relevance threshold for domain
    static func threshold(for domain: String) -> Double {
        // Standard thresholds for different domains
        switch domain {
        case "coding":
            return 0.6
        case "math":
            return 0.7
        case "healthcare":
            return 0.8
        case "writing":
            return 0.5
        case "research":
            return 0.65
        default:
            return 0.5
        }
    }
    
    /// Extract keywords from text
    static func extractKeywords(from text: String) -> [String] {
        let words = text.lowercased()
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count > 3 }
        
        return Array(Set(words)).sorted()
    }
    
    // Keyword dictionaries for reference
    static let mathKeywords = [
        "algorithm", "calculation", "compute", "equation", "formula",
        "function", "integral", "matrix", "number", "probability",
        "solve", "theorem", "variable", "vector"
    ]
    
    static let codingKeywords = [
        "array", "boolean", "class", "code", "compile", "condition",
        "debug", "declare", "error", "exception", "function", "import",
        "interface", "iteration", "method", "module", "parameter",
        "protocol", "return", "syntax", "type", "variable"
    ]
    
    static let healthcareKeywords = [
        "diagnosis", "disease", "doctor", "drug", "health", "hospital",
        "medical", "medicine", "patient", "pharmacy", "surgery", "symptom",
        "treatment", "vaccine"
    ]
    
    static let writingKeywords = [
        "article", "author", "chapter", "character", "dialogue", "draft",
        "essay", "narrative", "paragraph", "plot", "prose", "story",
        "style", "summary", "thesis", "tone", "writing"
    ]
    
    static let researchKeywords = [
        "analysis", "conclusion", "data", "experiment", "finding",
        "hypothesis", "method", "observation", "paper", "research",
        "result", "study", "theory", "validation"
    ]
}
