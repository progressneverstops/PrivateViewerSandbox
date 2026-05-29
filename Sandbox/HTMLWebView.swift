//
//  HTMLWebView.swift
//  Private Viewer
//
//  WKWebView wrapper for displaying HTML/React content
//

import SwiftUI
import WebKit
import Dispatch
import SQLite3

struct HTMLWebView: UIViewRepresentable {
    let file: HTMLFile
    let isReactEnabled: Bool
    @Binding var errorMessage: String?
    @Binding var pageWorksOffline: Bool
    var resourceTracker: CDNResourceTracker?
    var viewportWidth: CGFloat? = nil
    var autoDarkMode: Bool = true
    var workspaceRoot: URL? = nil  // For local file serving
    var textExtractionCallback: ((Bool) async -> String?)? = nil  // Callback for TTS text extraction
    /// Base URL for bundled dashboard HTTP APIs (axios + `fetch('api/…')`). Persisted key: `PrivateViewer.dashboardAPIBaseURL`.
    var dashboardAPIBaseURL: String = ""
    
    init(
        file: HTMLFile,
        isReactEnabled: Bool = false,
        errorMessage: Binding<String?> = .constant(nil),
        pageWorksOffline: Binding<Bool> = .constant(false),
        resourceTracker: CDNResourceTracker? = nil,
        viewportWidth: CGFloat? = nil,
        autoDarkMode: Bool = true,
        workspaceRoot: URL? = nil,
        textExtractionCallback: ((Bool) async -> String?)? = nil,
        dashboardAPIBaseURL: String = ""
    ) {
        self.file = file
        self.isReactEnabled = isReactEnabled
        self._errorMessage = errorMessage
        self._pageWorksOffline = pageWorksOffline
        self.resourceTracker = resourceTracker
        self.viewportWidth = viewportWidth
        self.autoDarkMode = autoDarkMode
        self.workspaceRoot = workspaceRoot
        self.textExtractionCallback = textExtractionCallback
        self.dashboardAPIBaseURL = dashboardAPIBaseURL
    }

    /// Injects/updates `<meta name="viewport">` for Desktop preview. WKUserScript snapshots would stay stale when width changes, so this runs after load and whenever `viewportWidth` updates.
    private static func viewportMetaJavaScript(widthPoints: Int) -> String {
        """
        (function() {
          try {
            var head = document.head || document.getElementsByTagName('head')[0];
            if (!head) return;
            var meta = document.querySelector('meta[name="viewport"]');
            if (!meta) {
              meta = document.createElement('meta');
              meta.name = 'viewport';
              head.appendChild(meta);
            }
            meta.content = 'width=\(widthPoints), initial-scale=1.0, maximum-scale=5.0, user-scalable=yes';
          } catch (e) {}
        })();
        """
    }

    private static func applyViewportMeta(to webView: WKWebView, width: CGFloat?) {
        guard let width else { return }
        let w = max(1, Int(round(width)))
        webView.evaluateJavaScript(viewportMetaJavaScript(widthPoints: w), completionHandler: nil)
    }

    /// UserDefaults / `@AppStorage` key shared with Settings for bundled dashboard API origin.
    static let dashboardAPIBaseURLKey = "PrivateViewer.dashboardAPIBaseURL"

    private func resolvedDashboardAPIBase() -> String {
        let t = dashboardAPIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        if let u = UserDefaults.standard.string(forKey: Self.dashboardAPIBaseURLKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
            return u
        }
        return "http://127.0.0.1:8080"
    }

    /// `JSONSerialization` raises `NSException` (not Swift `Error`) for invalid graphs — `try?` does not catch it.
    /// Top-level values for `data(withJSONObject:)` must be **NSArray or NSDictionary** — a bare `NSString` triggers
    /// `Invalid top-level type in JSON write`. Encode Swift strings with `JSONEncoder` (JSON string fragment).
    /// Coerce nested Swift numerics (e.g. `UInt64`) and non-finite floats before serializing.
    private static func sanitizeJSONObjectForEmbedding(_ object: Any) -> Any {
        switch object {
        case let u as UInt64:
            return NSNumber(value: u)
        case let u as UInt:
            return NSNumber(value: u)
        case let u as UInt32:
            return NSNumber(value: u)
        case let i as Int64:
            return NSNumber(value: i)
        case let d as Double:
            return d.isFinite ? d : NSNull()
        case let f as Float:
            return f.isFinite ? f : NSNull()
        case let dict as [String: Any]:
            var out: [String: Any] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                out[k] = sanitizeJSONObjectForEmbedding(v)
            }
            return out
        case let arr as [Any]:
            return arr.map { sanitizeJSONObjectForEmbedding($0) }
        case let arr as NSArray:
            return arr.map { sanitizeJSONObjectForEmbedding($0 as Any) }
        case let dict as NSDictionary:
            var out: [String: Any] = [:]
            for key in dict.allKeys {
                guard let ks = key as? String, let v = dict.object(forKey: key) else { continue }
                out[ks] = sanitizeJSONObjectForEmbedding(v as Any)
            }
            return out
        default:
            return object
        }
    }

    private static func jsonDataForScriptEmbedding(_ object: Any) -> Data? {
        if let s = object as? String {
            return try? JSONEncoder().encode(s)
        }
        let sanitized = sanitizeJSONObjectForEmbedding(object)
        guard JSONSerialization.isValidJSONObject(sanitized) else {
            return nil
        }
        return try? JSONSerialization.data(withJSONObject: sanitized, options: [])
    }

    /// JSON text for embedding in `evaluateJavaScript`; never empty (avoids `const x = ` with no value).
    private static func jsonStringForJSEmbedding(_ object: Any, fallback: String) -> String {
        guard let data = jsonDataForScriptEmbedding(object),
              let s = String(data: data, encoding: .utf8),
              !s.isEmpty else {
            return fallback
        }
        return s
    }

    /// Injected at document start: `window.__PRIVATE_VIEWER_API_BASE_URL__`, `__privateViewerGetDashboardApiBase`, and fetch shim for `api/*` + `/api/*` so bundled dashboards hit the real backend instead of WK stub handlers.
    private static func dashboardAPIBridgeScript(baseURL: String) -> String {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let initial = trimmed.isEmpty ? "http://127.0.0.1:8080" : trimmed
        guard let data = jsonDataForScriptEmbedding(initial),
              let json = String(data: data, encoding: .utf8) else {
            return "(function(){})();"
        }
        return """
        (function() {
          var _pvDefault = \(json);
          function _pvTrimSlash(s) { return s.replace(/\\/$/, ''); }
          function _pvGetBase() {
            if (typeof window.__PRIVATE_VIEWER_API_BASE_URL__ === 'string' && window.__PRIVATE_VIEWER_API_BASE_URL__.length) {
              return _pvTrimSlash(window.__PRIVATE_VIEWER_API_BASE_URL__);
            }
            try {
              var ls = localStorage.getItem('PRIVATE_VIEWER_API_BASE_URL');
              if (ls) return _pvTrimSlash(ls);
            } catch (e) {}
            return _pvTrimSlash(_pvDefault);
          }
          window.__PRIVATE_VIEWER_API_BASE_URL__ = _pvGetBase();
          window.__privateViewerGetDashboardApiBase = function() { return _pvGetBase(); };
          var _pvOrigFetch = window.fetch;
          window.fetch = function(input, init) {
            if (typeof input === 'string') {
              if (input.indexOf('/api/') === 0) {
                input = _pvGetBase() + input;
              } else if (input.indexOf('api/') === 0) {
                input = _pvGetBase() + '/' + input;
              }
            }
            return _pvOrigFetch.call(this, input, init);
          };
        })();
        """
    }

    private static func injectDashboardAPIBase(into webView: WKWebView, base: String) {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = jsonDataForScriptEmbedding(trimmed),
              let json = String(data: data, encoding: .utf8) else { return }
        let js = "try { window.__PRIVATE_VIEWER_API_BASE_URL__ = \(json); } catch (e) {}"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
    
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        
        // Register custom URL scheme handler for local file access
        let schemeHandler = LocalFileSchemeHandler()
        schemeHandler.workspaceRoot = workspaceRoot ?? file.fileURL.deletingLastPathComponent()
        config.setURLSchemeHandler(schemeHandler, forURLScheme: LocalFileSchemeHandler.scheme)
        context.coordinator.localFileSchemeHandler = schemeHandler
        // Serve app bundle assets (e.g. BundledDashboard) without file:// sandbox
        config.setURLSchemeHandler(AppBundleSchemeHandler(), forURLScheme: AppBundleSchemeHandler.scheme)
        // Serve user-added assets for PWA/webpage images (Documents/AppAssets)
        config.setURLSchemeHandler(AppAssetsSchemeHandler(), forURLScheme: AppAssetsSchemeHandler.scheme)
        
        // Enable JavaScript globally
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences = preferences
        
        // Set up user content controller for better script injection
        let userContentController = WKUserContentController()
        config.userContentController = userContentController
        
        // Create coordinator first
        let coordinator = context.coordinator
        
        // Add script message handlers for debugging, Node.js APIs, and ESM authorization
        userContentController.add(coordinator, name: "logHandler")
        userContentController.add(coordinator, name: "fsHandler")  // File system operations
        userContentController.add(coordinator, name: "esmAuthHandler")  // ESM internet authorization
        userContentController.add(coordinator, name: "textExtractionHandler")  // Text extraction for TTS
        userContentController.add(coordinator, name: "dbBridgeHandler")  // SQLite + JSONL bridge

        let dashboardAPIScript = Self.dashboardAPIBridgeScript(baseURL: resolvedDashboardAPIBase())
        let dashboardAPIUserScript = WKUserScript(
            source: dashboardAPIScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        userContentController.addUserScript(dashboardAPIUserScript)
        
        // Inject comprehensive polyfills: console, Node.js APIs, CommonJS, ESM
        let polyfillScript = """
        // Console polyfill
        window.console = window.console || {};
        window.console.log = function(...args) {
            window.webkit.messageHandlers.logHandler.postMessage(args.join(' '));
        };
        window.console.error = function(...args) {
            window.webkit.messageHandlers.logHandler.postMessage('ERROR: ' + args.join(' '));
        };
        window.console.warn = function(...args) {
            window.webkit.messageHandlers.logHandler.postMessage('WARN: ' + args.join(' '));
        };
        
        // SVG support check
        if (typeof SVGElement === 'undefined') {
            console.warn('SVG support check: SVGElement not found');
        } else {
            console.log('SVG support: Available');
        }
        
        // Node.js 'fs' module polyfill
        window.fs = {
            readFile: function(path, encoding, callback) {
                if (typeof encoding === 'function') {
                    callback = encoding;
                    encoding = 'utf8';
                }
                const cbId = 'cb_' + Date.now() + '_' + Math.random();
                if (callback) {
                    window._fsCallbacks = window._fsCallbacks || {};
                    window._fsCallbacks[cbId] = callback;
                }
                window.webkit.messageHandlers.fsHandler.postMessage({
                    action: 'readFile',
                    path: path,
                    encoding: encoding || 'utf8',
                    callbackId: cbId
                });
            },
            writeFile: function(path, data, encoding, callback) {
                if (typeof encoding === 'function') {
                    callback = encoding;
                    encoding = 'utf8';
                }
                const cbId = 'cb_' + Date.now() + '_' + Math.random();
                if (callback) {
                    window._fsCallbacks = window._fsCallbacks || {};
                    window._fsCallbacks[cbId] = callback;
                }
                window.webkit.messageHandlers.fsHandler.postMessage({
                    action: 'writeFile',
                    path: path,
                    data: data,
                    encoding: encoding || 'utf8',
                    callbackId: cbId
                });
            },
            readdir: function(path, callback) {
                const cbId = 'cb_' + Date.now() + '_' + Math.random();
                if (callback) {
                    window._fsCallbacks = window._fsCallbacks || {};
                    window._fsCallbacks[cbId] = callback;
                }
                window.webkit.messageHandlers.fsHandler.postMessage({
                    action: 'readdir',
                    path: path,
                    callbackId: cbId
                });
            },
            exists: function(path, callback) {
                const cbId = 'cb_' + Date.now() + '_' + Math.random();
                if (callback) {
                    window._fsCallbacks = window._fsCallbacks || {};
                    window._fsCallbacks[cbId] = callback;
                }
                window.webkit.messageHandlers.fsHandler.postMessage({
                    action: 'exists',
                    path: path,
                    callbackId: cbId
                });
            },
            stat: function(path, callback) {
                const cbId = 'cb_' + Date.now() + '_' + Math.random();
                if (callback) {
                    window._fsCallbacks = window._fsCallbacks || {};
                    window._fsCallbacks[cbId] = callback;
                }
                window.webkit.messageHandlers.fsHandler.postMessage({
                    action: 'stat',
                    path: path,
                    callbackId: cbId
                });
            }
        };
        
        // Node.js 'path' module polyfill
        window.path = {
            join: function(...parts) {
                return parts.filter(p => p).join('/').replace(/\\\\/g, '/').replace(/\\/+/g, '/');
            },
            dirname: function(p) {
                return p.substring(0, p.lastIndexOf('/'));
            },
            basename: function(p, ext) {
                let name = p.substring(p.lastIndexOf('/') + 1);
                if (ext && name.endsWith(ext)) {
                    name = name.substring(0, name.length - ext.length);
                }
                return name;
            },
            extname: function(p) {
                const lastDot = p.lastIndexOf('.');
                const lastSlash = p.lastIndexOf('/');
                if (lastDot > lastSlash) {
                    return p.substring(lastDot);
                }
                return '';
            },
            resolve: function(...parts) {
                let resolved = '';
                for (const part of parts) {
                    if (part.startsWith('/')) {
                        resolved = part;
                    } else {
                        resolved = window.path.join(resolved, part);
                    }
                }
                return resolved || '/';
            }
        };
        
        // Database + data bridge wrapper API (high-level + low-level).
        window.privateDB = window.privateDB || {};
        window._dbCallbacks = window._dbCallbacks || {};
        
        window.privateDB.raw = function(payload) {
            window.webkit.messageHandlers.dbBridgeHandler.postMessage(payload);
        };
        
        window.privateDB._request = function(payload) {
            return new Promise(function(resolve, reject) {
                const cbId = 'dbcb_' + Date.now() + '_' + Math.random().toString(36).slice(2);
                window._dbCallbacks[cbId] = { resolve: resolve, reject: reject };
                payload.callbackId = cbId;
                window.webkit.messageHandlers.dbBridgeHandler.postMessage(payload);
            });
        };
        
        window.privateDB.query = async function(opts) {
            const payload = Object.assign({ action: 'query', mode: 'read' }, opts || {});
            try {
                return await window.privateDB._request(payload);
            } catch (e) {
                if (e && e.code === 'permission_required') {
                    const ok = window.confirm('Grant this page access to this database?');
                    if (!ok) throw e;
                    return await window.privateDB._request(Object.assign({}, payload, { grant: true }));
                }
                if (e && e.code === 'destructive_confirmation_required') {
                    const ok = window.confirm('This statement looks destructive. Continue?');
                    if (!ok) throw e;
                    return await window.privateDB._request(Object.assign({}, payload, { allowDestructive: true }));
                }
                throw e;
            }
        };
        
        window.privateDB.runScript = async function(opts) {
            const payload = Object.assign({ action: 'runSqlScript', mode: 'read' }, opts || {});
            try {
                return await window.privateDB._request(payload);
            } catch (e) {
                if (e && e.code === 'permission_required') {
                    const ok = window.confirm('Grant this page access to this database?');
                    if (!ok) throw e;
                    return await window.privateDB._request(Object.assign({}, payload, { grant: true }));
                }
                if (e && e.code === 'destructive_confirmation_required') {
                    const ok = window.confirm('Script contains destructive statements. Continue?');
                    if (!ok) throw e;
                    return await window.privateDB._request(Object.assign({}, payload, { allowDestructive: true }));
                }
                throw e;
            }
        };
        
        window.privateDB.readJsonLines = async function(opts) {
            const payload = Object.assign({ action: 'readJsonLines' }, opts || {});
            return await window.privateDB._request(payload);
        };

        // Genmoji renderer: convert literal tags/markdown into real <img> nodes
        (function() {
            function replaceInTextNode(node) {
                var text = node.nodeValue;
                if (!text) return false;
                var container = document.createElement('span');
                var parts = text.split(/(<img src=\"appassets:\\/\\/localhost\\/[^\\\"]+\" alt=\"genmoji\" \\/?>|!\\[genmoji\\][\\s\\S]*?\\)|\\[genmoji\\][\\s\\S]*?\\)|appassets:\\/\\/localhost\\/[\\s\\S]*?\\.(png|jpg|jpeg|gif|webp))/g);
                if (parts.length === 1) return false;
                var changed = false;
                parts.forEach(function(part) {
                    var imgMatch = part.match(/<img src=\"(appassets:\\/\\/localhost\\/[^\\\"]+)\" alt=\"genmoji\" \\/?>/);
                    var mdMatch = part.match(/!\\[genmoji\\]\\s*\\(([\\s\\S]*?)\\)/);
                    var plainMatch = part.match(/\\[genmoji\\]\\s*\\(([\\s\\S]*?)\\)/);
                    var bareMatch = part.match(/(appassets:\\/\\/localhost\\/[\\s\\S]*?\\.(png|jpg|jpeg|gif|webp))/);
                    var src = imgMatch ? imgMatch[1] : (mdMatch ? mdMatch[1] : (plainMatch ? plainMatch[1] : (bareMatch ? bareMatch[1] : null)));
                    if (src) {
                        src = src.replace(/\\s+/g, '');
                        if (!src.startsWith('appassets://localhost/')) {
                            container.appendChild(document.createTextNode(part));
                            return;
                        }
                        var img = document.createElement('img');
                        img.src = src;
                        img.alt = 'genmoji';
                        img.style.height = '1em';
                        img.style.width = '1em';
                        img.style.verticalAlign = 'text-bottom';
                        container.appendChild(img);
                        changed = true;
                    } else {
                        container.appendChild(document.createTextNode(part));
                    }
                });
                if (changed) {
                    node.parentNode.replaceChild(container, node);
                }
                return changed;
            }

            function scanTree(root) {
                var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false);
                var nodes = [];
                while (walker.nextNode()) nodes.push(walker.currentNode);
                nodes.forEach(function(n) { replaceInTextNode(n); });
            }

            function run() {
                try {
                    scanTree(document.body);
                    convertGenmojiElements(document);
                } catch (e) {}
            }

            function convertGenmojiElements(root) {
                try {
                    var selector = '[role="img"], [data-emoji], [class*="emoji"]';
                    var nodes = (root || document).querySelectorAll ? (root || document).querySelectorAll(selector) : [];
                    for (var i = 0; i < nodes.length; i++) {
                        var el = nodes[i];
                        var text = el.textContent || '';
                        if (text.indexOf('appassets://') === -1 && text.indexOf('genmoji') === -1) continue;
                        var match = text.match(/appassets:\\/\\/localhost\\/[\\s\\S]*?\\.(png|jpg|jpeg|gif|webp)/);
                        if (!match) continue;
                        var cleaned = match[0].replace(/\\s+/g, '');
                        if (cleaned.indexOf('appassets://localhost/') !== 0) continue;
                        el.innerHTML = '<img src="' + cleaned + '" alt="genmoji" style="height:1em;width:1em;vertical-align:text-bottom;" />';
                    }
                } catch (e) {}
            }

            function runWithRetries() {
                run();
                var attempts = 0;
                var timer = setInterval(function() {
                    attempts++;
                    run();
                    if (attempts >= 5) clearInterval(timer);
                }, 500);
            }

            if (document.readyState === 'loading') {
                document.addEventListener('DOMContentLoaded', runWithRetries);
            } else {
                runWithRetries();
            }

            var observer = new MutationObserver(function(mutations) {
                mutations.forEach(function(m) {
                    m.addedNodes && m.addedNodes.forEach(function(node) {
                        if (node.nodeType === Node.TEXT_NODE) {
                            replaceInTextNode(node);
                        } else if (node.nodeType === Node.ELEMENT_NODE) {
                            convertGenmojiElements(node);
                        }
                    });
                });
            });
            observer.observe(document.documentElement, { childList: true, subtree: true });
        })();
        
        // CommonJS 'require' polyfill
        window.module = { exports: {} };
        window.exports = window.module.exports;
        window.require = function(moduleName) {
            // Check if already loaded
            if (window._requireCache && window._requireCache[moduleName]) {
                return window._requireCache[moduleName];
            }
            
            // Initialize cache
            window._requireCache = window._requireCache || {};
            
            // Try to load from bundled modules
            if (window._bundledModules && window._bundledModules[moduleName]) {
                const module = window._bundledModules[moduleName];
                window._requireCache[moduleName] = module;
                return module;
            }
            
            // Try to load from window globals (for UMD bundles)
            if (window[moduleName]) {
                window._requireCache[moduleName] = window[moduleName];
                return window[moduleName];
            }
            
            // Try to load from common aliases (with waiting for async loading)
            const aliases = {
                'react': function() { return window.React; },
                'react-dom': function() { return window.ReactDOM; },
                'react-dom/client': function() { return { createRoot: window.ReactDOM?.createRoot }; },
                'axios': function() { return window.axios; },
                'path': function() { return window.path; },
                'fs': function() { return window.fs; }
            };
            
            if (aliases[moduleName]) {
                const moduleGetter = aliases[moduleName];
                // For React/ReactDOM, poll until available (synchronous wait)
                if (moduleName === 'react' || moduleName === 'react-dom') {
                    let attempts = 0;
                    const maxAttempts = 100; // 5 seconds max (50ms * 100)
                    while (attempts < maxAttempts) {
                        const module = moduleGetter();
                        if (module) {
                            window._requireCache[moduleName] = module;
                            return module;
                        }
                        // Synchronous wait (blocking) - not ideal but works for require()
                        const start = Date.now();
                        while (Date.now() - start < 50) {
                            // Busy wait 50ms
                        }
                        attempts++;
                    }
                    // If still not available, throw error
                    throw new Error('Module ' + moduleName + ' failed to load. Make sure React libraries are included.');
                } else {
                    const module = moduleGetter();
                    if (module) {
                        window._requireCache[moduleName] = module;
                        return module;
                    }
                }
            }
            
            console.error('Module not found: ' + moduleName);
            throw new Error('Cannot find module: ' + moduleName);
        };
        
        // ESM import detection and authorization
        window._esmAuthorized = false;
        window._esmPendingImports = [];
        
        // Intercept dynamic ESM imports (import()) - when code tries to import from URL, request authorization
        // Note: Static imports (import ... from ...) cannot be intercepted at runtime
        // They need to be transformed at build/parse time
        const originalDynamicImport = window.__originalDynamicImport || (() => {
            // Fallback: try to use native dynamic import if available
            if (typeof import !== 'undefined') {
                return import;
            }
            return () => Promise.reject(new Error('Dynamic import not supported'));
        })();
        
        // Store original for potential use
        window.__originalDynamicImport = originalDynamicImport;
        
        // Override dynamic import() function
        window.__dynamicImport = function(moduleSpecifier) {
            // Check if it's a URL (ESM import from internet)
            if (typeof moduleSpecifier === 'string' && 
                (moduleSpecifier.startsWith('http://') || 
                 moduleSpecifier.startsWith('https://') || 
                 moduleSpecifier.startsWith('//'))) {
                if (!window._esmAuthorized) {
                    // Request authorization
                    window.webkit.messageHandlers.esmAuthHandler.postMessage({
                        action: 'request',
                        module: moduleSpecifier
                    });
                    // Return a promise that will resolve after authorization
                    return new Promise((resolve, reject) => {
                        window._esmPendingImports.push({ resolve, reject, module: moduleSpecifier });
                    });
                }
            }
            // If authorized or local, proceed with import
            // Try to use native import() if available, otherwise use original
            if (typeof import !== 'undefined') {
                return import(moduleSpecifier);
            }
            return originalDynamicImport(moduleSpecifier);
        };
        
        // Note: To fully intercept ESM imports, static import statements need to be
        // transformed at code parse time (e.g., in injectReactSupport method)
        
        console.log('✅ Node.js polyfills loaded: fs, path, require');
        console.log('✅ ESM authorization system ready');
        """
        let polyfillUserScript = WKUserScript(source: polyfillScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        userContentController.addUserScript(polyfillUserScript)
        
        // Local file fetch override (enables Three.js, model-viewer to load local 3D models)
        let localFileScript = WKUserScript(
            source: LocalFileSchemeHandler.fetchOverrideScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        userContentController.addUserScript(localFileScript)
        
        // Auto Dark Mode CSS injection (Edge-style)
        if autoDarkMode {
            let darkModeScript = """
            (function() {
                function applyDarkMode() {
                    // Detect system dark mode preference
                    const prefersDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
                    
                    if (!prefersDark) return;
                    
                    // Remove existing dark mode style if present
                    const existing = document.getElementById('auto-dark-mode');
                    if (existing) existing.remove();
                    
                    // Apply dark mode styles
                    const style = document.createElement('style');
                    style.id = 'auto-dark-mode';
                    style.textContent = `
                        :root {
                            color-scheme: dark;
                        }
                        body {
                            background-color: #1e1e1e !important;
                            color: #d4d4d4 !important;
                        }
                        /* Invert images that are too bright */
                        img:not([data-no-invert]) {
                            filter: brightness(0.8) contrast(1.2);
                        }
                        /* Style common elements */
                        a { color: #4a9eff !important; }
                        code { background-color: #2d2d2d !important; color: #d4d4d4 !important; }
                        pre { background-color: #2d2d2d !important; color: #d4d4d4 !important; }
                        /* Mermaid diagrams - adjust colors */
                        .mermaid svg { background-color: #1e1e1e !important; }
                        /* Preserve some elements */
                        [data-preserve-light] { filter: none !important; }
                    `;
                    document.head.appendChild(style);
                }
                
                // Apply on load
                if (document.readyState === 'loading') {
                    document.addEventListener('DOMContentLoaded', applyDarkMode);
                } else {
                    applyDarkMode();
                }
                
                // Watch for system theme changes
                window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', (e) => {
                    if (e.matches) {
                        applyDarkMode();
                    } else {
                        const existing = document.getElementById('auto-dark-mode');
                        if (existing) existing.remove();
                    }
                });
            })();
            """
            let darkModeUserScript = WKUserScript(source: darkModeScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            userContentController.addUserScript(darkModeUserScript)
        }
        
        // Font caching and interception
        let fontCacheScript = """
        (function() {
            // Intercept font requests and serve from cache
            const originalFetch = window.fetch;
            window.fetch = function(...args) {
                const url = args[0];
                if (typeof url === 'string' && (url.includes('fonts.gstatic.com') || url.includes('.woff') || url.includes('.woff2'))) {
                    // Try to load from cache first
                    const cachedURL = window._fontCache && window._fontCache[url];
                    if (cachedURL) {
                        return originalFetch(cachedURL);
                    }
                }
                return originalFetch.apply(this, args);
            };
            
            // Intercept @font-face CSS and replace URLs
            const observer = new MutationObserver(function(mutations) {
                mutations.forEach(function(mutation) {
                    mutation.addedNodes.forEach(function(node) {
                        if (node.nodeType === 1) {
                            // Check for style tags
                            if (node.tagName === 'STYLE' && node.textContent) {
                                const css = node.textContent;
                                if (css.includes('@font-face') && window._fontCacheCSS) {
                                    node.textContent = window._fontCacheCSS(css);
                                }
                            }
                            // Check for link tags with fonts
                            if (node.tagName === 'LINK' && node.rel === 'stylesheet') {
                                const href = node.href;
                                if (href && (href.includes('fonts.googleapis.com') || href.includes('fonts.gstatic.com'))) {
                                    // Replace with cached CSS if available
                                    if (window._cachedFontCSS) {
                                        const style = document.createElement('style');
                                        style.textContent = window._cachedFontCSS;
                                        document.head.insertBefore(style, node);
                                        node.disabled = true;
                                    }
                                }
                            }
                        }
                    });
                });
            });
            
            observer.observe(document.head, { childList: true, subtree: true });
        })();
        """
        let fontCacheUserScript = WKUserScript(source: fontCacheScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        userContentController.addUserScript(fontCacheUserScript)
        
        // Text extraction for TTS (screen reader)
        let textExtractionScript = """
        (function() {
            // Text extraction function for screen reader
            window.extractMainContent = function(includeSelection) {
                try {
                    // If selection is requested and available, return it
                    if (includeSelection) {
                        const selection = window.getSelection();
                        const selectedText = selection ? selection.toString().trim() : '';
                        if (selectedText) {
                            console.log('✅ TTS: Found selected text:', selectedText.substring(0, 50) + '...');
                            return selectedText;
                        } else {
                            console.log('⚠️ TTS: No text selected');
                            return ''; // Return empty if no selection (don't fall back to main content)
                        }
                    }
                    
                    // Extract text from semantic HTML elements
                    function extractTextFromElement(el) {
                        if (!el) return '';
                        
                        // Clone to avoid modifying DOM
                        const clone = el.cloneNode(true);
                        
                        // Remove unwanted elements (nav, ads, scripts, styles)
                        const unwantedSelectors = [
                            'nav', 'header', 'footer', 'script', 'style', 
                            '[role="navigation"]', '[role="banner"]', '[role="contentinfo"]',
                            '.ad', '.advertisement', '[class*="ad-"]', '[class*="advertisement"]',
                            '[id*="ad"]', '[id*="advertisement"]',
                            'noscript', 'iframe[src*="ad"]'
                        ];
                        
                        unwantedSelectors.forEach(selector => {
                            try {
                                clone.querySelectorAll(selector).forEach(el => el.remove());
                            } catch (e) {
                                // Ignore selector errors
                            }
                        });
                        
                        // Get text content
                        return (clone.textContent || clone.innerText || '').trim();
                    }
                    
                    // Prioritize semantic HTML elements
                    let content = '';
                    const main = document.querySelector('main, article, [role="main"]');
                    if (main) {
                        content = extractTextFromElement(main);
                    } else {
                        // Fallback: get body, excluding unwanted elements
                        const body = document.body;
                        if (body) {
                            content = extractTextFromElement(body);
                        }
                    }
                    
                    return content;
                } catch (e) {
                    console.error('Text extraction error:', e);
                    return '';
                }
            };
            
            // Expose function to Swift via message handler
            window.requestTextExtraction = function(includeSelection) {
                const text = window.extractMainContent(includeSelection);
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.textExtractionHandler) {
                    window.webkit.messageHandlers.textExtractionHandler.postMessage({
                        text: text,
                        includeSelection: includeSelection
                    });
                }
                return text;
            };
        })();
        """
        let textExtractionUserScript = WKUserScript(source: textExtractionScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        userContentController.addUserScript(textExtractionUserScript)
        
        // Load React libraries from bundle and store in Coordinator for injection after page load
        if isReactEnabled {
            print("🔍 Loading React libraries from bundle for later injection...")
            
            let reactContent = loadDependencyFromBundle("react")
            let reactDOMContent = loadDependencyFromBundle("react-dom")
            let babelContent = loadDependencyFromBundle("babel")
            
            if let react = reactContent, let reactDOM = reactDOMContent {
                context.coordinator.reactLibraryContent = react
                context.coordinator.reactDOMLibraryContent = reactDOM
                context.coordinator.babelLibraryContent = babelContent
                print("✅ React libraries loaded and stored for injection")
            } else {
                print("⚠️ React libraries not found in bundle")
            }
        }
        
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.file = file
        context.coordinator.isReactEnabled = isReactEnabled
        context.coordinator.errorMessage = $errorMessage
        context.coordinator.pageWorksOffline = $pageWorksOffline
        context.coordinator.workspaceRoot = workspaceRoot
        context.coordinator.autoDarkMode = autoDarkMode
        context.coordinator.textExtractionCallback = textExtractionCallback
        context.coordinator.viewportWidth = viewportWidth
        context.coordinator.dashboardAPIBaseURL = dashboardAPIBaseURL
        
        // Listen for file update notifications
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.fileUpdated(_:)),
            name: NSNotification.Name("FileContentUpdated"),
            object: nil
        )
        
        // Listen for ESM authorization responses
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.esmAuthorizationResponse(_:)),
            name: NSNotification.Name("ESMAuthorizationResponse"),
            object: nil
        )

        // Listen for explicit reload requests (e.g., after asset import)
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.reloadRequested(_:)),
            name: NSNotification.Name("ReloadWebView"),
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.assetsImported(_:)),
            name: NSNotification.Name("AssetsImported"),
            object: nil
        )
        
        // Load HTML content
        loadContent(in: webView, coordinator: context.coordinator)
        
        return webView
    }
    
    func updateUIView(_ webView: WKWebView, context: Context) {
        // Only reload if file or React setting actually changed
        let fileChanged = context.coordinator.file?.id != file.id
        let reactChanged = context.coordinator.isReactEnabled != isReactEnabled
        let darkModeChanged = context.coordinator.autoDarkMode != autoDarkMode
        let oldViewport = context.coordinator.viewportWidth
        let apiChanged = context.coordinator.dashboardAPIBaseURL != dashboardAPIBaseURL
        
        // Update coordinator state
        context.coordinator.file = file
        context.coordinator.isReactEnabled = isReactEnabled
        context.coordinator.errorMessage = $errorMessage
        context.coordinator.pageWorksOffline = $pageWorksOffline
        context.coordinator.workspaceRoot = workspaceRoot
        context.coordinator.autoDarkMode = autoDarkMode
        context.coordinator.viewportWidth = viewportWidth
        context.coordinator.dashboardAPIBaseURL = dashboardAPIBaseURL
        
        if apiChanged {
            Self.injectDashboardAPIBase(into: webView, base: resolvedDashboardAPIBase())
        }
        
        // Only reload if something actually changed (prevents infinite reload loops)
        if fileChanged || reactChanged || darkModeChanged {
            // Stop any current loading to prevent conflicts
            webView.stopLoading()
            // Small delay to ensure stopLoading completes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.loadContent(in: webView, coordinator: context.coordinator)
            }
        } else if oldViewport != viewportWidth {
            Self.applyViewportMeta(to: webView, width: viewportWidth)
        }
    }

    /// Properly tear down the WKWebView to prevent "Reporter disconnected" XPC errors.
    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.loadHTMLString("", baseURL: nil)
    }

    private func loadContent(in webView: WKWebView, coordinator: Coordinator?) {
        // Prevent multiple simultaneous loads
        if webView.isLoading {
            print("⚠️ WebView is already loading, skipping duplicate load")
            return
        }
        
        // Authorization check for bundled resources
        let filePath = file.fileURL.path
        if filePath.contains("BundledDashboard") || filePath.contains("BundledDashboardCore") {
            let resource = filePath.contains("BundledDashboard") ? "BundledDashboard" : "BundledDashboardCore"
            if !AuthenticationManager.shared.canAccess(resource: resource) {
                // Show error page
                print("🚫 Access denied: \(AuthenticationManager.shared.authError(for: resource))")
                let errorHTML = """
                    <html><body style="font-family: system-ui; padding: 40px; text-align: center;">
                    <h1>🔒 Access Restricted</h1>
                    <p>\(AuthenticationManager.shared.authError(for: resource))</p>
                    </body></html>
                """
                webView.loadHTMLString(errorHTML, baseURL: nil)
                return
            }
        }
        
        guard let content = file.content else {
            // Bundle HTML: load via appbundle:// so subresources load without file:// sandbox.
            if let appBase = Self.appBundleBaseURL(for: file.fileURL) {
                let ext = (file.fileName as NSString).pathExtension.lowercased()
                if ext == "html" || ext == "htm" || Self.isDashboardStyleFile(file) {
                    if let data = try? Data(contentsOf: file.fileURL), let html = String(data: data, encoding: .utf8) {
                        coordinator?.lastLoadWasFileURL = true
                        coordinator?.pageWorksOffline?.wrappedValue = true
                        webView.loadHTMLString(html, baseURL: appBase)
                        print("📄 Loading bundle HTML via appbundle (no content): \(file.fileName)")
                        return
                    }
                }
            }
            // Workspace HTML (no content in memory): try bundled dashboard if workspace missing assets, else localfile.
            if file.fileURL.isFileURL {
                let ext = (file.fileName as NSString).pathExtension.lowercased()
                if ext == "html" || ext == "htm" || Self.isDashboardStyleFile(file) {
                    let fileDir = file.fileURL.deletingLastPathComponent()
                    if Self.isDashboardStyleFile(file), !Self.workspaceHasDashboardAssets(dir: fileDir),
                       let (bundledHTML, appBase) = Self.bundledHTMLAndBase(forFilename: file.fileName) {
                        coordinator?.lastLoadWasFileURL = true
                        coordinator?.pageWorksOffline?.wrappedValue = true
                        webView.loadHTMLString(bundledHTML, baseURL: appBase)
                        print("📄 Loading bundled dashboard (workspace missing assets, no content): \(file.fileName)")
                        return
                    }
                    if let data = try? Data(contentsOf: file.fileURL), let html = String(data: data, encoding: .utf8),
                       let localBase = localfileBaseURL(for: file.fileURL) {
                        coordinator?.lastLoadWasFileURL = true
                        coordinator?.pageWorksOffline?.wrappedValue = true
                        coordinator?.localFileSchemeHandler?.workspaceRoot = workspaceRoot ?? file.fileURL.deletingLastPathComponent()
                        webView.loadHTMLString(html, baseURL: localBase)
                        print("📄 Loading workspace HTML via localfile (no content): \(file.fileName)")
                        return
                    }
                    coordinator?.lastLoadWasFileURL = true
                    coordinator?.pageWorksOffline?.wrappedValue = true
                    let readAccess = Self.readAccessURL(for: file.fileURL)
                    webView.loadFileURL(file.fileURL, allowingReadAccessTo: readAccess)
                    print("📄 Loading file via URL (no content): \(file.fileName)")
                    return
                }
            }
            coordinator?.lastLoadWasFileURL = false
            coordinator?.pageWorksOffline?.wrappedValue = false
            if let url = URL(string: file.fileURL.absoluteString) {
                webView.load(URLRequest(url: url))
            }
            return
        }
        
        // Stop any current loading to ensure fresh state
        webView.stopLoading()
        
        // Small delay to ensure stopLoading completes before new load
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            // Double-check we're not already loading
            guard !webView.isLoading else {
                print("⚠️ WebView started loading during delay, skipping")
                return
            }
            
            // Ensure JavaScript is enabled in preferences
            let preferences = WKWebpagePreferences()
            preferences.allowsContentJavaScript = true
            webView.configuration.defaultWebpagePreferences = preferences
            
            // Check if HTML has local script/link references (not CDN)
            // These need loadFileURL to resolve correctly; loadHTMLString + baseURL fails on iOS (sandbox blocks file:// resources)
            let hasLocalScripts = self.hasLocalScriptReferences(in: content)
            
            // Detect if this is a TypeScript file
            let fileExt = (self.file.fileName as NSString).pathExtension.lowercased()
            let isTypeScript = fileExt == "ts" || fileExt == "tsx"
            
            // Dashboard-style or any file with local script/link refs: load so CSS/JS/assets resolve. Use appbundle:// when file is in bundle to avoid file:// sandbox.
            let useFileURL = Self.isDashboardStyleFile(self.file) || (hasLocalScripts && self.file.fileURL.isFileURL)
            if useFileURL && self.file.fileURL.isFileURL {
                coordinator?.lastLoadWasFileURL = true
                coordinator?.pageWorksOffline?.wrappedValue = true
                if let appBase = Self.appBundleBaseURL(for: self.file.fileURL) {
                    webView.loadHTMLString(content, baseURL: appBase)
                    print("📄 Loading bundle HTML via appbundle (dashboard/local refs): \(self.file.fileName)")
                    return
                }
                let fileDir = self.file.fileURL.deletingLastPathComponent()
                if Self.isDashboardStyleFile(self.file), !Self.workspaceHasDashboardAssets(dir: fileDir),
                   let (bundledHTML, appBase) = Self.bundledHTMLAndBase(forFilename: self.file.fileName) {
                    coordinator?.lastLoadWasFileURL = true
                    coordinator?.pageWorksOffline?.wrappedValue = true
                    webView.loadHTMLString(bundledHTML, baseURL: appBase)
                    print("📄 Loading bundled dashboard (workspace missing assets): \(self.file.fileName)")
                    return
                }
                coordinator?.localFileSchemeHandler?.workspaceRoot = self.workspaceRoot ?? self.file.fileURL.deletingLastPathComponent()
                if let localBase = self.localfileBaseURL(for: self.file.fileURL) {
                    webView.loadHTMLString(content, baseURL: localBase)
                    print("📄 Loading workspace HTML via localfile (dashboard/local refs): \(self.file.fileName)")
                    return
                }
                let fileURL = self.file.fileURL
                let readAccess = Self.readAccessURL(for: fileURL)
                webView.loadFileURL(fileURL, allowingReadAccessTo: readAccess)
                print("📄 Loading file via URL (dashboard/local refs): \(self.file.fileName)")
                return
            }
            
            coordinator?.lastLoadWasFileURL = false
            coordinator?.pageWorksOffline?.wrappedValue = false
            // For files without local refs (or CDN-only), use loadHTMLString (React injection if enabled)
            var processedContent = content
            
            // Transform local 3D file paths to use our custom scheme
            // This allows Three.js, model-viewer, etc. to fetch local assets
            processedContent = LocalFileSchemeHandler.transformLocalPaths(in: processedContent)

            // Preprocess Genmoji tokens into <img> tags before load
            processedContent = Self.preprocessGenmojiTokens(in: processedContent)
            
            // If React is enabled, try to inject React support
            if self.isReactEnabled {
                processedContent = self.injectReactSupport(into: processedContent, isTypeScript: isTypeScript)
            }
            
            // Inject PWA manifest support
            processedContent = self.injectPWASupport(into: processedContent)
            
            // Base URL selection:
            // - If the HTML references local scripts/styles (e.g., terms.js/app.js), baseURL MUST be the file's directory
            //   so relative paths resolve correctly on iOS.
            // - Otherwise, prefer bundleURL so "Dependencies/*" relative paths work.
            let baseURL: URL
            if hasLocalScripts {
                baseURL = self.file.fileURL.deletingLastPathComponent()
            } else if let bundleURL = Bundle.main.resourceURL {
                baseURL = bundleURL
            } else {
                baseURL = self.file.fileURL.deletingLastPathComponent()
            }
            
            // Load the content
            webView.loadHTMLString(processedContent, baseURL: baseURL)
            
            print("📄 Loading content for file: \(self.file.fileName), React enabled: \(self.isReactEnabled), hasLocalScripts: \(hasLocalScripts), localfile:// scheme enabled")
        }
    }
    
    /// True when this file should always be loaded via loadFileURL (no React, no loadHTMLString).
    /// Ensures dashboard-style HTML with local CSS/JS/assets always gets directory read access.
    private static func isDashboardStyleFile(_ file: HTMLFile) -> Bool {
        file.fileURL.path.contains("BundledDashboard") || file.fileName == "user_dashboard.html"
    }

    /// Directory URL to grant read access for loadFileURL. Use app bundle root when file is inside bundle so all bundle subresources can load.
    private static func readAccessURL(for fileURL: URL) -> URL {
        let bundlePath = Bundle.main.bundlePath
        if fileURL.path.hasPrefix(bundlePath) {
            return Bundle.main.bundleURL
        }
        return fileURL.deletingLastPathComponent()
    }

    /// When the file is inside the app bundle, returns base URL for appbundle:// so subresources load without file:// sandbox. Returns nil if file is not in bundle.
    private static func appBundleBaseURL(for fileURL: URL) -> URL? {
        let bundlePath = Bundle.main.bundlePath
        guard fileURL.path.hasPrefix(bundlePath) else { return nil }
        var pathInBundle = String(fileURL.path.dropFirst(bundlePath.count))
        if pathInBundle.hasPrefix("/") { pathInBundle = String(pathInBundle.dropFirst()) }
        let dirInBundle = (pathInBundle as NSString).deletingLastPathComponent
        let path = dirInBundle.isEmpty ? "" : "\(dirInBundle)/"
        return URL(string: "\(AppBundleSchemeHandler.scheme)://localhost/\(path)")
    }

    /// Base URL for localfile:// so workspace HTML subresources load via our scheme handler instead of file:// (avoids sandbox).
    private func localfileBaseURL(for fileURL: URL) -> URL? {
        Self.localfileBaseURL(for: fileURL, workspaceRoot: workspaceRoot)
    }

    /// True if this directory contains dashboard assets (so we don't fall back to bundled dashboard).
    private static func workspaceHasDashboardAssets(dir: URL) -> Bool {
        let fm = FileManager.default
        let indexCss = dir.appendingPathComponent("index.css")
        let dashboardJs = dir.appendingPathComponent("js/user_dashboard.js")
        return fm.fileExists(atPath: indexCss.path) || fm.fileExists(atPath: dashboardJs.path)
    }

    /// App bundle base URL for BundledDashboard (used for all bundled dashboard loads).
    private static var appBundleDashboardBaseURL: URL? {
        URL(string: "\(AppBundleSchemeHandler.scheme)://localhost/BundledDashboard/")
    }

    /// Bundled dashboard HTML and base URL for when workspace is missing assets.
    /// Tries to load the same file the user opened (e.g. user_hydration.html); falls back to user_dashboard.html if not in bundle.
    private static func bundledHTMLAndBase(forFilename filename: String) -> (String, URL)? {
        guard let base = appBundleDashboardBaseURL else { return nil }
        let name = (filename as NSString).deletingPathExtension
        let url = Bundle.main.url(forResource: name, withExtension: "html", subdirectory: "BundledDashboard")
            ?? Bundle.main.url(forResource: "user_dashboard", withExtension: "html", subdirectory: "BundledDashboard")
        guard let resolved = url,
              let data = try? Data(contentsOf: resolved),
              let html = String(data: data, encoding: .utf8) else { return nil }
        return (html, base)
    }

    /// Legacy: bundled user_dashboard.html only (use bundledHTMLAndBase(forFilename:) for same-page bundle load).
    private static func bundledDashboardHTMLAndBase() -> (String, URL)? {
        bundledHTMLAndBase(forFilename: "user_dashboard.html")
    }

    /// Static variant for use from Coordinator (e.g. in fileUpdated).
    private static func localfileBaseURL(for fileURL: URL, workspaceRoot: URL?) -> URL? {
        let root = workspaceRoot ?? fileURL.deletingLastPathComponent()
        let fileDir = fileURL.deletingLastPathComponent()
        guard fileDir.path.hasPrefix(root.path) else { return nil }
        var relativeDir = String(fileDir.path.dropFirst(root.path.count))
        while relativeDir.hasPrefix("/") { relativeDir = String(relativeDir.dropFirst()) }
        if relativeDir.isEmpty {
            return URL(string: "\(LocalFileSchemeHandler.scheme)://localhost/")
        }
        let encoded = relativeDir.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? relativeDir
        return URL(string: "\(LocalFileSchemeHandler.scheme)://localhost/\(encoded)/")
    }

    /// Detect if HTML has local (relative) script or link references
    /// Returns true if there are script/link tags with relative paths (not http/https/data URLs)
    private func hasLocalScriptReferences(in html: String) -> Bool {
        // Patterns for local script/link references
        // Match src="..." or href="..." where the value doesn't start with http://, https://, data:, or //
        let scriptPattern = #"<script[^>]+src\s*=\s*[\"'](?!(https?://|data:|//))([^\"']+)[\"']"#
        let linkPattern = #"<link[^>]+href\s*=\s*[\"'](?!(https?://|data:|//))([^\"']+\.(?:css|js))[\"']"#
        
        let hasLocalScript = html.range(of: scriptPattern, options: .regularExpression) != nil
        let hasLocalLink = html.range(of: linkPattern, options: .regularExpression) != nil
        
        if hasLocalScript || hasLocalLink {
            print("🔍 Detected local script/link references in HTML")
        }
        
        return hasLocalScript || hasLocalLink
    }
    
    // Helper to check if dependency is in top 7 (offline-capable)
    private func isTop7Dependency(_ name: String) -> Bool {
        let top7 = ["lucide-react", "tailwind", "react-router", "framer-motion",
                    "react-hook-form", "date-fns", "axios", "prettier"]
        return top7.contains { name.lowercased().contains($0.lowercased()) }
    }
    
    // Helper to load dependency content from bundle
    private func loadDependencyFromBundle(_ name: String) -> String? {
        let basePath = "Dependencies"
        var fileName: String?
        
        switch name.lowercased() {
        case let n where n.contains("react") && n.contains("dom"):
            fileName = "react-dom.production.min.js"
        case let n where n.contains("react") && !n.contains("dom") && !n.contains("router") && !n.contains("hook"):
            fileName = "react.production.min.js"
        case let n where n.contains("babel"):
            fileName = "babel.min.js"
        case let n where n.contains("axios"):
            fileName = "axios.min.js"
        case let n where n.contains("tailwind"):
            fileName = "tailwindcss.js"
        case let n where n.contains("react-router"):
            fileName = "react-router-dom.min.js"
        case let n where n.contains("prettier"):
            fileName = "prettier-standalone.js"
        default:
            return nil
        }
        
        guard let file = fileName else {
            print("⚠️ No filename mapping for dependency: \(name)")
            return nil
        }
        
        // Try to load from bundle using URL-based approach (more reliable)
        if let bundleURL = Bundle.main.resourceURL {
            let fileURL = bundleURL.appendingPathComponent(basePath).appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: fileURL.path),
               let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                print("✅ Loaded \(file) from bundle at: \(fileURL.path)")
                return content
            }
        }
        
        // Try to load from bundle using path-based approach
        if let path = Bundle.main.path(forResource: file, ofType: nil, inDirectory: basePath),
           let content = try? String(contentsOfFile: path, encoding: .utf8) {
            print("✅ Loaded \(file) from bundle at: \(path)")
            return content
        }
        
        // Fallback: try without subdirectory (if added directly)
        if let path = Bundle.main.path(forResource: file, ofType: nil),
           let content = try? String(contentsOfFile: path, encoding: .utf8) {
            print("✅ Loaded \(file) from bundle (no subdirectory) at: \(path)")
            return content
        }
        
        print("❌ Failed to load \(file) from bundle for dependency: \(name)")
        return nil
    }
    
    // Helper to get local file path for bundled dependencies (for script src)
    private func getLocalDependencyPath(_ name: String) -> String? {
        let basePath = "Dependencies/"
        var fileName: String?
        
        switch name.lowercased() {
        case let n where n.contains("react") && n.contains("dom"):
            fileName = "react-dom.production.min.js"
        case let n where n.contains("react") && !n.contains("dom") && !n.contains("router") && !n.contains("hook"):
            fileName = "react.production.min.js"
        case let n where n.contains("babel"):
            fileName = "babel.min.js"
        case let n where n.contains("axios"):
            fileName = "axios.min.js"
        case let n where n.contains("tailwind"):
            fileName = "tailwindcss.js"
        case let n where n.contains("react-router"):
            fileName = "react-router-dom.min.js"
        case let n where n.contains("prettier"):
            fileName = "prettier-standalone.js"
        default:
            return nil
        }
        
        guard let file = fileName else { return nil }

        // Prefer absolute file URL so this works even when baseURL is set to the workspace directory.
        if let bundleURL = Bundle.main.resourceURL {
            let fileURL = bundleURL.appendingPathComponent(basePath).appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL.absoluteString
            }
        }

        // Fallback to relative path (works when baseURL is bundle resource URL)
        return "\(basePath)\(file)"
    }
    
    private func injectReactSupport(into html: String, isTypeScript: Bool = false) -> String {
        var processedHTML = html
        
        // Babel preset attribute for TypeScript support
        let babelPresets = isTypeScript ? "typescript,react" : "react"
        let scriptTypeAttr = isTypeScript ? "text/babel\" data-presets=\"\(babelPresets)" : "text/babel"
        
        // Check if React is already included (case-insensitive)
        // Be more specific - look for actual script tags with React, not just the word "react" in content
        let lowerHTML = html.lowercased()
        let hasReactScript = lowerHTML.contains("<script") && (
            lowerHTML.contains("react.production.min.js") ||
            lowerHTML.contains("react.development.js") ||
            lowerHTML.contains("react-dom.production.min.js") ||
            lowerHTML.contains("react-dom.development.js") ||
            lowerHTML.contains("babel.min.js") ||
            lowerHTML.contains("babel.standalone")
        )
        let hasReact = hasReactScript
        
        print("🔍 React detection: hasReactScript=\(hasReactScript), isTypeScript=\(isTypeScript), will inject=\(!hasReact)")
        
        // Detect dependencies
        let needsLucide = html.contains("lucide-react")
        let needsTailwind = html.contains("tailwind") || (html.contains("className") && html.contains("bg-"))
        let needsRouter = html.contains("react-router") || html.contains("BrowserRouter") || html.contains("Route")
        let needsFramer = html.contains("framer-motion") || html.contains("motion.")
        let needsHookForm = html.contains("react-hook-form") || html.contains("useForm")
        let needsDateFns = html.contains("date-fns") || (html.contains("format(") && html.contains("from 'date-fns'"))
        let needsAxios = html.contains("axios") || html.contains("from 'axios'")
        let needsPrettier = html.contains("prettier") || html.contains("formatWithCursor")
        
        // Detect if content has React/JSX code that needs transpiling
        let hasReactImports = html.contains("import React") || html.contains("from 'react'") || html.contains("from \"react\"")
        // Better JSX detection: look for actual JSX syntax (not just React.createElement which doesn't need Babel)
        // JSX syntax includes: <Component, </Component>, JSX attributes like className=, onClick=, etc.
        // IMPORTANT: Must exclude pure SVG/HTML - only detect JSX if React imports OR JSX-specific attributes are present
        let hasJSX = (hasReactImports || html.contains("className=") || html.contains("onClick=") || html.contains("ReactDOM.render") || html.contains("ReactDOM.createRoot")) && !html.contains("React.createElement")
        
        // Build dependency scripts using cache-first approach
        var dependencyScripts = ""
        let cacheManager = CDNCacheManager.shared
        
        // Helper to generate inline script from cached content or fallback to CDN
        func cachedOrCDN(_ url: String, name: String, fallbackCDN: String? = nil) -> String {
            if let cached = cacheManager.getCachedContent(url) {
                // Inline the cached content
                let escapedContent = cached.replacingOccurrences(of: "</script>", with: "<\\/script>")
                return """
                <script>
                // \(name) - loaded from cache (offline)
                \(escapedContent)
                console.log('📦 \(name) loaded from cache');
                </script>
                """
            } else if let cdn = fallbackCDN {
                return """
                <script src="\(cdn)" onerror="console.error('❌ \(name): Failed to load from CDN (offline?)')"></script>
                <script>console.warn('\(name): Using CDN (not cached)');</script>
                """
            }
            return ""
        }
        
        // React, ReactDOM, and Babel - use local bundle first, then cache, then CDN
        if (hasReactImports || hasJSX) && !hasReactScript {
            // Try local bundle first
            if let reactContent = loadDependencyFromBundle("react"),
               let reactDOMContent = loadDependencyFromBundle("react-dom"),
               let babelContent = loadDependencyFromBundle("babel") {
                dependencyScripts += """
                <script>\(reactContent)</script>
                <script>\(reactDOMContent)</script>
                <script>\(babelContent)</script>
                <script>console.log('✅ React, ReactDOM, and Babel loaded from local bundle');</script>
                """
            } else {
                // Try cache, fall back to CDN
                let reactURL = "https://unpkg.com/react@18/umd/react.production.min.js"
                let reactDOMURL = "https://unpkg.com/react-dom@18/umd/react-dom.production.min.js"
                let babelURL = "https://unpkg.com/@babel/standalone/babel.min.js"
                
                dependencyScripts += cachedOrCDN(reactURL, name: "React", fallbackCDN: reactURL)
                dependencyScripts += cachedOrCDN(reactDOMURL, name: "ReactDOM", fallbackCDN: reactDOMURL)
                dependencyScripts += cachedOrCDN(babelURL, name: "Babel", fallbackCDN: babelURL)
            }
        }
        
        // Lucide React - try cache first, then CDN
        if needsLucide {
            let lucideURL = "https://esm.sh/lucide-react@latest"
            if let cached = cacheManager.getCachedContent(lucideURL) {
                // Create inline ESM module from cached content
                dependencyScripts += """
                <script type="module">
                // Lucide React - loaded from cache (offline)
                const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                window.LucideReact = cachedModule;
                ['Play', 'Pause', 'Volume2', 'Info', 'HelpCircle', 'Home', 'User', 'Settings', 'Search', 'Menu', 'X', 'Check', 'ArrowLeft', 'ArrowRight'].forEach(icon => {
                    if (cachedModule[icon]) window[icon] = cachedModule[icon];
                });
                console.log('📦 Lucide React loaded from cache');
                </script>
                """
            } else {
                dependencyScripts += """
                <script type="module">
                try {
                    const LucideReact = await import('\(lucideURL)');
                    window.LucideReact = LucideReact;
                    ['Play', 'Pause', 'Volume2', 'Info', 'HelpCircle', 'Home', 'User', 'Settings', 'Search', 'Menu', 'X', 'Check', 'ArrowLeft', 'ArrowRight'].forEach(icon => {
                        if (LucideReact[icon]) window[icon] = LucideReact[icon];
                    });
                    console.log('Lucide React loaded from CDN');
                } catch (e) {
                    console.error('❌ Lucide React: Failed to load (offline?)', e);
                }
                </script>
                """
            }
        }
        
        // Tailwind CSS - use local bundle first, then cache, then CDN
        if needsTailwind {
            if let localPath = getLocalDependencyPath("tailwind") {
                dependencyScripts += """
                <script src="\(localPath)"></script>
                <script>console.log('Tailwind CSS loaded from local bundle');</script>
                """
            } else {
                let tailwindURL = "https://cdn.tailwindcss.com"
                dependencyScripts += cachedOrCDN(tailwindURL, name: "Tailwind CSS", fallbackCDN: tailwindURL)
            }
        }
        
        // React Router - use local bundle first, then cache, then CDN
        if needsRouter {
            if let localPath = getLocalDependencyPath("react-router") {
                dependencyScripts += """
                <script src="\(localPath)"></script>
                <script>
                window.ReactRouter = window.ReactRouterDOM || {};
                console.log('React Router loaded from local bundle');
                </script>
                """
            } else {
                let routerURL = "https://esm.sh/react-router-dom@6"
                if let cached = cacheManager.getCachedContent(routerURL) {
                    dependencyScripts += """
                    <script type="module">
                    const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                    window.ReactRouter = cachedModule;
                    console.log('📦 React Router loaded from cache');
                    </script>
                    """
                } else {
                    dependencyScripts += """
                    <script type="module">
                    try {
                        const { BrowserRouter, Routes, Route, Link, useNavigate, useParams } = await import('\(routerURL)');
                        window.ReactRouter = { BrowserRouter, Routes, Route, Link, useNavigate, useParams };
                        console.log('React Router loaded from CDN');
                    } catch (e) {
                        console.error('❌ React Router: Failed to load (offline?)', e);
                    }
                    </script>
                    """
                }
            }
        }
        
        // Framer Motion - try cache first, then CDN
        if needsFramer {
            let framerURL = "https://esm.sh/framer-motion@10"
            if let cached = cacheManager.getCachedContent(framerURL) {
                dependencyScripts += """
                <script type="module">
                const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                window.FramerMotion = cachedModule;
                console.log('📦 Framer Motion loaded from cache');
                </script>
                """
            } else {
                dependencyScripts += """
                <script type="module">
                try {
                    const { motion, AnimatePresence } = await import('\(framerURL)');
                    window.FramerMotion = { motion, AnimatePresence };
                    console.log('Framer Motion loaded from CDN');
                } catch (e) {
                    console.error('❌ Framer Motion: Failed to load (offline?)', e);
                }
                </script>
                """
            }
        }
        
        // React Hook Form - try cache first, then CDN
        if needsHookForm {
            let hookFormURL = "https://esm.sh/react-hook-form@7"
            if let cached = cacheManager.getCachedContent(hookFormURL) {
                dependencyScripts += """
                <script type="module">
                const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                window.ReactHookForm = cachedModule;
                console.log('📦 React Hook Form loaded from cache');
                </script>
                """
            } else {
                dependencyScripts += """
                <script type="module">
                try {
                    const { useForm, Controller } = await import('\(hookFormURL)');
                    window.ReactHookForm = { useForm, Controller };
                    console.log('React Hook Form loaded from CDN');
                } catch (e) {
                    console.error('❌ React Hook Form: Failed to load (offline?)', e);
                }
                </script>
                """
            }
        }
        
        // date-fns - try cache first, then CDN
        if needsDateFns {
            let dateFnsURL = "https://esm.sh/date-fns@2"
            if let cached = cacheManager.getCachedContent(dateFnsURL) {
                dependencyScripts += """
                <script type="module">
                const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                window.dateFns = cachedModule;
                console.log('📦 date-fns loaded from cache');
                </script>
                """
            } else {
                dependencyScripts += """
                <script type="module">
                try {
                    const dateFns = await import('\(dateFnsURL)');
                    window.dateFns = dateFns;
                    console.log('date-fns loaded from CDN');
                } catch (e) {
                    console.error('❌ date-fns: Failed to load (offline?)', e);
                }
                </script>
                """
            }
        }
        
        // Axios - use local bundle first, then cache, then CDN
        if needsAxios {
            if let localPath = getLocalDependencyPath("axios") {
                dependencyScripts += """
                <script src="\(localPath)"></script>
                <script>console.log('Axios loaded from local bundle');</script>
                """
            } else {
                let axiosURL = "https://cdn.jsdelivr.net/npm/axios/dist/axios.min.js"
                dependencyScripts += cachedOrCDN(axiosURL, name: "Axios", fallbackCDN: axiosURL)
            }
        }
        
        // Prettier - use local bundles (offline)
        if needsPrettier {
            let prettierStandalone = getLocalDependencyPath("prettier") ?? "Dependencies/prettier-standalone.js"
            let prettierParserBabel = (Bundle.main.resourceURL?.appendingPathComponent("Dependencies/prettier-parser-babel.js").absoluteString)
                ?? "Dependencies/prettier-parser-babel.js"
            let prettierParserHTML = (Bundle.main.resourceURL?.appendingPathComponent("Dependencies/prettier-parser-html.js").absoluteString)
                ?? "Dependencies/prettier-parser-html.js"

            dependencyScripts += """
            <script src="\(prettierStandalone)"></script>
            <script src="\(prettierParserBabel)"></script>
            <script src="\(prettierParserHTML)"></script>
            <script>
            window.Prettier = window.prettier;
            window.PrettierParsers = {
                babel: window.prettierPlugins.babel,
                html: window.prettierPlugins.html
            };
            console.log('Prettier loaded from local bundle');
            </script>
            """
        }
        
        // Mermaid diagram detection and rendering
        let fileName = file.fileName
        let hasMermaid = html.contains("```mermaid") ||
                         html.contains("<script type=\"text/mermaid\">") ||
                         html.contains("<script type='text/mermaid'>") ||
                         (html.contains("graph") && (html.contains("-->") || html.contains("---"))) ||
                         html.contains("sequenceDiagram") ||
                         html.contains("classDiagram") ||
                         html.contains("flowchart") ||
                         html.contains("gantt") ||
                         html.contains("pie") ||
                         fileName.lowercased().hasSuffix(".mmd") ||
                         fileName.lowercased().hasSuffix(".mermaid")
        
        if hasMermaid {
            dependencyScripts += """
            <script src="https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.min.js"></script>
            <script>
            mermaid.initialize({ 
                startOnLoad: true, 
                theme: 'default',
                securityLevel: 'loose',
                flowchart: { useMaxWidth: true, htmlLabels: true }
            });
            console.log('✅ Mermaid.js loaded for diagram rendering');
            
            // Auto-render Mermaid diagrams in code blocks
            document.addEventListener('DOMContentLoaded', function() {
                // Find all pre>code blocks with mermaid class
                const mermaidBlocks = document.querySelectorAll('pre code.language-mermaid, pre code.mermaid');
                mermaidBlocks.forEach(function(block) {
                    const diagram = block.textContent;
                    const div = document.createElement('div');
                    div.className = 'mermaid';
                    div.textContent = diagram;
                    block.parentElement.replaceWith(div);
                });
                
                // Also handle ```mermaid code blocks in markdown-style content
                const allPre = document.querySelectorAll('pre');
                allPre.forEach(function(pre) {
                    const code = pre.querySelector('code');
                    if (code && (code.textContent.includes('graph') || 
                                 code.textContent.includes('sequenceDiagram') ||
                                 code.textContent.includes('classDiagram'))) {
                        const diagram = code.textContent;
                        const div = document.createElement('div');
                        div.className = 'mermaid';
                        div.textContent = diagram;
                        pre.replaceWith(div);
                    }
                });
                
                // Render all Mermaid diagrams
                if (typeof mermaid !== 'undefined') {
                    mermaid.run();
                }
            });
            </script>
            <style>
            .mermaid {
                text-align: center;
                margin: 20px 0;
            }
            </style>
            """
        }
        
        // If we have React code but it's not in script tags, wrap it
        if (hasReactImports || hasJSX) && !html.contains("<script") {
            // Transform imports to use global variables
            var transformedHTML = html
            
            // Detect ESM imports from URLs
            _ = html.range(of: "import.*https?://", options: .regularExpression) != nil ||
                               html.range(of: "import\\(.*https?://", options: .regularExpression) != nil
            
            // Transform lucide-react imports
            if needsLucide {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import \\{([^}]+)\\} from ['\"]lucide-react['\"]",
                    with: "const { $1 } = window.LucideReact || {};",
                    options: .regularExpression
                )
            }
            
            // Transform react-router imports
            if needsRouter {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import \\{([^}]+)\\} from ['\"]react-router-dom['\"]",
                    with: "const { $1 } = window.ReactRouter || {};",
                    options: .regularExpression
                )
            }
            
            // Transform framer-motion imports
            if needsFramer {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import \\{([^}]+)\\} from ['\"]framer-motion['\"]",
                    with: "const { $1 } = window.FramerMotion || {};",
                    options: .regularExpression
                )
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import (motion) from ['\"]framer-motion['\"]",
                    with: "const { motion } = window.FramerMotion || {};",
                    options: .regularExpression
                )
            }
            
            // Transform react-hook-form imports
            if needsHookForm {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import \\{([^}]+)\\} from ['\"]react-hook-form['\"]",
                    with: "const { $1 } = window.ReactHookForm || {};",
                    options: .regularExpression
                )
            }
            
            // Transform date-fns imports
            if needsDateFns {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import \\{([^}]+)\\} from ['\"]date-fns['\"]",
                    with: "const { $1 } = window.dateFns || {};",
                    options: .regularExpression
                )
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import \\* as dateFns from ['\"]date-fns['\"]",
                    with: "const dateFns = window.dateFns || {};",
                    options: .regularExpression
                )
            }
            
            // Transform axios imports
            if needsAxios {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import axios from ['\"]axios['\"]",
                    with: "const axios = window.axios;",
                    options: .regularExpression
                )
            }
            
            // Transform ESM imports from URLs (http://, https://, //) to use authorization wrapper
            // Note: Static imports need to be in async context, so we'll wrap the code if needed
            var needsAsyncWrapper = false
            
            // Default import: import name from 'https://...'
            if transformedHTML.range(of: "import\\s+[a-zA-Z_$][a-zA-Z0-9_$]*\\s+from\\s+['\"]https?://", options: .regularExpression) != nil {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+([a-zA-Z_$][a-zA-Z0-9_$]*)\\s+from\\s+['\"](https?://[^'\"]+)['\"]",
                    with: "const $1 = await window.__dynamicImport('$2');",
                    options: .regularExpression
                )
                needsAsyncWrapper = true
            }
            // Named imports: import { a, b } from 'https://...'
            if transformedHTML.range(of: "import\\s+\\{[^}]+\\}\\s+from\\s+['\"]https?://", options: .regularExpression) != nil {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+\\{([^}]+)\\}\\s+from\\s+['\"](https?://[^'\"]+)['\"]",
                    with: "const { $1 } = await window.__dynamicImport('$2');",
                    options: .regularExpression
                )
                needsAsyncWrapper = true
            }
            // Namespace imports: import * as name from 'https://...'
            if transformedHTML.range(of: "import\\s+\\*\\s+as\\s+[a-zA-Z_$]\\s+from\\s+['\"]https?://", options: .regularExpression) != nil {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+\\*\\s+as\\s+([a-zA-Z_$][a-zA-Z0-9_$]*)\\s+from\\s+['\"](https?://[^'\"]+)['\"]",
                    with: "const $1 = await window.__dynamicImport('$2');",
                    options: .regularExpression
                )
                needsAsyncWrapper = true
            }
            // Side-effect imports: import 'https://...'
            if transformedHTML.range(of: "import\\s+['\"]https?://", options: .regularExpression) != nil {
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+['\"](https?://[^'\"]+)['\"]",
                    with: "await window.__dynamicImport('$1');",
                    options: .regularExpression
                )
                needsAsyncWrapper = true
            }
            
            // Transform dynamic imports: import('https://...')
            transformedHTML = transformedHTML.replacingOccurrences(
                of: "import\\(['\"](https?://[^'\"]+)['\"]\\)",
                with: "window.__dynamicImport('$1')",
                options: .regularExpression
            )
            
            // Transform React imports to use window.React directly (avoid require() timing issues)
            if hasReactImports {
                // Transform "import React from 'react'" or "import React from \"react\""
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+React\\s+from\\s+['\"]react['\"]",
                    with: "const React = window.React;",
                    options: .regularExpression
                )
                // Transform "import { useState, useEffect } from 'react'"
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+\\{([^}]+)\\}\\s+from\\s+['\"]react['\"]",
                    with: "const { $1 } = window.React || {};",
                    options: .regularExpression
                )
                // Transform "import ReactDOM from 'react-dom'"
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+ReactDOM\\s+from\\s+['\"]react-dom['\"]",
                    with: "const ReactDOM = window.ReactDOM;",
                    options: .regularExpression
                )
                // Transform "import { createRoot } from 'react-dom/client'"
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\s+\\{([^}]+)\\}\\s+from\\s+['\"]react-dom/client['\"]",
                    with: "const { $1 } = window.ReactDOM || {};",
                    options: .regularExpression
                )
            }
            
            // Transform export default statements to window assignments
            if (hasReactImports || hasJSX) {
                // Transform "export default ComponentName" to "window.ComponentName = ComponentName"
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "export\\s+default\\s+([A-Z][a-zA-Z0-9_]*)\\s*;",
                    with: "window.$1 = $1;",
                    options: .regularExpression
                )
                
                // Transform "const ComponentName = ...; export default ComponentName" pattern
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "(const\\s+([A-Z][a-zA-Z0-9_]*)\\s*=[^;]+;)\\s*export\\s+default\\s+\\2\\s*;",
                    with: "$1\nwindow.$2 = $2;",
                    options: .regularExpression
                )
                
                // Transform "export const ComponentName = ..." to "const ComponentName = ...; window.ComponentName = ComponentName"
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "export\\s+const\\s+([A-Z][a-zA-Z0-9_]*)\\s*=",
                    with: "const $1 =",
                    options: .regularExpression
                )
                
                // Transform "export default function ComponentName" to "function ComponentName ... window.ComponentName = ComponentName"
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "export\\s+default\\s+function\\s+([A-Z][a-zA-Z0-9_]*)\\s*\\(",
                    with: "function $1(",
                    options: .regularExpression
                )
                
                // Transform "export default () =>" or "export default function()" to named component
                // This is more complex, we'll handle in post-processing
                
                // After all function/const declarations, add window assignments for capitalized components
                // Add a post-processing script to expose all capitalized functions/components
                _ = """
                <script>
                // Post-process: expose all capitalized functions/components to window
                (function() {
                    const originalEval = window.eval;
                    const componentPattern = /(?:const|function|class)\\s+([A-Z][a-zA-Z0-9_]*)\\s*[=(]/g;
                    const matches = transformedHTML.matchAll(componentPattern);
                    for (const match of matches) {
                        const componentName = match[1];
                        if (typeof window[componentName] !== 'undefined' && typeof window[componentName] === 'function') {
                            // Already exposed
                        } else if (typeof eval(componentName) !== 'undefined') {
                            try {
                                window[componentName] = eval(componentName);
                            } catch(e) {
                                // Component not in scope yet
                            }
                        }
                    }
                })();
                </script>
                """
            }
            
            // Wrap in async IIFE if we have ESM imports that use await
            var scriptContent = transformedHTML
            if needsAsyncWrapper {
                scriptContent = """
                (async function() {
                    \(transformedHTML)
                })();
                """
            }
            
            processedHTML = """
            <!DOCTYPE html>
            <html>
            <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>React App</title>
            </head>
            <body>
            <div id="root"></div>
            <script type="\(scriptTypeAttr)">
            \(scriptContent)
            </script>
            <script type="\(scriptTypeAttr)">
            // Auto-render React components after Babel transpiles
            (function() {
                // Wait for React and ReactDOM to be available
                function tryRender() {
                    if (typeof React !== 'undefined' && typeof ReactDOM !== 'undefined') {
                        const rootElement = document.getElementById('root');
                        if (rootElement) {
                            // Check if there's a default export or App component
                            if (typeof App !== 'undefined') {
                                // React 18+ (createRoot)
                                if (ReactDOM.createRoot) {
                                    const root = ReactDOM.createRoot(rootElement);
                                    root.render(React.createElement(App));
                                    console.log('✅ Rendered App component using React 18 createRoot');
                                } else {
                                    // React 17 (render)
                                    ReactDOM.render(React.createElement(App), rootElement);
                                    console.log('✅ Rendered App component using React 17 render');
                                }
                            } else {
                                // Look for any exported component or function
                                const componentNames = Object.keys(window).filter(key => 
                                    typeof window[key] === 'function' && 
                                    key[0] === key[0].toUpperCase() &&
                                    key !== 'React' && key !== 'ReactDOM' && key !== 'Babel'
                                );
                                if (componentNames.length > 0) {
                                    const Component = window[componentNames[0]];
                                    if (ReactDOM.createRoot) {
                                        const root = ReactDOM.createRoot(rootElement);
                                        root.render(React.createElement(Component));
                                        console.log('✅ Rendered component ' + componentNames[0] + ' using React 18 createRoot');
                                    } else {
                                        ReactDOM.render(React.createElement(Component), rootElement);
                                        console.log('✅ Rendered component ' + componentNames[0] + ' using React 17 render');
                                    }
                                } else {
                                    console.warn('⚠️ No React component found to render. Make sure you export a component named "App" or a component with a capitalized name.');
                                }
                            }
                        }
                    } else {
                        // Retry after a short delay
                        setTimeout(tryRender, 100);
                    }
                }
                // Start trying to render after scripts load
                setTimeout(tryRender, 500);
            })();
            </script>
            </body>
            </html>
            """
        } else if hasJSX && html.contains("<script") && !html.contains("type=\"text/babel\"") && !html.contains("type='text/babel'") {
            // Only add type="text/babel" (or with TypeScript preset) if JSX is present (needs transpiling)
            processedHTML = html.replacingOccurrences(of: "<script>", with: "<script type=\"\(scriptTypeAttr)\">")
            
            // Ensure there's a root div for React to render into
            if !processedHTML.contains("id=\"root\"") && !processedHTML.contains("id='root'") {
                if processedHTML.contains("</body>") {
                    processedHTML = processedHTML.replacingOccurrences(
                        of: "</body>",
                        with: "<div id=\"root\"></div></body>"
                    )
                } else if processedHTML.contains("<body>") {
                    processedHTML = processedHTML.replacingOccurrences(
                        of: "<body>",
                        with: "<body><div id=\"root\"></div>"
                    )
                }
            }
            
            // Add auto-render script if ReactDOM.render/createRoot not already present
            if !processedHTML.contains("ReactDOM.createRoot") && !processedHTML.contains("ReactDOM.render") {
                let autoRenderScript = """
                <script type="\(scriptTypeAttr)">
                // Auto-render React components
                (function() {
                    function tryRender() {
                        if (typeof React !== 'undefined' && typeof ReactDOM !== 'undefined') {
                            const rootElement = document.getElementById('root');
                            if (rootElement) {
                                if (typeof App !== 'undefined') {
                                    if (ReactDOM.createRoot) {
                                        const root = ReactDOM.createRoot(rootElement);
                                        root.render(React.createElement(App));
                                        console.log('✅ Auto-rendered App component');
                                    } else {
                                        ReactDOM.render(React.createElement(App), rootElement);
                                        console.log('✅ Auto-rendered App component (React 17)');
                                    }
                                } else {
                                    const componentNames = Object.keys(window).filter(key => 
                                        typeof window[key] === 'function' && 
                                        key[0] === key[0].toUpperCase() &&
                                        key !== 'React' && key !== 'ReactDOM' && key !== 'Babel'
                                    );
                                    if (componentNames.length > 0) {
                                        const Component = window[componentNames[0]];
                                        if (ReactDOM.createRoot) {
                                            const root = ReactDOM.createRoot(rootElement);
                                            root.render(React.createElement(Component));
                                            console.log('✅ Auto-rendered component: ' + componentNames[0]);
                                        } else {
                                            ReactDOM.render(React.createElement(Component), rootElement);
                                            console.log('✅ Auto-rendered component: ' + componentNames[0] + ' (React 17)');
                                        }
                                    } else {
                                        console.warn('⚠️ No React component found to auto-render');
                                    }
                                }
                            }
                        } else {
                            setTimeout(tryRender, 100);
                        }
                    }
                    setTimeout(tryRender, 500);
                })();
                </script>
                """
                
                if processedHTML.contains("</body>") {
                    processedHTML = processedHTML.replacingOccurrences(
                        of: "</body>",
                        with: "\(autoRenderScript)</body>"
                    )
                } else if processedHTML.contains("</html>") {
                    processedHTML = processedHTML.replacingOccurrences(
                        of: "</html>",
                        with: "\(autoRenderScript)</html>"
                    )
                }
            }
        }
        
        // Note: React libraries are now injected via WKUserScript in makeUIView
        // We only need to handle dependency scripts (like Tailwind, Lucide, etc.) here
        if !dependencyScripts.isEmpty {
            // React is already present, just add dependencies
            if processedHTML.contains("</head>") {
                processedHTML = processedHTML.replacingOccurrences(of: "</head>", with: "\(dependencyScripts)</head>")
            } else if processedHTML.contains("<head>") {
                processedHTML = processedHTML.replacingOccurrences(of: "<head>", with: "<head>\(dependencyScripts)")
            }
        }
        
        // Google Fonts caching and replacement (first injectReactSupport function)
        let fontManager = FontCacheManager.shared
        let googleFontsPattern = #"<link[^>]*href=['"]https://fonts\.googleapis\.com[^'"]*['"][^>]*>"#
        let regex = try? NSRegularExpression(pattern: googleFontsPattern, options: [])
        
        if let matches = regex?.matches(in: processedHTML, options: [], range: NSRange(location: 0, length: processedHTML.count)) {
            for match in matches.reversed() {
                let matchRange = Range(match.range, in: processedHTML)!
                let linkTag = String(processedHTML[matchRange])
                
                // Extract URL from href
                if let urlRange = linkTag.range(of: #"href=['"]([^'"]+)['"]"#, options: .regularExpression),
                   let urlMatch = linkTag[urlRange].range(of: #"https://fonts\.googleapis\.com[^'"]+"#, options: .regularExpression) {
                    let fontURL = String(linkTag[urlMatch])
                    
                    // Try to get cached CSS
                    if let cachedCSS = cacheManager.getCachedContent(fontURL) {
                        // Replace font URLs in CSS with cached versions
                        let replacedCSS = fontManager.replaceFontURLsInCSS(cachedCSS)
                        
                        // Replace link tag with style tag containing cached CSS
                        let styleTag = "<style>\(replacedCSS)</style>"
                        processedHTML = processedHTML.replacingCharacters(in: matchRange, with: styleTag)
                        print("✅ Replaced Google Fonts link with cached CSS")
                    }
                }
            }
        }
        
        return processedHTML
    }
    
    /// Inject PWA manifest support - detects manifest.json and injects link tag + meta tags
    private func injectPWASupport(into html: String) -> String {
        var processedHTML = html
        
        // Check if HTML already has a manifest link tag
        let lowerHTML = html.lowercased()
        let hasManifestLink = lowerHTML.contains("rel=\"manifest\"") || 
                              lowerHTML.contains("rel='manifest'") ||
                              lowerHTML.contains("rel=manifest")
        
        // Get the directory where the HTML file is located
        let fileDirectory = file.fileURL.deletingLastPathComponent()
        
        // Check for manifest.json or manifest.webmanifest in the same directory
        let manifestNames = ["manifest.json", "manifest.webmanifest"]
        var manifestURL: URL? = nil
        
        for manifestName in manifestNames {
            let potentialManifest = fileDirectory.appendingPathComponent(manifestName)
            if FileManager.default.fileExists(atPath: potentialManifest.path) {
                manifestURL = potentialManifest
                print("📱 PWA: Found manifest file: \(manifestName)")
                break
            }
        }
        
        // If manifest exists but link tag is missing, inject it
        if let manifest = manifestURL, !hasManifestLink {
            // Use localfile:// scheme for the manifest
            let manifestPath = manifest.lastPathComponent
            let manifestSchemeURL = LocalFileSchemeHandler.schemeURL(for: manifestPath)
            
            // Find the <head> tag and inject manifest link after it
            if let headRange = processedHTML.range(of: "<head>", options: .caseInsensitive) {
                let insertIndex = processedHTML.index(headRange.upperBound, offsetBy: 0)
                let manifestLink = "\n    <link rel=\"manifest\" href=\"\(manifestSchemeURL)\">"
                processedHTML.insert(contentsOf: manifestLink, at: insertIndex)
                print("📱 PWA: Injected manifest link: \(manifestSchemeURL)")
            } else if let htmlRange = processedHTML.range(of: "<html", options: .caseInsensitive) {
                // If no <head> tag, create one
                let insertIndex = processedHTML.index(htmlRange.upperBound, offsetBy: 0)
                let headWithManifest = ">\n<head>\n    <link rel=\"manifest\" href=\"\(manifestSchemeURL)\">\n</head>"
                processedHTML.insert(contentsOf: headWithManifest, at: insertIndex)
                print("📱 PWA: Created <head> and injected manifest link")
            }
        }
        
        // Inject PWA meta tags for iOS (if not already present)
        let hasAppleMobileWebApp = lowerHTML.contains("apple-mobile-web-app-capable")
        let hasAppleMobileWebAppStatusBar = lowerHTML.contains("apple-mobile-web-app-status-bar-style")
        let hasThemeColor = lowerHTML.contains("theme-color")
        
        var metaTags = ""
        
        if !hasAppleMobileWebApp {
            metaTags += "\n    <meta name=\"apple-mobile-web-app-capable\" content=\"yes\">"
        }
        
        if !hasAppleMobileWebAppStatusBar {
            metaTags += "\n    <meta name=\"apple-mobile-web-app-status-bar-style\" content=\"black-translucent\">"
        }
        
        if !hasThemeColor {
            metaTags += "\n    <meta name=\"theme-color\" content=\"#000000\">"
        }
        
        // Inject meta tags into <head>
        if !metaTags.isEmpty {
            if let headRange = processedHTML.range(of: "<head>", options: .caseInsensitive) {
                let insertIndex = processedHTML.index(headRange.upperBound, offsetBy: 0)
                processedHTML.insert(contentsOf: metaTags, at: insertIndex)
                print("📱 PWA: Injected iOS meta tags")
            } else if let htmlRange = processedHTML.range(of: "<html", options: .caseInsensitive) {
                // If no <head> tag, create one with meta tags
                let insertIndex = processedHTML.index(htmlRange.upperBound, offsetBy: 0)
                let headWithMeta = ">\n<head>\(metaTags)\n</head>"
                processedHTML.insert(contentsOf: headWithMeta, at: insertIndex)
                print("📱 PWA: Created <head> with iOS meta tags")
            }
        }
        
        return processedHTML
    }

    private static func preprocessGenmojiTokens(in html: String) -> String {
        let scriptRegex = try? NSRegularExpression(
            pattern: "<(script|style)\\b[\\s\\S]*?<\\/\\1>",
            options: [.caseInsensitive]
        )
        let fullRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var output = ""
        var lastIndex = fullRange.location

        if let scriptRegex = scriptRegex {
            let matches = scriptRegex.matches(in: html, options: [], range: fullRange)
            for match in matches {
                if match.range.location > lastIndex {
                    let segment = (html as NSString).substring(with: NSRange(location: lastIndex, length: match.range.location - lastIndex))
                    output += replaceGenmojiTokensInSegment(segment)
                }
                let protectedSegment = (html as NSString).substring(with: match.range)
                output += protectedSegment
                lastIndex = match.range.location + match.range.length
            }
            if lastIndex < fullRange.location + fullRange.length {
                let tail = (html as NSString).substring(with: NSRange(location: lastIndex, length: fullRange.location + fullRange.length - lastIndex))
                output += replaceGenmojiTokensInSegment(tail)
            }
            return output
        }

        return replaceGenmojiTokensInSegment(html)
    }

    private static func replaceGenmojiTokensInSegment(_ segment: String) -> String {
        var processed = segment
        let patterns = [
            "\\[genmoji\\][\\s\\S]*?\\(([\\s\\S]*?)\\)",
            "!\\[genmoji\\][\\s\\S]*?\\(([\\s\\S]*?)\\)"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            let range = NSRange(processed.startIndex..<processed.endIndex, in: processed)
            var matches: [NSTextCheckingResult] = []
            regex.enumerateMatches(in: processed, options: [], range: range) { result, _, _ in
                if let result = result { matches.append(result) }
            }
            if matches.isEmpty { continue }
            var output = processed as NSString
            for match in matches.reversed() {
                guard match.numberOfRanges > 1 else { continue }
                let srcRange = match.range(at: 1)
                let rawSrc = output.substring(with: srcRange)
                let cleaned = rawSrc.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
                if !cleaned.hasPrefix("appassets://localhost/") { continue }
                let imgTag = "<img src=\"\(cleaned)\" alt=\"genmoji\" style=\"height:1em;width:1em;vertical-align:text-bottom;\" />"
                output = output.replacingCharacters(in: match.range, with: imgTag) as NSString
            }
            processed = output as String
        }
        return processed
    }
    
    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.resourceTracker = resourceTracker
        return coordinator
    }
    
    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var file: HTMLFile?
        var isReactEnabled: Bool = false
        var errorMessage: Binding<String?>?
        var pageWorksOffline: Binding<Bool>?
        var workspaceRoot: URL?
        var resourceTracker: CDNResourceTracker?
        var lastLoadWasFileURL: Bool = false
        var autoDarkMode: Bool = true
        var textExtractionCallback: ((Bool) async -> String?)? = nil
        /// Mirrored from `HTMLWebView.viewportWidth` for dynamic meta viewport injection (Desktop preview).
        var viewportWidth: CGFloat? = nil
        /// Mirrored from `HTMLWebView.dashboardAPIBaseURL` for live API base updates.
        var dashboardAPIBaseURL: String = ""
        
        // Local file scheme handler reference
        var localFileSchemeHandler: LocalFileSchemeHandler?
        
        // Store React library content for injection after page load
        var reactLibraryContent: String?
        var reactDOMLibraryContent: String?
        var babelLibraryContent: String?
        
        // WKScriptMessageHandler
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "logHandler":
                if let messageBody = message.body as? String {
                    if shouldSuppressWebViewLog(messageBody) {
                        return
                    }
                    print("WebView Log: \(messageBody)")
                    
                    // Send to Console Log Manager for UI display (JavaScript · Preview — not Native)
                    ConsoleLogManager.shared.parseAndAddLog(messageBody, source: .javaScriptPreview)
                    
                    // Track resource loading from console logs
                    if let tracker = resourceTracker {
                        if messageBody.contains("React") && messageBody.contains("loaded") {
                            tracker.markLoaded("React")
                        }
                        if messageBody.contains("ReactDOM") && messageBody.contains("loaded") {
                            tracker.markLoaded("ReactDOM")
                        }
                        if messageBody.contains("Babel") && messageBody.contains("loaded") {
                            tracker.markLoaded("Babel")
                        }
                        if messageBody.contains("Mermaid") && messageBody.contains("loaded") {
                            tracker.markLoaded("Mermaid")
                        }
                        if messageBody.contains("Tailwind") && messageBody.contains("loaded") {
                            tracker.markLoaded("Tailwind CSS")
                        }
                        if messageBody.contains("Lucide React") && messageBody.contains("loaded") {
                            tracker.markLoaded("Lucide React")
                        }
                        if messageBody.contains("Framer Motion") && messageBody.contains("loaded") {
                            tracker.markLoaded("Framer Motion")
                        }
                        if messageBody.contains("React Router") && messageBody.contains("loaded") {
                            tracker.markLoaded("React Router")
                        }
                        if messageBody.contains("Axios") && messageBody.contains("loaded") {
                            tracker.markLoaded("Axios")
                        }
                    }
                    
                    // Check for JavaScript errors and show them to user
                    if messageBody.contains("ERROR:") || messageBody.contains("error") || messageBody.contains("Error") {
                        // Extract error message (simplified)
                        let errorMsg = messageBody.replacingOccurrences(of: "ERROR: ", with: "")
                        if errorMsg.count > 0 && errorMsg.count < 200 { // Limit length
                            DispatchQueue.main.async {
                                self.errorMessage?.wrappedValue = "JavaScript error: \(errorMsg)"
                            }
                        }
                    }
                }
                
            case "fsHandler":
                // Handle file system operations
                handleFileSystemOperation(message.body)
                
            case "esmAuthHandler":
                // Handle ESM import authorization request
                if let dict = message.body as? [String: Any],
                   let action = dict["action"] as? String,
                   action == "request",
                   let module = dict["module"] as? String {
                    
                    DispatchQueue.main.async {
                        // Show authorization modal via notification
                        NotificationCenter.default.post(
                            name: NSNotification.Name("RequestESMAuthorization"),
                            object: nil,
                            userInfo: ["module": module]
                        )
                    }
                }
                
            case "textExtractionHandler":
                // Handle text extraction for TTS
                if let dict = message.body as? [String: Any],
                   let _ = dict["text"] as? String,
                   let includeSelection = dict["includeSelection"] as? Bool {
                    // Call the callback if available
                    Task {
                        if let callback = self.textExtractionCallback {
                            let _ = await callback(includeSelection)
                        }
                    }
                }
            case "dbBridgeHandler":
                handleDBBridgeOperation(message.body)
                
            case "copy":
                // Handle copy request from JavaScript
                if let dict = message.body as? [String: Any],
                   let text = dict["text"] as? String {
                    UIPasteboard.general.string = text
                    print("📋 Copied text to clipboard")
                }
                
            case "paste":
                // Handle paste request from JavaScript
                if let dict = message.body as? [String: Any],
                   let callbackId = dict["callbackId"] as? String {
                    let pastedText = UIPasteboard.general.string ?? ""
                    let result: [String: Any] = ["success": true, "text": pastedText, "callbackId": callbackId]
                    if let webView = webView {
                        let jsonString = HTMLWebView.jsonStringForJSEmbedding(result, fallback: "{\"success\":false,\"error\":\"native_json_encode_failed\",\"callbackId\":\"\(callbackId)\"}")
                        let script = "if(window._pasteCallbacks && window._pasteCallbacks['\(callbackId)']) { window._pasteCallbacks['\(callbackId)'](null, '\(pastedText)'); }"
                        webView.evaluateJavaScript(script, completionHandler: nil)
                    }
                }
                
            case "uploadImage":
                // Handle image upload request from JavaScript
                if let dict = message.body as? [String: Any],
                   let callbackId = dict["callbackId"] as? String {
                    // Trigger image picker
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("RequestImageUpload"),
                            object: nil,
                            userInfo: ["callbackId": callbackId]
                        )
                    }
                }
                
            case "injectCode":
                // Handle code injection request from JavaScript
                if let dict = message.body as? [String: Any],
                   let code = dict["code"] as? String,
                   let callbackId = dict["callbackId"] as? String {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("RequestCodeInjection"),
                            object: nil,
                            userInfo: ["code": code, "callbackId": callbackId]
                        )
                    }
                }
                
            default:
                break
            }
        }

        private func shouldSuppressWebViewLog(_ message: String) -> Bool {
            let verbose = UserDefaults.standard.bool(forKey: "VerboseWebViewLogs")
            if verbose { return false }
            let noisyPrefixes = ["🔍", "✅", "📊", "📄", "📱", "🗂️", "🔄"]
            if noisyPrefixes.contains(where: { message.hasPrefix($0) }) {
                return true
            }
            return false
        }
        
        // Helper to handle file system operations
        private func handleFileSystemOperation(_ body: Any) {
            guard let dict = body as? [String: Any],
                  let action = dict["action"] as? String,
                  let path = dict["path"] as? String,
                  let callbackId = dict["callbackId"] as? String else {
                return
            }
            
            DispatchQueue.global(qos: .userInitiated).async {
                let result: [String: Any]
                
                switch action {
                case "readFile":
                    if let fileURL = self.getFileURL(from: path) {
                        do {
                            let content = try String(contentsOf: fileURL, encoding: .utf8)
                            result = ["success": true, "data": content, "callbackId": callbackId]
                        } catch {
                            result = ["success": false, "error": error.localizedDescription, "callbackId": callbackId]
                        }
                    } else {
                        result = ["success": false, "error": "File not found", "callbackId": callbackId]
                    }
                    
                case "writeFile":
                    if let data = dict["data"] as? String,
                       let fileURL = self.getFileURL(from: path) {
                        do {
                            try data.write(to: fileURL, atomically: true, encoding: .utf8)
                            result = ["success": true, "callbackId": callbackId]
                        } catch {
                            result = ["success": false, "error": error.localizedDescription, "callbackId": callbackId]
                        }
                    } else {
                        result = ["success": false, "error": "Invalid path or data", "callbackId": callbackId]
                    }
                    
                case "readdir":
                    if let dirURL = self.getFileURL(from: path, isDirectory: true) {
                        do {
                            let files = try FileManager.default.contentsOfDirectory(atPath: dirURL.path)
                            result = ["success": true, "files": files, "callbackId": callbackId]
                        } catch {
                            result = ["success": false, "error": error.localizedDescription, "callbackId": callbackId]
                        }
                    } else {
                        result = ["success": false, "error": "Directory not found", "callbackId": callbackId]
                    }
                    
                case "exists":
                    if let fileURL = self.getFileURL(from: path) {
                        let exists = FileManager.default.fileExists(atPath: fileURL.path)
                        result = ["success": true, "exists": exists, "callbackId": callbackId]
                    } else {
                        result = ["success": false, "error": "Invalid path", "callbackId": callbackId]
                    }
                    
                case "stat":
                    if let fileURL = self.getFileURL(from: path) {
                        do {
                            let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                            let sizeRaw = attrs[.size]
                            let sizeNS: NSNumber = {
                                switch sizeRaw {
                                case let u as UInt64: return NSNumber(value: u)
                                case let n as NSNumber: return n
                                case let i as Int: return NSNumber(value: i)
                                default: return 0
                                }
                            }()
                            result = ["success": true, "stats": [
                                "size": sizeNS,
                                "modificationDate": (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0,
                                "isDirectory": (attrs[.type] as? FileAttributeType) == .typeDirectory
                            ], "callbackId": callbackId]
                        } catch {
                            result = ["success": false, "error": error.localizedDescription, "callbackId": callbackId]
                        }
                    } else {
                        result = ["success": false, "error": "File not found", "callbackId": callbackId]
                    }
                    
                default:
                    result = ["success": false, "error": "Unknown action", "callbackId": callbackId]
                }
                
                // Execute callback in WebView
                DispatchQueue.main.async {
                    if let webView = self.webView {
                        let jsonString = HTMLWebView.jsonStringForJSEmbedding(
                            result,
                            fallback: "{\"success\":false,\"error\":\"native_json_encode_failed\",\"callbackId\":\"\(callbackId)\"}"
                        )
                        let script = """
                        if (window._fsCallbacks && window._fsCallbacks['\(callbackId)']) {
                            const callback = window._fsCallbacks['\(callbackId)'];
                            delete window._fsCallbacks['\(callbackId)'];
                            const result = \(jsonString);
                            if (result.success) {
                                callback(null, result.data || result.files || result.exists || result.stats);
                            } else {
                                callback(new Error(result.error));
                            }
                        }
                        """
                        webView.evaluateJavaScript(script, completionHandler: nil)
                    }
                }
            }
        }
        
        // MARK: - DB bridge
        
        private func handleDBBridgeOperation(_ body: Any) {
            guard let dict = body as? [String: Any],
                  let callbackId = dict["callbackId"] as? String,
                  let action = dict["action"] as? String else {
                return
            }
            
            DispatchQueue.global(qos: .userInitiated).async {
                var output: [String: Any]
                do {
                    output = try self.performDBBridgeAction(dict: dict, action: action, callbackId: callbackId)
                } catch {
                    output = [
                        "success": false,
                        "error": error.localizedDescription,
                        "code": "db_bridge_error",
                        "callbackId": callbackId
                    ]
                }
                
                DispatchQueue.main.async {
                    self.emitDBCallback(callbackId: callbackId, result: output)
                }
            }
        }
        
        private func performDBBridgeAction(dict: [String: Any], action: String, callbackId: String) throws -> [String: Any] {
            guard isDBBridgeOriginAllowed() else {
                return [
                    "success": false,
                    "error": "DB bridge not allowed for this page origin.",
                    "code": "origin_not_allowed",
                    "callbackId": callbackId
                ]
            }
            
            switch action {
            case "query":
                guard let dbPath = dict["dbPath"] as? String,
                      let sql = dict["sql"] as? String else {
                    return ["success": false, "error": "Missing dbPath/sql.", "code": "invalid_input", "callbackId": callbackId]
                }
                let mode = (dict["mode"] as? String)?.lowercased() ?? "read"
                let allowWrites = mode == "write"
                let allowDestructive = (dict["allowDestructive"] as? Bool) ?? false
                let grantRequested = (dict["grant"] as? Bool) ?? false
                return try runQueryAction(
                    dbPath: dbPath,
                    sql: sql,
                    allowWrites: allowWrites,
                    allowDestructive: allowDestructive,
                    grantRequested: grantRequested,
                    callbackId: callbackId
                )
            case "runSqlScript":
                guard let dbPath = dict["dbPath"] as? String,
                      let script = dict["script"] as? String else {
                    return ["success": false, "error": "Missing dbPath/script.", "code": "invalid_input", "callbackId": callbackId]
                }
                let mode = (dict["mode"] as? String)?.lowercased() ?? "read"
                let allowWrites = mode == "write"
                let allowDestructive = (dict["allowDestructive"] as? Bool) ?? false
                let grantRequested = (dict["grant"] as? Bool) ?? false
                return try runScriptAction(
                    dbPath: dbPath,
                    script: script,
                    allowWrites: allowWrites,
                    allowDestructive: allowDestructive,
                    grantRequested: grantRequested,
                    callbackId: callbackId
                )
            case "readJsonLines":
                guard let path = dict["path"] as? String else {
                    return ["success": false, "error": "Missing path.", "code": "invalid_input", "callbackId": callbackId]
                }
                return readJSONLinesAction(path: path, callbackId: callbackId)
            default:
                return ["success": false, "error": "Unknown dbBridge action.", "code": "invalid_action", "callbackId": callbackId]
            }
        }
        
        private func runQueryAction(
            dbPath: String,
            sql: String,
            allowWrites: Bool,
            allowDestructive: Bool,
            grantRequested: Bool,
            callbackId: String
        ) throws -> [String: Any] {
            guard let dbURL = resolveDBURL(from: dbPath),
                  isSQLitePath(dbURL) else {
                return ["success": false, "error": "Unsupported database path.", "code": "unsupported_db", "callbackId": callbackId]
            }
            
            if !hasDBGrant(dbURL: dbURL) {
                if grantRequested {
                    setDBGrant(dbURL: dbURL, granted: true)
                } else {
                    return ["success": false, "error": "Permission required for this page + database.", "code": "permission_required", "callbackId": callbackId]
                }
            }
            
            let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return ["success": false, "error": "SQL is empty.", "code": "empty_sql", "callbackId": callbackId]
            }
            
            let isReadOnly = isReadOnlySQL(trimmed)
            if !allowWrites && !isReadOnly {
                return ["success": false, "error": "Write statements are blocked in read mode.", "code": "read_only_mode", "callbackId": callbackId]
            }
            if allowWrites && !allowDestructive && seemsDestructive(trimmed) {
                return ["success": false, "error": "Destructive SQL confirmation required.", "code": "destructive_confirmation_required", "callbackId": callbackId]
            }
            
            let maxRows = min(max((extractMaxRows(sql: trimmed) ?? 1000), 1), 5000)
            let result = try executeSQLite(dbURL: dbURL, sql: trimmed, allowWrites: allowWrites, maxRows: maxRows)
            var response: [String: Any] = ["success": true, "callbackId": callbackId]
            response.merge(result) { _, new in new }
            return response
        }
        
        private func runScriptAction(
            dbPath: String,
            script: String,
            allowWrites: Bool,
            allowDestructive: Bool,
            grantRequested: Bool,
            callbackId: String
        ) throws -> [String: Any] {
            let statements = splitSQLScript(script).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !statements.isEmpty else {
                return ["success": false, "error": "Script has no statements.", "code": "empty_sql", "callbackId": callbackId]
            }
            
            if allowWrites == false && statements.contains(where: { !isReadOnlySQL($0) }) {
                return ["success": false, "error": "Script includes write statements while mode=read.", "code": "read_only_mode", "callbackId": callbackId]
            }
            if allowWrites && !allowDestructive && statements.contains(where: { seemsDestructive($0) }) {
                return ["success": false, "error": "Script contains destructive SQL.", "code": "destructive_confirmation_required", "callbackId": callbackId]
            }
            
            var executionSummary: [[String: Any]] = []
            var lastResult: [String: Any] = [:]
            for statement in statements {
                let res = try runQueryAction(
                    dbPath: dbPath,
                    sql: statement,
                    allowWrites: allowWrites,
                    allowDestructive: allowDestructive,
                    grantRequested: grantRequested,
                    callbackId: callbackId
                )
                if (res["success"] as? Bool) == true {
                    executionSummary.append([
                        "sql": statement,
                        "type": (res["type"] as? String) ?? "unknown",
                        "rowCount": (res["rowCount"] as? Int) ?? 0
                    ])
                    lastResult = res
                } else {
                    return res
                }
            }
            
            return [
                "success": true,
                "callbackId": callbackId,
                "type": "script",
                "statementCount": executionSummary.count,
                "results": executionSummary,
                "last": lastResult
            ]
        }
        
        private func readJSONLinesAction(path: String, callbackId: String) -> [String: Any] {
            guard let fileURL = resolveDBURL(from: path),
                  ["jsonl", "ndjson"].contains(fileURL.pathExtension.lowercased()) else {
                return ["success": false, "error": "Only .jsonl/.ndjson supported.", "code": "unsupported_format", "callbackId": callbackId]
            }
            do {
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                let lines = content.split(whereSeparator: \.isNewline)
                let capped = lines.prefix(10000)
                var rows: [[String: Any]] = []
                rows.reserveCapacity(capped.count)
                var parseErrors = 0
                
                for line in capped {
                    let s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                    if s.isEmpty { continue }
                    if let data = s.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data),
                       let dict = obj as? [String: Any] {
                        rows.append(dict)
                    } else {
                        parseErrors += 1
                    }
                }
                return [
                    "success": true,
                    "callbackId": callbackId,
                    "type": "jsonl",
                    "rows": rows,
                    "rowCount": rows.count,
                    "parseErrors": parseErrors
                ]
            } catch {
                return ["success": false, "error": error.localizedDescription, "code": "jsonl_read_failed", "callbackId": callbackId]
            }
        }
        
        private func executeSQLite(dbURL: URL, sql: String, allowWrites: Bool, maxRows: Int) throws -> [String: Any] {
            var db: OpaquePointer?
            defer {
                if let db {
                    sqlite3_close(db)
                }
            }
            let flags: Int32 = allowWrites ? (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) : SQLITE_OPEN_READONLY
            guard sqlite3_open_v2(dbURL.path, &db, flags, nil) == SQLITE_OK, let db else {
                throw NSError(domain: "DBBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to open database file."])
            }
            sqlite3_busy_timeout(db, 2500)
            
            if isReadOnlySQL(sql) {
                var stmt: OpaquePointer?
                defer { sqlite3_finalize(stmt) }
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
                    throw NSError(domain: "DBBridge", code: 2, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
                }
                let colCount = Int(sqlite3_column_count(stmt))
                var columns: [String] = []
                columns.reserveCapacity(colCount)
                for i in 0..<colCount {
                    let name = sqlite3_column_name(stmt, Int32(i))
                    columns.append(name != nil ? String(cString: name!) : "col\(i)")
                }
                
                var rows: [[String: Any]] = []
                while sqlite3_step(stmt) == SQLITE_ROW, rows.count < maxRows {
                    var row: [String: Any] = [:]
                    for i in 0..<colCount {
                        let key = columns[i]
                        let type = sqlite3_column_type(stmt, Int32(i))
                        switch type {
                        case SQLITE_INTEGER:
                            row[key] = Int(sqlite3_column_int64(stmt, Int32(i)))
                        case SQLITE_FLOAT:
                            row[key] = sqlite3_column_double(stmt, Int32(i))
                        case SQLITE_TEXT:
                            if let c = sqlite3_column_text(stmt, Int32(i)) {
                                row[key] = String(cString: c)
                            } else {
                                row[key] = ""
                            }
                        case SQLITE_BLOB:
                            row[key] = "<BLOB \(sqlite3_column_bytes(stmt, Int32(i))) bytes>"
                        default:
                            row[key] = NSNull()
                        }
                    }
                    rows.append(row)
                }
                return ["type": "rows", "columns": columns, "rows": rows, "rowCount": rows.count]
            }
            
            var err: UnsafeMutablePointer<Int8>?
            let rc = sqlite3_exec(db, sql, nil, nil, &err)
            if rc != SQLITE_OK {
                let msg = err != nil ? String(cString: err!) : String(cString: sqlite3_errmsg(db))
                sqlite3_free(err)
                throw NSError(domain: "DBBridge", code: Int(rc), userInfo: [NSLocalizedDescriptionKey: msg])
            }
            let changed = Int(sqlite3_changes(db))
            return ["type": "exec", "rowCount": changed]
        }
        
        private func splitSQLScript(_ script: String) -> [String] {
            script
                .split(separator: ";", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        
        private func isReadOnlySQL(_ sql: String) -> Bool {
            let s = sql.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return s.hasPrefix("select") || s.hasPrefix("with") || s.hasPrefix("pragma")
        }
        
        private func seemsDestructive(_ sql: String) -> Bool {
            let s = sql.lowercased()
            let risky = ["drop ", "truncate ", "alter table", "delete from", "update ", "replace into", "vacuum into", "attach ", "detach ", "reindex "]
            return risky.contains { s.contains($0) }
        }
        
        private func extractMaxRows(sql: String) -> Int? {
            let pattern = #"limit\s+(\d+)"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            let range = NSRange(sql.startIndex..., in: sql)
            guard let match = regex.firstMatch(in: sql, options: [], range: range), match.numberOfRanges > 1,
                  let r = Range(match.range(at: 1), in: sql) else { return nil }
            return Int(sql[r])
        }
        
        private func isDBBridgeOriginAllowed() -> Bool {
            guard let scheme = webView?.url?.scheme?.lowercased() else { return false }
            return scheme == LocalFileSchemeHandler.scheme || scheme == AppBundleSchemeHandler.scheme || scheme == AppAssetsSchemeHandler.scheme
        }
        
        private func resolveDBURL(from path: String) -> URL? {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            
            if trimmed.hasPrefix("file://"), let url = URL(string: trimmed) {
                return isURLAllowed(url) ? url : nil
            }
            
            if trimmed.hasPrefix("\(LocalFileSchemeHandler.scheme)://localhost/") {
                let rel = String(trimmed.dropFirst("\(LocalFileSchemeHandler.scheme)://localhost/".count))
                if let root = workspaceRoot {
                    let url = root.appendingPathComponent(rel)
                    return isURLAllowed(url) ? url : nil
                }
            }
            if trimmed.hasPrefix("\(AppBundleSchemeHandler.scheme)://localhost/") {
                let rel = String(trimmed.dropFirst("\(AppBundleSchemeHandler.scheme)://localhost/".count))
                if let base = Bundle.main.resourceURL {
                    let url = base.appendingPathComponent(rel)
                    return isURLAllowed(url) ? url : nil
                }
            }
            
            if let root = workspaceRoot {
                let url = trimmed.hasPrefix("/") ? URL(fileURLWithPath: trimmed) : root.appendingPathComponent(trimmed)
                return isURLAllowed(url) ? url : nil
            }
            
            return getFileURL(from: trimmed)
        }
        
        private func isURLAllowed(_ url: URL) -> Bool {
            let standardized = url.standardizedFileURL
            if let root = workspaceRoot?.standardizedFileURL.path, standardized.path.hasPrefix(root) {
                return true
            }
            if let bundle = Bundle.main.resourceURL?.standardizedFileURL.path, standardized.path.hasPrefix(bundle) {
                return true
            }
            return false
        }
        
        private func isSQLitePath(_ url: URL) -> Bool {
            ["db", "sqlite", "sqlite3"].contains(url.pathExtension.lowercased())
        }
        
        private func dbGrantKey(dbURL: URL) -> String {
            let page = webView?.url?.absoluteString ?? "unknown-page"
            return "DBBridgeGrant::\(page)::\(dbURL.standardizedFileURL.path)"
        }
        
        private func hasDBGrant(dbURL: URL) -> Bool {
            UserDefaults.standard.bool(forKey: dbGrantKey(dbURL: dbURL))
        }
        
        private func setDBGrant(dbURL: URL, granted: Bool) {
            UserDefaults.standard.set(granted, forKey: dbGrantKey(dbURL: dbURL))
        }
        
        private func emitDBCallback(callbackId: String, result: [String: Any]) {
            guard let webView = webView else { return }
            let jsonString = HTMLWebView.jsonStringForJSEmbedding(
                result,
                fallback: "{\"success\":false,\"error\":\"native_json_encode_failed\",\"callbackId\":\"\(callbackId)\"}"
            )
            let script = """
            (function() {
              if (!window._dbCallbacks || !window._dbCallbacks['\(callbackId)']) return;
              const cb = window._dbCallbacks['\(callbackId)'];
              delete window._dbCallbacks['\(callbackId)'];
              const result = \(jsonString);
              if (result.success) {
                cb.resolve(result);
              } else {
                const e = new Error(result.error || 'DB bridge error');
                if (result.code) e.code = result.code;
                cb.reject(e);
              }
            })();
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
        
        // Helper to convert JavaScript path to iOS file URL
        private func getFileURL(from path: String, isDirectory: Bool = false) -> URL? {
            let fileManager = FileManager.default
            let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            
            // Handle absolute paths
            var filePath = path
            if path.hasPrefix("/") {
                filePath = String(path.dropFirst())
            }
            
            // Resolve relative to documents directory
            let fileURL = documentsPath.appendingPathComponent(filePath)
            
            // Check if file exists
            if fileManager.fileExists(atPath: fileURL.path) {
                return fileURL
            }
            
            // If looking for directory, check if it's a directory
            if isDirectory {
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: fileURL.path, isDirectory: &isDir) && isDir.boolValue {
                    return fileURL
                }
            }
            
            return nil
        }
        
        // Track last reload time to prevent spam
        private var lastReloadTime: Date = Date.distantPast
        
        @objc func esmAuthorizationResponse(_ notification: Notification) {
            guard let authorized = notification.userInfo?["authorized"] as? Bool,
                  let module = notification.userInfo?["module"] as? String,
                  let webView = webView else {
                return
            }
            
            // Update JavaScript to reflect authorization status and resolve/reject pending imports
            let script = """
            (function() {
                window._esmAuthorized = \(authorized ? "true" : "false");
                
                // Process pending imports
                if (window._esmPendingImports && window._esmPendingImports.length > 0) {
                    const pending = window._esmPendingImports.filter(p => p.module === '\(module)');
                    window._esmPendingImports = window._esmPendingImports.filter(p => p.module !== '\(module)');
                    
                    pending.forEach(function(pendingImport) {
                        if (\(authorized ? "true" : "false")) {
                            // Authorized - try to import
                            import('\(module)').then(function(module) {
                                pendingImport.resolve(module);
                            }).catch(function(error) {
                                pendingImport.reject(error);
                            });
                        } else {
                            // Denied - reject
                            pendingImport.reject(new Error('ESM import denied by user: \(module)'));
                        }
                    });
                }
            })();
            """
            
            DispatchQueue.main.async {
                webView.evaluateJavaScript(script) { result, error in
                    if let error = error {
                        print("⚠️ Error handling ESM authorization: \(error.localizedDescription)")
                    } else {
                        print("✅ ESM authorization \(authorized ? "granted" : "denied") for: \(module)")
                    }
                }
            }
        }
        
        @objc func fileUpdated(_ notification: Notification) {
            guard let fileId = notification.userInfo?["fileId"] as? UUID,
                  let currentFile = file,
                  currentFile.id == fileId,
                  let webView = webView else {
                return
            }
            
            // Debounce: Don't reload if we just reloaded in the last 0.5 seconds
            let now = Date()
            if now.timeIntervalSince(lastReloadTime) < 0.5 {
                print("⚠️ Debouncing file update - reloaded too recently")
                return
            }
            
            // Reload the file content with fresh React injection
            DispatchQueue.main.async {
                // Prevent multiple simultaneous loads
                if webView.isLoading {
                    print("⚠️ WebView is loading, skipping file update reload")
                    return
                }
                
                // Stop any current loading
                webView.stopLoading()
                
                // Small delay to ensure stopLoading completes
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    // Double-check we're not already loading
                    guard !webView.isLoading else {
                        print("⚠️ WebView started loading during delay, skipping")
                        return
                    }
                    
                    // Update last reload time
                    self.lastReloadTime = Date()
                    
                    // Enable JavaScript for reloaded content
                    let preferences = WKWebpagePreferences()
                    preferences.allowsContentJavaScript = true
                    webView.configuration.defaultWebpagePreferences = preferences
                    
                    let isDashboard = HTMLWebView.isDashboardStyleFile(currentFile)
                    let hasLocalScripts = currentFile.content.map { self.hasLocalScriptReferences(in: $0) } ?? false
                    let useFileURL = (isDashboard || (hasLocalScripts && currentFile.fileURL.isFileURL)) && currentFile.fileURL.isFileURL
                    if useFileURL {
                        self.lastLoadWasFileURL = true
                        self.pageWorksOffline?.wrappedValue = true
                        if let appBase = HTMLWebView.appBundleBaseURL(for: currentFile.fileURL), let reloadContent = currentFile.content {
                            webView.loadHTMLString(reloadContent, baseURL: appBase)
                            print("🔄 Reloaded bundle HTML via appbundle: \(currentFile.fileName)")
                            return
                        }
                        let fileDir = currentFile.fileURL.deletingLastPathComponent()
                        if HTMLWebView.isDashboardStyleFile(currentFile), !HTMLWebView.workspaceHasDashboardAssets(dir: fileDir),
                           let (bundledHTML, appBase) = HTMLWebView.bundledHTMLAndBase(forFilename: currentFile.fileName) {
                            webView.loadHTMLString(bundledHTML, baseURL: appBase)
                            print("🔄 Reloaded bundled dashboard (workspace missing assets): \(currentFile.fileName)")
                            return
                        }
                        self.localFileSchemeHandler?.workspaceRoot = self.workspaceRoot ?? currentFile.fileURL.deletingLastPathComponent()
                        if let localBase = HTMLWebView.localfileBaseURL(for: currentFile.fileURL, workspaceRoot: self.workspaceRoot),
                           let reloadContent = currentFile.content {
                            webView.loadHTMLString(reloadContent, baseURL: localBase)
                            print("🔄 Reloaded workspace HTML via localfile: \(currentFile.fileName)")
                            return
                        }
                        let readAccess = HTMLWebView.readAccessURL(for: currentFile.fileURL)
                        webView.loadFileURL(currentFile.fileURL, allowingReadAccessTo: readAccess)
                        print("🔄 Reloaded file via URL (dashboard/local refs): \(currentFile.fileName)")
                        return
                    }
                    self.lastLoadWasFileURL = false
                    self.pageWorksOffline?.wrappedValue = false
                    if let content = currentFile.content {
                        var processedContent = content
                        processedContent = LocalFileSchemeHandler.transformLocalPaths(in: processedContent)
                        processedContent = HTMLWebView.preprocessGenmojiTokens(in: processedContent)
                        processedContent = self.isReactEnabled ? self.injectReactSupport(into: processedContent) : processedContent

                        // Base URL selection:
                        // - If the HTML references local scripts/styles, baseURL MUST be the file's directory
                        // - Otherwise, prefer bundleURL so "Dependencies/*" relative paths work
                        let baseURL: URL
                        if hasLocalScripts {
                            baseURL = currentFile.fileURL.deletingLastPathComponent()
                        } else if let bundleURL = Bundle.main.resourceURL {
                            baseURL = bundleURL
                        } else {
                            baseURL = currentFile.fileURL.deletingLastPathComponent()
                        }

                        webView.loadHTMLString(processedContent, baseURL: baseURL)
                        print("🔄 Reloaded content for file: \(currentFile.fileName), React enabled: \(self.isReactEnabled), hasLocalScripts: \(hasLocalScripts)")
                    }
                }
            }
        }

        @objc func reloadRequested(_ notification: Notification) {
            guard let webView = webView else { return }
            if let fileId = notification.userInfo?["fileId"] as? UUID,
               let currentFile = file,
               currentFile.id != fileId {
                return
            }
            DispatchQueue.main.async {
                webView.reload()
            }
        }
        
        @objc func assetsImported(_ notification: Notification) {
            guard let webView = webView else { return }
            if let fileId = notification.userInfo?["fileId"] as? UUID,
               let currentFile = file,
               currentFile.id != fileId {
                return
            }
            let paths = notification.userInfo?["paths"] as? [String] ?? []
            let jsonString = HTMLWebView.jsonStringForJSEmbedding(paths, fallback: "[]")
            let script = """
            (function() {
              try {
                var paths = \(jsonString);
                if (window.__pvOnAssetsUpdated) {
                  window.__pvOnAssetsUpdated(paths);
                }
                window.dispatchEvent(new CustomEvent('pv:assets-updated', { detail: { paths: paths } }));
                return true;
              } catch (e) {
                return false;
              }
            })();
            """
            DispatchQueue.main.async {
                webView.evaluateJavaScript(script) { result, error in
                    if let error = error {
                        print("⚠️ Asset update JS hook failed: \(error.localizedDescription)")
                        webView.reload()
                        return
                    }
                    if let ok = result as? Bool, ok == false {
                        webView.reload()
                    }
                }
            }
        }
        
        // Helper to check if dependency is in top 7 (offline-capable)
        private func isTop7Dependency(_ name: String) -> Bool {
            let top7 = ["lucide-react", "tailwind", "react-router", "framer-motion",
                        "react-hook-form", "date-fns", "axios", "prettier"]
            return top7.contains { name.lowercased().contains($0.lowercased()) }
        }
        
        // Helper to load dependency content from bundle
        private func loadDependencyFromBundle(_ name: String) -> String? {
            let basePath = "Dependencies"
            var fileName: String?
            
            switch name.lowercased() {
            case let n where n.contains("react") && n.contains("dom"):
                fileName = "react-dom.production.min.js"
            case let n where n.contains("react") && !n.contains("dom") && !n.contains("router") && !n.contains("hook"):
                fileName = "react.production.min.js"
            case let n where n.contains("babel"):
                fileName = "babel.min.js"
            case let n where n.contains("axios"):
                fileName = "axios.min.js"
            case let n where n.contains("tailwind"):
                fileName = "tailwindcss.js"
            case let n where n.contains("react-router"):
                fileName = "react-router-dom.min.js"
            case let n where n.contains("prettier"):
                fileName = "prettier-standalone.js"
            default:
                return nil
            }
            
            guard let file = fileName else {
                print("⚠️ [Coordinator] No filename mapping for dependency: \(name)")
                return nil
            }
            
            // Try to load from bundle using URL-based approach (more reliable)
            if let bundleURL = Bundle.main.resourceURL {
                let fileURL = bundleURL.appendingPathComponent(basePath).appendingPathComponent(file)
                if FileManager.default.fileExists(atPath: fileURL.path),
                   let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                    print("✅ [Coordinator] Loaded \(file) from bundle at: \(fileURL.path)")
                    return content
                }
            }
            
            // Try to load from bundle using path-based approach
            if let path = Bundle.main.path(forResource: file, ofType: nil, inDirectory: basePath),
               let content = try? String(contentsOfFile: path, encoding: .utf8) {
                print("✅ [Coordinator] Loaded \(file) from bundle at: \(path)")
                return content
            }
            
            // Fallback: try without subdirectory (if added directly)
            if let path = Bundle.main.path(forResource: file, ofType: nil),
               let content = try? String(contentsOfFile: path, encoding: .utf8) {
                print("✅ [Coordinator] Loaded \(file) from bundle (no subdirectory) at: \(path)")
                return content
            }
            
            print("❌ [Coordinator] Failed to load \(file) from bundle for dependency: \(name)")
            return nil
        }
        
        // Helper to get local file path for bundled dependencies (for script src)
        private func getLocalDependencyPath(_ name: String) -> String? {
            let basePath = "Dependencies/"
            var fileName: String?

            switch name.lowercased() {
            case let n where n.contains("react") && n.contains("dom"):
                fileName = "react-dom.production.min.js"
            case let n where n.contains("react") && !n.contains("dom") && !n.contains("router") && !n.contains("hook"):
                fileName = "react.production.min.js"
            case let n where n.contains("babel"):
                fileName = "babel.min.js"
            case let n where n.contains("axios"):
                fileName = "axios.min.js"
            case let n where n.contains("tailwind"):
                fileName = "tailwindcss.js"
            case let n where n.contains("react-router"):
                fileName = "react-router-dom.min.js"
            case let n where n.contains("prettier"):
                fileName = "prettier-standalone.js"
            default:
                return nil
            }

            guard let file = fileName else { return nil }

            // Prefer absolute file URL so this works even when baseURL is set to the workspace directory.
            if let bundleURL = Bundle.main.resourceURL {
                let fileURL = bundleURL.appendingPathComponent(basePath).appendingPathComponent(file)
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    return fileURL.absoluteString
                }
            }

            // Fallback to relative path (works when baseURL is bundle resource URL)
            return "\(basePath)\(file)"
        }
        
        /// Detect if HTML has local (relative) script or link references
        /// Returns true if there are script/link tags with relative paths (not http/https/data URLs)
        private func hasLocalScriptReferences(in html: String) -> Bool {
            // Patterns for local script/link references
            // Match src="..." or href="..." where the value doesn't start with http://, https://, data:, or //
            let scriptPattern = #"<script[^>]+src\s*=\s*[\"'](?!(https?://|data:|//))([^\"']+)[\"']"#
            let linkPattern = #"<link[^>]+href\s*=\s*[\"'](?!(https?://|data:|//))([^\"']+\.(?:css|js))[\"']"#
            
            let hasLocalScript = html.range(of: scriptPattern, options: .regularExpression) != nil
            let hasLocalLink = html.range(of: linkPattern, options: .regularExpression) != nil
            
            if hasLocalScript || hasLocalLink {
                print("🔍 [Coordinator] Detected local script/link references in HTML")
            }
            
            return hasLocalScript || hasLocalLink
        }
        
        private func injectReactSupport(into html: String) -> String {
            var processedHTML = html
            
            // Detect if this is a TypeScript file
            let fileExt = (file?.fileName as? NSString)?.pathExtension.lowercased() ?? ""
            let isTypeScript = fileExt == "ts" || fileExt == "tsx"
            
            // Babel preset attribute for TypeScript support
            let babelPresets = isTypeScript ? "typescript,react" : "react"
            let scriptTypeAttr = isTypeScript ? "text/babel\" data-presets=\"\(babelPresets)" : "text/babel"
            
            // Check if React is already included (case-insensitive)
            // Be more specific - look for actual script tags with React, not just the word "react" in content
            let lowerHTML = html.lowercased()
            let hasReactScript = lowerHTML.contains("<script") && (
                lowerHTML.contains("react.production.min.js") ||
                lowerHTML.contains("react.development.js") ||
                lowerHTML.contains("react-dom.production.min.js") ||
                lowerHTML.contains("react-dom.development.js") ||
                lowerHTML.contains("babel.min.js") ||
                lowerHTML.contains("babel.standalone")
            )
            let hasReact = hasReactScript
            
            print("🔍 [Coordinator] React detection: hasReactScript=\(hasReactScript), isTypeScript=\(isTypeScript), will inject=\(!hasReact)")
            
            // Detect dependencies
            let needsLucide = html.contains("lucide-react")
            let needsTailwind = html.contains("tailwind") || (html.contains("className") && html.contains("bg-"))
            let needsRouter = html.contains("react-router") || html.contains("BrowserRouter") || html.contains("Route")
            let needsFramer = html.contains("framer-motion") || html.contains("motion.")
            let needsHookForm = html.contains("react-hook-form") || html.contains("useForm")
            let needsDateFns = html.contains("date-fns") || (html.contains("format(") && html.contains("from 'date-fns'"))
            let needsAxios = html.contains("axios") || html.contains("from 'axios'")
            let needsPrettier = html.contains("prettier") || html.contains("formatWithCursor")
            
            // Detect if content has React/JSX code that needs transpiling
            let hasReactImports = html.contains("import React") || html.contains("from 'react'") || html.contains("from \"react\"")
            // Better JSX detection: look for actual JSX syntax (not just React.createElement which doesn't need Babel)
            // JSX syntax includes: <Component, </Component>, JSX attributes like className=, onClick=, etc.
            let hasJSX = (hasReactImports || html.contains("className=") || html.contains("onClick=") || html.contains("ReactDOM.render") || html.contains("ReactDOM.createRoot")) && !html.contains("React.createElement")
            
            // Track resource loading
            if let tracker = resourceTracker {
                if (hasReactImports || hasJSX) && !hasReactScript {
                    tracker.startLoading("React")
                    tracker.startLoading("ReactDOM")
                    tracker.startLoading("Babel")
                }
                if needsLucide { tracker.startLoading("Lucide React") }
                if needsTailwind { tracker.startLoading("Tailwind CSS") }
                if needsRouter { tracker.startLoading("React Router") }
                if needsFramer { tracker.startLoading("Framer Motion") }
                if needsHookForm { tracker.startLoading("React Hook Form") }
                if needsDateFns { tracker.startLoading("date-fns") }
                if needsAxios { tracker.startLoading("Axios") }
            }
            
            // Build dependency scripts using cache-first approach
            var dependencyScripts = ""
            let cacheManager = CDNCacheManager.shared
            
            // Helper to generate inline script from cached content or fallback to CDN
            func cachedOrCDN(_ url: String, name: String, fallbackCDN: String? = nil) -> String {
                if let cached = cacheManager.getCachedContent(url) {
                    let escapedContent = cached.replacingOccurrences(of: "</script>", with: "<\\/script>")
                    return """
                    <script>
                    // \(name) - loaded from cache (offline)
                    \(escapedContent)
                    console.log('📦 \(name) loaded from cache');
                    </script>
                    """
                } else if let cdn = fallbackCDN {
                    return """
                    <script src="\(cdn)" onerror="console.error('❌ \(name): Failed to load from CDN (offline?)')"></script>
                    <script>console.warn('\(name): Using CDN (not cached)');</script>
                    """
                }
                return ""
            }
            
            // Lucide React - try cache first, then CDN
            if needsLucide {
                let lucideURL = "https://esm.sh/lucide-react@latest"
                if let cached = cacheManager.getCachedContent(lucideURL) {
                    dependencyScripts += """
                    <script type="module">
                    const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                    window.LucideReact = cachedModule;
                    ['Play', 'Pause', 'Volume2', 'Info', 'HelpCircle', 'Home', 'User', 'Settings', 'Search', 'Menu', 'X', 'Check', 'ArrowLeft', 'ArrowRight'].forEach(icon => {
                        if (cachedModule[icon]) window[icon] = cachedModule[icon];
                    });
                    console.log('📦 Lucide React loaded from cache');
                    </script>
                    """
                } else {
                    dependencyScripts += """
                    <script type="module">
                    try {
                        const LucideReact = await import('\(lucideURL)');
                        window.LucideReact = LucideReact;
                        ['Play', 'Pause', 'Volume2', 'Info', 'HelpCircle', 'Home', 'User', 'Settings', 'Search', 'Menu', 'X', 'Check', 'ArrowLeft', 'ArrowRight'].forEach(icon => {
                            if (LucideReact[icon]) window[icon] = LucideReact[icon];
                        });
                        console.log('Lucide React loaded from CDN');
                    } catch (e) {
                        console.error('❌ Lucide React: Failed to load (offline?)', e);
                    }
                    </script>
                    """
                }
            }
            
            // Tailwind CSS - use local bundle first, then cache, then CDN
            if needsTailwind {
                if let localPath = getLocalDependencyPath("tailwind") {
                    dependencyScripts += """
                    <script src="\(localPath)"></script>
                    <script>console.log('Tailwind CSS loaded from local bundle');</script>
                    """
                } else {
                    let tailwindURL = "https://cdn.tailwindcss.com"
                    dependencyScripts += cachedOrCDN(tailwindURL, name: "Tailwind CSS", fallbackCDN: tailwindURL)
                }
            }
            
            // React Router - use local bundle first, then cache, then CDN
            if needsRouter {
                if let localPath = getLocalDependencyPath("react-router") {
                    dependencyScripts += """
                    <script src="\(localPath)"></script>
                    <script>
                    window.ReactRouter = window.ReactRouterDOM || {};
                    console.log('React Router loaded from local bundle');
                    </script>
                    """
                } else {
                    let routerURL = "https://esm.sh/react-router-dom@6"
                    if let cached = cacheManager.getCachedContent(routerURL) {
                        dependencyScripts += """
                        <script type="module">
                        const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                        window.ReactRouter = cachedModule;
                        console.log('📦 React Router loaded from cache');
                        </script>
                        """
                    } else {
                        dependencyScripts += """
                        <script type="module">
                        try {
                            const { BrowserRouter, Routes, Route, Link, useNavigate, useParams } = await import('\(routerURL)');
                            window.ReactRouter = { BrowserRouter, Routes, Route, Link, useNavigate, useParams };
                            console.log('React Router loaded from CDN');
                        } catch (e) {
                            console.error('❌ React Router: Failed to load (offline?)', e);
                        }
                        </script>
                        """
                    }
                }
            }
            
            // Framer Motion - try cache first, then CDN
            if needsFramer {
                let framerURL = "https://esm.sh/framer-motion@10"
                if let cached = cacheManager.getCachedContent(framerURL) {
                    dependencyScripts += """
                    <script type="module">
                    const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                    window.FramerMotion = cachedModule;
                    console.log('📦 Framer Motion loaded from cache');
                    </script>
                    """
                } else {
                    dependencyScripts += """
                    <script type="module">
                    try {
                        const { motion, AnimatePresence } = await import('\(framerURL)');
                        window.FramerMotion = { motion, AnimatePresence };
                        console.log('Framer Motion loaded from CDN');
                    } catch (e) {
                        console.error('❌ Framer Motion: Failed to load (offline?)', e);
                    }
                    </script>
                    """
                }
            }
            
            // React Hook Form - try cache first, then CDN
            if needsHookForm {
                let hookFormURL = "https://esm.sh/react-hook-form@7"
                if let cached = cacheManager.getCachedContent(hookFormURL) {
                    dependencyScripts += """
                    <script type="module">
                    const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                    window.ReactHookForm = cachedModule;
                    console.log('📦 React Hook Form loaded from cache');
                    </script>
                    """
                } else {
                    dependencyScripts += """
                    <script type="module">
                    try {
                        const { useForm, Controller } = await import('\(hookFormURL)');
                        window.ReactHookForm = { useForm, Controller };
                        console.log('React Hook Form loaded from CDN');
                    } catch (e) {
                        console.error('❌ React Hook Form: Failed to load (offline?)', e);
                    }
                    </script>
                    """
                }
            }
            
            // date-fns - try cache first, then CDN
            if needsDateFns {
                let dateFnsURL = "https://esm.sh/date-fns@2"
                if let cached = cacheManager.getCachedContent(dateFnsURL) {
                    dependencyScripts += """
                    <script type="module">
                    const cachedModule = await import('data:text/javascript;base64,\(Data(cached.utf8).base64EncodedString())');
                    window.dateFns = cachedModule;
                    console.log('📦 date-fns loaded from cache');
                    </script>
                    """
                } else {
                    dependencyScripts += """
                    <script type="module">
                    try {
                        const dateFns = await import('\(dateFnsURL)');
                        window.dateFns = dateFns;
                        console.log('date-fns loaded from CDN');
                    } catch (e) {
                        console.error('❌ date-fns: Failed to load (offline?)', e);
                    }
                    </script>
                    """
                }
            }
            
            // Axios - use local bundle first, then cache, then CDN
            if needsAxios {
                if let localPath = getLocalDependencyPath("axios") {
                    dependencyScripts += """
                    <script src="\(localPath)"></script>
                    <script>console.log('Axios loaded from local bundle');</script>
                    """
                } else {
                    let axiosURL = "https://cdn.jsdelivr.net/npm/axios/dist/axios.min.js"
                    dependencyScripts += cachedOrCDN(axiosURL, name: "Axios", fallbackCDN: axiosURL)
                }
            }
            
            // Prettier - use local bundles
            if needsPrettier {
                let prettierStandalone = getLocalDependencyPath("prettier") ?? "Dependencies/prettier-standalone.js"
                let prettierParserBabel = (Bundle.main.resourceURL?.appendingPathComponent("Dependencies/prettier-parser-babel.js").absoluteString)
                    ?? "Dependencies/prettier-parser-babel.js"
                let prettierParserHTML = (Bundle.main.resourceURL?.appendingPathComponent("Dependencies/prettier-parser-html.js").absoluteString)
                    ?? "Dependencies/prettier-parser-html.js"

                dependencyScripts += """
                <script src="\(prettierStandalone)"></script>
                <script src="\(prettierParserBabel)"></script>
                <script src="\(prettierParserHTML)"></script>
                <script>
                window.Prettier = window.prettier;
                window.PrettierParsers = {
                    babel: window.prettierPlugins.babel,
                    html: window.prettierPlugins.html
                };
                console.log('Prettier loaded from local bundle');
                </script>
                """
            }
            
            // Mermaid diagram detection and rendering
            let fileName = file?.fileName ?? ""
            let hasMermaid = html.contains("```mermaid") ||
                             html.contains("<script type=\"text/mermaid\">") ||
                             html.contains("<script type='text/mermaid'>") ||
                             (html.contains("graph") && (html.contains("-->") || html.contains("---"))) ||
                             html.contains("sequenceDiagram") ||
                             html.contains("classDiagram") ||
                             html.contains("flowchart") ||
                             html.contains("gantt") ||
                             html.contains("pie") ||
                             fileName.lowercased().hasSuffix(".mmd") ||
                             fileName.lowercased().hasSuffix(".mermaid")
            
            if hasMermaid {
                if let tracker = resourceTracker {
                    tracker.startLoading("Mermaid")
                }
                dependencyScripts += """
                <script src="https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.min.js"></script>
                <script>
                mermaid.initialize({ 
                    startOnLoad: true, 
                    theme: 'default',
                    securityLevel: 'loose',
                    flowchart: { useMaxWidth: true, htmlLabels: true }
                });
                console.log('✅ Mermaid.js loaded for diagram rendering');
                
                // Auto-render Mermaid diagrams in code blocks
                document.addEventListener('DOMContentLoaded', function() {
                    // Find all pre>code blocks with mermaid class
                    const mermaidBlocks = document.querySelectorAll('pre code.language-mermaid, pre code.mermaid');
                    mermaidBlocks.forEach(function(block) {
                        const diagram = block.textContent;
                        const div = document.createElement('div');
                        div.className = 'mermaid';
                        div.textContent = diagram;
                        block.parentElement.replaceWith(div);
                    });
                    
                    // Also handle ```mermaid code blocks in markdown-style content
                    const allPre = document.querySelectorAll('pre');
                    allPre.forEach(function(pre) {
                        const code = pre.querySelector('code');
                        if (code && (code.textContent.includes('graph') || 
                                     code.textContent.includes('sequenceDiagram') ||
                                     code.textContent.includes('classDiagram'))) {
                            const diagram = code.textContent;
                            const div = document.createElement('div');
                            div.className = 'mermaid';
                            div.textContent = diagram;
                            pre.replaceWith(div);
                        }
                    });
                    
                    // Render all Mermaid diagrams
                    if (typeof mermaid !== 'undefined') {
                        mermaid.run();
                    }
                });
                </script>
                <style>
                .mermaid {
                    text-align: center;
                    margin: 20px 0;
                }
                </style>
                """
            }
            
            // If we have React code but it's not in script tags, wrap it
            if (hasReactImports || hasJSX) && !html.contains("<script") {
                // Transform imports to use global variables
                var transformedHTML = html
                
                // Transform lucide-react imports
                if needsLucide {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import \\{([^}]+)\\} from ['\"]lucide-react['\"]",
                        with: "const { $1 } = window.LucideReact || {};",
                        options: .regularExpression
                    )
                }
                
                // Transform react-router imports
                if needsRouter {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import \\{([^}]+)\\} from ['\"]react-router-dom['\"]",
                        with: "const { $1 } = window.ReactRouter || {};",
                        options: .regularExpression
                    )
                }
                
                // Transform framer-motion imports
                if needsFramer {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import \\{([^}]+)\\} from ['\"]framer-motion['\"]",
                        with: "const { $1 } = window.FramerMotion || {};",
                        options: .regularExpression
                    )
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import (motion) from ['\"]framer-motion['\"]",
                        with: "const { motion } = window.FramerMotion || {};",
                        options: .regularExpression
                    )
                }
                
                // Transform react-hook-form imports
                if needsHookForm {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import \\{([^}]+)\\} from ['\"]react-hook-form['\"]",
                        with: "const { $1 } = window.ReactHookForm || {};",
                        options: .regularExpression
                    )
                }
                
                // Transform date-fns imports
                if needsDateFns {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import \\{([^}]+)\\} from ['\"]date-fns['\"]",
                        with: "const { $1 } = window.dateFns || {};",
                        options: .regularExpression
                    )
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import \\* as dateFns from ['\"]date-fns['\"]",
                        with: "const dateFns = window.dateFns || {};",
                        options: .regularExpression
                    )
                }
                
                // Transform axios imports
                if needsAxios {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import axios from ['\"]axios['\"]",
                        with: "const axios = window.axios;",
                        options: .regularExpression
                    )
                }
                
                // Transform ESM imports from URLs (http://, https://, //) to use authorization wrapper
                var needsAsyncWrapper = false
                
                // Default import: import name from 'https://...'
                if transformedHTML.range(of: "import\\s+[a-zA-Z_$][a-zA-Z0-9_$]*\\s+from\\s+['\"]https?://", options: .regularExpression) != nil {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import\\s+([a-zA-Z_$][a-zA-Z0-9_$]*)\\s+from\\s+['\"](https?://[^'\"]+)['\"]",
                        with: "const $1 = await window.__dynamicImport('$2');",
                        options: .regularExpression
                    )
                    needsAsyncWrapper = true
                }
                // Named imports: import { a, b } from 'https://...'
                if transformedHTML.range(of: "import\\s+\\{[^}]+\\}\\s+from\\s+['\"]https?://", options: .regularExpression) != nil {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import\\s+\\{([^}]+)\\}\\s+from\\s+['\"](https?://[^'\"]+)['\"]",
                        with: "const { $1 } = await window.__dynamicImport('$2');",
                        options: .regularExpression
                    )
                    needsAsyncWrapper = true
                }
                // Namespace imports: import * as name from 'https://...'
                if transformedHTML.range(of: "import\\s+\\*\\s+as\\s+[a-zA-Z_$]\\s+from\\s+['\"]https?://", options: .regularExpression) != nil {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import\\s+\\*\\s+as\\s+([a-zA-Z_$][a-zA-Z0-9_$]*)\\s+from\\s+['\"](https?://[^'\"]+)['\"]",
                        with: "const $1 = await window.__dynamicImport('$2');",
                        options: .regularExpression
                    )
                    needsAsyncWrapper = true
                }
                // Side-effect imports: import 'https://...'
                if transformedHTML.range(of: "import\\s+['\"]https?://", options: .regularExpression) != nil {
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "import\\s+['\"](https?://[^'\"]+)['\"]",
                        with: "await window.__dynamicImport('$1');",
                        options: .regularExpression
                    )
                    needsAsyncWrapper = true
                }
                
                // Transform dynamic imports: import('https://...')
                transformedHTML = transformedHTML.replacingOccurrences(
                    of: "import\\(['\"](https?://[^'\"]+)['\"]\\)",
                    with: "window.__dynamicImport('$1')",
                    options: .regularExpression
                )
                
                // Transform export default statements to window assignments
                if (hasReactImports || hasJSX) {
                    // Transform "export default ComponentName" to "window.ComponentName = ComponentName"
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "export\\s+default\\s+([A-Z][a-zA-Z0-9_]*)\\s*;",
                        with: "window.$1 = $1;",
                        options: .regularExpression
                    )
                    
                    // Transform "const ComponentName = ...; export default ComponentName" pattern
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "(const\\s+([A-Z][a-zA-Z0-9_]*)\\s*=[^;]+;)\\s*export\\s+default\\s+\\2\\s*;",
                        with: "$1\nwindow.$2 = $2;",
                        options: .regularExpression
                    )
                    
                    // Transform "export const ComponentName = ..." to "const ComponentName = ...; window.ComponentName = ComponentName"
                    transformedHTML = transformedHTML.replacingOccurrences(
                        of: "export\\s+const\\s+([A-Z][a-zA-Z0-9_]*)\\s*=",
                        with: "const $1 =",
                        options: .regularExpression
                    )
                    
                    // After all const declarations, add window assignments for capitalized components
                    // This is a fallback for components that are defined but not exported
                    // We'll handle this in the auto-render script instead
                }
                
                // Wrap in async IIFE if we have ESM imports that use await
                var scriptContent = transformedHTML
                if needsAsyncWrapper {
                    scriptContent = """
                    (async function() {
                        \(transformedHTML)
                    })();
                    """
                }
                
                processedHTML = """
                <!DOCTYPE html>
                <html>
                <head>
                <meta charset="UTF-8">
                <meta name="viewport" content="width=device-width, initial-scale=1.0">
                <title>React App</title>
                </head>
                <body>
                <div id="root"></div>
                <script type="\(scriptTypeAttr)">
                \(scriptContent)
                </script>
                <script type="\(scriptTypeAttr)">
                // Auto-render React components after Babel transpiles
                (function() {
                    // Wait for React and ReactDOM to be available
                    function tryRender() {
                        if (typeof React !== 'undefined' && typeof ReactDOM !== 'undefined') {
                            const rootElement = document.getElementById('root');
                            if (rootElement) {
                                // Check if there's a default export or App component
                                if (typeof App !== 'undefined') {
                                    // React 18+ (createRoot)
                                    if (ReactDOM.createRoot) {
                                        const root = ReactDOM.createRoot(rootElement);
                                        root.render(React.createElement(App));
                                        console.log('✅ Rendered App component using React 18 createRoot');
                                    } else {
                                        // React 17 (render)
                                        ReactDOM.render(React.createElement(App), rootElement);
                                        console.log('✅ Rendered App component using React 17 render');
                                    }
                                } else {
                                    // Look for any exported component or function
                                    const componentNames = Object.keys(window).filter(key => 
                                        typeof window[key] === 'function' && 
                                        key[0] === key[0].toUpperCase() &&
                                        key !== 'React' && key !== 'ReactDOM' && key !== 'Babel'
                                    );
                                    if (componentNames.length > 0) {
                                        const Component = window[componentNames[0]];
                                        if (ReactDOM.createRoot) {
                                            const root = ReactDOM.createRoot(rootElement);
                                            root.render(React.createElement(Component));
                                            console.log('✅ Rendered component ' + componentNames[0] + ' using React 18 createRoot');
                                        } else {
                                            ReactDOM.render(React.createElement(Component), rootElement);
                                            console.log('✅ Rendered component ' + componentNames[0] + ' using React 17 render');
                                        }
                                    } else {
                                        console.warn('⚠️ No React component found to render. Make sure you export a component named "App" or a component with a capitalized name.');
                                    }
                                }
                            }
                        } else {
                            // Retry after a short delay
                            setTimeout(tryRender, 100);
                        }
                    }
                    // Start trying to render after scripts load
                    setTimeout(tryRender, 500);
                })();
                </script>
                </body>
                </html>
                """
            } else if (hasReactImports || hasJSX) && html.contains("<script") && !html.contains("type=\"text/babel\"") && !html.contains("type='text/babel'") {
                processedHTML = html.replacingOccurrences(of: "<script>", with: "<script type=\"text/babel\">")
            }
            
            // Note: React libraries are now injected via WKUserScript in makeUIView
            // We only need to handle dependency scripts (like Tailwind, Lucide, etc.) here
            if !dependencyScripts.isEmpty {
                // React is already present, just add dependencies
                if processedHTML.contains("</head>") {
                    processedHTML = processedHTML.replacingOccurrences(of: "</head>", with: "\(dependencyScripts)</head>")
                } else if processedHTML.contains("<head>") {
                    processedHTML = processedHTML.replacingOccurrences(of: "<head>", with: "<head>\(dependencyScripts)")
                }
            }
            
            // Google Fonts caching and replacement
            let fontManager = FontCacheManager.shared
            let googleFontsPattern = #"<link[^>]*href=['"]https://fonts\.googleapis\.com[^'"]*['"][^>]*>"#
            let regex = try? NSRegularExpression(pattern: googleFontsPattern, options: [])
            
            if let matches = regex?.matches(in: processedHTML, options: [], range: NSRange(location: 0, length: processedHTML.count)) {
                for match in matches.reversed() {
                    let matchRange = Range(match.range, in: processedHTML)!
                    let linkTag = String(processedHTML[matchRange])
                    
                    // Extract URL from href
                    if let urlRange = linkTag.range(of: #"href=['"]([^'"]+)['"]"#, options: .regularExpression),
                       let urlMatch = linkTag[urlRange].range(of: #"https://fonts\.googleapis\.com[^'"]+"#, options: .regularExpression) {
                        let fontURL = String(linkTag[urlMatch])
                        
                        // Try to get cached CSS
                        if let cachedCSS = cacheManager.getCachedContent(fontURL) {
                            // Replace font URLs in CSS with cached versions
                            let replacedCSS = fontManager.replaceFontURLsInCSS(cachedCSS)
                            
                            // Replace link tag with style tag containing cached CSS
                            let styleTag = "<style>\(replacedCSS)</style>"
                            processedHTML = processedHTML.replacingCharacters(in: matchRange, with: styleTag)
                            print("✅ Replaced Google Fonts link with cached CSS")
                        }
                    }
                }
            }
            
            return processedHTML
        }
        
        // Method to extract text from web view
        func extractText(includeSelection: Bool, completion: @escaping (String?) -> Void) {
            guard let webView = webView else {
                completion(nil)
                return
            }
            
            let script = """
            (function() {
                if (typeof window.extractMainContent === 'function') {
                    return window.extractMainContent(\(includeSelection ? "true" : "false"));
                }
                return '';
            })();
            """
            
            webView.evaluateJavaScript(script) { result, error in
                if let error = error {
                    print("❌ TTS: Text extraction error: \(error.localizedDescription)")
                    completion(nil)
                    return
                }
                
                if let text = result as? String {
                    completion(text)
                } else {
                    completion(nil)
                }
            }
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Log when page finishes loading
            print("WebView finished loading")

            HTMLWebView.applyViewportMeta(to: webView, width: viewportWidth)
            
            // Clear any previous errors
            DispatchQueue.main.async {
                self.errorMessage?.wrappedValue = nil
            }
            
            // Listen for text extraction requests
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleTextExtractionRequest(_:)),
                name: NSNotification.Name("RequestTextExtraction"),
                object: nil
            )
            
            // Do not inject React or run React diagnostics for file-URL loads (e.g. dashboard with local assets)
            if lastLoadWasFileURL {
                return
            }
            
            // Check if JSX is present to determine if Babel is needed
            let htmlContent = file?.content ?? ""
            let needsBabel = (htmlContent.contains("<") && (
                htmlContent.range(of: "<[A-Z][a-zA-Z0-9]*", options: String.CompareOptions.regularExpression) != nil ||
                htmlContent.contains("</") ||
                (htmlContent.contains("className=") || htmlContent.contains("className =")) ||
                (htmlContent.contains("onClick=") || htmlContent.contains("onClick =")) ||
                (htmlContent.contains("return (") && htmlContent.contains("<"))
            )) && !htmlContent.contains("React.createElement")
            
            // Check if React is already loaded from CDN (from injectReactSupport)
            let checkCDNLoadedScript = """
            (function() {
                return {
                    reactLoaded: typeof React !== 'undefined' || typeof window.React !== 'undefined',
                    reactDOMLoaded: typeof ReactDOM !== 'undefined' || typeof window.ReactDOM !== 'undefined',
                    babelLoaded: typeof Babel !== 'undefined' || typeof window.Babel !== 'undefined'
                };
            })();
            """
            
            // First check if React is already loaded from CDN
            webView.evaluateJavaScript(checkCDNLoadedScript) { [weak self] result, error in
                guard let self = self else { return }
                if let statusDict = result as? [String: Any] {
                    let reactLoaded = statusDict["reactLoaded"] as? Bool ?? false
                    let reactDOMLoaded = statusDict["reactDOMLoaded"] as? Bool ?? false
                    
                    if reactLoaded && reactDOMLoaded {
                        print("✅ React libraries already loaded from CDN, skipping bundle injection")
                        DispatchQueue.main.async {
                            self.errorMessage?.wrappedValue = nil
                        }
                        return
                    }
                }
                
                // If not loaded from CDN, try to inject from bundle
                if self.isReactEnabled, let react = self.reactLibraryContent, let reactDOM = self.reactDOMLibraryContent {
                    self.injectReactFromBundle(react: react, reactDOM: reactDOM, needsBabel: needsBabel)
                } else if self.isReactEnabled {
                    // React libraries not in bundle and not in CDN
                    print("❌ React libraries not loaded from bundle or CDN")
                    DispatchQueue.main.async {
                        self.errorMessage?.wrappedValue = "React libraries failed to load: React, ReactDOM, Babel. Check internet connection if using CDN."
                    }
                }
            }
            
            // Inject React libraries via evaluateJavaScript after page load
            if isReactEnabled, let react = reactLibraryContent, let reactDOM = reactDOMLibraryContent {
                injectReactFromBundle(react: react, reactDOM: reactDOM, needsBabel: needsBabel)
            }
            
            // Check React status after a delay to allow scripts to load
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                // First, check if scripts are executing at all
                let diagnosticScript = """
                (function() {
                    console.log('🔍 Diagnostic: Checking script execution...');
                    console.log('🔍 typeof window:', typeof window);
                    console.log('🔍 typeof console:', typeof console);
                    console.log('🔍 typeof React:', typeof React);
                    console.log('🔍 typeof window.React:', typeof window.React);
                    console.log('🔍 typeof ReactDOM:', typeof ReactDOM);
                    console.log('🔍 typeof window.ReactDOM:', typeof window.ReactDOM);
                    console.log('🔍 typeof Babel:', typeof Babel);
                    console.log('🔍 typeof window.Babel:', typeof window.Babel);
                    return {
                        windowExists: typeof window !== 'undefined',
                        consoleExists: typeof console !== 'undefined',
                        reactExists: typeof React !== 'undefined' || typeof window.React !== 'undefined',
                        reactDOMExists: typeof ReactDOM !== 'undefined' || typeof window.ReactDOM !== 'undefined',
                        babelExists: typeof Babel !== 'undefined' || typeof window.Babel !== 'undefined'
                    };
                })();
                """
                
                webView.evaluateJavaScript(diagnosticScript) { [weak self] result, error in
                    guard let self = self else { return }
                    if let error = error {
                        print("❌ Diagnostic script failed: \(error.localizedDescription)")
                    } else if let diagnostic = result as? [String: Any] {
                        print("📊 Diagnostic results:")
                        print("   Window: \(diagnostic["windowExists"] as? Bool ?? false ? "✅" : "❌")")
                        print("   Console: \(diagnostic["consoleExists"] as? Bool ?? false ? "✅" : "❌")")
                        print("   React: \(diagnostic["reactExists"] as? Bool ?? false ? "✅" : "❌")")
                        print("   ReactDOM: \(diagnostic["reactDOMExists"] as? Bool ?? false ? "✅" : "❌")")
                        print("   Babel: \(diagnostic["babelExists"] as? Bool ?? false ? "✅" : "❌")")
                        
                        let reactExists = diagnostic["reactExists"] as? Bool ?? false
                        let reactDOMExists = diagnostic["reactDOMExists"] as? Bool ?? false
                        
                        if !reactExists || !reactDOMExists {
                            var missing: [String] = []
                            if !reactExists { missing.append("React") }
                            if !reactDOMExists { missing.append("ReactDOM") }
                            let errorMsg = "React libraries failed to load: \(missing.joined(separator: ", ")). Check internet connection if using CDN."
                            DispatchQueue.main.async {
                                self.errorMessage?.wrappedValue = errorMsg
                            }
                        } else {
                            // Clear error if everything loaded
                            DispatchQueue.main.async {
                                self.errorMessage?.wrappedValue = nil
                            }
                        }
                    }
                }
            }
        }
        
        private func injectReactFromBundle(react: String, reactDOM: String, needsBabel: Bool) {
            guard let webView = webView else { return }
            
            // Inject React libraries via evaluateJavaScript after page load
                print("🔍 Injecting React libraries via evaluateJavaScript...")
                print("🔍 React content length: \(react.count) chars")
                print("🔍 ReactDOM content length: \(reactDOM.count) chars")
                
                // First, test if JavaScript execution and console are working
                let testScript = """
                (function() {
                    try {
                        console.log('🔍 Test: JavaScript execution working');
                        return {
                            success: true,
                            windowExists: typeof window !== 'undefined',
                            consoleExists: typeof console !== 'undefined',
                            testMessage: 'JavaScript execution test successful'
                        };
                    } catch (e) {
                        return {
                            success: false,
                            error: e.message
                        };
                    }
                })();
                """
                
                webView.evaluateJavaScript(testScript) { result, error in
                    if let error = error {
                        print("❌ JavaScript test failed: \(error.localizedDescription)")
                    } else if let testResult = result as? [String: Any] {
                        print("✅ JavaScript test passed: \(testResult)")
                    }
                }
                
                // Small delay to ensure test completes
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    guard let self = self else { return }
                    let babelContent = self.babelLibraryContent
                    
                    let injectionScript = """
                (function() {
                    var status = {
                        reactLoaded: false,
                        reactDOMLoaded: false,
                        babelLoaded: false,
                        error: null,
                        consoleLogs: []
                    };
                    
                    // Capture console logs
                    var originalLog = console.log;
                    var originalError = console.error;
                    console.log = function(...args) {
                        status.consoleLogs.push('LOG: ' + args.join(' '));
                        originalLog.apply(console, args);
                    };
                    console.error = function(...args) {
                        status.consoleLogs.push('ERROR: ' + args.join(' '));
                        originalError.apply(console, args);
                    };
                    
                    try {
                        // Ensure global and window are available
                        if (typeof global === 'undefined') {
                            window.global = window;
                        }
                        
                        console.log('🔍 Injecting React libraries from local bundle...');
                        console.log('🔍 Environment check - typeof window:', typeof window, ', typeof global:', typeof global);
                        console.log('🔍 typeof module:', typeof module, ', typeof exports:', typeof exports);
                        
                        // Execute React UMD bundle in a way that forces window exposure
                        try {
                            // Don't set up module/exports - let UMD use window/global path
                            (function() {
                                \(react)
                            })();
                            
                            // Check multiple possible exposure points
                            var reactFound = false;
                            if (typeof React !== 'undefined') {
                                window.React = React;
                                reactFound = true;
                                console.log('✅ React found in global scope');
                            }
                            if (typeof window.React !== 'undefined') {
                                reactFound = true;
                                console.log('✅ React found on window');
                            }
                            if (window.React) {
                                reactFound = true;
                                console.log('✅ React accessible via window.React');
                            }
                            
                            if (reactFound) {
                                status.reactLoaded = true;
                                console.log('✅ React loaded successfully');
                            } else {
                                console.error('❌ React UMD bundle executed but React not found anywhere');
                                console.error('🔍 Checking window keys:', Object.keys(window).filter(k => k.toLowerCase().includes('react')));
                            }
                        } catch (e) {
                            status.error = 'React execution error: ' + e.message;
                            console.error('❌ Error executing React:', e.message);
                            if (e.stack) {
                                console.error('Stack:', e.stack);
                            }
                        }
                        
                        // Execute ReactDOM UMD bundle
                        try {
                            (function() {
                                \(reactDOM)
                            })();
                            
                            // Check multiple possible exposure points
                            var reactDOMFound = false;
                            if (typeof ReactDOM !== 'undefined') {
                                window.ReactDOM = ReactDOM;
                                reactDOMFound = true;
                                console.log('✅ ReactDOM found in global scope');
                            }
                            if (typeof window.ReactDOM !== 'undefined') {
                                reactDOMFound = true;
                                console.log('✅ ReactDOM found on window');
                            }
                            if (window.ReactDOM) {
                                reactDOMFound = true;
                                console.log('✅ ReactDOM accessible via window.ReactDOM');
                            }
                            
                            if (reactDOMFound) {
                                status.reactDOMLoaded = true;
                                console.log('✅ ReactDOM loaded successfully');
                            } else {
                                console.error('❌ ReactDOM UMD bundle executed but ReactDOM not found anywhere');
                                console.error('🔍 Checking window keys:', Object.keys(window).filter(k => k.toLowerCase().includes('react')));
                            }
                        } catch (e) {
                            status.error = (status.error || '') + ' ReactDOM execution error: ' + e.message;
                            console.error('❌ Error executing ReactDOM:', e.message);
                            if (e.stack) {
                                console.error('Stack:', e.stack);
                            }
                        }
                        
                        // Execute Babel UMD bundle if available
                        \(babelContent != nil ? """
                        try {
                            (function() {
                                \(babelContent!)
                            })();
                            
                            // Check multiple possible exposure points
                            var babelFound = false;
                            if (typeof Babel !== 'undefined') {
                                window.Babel = Babel;
                                babelFound = true;
                                console.log('✅ Babel found in global scope');
                            }
                            if (typeof babel !== 'undefined') {
                                window.Babel = window.Babel || babel;
                                babelFound = true;
                                console.log('✅ babel (lowercase) found');
                            }
                            if (typeof window.Babel !== 'undefined') {
                                babelFound = true;
                                console.log('✅ Babel found on window');
                            }
                            if (window.Babel) {
                                babelFound = true;
                                console.log('✅ Babel accessible via window.Babel');
                            }
                            
                            if (babelFound) {
                                status.babelLoaded = true;
                                console.log('✅ Babel loaded successfully');
                                
                                // CRITICAL: Activate Babel to transform all <script type="text/babel"> tags
                                try {
                                    if (typeof window.Babel.transformScriptTags === 'function') {
                                        window.Babel.transformScriptTags();
                                        console.log('✅ Babel transformScriptTags() executed - JSX processing started');
                                    } else {
                                        console.error('❌ Babel.transformScriptTags not found');
                                    }
                                } catch (transformError) {
                                    console.error('❌ Babel transform error:', transformError.message);
                                }
                            } else {
                                console.error('❌ Babel UMD bundle executed but Babel not found anywhere');
                            }
                        } catch (e) {
                            status.error = (status.error || '') + ' Babel execution error: ' + e.message;
                            console.error('❌ Error executing Babel:', e.message);
                            if (e.stack) {
                                console.error('Stack:', e.stack);
                            }
                        }
                        """ : "console.log('ℹ️ Babel not needed (no JSX detected)');")
                        
                        // Final verification
                        var allLoaded = status.reactLoaded && status.reactDOMLoaded;
                        if (allLoaded) {
                            console.log('✅ All React libraries successfully injected');
                            window.dispatchEvent(new Event('react-libraries-loaded'));
                        } else {
                            console.error('❌ Some React libraries failed to load');
                        }
                    } catch (e) {
                        status.error = 'Injection error: ' + e.message;
                        console.error('❌ Error injecting React libraries:', e.message);
                        if (e.stack) {
                            console.error('Stack:', e.stack);
                        }
                    }
                    
                    // Restore console
                    console.log = originalLog;
                    console.error = originalError;
                    
                    return status;
                })();
                """
                
                    webView.evaluateJavaScript(injectionScript) { [weak self] result, error in
                        guard let self = self else { return }
                        
                      
                      
                        if let error = error {
                            print("❌ Error injecting React libraries: \(error.localizedDescription)")
                            if let nsError = error as NSError? {
                                print("   Error domain: \(nsError.domain), code: \(nsError.code)")
                                if !nsError.userInfo.isEmpty {
                                    print("   User info: \(nsError.userInfo)")
                                }
                            }
                            DispatchQueue.main.async {
                                self.errorMessage?.wrappedValue = "Failed to inject React libraries: \(error.localizedDescription)"
                            }
                        } else if let statusDict = result as? [String: Any] {
                            let reactLoaded = statusDict["reactLoaded"] as? Bool ?? false
                            let reactDOMLoaded = statusDict["reactDOMLoaded"] as? Bool ?? false
                            let babelLoaded = statusDict["babelLoaded"] as? Bool ?? false
                            let errorMsg = statusDict["error"] as? String
                            let consoleLogs = statusDict["consoleLogs"] as? [String] ?? []
                            
                            print("📊 Injection status:")
                            print("   React: \(reactLoaded ? "✅" : "❌")")
                            print("   ReactDOM: \(reactDOMLoaded ? "✅" : "❌")")
                            print("   Babel: \(babelLoaded ? "✅" : "❌")")
                            if let error = errorMsg {
                                print("   Error: \(error)")
                            }
                            if !consoleLogs.isEmpty {
                                print("   Console logs (\(consoleLogs.count) entries):")
                                for log in consoleLogs.prefix(25) {  // Increased from 10 to 25 to see Babel transform logs
                                    print("     \(log)")
                                }
                            }
                            
                            if !reactLoaded || !reactDOMLoaded {
                                DispatchQueue.main.async {
                                    var missing: [String] = []
                                    if !reactLoaded { missing.append("React") }
                                    if !reactDOMLoaded { missing.append("ReactDOM") }
                                    self.errorMessage?.wrappedValue = "React libraries failed to load: \(missing.joined(separator: ", "))"
                                }
                            } else {
                                print("✅ React libraries injection completed successfully")
                            }
                        } else {
                            print("⚠️ Injection completed but no status returned")
                        }
                    }
                }
            }
        
        // iOS 14+ method - this takes precedence
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
            // Enable JavaScript with the new API
            preferences.allowsContentJavaScript = true
            decisionHandler(.allow, preferences)
        }
        
        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            // Enable JavaScript for URL-based navigation
            let preferences = WKWebpagePreferences()
            preferences.allowsContentJavaScript = true
            webView.configuration.defaultWebpagePreferences = preferences
            decisionHandler(.allow)
        }
        
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let errorMsg = "Failed to load page: \(error.localizedDescription)"
            print("Navigation error: \(errorMsg)")
            if let nsError = error as NSError? {
                print("Error domain: \(nsError.domain), code: \(nsError.code)")
            }
            ConsoleLogManager.shared.addNativeLog("Preview WKNavigation didFail: \(errorMsg)", level: .error)
            DispatchQueue.main.async {
                self.errorMessage?.wrappedValue = errorMsg
            }
        }
        
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            var errorMsg = "Failed to load page: \(error.localizedDescription)"
            print("Provisional navigation error: \(errorMsg)")
            if let nsError = error as NSError? {
                print("Error domain: \(nsError.domain), code: \(nsError.code)")
                // Common issue: network errors
                if nsError.domain == NSURLErrorDomain {
                    errorMsg = "Network error: Check your internet connection"
                    print("Network error - check internet connection and NSAppTransportSecurity settings")
                }
            }
            ConsoleLogManager.shared.addNativeLog("Preview WKNavigation provisional fail: \(errorMsg)", level: .error)
            DispatchQueue.main.async {
                self.errorMessage?.wrappedValue = errorMsg
            }
        }
        
        // WKUIDelegate - handle alerts and confirms
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            completionHandler()
        }
        
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            completionHandler(true)
        }
        
        @objc private func handleTextExtractionRequest(_ notification: Notification) {
            guard let userInfo = notification.userInfo,
                  let includeSelection = userInfo["includeSelection"] as? Bool else {
                return
            }
            
            extractText(includeSelection: includeSelection) { text in
                DispatchQueue.main.async {
                    NotificationCenter.default.post(
                        name: NSNotification.Name("TextExtractedForTTS"),
                        object: nil,
                        userInfo: ["text": text ?? ""]
                    )
                }
            }
        }
        
        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }

}

// MARK: - CDN Cache Manager (Inline for offline support)

/// Manages persistent caching of CDN resources for offline support
class CDNCacheManager {
    static let shared = CDNCacheManager()
    
    private let cacheDirectory: URL
    private let metadataURL: URL
    private var memoryCache: [String: String] = [:]
    private var metadata: [String: CacheEntry] = [:]
    
    /// Known CDN resources that we want to cache
    /// Built-in library catalog (25 libraries). Users can prefetch individually or in bulk for offline use.
    static let knownCDNResources: [CDNResource] = [
        // Core React
        CDNResource(name: "React", url: "https://unpkg.com/react@18/umd/react.production.min.js", category: "React"),
        CDNResource(name: "ReactDOM", url: "https://unpkg.com/react-dom@18/umd/react-dom.production.min.js", category: "React"),
        CDNResource(name: "Babel", url: "https://unpkg.com/@babel/standalone/babel.min.js", category: "React"),
        // React Ecosystem
        CDNResource(name: "React Router", url: "https://esm.sh/react-router-dom@6", category: "React"),
        CDNResource(name: "React Hook Form", url: "https://esm.sh/react-hook-form@7", category: "React"),
        CDNResource(name: "Framer Motion", url: "https://esm.sh/framer-motion@10", category: "React"),
        CDNResource(name: "Lucide React", url: "https://esm.sh/lucide-react@latest", category: "React"),
        CDNResource(name: "Zustand", url: "https://esm.sh/zustand@4", category: "React"),
        // CSS & Styling
        CDNResource(name: "Tailwind CSS", url: "https://cdn.tailwindcss.com", category: "Styling"),
        CDNResource(name: "Animate.css", url: "https://cdn.jsdelivr.net/npm/animate.css@4/animate.min.css", category: "Styling"),
        // Utilities
        CDNResource(name: "Axios", url: "https://cdn.jsdelivr.net/npm/axios/dist/axios.min.js", category: "Utilities"),
        CDNResource(name: "date-fns", url: "https://esm.sh/date-fns@2", category: "Utilities"),
        CDNResource(name: "Lodash", url: "https://cdn.jsdelivr.net/npm/lodash@4/lodash.min.js", category: "Utilities"),
        CDNResource(name: "UUID", url: "https://cdn.jsdelivr.net/npm/uuid@9/dist/umd/uuid.min.js", category: "Utilities"),
        // Data Visualization
        CDNResource(name: "Chart.js", url: "https://cdn.jsdelivr.net/npm/chart.js@4/dist/chart.umd.min.js", category: "Visualization"),
        CDNResource(name: "D3.js", url: "https://cdn.jsdelivr.net/npm/d3@7/dist/d3.min.js", category: "Visualization"),
        CDNResource(name: "Mermaid", url: "https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.min.js", category: "Visualization"),
        // Markdown & Code
        CDNResource(name: "Marked", url: "https://cdn.jsdelivr.net/npm/marked@12/marked.min.js", category: "Code"),
        CDNResource(name: "highlight.js", url: "https://cdn.jsdelivr.net/gh/nicehash/highlight.js@11/build/highlight.min.js", category: "Code"),
        CDNResource(name: "highlight.js CSS", url: "https://cdn.jsdelivr.net/npm/highlight.js@11/styles/github-dark.min.css", category: "Code"),
        // 3D & Canvas
        CDNResource(name: "Three.js", url: "https://cdn.jsdelivr.net/npm/three@0.164/build/three.module.min.js", category: "3D & Canvas"),
        CDNResource(name: "p5.js", url: "https://cdn.jsdelivr.net/npm/p5@1/lib/p5.min.js", category: "3D & Canvas"),
        // Python
        CDNResource(name: "Pyodide", url: "https://cdn.jsdelivr.net/pyodide/v0.24.1/full/pyodide.js", category: "Python"),
        // Fonts
        CDNResource(name: "Google Fonts (Space Grotesk + JetBrains Mono)", url: "https://fonts.googleapis.com/css2?family=Space+Grotesk:wght@400;500;600;700;800&family=JetBrains+Mono:wght@400;500;600&display=swap", category: "Fonts"),
        CDNResource(name: "Google Fonts (Inter)", url: "https://fonts.googleapis.com/css2?family=Inter:wght@300;400;500;600;700&display=swap", category: "Fonts"),
    ]

    /// Unique category names in catalog order.
    static var resourceCategories: [String] {
        var seen = Set<String>()
        return knownCDNResources.compactMap { r in
            seen.insert(r.category).inserted ? r.category : nil
        }
    }
    
    private init() {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        cacheDirectory = documentsPath.appendingPathComponent("CDNCache", isDirectory: true)
        metadataURL = cacheDirectory.appendingPathComponent("cache_metadata.json")
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        loadMetadata()
    }
    
    func isCached(_ url: String) -> Bool {
        return metadata[url] != nil
    }
    
    func getCachedContent(_ url: String) -> String? {
        if let content = memoryCache[url] { return content }
        guard let entry = metadata[url] else { return nil }
        let fileURL = cacheDirectory.appendingPathComponent(entry.filename)
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
            metadata.removeValue(forKey: url)
            saveMetadata()
            return nil
        }
        memoryCache[url] = content
        return content
    }
    
    func cacheContent(_ content: String, for url: String, name: String? = nil) {
        let filename = "cdn_\(abs(url.hashValue)).js"
        let fileURL = cacheDirectory.appendingPathComponent(filename)
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            metadata[url] = CacheEntry(url: url, filename: filename, name: name ?? url, cachedAt: Date(), size: content.count)
            saveMetadata()
            memoryCache[url] = content
            print("✅ CDN Cache: Saved \(name ?? url)")
        } catch {
            print("❌ CDN Cache: Failed to save \(url): \(error)")
        }
    }
    
    func fetchAndCache(_ url: String, name: String? = nil, completion: @escaping (String?) -> Void) {
        if let cached = getCachedContent(url) {
            print("📦 CDN Cache: Using cached \(name ?? url)")
            completion(cached)
            return
        }
        guard let requestURL = URL(string: url) else { completion(nil); return }
        var request = URLRequest(url: requestURL)
        request.timeoutInterval = 30
        
        // Special handling for Google Fonts CSS
        if url.contains("fonts.googleapis.com") {
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        }
        
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self, let data = data, error == nil else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            
            // Handle Google Fonts CSS specially
            if url.contains("fonts.googleapis.com") {
                guard let content = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.cacheContent(content, for: url, name: name)
                
                // Cache the font files referenced in the CSS
                let fontManager = FontCacheManager.shared
                fontManager.cacheFontsFromCSS(content) { success, failed in
                    print("📦 Font Cache: Cached \(success) fonts, \(failed) failed")
                }
                
            DispatchQueue.main.async { completion(content) }
            } else {
                // Regular text content (JavaScript, CSS, etc.)
                guard let content = String(data: data, encoding: .utf8) else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                self.cacheContent(content, for: url, name: name)
                DispatchQueue.main.async { completion(content) }
            }
        }.resume()
    }
    
    func prefetchAllResources(progress: ((String, Int, Int) -> Void)? = nil, completion: @escaping (Int, Int) -> Void) {
        let resources = Self.knownCDNResources.filter { !isCached($0.url) }
        guard !resources.isEmpty else { completion(Self.knownCDNResources.count, 0); return }
        var successCount = 0, failCount = 0
        let group = DispatchGroup()
        for (index, resource) in resources.enumerated() {
            group.enter()
            DispatchQueue.main.async { progress?(resource.name, index + 1, resources.count) }
            fetchAndCache(resource.url, name: resource.name) { content in
                if content != nil { successCount += 1 } else { failCount += 1 }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion(Self.knownCDNResources.count - resources.count + successCount, failCount)
        }
    }
    
    /// Size in bytes of a cached resource, or nil if not cached.
    func cachedSize(for url: String) -> Int? {
        metadata[url]?.size
    }

    /// Remove a single cached resource by its URL.
    func removeFromCache(_ url: String) {
        guard let entry = metadata[url] else { return }
        try? FileManager.default.removeItem(at: cacheDirectory.appendingPathComponent(entry.filename))
        metadata.removeValue(forKey: url)
        memoryCache.removeValue(forKey: url)
        saveMetadata()
    }

    func clearCache() {
        for entry in metadata.values {
            try? FileManager.default.removeItem(at: cacheDirectory.appendingPathComponent(entry.filename))
        }
        metadata.removeAll()
        memoryCache.removeAll()
        saveMetadata()
    }
    
    func getCacheStats() -> CacheStats {
        let totalSize = metadata.values.reduce(0) { $0 + $1.size }
        return CacheStats(
            totalResources: metadata.count,
            totalSize: totalSize,
            oldestCache: metadata.values.map { $0.cachedAt }.min(),
            knownResourcesCached: Self.knownCDNResources.filter { isCached($0.url) }.count,
            totalKnownResources: Self.knownCDNResources.count
        )
    }
    
    private func loadMetadata() {
        guard let data = try? Data(contentsOf: metadataURL),
              let loaded = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else { return }
        metadata = loaded
    }
    
    private func saveMetadata() {
        guard let data = try? JSONEncoder().encode(metadata) else { return }
        try? data.write(to: metadataURL)
    }
}

struct CDNResource: Identifiable {
    let id = UUID()
    let name: String
    let url: String
    var category: String = "Other"
}

struct CacheEntry: Codable {
    let url: String
    let filename: String
    let name: String
    let cachedAt: Date
    let size: Int
}

struct CacheStats {
    let totalResources: Int
    let totalSize: Int
    let oldestCache: Date?
    let knownResourcesCached: Int
    let totalKnownResources: Int
    
    var formattedSize: String {
        if totalSize < 1024 { return "\(totalSize) B" }
        else if totalSize < 1024 * 1024 { return String(format: "%.1f KB", Double(totalSize) / 1024) }
        else { return String(format: "%.1f MB", Double(totalSize) / (1024 * 1024)) }
    }
    
    var cachePercentage: Int {
        guard totalKnownResources > 0 else { return 0 }
        return Int((Double(knownResourcesCached) / Double(totalKnownResources)) * 100)
    }
}
