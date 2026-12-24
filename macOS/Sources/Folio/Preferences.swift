import Foundation
import Security

enum APIKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.folio.podcaststudio",
         kSecAttrAccount as String: "OpenAI"]
    }

    static func read() throws -> String {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            throw FolioError.invalid("Add an OpenAI API key in Settings, then retry.")
        }
        return key
    }

    static func set(_ key: String) throws {
        var status: OSStatus
        if key.isEmpty {
            status = SecItemDelete(query as CFDictionary)
            if status == errSecItemNotFound { return }
        } else {
            let value = [kSecValueData as String: Data(key.utf8)]
            status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(value) { _, new in new } as CFDictionary, nil)
            }
        }
        guard status == errSecSuccess else { throw FolioError.invalid("Keychain could not update the API key.") }
    }
}
