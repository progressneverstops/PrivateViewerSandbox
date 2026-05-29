//
//  TerminalManager.swift
//  Private Viewer
//
//  Sandboxed “workspace terminal” — simulated shell (cd, ls, cat, …) for the app sandbox.
//  Output stays in TerminalView only; it is not wired to ConsoleLogManager (Preview web log).
//  iOS sandboxing prevents Process/NSTask; some paths use JS/FileManager as noted in runCommand.
//

import Foundation
import SwiftUI

struct TerminalLine: Identifiable {
    let id = UUID()
    let text: String
    let type: LineType
    let timestamp: Date
    
    enum LineType {
        case prompt
        case command
        case output
        case error
        
        var color: Color {
            switch self {
            case .prompt: return .green
            case .command: return .cyan
            case .output: return .primary
            case .error: return .red
            }
        }
    }
}

class TerminalManager: ObservableObject {
    static let shared = TerminalManager()
    
    @Published var output: [TerminalLine] = []
    @Published var currentDirectory: URL
    @Published var isExecuting: Bool = false
    @Published var commandHistory: [String] = []
    @Published var historyIndex: Int = -1
    @Published var detectedServers: [Int] = [] // Ports where servers are detected
    
    private let fileManager = FileManager.default
    private var initialized = false
    
    // CRITICAL: No blocking operations in init()
    private init() {
        // IMMEDIATE: Only set up non-blocking state
        self.currentDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.output = [TerminalLine(
            text: "$ ",
            type: .prompt,
            timestamp: Date()
        )]
    }
    
    /// Lazy initialization - only when terminal is actually opened
    /// This prevents blocking during app launch
    func initialize() {
        guard !initialized else { return }
        initialized = true
        
        // Any setup that might block goes here, called explicitly
        // For now, we just mark as initialized
        // Future: Add background setup here if needed
    }
    
    func execute(_ command: String) {
        guard !isExecuting else { return }
        
        isExecuting = true
        appendOutput("$ \(command)", type: .command)
        
        // Add to history
        commandHistory.append(command)
        historyIndex = commandHistory.count
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            // Execute command on background thread
            let result = self.runCommand(command)
            
            DispatchQueue.main.async {
                self.appendOutput(result.output, type: result.success ? .output : .error)
                self.isExecuting = false
                
                // Detect server start messages in output
                if result.success {
                    self.detectServerPorts(in: result.output)
                }
            }
        }
    }
    
    private func runCommand(_ command: String) -> (output: String, success: Bool) {
        let parts = command.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .whitespaces)
        guard !parts.isEmpty else {
            return ("", true)
        }
        
        let cmd = parts[0].lowercased()
        let args = Array(parts.dropFirst())
        
        switch cmd {
        case "pwd":
            return (currentDirectory.path, true)
            
        case "ls", "dir":
            return listDirectory(args: args)
            
        case "cd":
            return changeDirectory(args: args)
            
        case "cat":
            return readFile(args: args)
            
        case "mkdir":
            return createDirectory(args: args)
            
        case "rm", "rmdir":
            return removeItem(args: args, isDirectory: cmd == "rmdir")
            
        case "npm":
            return handleNPMCommand(args: args)
            
        case "pip", "pip3":
            return handlePipCommand(args: args)
            
        case "clear":
            DispatchQueue.main.async {
                self.output = [TerminalLine(text: "$ ", type: .prompt, timestamp: Date())]
            }
            return ("", true)
            
        case "help":
            return (helpText(), true)
            
        default:
            return ("Command not found: \(cmd). Type 'help' for available commands.", false)
        }
    }
    
    // MARK: - File Operations
    
    private func listDirectory(args: [String]) -> (output: String, success: Bool) {
        let path = args.first ?? currentDirectory.path
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : currentDirectory.appendingPathComponent(path)
        
        do {
            let contents = try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            
            var output = ""
            for item in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                var isDir: ObjCBool = false
                fileManager.fileExists(atPath: item.path, isDirectory: &isDir)
                let icon = isDir.boolValue ? "📁" : "📄"
                output += "\(icon) \(item.lastPathComponent)\n"
            }
            
            return (output.isEmpty ? "(empty)" : output, true)
        } catch {
            return ("Error: \(error.localizedDescription)", false)
        }
    }
    
    private func changeDirectory(args: [String]) -> (output: String, success: Bool) {
        guard let path = args.first else {
            return ("Usage: cd <directory>", false)
        }
        
        let newURL: URL
        if path.hasPrefix("/") {
            newURL = URL(fileURLWithPath: path)
        } else if path == ".." {
            newURL = currentDirectory.deletingLastPathComponent()
        } else if path == "~" {
            newURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        } else {
            newURL = currentDirectory.appendingPathComponent(path)
        }
        
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: newURL.path, isDirectory: &isDir), isDir.boolValue else {
            return ("Error: \(path) is not a directory", false)
        }
        
        DispatchQueue.main.async {
            self.currentDirectory = newURL
        }
        
        return ("", true)
    }
    
    private func readFile(args: [String]) -> (output: String, success: Bool) {
        guard let path = args.first else {
            return ("Usage: cat <file>", false)
        }
        
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : currentDirectory.appendingPathComponent(path)
        
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            return ("Error: Could not read file \(path)", false)
        }
        
        return (content, true)
    }
    
    private func createDirectory(args: [String]) -> (output: String, success: Bool) {
        guard let name = args.first else {
            return ("Usage: mkdir <directory>", false)
        }
        
        let url = currentDirectory.appendingPathComponent(name)
        
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
            return ("", true)
        } catch {
            return ("Error: \(error.localizedDescription)", false)
        }
    }
    
    private func removeItem(args: [String]) -> (output: String, success: Bool) {
        guard let path = args.first else {
            return ("Usage: rm <file> or rmdir <directory>", false)
        }
        
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : currentDirectory.appendingPathComponent(path)
        
        do {
            try fileManager.removeItem(at: url)
            return ("", true)
        } catch {
            return ("Error: \(error.localizedDescription)", false)
        }
    }
    
    private func removeItem(args: [String], isDirectory: Bool) -> (output: String, success: Bool) {
        return removeItem(args: args)
    }
    
    // MARK: - Dependency Installation
    
    private func handleNPMCommand(args: [String]) -> (output: String, success: Bool) {
        guard !args.isEmpty else {
            return ("npm: command requires arguments (e.g., 'npm install <package>')", false)
        }
        
        let subcommand = args[0].lowercased()
        
        if subcommand == "install" && args.count > 1 {
            let package = args[1]
            return ("Note: npm install requires JavaScript execution context.\n" +
                   "For now, add packages manually to your project's package.json.\n" +
                   "Package requested: \(package)", true)
        }
        
        return ("npm: \(subcommand) not yet implemented. Use JavaScript execution context for npm commands.", false)
    }
    
    private func handlePipCommand(args: [String]) -> (output: String, success: Bool) {
        guard !args.isEmpty else {
            return ("pip: command requires arguments (e.g., 'pip install <package>')", false)
        }
        
        let subcommand = args[0].lowercased()
        
        if subcommand == "install" && args.count > 1 {
            let package = args[1]
            return ("Note: pip install requires Pyodide runtime.\n" +
                   "Use PythonManager.installPackage() in a Python execution context.\n" +
                   "Package requested: \(package)", true)
        }
        
        return ("pip: \(subcommand) not yet implemented. Use PythonManager for Python packages.", false)
    }
    
    // MARK: - Help
    
    private func helpText() -> String {
        return """
        Available commands:
        
        File Operations:
          pwd              - Print working directory
          ls, dir          - List directory contents
          cd <dir>         - Change directory
          cat <file>       - Display file contents
          mkdir <dir>      - Create directory
          rm <file>        - Remove file
          rmdir <dir>      - Remove directory
        
        Package Management:
          npm install <pkg> - Install npm package (note: requires JS context)
          pip install <pkg> - Install Python package (note: requires Pyodide)
        
        Other:
          clear            - Clear terminal
          help             - Show this help
        
        Note: iOS sandboxing limits direct shell execution.
        Some commands are simulated using FileManager.
        """
    }
    
    // MARK: - History Navigation
    
    func getPreviousCommand() -> String? {
        guard !commandHistory.isEmpty, historyIndex > 0 else { return nil }
        historyIndex -= 1
        return commandHistory[historyIndex]
    }
    
    func getNextCommand() -> String? {
        guard !commandHistory.isEmpty, historyIndex < commandHistory.count - 1 else {
            historyIndex = commandHistory.count
            return nil
        }
        historyIndex += 1
        return commandHistory[historyIndex]
    }
    
    // MARK: - Output Management
    
    private func appendOutput(_ text: String, type: TerminalLine.LineType) {
        let lines = text.components(separatedBy: .newlines)
        for line in lines {
            if !line.isEmpty || type == .prompt {
                output.append(TerminalLine(
                    text: line,
                    type: type,
                    timestamp: Date()
                ))
            }
        }
        
        // Detect server ports in output
        if type == .output {
            detectServerPorts(in: text)
        }
    }
    
    /// Detect server ports from command output (e.g., "Server running on http://localhost:3000")
    private func detectServerPorts(in text: String) {
        // Patterns to detect server start messages
        let patterns = [
            #"localhost:(\d{4,5})"#,
            #"127\.0\.0\.1:(\d{4,5})"#,
            #"port\s+(\d{4,5})"#,
            #"listening on.*?(\d{4,5})"#,
            #"running on.*?:(\d{4,5})"#,
            #":(\d{4,5})"#
        ]
        
        var foundPorts: Set<Int> = []
        
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                regex.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
                    guard let match = match,
                          match.numberOfRanges > 1,
                          let portRange = Range(match.range(at: 1), in: text),
                          let port = Int(text[portRange]),
                          port >= 3000 && port <= 9999 else {
                        return
                    }
                    foundPorts.insert(port)
                }
            }
        }
        
        if !foundPorts.isEmpty {
            DispatchQueue.main.async {
                for port in foundPorts {
                    if !self.detectedServers.contains(port) {
                        self.detectedServers.append(port)
                        // Notify BrowserManager
                        NotificationCenter.default.post(
                            name: NSNotification.Name("ServerDetectedOnPort"),
                            object: nil,
                            userInfo: ["port": port]
                        )
                    }
                }
            }
        }
    }
    
    func clearOutput() {
        output = [TerminalLine(text: "$ ", type: .prompt, timestamp: Date())]
    }
}
