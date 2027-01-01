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
    public static let shared = CertificateAuthority()
    public static let keyTag = "com.trafficlens.root-ca.key"
    public static let certificateLabel = "TrafficLens Root CA"
    public static let commonName = "TrafficLens Root CA"

    private let keychain: KeychainStore
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var caCertificate: Certificate?
        var caInfo: CertificateInfo?
        var caPrivateKey: Certificate.PrivateKey?
        var hostKey: P256.Signing.PrivateKey?
        var hostCertificates: [String: HostCertificate] = [:]
    }

    public init(keychain: KeychainStore = .login) {
        self.keychain = keychain
    }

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

    private func ensureHostKey() throws -> P256.Signing.PrivateKey {
        if let key = state.withLock({ $0.hostKey }) {
            return key
        }
        let key = P256.Signing.PrivateKey()
        state.withLock { $0.hostKey = key }
        return key
    }

    public func exportPEM() throws -> String {
        try ensureCA().pem
    }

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

    static func derBytes(of certificate: Certificate) throws -> Data {
        var serializer = DER.Serializer()
        try serializer.serialize(certificate)
        return Data(serializer.serializedBytes)
    }

    public static func normalizeHost(_ host: String) -> String {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("[") && value.hasSuffix("]") {
            value = String(value.dropFirst().dropLast())
        }
        return value
    }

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
