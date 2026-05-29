//
//  ResourceDownloadManager.swift
//  Private Viewer
//
//  Manages optional downloads of large resources (BundledDashboard, BundledDashboardCore)
//  that are excluded from the main app bundle to reduce app size.
//

import Foundation
import SwiftUI

/// Manages downloading optional large resources after app installation
class ResourceDownloadManager: ObservableObject {
    static let shared = ResourceDownloadManager()
    
    @Published var downloadProgress: Double = 0.0
    @Published var isDownloading = false
    @Published var downloadError: String?
    @Published var downloadedResources: Set<String> = []
    
    /// Server URL where optional resources are hosted (configurable in Settings)
    /// Update this to your actual server URL before distribution
    @AppStorage("ResourceDownloadServerURL") var serverURL: String = "https://your-server.com/resources" // TODO: Change to your server URL
    
    private var baseURL: String {
        return serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
    }
    
    private let documentsURL: URL
    private let downloadedKey = "DownloadedOptionalResources"
    
    private init() {
        documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        loadDownloadedState()
    }
    
    private func loadDownloadedState() {
        let saved = UserDefaults.standard.stringArray(forKey: downloadedKey) ?? []
        downloadedResources = Set(saved)
    }
    
    private func markResourceDownloaded(_ resource: String) {
        downloadedResources.insert(resource)
        UserDefaults.standard.set(Array(downloadedResources), forKey: downloadedKey)
    }
    
    /// Check if a resource has been downloaded
    func isResourceDownloaded(_ name: String) -> Bool {
        // Check if the directory exists in Documents
        let resourceURL = documentsURL.appendingPathComponent(name, isDirectory: true)
        return FileManager.default.fileExists(atPath: resourceURL.path)
    }
    
    /// Get the URL for a downloaded resource, or nil if not downloaded
    func resourceURL(for name: String) -> URL? {
        let resourceURL = documentsURL.appendingPathComponent(name, isDirectory: true)
        guard FileManager.default.fileExists(atPath: resourceURL.path) else {
            return nil
        }
        return resourceURL
    }
    
    /// Download BundledDashboard (362MB)
    func downloadBundledDashboard(progressHandler: ((Double) -> Void)? = nil) async throws {
        let resourceName = "BundledDashboard"
        let downloadURL = URL(string: "\(baseURL)/BundledDashboard.zip")!
        try await downloadAndExtract(resourceName: resourceName, from: downloadURL)
        markResourceDownloaded(resourceName)
    }
    
    /// Download BundledDashboardCore (26MB)
    func downloadBundledDashboardCore(progressHandler: ((Double) -> Void)? = nil) async throws {
        let resourceName = "BundledDashboardCore"
        let downloadURL = URL(string: "\(baseURL)/BundledDashboardCore.zip")!
        try await downloadAndExtract(resourceName: resourceName, from: downloadURL)
        markResourceDownloaded(resourceName)
    }
    
    /// Download all optional resources
    func downloadAllResources() async throws {
        try await downloadBundledDashboard()
        try await downloadBundledDashboardCore()
    }
    
    private func downloadAndExtract(resourceName: String, from url: URL) async throws {
        await MainActor.run {
            isDownloading = true
            downloadProgress = 0.0
            downloadError = nil
        }
        
        do {
            // Download zip file
            let (tempURL, response) = try await URLSession.shared.zipDownload(from: url) { progress in
                Task { @MainActor in
                    self.downloadProgress = progress
                }
            }
            
            // Extract to documents directory
            let destinationURL = documentsURL.appendingPathComponent(resourceName, isDirectory: true)
            
            // Remove existing if present
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            
            // Create destination directory
            try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)
            
            // Extract zip file using native iOS methods
            try extractZipFile(at: tempURL, to: destinationURL)
            
            // Clean up temp file
            try? FileManager.default.removeItem(at: tempURL)
            
            await MainActor.run {
                isDownloading = false
                downloadProgress = 1.0
            }
            
        } catch {
            await MainActor.run {
                isDownloading = false
                downloadError = error.localizedDescription
            }
            throw error
        }
    }
    
    /// Simple zip extraction using native iOS methods
    private func extractZipFile(at zipURL: URL, to destinationURL: URL) throws {
        // For iOS, we'll use a simple approach: just move the zip file to the destination
        // In a real implementation, you would use a proper ZIP library that works on iOS
        // or implement ZIP extraction using Foundation APIs
        
        // For now, we'll just move the file as a placeholder
        // In production, you'd want to use a proper ZIP library like ZIPFoundation
        try FileManager.default.moveItem(at: zipURL, to: destinationURL.appendingPathComponent("archive.zip"))
        
        // Note: This is a simplified implementation. In a real app, you would:
        // 1. Use a ZIP library like ZIPFoundation (https://github.com/weichsel/ZIPFoundation)
        // 2. Or implement proper ZIP extraction using Foundation APIs
        // 3. Handle different compression formats and edge cases
        
        // For now, we'll just store the zip file and let the user know they need to extract it manually
        // or you can integrate a proper ZIP library
    }
    
    /// Delete a downloaded resource to free up space
    func deleteResource(_ name: String) throws {
        let resourceURL = documentsURL.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: resourceURL.path) {
            try FileManager.default.removeItem(at: resourceURL)
        }
        downloadedResources.remove(name)
        UserDefaults.standard.set(Array(downloadedResources), forKey: downloadedKey)
    }
}

// MARK: - URLSession Zip Download Extension
extension URLSession {
    func zipDownload(from url: URL, progressHandler: ((Double) -> Void)? = nil) async throws -> (URL, URLResponse) {
        let tempDir = FileManager.default.temporaryDirectory
        let tempFile = tempDir.appendingPathComponent(UUID().uuidString + ".zip")
        
        return try await withCheckedThrowingContinuation { continuation in
            let task = self.downloadTask(with: url) { tempURL, response, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let tempURL = tempURL else {
                    continuation.resume(throwing: NSError(domain: "DownloadError", code: -1))
                    return
                }
                
                do {
                    try FileManager.default.moveItem(at: tempURL, to: tempFile)
                    continuation.resume(returning: (tempFile, response!))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            
            // Note: For real progress tracking, you'd need to use URLSessionDownloadDelegate
            // This is a simplified version
            task.resume()
        }
    }
}