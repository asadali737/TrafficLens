//
//  KeychainStore.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Security
import os

// `SecKeychainOpen` is deprecated along with the rest of the file-based
// `SecKeychain` API, but there is no non-deprecated replacement for opening a
// custom keychain file. Bind the symbol directly so the legacy path keeps
// working without a deprecation warning.
/// Opens a keychain file at the given path.
/// - Parameters:
///   - path: POSIX path of the keychain file.
///   - keychain: Receives the opened keychain reference.
/// - Returns: `errSecSuccess` when the keychain was opened.
@_silgen_name("SecKeychainOpen")
private func secKeychainOpen(
    _ path: UnsafePointer<CChar>,
    _ keychain: UnsafeMutablePointer<SecKeychain?>?
) -> OSStatus

// `SecKeychainSetUserInteractionAllowed` is also deprecated, but it is the only
// way to probe keychain access without showing the system password prompt.
/// Reads the current keychain user-interaction setting.
/// - Parameter allowed: Receives whether user interaction is currently allowed.
/// - Returns: `errSecSuccess` when the setting was read.
@_silgen_name("SecKeychainGetUserInteractionAllowed")
private func secKeychainGetUserInteractionAllowed(
    _ allowed: UnsafeMutablePointer<DarwinBoolean>
) -> OSStatus

/// Changes the keychain user-interaction setting.
/// - Parameter allowed: Whether keychain calls may prompt the user.
/// - Returns: `errSecSuccess` when the setting was applied.
@_silgen_name("SecKeychainSetUserInteractionAllowed")
private func secKeychainSetUserInteractionAllowed(
    _ allowed: DarwinBoolean
) -> OSStatus

/// Small wrapper around the Security framework for storing the root CA key and
/// certificate. The private key is created with `SecKeyCreateRandomKey` and
/// never leaves the keychain; signing goes through `SecKeyCreateSignature`.
public struct KeychainStore: Sendable {
    /// Path to a custom keychain file. `nil` uses the user's default keychain.
    public var keychainPath: String?

    /// Store backed by the user's default login keychain.
    public static let login = KeychainStore(keychainPath: nil)

    /// Lock serializing changes to the process-wide interaction setting.
    private static let interactionLock = OSAllocatedUnfairLock(initialState: ())

    /// Creates a store for the given keychain file.
    /// - Parameter keychainPath: Path to a custom keychain file, or `nil` for the default keychain.
    public init(keychainPath: String? = nil) {
        self.keychainPath = keychainPath
    }

    /// Runs `body` with keychain user interaction disabled so Security framework
    /// calls never show the login keychain password prompt. The previous
    /// interaction setting is restored before returning.
    public func withUserInteractionDisabled<T>(_ body: () throws -> T) rethrows -> T {
        Self.interactionLock.lock()
        defer { Self.interactionLock.unlock() }
        var previous = DarwinBoolean(true)
        let gotPrevious = secKeychainGetUserInteractionAllowed(&previous) == errSecSuccess
        _ = secKeychainSetUserInteractionAllowed(DarwinBoolean(false))
        defer {
            _ = secKeychainSetUserInteractionAllowed(gotPrevious ? previous : DarwinBoolean(true))
        }
        return try body()
    }

    /// Opens the configured custom keychain file.
    /// - Returns: The opened keychain, or `nil` when the default keychain is used.
    /// - Throws: A `CertificateKitError` when the keychain file cannot be opened.
    private func openKeychain() throws -> SecKeychain? {
        guard let keychainPath else { return nil }
        var keychain: SecKeychain?
        let status = keychainPath.withCString { secKeychainOpen($0, &keychain) }
        guard status == errSecSuccess, let keychain else {
            throw CertificateKitError.keychain(status, "Could not open keychain at \(keychainPath)")
        }
        return keychain
    }

    // MARK: - Keys

    /// Generates a P-256 private key and stores it in the keychain.
    /// - Parameters:
    ///   - tag: Application tag identifying the key.
    ///   - label: Human-readable label for the key.
    /// - Returns: The stored private key reference.
    /// - Throws: A `CertificateKitError` when generation fails.
    public func addKey(tag: String, label: String) throws -> SecKey {
        var attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrIsPermanent as String: true,
            kSecAttrApplicationTag as String: Data(tag.utf8),
            kSecAttrLabel as String: label
        ]
        if let keychain = try openKeychain() {
            attributes[kSecUseKeychain as String] = keychain
        }
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            let message = error?.takeRetainedValue().localizedDescription ?? "SecKeyCreateRandomKey failed"
            throw CertificateKitError.generationFailed(message)
        }
        return key
    }

    /// Looks up a private key by its application tag.
    /// - Parameter tag: Application tag identifying the key.
    /// - Returns: The private key, or `nil` when no matching key exists.
    /// - Throws: A `CertificateKitError` when the keychain query fails.
    public func loadKey(tag: String) throws -> SecKey? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrApplicationTag as String: Data(tag.utf8),
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if let keychain = try openKeychain() {
            query[kSecMatchSearchList as String] = [keychain]
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let item else {
            throw CertificateKitError.keychain(status, "Could not read the private key")
        }
        let secKey = item as! SecKey
        return secKey
    }

    /// Deletes a private key by its application tag.
    /// - Parameter tag: Application tag identifying the key.
    /// - Throws: A `CertificateKitError` when the keychain delete fails.
    public func deleteKey(tag: String) throws {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: Data(tag.utf8)
        ]
        if let keychain = try openKeychain() {
            query[kSecMatchSearchList as String] = [keychain]
        }
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw CertificateKitError.keychain(status, "Could not delete the private key")
        }
    }

    // MARK: - Certificates

    /// Adds a DER-encoded certificate to the keychain.
    /// - Parameters:
    ///   - der: DER-encoded certificate data.
    ///   - label: Human-readable label for the certificate.
    /// - Returns: The added certificate reference.
    /// - Throws: A `CertificateKitError` when the data is invalid or the add fails.
    @discardableResult
    public func addCertificate(der: Data, label: String) throws -> SecCertificate {
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw CertificateKitError.invalidCertificate
        }
        var query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate,
            kSecAttrLabel as String: label
        ]
        if let keychain = try openKeychain() {
            query[kSecUseKeychain as String] = keychain
        }
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess && status != errSecDuplicateItem {
            throw CertificateKitError.keychain(status, "Could not add the certificate to the keychain")
        }
        return certificate
    }

    /// Looks up a certificate by its label.
    /// - Parameter label: Label the certificate was stored with.
    /// - Returns: The certificate, or `nil` when no matching certificate exists.
    /// - Throws: A `CertificateKitError` when the keychain query fails.
    public func loadCertificate(label: String) throws -> SecCertificate? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: label,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if let keychain = try openKeychain() {
            query[kSecMatchSearchList as String] = [keychain]
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let item else {
            throw CertificateKitError.keychain(status, "Could not read the certificate")
        }
        let cert = item as! SecCertificate
        return cert
    }

    /// Deletes a certificate by its label.
    /// - Parameter label: Label the certificate was stored with.
    /// - Throws: A `CertificateKitError` when the keychain delete fails.
    public func deleteCertificate(label: String) throws {
        var query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: label
        ]
        if let keychain = try openKeychain() {
            query[kSecMatchSearchList as String] = [keychain]
        }
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw CertificateKitError.keychain(status, "Could not delete the certificate")
        }
    }
}
