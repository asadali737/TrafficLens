//
//  CertificateAuthority.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Security
import Crypto
import X509
import SwiftASN1
import os

/// Creates and caches the TrafficLens root CA and per-host certificates.
///
/// The root private key is generated with `SecKeyCreateRandomKey` and stored in
/// the keychain. Signing goes through `SecKeyCreateSignature`; the key never
/// leaves the keychain. Host keys are generated in memory and cached with their
/// certificates.
public final class CertificateAuthority: @unchecked Sendable {
    /// Process-wide shared authority backed by the login keychain.
    public static let shared = CertificateAuthority()
    /// Keychain application tag identifying the root CA private key.
    public static let keyTag = "com.trafficlens.root-ca.key"
    /// Keychain label identifying the root CA certificate.
    public static let certificateLabel = "TrafficLens Root CA"
    /// Subject common name used for the root CA certificate.
    public static let commonName = "TrafficLens Root CA"

    /// Keychain used to persist the root CA key and certificate.
    private let keychain: KeychainStore
    /// Lock protecting all cached certificate state.
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Mutable state protected by `state`.
    private struct State {
        /// Parsed root CA certificate, when loaded.
        var caCertificate: Certificate?
        /// Metadata describing the root CA certificate.
        var caInfo: CertificateInfo?
        /// Root CA private key used to sign host certificates.
        var caPrivateKey: Certificate.PrivateKey?
        /// In-memory key shared by all generated host certificates.
        var hostKey: P256.Signing.PrivateKey?
        /// Generated host certificates keyed by normalized host name.
        var hostCertificates: [String: HostCertificate] = [:]
    }

    /// Creates an authority that stores its root CA in the given keychain.
    /// - Parameter keychain: Keychain used for the root CA key and certificate.
    public init(keychain: KeychainStore = .login) {
        self.keychain = keychain
    }

    /// Returns metadata for the currently loaded root CA.
    /// - Returns: The cached certificate info, or `nil` when no CA is loaded.
    public func currentInfo() -> CertificateInfo? {
        state.withLock { $0.caInfo }
    }

    /// Loads an existing CA from the keychain without creating one. Keychain
    /// interaction is disabled so loading at launch never shows a password
    /// prompt.
    public func loadExisting() -> CertificateInfo? {
        if let info = currentInfo() {
            return info
        }
        do {
            if let info = try keychain.withUserInteractionDisabled({ try loadFromKeychain() }) {
                return info
            }
        } catch {
            return nil
        }
        return nil
    }

    /// Returns true when the existing root CA private key can be used without
    /// prompting for keychain access. A missing CA is considered accessible
    /// because creating a new key does not require an existing keychain item.
    public func hasKeychainAccess() -> Bool {
        keychain.withUserInteractionDisabled {
            do {
                guard let secKey = try keychain.loadKey(tag: Self.keyTag) else {
                    return true
                }
                return Self.canSign(with: secKey)
            } catch {
                return false
            }
        }
    }

    /// Requests keychain access for the existing root CA private key, prompting
    /// the user if macOS requires authorization. Returns false when the user
    /// cancels or access is denied.
    public func requestKeychainAccess() -> Bool {
        do {
            guard let secKey = try keychain.loadKey(tag: Self.keyTag) else {
                return true
            }
            guard Self.canSign(with: secKey) else {
                return false
            }
            _ = loadExisting()
            return true
        } catch {
            return false
        }
    }

    /// Probes whether the key can produce a signature without user interaction.
    /// - Parameter key: Private key to test.
    /// - Returns: `true` when a test signature succeeds.
    private static func canSign(with key: SecKey) -> Bool {
        let data = Data("trafficlens-keychain-probe".utf8)
        var error: Unmanaged<CFError>?
        return SecKeyCreateSignature(key, .ecdsaSignatureMessageX962SHA256, data as CFData, &error) != nil
    }

    /// Returns the CA, creating it on first use.
    @discardableResult
    public func ensureCA() throws -> CertificateInfo {
        if let info = currentInfo() {
            return info
        }
        if let existing = try loadFromKeychain() {
            return existing
        }
        return try generateCA()
    }

    /// Loads the root CA key and certificate from the keychain and caches them.
    /// - Returns: The loaded certificate info, or `nil` when either item is missing.
    /// - Throws: A `CertificateKitError` when the stored items cannot be read or parsed.
    private func loadFromKeychain() throws -> CertificateInfo? {
        let secKey = try keychain.loadKey(tag: Self.keyTag)
        let secCert = try keychain.loadCertificate(label: Self.certificateLabel)
        guard let secKey, let secCert else {
            if secKey != nil || secCert != nil {
                try? keychain.deleteKey(tag: Self.keyTag)
                try? keychain.deleteCertificate(label: Self.certificateLabel)
            }
            return nil
        }
        let certificate = try Certificate(secCert)
        let privateKey = try Certificate.PrivateKey(secKey)
        let info = try makeInfo(from: certificate)
        state.withLock { state in
            state.caCertificate = certificate
            state.caPrivateKey = privateKey
            state.caInfo = info
        }
        return info
    }

    /// Creates a new root CA key and self-signed certificate and stores them in the keychain.
    /// - Returns: Metadata for the newly created root CA.
    /// - Throws: A `CertificateKitError` when key generation or keychain storage fails.
    private func generateCA() throws -> CertificateInfo {
        let secKey = try keychain.addKey(tag: Self.keyTag, label: Self.commonName)
        let privateKey = try Certificate.PrivateKey(secKey)
        let certificate = try makeCACertificate(privateKey: privateKey)
        let der = try Self.derBytes(of: certificate)
        try keychain.addCertificate(der: der, label: Self.certificateLabel)
        let info = try makeInfo(from: certificate)
        state.withLock { state in
            state.caCertificate = certificate
            state.caPrivateKey = privateKey
            state.caInfo = info
        }
        return info
    }

    /// Builds the self-signed root CA certificate for the given private key.
    /// - Parameter privateKey: Key used as both subject key and issuer key.
    /// - Returns: A certificate authority certificate valid for ten years.
    /// - Throws: An error when the certificate cannot be constructed.
    private func makeCACertificate(privateKey: Certificate.PrivateKey) throws -> Certificate {
        let name = try DistinguishedName {
            OrganizationName("TrafficLens")
            CommonName(Self.commonName)
        }
        let extensions = try Certificate.Extensions {
            Critical(BasicConstraints.isCertificateAuthority(maxPathLength: 0))
            Critical(KeyUsage(keyCertSign: true, cRLSign: true))
            SubjectKeyIdentifier(hash: privateKey.publicKey)
        }
        let now = Date()
        return try Certificate(
            version: .v3,
            serialNumber: Certificate.SerialNumber(),
            publicKey: privateKey.publicKey,
            notValidBefore: now.addingTimeInterval(-60),
            notValidAfter: now.addingTimeInterval(10 * 365 * 24 * 60 * 60),
            issuer: name,
            subject: name,
            signatureAlgorithm: .ecdsaWithSHA256,
            extensions: extensions,
            issuerPrivateKey: privateKey
        )
    }

    /// Returns a cached host certificate, generating it on first use.
    public func hostCertificate(for host: String) throws -> HostCertificate {
        let normalized = Self.normalizeHost(host)
        if let cached = state.withLock({ $0.hostCertificates[normalized] }) {
            return cached
        }
        _ = try ensureCA()
        guard let caCertificate = state.withLock({ $0.caCertificate }),
              let caPrivateKey = state.withLock({ $0.caPrivateKey }) else {
            throw CertificateKitError.notCreated
        }
        let hostKey = try ensureHostKey()
        let hostPrivateKey = Certificate.PrivateKey(hostKey)
        let subject = try DistinguishedName {
            CommonName(normalized)
        }
        let san: [GeneralName]
        if let ipBytes = Self.ipAddressBytes(normalized) {
            san = [.ipAddress(ASN1OctetString(contentBytes: ArraySlice(ipBytes)))]
        } else {
            san = [.dnsName(normalized)]
        }
        let extensions = try Certificate.Extensions {
            Critical(BasicConstraints.notCertificateAuthority)
            KeyUsage(digitalSignature: true, keyEncipherment: true)
            try ExtendedKeyUsage([.serverAuth])
            SubjectAlternativeNames(san)
        }
        let now = Date()
        let certificate = try Certificate(
            version: .v3,
            serialNumber: Certificate.SerialNumber(),
            publicKey: hostPrivateKey.publicKey,
            notValidBefore: now.addingTimeInterval(-60),
            notValidAfter: now.addingTimeInterval(824 * 24 * 60 * 60),
            issuer: caCertificate.subject,
            subject: subject,
            signatureAlgorithm: .ecdsaWithSHA256,
            extensions: extensions,
            issuerPrivateKey: caPrivateKey
        )
        let der = try Self.derBytes(of: certificate)
        let pem = try certificate.serializeAsPEM().pemString
        let keyPEM = try hostPrivateKey.serializeAsPEM().pemString
        let hostCert = HostCertificate(
            host: normalized,
            certificateDER: der,
            certificatePEM: pem,
            privateKeyPEM: keyPEM,
            notAfter: certificate.notValidAfter
        )
        state.withLock { $0.hostCertificates[normalized] = hostCert }
        return hostCert
    }

    /// Returns the shared in-memory host key, generating it on first use.
    /// - Returns: The P-256 key used for host certificates.
    /// - Throws: An error when key generation fails.
    private func ensureHostKey() throws -> P256.Signing.PrivateKey {
        if let key = state.withLock({ $0.hostKey }) {
            return key
        }
        let key = P256.Signing.PrivateKey()
        state.withLock { $0.hostKey = key }
        return key
    }

    /// Exports the root CA certificate as a PEM string.
    /// - Returns: The PEM-encoded root CA certificate.
    /// - Throws: A `CertificateKitError` when the CA cannot be created or loaded.
    public func exportPEM() throws -> String {
        try ensureCA().pem
    }

    /// Exports the root CA certificate as DER bytes.
    /// - Returns: The DER-encoded root CA certificate.
    /// - Throws: A `CertificateKitError` when the CA cannot be created or loaded.
    public func exportDER() throws -> Data {
        try ensureCA().derBytes
    }

    /// Deletes the CA key, certificate and cached host certificates.
    public func reset() throws {
        try keychain.deleteKey(tag: Self.keyTag)
        try keychain.deleteCertificate(label: Self.certificateLabel)
        state.withLock { state in
            state.caCertificate = nil
            state.caInfo = nil
            state.caPrivateKey = nil
            state.hostKey = nil
            state.hostCertificates.removeAll()
        }
    }

    // MARK: - Helpers

    /// Builds display metadata from a parsed certificate.
    /// - Parameter certificate: Certificate to describe.
    /// - Returns: Metadata including the SHA-256 fingerprint and PEM encoding.
    /// - Throws: An error when the certificate cannot be serialized.
    private func makeInfo(from certificate: Certificate) throws -> CertificateInfo {
        let der = try Self.derBytes(of: certificate)
        let pem = try certificate.serializeAsPEM().pemString
        let fingerprint = SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined()
        let commonName = certificate.subject
            .flatMap { $0 }
            .first { $0.type == .RDNAttributeType.commonName }?
            .value.description ?? certificate.subject.description
        return CertificateInfo(
            commonName: commonName,
            fingerprintSHA256: fingerprint,
            notBefore: certificate.notValidBefore,
            notAfter: certificate.notValidAfter,
            derBytes: der,
            pem: pem
        )
    }

    /// Serializes a certificate to DER bytes.
    /// - Parameter certificate: Certificate to serialize.
    /// - Returns: The DER-encoded certificate.
    /// - Throws: An error when DER serialization fails.
    static func derBytes(of certificate: Certificate) throws -> Data {
        var serializer = DER.Serializer()
        try serializer.serialize(certificate)
        return Data(serializer.serializedBytes)
    }

    /// Normalizes a host name for certificate lookup and SAN generation.
    /// - Parameter host: Host name or IP address as supplied by the client.
    /// - Returns: The lowercased host with surrounding whitespace and IPv6 brackets removed.
    public static func normalizeHost(_ host: String) -> String {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("[") && value.hasSuffix("]") {
            value = String(value.dropFirst().dropLast())
        }
        return value
    }

    /// Parses a host as an IPv4 or IPv6 address.
    /// - Parameter host: Host string to parse.
    /// - Returns: The address bytes, or `nil` when the host is not an IP literal.
    static func ipAddressBytes(_ host: String) -> [UInt8]? {
        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            return withUnsafeBytes(of: &ipv4) { Array($0) }
        }
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            return withUnsafeBytes(of: &ipv6) { Array($0) }
        }
        return nil
    }
}
