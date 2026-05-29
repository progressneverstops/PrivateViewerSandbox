//
//  ThreeDReferenceScanner.swift
//  Private Viewer
//
//  Scans HTML/TSX/JS content for embedded 3D model references:
//  - <model-viewer> tags
//  - Three.js / React Three Fiber loaders
//  - Direct file references (.glb, .gltf, .fbx, .obj, .usdz, etc.)
//
//  Also provides USDZ conversion utilities where possible.
//

import Foundation
import SwiftUI
import ModelIO
import SceneKit
import SceneKit.ModelIO

// MARK: - Data Models

struct Detected3DReference: Identifiable, Hashable {
    let id = UUID()
    let url: String           // The referenced URL/path
    let format: ThreeDFormat
    let context: String       // Surrounding code snippet
    let lineNumber: Int?
    
    var isConvertible: Bool {
        format.isConvertibleToUSDZ
    }
    
    var isDirectlyViewable: Bool {
        format.isNativelySupported
    }
}

enum ThreeDFormat: String, CaseIterable {
    case usdz = "usdz"
    case usdc = "usdc"
    case usda = "usda"
    case reality = "reality"
    case glb = "glb"
    case gltf = "gltf"
    case fbx = "fbx"
    case obj = "obj"
    case dae = "dae"
    case stl = "stl"
    case ply = "ply"
    case unknown = "unknown"
    
    init(from path: String) {
        let ext = (path as NSString).pathExtension.lowercased()
        self = ThreeDFormat(rawValue: ext) ?? .unknown
    }
    
    var isNativelySupported: Bool {
        switch self {
        case .usdz, .reality: return true  // Quick Look
        case .obj, .dae, .usdc, .usda: return true  // ModelIO/SceneKit
        case .glb, .gltf: return true  // SceneKit native support (iOS 12+)
        default: return false
        }
    }
    
    var isConvertibleToUSDZ: Bool {
        // ModelIO can convert these to USDZ on iOS
        switch self {
        case .obj, .dae, .usdc, .usda, .ply: return true
        case .glb, .gltf, .fbx, .stl: return false  // Need external tools
        default: return false
        }
    }
    
    var icon: String {
        switch self {
        case .usdz, .reality: return "arkit"
        case .glb, .gltf: return "cube.transparent"
        case .fbx: return "cube"
        case .obj, .dae: return "cube.fill"
        default: return "questionmark.cube"
        }
    }
    
    var displayName: String {
        rawValue.uppercased()
    }
}

// MARK: - Scanner

final class ThreeDReferenceScanner: ObservableObject {
    static let shared = ThreeDReferenceScanner()
    
    @Published var detectedReferences: [Detected3DReference] = []
    @Published var isScanning: Bool = false
    
    // Common 3D file extensions to look for
    private let extensions: Set<String> = ["glb", "gltf", "fbx", "obj", "dae", "usdz", "usdc", "usda", "reality", "stl", "ply"]
    
    // Patterns to match
    private let patterns: [(name: String, regex: String)] = [
        // <model-viewer src="...">
        ("model-viewer", #"<model-viewer[^>]*\bsrc\s*=\s*[\"']([^\"']+)[\"']"#),
        
        // Three.js GLTFLoader, FBXLoader, OBJLoader, etc.
        ("Three.js Loader", #"(?:GLTF|FBX|OBJ|STL|PLY|DRACO|USD)Loader\s*\(\s*\)\s*\.load\s*\(\s*[\"'`]([^\"'`]+)[\"'`]"#),
        
        // React Three Fiber useGLTF, useFBX, etc.
        ("R3F Hook", #"use(?:GLTF|FBX|OBJ|STL)\s*\(\s*[\"'`]([^\"'`]+)[\"'`]"#),
        
        // import model from '...'
        ("Import Statement", #"import\s+\w+\s+from\s+[\"'`]([^\"'`]+\.(?:glb|gltf|fbx|obj|dae|usdz))[\"'`]"#),
        
        // Generic src/href pointing to 3D files
        ("src/href Attribute", #"(?:src|href)\s*=\s*[\"']([^\"']+\.(?:glb|gltf|fbx|obj|dae|usdz|usdc|usda|stl|ply))[\"']"#),
        
        // String literals with 3D file paths
        ("String Path", #"[\"'`](/[^\"'`]*\.(?:glb|gltf|fbx|obj|dae|usdz|usdc|usda|reality))[\"'`]"#),
        
        // fetch() or axios calls to 3D files
        ("Fetch/Axios", #"(?:fetch|axios\.get)\s*\(\s*[\"'`]([^\"'`]+\.(?:glb|gltf|fbx|obj))[\"'`]"#),
    ]
    
    func scan(content: String) {
        isScanning = true
        var results: [Detected3DReference] = []
        var seen: Set<String> = []
        
        let lines = content.components(separatedBy: .newlines)
        
        for (patternName, regexPattern) in patterns {
            guard let regex = try? NSRegularExpression(pattern: regexPattern, options: [.caseInsensitive]) else {
                continue
            }
            
            let range = NSRange(content.startIndex..., in: content)
            let matches = regex.matches(in: content, options: [], range: range)
            
            for match in matches {
                guard match.numberOfRanges >= 2,
                      let urlRange = Range(match.range(at: 1), in: content) else {
                    continue
                }
                
                let url = String(content[urlRange])
                
                // Skip if already seen
                guard !seen.contains(url) else { continue }
                seen.insert(url)
                
                // Get line number
                let matchStart = match.range.location
                var lineNumber: Int? = nil
                var charCount = 0
                for (idx, line) in lines.enumerated() {
                    charCount += line.count + 1  // +1 for newline
                    if charCount > matchStart {
                        lineNumber = idx + 1
                        break
                    }
                }
                
                // Get context (the matching line)
                let context: String
                if let ln = lineNumber, ln > 0, ln <= lines.count {
                    context = lines[ln - 1].trimmingCharacters(in: .whitespaces)
                } else {
                    context = patternName
                }
                
                let format = ThreeDFormat(from: url)
                
                results.append(Detected3DReference(
                    url: url,
                    format: format,
                    context: context,
                    lineNumber: lineNumber
                ))
            }
        }
        
        // Sort by line number
        results.sort { ($0.lineNumber ?? 0) < ($1.lineNumber ?? 0) }
        
        DispatchQueue.main.async {
            self.detectedReferences = results
            self.isScanning = false
        }
    }
    
    func clear() {
        detectedReferences = []
    }
}

// MARK: - USDZ Converter

final class USDZConverter {
    
    enum ConversionError: LocalizedError {
        case unsupportedFormat(String)
        case loadFailed(String)
        case exportFailed(String)
        case fileNotFound
        
        var errorDescription: String? {
            switch self {
            case .unsupportedFormat(let fmt): return "Format .\(fmt) cannot be converted to USDZ on iOS."
            case .loadFailed(let msg): return "Failed to load model: \(msg)"
            case .exportFailed(let msg): return "Failed to export USDZ: \(msg)"
            case .fileNotFound: return "Source file not found."
            }
        }
    }
    
    /// Attempts to convert a 3D file to USDZ using ModelIO.
    /// Only works for: .obj, .dae, .usdc, .usda, .ply
    static func convertToUSDZ(sourceURL: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        let ext = sourceURL.pathExtension.lowercased()
        let format = ThreeDFormat(from: sourceURL.path)
        
        guard format.isConvertibleToUSDZ else {
            completion(.failure(ConversionError.unsupportedFormat(ext)))
            return
        }
        
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            completion(.failure(ConversionError.fileNotFound))
            return
        }
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                // Load with ModelIO
                let allocator = MDLMeshBufferDataAllocator()
                let asset = MDLAsset(url: sourceURL, vertexDescriptor: nil, bufferAllocator: allocator)
                
                guard asset.count > 0 else {
                    throw ConversionError.loadFailed("No objects found in model.")
                }
                
                // Create output URL
                let outputName = sourceURL.deletingPathExtension().lastPathComponent + ".usdz"
                let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(outputName)
                
                // Remove existing file
                try? FileManager.default.removeItem(at: outputURL)
                
                // Export to USDZ (export() may throw on some iOS versions)
                try asset.export(to: outputURL)
                
                // Verify the file was created
                if FileManager.default.fileExists(atPath: outputURL.path) {
                    DispatchQueue.main.async {
                        completion(.success(outputURL))
                    }
                } else {
                    throw ConversionError.exportFailed("ModelIO export did not create output file.")
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }
    
    /// Check if a URL can be converted
    static func canConvert(url: URL) -> Bool {
        let format = ThreeDFormat(from: url.path)
        return format.isConvertibleToUSDZ
    }
}

// MARK: - Detected 3D Panel View

struct Detected3DPanelView: View {
    @ObservedObject var scanner: ThreeDReferenceScanner
    let workspaceURL: URL?
    let onOpenFile: (URL) -> Void
    
    @State private var isExpanded: Bool = true
    @State private var convertingRef: Detected3DReference?
    @State private var conversionResult: URL?
    @State private var conversionError: String?
    @State private var showingConversionResult: Bool = false
    
    var body: some View {
        if !scanner.detectedReferences.isEmpty {
            VStack(spacing: 0) {
                // Header
                Button(action: { withAnimation { isExpanded.toggle() } }) {
                    HStack {
                        Image(systemName: "cube.transparent.fill")
                            .foregroundColor(.cyan)
                        Text("3D Assets Detected")
                            .font(.subheadline.bold())
                        Text("(\(scanner.detectedReferences.count))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(uiColor: .systemGray6))
                }
                .buttonStyle(.plain)
                
                if isExpanded {
                    Divider()
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(scanner.detectedReferences) { ref in
                                ThreeDReferenceRow(
                                    reference: ref,
                                    isConverting: convertingRef?.id == ref.id,
                                    onOpen: { openReference(ref) },
                                    onConvert: { convertReference(ref) }
                                )
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 200)
                }
            }
            .background(Color(uiColor: .systemBackground))
            .cornerRadius(8)
            .shadow(radius: 2)
            .padding(.horizontal)
            .padding(.vertical, 4)
            .alert("Conversion Complete", isPresented: $showingConversionResult) {
                if let url = conversionResult {
                    Button("Open in Viewer") {
                        onOpenFile(url)
                    }
                    Button("OK", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: {
                if let url = conversionResult {
                    Text("Converted to USDZ:\n\(url.lastPathComponent)")
                } else if let error = conversionError {
                    Text(error)
                }
            }
        }
    }
    
    private func openReference(_ ref: Detected3DReference) {
        // Try to resolve the URL relative to workspace
        guard let workspace = workspaceURL else { return }
        
        var path = ref.url
        // Handle relative paths
        if path.hasPrefix("./") {
            path = String(path.dropFirst(2))
        } else if path.hasPrefix("/") {
            path = String(path.dropFirst(1))
        }
        
        let fileURL = workspace.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            onOpenFile(fileURL)
        }
    }
    
    private func convertReference(_ ref: Detected3DReference) {
        guard let workspace = workspaceURL else { return }
        
        var path = ref.url
        if path.hasPrefix("./") { path = String(path.dropFirst(2)) }
        else if path.hasPrefix("/") { path = String(path.dropFirst(1)) }
        
        let fileURL = workspace.appendingPathComponent(path)
        
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            conversionError = "File not found: \(path)"
            conversionResult = nil
            showingConversionResult = true
            return
        }
        
        convertingRef = ref
        
        USDZConverter.convertToUSDZ(sourceURL: fileURL) { result in
            convertingRef = nil
            switch result {
            case .success(let url):
                conversionResult = url
                conversionError = nil
            case .failure(let error):
                conversionResult = nil
                conversionError = error.localizedDescription
            }
            showingConversionResult = true
        }
    }
}

struct ThreeDReferenceRow: View {
    let reference: Detected3DReference
    let isConverting: Bool
    let onOpen: () -> Void
    let onConvert: () -> Void
    
    var body: some View {
        HStack(spacing: 10) {
            // Format icon
            Image(systemName: reference.format.icon)
                .font(.title3)
                .foregroundColor(reference.isDirectlyViewable ? .green : .orange)
                .frame(width: 30)
            
            // Info
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(reference.format.displayName)
                        .font(.caption.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(reference.isDirectlyViewable ? Color.green.opacity(0.2) : Color.orange.opacity(0.2))
                        .cornerRadius(4)
                    
                    if let line = reference.lineNumber {
                        Text("Line \(line)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                
                Text(reference.url)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .foregroundColor(.primary)
            }
            
            Spacer()
            
            // Actions
            if isConverting {
                ProgressView()
                    .scaleEffect(0.8)
            } else {
                HStack(spacing: 8) {
                    if reference.isDirectlyViewable {
                        Button(action: onOpen) {
                            Image(systemName: "eye")
                                .foregroundColor(.blue)
                        }
                    }
                    
                    if reference.isConvertible && !reference.isDirectlyViewable {
                        Button(action: onConvert) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundColor(.purple)
                        }
                    }
                    
                    if !reference.isDirectlyViewable && !reference.isConvertible {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundColor(.orange)
                            .help("Needs external conversion to USDZ")
                    }
                }
            }
        }
        .padding(8)
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(6)
    }
}

