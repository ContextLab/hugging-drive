import Foundation
import Security

/// Secrets for the drives, kept in the user's login keychain and nowhere else.
public struct Keychain {
    public let service: String
    public init(service: String = "com.contextlab.hugging-drive") { self.service = service }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// Store `secret` under `account`, replacing any earlier value.
    public func set(_ secret: String, for account: String) throws {
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData as String] = Data(secret.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw DriveError.keychain(status) }
    }

    public func get(_ account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }

    /// A random key in groups of five characters, easy to copy down by hand.
    public static func generateRecoveryKey(groups: Int = 8) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")   // no 0/O, 1/I
        var bytes = [UInt8](repeating: 0, count: groups * 5)
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
        let chars = bytes.map { alphabet[Int($0) % alphabet.count] }
        return stride(from: 0, to: chars.count, by: 5)
            .map { String(chars[$0..<$0 + 5]) }.joined(separator: "-")
    }
}

public enum DriveError: Error, LocalizedError, Equatable {
    case keychain(OSStatus)
    case missingCredentials
    case rcloneNotInstalled
    case bucketIsPublic(String)
    case invalidBucket(String)
    case command(String)

    public var errorDescription: String? {
        switch self {
        case .keychain(let status): return "The keychain refused the request (code \(status))."
        case .missingCredentials: return "This drive has no saved access keys. Open its settings and enter them again."
        case .rcloneNotInstalled: return "rclone is not installed. Install it with: brew install rclone"
        case .bucketIsPublic(let id): return "The bucket \(id) is public. Hugging Drive only uses private buckets; make it private on huggingface.co first."
        case .invalidBucket(let text): return "\u{201C}\(text)\u{201D} is not a bucket name. Use the form username/bucket."
        case .command(let message): return message
        }
    }
}
