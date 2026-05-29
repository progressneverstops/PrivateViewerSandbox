//
//  BrowserView.swift
//  Private Viewer
//
//  A full-screen browser view for viewing web content
//

import SwiftUI
import WebKit

struct BrowserView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var fileManager: HTMLFileManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = BrowserViewModel()

    var body: some View {
        VStack {
            // Browser toolbar
            HStack {
                Button(action: {
                    browserManager.goBack()
                }) {
                    Image(systemName: "arrow.left.circle")
                }
                .disabled(!browserManager.canGoBack)

                Button(action: {
                    browserManager.goForward()
                }) {
                    Image(systemName: "arrow.right.circle")
                }
                .disabled(!browserManager.canGoForward)

                Button(action: {
                    browserManager.reloadOrStop()
                }) {
                    Image(systemName: "arrow.clockwise.circle")
                }

                TextField("URL", text: $browserManager.urlString)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .onSubmit {
                        browserManager.navigate(to: browserManager.urlString)
                    }

                Button(action: {
                    dismiss()
                }) {
                    Image(systemName: "xmark.circle")
                }

                Spacer()
            }
            .padding()
            .background(Color.gray.opacity(0.1))

            // Web view
            WKWebViewWrapper()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .onAppear {
            viewModel.startObserving()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
    }
}

class BrowserViewModel: ObservableObject {
    private var notificationCenter: NotificationCenter = .default
    private var observers: [Any] = []
    
    func startObserving() {
        // Add observers for browser events if needed
    }
    
    func stopObserving() {
        observers.forEach { observer in
            notificationCenter.removeObserver(observer)
        }
        observers.removeAll()
    }
}

struct WKWebViewWrapper: UIViewRepresentable {
    @EnvironmentObject var browserManager: BrowserManager

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        browserManager.webView = webView
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if let url = browserManager.consumePendingNavigationURL() {
            webView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(browserManager: browserManager)
    }

    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let browserManager: BrowserManager

        init(browserManager: BrowserManager) {
            self.browserManager = browserManager
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            browserManager.refreshNavigationState(from: webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            browserManager.refreshNavigationState(from: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            browserManager.handleConnectionError(error)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}