//
//  AppDelegate.swift
//  Private Viewer
//

import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        ShortcutManager.installAppIconShortcutsIfPossible()

        // If launched from a quick action, handle it immediately.
        if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            _ = ShortcutManager.handleShortcutItem(shortcutItem)
        }

        #if DEBUG
        if #available(iOS 16.2, *) {
            print("[PrivateViewer] StudioStableDiffusion models directory:", StudioStableDiffusionEngine.modelsDirectoryURL.path)
        }
        #endif

        return true
    }

    func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        let handled = ShortcutManager.handleShortcutItem(shortcutItem)
        completionHandler(handled)
    }
}
