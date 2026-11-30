import Foundation
import Security

struct Credentials: Codable, Equatable, Sendable {
    var username: String
    var password: String
}

protocol CredentialKeeping: Sendable {
    func load() -> Credentials?
    func save(_ credentials: Credentials) throws
    func clear()
}

/// Keeps a remembered login in the Keychain, one entry per server.
struct KeychainCredentials: CredentialKeeping {
    let server: URL
    private let service = "com.stockjingxuan.marketpulse.login"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: server.host ?? server.absoluteString]
    }

    func load() -> Credentials? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
        } else if status != errSecSuccess {
            throw Failure.keychain
        }
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }

    enum Failure: Error { case keychain }
}

final class InMemoryCredentials: CredentialKeeping, @unchecked Sendable {
    private var stored: Credentials?
    private let lock = NSLock()

    func load() -> Credentials? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func save(_ credentials: Credentials) throws {
        lock.lock()
        defer { lock.unlock() }
        stored = credentials
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        stored = nil
    }
}
