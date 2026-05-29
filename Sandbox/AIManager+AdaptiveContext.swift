//
//  AIManager+AdaptiveContext.swift
//  Private Viewer
//
//  Adaptive context management with intelligent file handling
//  and multi-file relationship awareness
//

import Foundation

extension AIManager {
    
    /// Adaptive context management that considers file complexity and user intent
    /// - Parameters:
    ///   - fileName: Name of the primary file
    ///   - fileContent: Content of the primary file
    ///   - userQuery: User's request for context
    ///   - model: AI model being used
    /// - Returns: Optimized context for the specific interaction
    static func prepareAdaptiveContext(
        fileName: String,
        fileContent: String,
        userQuery: String,
        model: AIModel
    ) -> AdaptiveContextResult {
        
        let complexity = assessFileComplexity(fileContent, fileName: fileName)
        let intent = classifyUserIntent(userQuery)
        let budget = calculateAdaptiveBudget(model, complexity: complexity)
        
        var context = AdaptiveContextResult(
            primaryContent: fileContent,
            relatedFiles: [],
            contextBanner: nil,
            strategy: "unknown"
        )
        
        // Apply different strategies based on file type and intent
        if HTMLLocalContextSlicer.isHTMLFileName(fileName) {
            context = handleHTMLAdaptiveContext(
                fileName: fileName,
                fileContent: fileContent,
                userQuery: userQuery,
                complexity: complexity,
                budget: budget,
                intent: intent
            )
        } else {
            context = handleCodeAdaptiveContext(
                fileName: fileName,
                fileContent: fileContent,
                userQuery: userQuery,
                complexity: complexity,
                budget: budget,
                intent: intent
            )
        }
        
        // Apply semantic truncation if needed
        if context.primaryContent.utf16Count > budget.maxTokens {
            context.primaryContent = semanticTruncate(
                context.primaryContent,
                maxTokens: budget.maxTokens,
                fileName: fileName
            )
            context.strategy = "semantic-truncation"
        }
        
        return context
    }
    
    /// Handle HTML files with adaptive context strategies
    private static func handleHTMLAdaptiveContext(
        fileName: String,
        fileContent: String,
        userQuery: String,
        complexity: FileComplexity,
        budget: AdaptiveBudget,
        intent: UserIntent
    ) -> AdaptiveContextResult {
        
        // Use enhanced HTML slicing for complex files
        if complexity.isComplex && budget.isConstrained {
            let slicerResult = HTMLLocalContextSlicer.prepare(
                fileName: fileName,
                fileContent: fileContent,
                userQuery: userQuery
            )
            
            return AdaptiveContextResult(
                primaryContent: slicerResult.contentForTruncation,
                relatedFiles: findRelatedHTMLFiles(fileName, fileContent: fileContent),
                contextBanner: slicerResult.contextBanner,
                strategy: "enhanced-html-slicing"
            )
        }
        
        // For simple files or unconstrained budgets, use full content with semantic truncation
        return AdaptiveContextResult(
            primaryContent: fileContent,
            relatedFiles: findRelatedHTMLFiles(fileName, fileContent: fileContent),
            contextBanner: nil,
            strategy: "full-content"
        )
    }
    
    /// Handle code files with adaptive context strategies
    private static func handleCodeAdaptiveContext(
        fileName: String,
        fileContent: String,
        userQuery: String,
        complexity: FileComplexity,
        budget: AdaptiveBudget,
        intent: UserIntent
    ) -> AdaptiveContextResult {
        
        // For complex files with constrained budgets, use intelligent slicing
        if complexity.isComplex && budget.isConstrained {
            let structure = extractCodeStructure(fileContent, fileExt: (fileName as NSString).pathExtension.lowercased())
            
            var prioritizedContent = ""
            
            // Prioritize based on user intent
            switch intent {
            case .debugging:
                // Focus on error-prone areas and recent changes
                prioritizedContent = prioritizeDebuggingContent(structure, budget: budget)
                
            case .feature:
                // Focus on related functions and dependencies
                prioritizedContent = prioritizeFeatureContent(structure, budget: budget)
                
            case .refactor:
                // Focus on architecture and type definitions
                prioritizedContent = prioritizeRefactorContent(structure, budget: budget)
                
            case .general:
                // Balanced approach
                prioritizedContent = prioritizeGeneralContent(structure, budget: budget)
            }
            
            return AdaptiveContextResult(
                primaryContent: prioritizedContent,
                relatedFiles: findRelatedCodeFiles(fileName, fileContent: fileContent),
                contextBanner: generateCodeContextBanner(intent, complexity: complexity),
                strategy: "intelligent-code-slicing"
            )
        }
        
        // For simple files or unconstrained budgets, use full content
        return AdaptiveContextResult(
            primaryContent: fileContent,
            relatedFiles: findRelatedCodeFiles(fileName, fileContent: fileContent),
            contextBanner: nil,
            strategy: "full-content"
        )
    }
    
    /// Assess file complexity based on size, structure, and dependencies
    private static func assessFileComplexity(_ content: String, fileName: String) -> FileComplexity {
        let size = content.utf16Count
        let ext = (fileName as NSString).pathExtension.lowercased()
        
        // Base complexity on file size
        var complexityLevel: ComplexityLevel = .simple
        if size > 50000 { complexityLevel = .complex }
        else if size > 20000 { complexityLevel = .moderate }
        
        // Additional factors for code files
        var structuralComplexity = 0
        
        if ext == "html" || ext == "htm" {
            let htmlStructure = extractHTMLStructure(content)
            structuralComplexity += htmlStructure.cssBlocks.count * 2
            structuralComplexity += htmlStructure.scripts.count * 3
            structuralComplexity += htmlStructure.body != nil ? 1 : 0
        } else {
            let codeStructure = extractCodeStructure(content, fileExt: ext)
            structuralComplexity += codeStructure.imports.count
            structuralComplexity += codeStructure.typeDefinitions.count * 2
            structuralComplexity += codeStructure.functionDefinitions.count
        }
        
        // Adjust complexity based on structural complexity
        if structuralComplexity > 20 { complexityLevel = .complex }
        else if structuralComplexity > 10 { complexityLevel = .moderate }
        
        return FileComplexity(
            level: complexityLevel,
            size: size,
            structuralComplexity: structuralComplexity,
            hasMultipleRegions: structuralComplexity > 5
        )
    }
    
    /// Classify user intent for context optimization
    private static func classifyUserIntent(_ query: String) -> UserIntent {
        let lowerQuery = query.lowercased()
        
        if lowerQuery.contains("bug") || lowerQuery.contains("error") || lowerQuery.contains("fix") || 
           lowerQuery.contains("debug") || lowerQuery.contains("issue") {
            return .debugging
        }
        
        if lowerQuery.contains("add") || lowerQuery.contains("implement") || lowerQuery.contains("feature") ||
           lowerQuery.contains("create") || lowerQuery.contains("new") {
            return .feature
        }
        
        if lowerQuery.contains("refactor") || lowerQuery.contains("optimize") || lowerQuery.contains("clean") ||
           lowerQuery.contains("restructure") || lowerQuery.contains("architecture") {
            return .refactor
        }
        
        return .general
    }
    
    /// Calculate adaptive budget based on model capabilities and file complexity
    private static func calculateAdaptiveBudget(_ model: AIModel, complexity: FileComplexity) -> AdaptiveBudget {
        let baseBudget = model.maxFileContentTokens
        
        // Adjust budget based on complexity
        let adjustedBudget: Int
        switch complexity.level {
        case .simple:
            adjustedBudget = baseBudget
        case .moderate:
            adjustedBudget = Int(Double(baseBudget) * 0.8)
        case .complex:
            adjustedBudget = Int(Double(baseBudget) * 0.6)
        }
        
        // Check if budget is constrained
        let isConstrained = adjustedBudget < complexity.size
        
        return AdaptiveBudget(
            maxTokens: adjustedBudget,
            isConstrained: isConstrained,
            complexity: complexity.level
        )
    }
    
    /// Find related HTML files based on dependencies
    private static func findRelatedHTMLFiles(_ fileName: String, fileContent: String) -> [RelatedFile] {
        var related: [RelatedFile] = []
        
        // Extract external resource references
        let lowerContent = fileContent.lowercased()
        
        // Find CSS imports
        let cssRegex = NSRegularExpression(pattern: #"<link[^>]*href\s*=\s*["']([^"']+\.(css|scss))["'][^>]*>"#, options: [])
        cssRegex?.enumerateMatches(in: fileContent, options: [], range: NSRange(location: 0, length: fileContent.utf16Count)) { match, _, _ in
            if let range = match?.range(at: 1) {
                let path = String(fileContent[Range(range, in: fileContent)!])
                related.append(RelatedFile(
                    path: path,
                    type: .css,
                    relevance: 0.8
                ))
            }
        }
        
        // Find script imports
        let scriptRegex = NSRegularExpression(pattern: #"<script[^>]*src\s*=\s*["']([^"']+\.(js|ts))["'][^>]*>"#, options: [])
        scriptRegex?.enumerateMatches(in: fileContent, options: [], range: NSRange(location: 0, length: fileContent.utf16Count)) { match, _, _ in
            if let range = match?.range(at: 1) {
                let path = String(fileContent[Range(range, in: fileContent)!])
                related.append(RelatedFile(
                    path: path,
                    type: .javascript,
                    relevance: 0.9
                ))
            }
        }
        
        // Find image references
        let imgRegex = NSRegularExpression(pattern: #"<img[^>]*src\s*=\s*["']([^"']+\.(png|jpg|jpeg|gif|svg))["'][^>]*>"#, options: [])
        imgRegex?.enumerateMatches(in: fileContent, options: [], range: NSRange(location: 0, length: fileContent.utf16Count)) { match, _, _ in
            if let range = match?.range(at: 1) {
                let path = String(fileContent[Range(range, in: fileContent)!])
                related.append(RelatedFile(
                    path: path,
                    type: .asset,
                    relevance: 0.5
                ))
            }
        }
        
        return related
    }
    
    /// Find related code files based on dependencies
    private static func findRelatedCodeFiles(_ fileName: String, fileContent: String) -> [RelatedFile] {
        var related: [RelatedFile] = []
        let ext = (fileName as NSString).pathExtension.lowercased()
        
        // Extract import statements
        let lines = fileContent.split(separator: "\n")
        for line in lines {
            let trimmed = String(line).trimmingCharacters(in: .whitespaces)
            
            if trimmed.hasPrefix("import ") || trimmed.hasPrefix("#include ") || trimmed.hasPrefix("require ") {
                // Extract the imported file path
                let path = extractImportPath(from: trimmed, fileExt: ext)
                if !path.isEmpty {
                    related.append(RelatedFile(
                        path: path,
                        type: .dependency,
                        relevance: 0.9
                    ))
                }
            }
        }
        
        return related
    }
    
    /// Extract import path from import statement
    private static func extractImportPath(from statement: String, fileExt: String) -> String {
        // Simple extraction - can be enhanced based on language patterns
        if statement.hasPrefix("import ") {
            let components = statement.split(separator: " ")
            if components.count > 1 {
                return String(components[1]).trimmingCharacters(in: CharacterSet(charactersIn: "\"';"))
            }
        } else if statement.hasPrefix("#include ") {
            let components = statement.split(separator: " ")
            if components.count > 1 {
                return String(components[1]).trimmingCharacters(in: CharacterSet(charactersIn: "\"<>"))
            }
        }
        
        return ""
    }
    
    /// Generate context banner for code files
    private static func generateCodeContextBanner(_ intent: UserIntent, complexity: FileComplexity) -> String? {
        guard complexity.isComplex else { return nil }
        
        switch intent {
        case .debugging:
            return "[Adaptive Context: Focusing on error-prone areas and recent changes due to file complexity]"
        case .feature:
            return "[Adaptive Context: Prioritizing relevant functions and dependencies for feature implementation]"
        case .refactor:
            return "[Adaptive Context: Focusing on architecture and type definitions for refactoring]"
        case .general:
            return "[Adaptive Context: Using intelligent slicing to handle complex file structure]"
        }
    }
    
    /// Content prioritization strategies for different intents
    private static func prioritizeDebuggingContent(_ structure: CodeStructure, budget: AdaptiveBudget) -> String {
        var result = ""
        var usedTokens = 0
        
        // Prioritize recent changes (last 50 lines)
        let recentLines = structure.functionDefinitions.suffix(10)
        for funcDef in recentLines {
            if usedTokens + funcDef.utf16Count <= budget.maxTokens * 0.3 {
                result += funcDef + "\n\n"
                usedTokens += funcDef.utf16Count + 2
            }
        }
        
        // Prioritize error-prone areas (functions with complex logic)
        let complexFunctions = structure.functionDefinitions.filter { 
            $0.contains("if ") && $0.contains("else") || $0.contains("try ") && $0.contains("catch")
        }
        for funcDef in complexFunctions {
            if usedTokens + funcDef.utf16Count <= budget.maxTokens * 0.5 {
                result += funcDef + "\n\n"
                usedTokens += funcDef.utf16Count + 2
            }
        }
        
        // Add imports for context
        for importStmt in structure.imports.prefix(5) {
            if usedTokens + importStmt.utf16Count <= budget.maxTokens * 0.1 {
                result += importStmt + "\n"
                usedTokens += importStmt.utf16Count + 1
            }
        }
        
        return result
    }
    
    private static func prioritizeFeatureContent(_ structure: CodeStructure, budget: AdaptiveBudget) -> String {
        var result = ""
        var usedTokens = 0
        
        // Prioritize type definitions for new features
        for typeDef in structure.typeDefinitions {
            if usedTokens + typeDef.utf16Count <= budget.maxTokens * 0.3 {
                result += typeDef + "\n\n"
                usedTokens += typeDef.utf16Count + 2
            }
        }
        
        // Prioritize core functions
        for funcDef in structure.functionDefinitions.prefix(15) {
            if usedTokens + funcDef.utf16Count <= budget.maxTokens * 0.5 {
                result += funcDef + "\n\n"
                usedTokens += funcDef.utf16Count + 2
            }
        }
        
        // Add necessary imports
        for importStmt in structure.imports {
            if usedTokens + importStmt.utf16Count <= budget.maxTokens * 0.2 {
                result += importStmt + "\n"
                usedTokens += importStmt.utf16Count + 1
            }
        }
        
        return result
    }
    
    private static func prioritizeRefactorContent(_ structure: CodeStructure, budget: AdaptiveBudget) -> String {
        var result = ""
        var usedTokens = 0
        
        // Prioritize architecture (type definitions)
        for typeDef in structure.typeDefinitions {
            if usedTokens + typeDef.utf16Count <= budget.maxTokens * 0.4 {
                result += typeDef + "\n\n"
                usedTokens += typeDef.utf16Count + 2
            }
        }
        
        // Prioritize function signatures and interfaces
        for funcDef in structure.functionDefinitions.filter({
            $0.contains("protocol ") || $0.contains("interface ") || $0.contains("abstract ")
        }) {
            if usedTokens + funcDef.utf16Count <= budget.maxTokens * 0.3 {
                result += funcDef + "\n\n"
                usedTokens += funcDef.utf16Count + 2
            }
        }
        
        // Add imports for context
        for importStmt in structure.imports.prefix(5) {
            if usedTokens + importStmt.utf16Count <= budget.maxTokens * 0.1 {
                result += importStmt + "\n"
                usedTokens += importStmt.utf16Count + 1
            }
        }
        
        return result
    }
    
    private static func prioritizeGeneralContent(_ structure: CodeStructure, budget: AdaptiveBudget) -> String {
        var result = ""
        var usedTokens = 0
        
        // Balanced approach: imports, types, and functions
        for importStmt in structure.imports.prefix(5) {
            if usedTokens + importStmt.utf16Count <= budget.maxTokens * 0.15 {
                result += importStmt + "\n"
                usedTokens += importStmt.utf16Count + 1
            }
        }
        
        for typeDef in structure.typeDefinitions.prefix(5) {
            if usedTokens + typeDef.utf16Count <= budget.maxTokens * 0.25 {
                result += typeDef + "\n\n"
                usedTokens += typeDef.utf16Count + 2
            }
        }
        
        for funcDef in structure.functionDefinitions.prefix(10) {
            if usedTokens + funcDef.utf16Count <= budget.maxTokens * 0.6 {
                result += funcDef + "\n\n"
                usedTokens += funcDef.utf16Count + 2
            }
        }
        
        return result
    }
}

// MARK: - Supporting Types

/// Result of adaptive context preparation
struct AdaptiveContextResult {
    let primaryContent: String
    let relatedFiles: [RelatedFile]
    let contextBanner: String?
    let strategy: String
}

/// File complexity assessment
struct FileComplexity {
    let level: ComplexityLevel
    let size: Int
    let structuralComplexity: Int
    let hasMultipleRegions: Bool
    
    var isComplex: Bool { level == .complex }
    var isModerate: Bool { level == .moderate }
    var isSimple: Bool { level == .simple }
}

/// Complexity levels
enum ComplexityLevel {
    case simple
    case moderate
    case complex
}

/// User intent classification
enum UserIntent {
    case debugging
    case feature
    case refactor
    case general
}

/// Adaptive budget calculation
struct AdaptiveBudget {
    let maxTokens: Int
    let isConstrained: Bool
    let complexity: ComplexityLevel
}

/// Related file information
struct RelatedFile {
    let path: String
    let type: FileType
    let relevance: Double
}

/// File types for related files
enum FileType {
    case css
    case javascript
    case asset
    case dependency
    case unknown
}