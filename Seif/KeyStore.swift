import Foundation
import LocalAuthentication

/// Где лежит главный ключ для входа по лицу.
protocol KeyStore {
    func save(_ key: Data) -> Bool
    func load() async throws -> Data
    func clear()
}

/// Связка ключей: ключ отдаётся только после Face ID, Touch ID или кода телефона
/// и никогда не покидает это устройство.
struct Keychain: KeyStore {
    private var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "seif.master", kSecAttrAccount as String: "key"] }

    func save(_ key: Data) -> Bool {
        clear()
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil) else { return false }
        var item = query
        item[kSecAttrAccessControl as String] = access
        item[kSecValueData as String] = key
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    func load() async throws -> Data {
        let context = LAContext()
        context.localizedReason = "Открыть сейф с документами"
        var item = query
        item[kSecReturnData as String] = true
        item[kSecUseAuthenticationContext as String] = context
        let request = item as CFDictionary
        return try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                var result: CFTypeRef?
                if SecItemCopyMatching(request, &result) == errSecSuccess, let data = result as? Data { done.resume(returning: data) }
                else { done.resume(throwing: SafeError.noFace) }
            }
        }
    }
    func clear() { SecItemDelete(query as CFDictionary) }
}

/// Для тестов и образцов: ключ только в памяти.
final class MemoryKeys: KeyStore {
    private var key: Data?
    func save(_ key: Data) -> Bool { self.key = key; return true }
    func load() async throws -> Data { guard let key else { throw SafeError.noFace }; return key }
    func clear() { key = nil }
}
