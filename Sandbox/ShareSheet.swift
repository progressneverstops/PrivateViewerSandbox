//
//  ShareSheet.swift
//  Private Viewer
//
//  UIActivityViewController wrapper for sharing files and content
//

import SwiftUI
import UIKit

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var excludedActivityTypes: [UIActivity.ActivityType]? = nil
    var onComplete: ((Bool) -> Void)? = nil
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: items,
            applicationActivities: nil
        )
        controller.excludedActivityTypes = excludedActivityTypes
        controller.completionWithItemsHandler = { _, completed, _, _ in
            onComplete?(completed)
        }

        // Configure dark mode support
        configureDarkModeSupport(for: controller)

        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}

    // MARK: - Dark Mode Support
    private func configureDarkModeSupport(for controller: UIActivityViewController) {
        // Let the system handle appearance (don't force light mode)
        controller.overrideUserInterfaceStyle = .unspecified

        // Configure popover presentation controller for iPad
        if let popoverController = controller.popoverPresentationController {
            popoverController.permittedArrowDirections = [.any]
            popoverController.backgroundColor = UIColor { traitCollection in
                traitCollection.userInterfaceStyle == .dark
                    ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
                    : UIColor(white: 0.98, alpha: 1.0)
            }
        }
    }
}

// Extension to create share items from HTMLFile
extension HTMLFile {
    /// Create shareable items for the file
    func shareItems() -> [Any] {
        var items: [Any] = []
        
        // Add file URL for sharing the actual file
        items.append(fileURL)
        
        // Add file content as text (useful for copy to clipboard)
        if let content = content {
            items.append(content)
        }
        
        return items
    }
    
    /// Create a temporary file with custom name for sharing
    func createShareableFile() -> URL? {
        guard let content = content else { return nil }
        
        let tempDir = FileManager.default.temporaryDirectory
        let shareURL = tempDir.appendingPathComponent(fileName)
        
        do {
            try content.write(to: shareURL, atomically: true, encoding: .utf8)
            return shareURL
        } catch {
            print("Error creating shareable file: \(error)")
            return nil
        }
    }
}

// Preview screenshot capture helper
struct PreviewCapture {
    static func captureWebView(_ webView: WKWebView, completion: @escaping (UIImage?) -> Void) {
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = 375 // iPhone width
        
        webView.takeSnapshot(with: config) { image, error in
            if let error = error {
                print("Snapshot error: \(error)")
                completion(nil)
            } else {
                completion(image)
            }
        }
    }
}

import WebKit

