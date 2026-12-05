import Foundation
import Security

nonisolated enum KeychainStore {
    private static func query(_ provider: AIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "health.neffs.app.ai",
         kSecAttrAccount as String: provider.rawValue]
    }

    static func contains(_ provider: AIProvider) throws -> Bool {
        let status = SecItemCopyMatching(query(provider) as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw MealEstimateError.keychain }
        return true
    }

    static func read(_ provider: AIProvider) throws -> String {
        var lookup = query(provider)
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { throw MealEstimateError.noKey }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { throw MealEstimateError.keychain }
        return key
    }

    static func save(_ key: String, for provider: AIProvider) throws {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw MealEstimateError.noKey }
        let item = query(provider)
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemAdd(item.merging(attributes) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            guard SecItemUpdate(item as CFDictionary, attributes as CFDictionary) == errSecSuccess else {
                throw MealEstimateError.keychain
            }
        } else if status != errSecSuccess {
            throw MealEstimateError.keychain
        }
    }

    static func remove(_ provider: AIProvider) throws {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw MealEstimateError.keychain }
    }
}

extension AIProvider {
    nonisolated var modelPreference: String { "ai.model.\(rawValue)" }

    nonisolated var defaultModel: String {
        switch self {
        case .openAI: OpenAIMealEstimator.defaultModel
        case .anthropic: AnthropicMealEstimator.defaultModel
        }
    }

    @MainActor func estimator() throws -> any MealEstimating {
        let override = AppStore.defaults.string(forKey: modelPreference)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = override.flatMap { $0.isEmpty ? nil : $0 } ?? defaultModel
        let key = try KeychainStore.read(self)
        switch self {
        case .openAI: return OpenAIMealEstimator(key: key, model: model)
        case .anthropic: return AnthropicMealEstimator(key: key, model: model)
        }
    }
}
