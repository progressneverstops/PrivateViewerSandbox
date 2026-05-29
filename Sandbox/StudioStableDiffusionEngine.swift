//
//  StudioStableDiffusionEngine.swift
//  Private Viewer
//
//  Loads Apple's Core ML Stable Diffusion resources from Application Support and generates images.
//  Models are not bundled; see LocalStableDiffusion/README.md.
//

import CoreML
import Foundation
import StableDiffusion
import UIKit

@available(iOS 16.2, *)
enum StudioStableDiffusionEngine {
    /// Folder that should contain `TextEncoder.mlmodelc`, `Unet.mlmodelc` (or `UnetChunk*.mlmodelc`), `VAEDecoder.mlmodelc`, `vocab.json`, `merges.txt`.
    static var modelsDirectoryURL: URL {
        let id = Bundle.main.bundleIdentifier ?? "PrivateViewer"
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent(id, isDirectory: true)
            .appendingPathComponent("StableDiffusion", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func modelBundleStatusMessage() -> String {
        let path = modelsDirectoryURL.path
        if coreModelResourcesArePresent(at: modelsDirectoryURL) {
            return "Core ML models found — ready to generate."
        }
        return """
        No Core ML bundle at:
        \(path)

        Use Import Core ML folder below (pick the folder that contains TextEncoder.mlmodelc, Unet or UnetChunk1+2, VAEDecoder.mlmodelc, vocab.json, merges.txt). Or copy that folder via Mac + Xcode device container. See LocalStableDiffusion/README.md to convert weights.
        """
    }

    /// True when all pipeline resources exist under Application Support.
    static var modelsAreReady: Bool {
        coreModelResourcesArePresent(at: modelsDirectoryURL)
    }

    /// Copies a user-picked directory (from Files / iCloud) into `modelsDirectoryURL`.
    /// Folder document pickers use `asCopy: false`; this method security-scopes the URL and copies children into the sandbox.
    static func importModels(from pickedFolder: URL) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: pickedFolder.path, isDirectory: &isDir), isDir.boolValue else {
            throw StudioSDError.importFailed("Selected item is not a folder.")
        }

        let dest = modelsDirectoryURL
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)

        let accessing = pickedFolder.startAccessingSecurityScopedResource()
        defer {
            if accessing { pickedFolder.stopAccessingSecurityScopedResource() }
        }

        try copyChildItems(from: pickedFolder, to: dest, fileManager: fm)

        if modelsAreReady { return }

        // User may have chosen a parent folder; try one level of subfolders.
        let subs = try fm.contentsOfDirectory(at: pickedFolder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        for sub in subs {
            let isSubdir = (try? sub.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isSubdir else { continue }
            try copyChildItems(from: sub, to: dest, fileManager: fm)
            if modelsAreReady { return }
        }

        throw StudioSDError.importFailed(
            "Still missing required files. Select the folder that directly contains TextEncoder.mlmodelc, VAEDecoder.mlmodelc, vocab.json, merges.txt, and Unet.mlmodelc (or UnetChunk1 + UnetChunk2)."
        )
    }

    private static func copyChildItems(from source: URL, to dest: URL, fileManager fm: FileManager) throws {
        let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        for src in children {
            let name = src.lastPathComponent
            if name.hasPrefix(".") { continue }
            let dst = dest.appendingPathComponent(name)
            if fm.fileExists(atPath: dst.path) {
                try fm.removeItem(at: dst)
            }
            try fm.copyItem(at: src, to: dst)
        }
    }

    private static func coreModelResourcesArePresent(at base: URL) -> Bool {
        let urls = StableDiffusionPipeline.ResourceURLs(resourcesAt: base)
        let fm = FileManager.default
        guard fm.fileExists(atPath: urls.vocabURL.path),
              fm.fileExists(atPath: urls.mergesURL.path),
              fm.fileExists(atPath: urls.textEncoderURL.path),
              fm.fileExists(atPath: urls.decoderURL.path)
        else { return false }
        let hasUnetSingle = fm.fileExists(atPath: urls.unetURL.path)
        let hasUnetChunks = fm.fileExists(atPath: urls.unetChunk1URL.path)
            && fm.fileExists(atPath: urls.unetChunk2URL.path)
        return hasUnetSingle || hasUnetChunks
    }

    static func generateImage(
        prompt: String,
        stepCount: Int = 22,
        progress: @escaping (Double) -> Void
    ) throws -> UIImage {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw StudioSDError.emptyPrompt
        }
        let base = modelsDirectoryURL
        guard coreModelResourcesArePresent(at: base) else {
            throw StudioSDError.missingModels(modelBundleStatusMessage())
        }

        let pipeline = try StableDiffusionPipeline(
            resourcesAt: base,
            controlNet: [],
            configuration: MLModelConfiguration(),
            disableSafety: true,
            reduceMemory: true
        )
        try pipeline.loadResources()
        defer { pipeline.unloadResources() }

        var configuration = StableDiffusionPipeline.Configuration(prompt: trimmed)
        configuration.stepCount = max(5, min(stepCount, 50))
        configuration.imageCount = 1
        configuration.disableSafety = true

        let images = try pipeline.generateImages(configuration: configuration) { prog in
            let denom = max(prog.stepCount, 1)
            let f = Double(prog.step) / Double(denom)
            DispatchQueue.main.async { progress(f) }
            return true
        }

        guard let first = images.first, let cgImage = first else {
            throw StudioSDError.noImageReturned
        }
        return UIImage(cgImage: cgImage)
    }
}

enum StudioSDError: LocalizedError {
    case emptyPrompt
    case missingModels(String)
    case noImageReturned
    case importFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyPrompt:
            return "Prompt is empty."
        case .missingModels(let msg):
            return msg
        case .noImageReturned:
            return "Image generation produced no output."
        case .importFailed(let msg):
            return msg
        }
    }
}
