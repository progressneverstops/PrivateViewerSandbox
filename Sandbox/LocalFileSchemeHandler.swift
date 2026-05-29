//
//  LocalFileSchemeHandler.swift
//  Private Viewer
//
//  Custom URL scheme handler for serving local workspace files to WKWebView.
//  This enables Three.js, model-viewer, and other JS libraries to fetch()
//  local 3D models and assets that would otherwise be blocked by sandbox.
//
//  Usage: localfile:///path/to/model.glb → serves from workspace
//

import Foundation
import WebKit

/// Custom URL scheme handler that serves local files from the workspace
class LocalFileSchemeHandler: NSObject, WKURLSchemeHandler {
    
    /// The custom URL scheme we handle
    static let scheme = "localfile"
    
    /// Workspace root URL (set before creating WebView)
    var workspaceRoot: URL?
    
    /// MIME types for common file extensions
    private let mimeTypes: [String: String] = [
        // 3D Models
        "glb": "model/gltf-binary",
        "gltf": "model/gltf+json",
        "obj": "text/plain",
        "mtl": "text/plain",
        "fbx": "application/octet-stream",
        "usdz": "model/vnd.usdz+zip",
        "usdc": "model/vnd.usd+usdc",
        "usda": "model/vnd.usd+usda",
        "dae": "model/vnd.collada+xml",
        "stl": "model/stl",
        "ply": "application/x-ply",
        
        // Images
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "gif": "image/gif",
        "webp": "image/webp",
        "svg": "image/svg+xml",
        "ico": "image/x-icon",
        "bmp": "image/bmp",
        "hdr": "image/vnd.radiance",
        "exr": "image/x-exr",
        
        // Textures (KTX2, Basis)
        "ktx": "image/ktx",
        "ktx2": "image/ktx2",
        "basis": "application/octet-stream",
        
        // Web
        "html": "text/html",
        "htm": "text/html",
        "css": "text/css",
        "js": "application/javascript",
        "mjs": "application/javascript",
        "json": "application/json",
        "manifest": "application/manifest+json", // PWA manifest
        "webmanifest": "application/manifest+json", // PWA manifest (alternative extension)
        "xml": "application/xml",
        "txt": "text/plain",
        "md": "text/markdown",
        "markdown": "text/markdown",
        
        // Shell scripts
        "sh": "text/x-sh",
        "bash": "text/x-sh",
        "zsh": "text/x-sh",
        "fish": "text/x-fish",
        
        // Data formats
        "csv": "text/csv",
        "tsv": "text/tab-separated-values",
        
        // Config files
        "yaml": "text/yaml",
        "yml": "text/yaml",
        "toml": "text/toml",
        "ini": "text/plain",
        "conf": "text/plain",
        "env": "text/plain",
        
        // Audio/Video
        "mp3": "audio/mpeg",
        "wav": "audio/wav",
        "ogg": "audio/ogg",
        "mp4": "video/mp4",
        "webm": "video/webm",
        
        // Fonts
        "woff": "font/woff",
        "woff2": "font/woff2",
        "ttf": "font/ttf",
        "otf": "font/otf",
        "eot": "application/vnd.ms-fontobject",
        
        // Binary
        "bin": "application/octet-stream",
        "buffer": "application/octet-stream",
    ]

    private var isVerbose: Bool {
        UserDefaults.standard.bool(forKey: "VerboseWebViewLogs")
    }
    
    // MARK: - WKURLSchemeHandler
    
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(
                domain: "LocalFileSchemeHandler",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]
            ))
            return
        }
        
        // Extract the path from our custom scheme URL
        // localfile://localhost/path/to/file.glb → path/to/file.glb (strip all leading slashes so we don't get .../workspace//file)
        var path = url.path
        while path.hasPrefix("/") { path = String(path.dropFirst()) }
        
        // Handle double-scheme issue: if path starts with "file://", strip it
        if path.hasPrefix("file://") {
            path = String(path.dropFirst(7)) // Remove "file://"
            // Also strip any additional slashes after file://
            while path.hasPrefix("/") { path = String(path.dropFirst()) }
        } else if path.hasPrefix("file:") {
            path = String(path.dropFirst(5)) // Remove "file:"
            while path.hasPrefix("/") { path = String(path.dropFirst()) }
        }
        
        // Strip query string for file resolution (e.g. api/user/profile?t=... → api/user/profile)
        let pathForFile = path.split(separator: "?").map(String.init).first ?? path

        // A.I. stubbing: intercept /api/* and serve stub JSON (from bundle/Documents or minimal template) so dashboard works offline
        if pathForFile.hasPrefix("api/") {
            serveStubAPI(path: pathForFile, url: url, urlSchemeTask: urlSchemeTask)
            return
        }

        // Resolve the actual file URL: try workspace first, then downloaded BundledDashboard, then fall back to bundled dashboard
        let workspaceURL: URL
        if let workspace = workspaceRoot {
            workspaceURL = workspace.appendingPathComponent(pathForFile)
        } else {
            workspaceURL = URL(fileURLWithPath: pathForFile)
        }
        
        // Try sources in order: workspace, downloaded BundledDashboard, bundle, app assets
        var resolvedURL: URL? = nil
        
        // 1. Workspace
        if FileManager.default.fileExists(atPath: workspaceURL.path) {
            resolvedURL = workspaceURL
        }
        
        // 2. Downloaded BundledDashboard (Documents directory)
        if resolvedURL == nil, let docsURL = ResourceDownloadManager.shared.resourceURL(for: "BundledDashboard") {
            let docsFileURL = docsURL.appendingPathComponent(pathForFile)
            if FileManager.default.fileExists(atPath: docsFileURL.path) {
                resolvedURL = docsFileURL
                if isVerbose {
                    print("🗂️ LocalFileScheme: Serving \(url.absoluteString)")
                    print("   → Workspace miss, serving from downloaded BundledDashboard: \(docsFileURL.path)")
                }
            }
        }
        
        // 3. Bundle BundledDashboard
        if resolvedURL == nil, let bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("BundledDashboard", isDirectory: true),
           FileManager.default.fileExists(atPath: bundleRoot.path) {
            let bundleURL = bundleRoot.appendingPathComponent(pathForFile)
            if FileManager.default.fileExists(atPath: bundleURL.path) {
                resolvedURL = bundleURL
                if isVerbose {
                    print("🗂️ LocalFileScheme: Serving \(url.absoluteString)")
                    print("   → Workspace miss, serving from bundle: \(bundleURL.path)")
                }
            }
        }
        
        // 4. App Assets
        if resolvedURL == nil, let appAssetsURL = resolveFromAppAssets(pathForFile: pathForFile) {
            resolvedURL = appAssetsURL
            if isVerbose {
                print("🗂️ LocalFileScheme: Serving \(url.absoluteString)")
                print("   → Workspace miss, serving from App Assets: \(appAssetsURL.path)")
            }
        }
        
        guard let fileURL = resolvedURL else {
            if isVerbose {
                print("🗂️ LocalFileScheme: Serving \(url.absoluteString)")
                print("   → Resolved to: \(workspaceURL.path)")
                print("   ❌ File not found: \(pathForFile)")
            }
            notifyMissingAssetIfNeeded(path: pathForFile)
            urlSchemeTask.didFailWithError(NSError(
                domain: "LocalFileSchemeHandler",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "File not found: \(pathForFile)"]
            ))
            return
        }
        
        if fileURL == workspaceURL {
            if isVerbose {
                print("🗂️ LocalFileScheme: Serving \(url.absoluteString)")
                print("   → Resolved to: \(fileURL.path)")
            }
        }
        
        // Read file data
        do {
            let data = try Data(contentsOf: fileURL)
            
            // Determine MIME type
            let ext = fileURL.pathExtension.lowercased()
            let mimeType = mimeTypes[ext] ?? "application/octet-stream"
            
            // Create response
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": mimeType,
                    "Content-Length": String(data.count),
                    "Access-Control-Allow-Origin": "*",
                    "Cache-Control": "no-cache"
                ]
            )!
            
            if isVerbose {
                print("   ✅ Serving \(data.count) bytes as \(mimeType)")
            }
            
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            
        } catch {
            if isVerbose {
                print("   ❌ Error reading file: \(error.localizedDescription)")
            }
            urlSchemeTask.didFailWithError(error)
        }
    }

    // MARK: - A.I. Stubbing (offline API responses)

    /// Serve stub JSON for /api/* requests so the dashboard works offline. Tries bundle/Documents stub files first, then minimal templates.
    private func serveStubAPI(path: String, url: URL, urlSchemeTask: WKURLSchemeTask) {
        let jsonPath = path.hasSuffix(".json") ? path : path + ".json"
        var data: Data?
        var source = ""

        // 1. Try workspace (e.g. workspace has api/user/profile.json)
        if let workspace = workspaceRoot {
            let fileURL = workspace.appendingPathComponent(jsonPath)
            if FileManager.default.fileExists(atPath: fileURL.path), let d = try? Data(contentsOf: fileURL) {
                data = d
                source = "workspace"
            }
        }
        // 2. Try bundle BundledDashboard/api/...
        if data == nil, let bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("BundledDashboard", isDirectory: true) {
            let fileURL = bundleRoot.appendingPathComponent(jsonPath)
            if FileManager.default.fileExists(atPath: fileURL.path), let d = try? Data(contentsOf: fileURL) {
                data = d
                source = "bundle"
            }
        }
        // 3. Try app Documents/StubApi/ for user-generated stubs
        if data == nil, let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let stubDir = docs.appendingPathComponent("StubApi", isDirectory: true)
            let fileURL = stubDir.appendingPathComponent(jsonPath)
            if FileManager.default.fileExists(atPath: fileURL.path), let d = try? Data(contentsOf: fileURL) {
                data = d
                source = "StubApi"
            }
        }
        // 4. Minimal template by path so page doesn't break
        if data == nil {
            let template: String
            if path.contains("profile") {
                template = "{\"id\":\"stub\",\"name\":\"Demo User\",\"email\":\"demo@example.com\"}"
            } else if path.contains("injuries") {
                template = "[]"
            } else if path.contains("trauma") {
                template = "[]"
            } else if path.contains("restrictions") {
                template = "[]"
            } else {
                template = "{}"
            }
            data = template.data(using: .utf8)
            source = "template"
        }

        guard let out = data else {
            urlSchemeTask.didFailWithError(NSError(domain: "LocalFileSchemeHandler", code: 500, userInfo: [NSLocalizedDescriptionKey: "Stub API failed"]))
            return
        }

        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": "application/json",
                "Content-Length": String(out.count),
                "Access-Control-Allow-Origin": "*",
                "Cache-Control": "no-cache"
            ]
        )!
        print("   ✅ A.I. stubbing: \(path) (\(source)), \(out.count) bytes")
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(out)
        urlSchemeTask.didFinish()
    }
    
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Called when the task is cancelled (e.g., navigation away)
        // Nothing to clean up for simple file serving
    }

    // MARK: - Missing asset helpers

    private func notifyMissingAssetIfNeeded(path: String) {
        MissingAssetContract.notifyIfMissing(path: path)
    }

    private func resolveFromAppAssets(pathForFile: String) -> URL? {
        let base = AppAssetsSchemeHandler.appAssetsDirectory
        let direct = base.appendingPathComponent(pathForFile)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        let filename = (pathForFile as NSString).lastPathComponent
        let flat = base.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: flat.path) {
            return flat
        }
        return nil
    }
}

// MARK: - Path Transformation Utilities

extension LocalFileSchemeHandler {
    
    /// Convert a relative or absolute file path to our custom scheme URL
    static func schemeURL(for path: String) -> String {
        var cleanPath = path
        
        // Remove leading ./ if present
        if cleanPath.hasPrefix("./") {
            cleanPath = String(cleanPath.dropFirst(2))
        }
        
        // Ensure leading slash
        if !cleanPath.hasPrefix("/") {
            cleanPath = "/" + cleanPath
        }
        
        return "\(scheme)://\(cleanPath)"
    }
    
    /// Transform HTML content to use our custom scheme for local file references
    /// Targets: 3D model files, images, and other assets that JS might fetch()
    static func transformLocalPaths(in html: String, fileExtensions: [String]? = nil) -> String {
        var result = html
        
        // Default extensions to transform (3D models + common assets)
        let extensions = fileExtensions ?? [
            // 3D
            "glb", "gltf", "obj", "mtl", "fbx", "usdz", "usdc", "usda", "dae", "stl", "ply",
            // Images commonly used as textures
            "hdr", "exr", "ktx", "ktx2", "basis",
            // Draco decoder (used by Three.js)
            "wasm"
        ]
        
        let extPattern = extensions.joined(separator: "|")
        
        // Pattern 1: src="./path/file.ext" or src="path/file.ext" (not http/https/data)
        // Captures both double and single quotes
        let srcPattern = #"(src\s*=\s*)([\"'])(?!(https?://|data:|//|localfile://))([^\"']+\.(?:\#(extPattern)))([\"'])"#
        if let regex = try? NSRegularExpression(pattern: srcPattern, options: [.caseInsensitive]) {
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "$1$2\(scheme)://$4$5"
            )
        }
        
        // Pattern 2: href="./path/file.ext" (less common for 3D but possible)
        let hrefPattern = #"(href\s*=\s*)([\"'])(?!(https?://|data:|//|localfile://))([^\"']+\.(?:\#(extPattern)))([\"'])"#
        if let regex = try? NSRegularExpression(pattern: hrefPattern, options: [.caseInsensitive]) {
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "$1$2\(scheme)://$4$5"
            )
        }
        
        // Pattern 3: String literals in JavaScript: "path/file.ext" or 'path/file.ext'
        // This catches: GLTFLoader.load("./model.glb"), useGLTF("./model.glb"), etc.
        // Be more careful here - only match paths that look like file references
        let jsStringPattern = #"([\"'])(\.?/[^\"']*\.(?:\#(extPattern)))([\"'])"#
        if let regex = try? NSRegularExpression(pattern: jsStringPattern, options: [.caseInsensitive]) {
            let range = NSRange(result.startIndex..., in: result)
            var offset = 0
            
            regex.enumerateMatches(in: result, options: [], range: range) { match, _, _ in
                guard let match = match else { return }
                
                // Get the full match and the path
                let fullMatchRange = Range(NSRange(location: match.range.location + offset, length: match.range.length), in: result)!
                let pathRange = Range(match.range(at: 2), in: result.dropFirst(offset))
                
                if let pathRange = pathRange {
                    let originalPath = String(result[pathRange])
                    let schemeURL = self.schemeURL(for: originalPath)
                    
                    // Get quote character
                    let quoteRange = Range(match.range(at: 1), in: result.dropFirst(offset))!
                    let quote = String(result[quoteRange])
                    
                    // Build replacement
                    let replacement = "\(quote)\(schemeURL)\(quote)"
                    
                    // Replace
                    let fullMatch = String(result[fullMatchRange])
                    result = result.replacingOccurrences(of: fullMatch, with: replacement, options: [], range: fullMatchRange)
                    
                    // Adjust offset for next match
                    offset += replacement.count - fullMatch.count
                }
            }
        }
        
        return result
    }
    
    /// Inject a fetch() override that redirects local file requests to our scheme
    static var fetchOverrideScript: String {
        return """
        (function() {
            const originalFetch = window.fetch;
            window.fetch = function(input, init) {
                let url = input;
                if (typeof input === 'object' && input.url) {
                    url = input.url;
                }
                
                // Check if this is a local file request (not http/https/data)
                if (typeof url === 'string' && 
                    !url.startsWith('http://') && 
                    !url.startsWith('https://') && 
                    !url.startsWith('data:') &&
                    !url.startsWith('blob:') &&
                    !url.startsWith('localfile://')) {
                    
                    // Check if it's a file we should redirect (3D models, textures, etc.)
                    const ext = url.split('.').pop()?.toLowerCase() || '';
                    const redirectExtensions = [
                        'glb', 'gltf', 'obj', 'mtl', 'fbx', 'usdz', 'usdc', 'usda', 'dae', 'stl', 'ply',
                        'bin', 'buffer', 'hdr', 'exr', 'ktx', 'ktx2', 'basis', 'wasm',
                        'png', 'jpg', 'jpeg', 'webp'
                    ];
                    
                    if (redirectExtensions.includes(ext)) {
                        // Convert to localfile:// scheme
                        let cleanPath = url;
                        if (cleanPath.startsWith('./')) {
                            cleanPath = cleanPath.substring(2);
                        }
                        if (!cleanPath.startsWith('/')) {
                            cleanPath = '/' + cleanPath;
                        }
                        const newUrl = 'localfile://' + cleanPath;
                        console.log('🔄 Redirecting fetch:', url, '→', newUrl);
                        
                        if (typeof input === 'object') {
                            return originalFetch(new Request(newUrl, input), init);
                        }
                        return originalFetch(newUrl, init);
                    }
                }
                
                return originalFetch(input, init);
            };
            console.log('✅ Local file fetch override installed');
        })();
        """
    }
}

// MARK: - App Bundle Scheme Handler

/// Serves files from the app bundle via appbundle:// so WKWebView subresources load without file:// sandbox limits.
/// Use for BundledDashboard and any bundle HTML with local CSS/JS/assets.
class AppBundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "appbundle"
    
    private let mimeTypes: [String: String] = [
        "html": "text/html", "htm": "text/html", "css": "text/css", "js": "application/javascript",
        "mjs": "application/javascript", "json": "application/json", "png": "image/png", "jpg": "image/jpeg",
        "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp", "svg": "image/svg+xml", "ico": "image/x-icon",
        "glb": "model/gltf-binary", "gltf": "model/gltf+json",
        "woff": "font/woff", "woff2": "font/woff2", "ttf": "font/ttf", "otf": "font/otf",
        "xml": "application/xml", "txt": "text/plain"
    ]
    
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "AppBundleSchemeHandler", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
            return
        }
        var path = url.path
        if path.hasPrefix("/") { path = String(path.dropFirst()) }
        guard let base = Bundle.main.resourceURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "AppBundleSchemeHandler", code: -1, userInfo: [NSLocalizedDescriptionKey: "No bundle resource URL"]))
            return
        }
        let fileURL = base.appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            urlSchemeTask.didFailWithError(NSError(domain: "AppBundleSchemeHandler", code: 404, userInfo: [NSLocalizedDescriptionKey: "Not found: \(path)"]))
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let ext = fileURL.pathExtension.lowercased()
            let mimeType = mimeTypes[ext] ?? "application/octet-stream"
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": mimeType,
                "Content-Length": String(data.count),
                "Access-Control-Allow-Origin": "*"
            ])!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }
    
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

// MARK: - App Assets Scheme Handler

/// Serves files from the app's App Assets folder (Documents/AppAssets). Use for images and assets
/// that the user adds for PWA/webpage rendering. Pages can reference them as appassets://localhost/filename.png
class AppAssetsSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "appassets"
    static let folderName = "AppAssets"

    static var appAssetsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent(folderName)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private let mimeTypes: [String: String] = [
        "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp",
        "svg": "image/svg+xml", "ico": "image/x-icon", "bmp": "image/bmp",
        "glb": "model/gltf-binary", "gltf": "model/gltf+json", "bin": "application/octet-stream",
        "obj": "text/plain", "mtl": "text/plain", "fbx": "application/octet-stream",
        "ktx": "image/ktx", "ktx2": "image/ktx2", "basis": "application/octet-stream",
        "hdr": "image/vnd.radiance", "exr": "image/x-exr",
        "mov": "video/quicktime", "mp4": "video/mp4", "webm": "video/webm",
        "woff": "font/woff", "woff2": "font/woff2", "ttf": "font/ttf", "otf": "font/otf"
    ]

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "AppAssetsSchemeHandler", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
            return
        }
        var path = url.path
        while path.hasPrefix("/") { path = String(path.dropFirst()) }
        let base = Self.appAssetsDirectory
        let fileURL = base.appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            urlSchemeTask.didFailWithError(NSError(domain: "AppAssetsSchemeHandler", code: 404, userInfo: [NSLocalizedDescriptionKey: "Not found: \(path)"]))
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let ext = fileURL.pathExtension.lowercased()
            let mimeType = mimeTypes[ext] ?? "application/octet-stream"
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": mimeType,
                "Content-Length": String(data.count),
                "Access-Control-Allow-Origin": "*"
            ])!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
