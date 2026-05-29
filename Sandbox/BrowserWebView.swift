//
//  BrowserWebView.swift
//  Private Viewer
//
//  WKWebView wrapper for in-app browsing (URL navigation + console forwarding).
//

import SwiftUI
import WebKit

struct BrowserWebView: UIViewRepresentable {
    @ObservedObject var browserManager: BrowserManager
    @ObservedObject var consoleManager: ConsoleLogManager

    func makeCoordinator() -> Coordinator {
        Coordinator(browserManager: browserManager, consoleManager: consoleManager)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()

        // Configure preferences
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences = preferences

        // Note: WKProcessPool creation is implicitly handled by the system for modern iOS versions.
        // Direct configuration is generally not required unless specific advanced scenarios demand it.
        // Removed direct processPool configuration to avoid deprecation issues.

        let userContentController = WKUserContentController()
        config.userContentController = userContentController

        // Forward web console output into ConsoleLogManager (same prefixes as HTMLWebView).
        let consoleBridge = """
        (function() {
          try {
            window.console = window.console || {};
            function post(level, args) {
              try {
                var msg = Array.from(args).map(function(a) {
                  if (typeof a === 'string') return a;
                  try { return JSON.stringify(a); } catch (e) { return String(a); }
                }).join(' ');
                if (level === 'error') msg = 'ERROR: ' + msg;
                else if (level === 'warn') msg = 'WARN: ' + msg;
                else if (level === 'info') msg = 'INFO: ' + msg;
                window.webkit.messageHandlers.logHandler.postMessage(msg);
              } catch (e) {}
            }
            var origLog = window.console.log;
            var origWarn = window.console.warn;
            var origError = window.console.error;
            var origInfo = window.console.info;
            window.console.log = function() { post('log', arguments); if (origLog) origLog.apply(console, arguments); };
            window.console.warn = function() { post('warn', arguments); if (origWarn) origWarn.apply(console, arguments); };
            window.console.error = function() { post('error', arguments); if (origError) origError.apply(console, arguments); };
            window.console.info = function() { post('info', arguments); if (origInfo) origInfo.apply(console, arguments); };
          } catch (e) {}
        })();
        """
        userContentController.addUserScript(WKUserScript(source: consoleBridge, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        userContentController.add(context.coordinator, name: "logHandler")
        
        // Store reference to userContentController for cleanup in deinit
        context.coordinator.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        
        // Ensure proper layer configuration for 3D rendering
        webView.layer.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.isOpaque = false
        
        // Store web view reference in coordinator for cleanup
        context.coordinator.webView = webView

        // Attach webView to browserManager (just store reference, no state updates)
        // State will be refreshed ONLY from delegate callbacks (outside view update cycles)
        browserManager.webView = webView

        // Load home asynchronously after view is set up
        // Defer to ensure we're outside the view update cycle
        DispatchQueue.main.async {
            if webView.url == nil && browserManager.urlString.isEmpty {
                browserManager.loadHome()
            }
        }

        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // CRITICAL: updateUIView runs during SwiftUI view update cycles
        // DO NOT trigger any @Published property updates here - it will crash!
        // Only handle navigation, which doesn't trigger state updates
        if let url = browserManager.consumePendingNavigationURL() {
            webView.load(URLRequest(url: url))
        }
        // That's it. No state updates, no attachWebViewIfNeeded, no refreshNavigationState
    }
    
    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        print("🔴 [BrowserWebView] dismantleUIView() called - starting cleanup")
        print("🔴 [BrowserWebView] WebView: \(Unmanaged.passUnretained(webView).toOpaque())")
        print("🔴 [BrowserWebView] Coordinator: \(Unmanaged.passUnretained(coordinator).toOpaque())")
        
        // Mark coordinator as invalidated to prevent any further operations
        coordinator.isInvalidated = true
        print("🔴 [BrowserWebView] Coordinator marked as invalidated")
        
        // Critical: Clean up before view is destroyed
        print("🔴 [BrowserWebView] Stopping web view loading")
        webView.stopLoading()
        
        print("🔴 [BrowserWebView] Clearing navigationDelegate")
        webView.navigationDelegate = nil
        
        print("🔴 [BrowserWebView] Clearing uiDelegate")
        webView.uiDelegate = nil
        
        // Remove script message handler
        if let userContentController = coordinator.userContentController {
            print("🔴 [BrowserWebView] Removing script message handler 'logHandler'")
            userContentController.removeScriptMessageHandler(forName: "logHandler")
            print("🔴 [BrowserWebView] Script message handler removed")
        } else {
            print("⚠️ [BrowserWebView] No userContentController reference found")
        }
        
        // Cancel any timers
        print("🔴 [BrowserWebView] Cancelling timers")
        coordinator.cancelTimeoutTimer()
        
        // Clear web view reference from browser manager
        print("🔴 [BrowserWebView] Clearing webView from BrowserManager")
        BrowserManager.shared.webView = nil
        
        print("🔴 [BrowserWebView] dismantleUIView() cleanup complete")
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private let browserManager: BrowserManager
        private let consoleManager: ConsoleLogManager
        private var timeoutTimer: Timer?
        private var retryTimer: Timer?
        private var navigationStartTime: Date?
        weak var userContentController: WKUserContentController?
        weak var webView: WKWebView?
        var isInvalidated = false

        init(browserManager: BrowserManager, consoleManager: ConsoleLogManager) {
            self.browserManager = browserManager
            self.consoleManager = consoleManager
            super.init()
        }
        
        deinit {
            // Critical: Remove script message handler before deallocation to prevent crashes
            // This is a safety net - dismantleUIView should handle most cleanup
            if let userContentController = userContentController {
                userContentController.removeScriptMessageHandler(forName: "logHandler")
            }
            
            // Clear delegates as safety measure
            webView?.navigationDelegate = nil
            webView?.uiDelegate = nil
            
            cancelTimeoutTimer()
        }
        
        private func startTimeoutTimer() {
            cancelTimeoutTimer()
            navigationStartTime = Date()
            
            // First timeout: 10 seconds
            timeoutTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                if self.browserManager.isLoading {
                    // First timeout - show warning, allow retry
                    DispatchQueue.main.async {
                        self.browserManager.handleConnectionError(NSError(
                            domain: "BrowserTimeout",
                            code: -1001,
                            userInfo: [NSLocalizedDescriptionKey: "Connection timed out after 10 seconds"]
                        ))
                    }
                    
                    // Auto-retry after 7 seconds
                    self.retryTimer = Timer.scheduledTimer(withTimeInterval: 7.0, repeats: false) { [weak self] _ in
                        guard let self = self else { return }
                        if self.browserManager.retryCount < 1 {
                            DispatchQueue.main.async {
                                self.browserManager.retryConnection()
                            }
                        }
                    }
                }
            }
        }
        
        private func checkFinalTimeout() {
            guard let startTime = navigationStartTime else { return }
            let elapsed = Date().timeIntervalSince(startTime)
            
            // Final timeout: 17 seconds total
            if elapsed >= 17.0 && browserManager.isLoading {
                DispatchQueue.main.async {
                    self.browserManager.handleConnectionError(NSError(
                        domain: "BrowserTimeout",
                        code: -1001,
                        userInfo: [NSLocalizedDescriptionKey: "Connection timed out. Server may not be running on this port."]
                    ))
                }
            }
        }
        
        func cancelTimeoutTimer() {
            if timeoutTimer != nil {
                print("🔵 [BrowserCoordinator] Cancelling timeout timer")
                timeoutTimer?.invalidate()
                timeoutTimer = nil
            }
            if retryTimer != nil {
                print("🔵 [BrowserCoordinator] Cancelling retry timer")
                retryTimer?.invalidate()
                retryTimer = nil
            }
            navigationStartTime = nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard !isInvalidated else { return }
            if message.name == "logHandler" {
                if let text = message.body as? String {
                    consoleManager.parseAndAddLog(text, source: .javaScriptBrowser)
                } else {
                    consoleManager.addLog(String(describing: message.body), level: .log, source: .javaScriptBrowser)
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            guard !isInvalidated else {
                print("⚠️ [BrowserCoordinator] didStartProvisionalNavigation called but coordinator is invalidated")
                return
            }
            print("🔵 [BrowserCoordinator] didStartProvisionalNavigation: \(webView.url?.absoluteString ?? "nil")")
            startTimeoutTimer()
            // Defer state refresh to avoid publishing during view updates
            DispatchQueue.main.async {
                self.browserManager.refreshNavigationState(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !isInvalidated else {
                print("⚠️ [BrowserCoordinator] didFinish called but coordinator is invalidated")
                return
            }
            print("🔵 [BrowserCoordinator] didFinish: \(webView.url?.absoluteString ?? "nil")")
            cancelTimeoutTimer()
            // Defer state refresh to avoid publishing during view updates
            DispatchQueue.main.async {
                self.browserManager.refreshNavigationState(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard !isInvalidated else {
                print("⚠️ [BrowserCoordinator] didFail called but coordinator is invalidated")
                return
            }
            print("🔴 [BrowserCoordinator] didFail: \(error.localizedDescription)")
            cancelTimeoutTimer()
            checkFinalTimeout()
            consoleManager.addNativeLog("Browser WKNavigation didFail: \(error.localizedDescription)", level: .error)
            browserManager.handleConnectionError(error)
            // Defer state refresh to avoid publishing during view updates
            DispatchQueue.main.async {
                self.browserManager.refreshNavigationState(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard !isInvalidated else {
                print("⚠️ [BrowserCoordinator] didFailProvisionalNavigation called but coordinator is invalidated")
                return
            }
            print("🔴 [BrowserCoordinator] didFailProvisionalNavigation: \(error.localizedDescription)")
            cancelTimeoutTimer()
            checkFinalTimeout()
            consoleManager.addNativeLog("Browser WKNavigation provisional fail: \(error.localizedDescription)", level: .error)
            browserManager.handleConnectionError(error)
            // Defer state refresh to avoid publishing during view updates
            DispatchQueue.main.async {
                self.browserManager.refreshNavigationState(from: webView)
            }
        }

        // iOS 14+ decidePolicy variant with preferences
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
            preferences.allowsContentJavaScript = true
            decisionHandler(.allow, preferences)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            decisionHandler(.allow)
        }

        // Handle target=_blank by opening in the same webview.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let requestURL = navigationAction.request.url {
                webView.load(URLRequest(url: requestURL))
            }
            return nil
        }
    }
}

