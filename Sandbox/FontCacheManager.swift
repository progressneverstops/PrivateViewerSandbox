//
//  FontCacheManager.swift
//  Private Viewer
//
//  Manages caching of Google Fonts and other web fonts for offline support
//

import Foundation
import WebKit

class FontCacheManager {
    static let shared = FontCacheManager()
    
    private let fontCacheDirectory: URL
    private let metadataURL: URL
    private var fontMetadata: [String: FontCacheEntry] = [:]
    
    private init() {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fontCacheDirectory = documentsPath.appendingPathComponent("FontCache", isDirectory: true)
        metadataURL = fontCacheDirectory.appendingPathComponent("font_metadata.json")
        try? FileManager.default.createDirectory(at: fontCacheDirectory, withIntermediateDirectories: true)
        loadMetadata()
    }
    
    /// Parse Google Fonts CSS and extract font file URLs
    func parseFontCSS(_ css: String) -> [String] {
        var fontURLs: [String] = []
        
        // Match url() declarations in CSS
        let urlPattern = #"url\(['"]?([^'")]+)['"]?\)"#
        let regex = try? NSRegularExpression(pattern: urlPattern, options: [])
        let nsString = css as NSString
        let matches = regex?.matches(in: css, options: [], range: NSRange(location: 0, length: nsString.length))
        
        matches?.forEach { match in
            if match.numberOfRanges > 1 {
                let urlRange = match.range(at: 1)
                let url = nsString.substring(with: urlRange)
                // Convert relative URLs to absolute
                if url.hasPrefix("http://") || url.hasPrefix("https://") {
                    fontURLs.append(url)
                } else if url.hasPrefix("//") {
                    fontURLs.append("https:" + url)
                }
            }
        }
        
        return fontURLs
    }
    
    /// Cache a font file from URL
    func cacheFontFile(from url: String, completion: @escaping (Bool) -> Void) {
        guard let fontURL = URL(string: url) else {
            completion(false)
            return
        }
        
        // Check if already cached
        if isFontCached(url) {
            completion(true)
            return
        }
        
        var request = URLRequest(url: fontURL)
        request.timeoutInterval = 30
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self,
                  let data = data,
                  let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200,
                  error == nil else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            // Determine file extension from URL or content type
            let ext = self.getFontExtension(from: url, contentType: httpResponse.value(forHTTPHeaderField: "Content-Type"))
            let filename = "font_\(abs(url.hashValue)).\(ext)"
            let fileURL = self.fontCacheDirectory.appendingPathComponent(filename)
            
            do {
                try data.write(to: fileURL)
                self.fontMetadata[url] = FontCacheEntry(
                    url: url,
                    filename: filename,
                    cachedAt: Date(),
                    size: data.count
                )
                self.saveMetadata()
                print("✅ Font Cache: Cached \(url)")
                DispatchQueue.main.async { completion(true) }
            } catch {
                print("❌ Font Cache: Failed to cache \(url): \(error)")
                DispatchQueue.main.async { completion(false) }
            }
        }.resume()
    }
    
    /// Cache all fonts from a Google Fonts CSS
    func cacheFontsFromCSS(_ css: String, completion: @escaping (Int, Int) -> Void) {
        let fontURLs = parseFontCSS(css)
        guard !fontURLs.isEmpty else {
            completion(0, 0)
            return
        }
        
        var successCount = 0
        var failCount = 0
        let group = DispatchGroup()
        
        for fontURL in fontURLs {
            group.enter()
            cacheFontFile(from: fontURL) { success in
                if success { successCount += 1 } else { failCount += 1 }
                group.leave()
            }
        }
        
        group.notify(queue: .main) {
            completion(successCount, failCount)
        }
    }
    
    /// Check if a font URL is cached
    func isFontCached(_ url: String) -> Bool {
        guard let entry = fontMetadata[url] else { return false }
        let fileURL = fontCacheDirectory.appendingPathComponent(entry.filename)
        return FileManager.default.fileExists(atPath: fileURL.path)
    }
    
    /// Get cached font file URL
    func getCachedFontURL(_ url: String) -> URL? {
        guard let entry = fontMetadata[url] else { return nil }
        let fileURL = fontCacheDirectory.appendingPathComponent(entry.filename)
        return FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }
    
    /// Get local file URL for a cached font (for use in data URLs)
    func getCachedFontDataURL(_ url: String) -> String? {
        guard let fileURL = getCachedFontURL(url),
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        
        let base64 = data.base64EncodedString()
        let ext = (url as NSString).pathExtension.lowercased()
        let mimeType: String
        
        switch ext {
        case "woff2": mimeType = "font/woff2"
        case "woff": mimeType = "font/woff"
        case "ttf": mimeType = "font/ttf"
        case "otf": mimeType = "font/otf"
        default: mimeType = "application/octet-stream"
        }
        
        return "data:\(mimeType);base64,\(base64)"
    }
    
    /// Replace Google Fonts URLs in CSS with cached versions
    func replaceFontURLsInCSS(_ css: String) -> String {
        var modifiedCSS = css
        let urlPattern = #"url\(['"]?([^'")]+)['"]?\)"#
        let regex = try? NSRegularExpression(pattern: urlPattern, options: [])
        let nsString = modifiedCSS as NSString
        let matches = regex?.matches(in: modifiedCSS, options: [], range: NSRange(location: 0, length: nsString.length))
        
        // Process matches in reverse to preserve ranges
        matches?.reversed().forEach { match in
            if match.numberOfRanges > 1 {
                let urlRange = match.range(at: 1)
                let originalURL = nsString.substring(with: urlRange)
                var absoluteURL = originalURL
                
                // Convert to absolute URL if needed
                if originalURL.hasPrefix("//") {
                    absoluteURL = "https:" + originalURL
                } else if !originalURL.hasPrefix("http://") && !originalURL.hasPrefix("https://") {
                    return // Skip relative URLs
                }
                
                // Replace with cached version if available
                if let dataURL = getCachedFontDataURL(absoluteURL) {
                    let fullMatchRange = match.range(at: 0)
                    let replacement = "url('\(dataURL)')"
                    modifiedCSS = (modifiedCSS as NSString).replacingCharacters(in: fullMatchRange, with: replacement)
                }
            }
        }
        
        return modifiedCSS
    }
    
    private func getFontExtension(from url: String, contentType: String?) -> String {
        // Try to get from URL first
        let urlExt = (url as NSString).pathExtension.lowercased()
        if ["woff2", "woff", "ttf", "otf"].contains(urlExt) {
            return urlExt
        }
        
        // Try content type
        if let contentType = contentType {
            if contentType.contains("woff2") { return "woff2" }
            if contentType.contains("woff") { return "woff" }
            if contentType.contains("ttf") { return "ttf" }
            if contentType.contains("otf") { return "otf" }
        }
        
        // Default to woff2 (most common)
        return "woff2"
    }
    
    private func loadMetadata() {
        guard let data = try? Data(contentsOf: metadataURL),
              let loaded = try? JSONDecoder().decode([String: FontCacheEntry].self, from: data) else {
            return
        }
        fontMetadata = loaded
    }
    
    private func saveMetadata() {
        guard let data = try? JSONEncoder().encode(fontMetadata) else { return }
        try? data.write(to: metadataURL)
    }
    
    func clearCache() {
        fontMetadata.values.forEach { entry in
            try? FileManager.default.removeItem(at: fontCacheDirectory.appendingPathComponent(entry.filename))
        }
        fontMetadata.removeAll()
        saveMetadata()
    }
    
    func getCacheStats() -> FontCacheStats {
        let totalSize = fontMetadata.values.reduce(0) { $0 + $1.size }
        return FontCacheStats(
            totalFonts: fontMetadata.count,
            totalSize: totalSize
        )
    }
}

struct FontCacheEntry: Codable {
    let url: String
    let filename: String
    let cachedAt: Date
    let size: Int
}

struct FontCacheStats {
    let totalFonts: Int
    let totalSize: Int
    
    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(totalSize))
    }
}

