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
@_silgen_name("SecKeychainOpen")
private func secKeychainOpen(
    _ path: UnsafePointer<CChar>,
    _ keychain: UnsafeMutablePointer<SecKeychain?>?
) -> OSStatus

// `SecKeychainSetUserInteractionAllowed` is also deprecated, but it is the only
// way to probe keychain access without showing the system password prompt.
@_silgen_name("SecKeychainGetUserInteractionAllowed")
private func secKeychainGetUserInteractionAllowed(
    _ allowed: UnsafeMutablePointer<DarwinBoolean>
) -> OSStatus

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

    public static let login = KeychainStore(keychainPath: nil)

    private static let interactionLock = OSAllocatedUnfairLock(initialState: ())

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
        return (item as! SecKey)
    }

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
        return (item as! SecCertificate)
    }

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
