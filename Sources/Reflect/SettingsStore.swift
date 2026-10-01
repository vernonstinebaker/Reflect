import Foundation
import Security

public struct BYOKSettings: Codable, Sendable, Equatable {
    public var providerName: String
    public var apiKey: String
    public var model: String
    public var baseURL: String
    public var semanticSearchEnabled: Bool

    public init(providerName: String = "OpenAI", apiKey: String = "", model: String = "text-embedding-3-small", baseURL: String = "https://api.openai.com/v1", semanticSearchEnabled: Bool = false) {
        self.providerName = providerName
        self.apiKey = apiKey
        self.model = model
        self.baseURL = baseURL
        self.semanticSearchEnabled = semanticSearchEnabled
    }
}

public final class SettingsStore: @unchecked Sendable {
    private let keychainService = "Reflect.Settings"
    private let keychainAccount = "byok"

    public var settings: BYOKSettings {
        get { load() }
        set { save(newValue) }
    }

    public init() {}

    private func load() -> BYOKSettings {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return BYOKSettings()
        }
        return (try? JSONDecoder().decode(BYOKSettings.self, from: data)) ?? BYOKSettings()
    }

    private func save(_ settings: BYOKSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }
}

public struct AIProviderSettings: Codable, Sendable, Equatable {
    public var providerID: String
    public var model: String
    public var keys: [String: String]
    public var systemPrompt: String

    public init(
        providerID: String = "openai",
        model: String = "gpt-6-astra",
        keys: [String: String] = [:],
        systemPrompt: String = "Answer the user's question using only the numbered context. Cite sources inline as [1], [2]. If the context is insufficient, say so."
    ) {
        self.providerID = providerID
        self.model = model
        self.keys = keys
        self.systemPrompt = systemPrompt
    }

    public func key(for providerID: String) -> String? {
        let value = keys[providerID] ?? ""
        return value.isEmpty ? nil : value
    }
}

public final class AIProviderSettingsStore: @unchecked Sendable {
    private let keychainService = "Reflect.Settings"
    private let keychainAccount = "ai-providers"

    public init() {}

    public var settings: AIProviderSettings {
        get { load() }
        set { save(newValue) }
    }

    private func load() -> AIProviderSettings {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return AIProviderSettings()
        }
        return (try? JSONDecoder().decode(AIProviderSettings.self, from: data)) ?? AIProviderSettings()
    }

    private func save(_ settings: AIProviderSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }
}
