//
//  BrowserManager.swift
//  Private Viewer
//
//  Lightweight in-app browser state + navigation controller.
//  Supports multiple tabs and persisted favorites.
//

import Foundation
import SwiftUI
import WebKit

struct BrowserTab: Identifiable, Equatable {
    let id: UUID
    var urlString: String
    var title: String
    
    init(id: UUID = UUID(), urlString: String = "", title: String = "") {
        self.id = id
        self.urlString = urlString
        self.title = title
    }
    
    var displayTitle: String {
        if !title.isEmpty { return title }
        if !urlString.isEmpty, let url = URL(string: urlString), let host = url.host { return host }
        return "New Tab"
    }
}

struct BrowserFavorite: Identifiable, Equatable, Codable {
    var id: UUID
    var title: String
    var urlString: String
    var addedAt: Date
    
    init(id: UUID = UUID(), title: String, urlString: String, addedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.addedAt = addedAt
    }
}

final class BrowserManager: ObservableObject {
    static let shared: BrowserManager = {
        print("🟢 [BrowserManager] Creating shared instance")
        return BrowserManager()
    }()

    @Published var urlString: String = ""
    @Published var pageTitle: String = ""
    @Published var isLoading: Bool = false
    
    // Tabs: single WebView shows the active tab; switching loads that tab's URL.
    @Published var tabs: [BrowserTab] = [BrowserTab()]
    @Published var activeTabId: UUID?
    
    // Favorites (persisted to UserDefaults)
    @Published var favorites: [BrowserFavorite] = []
    private let favoritesKey = "browser_favorites"
    
    var activeTab: BrowserTab? {
        get {
            guard let id = activeTabId else { return tabs.first }
            return tabs.first { $0.id == id } ?? tabs.first
        }
        set {
            guard let t = newValue, let idx = tabs.firstIndex(where: { $0.id == t.id }) else { return }
            tabs[idx] = t
        }
    }

    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var showConsole: Bool = false
    @Published var isLocalhost: Bool = false
    @Published var detectedPort: Int? = nil
    @Published var connectionError: String? = nil
    @Published var retryCount: Int = 0

    // One-shot navigation trigger for the view layer.
    @Published private(set) var pendingNavigationURL: URL?

    weak var webView: WKWebView?
    
    // Common development ports (3000, 3001, 3002, 3003, 8000, 8080, 5000, etc.)
    static let commonPorts: [Int] = [3000, 3001, 3002, 3003, 8000, 8001, 8002, 8003, 8080, 5000, 5001, 5002, 5003]
    
    @Published var detectedServerPorts: [Int] = [] // Ports where servers are detected
    
    /// When set to a URL string, the app should present the in-app browser and navigate here (e.g. from Settings → AI Providers or AI header "Fix in browser").
    @Published var presentBrowserWithURL: String? = nil

    private init() {
        activeTabId = tabs.first?.id
        loadFavorites()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleServerDetected(_:)),
            name: NSNotification.Name("ServerDetectedOnPort"),
            object: nil
        )
    }
    
    // MARK: - Tabs
    func addTab() {
        let tab = BrowserTab()
        DispatchQueue.main.async {
            self.tabs.append(tab)
            self.activeTabId = tab.id
            self.urlString = ""
            self.pageTitle = ""
            self.pendingNavigationURL = nil
            self.connectionError = nil
        }
    }
    
    func closeTab(id: UUID) {
        DispatchQueue.main.async {
            guard self.tabs.count > 1, let idx = self.tabs.firstIndex(where: { $0.id == id }) else { return }
            let wasActive = self.activeTabId == id
            self.tabs.remove(at: idx)
            if wasActive {
                let newActive = self.tabs[min(idx, self.tabs.count - 1)]
                self.activeTabId = newActive.id
                self.urlString = newActive.urlString
                self.pageTitle = newActive.title
                if let url = URL(string: newActive.urlString) {
                    self.pendingNavigationURL = url
                } else {
                    self.pendingNavigationURL = nil
                }
            } else if self.activeTabId == nil {
                self.activeTabId = self.tabs.first?.id
            }
        }
    }
    
    func switchToTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        DispatchQueue.main.async {
            self.activeTabId = id
            self.urlString = tab.urlString
            self.pageTitle = tab.title
            self.connectionError = nil
            if !tab.urlString.isEmpty, let url = URL(string: tab.urlString) {
                self.pendingNavigationURL = url
            } else {
                self.pendingNavigationURL = URL(string: "about:blank")
            }
        }
    }
    
    /// Call from refreshNavigationState to keep the active tab in sync with the WebView.
    func updateActiveTabFromWebView(url: URL?, title: String?) {
        DispatchQueue.main.async {
            guard let id = self.activeTabId, let idx = self.tabs.firstIndex(where: { $0.id == id }) else { return }
            if let url = url {
                self.tabs[idx].urlString = url.absoluteString
            }
            if let title = title {
                self.tabs[idx].title = title
            }
        }
    }
    
    // MARK: - Favorites
    private func loadFavorites() {
        guard let data = UserDefaults.standard.data(forKey: favoritesKey),
              let decoded = try? JSONDecoder().decode([BrowserFavorite].self, from: data) else { return }
        favorites = decoded.sorted { $0.addedAt > $1.addedAt }
    }
    
    private func saveFavorites() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: favoritesKey)
    }
    
    func addFavorite(title: String, urlString: String) {
        let fav = BrowserFavorite(title: title.isEmpty ? (URL(string: urlString)?.host ?? "Bookmark") : title, urlString: urlString)
        DispatchQueue.main.async {
            if !self.favorites.contains(where: { $0.urlString == urlString }) {
                self.favorites.insert(fav, at: 0)
                self.saveFavorites()
            }
        }
    }
    
    func removeFavorite(id: UUID) {
        DispatchQueue.main.async {
            self.favorites.removeAll { $0.id == id }
            self.saveFavorites()
        }
    }
    
    func isFavorite(urlString: String) -> Bool {
        favorites.contains { $0.urlString == urlString }
    }
    
    func toggleFavorite(currentTitle: String, currentURL: String) {
        if isFavorite(urlString: currentURL) {
            if let fav = favorites.first(where: { $0.urlString == currentURL }) {
                removeFavorite(id: fav.id)
            }
        } else {
            addFavorite(title: currentTitle, urlString: currentURL)
        }
    }
    
    func navigateToFavorite(_ favorite: BrowserFavorite) {
        navigate(to: favorite.urlString)
    }
    
    @objc private func handleServerDetected(_ notification: Notification) {
        guard let port = notification.userInfo?["port"] as? Int else { return }
        DispatchQueue.main.async {
            if !self.detectedServerPorts.contains(port) {
                self.detectedServerPorts.append(port)
            }
        }
    }

    func navigate(to input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        guard let url = Self.normalizeURL(from: trimmed) else {
            DispatchQueue.main.async {
                self.connectionError = "Invalid URL format"
            }
            return
        }

        DispatchQueue.main.async {
            self.urlString = url.absoluteString
            self.pendingNavigationURL = url
            self.connectionError = nil
            self.retryCount = 0
            self.updateLocalhostStatus(for: url)
            if let id = self.activeTabId, let idx = self.tabs.firstIndex(where: { $0.id == id }) {
                self.tabs[idx].urlString = url.absoluteString
                self.tabs[idx].title = ""
            }
        }
    }
    
    func navigateToPort(_ port: Int) {
        navigate(to: "localhost:\(port)")
    }
    
    private func updateLocalhostStatus(for url: URL) {
        let host = url.host?.lowercased() ?? ""
        let isLocal = host == "localhost" || host == "127.0.0.1" || host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasPrefix("172.")
        let port = isLocal ? url.port : nil
        
        // Simple async dispatch - no need for Task.yield()
        DispatchQueue.main.async {
            self.isLocalhost = isLocal
            self.detectedPort = port
        }
    }

    /// Returns the pending URL if any; clears it asynchronously to avoid publishing during view updates (updateUIView).
    func consumePendingNavigationURL() -> URL? {
        let url = pendingNavigationURL
        if url != nil {
            DispatchQueue.main.async { [weak self] in
                self?.pendingNavigationURL = nil
            }
        }
        return url
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reloadOrStop() {
        guard let webView else { return }
        if webView.isLoading {
            webView.stopLoading()
        } else {
            webView.reload()
        }
        // Defer state refresh to avoid publishing during view updates
        DispatchQueue.main.async {
            self.refreshNavigationState(from: webView)
        }
    }

    func loadHome() {
        navigate(to: "https://duckduckgo.com")
    }

    func refreshNavigationState(from webView: WKWebView) {
        // Capture values immediately to avoid accessing webView later
        let canGoBack = webView.canGoBack
        let canGoForward = webView.canGoForward
        let isLoading = webView.isLoading
        let pageTitle = webView.title ?? ""
        let url = webView.url
        
        // Defer to next run loop to ensure we're outside view update cycle
        DispatchQueue.main.async {
            self.canGoBack = canGoBack
            self.canGoForward = canGoForward
            self.isLoading = isLoading
            self.pageTitle = pageTitle
            if let url = url {
                self.urlString = url.absoluteString
                self.updateActiveTabFromWebView(url: url, title: pageTitle.isEmpty ? nil : pageTitle)
                DispatchQueue.main.async {
                    self.updateLocalhostStatus(for: url)
                }
            }
        }
    }
    
    func handleConnectionError(_ error: Error) {
        let errorDescription = error.localizedDescription.lowercased()
        var errorMessage: String? = nil
        
        if errorDescription.contains("timed out") || errorDescription.contains("timeout") {
            errorMessage = "Connection timed out. Server may not be running."
        } else if errorDescription.contains("cors") || errorDescription.contains("cross-origin") {
            errorMessage = "CORS_ERROR" // Special flag for CORS help
        } else if errorDescription.contains("could not connect") || errorDescription.contains("network") {
            errorMessage = "Could not connect to server. Check if server is running."
        }
        
        DispatchQueue.main.async {
            self.connectionError = errorMessage
        }
    }
    
    func retryConnection() {
        retryCount += 1
        connectionError = nil
        webView?.reload()
    }

    private static func normalizeURL(from input: String) -> URL? {
        // Allow explicit protocols (http://, https://, about:, etc.)
        if input.contains("://") || input.hasPrefix("about:") {
            return URL(string: input)
        }

        // Handle localhost/127.0.0.1 - use http:// (not https://)
        if input.hasPrefix("localhost") || input.hasPrefix("127.0.0.1") {
            // Extract port if present (e.g., "localhost:3000" or ":3000")
            if let httpURL = URL(string: "http://\(input)") {
                // Validate port range (3000-9999 for dev ports)
                if let port = httpURL.port, port < 3000 || port > 9999 {
                    return nil // Invalid port range
                }
                return httpURL
            }
        }

        // Handle bare port numbers (e.g., ":3000" or "3000")
        if input.hasPrefix(":") {
            let portString = String(input.dropFirst())
            if let port = Int(portString), port >= 3000 && port <= 9999 {
                return URL(string: "http://localhost:\(port)")
            }
        }

        // Handle just a number (e.g., "3000")
        if let port = Int(input), port >= 3000 && port <= 9999 {
            return URL(string: "http://localhost:\(port)")
        }

        // For internet URLs (contains dots), assume https://
        if input.contains(".") {
            if let httpsURL = URL(string: "https://\(input)") {
                return httpsURL
            }
        }

        // Fallback: try as-is
        return URL(string: input)
    }
}

// MARK: - Browser Overlay Modifier

/// Reusable modifier that watches `BrowserManager.presentBrowserWithURL` and presents
/// a `.fullScreenCover` with BrowserView **from the current presentation context**.
///
/// Apply this to any sheet or fullScreenCover content that might trigger the browser.
/// Because the `.fullScreenCover` is attached to the sheet's own view hierarchy, it
/// layers correctly on top — solving the invisible-browser-behind-sheet problem.

private struct BrowserOverlayModifier: ViewModifier {
    @ObservedObject private var browserManager = BrowserManager.shared
    @State private var showingBrowser = false

    func body(content: Content) -> some View {
        content
            .onReceive(browserManager.$presentBrowserWithURL) { url in
                DispatchQueue.main.async {
                    showingBrowser = (url != nil)
                }
            }
            .fullScreenCover(isPresented: $showingBrowser) {
                NavigationView {
                    BrowserView()
                        .environmentObject(browserManager)
                        .environmentObject(HTMLFileManager.shared)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Done") {
                                    showingBrowser = false
                                }
                            }
                        }
                        .onAppear {
                            if let url = browserManager.presentBrowserWithURL {
                                browserManager.navigate(to: url)
                            }
                        }
                }
            }
    }
}

extension View {
    /// Attach to any view that might trigger `BrowserManager.shared.presentBrowserWithURL`.
    /// The browser will appear as a fullScreenCover from *this* view's presentation context,
    /// so it layers correctly even when already inside a sheet or fullScreenCover.
    func browserOverlay() -> some View {
        modifier(BrowserOverlayModifier())
    }
}

