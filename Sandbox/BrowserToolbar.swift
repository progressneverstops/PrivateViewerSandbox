//
//  BrowserToolbar.swift
//  Private Viewer
//

import SwiftUI

struct BrowserToolbar: View {
    @ObservedObject var browserManager: BrowserManager
    @State private var showingCORSHelp = false
    @State private var showingFavorites = false
    @State private var isURLFieldExpanded = false

    @FocusState private var isAddressFocused: Bool
    @State private var draftURL: String = ""

    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(browserManager.tabs) { tab in
                            let isActive = browserManager.activeTabId == tab.id
                            HStack(spacing: 4) {
                                Button(action: { browserManager.switchToTab(id: tab.id) }) {
                                    Text(tab.displayTitle)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .padding(.leading, 8)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: 120, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                .foregroundColor(isActive ? .primary : .secondary)
                                
                                if browserManager.tabs.count > 1 {
                                    Button(action: { browserManager.closeTab(id: tab.id) }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.trailing, 4)
                                }
                            }
                            .background(isActive ? Color(uiColor: .systemGray4) : Color(uiColor: .systemGray5))
                            .cornerRadius(8)
                            .id(tab.id)
                        }
                        Button(action: { browserManager.addTab() }) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundColor(.blue)
                        }
                        .padding(.leading, 2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(Color(uiColor: .systemGray6))
                .onChange(of: browserManager.activeTabId) { id in
                    guard let id = id else { return }
                    DispatchQueue.main.async {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
            
            VStack(spacing: 8) {
            HStack(spacing: 10) {
                // Back, Forward, Refresh: hidden when URL field is expanded so the field can use horizontal space
                if !isURLFieldExpanded {
                    Button(action: { browserManager.goBack() }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 32, height: 32)
                    }
                    .disabled(!browserManager.canGoBack)

                    Button(action: { browserManager.goForward() }) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 32, height: 32)
                    }
                    .disabled(!browserManager.canGoForward)

                    Button(action: { browserManager.reloadOrStop() }) {
                        Image(systemName: browserManager.isLoading ? "xmark" : "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 32, height: 32)
                    }
                }

                Button(action: { browserManager.loadHome() }) {
                    Image(systemName: "house")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                }

                // URL area: compact when collapsed, expands horizontally when expanded (reuses space from hidden nav buttons)
                if isURLFieldExpanded {
                    HStack(spacing: 8) {
                        TextField("Enter URL or port", text: $draftURL)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .autocorrectionDisabled(true)
                            .focused($isAddressFocused)
                            .font(.system(size: 16, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color(uiColor: .secondarySystemBackground))
                            .cornerRadius(8)
                            .onSubmit {
                                browserManager.navigate(to: draftURL)
                                isURLFieldExpanded = false
                                isAddressFocused = false
                            }
                        Button("Done") {
                            isURLFieldExpanded = false
                            isAddressFocused = false
                            browserManager.navigate(to: draftURL)
                        }
                        .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(uiColor: .systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    HStack(spacing: 6) {
                        Group {
                            if browserManager.isLocalhost {
                                Image(systemName: "circle.fill")
                                    .foregroundColor(.green)
                                    .font(.system(size: 8))
                            } else {
                                Image(systemName: "globe")
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            isURLFieldExpanded = true
                            isAddressFocused = true
                        }

                        TextField("Enter URL or port", text: $draftURL)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .autocorrectionDisabled(true)
                            .focused($isAddressFocused)
                            .onSubmit {
                                browserManager.navigate(to: draftURL)
                                isAddressFocused = false
                            }

                        if !draftURL.isEmpty {
                            Button(action: { draftURL = "" }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(uiColor: .systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button(action: {
                    browserManager.toggleFavorite(currentTitle: browserManager.pageTitle, currentURL: browserManager.urlString)
                }) {
                    Image(systemName: browserManager.isFavorite(urlString: browserManager.urlString) ? "star.fill" : "star")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .foregroundColor(browserManager.isFavorite(urlString: browserManager.urlString) ? .yellow : .secondary)
                }
                .disabled(browserManager.urlString.isEmpty)
                
                Button(action: { showingFavorites = true }) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                }
                
                Button(action: { browserManager.showConsole.toggle() }) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .accessibilityLabel("Web log")
                }
            }
            
            // Quick port buttons (only show for localhost)
            if browserManager.isLocalhost {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Show detected servers first (with green indicator)
                        ForEach(browserManager.detectedServerPorts, id: \.self) { port in
                            Button(action: {
                                browserManager.navigateToPort(port)
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "circle.fill")
                                        .font(.system(size: 6))
                                        .foregroundColor(.green)
                                    Text("\(port)")
                                        .font(.caption)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.2))
                                .foregroundColor(.green)
                                .cornerRadius(8)
                            }
                        }
                        
                        // Then show common ports
                        ForEach(BrowserManager.commonPorts, id: \.self) { port in
                            if !browserManager.detectedServerPorts.contains(port) {
                                Button(action: {
                                    browserManager.navigateToPort(port)
                                }) {
                                    Text("\(port)")
                                        .font(.caption)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            browserManager.detectedPort == port
                                                ? Color.blue.opacity(0.2)
                                                : Color(uiColor: .systemGray5)
                                        )
                                        .foregroundColor(
                                            browserManager.detectedPort == port
                                                ? .blue
                                                : .primary
                                        )
                                        .cornerRadius(8)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            // Error message with retry
            if let error = browserManager.connectionError {
                HStack {
                    if error == "CORS_ERROR" {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text("CORS Error: Add CORS headers to your server")
                            .font(.caption)
                            .foregroundColor(.orange)
                        Spacer()
                        Button("Help") {
                            showingCORSHelp = true
                        }
                        .font(.caption)
                    } else {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundColor(.red)
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                        Spacer()
                        if browserManager.retryCount < 2 {
                            Button("Retry") {
                                browserManager.retryConnection()
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.1))
                .cornerRadius(8)
            }

            if !browserManager.pageTitle.isEmpty {
                HStack {
                    if browserManager.isLocalhost, let port = browserManager.detectedPort {
                        Text("🟢 Local (\(port))")
                            .font(.caption2)
                            .foregroundColor(.green)
                    } else {
                        Text("🌐 Internet")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Text(browserManager.pageTitle)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, browserManager.pageTitle.isEmpty ? 10 : 6)
        }
        .background(Color(uiColor: .systemBackground))
        .overlay(Divider(), alignment: .bottom)
        .onAppear {
            draftURL = browserManager.urlString
        }
        .onChange(of: browserManager.urlString) { newValue in
            if !isAddressFocused {
                draftURL = newValue
            }
        }
        .onChange(of: browserManager.activeTabId) { _ in
            if !isAddressFocused {
                draftURL = browserManager.urlString
            }
        }
        .sheet(isPresented: $showingCORSHelp) {
            CORSHelpView()
        }
        .sheet(isPresented: $showingFavorites) {
            BrowserFavoritesView(browserManager: browserManager) {
                showingFavorites = false
                browserManager.navigateToFavorite($0)
            }
        }
    }
}

// MARK: - Favorites list sheet
struct BrowserFavoritesView: View {
    @ObservedObject var browserManager: BrowserManager
    var onPick: (BrowserFavorite) -> Void
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            List {
                if browserManager.favorites.isEmpty {
                    Text("No favorites yet. Tap the star on a page to add it.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                ForEach(browserManager.favorites) { fav in
                    Button(action: {
                        onPick(fav)
                        dismiss()
                    }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fav.title.isEmpty ? (URL(string: fav.urlString)?.host ?? fav.urlString) : fav.title)
                                .font(.subheadline)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(fav.urlString)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            browserManager.removeFavorite(id: fav.id)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

