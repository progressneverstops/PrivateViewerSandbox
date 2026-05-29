//
//  CDNResourceTracker.swift
//  Private Viewer
//
//  Tracks loading state of CDN resources with error details
//

import SwiftUI

enum ResourceLoadingState {
    case idle
    case loading
    case loaded
    case failed(String) // Error message with stack trace
    
    var icon: String {
        switch self {
        case .idle: return "circle"
        case .loading: return "arrow.clockwise"
        case .loaded: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .idle: return .gray
        case .loading: return .blue
        case .loaded: return .green
        case .failed: return .red
        }
    }
    
    var isLoading: Bool {
        if case .loading = self {
            return true
        }
        return false
    }
    
    var hasError: Bool {
        if case .failed = self {
            return true
        }
        return false
    }
}

class CDNResourceTracker: ObservableObject {
    static let shared = CDNResourceTracker()
    
    @Published var resources: [String: ResourceLoadingState] = [:]
    
    func startLoading(_ resource: String) {
        DispatchQueue.main.async {
            self.resources[resource] = .loading
        }
    }
    
    func markLoaded(_ resource: String) {
        DispatchQueue.main.async {
            self.resources[resource] = .loaded
        }
    }
    
    func markFailed(_ resource: String, error: String, stackTrace: String? = nil) {
        DispatchQueue.main.async {
            var errorMessage = error
            if let stack = stackTrace, !stack.isEmpty {
                errorMessage += "\n\nStack Trace:\n\(stack)"
            }
            self.resources[resource] = .failed(errorMessage)
        }
    }
    
    func reset() {
        DispatchQueue.main.async {
            self.resources.removeAll()
        }
    }
    
    var hasActiveLoads: Bool {
        resources.values.contains { $0.isLoading }
    }
    
    var hasErrors: Bool {
        resources.values.contains { $0.hasError }
    }
    
    var loadingCount: Int {
        resources.values.filter { $0.isLoading }.count
    }
    
    var loadedCount: Int {
        resources.values.filter { if case .loaded = $0 { return true }; return false }.count
    }
}

