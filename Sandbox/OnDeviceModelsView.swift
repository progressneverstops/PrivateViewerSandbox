//
//  OnDeviceModelsView.swift
//  Private Viewer
//
//  On-device model selection & download management.
//  Supports Phi-3 (default), Qwen-7B (for coders), Mistral-7B (research).
//

import SwiftUI
import Darwin
import UserNotifications
import CryptoKit
import UniformTypeIdentifiers
import UIKit


// MARK: - Direct Download Model Data
struct DirectDownloadModel {
    let displayName: String
    let sizeLabel: String
    let files: [(filename: String, url: URL)]
}

// MARK: - Model Files Picker (Multiple Selection)
struct ModelFilesPicker: UIViewControllerRepresentable {
    var onFilesSelected: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [
            UTType.data,
            UTType.json,
            UTType(filenameExtension: "safetensors") ?? .data,
            UTType(filenameExtension: "model") ?? .data
        ])
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        print("[ModelFilesPicker] 🟢 UIDocumentPickerViewController created for multiple files")
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: ModelFilesPicker

        init(_ parent: ModelFilesPicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            print("[ModelFilesPicker] 🟢 Files selected: \(urls.map { $0.lastPathComponent })")
            parent.onFilesSelected(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            print("[ModelFilesPicker] ❌ User cancelled file picker")
        }
    }
}


@available(iOS 18.0, *)
struct OnDeviceModelsView: View {
    @StateObject private var aiManager = AIManager.shared
    @State private var selectedModel: LocalModelType = .phi3
    @State private var downloadingModel: LocalModelType? = nil
    @State private var downloadProgress: Double = 0
    @State private var downloadError: String? = nil
    @State private var showDownloadError = false
    @State private var showRAMWarning = false
    @State private var showInsufficientRAMError = false
    @State private var showStorageWarning = false
    @State private var showHowToCheckRAM = false
    @State private var availableStorage: UInt64 = 0
    @State private var deviceRAM: UInt64 = 0
    @State private var installedModels: Set<String> = []
    @State private var showImporter: Bool = false
    @State private var importError: String? = nil

    private let minRAMRequired: UInt64 = 8 * 1024 * 1024 * 1024  // 8GB minimum
    @State private var importedModels: Set<String> = []  // Track manually imported vs app-downloaded
    private let storageBuffer: UInt64 = 1 * 1024 * 1024 * 1024   // 1GB buffer

    // Direct download models with Hugging Face URLs
    private let directDownloadModels: [DirectDownloadModel] = [
        DirectDownloadModel(
            displayName: "Phi-3.5 mini",
            sizeLabel: "~2.2GB",
            files: [
                ("model.safetensors", URL(string: "https://huggingface.co/mlx-community/Phi-3.5-mini-instruct-4bit/resolve/main/model.safetensors")!),
                ("config.json", URL(string: "https://huggingface.co/mlx-community/Phi-3.5-mini-instruct-4bit/resolve/main/config.json")!),
                ("tokenizer.model", URL(string: "https://huggingface.co/mlx-community/Phi-3.5-mini-instruct-4bit/resolve/main/tokenizer.model")!)
            ]
        ),
        DirectDownloadModel(
            displayName: "Qwen2.5-7B",
            sizeLabel: "~4.8GB",
            files: [
                ("model.safetensors", URL(string: "https://huggingface.co/mlx-community/Qwen2.5-7B-Instruct-4bit/resolve/main/model.safetensors")!),
                ("config.json", URL(string: "https://huggingface.co/mlx-community/Qwen2.5-7B-Instruct-4bit/resolve/main/config.json")!),
                ("tokenizer.json", URL(string: "https://huggingface.co/mlx-community/Qwen2.5-7B-Instruct-4bit/resolve/main/tokenizer.json")!)
            ]
        ),
        DirectDownloadModel(
            displayName: "Mistral-7B",
            sizeLabel: "~4.5GB",
            files: [
                ("model.safetensors", URL(string: "https://huggingface.co/mlx-community/Mistral-7B-Instruct-v0.3-4bit/resolve/main/model.safetensors")!),
                ("config.json", URL(string: "https://huggingface.co/mlx-community/Mistral-7B-Instruct-v0.3-4bit/resolve/main/config.json")!),
                ("tokenizer.model", URL(string: "https://huggingface.co/mlx-community/Mistral-7B-Instruct-v0.3-4bit/resolve/main/tokenizer.model")!)
            ]
        )
    ]

    /// Set to true to enforce strict SHA256 checksum validation on downloads.
    /// During development/testing, set to false to allow downloads without checksum verification.
    /// In production, this should be true and checksums should be filled in.
    private var strictChecksumValidation: Bool {
        UserDefaults.standard.bool(forKey: "strictModelChecksumValidation") // Defaults to false
    }

    enum DownloadError: LocalizedError {
        case insufficientRAM
        case insufficientStorage
        case networkError(String)
        case checksumMismatch
        case downloadFailed(String)

        var errorDescription: String? {
            switch self {
            case .insufficientRAM:
                return "Device has insufficient RAM"
            case .insufficientStorage:
                return "Not enough storage space available"
            case .networkError(let msg):
                return "Network error: \(msg)"
            case .checksumMismatch:
                return "Download corrupted. Will retry."
            case .downloadFailed(let msg):
                return "Download failed: \(msg)"
            }
        }
    }

    enum LocalModelType: String, CaseIterable {
        case phi3 = "Phi-3 (Default)"
        case qwen7b = "Qwen-7B (For Coders)"
        case mistral7b = "Mistral-7B (Research)"

        var description: String {
            switch self {
            case .phi3:
                return "Lightweight on-device model. Best for balanced performance and quality."
            case .qwen7b:
                return "Powerful coder-optimized model. Better code generation and reasoning."
            case .mistral7b:
                return "Research and analysis focused. Great for complex reasoning tasks."
            }
        }

        var estimatedSizeMB: Int {
            switch self {
            case .phi3:
                return 2_200  // ~2.2GB 4-bit quantized
            case .qwen7b:
                return 4_800  // ~4.8GB 4-bit quantized
            case .mistral7b:
                return 4_500  // ~4.5GB 4-bit quantized
            }
        }

        var tokenBudget: Int {
            switch self {
            case .phi3:
                return 4200  // chars for context window
            case .qwen7b:
                return 6400  // larger context for coders
            case .mistral7b:
                return 6400  // larger context for research
            }
        }

        var modelID: String {
            switch self {
            case .phi3:
                return "mlx-community/Phi-3.5-mini-instruct-4bit"
            case .qwen7b:
                return "mlx-community/Qwen2.5-7B-Instruct-4bit"
            case .mistral7b:
                return "mlx-community/Mistral-7B-Instruct-v0.3-4bit"
            }
        }

        var expectedChecksum: String {
            // SHA256 checksums for models (from Hugging Face Hub).
            // During development: set to empty string "" to skip validation, or run app with
            // strictModelChecksumValidation=false and check Console output for calculated checksums.
            // In production: fill with real checksums from Hugging Face Hub model cards or local calculations.
            switch self {
            case .phi3:
                // microsoft/phi-3-mini-4k-instruct
                // To get: Download model once (with strictModelChecksumValidation=false) and read console
                return ""
            case .qwen7b:
                // Qwen/Qwen2.5-7B-Instruct
                return ""
            case .mistral7b:
                // mistralai/Mistral-7B-Instruct-v0.2
                return ""
            }
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            // Device Info & Warnings
            deviceInfoSection

            // Download Error Display
            if let error = downloadError {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Download Error").font(.subheadline.weight(.semibold))
                        Text(error).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button(action: { downloadError = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
                .padding(12)
                .background(Color.orange.opacity(0.08))
                .cornerRadius(10)
                .padding(.horizontal, 16)
            }

            // Direct Model File Downloads Section
            directModelDownloadsSection

            // Import Files Button
            pickFilesButton

            // Model Selection Cards
            VStack(spacing: 12) {
                ForEach(LocalModelType.allCases, id: \.self) { model in
                    modelCard(model)
                }
            }
            .padding(.horizontal, 16)

            Spacer()
        }
        .padding(.bottom, 20)
        .onAppear {
            checkDeviceCapabilities()
            reconcileInstalledModelsWithDisk()
        }
        .sheet(isPresented: $showImporter) {
            ModelFilesPicker { urls in
                print("[OnDeviceModelsView] 📁 ModelFilesPicker returned \(urls.count) files")
                Task {
                    await importFiles(urls)
                }
            }
        }
        .sheet(isPresented: $showHowToCheckRAM) {
            ramCheckWalkthrough
        }
        .alert("Insufficient RAM", isPresented: $showInsufficientRAMError) {
            Button("OK") { }
        } message: {
            Text("Your device has only \(formatBytes(deviceRAM)) RAM. Minimum 8GB required. Consider using cloud models instead.")
        }
        .alert("Download Error", isPresented: $showDownloadError) {
            Button("OK") { }
        } message: {
            Text(downloadError ?? "Unknown error occurred during download.")
        }
        .alert("Import Error", isPresented: .constant(importError != nil)) {
            Button("OK") { importError = nil }
        } message: {
            if let error = importError {
                Text(error)
            }
        }
    }

    // MARK: - Direct Model Downloads Section

    private var directModelDownloadsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Direct Model File Downloads")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(directDownloadModels, id: \.displayName) { model in
                        downloadModelCard(model)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func downloadModelCard(_ model: DirectDownloadModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.displayName)
                .font(.subheadline.weight(.semibold))
            Text(model.sizeLabel)
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(model.files.enumerated()), id: \.offset) { index, file in
                    HStack(spacing: 4) {
                        Text("\(index + 1).")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Link(file.filename, destination: file.url)
                            .font(.caption)
                            .foregroundColor(.blue)
                            .lineLimit(1)

                        Spacer()
                    }
                }
            }
        }
        .padding(10)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(8)
        .frame(width: 220)
    }

    // MARK: - Pick Files Button

    private var pickFilesButton: some View {
        VStack(spacing: 0) {
            Button(action: {
                print("[OnDeviceModelsView] 🟢 Pick Files button tapped - setting showImporter to true")
                showImporter = true
                print("[OnDeviceModelsView] 🟢 showImporter is now: \(showImporter)")
            }) {
                HStack {
                    Image(systemName: "folder.badge.plus")
                    Text("Pick Downloaded Files from Files App")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(Color.green)
                .cornerRadius(8)
            }
            .padding(.horizontal, 16)
        }
    }


    // MARK: - Device Info Section

    private var deviceInfoSection: some View {
        VStack(spacing: 12) {
            // Storage available
            HStack(spacing: 12) {
                Image(systemName: "internaldrive.fill")
                    .foregroundColor(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Available Storage").font(.subheadline.weight(.semibold))
                    Text("\(formatBytes(availableStorage)) available (after \(formatBytes(storageBuffer)) buffer)")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Text(formatBytes(availableStorage))
                    .font(.caption.weight(.bold))
                    .foregroundColor(.blue)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .cornerRadius(10)

            // RAM Status
            HStack(spacing: 12) {
                Image(systemName: deviceRAM >= minRAMRequired ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundColor(deviceRAM >= minRAMRequired ? .green : .red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Device RAM").font(.subheadline.weight(.semibold))
                    Text("\(formatBytes(deviceRAM)) RAM")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button(action: { showHowToCheckRAM = true }) {
                    Text("How to check")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.blue)
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .cornerRadius(10)

            // RAM Warning (if <8GB)
            if deviceRAM < minRAMRequired {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Insufficient RAM").font(.subheadline.weight(.semibold))
                        Text("Device has only \(formatBytes(deviceRAM)). Minimum 8GB required. Local models may crash.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
                .background(Color.red.opacity(0.08))
                .cornerRadius(10)
            } else if showRAMWarning && deviceRAM < 10 * 1024 * 1024 * 1024 {
                // Warning if 8-10GB
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Limited RAM").font(.subheadline.weight(.semibold))
                        Text("Larger models (Qwen/Mistral) may experience slowdowns. Phi-3 recommended.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
                .background(Color.orange.opacity(0.08))
                .cornerRadius(10)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    // MARK: - Model Card

    private func modelCard(_ model: LocalModelType) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.rawValue)
                        .font(.subheadline.weight(.semibold))
                    Text(model.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(model.estimatedSizeMB / 1024).\(String(format: "%01d", (model.estimatedSizeMB % 1024) / 100))GB")
                        .font(.caption.weight(.bold))
                    Text("\(model.tokenBudget) tokens")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            // Selection & Download Button
            HStack(spacing: 12) {
                Button(action: {
                    selectedModel = model
                    // Set provider for ALL roles (Coder, UI Design, Heavy Refactor, Quick Chat)
                    for role in AIRole.allCases {
                        aiManager.setRoleProvider(.local, for: role)
                    }
                    print("🧠 [OnDeviceModelsView] Set \(model.rawValue) as provider for ALL roles")
                }) {
                    HStack {
                        Image(systemName: selectedModel == model ? "checkmark.circle.fill" : "circle")
                        Text(selectedModel == model ? "Selected" : "Select")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(selectedModel == model ? .white : .blue)
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(
                        selectedModel == model
                            ? Color.blue
                            : Color.blue.opacity(0.1)
                    )
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)

                // Status and action button
                if installedModels.contains(model.modelID) {
                    // Model is installed - show delete option
                    Menu {
                        Button(role: .destructive) {
                            deleteModel(model)
                        } label: {
                            Label("Delete Model", systemImage: "trash")
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(importedModels.contains(model.modelID) ? "Imported" : "Downloaded")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.green)
                                Text(importedModels.contains(model.modelID) ? "via Files" : "via App")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(Color.green.opacity(0.1))
                        .cornerRadius(8)
                    }
                } else if downloadingModel == model {
                    // Currently downloading
                    VStack(spacing: 4) {
                        HStack(spacing: 8) {
                            ProgressView(value: downloadProgress)
                                .tint(.blue)
                            Text("\(Int(downloadProgress * 100))%")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.blue)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
                } else {
                    // Available for download from network
                    Button(action: { downloadModel(model) }) {
                        HStack {
                            Image(systemName: "icloud.and.arrow.down")
                            Text("Download")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(deviceRAM >= minRAMRequired ? Color.green : Color.gray)
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canDownload(model))
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    // MARK: - Helpers

    private func canDownload(_ model: LocalModelType) -> Bool {
        let requiredBytes = UInt64(model.estimatedSizeMB) * 1024 * 1024
        let hasEnoughStorage = availableStorage >= (requiredBytes + storageBuffer)
        let hasEnoughRAM = deviceRAM >= minRAMRequired
        let notAlreadyDownloading = downloadingModel == nil
        return hasEnoughStorage && hasEnoughRAM && notAlreadyDownloading
    }

    private func downloadModel(_ model: LocalModelType) {
        print("🚀 Download initiated for s", model.rawValue)

        // Check RAM first
        if deviceRAM < minRAMRequired {
            print("❌ Insufficient RAM: lld GB available, need 8GB", deviceRAM / 1_000_000_000)
            showInsufficientRAMError = true
            return
        }

        let requiredBytes = UInt64(model.estimatedSizeMB) * 1024 * 1024

        // Check storage with buffer
        if availableStorage < (requiredBytes + storageBuffer) {
            print("❌ Insufficient storage: lld GB available, need lld GB", availableStorage / 1_000_000_000, (requiredBytes + storageBuffer) / 1_000_000_000)
            showStorageWarning = true
            return
        }

        print("✅ Device checks passed (RAM: lld GB, Storage: lld GB)", deviceRAM / 1_000_000_000, availableStorage / 1_000_000_000)

        // Request notification permission
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error = error {
                print("⚠️ Notification permission error: \(error.localizedDescription)")
            }
            print("📲 Notification permission: \(granted ? "granted" : "denied")")
        }

        // Start background download
        downloadingModel = model
        downloadProgress = 0
        downloadError = nil

        print("📦 Starting MLXLocalEngine download task")

        Task {
            do {
                // Show start notification
                await sendNotification(
                    title: "Downloading \(model.rawValue)",
                    body: "Starting download... (Estimated \(model.estimatedSizeMB / 1024).\(String(format: "%01d", (model.estimatedSizeMB % 1024) / 100))GB)"
                )

                // Load model with progress callback
                
                    print("📥 Calling MLXLocalEngine.shared.loadModel()")
                    try await MLXLocalEngine.shared.loadModel { progress in
                        DispatchQueue.main.async {
                            print(String(format: "📊 Download progress: %.1f%%", progress * 100))
                            self.downloadProgress = progress

                            // Send milestone notifications
                            if progress > 0.25 && progress < 0.26 {
                                Task { await self.sendNotification(title: "Download 25% complete", body: model.rawValue) }
                            } else if progress > 0.5 && progress < 0.51 {
                                Task { await self.sendNotification(title: "Download 50% complete", body: model.rawValue) }
                            } else if progress > 0.75 && progress < 0.76 {
                                Task { await self.sendNotification(title: "Download 75% complete", body: model.rawValue) }
                            }
                        }
                    }
                    print("✅ MLXLocalEngine.loadModel() completed")

                // Verify with checksum (if strict validation enabled)
                if strictChecksumValidation {
                    print("🔐 Verifying model checksum (strict mode)")
                    let calculatedChecksum = await calculateModelChecksum(model)

                    guard !calculatedChecksum.isEmpty else {
                        print("❌ Checksum calculation failed")
                        throw DownloadError.downloadFailed("Failed to calculate model checksum")
                    }

                    guard calculatedChecksum == model.expectedChecksum else {
                        print("❌ Checksum mismatch! Expected: \(model.expectedChecksum), Got: \(calculatedChecksum)")
                        throw DownloadError.checksumMismatch
                    }

                    print("✅ Checksum verified for \(model.rawValue)")
                } else {
                    // During development/testing: calculate and log checksum for reference
                    print("📊 Dev mode: calculating checksum for reference")
                    let calculatedChecksum = await calculateModelChecksum(model)
                    if !calculatedChecksum.isEmpty {
                        print("📊 CHECKSUM DATA (for updating expectedChecksum):")
                        print("Model: \(model.rawValue)")
                        print("ID: \(model.modelID)")
                        print("Calculated: \(calculatedChecksum)")
                    } else {
                        print("⚠️ No model files found for checksum (download may have failed)")
                    }
                }

                // Download successful
                print("✅ Download and verification complete for \(model.rawValue)")
                DispatchQueue.main.async {
                    self.downloadProgress = 1.0
                    self.installedModels.insert(model.modelID)

                    // Save installed models to UserDefaults
                    UserDefaults.standard.set(Array(self.installedModels), forKey: "installedLocalModels")

                    // Flag model as downloaded for MLXLocalEngine offline mode on next launch
                    if model == .phi3 {
                        UserDefaults.standard.set(true, forKey: "phi3ModelDownloadedOnce")
                        print("[Download] ✅ Set phi3ModelDownloadedOnce flag - will use offline Caches on next launch")
                    }

                    // Mark download complete and clear state
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.downloadingModel = nil
                    }

                    // Send completion notification
                    Task {
                        await self.sendNotification(
                            title: "✅ Download Complete",
                            body: "\(model.rawValue) is ready to use"
                        )
                    }
                }
            } catch {
                print("❌ Download error: \(error.localizedDescription)")
                // Handle download errors with retry logic
                handleDownloadError(error, for: model, retryCount: 0)
            }
        }
    }

    private func deleteModel(_ model: LocalModelType) {
        DispatchQueue.main.async {
            // Remove from installed models list
            installedModels.remove(model.modelID)
            importedModels.remove(model.modelID)
            UserDefaults.standard.set(Array(installedModels), forKey: "installedLocalModels")
            UserDefaults.standard.set(Array(importedModels), forKey: "importedLocalModels")

            // Delete model cache directory (with models-- prefix per HubApi expectations)
            let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            let modelDir = cacheURL.appendingPathComponent("huggingface/hub/models--\(model.modelID.replacingOccurrences(of: "/", with: "--"))")

            do {
                try FileManager.default.removeItem(at: modelDir)
                print("[OnDeviceModelsView] ✅ Deleted model: \(model.rawValue)")

                // Send notification
                Task {
                    await sendNotification(
                        title: "Model Deleted",
                        body: "\(model.rawValue) has been removed to free up storage"
                    )
                }
            } catch {
                print("[OnDeviceModelsView] ⚠️ Failed to delete model: \(error)")
            }
        }
    }

    private func handleDownloadError(_ error: Error, for model: LocalModelType, retryCount: Int) {
        print("⚠️ Download error (retry \(retryCount)/3): \(error.localizedDescription)")

        DispatchQueue.main.async {
            let errorMsg = error.localizedDescription
            self.downloadError = "\(errorMsg)\n(Retry \(retryCount + 1)/3)"

            // Auto-retry up to 3 times
            if retryCount < 2 {
                let retryDelay = Double(retryCount + 1)
                print(String(format: "🔄 Retrying in %.1f seconds...", retryDelay))
                DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay) {
                    Task {
                        do {
                            print("🔄 Retry attempt \(retryCount + 1): calling MLXLocalEngine.shared.loadModel()")
                            try await MLXLocalEngine.shared.loadModel { progress in
                                DispatchQueue.main.async {
                                    self.downloadProgress = progress
                                    print(String(format: "📊 Retry progress: %.1f%%", progress * 100))
                                }
                            }
                            // Retry successful - continue with normal flow
                            print("✅ Retry successful")
                            self.downloadProgress = 1.0
                            self.installedModels.insert(model.modelID)
                            UserDefaults.standard.set(Array(self.installedModels), forKey: "installedLocalModels")
                            self.downloadingModel = nil
                        } catch {
                            print("❌ Retry failed: \(error.localizedDescription)")
                            self.handleDownloadError(error, for: model, retryCount: retryCount + 1)
                        }
                    }
                }
            } else {
                // Final failure after 3 retries
                print("❌ Download failed after 3 retries for \(model.rawValue)")
                self.showDownloadError = true
                self.downloadingModel = nil

                Task {
                    await self.sendNotification(
                        title: "❌ Download Failed",
                        body: "Failed to download \(model.rawValue) after 3 retries"
                    )
                }
            }
        }
    }

    private func calculateModelChecksum(_ model: LocalModelType) async -> String {
        // Calculate SHA256 checksum of the downloaded model files
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let modelDir = cacheURL.appendingPathComponent("huggingface/hub/models--\(model.modelID.replacingOccurrences(of: "/", with: "--"))")

        print("🔍 Looking for model files in: \(modelDir.path)")

        // Get all files in the model directory (recursively)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: modelDir.path) else {
            print("❌ Model directory not found: \(modelDir.path)")
            return ""
        }

        print("✅ Model directory exists")

        // For Hugging Face Hub models, calculate checksum of the main safetensors or model file
        // Usually stored as snapshots/*/model.safetensors or similar
        var modelFiles: [URL] = []

        // Use synchronous file enumeration to avoid async context issues
        do {
            let fileURLs = try fileManager.contentsOfDirectory(at: modelDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])

            func enumerateFiles(_ dirURL: URL) {
                if let contents = try? fileManager.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    for fileURL in contents {
                        let fileName = fileURL.lastPathComponent
                        if fileName.hasSuffix(".safetensors") || fileName.hasSuffix(".bin") {
                            modelFiles.append(fileURL)
                            print("📦 Found model file:", fileName)
                        }

                        // Recursively check subdirectories (e.g., snapshots)
                        var isDir: ObjCBool = false
                        if fileManager.fileExists(atPath: fileURL.path, isDirectory: &isDir), isDir.boolValue {
                            enumerateFiles(fileURL)
                        }
                    }
                }
            }

            enumerateFiles(modelDir)
        } catch {
            print("Error enumerating directory:", error.localizedDescription)
        }

        print("📊 Found \(modelFiles.count) model files")

        guard !modelFiles.isEmpty else {
            print("⚠️ No .safetensors or .bin files found in model directory")
            return ""
        }

        // Sort files for consistent ordering
        modelFiles.sort { $0.path < $1.path }

        // Calculate combined checksum of all model files
        return await calculateCombinedChecksum(for: modelFiles)
    }

    private func calculateCombinedChecksum(for files: [URL]) async -> String {
        var hasher = SHA256()
        var totalBytes: UInt64 = 0

        for fileURL in files {
            do {
                let data = try Data(contentsOf: fileURL)
                let fileSize = UInt64(data.count)
                totalBytes += fileSize
                hasher.update(data: data)
                print("✅ Hashed \(fileURL.lastPathComponent) (\(fileSize) bytes)")
            } catch {
                print("❌ Error reading file for checksum: \(fileURL.path) - \(error.localizedDescription)")
                return ""
            }
        }

        let digest = hasher.finalize()
        let checksum = digest.map { String(format: "%02hhx", $0) }.joined()
        print("✅ Checksum calculated for \(totalBytes) bytes: \(checksum)")
        return checksum
    }

    private func sendNotification(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )

        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            print("[OnDeviceModelsView] Failed to send notification: \(error)")
        }
    }

    private func checkDeviceCapabilities() {
        // Check available storage from ROOT volume (not document directory)
        // This gives accurate device-wide free space
        let fileManager = FileManager.default
        do {
            let resourceKeys: [URLResourceKey] = [.volumeAvailableCapacityKey, .volumeTotalCapacityKey]
            let attributes = try URL(fileURLWithPath: "/").resourceValues(forKeys: Set(resourceKeys))

            if let available = attributes.volumeAvailableCapacity {
                availableStorage = UInt64(available)
                print("📊 Device storage: \(available / 1_000_000_000) GB available")
            } else {
                print("⚠️ Failed to read volume available capacity")
                availableStorage = 0
            }

            if let total = attributes.volumeTotalCapacity {
                let used = total - Int(availableStorage)
                print("📊 Device storage total: \(total / 1_000_000_000) GB, used: \(used / 1_000_000_000) GB")
            }
        } catch {
            print("❌ Error reading storage: \(error.localizedDescription)")
            availableStorage = 0
        }

        // Detect actual device RAM using Darwin
        var physicalMemory: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        let result = sysctlbyname("hw.memsize", &physicalMemory, &size, nil, 0)

        if result == 0 {
            deviceRAM = physicalMemory
            showRAMWarning = deviceRAM < 10 * 1024 * 1024 * 1024  // Less than 10GB
            print("📊 Device RAM: \(physicalMemory / 1_000_000_000) GB")
        } else {
            // Fallback: assume device has at least 6GB if detection fails
            deviceRAM = 6 * 1024 * 1024 * 1024
            print("⚠️ RAM detection failed, assuming 6GB")
        }

        // Load installed models from UserDefaults
        if let saved = UserDefaults.standard.array(forKey: "installedLocalModels") as? [String] {
            installedModels = Set(saved)
            print("📦 Loaded \(saved.count) installed models from UserDefaults")
        }

        // Load imported (manually imported) models from UserDefaults
        if let saved = UserDefaults.standard.array(forKey: "importedLocalModels") as? [String] {
            importedModels = Set(saved)
            print("📦 Loaded \(saved.count) imported models from UserDefaults")
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    // MARK: - RAM Check Walkthrough

    private var ramCheckWalkthrough: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 12) {
                        Text("How to Check Your Device RAM")
                            .font(.title3.weight(.bold))
                        Text("Follow these steps to see how much RAM your iPhone has:")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Step 1
                    stepCard(
                        number: "1",
                        title: "Open Settings",
                        description: "Tap the Settings app on your home screen"
                    )

                    // Step 2
                    stepCard(
                        number: "2",
                        title: "Go to General",
                        description: "Scroll down and tap 'General'"
                    )

                    // Step 3
                    stepCard(
                        number: "3",
                        title: "Select About",
                        description: "In General, tap 'About' at the top"
                    )

                    // Step 4
                    stepCard(
                        number: "4",
                        title: "Find Memory",
                        description: "Scroll down to find 'Memory' — this shows your total RAM"
                    )

                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            Image(systemName: "info.circle.fill")
                                .foregroundColor(.blue)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Minimum Required").font(.subheadline.weight(.semibold))
                                Text("On-device models require at least 8GB RAM. Devices with less may experience crashes.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(12)
                        .background(Color.blue.opacity(0.08))
                        .cornerRadius(10)
                    }

                    Spacer()
                }
                .padding(16)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showHowToCheckRAM = false }
                }
            }
        }
    }

    private func stepCard(number: String, title: String, description: String) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.blue)
                .frame(width: 32, height: 32)
                .overlay(Text(number).foregroundColor(.white).font(.subheadline.weight(.bold)))

            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(description).font(.caption).foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(10)
    }

    // MARK: - File Import Handler

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            Task {
                await importFiles(urls)
            }
        case .failure(let error):
            importError = "Failed to import files: \(error.localizedDescription)"
            print("[OnDeviceModelsView] ❌ File import error: \(error)")
        }
    }

    private func importFiles(_ urls: [URL]) async {
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let modelID = selectedModel.modelID
        // Step 5 (corrected): Use models-- prefix to match HubApi expectations
        let modelDir = cacheURL.appendingPathComponent("huggingface/hub/models--\(modelID.replacingOccurrences(of: "/", with: "--"))")

        // Create directory if needed
        do {
            try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true, attributes: nil)
        } catch {
            DispatchQueue.main.async {
                self.importError = "Failed to create model directory: \(error.localizedDescription)"
            }
            return
        }

        // Copy each file
        for url in urls {
            let fileName = url.lastPathComponent
            let destinationURL = modelDir.appendingPathComponent(fileName)

            do {
                // Request security scope
                guard url.startAccessingSecurityScopedResource() else {
                    throw NSError(domain: "FileImport", code: -1, userInfo: [NSLocalizedDescriptionKey: "Cannot access file: \(fileName)"])
                }

                defer { url.stopAccessingSecurityScopedResource() }

                // Copy file
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                try FileManager.default.copyItem(at: url, to: destinationURL)
                print("[OnDeviceModelsView] ✅ Imported file: \(fileName) to \(modelDir.path)")
            } catch {
                DispatchQueue.main.async {
                    self.importError = "Failed to import \(fileName): \(error.localizedDescription)"
                }
                print("[OnDeviceModelsView] ❌ Failed to import \(fileName): \(error)")
                return
            }
        }

        // Update state on main thread
        DispatchQueue.main.async {
            self.installedModels.insert(modelID)
            self.importedModels.insert(modelID)
            UserDefaults.standard.set(Array(self.installedModels), forKey: "installedLocalModels")
            UserDefaults.standard.set(Array(self.importedModels), forKey: "importedLocalModels")
            print("[OnDeviceModelsView] ✅ Successfully imported all files for \(self.selectedModel.rawValue)")
        }
    }


    // MARK: - Reconciliation Helper

    private func reconcileInstalledModelsWithDisk() {
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        var reconciled = installedModels

        for model in LocalModelType.allCases {
            let modelID = model.modelID
            let modelDir = cacheURL.appendingPathComponent("huggingface/hub/models--\(modelID.replacingOccurrences(of: "/", with: "--"))")

            let fileManager = FileManager.default
            var hasAllFiles = false

            if fileManager.fileExists(atPath: modelDir.path) {
                // Check if all required files are present
                do {
                    let contents = try fileManager.contentsOfDirectory(atPath: modelDir.path)
                    let hasSafetensors = contents.contains { $0.hasSuffix(".safetensors") }
                    let hasConfig = contents.contains { $0 == "config.json" }
                    let hasTokenizer = contents.contains { $0.hasSuffix(".model") || $0.hasSuffix(".json") && $0.contains("tokenizer") }

                    hasAllFiles = hasSafetensors && hasConfig && hasTokenizer
                } catch {
                    print("[OnDeviceModelsView] ⚠️ Error reading model directory: \(error)")
                }
            }

            if hasAllFiles {
                reconciled.insert(modelID)
                print("[OnDeviceModelsView] ✅ Verified model on disk: \(model.rawValue)")
            } else {
                reconciled.remove(modelID)
                print("[OnDeviceModelsView] ⚠️ Model missing on disk: \(model.rawValue)")
            }
        }

        DispatchQueue.main.async {
            self.installedModels = reconciled
            UserDefaults.standard.set(Array(reconciled), forKey: "installedLocalModels")
        }
    }
}


@available(iOS 18.0, *)
#Preview {
    OnDeviceModelsView()
}
