//
//  ShortcutManager.swift
//  Private Viewer
//
//  App-icon quick action constants + Siri suggestions via NSUserActivity donation.
//

import Foundation
import UIKit

enum ShortcutType {
    static let createNewFile = "com.privateviewer.shortcut.createNewFile"
    static let searchWorkspace = "com.privateviewer.shortcut.searchWorkspace"
    static let useLastAgent = "com.privateviewer.shortcut.useLastAgent"
}

enum ActivityType {
    static let createNewFile = "com.privateviewer.activity.createNewFile"
    static let searchWorkspace = "com.privateviewer.activity.searchWorkspace"
    static let useLastAgent = "com.privateviewer.activity.useLastAgent"
}

enum ShortcutKeys {
    static let searchQuery = "searchQuery"
}

enum ShortcutManager {
    static func installAppIconShortcutsIfPossible() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(
                type: ShortcutType.createNewFile,
                localizedTitle: "Create New File",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(type: .compose),
                userInfo: nil
            ),
            UIApplicationShortcutItem(
                type: ShortcutType.searchWorkspace,
                localizedTitle: "Search Workspace",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(type: .search),
                userInfo: nil
            ),
            UIApplicationShortcutItem(
                type: ShortcutType.useLastAgent,
                localizedTitle: "Use Last Agent",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(type: .favorite),
                userInfo: nil
            )
        ]
    }

    static func handleShortcutItem(_ item: UIApplicationShortcutItem) -> Bool {
        switch item.type {
        case ShortcutType.createNewFile:
            AppLaunchManager.shared.trigger(.createNewFile)
            donateCreateNewFile()
            return true
        case ShortcutType.searchWorkspace:
            let q = item.userInfo?[ShortcutKeys.searchQuery] as? String
            AppLaunchManager.shared.trigger(.searchWorkspace(initialQuery: q))
            donateSearchWorkspace(query: q)
            return true
        case ShortcutType.useLastAgent:
            AppLaunchManager.shared.trigger(.useLastAgent)
            donateUseLastAgent()
            return true
        default:
            return false
        }
    }

    // MARK: - Siri Suggestions / Shortcuts (NSUserActivity)

    static func donateCreateNewFile() {
        donate(makeCreateNewFileActivity())
    }

    static func donateSearchWorkspace(query: String? = nil) {
        donate(makeSearchWorkspaceActivity(query: query))
    }

    static func donateUseLastAgent() {
        donate(makeUseLastAgentActivity())
    }

    static func makeCreateNewFileActivity() -> NSUserActivity {
        let activity = NSUserActivity(activityType: ActivityType.createNewFile)
        activity.title = "Create New File"
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        // `suggestedInvocationPhrase` is not available on all SDKs/targets.
        return activity
    }

    static func makeSearchWorkspaceActivity(query: String? = nil) -> NSUserActivity {
        let activity = NSUserActivity(activityType: ActivityType.searchWorkspace)
        activity.title = "Search Workspace"
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        // `suggestedInvocationPhrase` is not available on all SDKs/targets.
        if let query, !query.isEmpty {
            activity.userInfo = [ShortcutKeys.searchQuery: query]
        }
        return activity
    }

    static func makeUseLastAgentActivity() -> NSUserActivity {
        let activity = NSUserActivity(activityType: ActivityType.useLastAgent)
        activity.title = "Use Last Agent"
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        // `suggestedInvocationPhrase` is not available on all SDKs/targets.
        return activity
    }

    private static func donate(_ activity: NSUserActivity) {
        activity.becomeCurrent()
        activity.resignCurrent()
    }
}

