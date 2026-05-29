//
//  DocumentPicker.swift
//  Private Viewer
//
//  File picker for importing HTML/React/JavaScript files
//

import SwiftUI
import UniformTypeIdentifiers

struct DocumentPicker: UIViewControllerRepresentable {
    let onFilePicked: (URL) -> Void
    
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Support HTML, JavaScript, JSX, and text files
        var contentTypes: [UTType] = [.html, .text, .plainText]
        
        // Add JavaScript file types if available
        if let jsType = UTType(filenameExtension: "js") {
            contentTypes.append(jsType)
        }
        if let jsxType = UTType(filenameExtension: "jsx") {
            contentTypes.append(jsxType)
        }
        
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        // No updates needed
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onFilePicked: onFilePicked)
    }
    
    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onFilePicked: (URL) -> Void
        
        init(onFilePicked: @escaping (URL) -> Void) {
            self.onFilePicked = onFilePicked
        }
        
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { 
                print("DocumentPicker: No URL provided")
                return
            }
            
            // Check if URL is already accessible (temp file or app sandbox)
            let isAccessible = url.path.contains("/tmp/") || 
                              url.path.contains("/Temporary/") ||
                              url.path.contains("/tmp/com.") ||
                              url.startAccessingSecurityScopedResource()
            
            // Copy the file data while we have access, then pass it along
            // This ensures we have the data even after access is revoked
            do {
                let fileData = try Data(contentsOf: url)
                
                // Create temp file with sanitized name (handle spaces and special chars)
                let sanitizedName = url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.lastPathComponent
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(sanitizedName)
                
                // Remove existing temp file if it exists
                if FileManager.default.fileExists(atPath: tempURL.path) {
                    try? FileManager.default.removeItem(at: tempURL)
                }
                
                try fileData.write(to: tempURL)
                
                // Stop accessing the original security-scoped resource if we started it
                if isAccessible && !url.path.contains("/tmp/") && !url.path.contains("/Temporary/") && !url.path.contains("/tmp/com.") {
                    url.stopAccessingSecurityScopedResource()
                }
                
                print("✅ DocumentPicker: Copied file to temp: \(tempURL.path)")
                
                // Pass the temp URL to the handler
                onFilePicked(tempURL)
            } catch {
                print("❌ DocumentPicker: Error copying file: \(error.localizedDescription)")
                print("   Source URL: \(url.path)")
                if isAccessible && !url.path.contains("/tmp/") && !url.path.contains("/Temporary/") && !url.path.contains("/tmp/com.") {
                    url.stopAccessingSecurityScopedResource()
                }
            }
        }
        
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            // Handle cancellation if needed
        }
    }
}

