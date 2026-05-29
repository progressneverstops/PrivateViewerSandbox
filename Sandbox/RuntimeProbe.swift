//
//  RuntimeProbe.swift
//  Private Viewer
//
//  DEBUG MODE: shared runtime status for on-device visibility.
//

import Foundation

final class RuntimeProbe: ObservableObject {
    static let shared = RuntimeProbe()

    @Published var status: String = "probe:init"

    private init() {}
}

