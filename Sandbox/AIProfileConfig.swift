//
//  AIProfileConfig.swift
//  Private Viewer
//
//  Export / import of non-secret AI settings as JSON (similar in spirit to editor config files).
//  Never includes API keys or secrets — those stay in Keychain.
//

import Foundation

// MARK: - File format

/// Top-level document for `private-viewer-ai-profile.json`.
struct AIExportedProfile: Codable {
    /// Bump when fields change incompatibly.
    var schemaVersion: Int
    /// Optional: free-vendor fallback toggle (`AI.allowFreeFallback`).
    var allowFreeFallback: Bool?
    /// Keys: `Default`, `UI`, `Heavy` (see `AIRole.rawValue`).
    var roles: [String: AIExportedRole]?
    /// Custom routing (slot 6) without credentials.
    var customRouting: AIExportedCustomRouting?
    /// Active credential slot per provider raw value (1...5).
    var activeSlots: [String: Int]?

    struct AIExportedRole: Codable {
        var provider: String
        /// API model id for this role (optional; uses app default when omitted).
        var modelId: String?
    }

    struct AIExportedCustomRouting: Codable {
        var enabled: Bool?
        var provider: String?
        var modelId: String?
    }
}

enum AIProfileConfigError: LocalizedError {
    case unsupportedSchema(Int)
    case invalidRoleKey(String)
    case invalidProvider(String)
    case invalidSlot(provider: String, slot: Int)

    var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let v):
            return "Unsupported profile schema version \(v). Expected \(AIProfileExporter.currentSchemaVersion)."
        case .invalidRoleKey(let k):
            return "Unknown role key “\(k)”. Use Default, UI, or Heavy."
        case .invalidProvider(let p):
            return "Unknown provider “\(p)”."
        case .invalidSlot(let provider, let slot):
            return "Invalid slot \(slot) for provider \(provider). Use 1…5."
        }
    }
}

enum AIProfileExporter {
    static let currentSchemaVersion = 1
    static let suggestedFileName = "private-viewer-ai-profile.json"

    static func encode(_ profile: AIExportedProfile) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(profile)
    }

    static func decode(_ data: Data) throws -> AIExportedProfile {
        let dec = JSONDecoder()
        return try dec.decode(AIExportedProfile.self, from: data)
    }
}

extension AIManager {
    /// Snapshot of all non-secret AI preferences stored in UserDefaults / AppStorage (not Keychain).
    func exportAIProfileDocument() -> AIExportedProfile {
        var roles: [String: AIExportedProfile.AIExportedRole] = [:]
        for role in AIRole.allCases {
            let p = roleProvider(for: role)
            let mid = roleModelId(for: role)
            roles[role.rawValue] = AIExportedProfile.AIExportedRole(provider: p.rawValue, modelId: mid)
        }

        var slots: [String: Int] = [:]
        for p in AIProvider.allCases where !p.isLocal {
            slots[p.rawValue] = providerActiveSlot(provider: p)
        }

        let custom = AIExportedProfile.AIExportedCustomRouting(
            enabled: UserDefaults.standard.object(forKey: AICustomRoutingStorageKey.enabled) as? Bool,
            provider: UserDefaults.standard.string(forKey: AICustomRoutingStorageKey.providerRaw),
            modelId: UserDefaults.standard.string(forKey: AICustomRoutingStorageKey.modelId)
        )

        let allow = UserDefaults.standard.object(forKey: "AI.allowFreeFallback") as? Bool

        return AIExportedProfile(
            schemaVersion: AIProfileExporter.currentSchemaVersion,
            allowFreeFallback: allow,
            roles: roles,
            customRouting: custom,
            activeSlots: slots
        )
    }

    /// Applies routing / role / slot settings. Does not read or write Keychain.
    func applyAIProfileDocument(_ doc: AIExportedProfile) throws {
        if doc.schemaVersion != AIProfileExporter.currentSchemaVersion {
            throw AIProfileConfigError.unsupportedSchema(doc.schemaVersion)
        }

        if let allow = doc.allowFreeFallback {
            UserDefaults.standard.set(allow, forKey: "AI.allowFreeFallback")
        }

        if let roles = doc.roles {
            for (key, entry) in roles {
                guard let role = AIRole.allCases.first(where: { $0.rawValue == key }) else {
                    throw AIProfileConfigError.invalidRoleKey(key)
                }
                guard let provider = AIProvider(rawValue: entry.provider) else {
                    throw AIProfileConfigError.invalidProvider(entry.provider)
                }
                setRoleProvider(provider, for: role)
                if let mid = entry.modelId, !mid.isEmpty {
                    if !provider.isLocal {
                        setRoleModelId(mid, for: role)
                    }
                }
            }
        }

        if let slots = doc.activeSlots {
            for (raw, slot) in slots {
                guard let p = AIProvider(rawValue: raw), !p.isLocal else { continue }
                guard (1...5).contains(slot) else {
                    throw AIProfileConfigError.invalidSlot(provider: raw, slot: slot)
                }
                setProviderActiveSlot(slot, provider: p)
            }
        }

        if let cr = doc.customRouting {
            if let e = cr.enabled {
                UserDefaults.standard.set(e, forKey: AICustomRoutingStorageKey.enabled)
            }
            if let p = cr.provider, AIProvider(rawValue: p) != nil {
                UserDefaults.standard.set(p, forKey: AICustomRoutingStorageKey.providerRaw)
            }
            if let m = cr.modelId {
                UserDefaults.standard.set(m, forKey: AICustomRoutingStorageKey.modelId)
            }
        }

        objectWillChange.send()
    }

    func applyAIProfileJSON(_ data: Data) throws {
        let doc = try AIProfileExporter.decode(data)
        try applyAIProfileDocument(doc)
    }
}
