//
//  AppLaunchManager.swift
//  Private Viewer
//
//  Central routing for app-icon quick actions and Siri activities.
//

import Foundation

enum AppLaunchAction: Equatable {
    case createNewFile
    case searchWorkspace(initialQuery: String?)
    case useLastAgent
}

final class AppLaunchManager: ObservableObject {
    static let shared = AppLaunchManager()

    @Published private(set) var pendingAction: AppLaunchAction?

    private init() {}

    func trigger(_ action: AppLaunchAction) {
        DispatchQueue.main.async {
            self.pendingAction = action
        }
    }

    func consumePendingAction() -> AppLaunchAction? {
        let action = pendingAction
        pendingAction = nil
        return action
    }
}

