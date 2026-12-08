import Foundation
import CryptoKit
import Security
import SwiftData

/// App-owned directories. Everything lives in the app sandbox, nothing is uploaded.
enum AppFiles {
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ZMF", isDirectory: true)
    }

    static func dir(_ name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var voices: URL { dir("Voices") }
    static var models: URL { dir("Models") }
    static var productions: URL { dir("Productions") }
    static var music: URL { dir("Music") }
    static var audiobooks: URL { dir("Audiobooks") }
    static var radio: URL { dir("Radio") }
    static var speechCache: URL { dir("SpeechCache") }
    static var exports: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func size(of url: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            let v = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true { total += Int64(v?.totalFileAllocatedSize ?? 0) }
        }
        return total
    }

    static var freeSpaceBytes: Int64 {
        let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// AES-GCM encryption for sensitive files (voice references, voice embeddings,
/// consent records, assistant memory). The 256-bit key is stored in the Keychain,
/// accessible only on this device after first unlock.
enum SecureStore {
    private static let service = "com.zmfstudios.navigator.filekey"

    static func key() throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return key
    }

    static func encrypt(_ data: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key()).combined else {
            throw CocoaError(.coderInvalidValue)
        }
        return combined
    }

    static func decrypt(_ data: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key())
    }

    static func writeEncrypted(_ data: Data, to url: URL) throws {
        try encrypt(data).write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func readEncrypted(_ url: URL) throws -> Data {
        try decrypt(Data(contentsOf: url))
    }

    static func deleteKey() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
    }
}

/// Small JSON persistence helper for non-sensitive app state.
enum JSONStore {
    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        let url = AppFiles.root.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        _ = AppFiles.root
        try? FileManager.default.createDirectory(at: AppFiles.root, withIntermediateDirectories: true)
        let url = AppFiles.root.appendingPathComponent(name)
        if let data = try? JSONEncoder().encode(value) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - SwiftData models

@Model
final class SavedPlace {
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    /// "home", "work", "favorite" or "recent".
    var kind: String
    var createdAt: Date

    init(name: String, subtitle: String, latitude: Double, longitude: Double, kind: String, createdAt: Date = .now) {
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.kind = kind
        self.createdAt = createdAt
    }
}
