//
//  PythonManager.swift
//  Private Viewer
//
//  Python execution support using Pyodide (Python compiled to WebAssembly)
//  Runs Python code in WKWebView via JavaScript bridge
//

import Foundation
import SwiftUI
import WebKit

class PythonManager: ObservableObject {
    static let shared = PythonManager()
    
    @Published var isPythonReady = false
    @Published var isLoading = false
    @Published var lastError: String? = nil
    
    private let pyodideURL = "https://cdn.jsdelivr.net/pyodide/v0.24.1/full/pyodide.js"
    private var pyodideLoaded = false
    
    private init() {}
    
    /// Initialize Pyodide in the web view
    func initializePyodide(in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        guard !pyodideLoaded else {
            completion(true)
            return
        }
        
        isLoading = true
        lastError = nil
        
        let initScript = """
        (async function() {
            if (window.pyodide) {
                window._pythonReady = true;
                return 'Pyodide already loaded';
            }
            
            try {
                console.log('🐍 Loading Pyodide...');
                importScripts('\(pyodideURL)');
                
                window.pyodide = await loadPyodide({
                    indexURL: 'https://cdn.jsdelivr.net/pyodide/v0.24.1/full/'
                });
                
                console.log('✅ Pyodide loaded successfully');
                window._pythonReady = true;
                return 'Pyodide initialized';
            } catch (error) {
                console.error('❌ Failed to load Pyodide:', error);
                window._pythonError = error.message;
                return 'Failed: ' + error.message;
            }
        })();
        """
        
        webView.evaluateJavaScript(initScript) { result, error in
            DispatchQueue.main.async {
                self.isLoading = false
                if let error = error {
                    self.lastError = "Failed to initialize Pyodide: \(error.localizedDescription)"
                    self.isPythonReady = false
                    completion(false)
                } else {
                    // Check if Python is ready
                    self.checkPythonReady(in: webView) { ready in
                        self.isPythonReady = ready
                        self.pyodideLoaded = ready
                        completion(ready)
                    }
                }
            }
        }
    }
    
    /// Check if Python/Pyodide is ready
    private func checkPythonReady(in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        let checkScript = """
        (function() {
            return window._pythonReady === true && window.pyodide !== undefined;
        })();
        """
        
        webView.evaluateJavaScript(checkScript) { result, error in
            if let ready = result as? Bool {
                completion(ready)
            } else {
                completion(false)
            }
        }
    }
    
    /// Execute Python code
    func executePython(_ code: String, in webView: WKWebView, completion: @escaping (Result<String, Error>) -> Void) {
        guard pyodideLoaded else {
            // Try to initialize first
            initializePyodide(in: webView) { ready in
                if ready {
                    self.executePython(code, in: webView, completion: completion)
                } else {
                    completion(.failure(NSError(domain: "PythonManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Python not initialized"])))
                }
            }
            return
        }
        
        let escapedCode = code.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
        
        let executeScript = """
        (async function() {
            try {
                if (!window.pyodide) {
                    return { success: false, error: 'Pyodide not loaded' };
                }
                
                const result = await window.pyodide.runPython(`\(escapedCode)`);
                
                // Convert Python result to string
                let output = '';
                if (result !== undefined && result !== null) {
                    if (typeof result === 'string') {
                        output = result;
                    } else if (typeof result === 'object') {
                        output = JSON.stringify(result);
                    } else {
                        output = String(result);
                    }
                }
                
                return { success: true, result: output };
            } catch (error) {
                return { success: false, error: error.message || String(error) };
            }
        })();
        """
        
        webView.evaluateJavaScript(executeScript) { result, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(error))
                    return
                }
                
                // Parse the result
                if let resultDict = result as? [String: Any] {
                    if let success = resultDict["success"] as? Bool, success {
                        if let output = resultDict["result"] as? String {
                            completion(.success(output))
                        } else {
                            completion(.success(""))
                        }
                    } else if let errorMsg = resultDict["error"] as? String {
                        completion(.failure(NSError(domain: "PythonManager", code: -1, userInfo: [NSLocalizedDescriptionKey: errorMsg])))
                    } else {
                        completion(.failure(NSError(domain: "PythonManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unknown error"])))
                    }
                } else {
                    completion(.failure(NSError(domain: "PythonManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response format"])))
                }
            }
        }
    }
    
    /// Install a Python package using micropip
    func installPackage(_ packageName: String, in webView: WKWebView, completion: @escaping (Result<Void, Error>) -> Void) {
        let installCode = """
        import micropip
        await micropip.install('\(packageName)')
        """
        
        executePython(installCode, in: webView) { result in
            switch result {
            case .success:
                completion(.success(()))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
}

// MARK: - Python Execution View

struct PythonExecutionView: View {
    let file: HTMLFile
    @StateObject private var fileManager = HTMLFileManager.shared
    @State private var pythonCode: String = ""
    @State private var output: String = ""
    @State private var isExecuting = false
    @State private var pyodideReady = false
    @State private var executeTrigger = UUID()
    
    var body: some View {
        VStack(spacing: 0) {
            // Editor
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Python Editor")
                        .font(.headline)
                    Spacer()
                    if pyodideReady {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("Ready")
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    } else {
                        HStack(spacing: 4) {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("Loading Pyodide...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding()
                .background(Color(uiColor: .systemGray6))
                
                TextEditor(text: $pythonCode)
                    .font(.system(.body, design: .monospaced))
                    .padding(8)
                    .onChange(of: pythonCode) { _ in
                        // Auto-save on change
                        fileManager.updateFileContent(file: file, content: pythonCode)
                    }
            }
            .frame(height: 300)
            
            Divider()
            
            // Output
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Output")
                        .font(.headline)
                    Spacer()
                    Button(action: runPython) {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                            Text("Run")
                        }
                        .font(.caption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(pyodideReady ? Color.accentColor : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(6)
                    }
                    .disabled(isExecuting || !pyodideReady)
                }
                .padding()
                .background(Color(uiColor: .systemGray6))
                
                ScrollView {
                    Text(output.isEmpty ? "No output yet. Click Run to execute Python code." : output)
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // Hidden WebView for Python execution
            PythonWebView(
                pythonCode: pythonCode,
                output: $output,
                isExecuting: $isExecuting,
                executeTrigger: executeTrigger,
                onReady: { ready in
                    pyodideReady = ready
                }
            )
            .frame(width: 0, height: 0)
            .opacity(0)
        }
        .onAppear {
            loadPythonFile()
        }
    }
    
    private func loadPythonFile() {
        guard let content = file.content else {
            pythonCode = ""
            return
        }
        pythonCode = content
    }
    
    private func runPython() {
        guard !pythonCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        executeTrigger = UUID() // Trigger execution
    }
}

// MARK: - Python WebView Wrapper

struct PythonWebView: UIViewRepresentable {
    let pythonCode: String
    @Binding var output: String
    @Binding var isExecuting: Bool
    let executeTrigger: UUID
    let onReady: (Bool) -> Void
    
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences = preferences
        
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        
        // Load Pyodide HTML page
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <script src="https://cdn.jsdelivr.net/pyodide/v0.24.1/full/pyodide.js"></script>
        </head>
        <body>
            <script>
                let pyodide;
                (async function() {
                    pyodide = await loadPyodide({
                        indexURL: 'https://cdn.jsdelivr.net/pyodide/v0.24.1/full/'
                    });
                    window.pyodideReady = true;
                    console.log('✅ Pyodide loaded');
                })();
            </script>
        </body>
        </html>
        """
        
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }
    
    func updateUIView(_ webView: WKWebView, context: Context) {
        _ = context.coordinator.lastPythonCode != pythonCode
        let triggerChanged = context.coordinator.lastTrigger != executeTrigger
        
        context.coordinator.lastPythonCode = pythonCode
        context.coordinator.lastTrigger = executeTrigger
        context.coordinator.output = $output
        context.coordinator.isExecuting = $isExecuting
        context.coordinator.onReady = onReady
        
        // Execute if trigger changed and Pyodide is ready
        if triggerChanged && context.coordinator.pyodideReady {
            context.coordinator.executePythonIfNeeded()
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    class Coordinator: NSObject, WKNavigationDelegate {
        var webView: WKWebView?
        var lastPythonCode: String = ""
        var lastTrigger: UUID = UUID()
        var output: Binding<String>?
        var isExecuting: Binding<Bool>?
        var pyodideReady = false
        var onReady: ((Bool) -> Void)?
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Check if Pyodide is ready
            checkPyodideReady()
        }
        
        private func checkPyodideReady() {
            webView?.evaluateJavaScript("window.pyodideReady === true") { [weak self] result, _ in
                if let ready = result as? Bool, ready {
                    self?.pyodideReady = true
                    self?.onReady?(true)
                } else {
                    // Retry after a delay
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self?.checkPyodideReady()
                    }
                }
            }
        }
        
        func executePythonIfNeeded() {
            guard pyodideReady, !lastPythonCode.isEmpty else { return }
            
            let escapedCode = lastPythonCode.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "$", with: "\\$")
            
            let script = """
            (async function() {
                try {
                    const result = await pyodide.runPython(`\(escapedCode)`);
                    let output = '';
                    if (result !== undefined && result !== null) {
                        output = String(result);
                    }
                    return { success: true, output: output };
                } catch (error) {
                    return { success: false, error: error.message || String(error) };
                }
            })();
            """
            
            isExecuting?.wrappedValue = true
            webView?.evaluateJavaScript(script) { [weak self] result, error in
                DispatchQueue.main.async {
                    self?.isExecuting?.wrappedValue = false
                    if let error = error {
                        self?.output?.wrappedValue = "Error: \(error.localizedDescription)"
                    } else if let resultDict = result as? [String: Any] {
                        if let success = resultDict["success"] as? Bool, success {
                            self?.output?.wrappedValue = resultDict["output"] as? String ?? ""
                        } else if let errorMsg = resultDict["error"] as? String {
                            self?.output?.wrappedValue = "Python Error: \(errorMsg)"
                        }
                    }
                }
            }
        }
    }
}

