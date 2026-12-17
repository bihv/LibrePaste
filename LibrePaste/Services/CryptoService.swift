//
//  CryptoService.swift
//  LibrePaste
//
//  Created by LibrePaste Team.
//

import Foundation
import CryptoKit
import Security
import SQLite3

/// Thread-safe cryptographic service utilizing Apple CryptoKit (AES-GCM 256-bit)
/// with master keys stored securely in the macOS Keychain.
public final class CryptoService: @unchecked Sendable {
    public nonisolated static let shared = CryptoService()
    
    private let serviceName = "bihv.LibrePaste.encryption"
    private let accountName = "DatabaseMasterKey"
    private let appSupportDir: URL
    private let lock = NSLock()

    private nonisolated(unsafe) var cachedKey: SymmetricKey?
    private nonisolated(unsafe) var retryKeyAt = Date.distantPast

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        appSupportDir = appSupport.appendingPathComponent("LibrePaste", isDirectory: true)
    }

    private nonisolated var keyFileURL: URL {
        appSupportDir.appendingPathComponent(".master_encryption.key")
    }

    private nonisolated var keychainQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName
        ]
    }

    private nonisolated func readKey(legacyKeychain: Bool = false) -> (data: Data?, status: OSStatus) {
        var query = keychainQuery
        if legacyKeychain { query[kSecUseDataProtectionKeychain as String] = true }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, data.count == 32 else {
            return (nil, status)
        }
        return (data, status)
    }

    private nonisolated func addAndReadKey(_ data: Data) -> Data? {
        var query = keychainQuery
        query[kSecAttrLabel as String] = "LibrePaste history encryption key"
        query[kSecValueData as String] = data
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else { return nil }
        return readKey().data
    }

    private nonisolated func loadKey(allowCreation: Bool) -> Data? {
        let fileKey: Data?
        do {
            fileKey = try Data(contentsOf: keyFileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            fileKey = nil
        } catch {
            return nil
        }

        let loginKey = readKey()
        if let fileKey, fileKey.count == 32 {
            // Existing versions preferred the file, so keep using those exact bytes.
            let savedKey = loginKey.status == errSecItemNotFound ? addAndReadKey(fileKey) : loginKey.data
            if savedKey == fileKey, (try? Data(contentsOf: keyFileURL)) == fileKey {
                do {
                    try FileManager.default.removeItem(at: keyFileURL)
                } catch {
                    print("[CryptoService] Couldn't remove the migrated key file.")
                }
            } else {
                print("[CryptoService] Kept the legacy key file because Keychain verification failed.")
            }
            return fileKey
        }

        if let data = loginKey.data { return data }
        guard loginKey.status == errSecItemNotFound else { return nil }

        // Older signed builds may have an item in the data protection Keychain.
        if let data = readKey(legacyKeychain: true).data {
            _ = addAndReadKey(data)
            return data
        }

        guard allowCreation, canCreateKey() else { return nil }
        let data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        return addAndReadKey(data)
    }

    private nonisolated func canCreateKey() -> Bool {
        // A missing or inaccessible key must never be replaced while old history exists.
        let fileManager = FileManager.default
        let database = appSupportDir.appendingPathComponent("data/librepaste.db")
        guard fileManager.fileExists(atPath: database.path) else {
            let images = appSupportDir.appendingPathComponent("images", isDirectory: true)
            guard fileManager.fileExists(atPath: images.path) else { return true }
            return (try? fileManager.contentsOfDirectory(atPath: images.path).isEmpty) == true
        }
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }
        let sql = """
        SELECT EXISTS (SELECT 1 FROM clips WHERE
            (typeof(content) = 'blob' AND length(content) > 0) OR
            (typeof(preview) = 'blob' AND length(preview) > 0) OR
            (typeof(rtf) = 'blob' AND length(rtf) > 0)
        );
        """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else { return false }
        return sqlite3_column_int(statement, 0) == 0
    }

    private nonisolated func masterKey(allowCreation: Bool) -> SymmetricKey? {
        lock.withLock {
            if let cachedKey { return cachedKey }
            guard Date() >= retryKeyAt else { return nil }
            guard let data = loadKey(allowCreation: allowCreation) else {
                retryKeyAt = Date().addingTimeInterval(2)
                print("[CryptoService] The history encryption key is unavailable.")
                return nil
            }

            let key = SymmetricKey(data: data)
            cachedKey = key
            return key
        }
    }

    // MARK: - Encryption & Decryption (Data)
    
    /// Encrypts raw data using AES-GCM (Nonce + Ciphertext + Authentication Tag).
    public nonisolated func encrypt(data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        guard let key = masterKey(allowCreation: true) else { return nil }
        do {
            let sealedBox = try AES.GCM.seal(data, using: key)
            return sealedBox.combined
        } catch {
            print("[CryptoService] Encryption failed: \(error)")
            return nil
        }
    }
    
    /// Decrypts AES-GCM data. If decryption fails, returns nil.
    public nonisolated func decrypt(data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        guard let key = masterKey(allowCreation: false) else { return nil }
        do {
            let sealedBox = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(sealedBox, using: key)
        } catch {
            return nil
        }
    }
    
    // MARK: - Encryption & Decryption (String)
    
    /// Encrypts a string into AES-GCM encrypted Data.
    public nonisolated func encryptString(_ text: String) -> Data? {
        guard let data = text.data(using: .utf8) else { return nil }
        return encrypt(data: data)
    }
    
    /// Decrypts AES-GCM Data into a UTF-8 String.
    public nonisolated func decryptString(from data: Data) -> String? {
        guard let decryptedData = decrypt(data: data) else {
            return nil
        }
        return String(data: decryptedData, encoding: .utf8)
    }
}
