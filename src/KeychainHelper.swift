import Foundation
import Security

struct KeychainHelper {
    static let service = "com.lifefeel.extrashot.sudo"
    static let account = "sudo-password"
    /// The service name under SteamPack, the app's name before Extra Shot. `migrateLegacy()`
    /// moves a password found there to `service`.
    static let legacyService = "com.lifefeel.steampack.sudo"

    /// Moves the password saved under `legacyService`, once. Called at launch, so the
    /// Keychain access prompt it may cause appears while the user is there. It is tried only
    /// once: if access is denied, the password is asked for again when it is needed.
    static func migrateLegacy() {
        let doneKey = "migratedLegacyKeychain"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        UserDefaults.standard.set(true, forKey: doneKey)
        guard load(service: service) == nil, let password = load(service: legacyService),
              save(password: password) else { return }
        delete(service: legacyService)
    }

    @discardableResult
    static func save(password: String) -> Bool {
        guard let data = password.data(using: .utf8) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func load() -> String? {
        load(service: service)
    }

    private static func load(service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }
        return password
    }

    /// Removes the saved password, including a copy left under the old service name.
    @discardableResult
    static func delete() -> Bool {
        delete(service: legacyService)
        return delete(service: service)
    }

    @discardableResult
    private static func delete(service: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
