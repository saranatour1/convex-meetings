import Foundation
import Security

public struct Keychain: Sendable {
  public let service: String

  public init(service: String) {
    self.service = service
  }

  private func query(_ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  public func read(_ account: String) -> String? {
    var request = query(account)
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }

  public func write(_ value: String, for account: String) {
    let data = Data(value.utf8)
    let status = SecItemUpdate(
      query(account) as CFDictionary,
      [kSecValueData as String: data] as CFDictionary
    )
    guard status == errSecItemNotFound else { return }
    var request = query(account)
    request[kSecValueData as String] = data
    request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    SecItemAdd(request as CFDictionary, nil)
  }

  public func delete(_ account: String) {
    SecItemDelete(query(account) as CFDictionary)
  }
}
