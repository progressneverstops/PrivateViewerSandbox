//
//  PrivateViewerApp.swift
//  Private Viewer
//
//  iOS app for viewing, editing, and running HTML/React code locally
//

import SwiftUI

@available(iOS 16.0, *)
@main
struct PrivateViewerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Singletons are initialized in RootView.onAppear on background thread
    }
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(EditorState.default)
                .onContinueUserActivity(ActivityType.createNewFile) { _ in
                    AppLaunchManager.shared.trigger(.createNewFile)
                }
                .onContinueUserActivity(ActivityType.searchWorkspace) { activity in
                    let q = activity.userInfo?[ShortcutKeys.searchQuery] as? String
                    AppLaunchManager.shared.trigger(.searchWorkspace(initialQuery: q))
                }
                .onContinueUserActivity(ActivityType.useLastAgent) { _ in
                    AppLaunchManager.shared.trigger(.useLastAgent)
                }
        }
    }
}
