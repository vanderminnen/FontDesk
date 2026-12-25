import Foundation
import Security

/// Stores and reads server passwords. The app uses the macOS Keychain. Tests
/// can use a different store.
protocol PasswordStoring {
    func save(password: String, for id: UUID, label: String) throws
    func setLabel(_ label: String, for id: UUID) throws
    func hasPassword(for id: UUID) throws -> Bool
    func password(for id: UUID) throws -> String?
    func deletePassword(for id: UUID) throws
}

/// Stores server passwords as generic passwords in the macOS Keychain.
struct KeychainPasswordStore: PasswordStoring {
    var service = "FontDesk Server Login"

    func save(password: String, for id: UUID, label: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
        let changes: [String: Any] = [
            kSecValueData as String: Data(password.utf8),
            kSecAttrLabel as String: label
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var item = query
            item.merge(changes) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw SavedServerError.keychain(Int(addStatus)) }
        } else if updateStatus != errSecSuccess {
            throw SavedServerError.keychain(Int(updateStatus))
        }
    }

    /// Updates the label of an existing item without touching the password.
    func setLabel(_ label: String, for id: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecAttrLabel as String: label] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SavedServerError.keychain(Int(status))
        }
    }

    /// Checks for the item without reading the password.
    func hasPassword(for id: UUID) throws -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw SavedServerError.keychain(Int(status)) }
        return result != nil
    }

    func password(for id: UUID) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SavedServerError.keychain(Int(status)) }
        guard let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func deletePassword(for id: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SavedServerError.keychain(Int(status))
        }
    }
}
