//
//  AIManager+SemanticTruncation.swift
//  Private Viewer
//
//  Enhanced semantic truncation for context window management
//  Preserves code structure, dependencies, and semantic boundaries
//

import Foundation

extension AIManager {
    
    /// Enhanced semantic truncation that preserves code structure and relationships
    /// - Parameters:
    ///   - content: Original file content
    ///   - maxTokens: Maximum allowed tokens
    ///   - fileName: File name for context-aware processing
    /// - Returns: Truncated content with preserved structure
    static func semanticTruncate(_ content: String, maxTokens: Int, fileName: String) -> String {
        guard content.utf16Count > maxTokens else { return content }
        
        let ext = (fileName as NSString).pathExtension.lowercased()
        let isHTML = ext == "html" || ext == "htm"
        
        if isHTML {
            return semanticTruncateHTML(content, maxTokens: maxTokens)
        } else {
            return semanticTruncateCode(content, maxTokens: maxTokens, fileExt: ext)
        }
    }
    
    /// HTML-specific semantic truncation with region preservation
    private static func semanticTruncateHTML(_ content: String, maxTokens: Int) -> String {
        let structure = extractHTMLStructure(content)
        let budget = allocateHTMLTokenBudget(maxTokens)
        
        // Priority order: 1) Head metadata, 2) CSS, 3) Body structure, 4) Scripts
        var result = ""
        var usedTokens = 0
        
        // 1. Preserve head metadata (DOCTYPE, title, meta tags)
        if let head = structure.head, usedTokens + head.utf16Count <= budget.boundaries {
            result += head + "\n"
            usedTokens += head.utf16Count
        }
        
        // 2. Preserve CSS blocks
        for css in structure.cssBlocks {
            if usedTokens + css.utf16Count <= budget.boundaries {
                result += "<style>\n" + css + "\n</style>\n"
                usedTokens += css.utf16Count + 20 // Add style tag overhead
            } else {
                break
            }
        }
        
        // 3. Preserve body structure (semantic elements)
        if let body = structure.body, usedTokens + body.utf16Count <= budget.centerpoint {
            result += body
            usedTokens += body.utf16Count
        }
        
        // 4. Preserve most relevant scripts
        for script in structure.scripts {
            if usedTokens + script.utf16Count <= budget.dependencies {
                result += "<script>\n" + script + "\n</script>\n"
                usedTokens += script.utf16Count + 20 // Add script tag overhead
            } else {
                break
            }
        }
        
        return result
    }
    
    /// Code-specific semantic truncation with boundary preservation
    private static func semanticTruncateCode(_ content: String, maxTokens: Int, fileExt: String) -> String {
        let structure = extractCodeStructure(content, fileExt: fileExt)
        let budget = allocateCodeTokenBudget(maxTokens)
        
        var result = ""
        var usedTokens = 0
        
        // 1. Preserve imports/dependencies
        for importStmt in structure.imports {
            if usedTokens + importStmt.utf16Count <= budget.boundaries {
                result += importStmt + "\n"
                usedTokens += importStmt.utf16Count + 1
            } else {
                break
            }
        }
        
        // 2. Preserve class/struct definitions
        for typeDef in structure.typeDefinitions {
            if usedTokens + typeDef.utf16Count <= budget.boundaries {
                result += typeDef + "\n\n"
                usedTokens += typeDef.utf16Count + 2
            } else {
                break
            }
        }
        
        // 3. Preserve core functions (centerpoint)
        for funcDef in structure.functionDefinitions {
            if usedTokens + funcDef.utf16Count <= budget.centerpoint {
                result += funcDef + "\n\n"
                usedTokens += funcDef.utf16Count + 2
            } else {
                break
            }
        }
        
        // 4. Preserve recent context
        let recentLines = content.split(separator: "\n").suffix(50)
        for line in recentLines {
            if usedTokens + line.utf16Count <= budget.recentContext {
                result += line + "\n"
                usedTokens += line.utf16Count + 1
            } else {
                break
            }
        }
        
        return result
    }
    
    /// Extract HTML structure for semantic truncation
    private static func extractHTMLStructure(_ content: String) -> HTMLStructure {
        let lower = content.lowercased()
        var structure = HTMLStructure()
        
        // Extract DOCTYPE and head
        if let doctypeRange = lower.range(of: "<!doctype", options: .caseInsensitive) {
            if let headEnd = lower.range(of: "</head>", options: .caseInsensitive) {
                structure.head = String(content[doctypeRange.lowerBound..<headEnd.upperBound])
            }
        }
        
        // Extract CSS blocks
        var search = content.startIndex..<content.endIndex
        while let styleOpen = lower.range(of: "<style", range: search) {
            guard let styleGT = content.range(of: ">", range: styleOpen.upperBound..<content.endIndex) else { break }
            guard let styleClose = lower.range(of: "</style>", range: styleGT.upperBound..<content.endIndex) else { break }
            let cssContent = String(content[styleGT.upperBound..<styleClose.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !cssContent.isEmpty {
                structure.cssBlocks.append(cssContent)
            }
            search = styleClose.upperBound..<content.endIndex
        }
        
        // Extract body content
        if let bodyOpen = lower.range(of: "<body") {
            guard let bodyGT = content.range(of: ">", range: bodyOpen.upperBound..<content.endIndex) else { return structure }
            guard let bodyClose = lower.range(of: "</body>", range: bodyGT.upperBound..<content.endIndex) else { return structure }
            structure.body = String(content[bodyGT.upperBound..<bodyClose.lowerBound])
        }
        
        // Extract script blocks
        var scriptSearch = content.startIndex..<content.endIndex
        while let scriptOpen = lower.range(of: "<script", range: scriptSearch) {
            guard let scriptGT = content.range(of: ">", range: scriptOpen.upperBound..<content.endIndex) else { break }
            let scriptTag = String(content[scriptOpen.lowerBound..<scriptGT.upperBound])
            if scriptTag.range(of: #"\bsrc\s*="#, options: .regularExpression) != nil {
                scriptSearch = scriptGT.upperBound..<content.endIndex
                continue
            }
            guard let scriptClose = lower.range(of: "</script>", range: scriptGT.upperBound..<content.endIndex) else { break }
            let scriptContent = String(content[scriptGT.upperBound..<scriptClose.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !scriptContent.isEmpty {
                structure.scripts.append(scriptContent)
            }
            scriptSearch = scriptClose.upperBound..<content.endIndex
        }
        
        return structure
    }
    
    /// Extract code structure for semantic truncation
    private static func extractCodeStructure(_ content: String, fileExt: String) -> CodeStructure {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        var structure = CodeStructure()
        
        var inImportBlock = false
        var inTypeDefinition = false
        var currentType = ""
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            // Import statements
            if trimmed.hasPrefix("import ") || trimmed.hasPrefix("#include ") || trimmed.hasPrefix("require ") {
                structure.imports.append(String(line))
                inImportBlock = true
            } else if inImportBlock && (trimmed.isEmpty || trimmed.hasPrefix("//") || trimmed.hasPrefix("#")) {
                continue
            } else {
                inImportBlock = false
            }
            
            // Class/struct/enum definitions
            if trimmed.hasPrefix("class ") || trimmed.hasPrefix("struct ") || trimmed.hasPrefix("enum ") || 
               trimmed.hasPrefix("interface ") || trimmed.hasPrefix("typealias ") {
                inTypeDefinition = true
                currentType = String(line)
                structure.typeDefinitions.append(currentType)
            } else if inTypeDefinition {
                if trimmed.isEmpty || trimmed.hasPrefix("}") || trimmed.hasPrefix("//") {
                    inTypeDefinition = false
                    currentType = ""
                } else {
                    currentType += "\n" + String(line)
                    if structure.typeDefinitions.last != nil {
                        structure.typeDefinitions[structure.typeDefinitions.count - 1] = currentType
                    }
                }
            }
            
            // Function definitions
            if (trimmed.hasPrefix("func ") || trimmed.hasPrefix("function ") || trimmed.hasPrefix("def ") || 
                trimmed.hasPrefix("const ") || trimmed.hasPrefix("let ") || trimmed.hasPrefix("var ")) &&
                !trimmed.hasPrefix("//") && !trimmed.hasPrefix("*") {
                structure.functionDefinitions.append(String(line))
            }
        }
        
        return structure
    }
    
    /// Allocate token budget for different content regions
    private static func allocateHTMLTokenBudget(_ maxTokens: Int) -> TokenBudget {
        let boundaries = Int(Double(maxTokens) * 0.1)    // 10% for metadata
        let centerpoint = Int(Double(maxTokens) * 0.2)   // 20% for core content
        let dependencies = Int(Double(maxTokens) * 0.1)  // 10% for scripts
        let recentContext = Int(Double(maxTokens) * 0.2) // 20% for recent changes
        
        return TokenBudget(
            boundaries: boundaries,
            centerpoint: centerpoint,
            dependencies: dependencies,
            recentContext: recentContext
        )
    }
    
    /// Allocate token budget for code files
    private static func allocateCodeTokenBudget(_ maxTokens: Int) -> TokenBudget {
        let boundaries = Int(Double(maxTokens) * 0.1)    // 10% for imports
        let centerpoint = Int(Double(maxTokens) * 0.2)   // 20% for core functions
        let dependencies = Int(Double(maxTokens) * 0.1)  // 10% for type definitions
        let recentContext = Int(Double(maxTokens) * 0.2) // 20% for recent changes
        
        return TokenBudget(
            boundaries: boundaries,
            centerpoint: centerpoint,
            dependencies: dependencies,
            recentContext: recentContext
        )
    }
    
    /// Structure for HTML content analysis
    private struct HTMLStructure {
        var head: String?
        var cssBlocks: [String] = []
        var body: String?
        var scripts: [String] = []
    }
    
    /// Structure for code content analysis
    private struct CodeStructure {
        var imports: [String] = []
        var typeDefinitions: [String] = []
        var functionDefinitions: [String] = []
    }
    
    /// Token budget allocation
    private struct TokenBudget {
        let boundaries: Int
        let centerpoint: Int
        let dependencies: Int
        let recentContext: Int
    }
}