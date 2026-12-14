import Foundation
import Security

/// Secrets for the drives, kept in the user's login keychain and nowhere else.
///
/// Items are written and read through macOS's own `/usr/bin/security` tool rather than
/// by this app directly. The keychain ties an item to the program that made it. This app
/// is signed ad hoc, so every rebuild or update is a "different program" to the keychain,
/// which would then stop each launch with a permission prompt. `security` is the same
/// program on every Mac and after every update, so the items stay readable without prompts.
/// The cost: other programs run by the same user can also read them with `security`.
public struct Keychain {
    public let service: String
    public init(service: String = "com.contextlab.hugging-drive") { self.service = service }

    private static let tool = "/usr/bin/security"

    /// Quote a value for `security -i`, whose commands arrive on standard input so that
    /// the secret never appears on a command line.
    private static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Store `secret` under `account`, replacing any earlier value.
    public func set(_ secret: String, for account: String) throws {
        guard !secret.contains("\n"), !account.contains("\n") else { throw DriveError.keychain(errSecParam) }
        delete(account)                       // also clears an item made by an older version
        let command = "add-generic-password -U -s \(Self.quoted(service)) -a \(Self.quoted(account)) "
            + "-l \(Self.quoted("Hugging Drive")) -w \(Self.quoted(secret))\n"
        let result = Shell.run(Self.tool, ["-i"], input: command)
        guard result.succeeded, get(account) == secret else { throw DriveError.keychain(errSecIO) }
    }

    public func get(_ account: String) -> String? {
        let result = Shell.run(Self.tool, ["find-generic-password", "-s", service, "-a", account, "-w"])
        guard result.succeeded else { return nil }
        var value = result.output
        if value.hasSuffix("\n") { value.removeLast() }
        return value
    }

    public func delete(_ account: String) {
        Shell.run(Self.tool, ["delete-generic-password", "-s", service, "-a", account])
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
        case .rcloneNotInstalled: return "Hugging Drive's rclone is missing. Install Hugging Drive again with its install script."
        case .bucketIsPublic(let id): return "The bucket \(id) is public. Hugging Drive only uses private buckets; make it private on huggingface.co first."
        case .invalidBucket(let text): return "\u{201C}\(text)\u{201D} is not a bucket name. Use the form username/bucket, or username/bucket/folder for a folder inside the bucket."
        case .command(let message): return message
        }
    }
}
