//
//  CertificateAuthorityTests.swift
//  CertificateKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Security
import Testing
import X509
@testable import CertificateKit

/// Tests for root CA export, host normalization, and keychain error paths.
struct CertificateAuthorityTests {
    @Test func exportPEMReturnsTheRootCertificate() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let pem = try authority.exportPEM()
        #expect(pem.hasPrefix("-----BEGIN CERTIFICATE-----"), "Exported PEM must carry the certificate header")
        #expect(pem.contains("-----END CERTIFICATE-----"), "Exported PEM must carry the certificate footer")
        #expect(pem == authority.currentInfo()?.pem, "Export must match the cached certificate")
    }

    @Test func exportDERReturnsTheRootCertificateBytes() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let der = try authority.exportDER()
        #expect(der.isEmpty == false, "Exported DER must not be empty")
        let certificate = try Certificate(derEncoded: Array(der))
        #expect(certificate.subject.description.contains("TrafficLens Root CA"))
        #expect(der == authority.currentInfo()?.derBytes, "Export must match the cached certificate")
    }

    @Test func exportReusesTheExistingCertificate() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let first = try authority.exportDER()
        let second = try authority.exportDER()
        #expect(first == second, "Repeated exports must return the same certificate")
    }

    @Test func loadExistingReturnsNilWhenKeychainCannotBeOpened() {
        let authority = CertificateAuthority(keychain: KeychainStore(keychainPath: "/nonexistent/TrafficLens.keychain"))
        let info = authority.loadExisting()
        #expect(info == nil, "An unreadable keychain must not surface an error")
    }

    @Test func addCertificateRejectsInvalidDER() throws {
        let keychain = try CertificateKitTestKeychain()
        let error = try #require(throws: CertificateKitError.self) {
            try keychain.store.addCertificate(der: Data("not a certificate".utf8), label: "Invalid")
        }
        #expect(error.errorDescription == "The certificate data is not valid.")
    }

    @Test func addCertificateStoresValidDERInTemporaryKeychain() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let info = try authority.ensureCA()
        let certificate = try keychain.store.addCertificate(der: info.derBytes, label: "Duplicate Label")
        let summary = SecCertificateCopySubjectSummary(certificate) as String?
        #expect(summary == "TrafficLens Root CA", "The added certificate must be the generated root CA")
    }

    @Test func addCertificateAcceptsDuplicateLabel() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let info = try authority.ensureCA()
        let certificate = try keychain.store.addCertificate(der: info.derBytes, label: CertificateAuthority.certificateLabel)
        let summary = SecCertificateCopySubjectSummary(certificate) as String?
        #expect(summary == "TrafficLens Root CA", "Re-adding the stored certificate must not throw")
    }

    @Test func addKeyStoresAPrivateKeyInTemporaryKeychain() throws {
        let keychain = try CertificateKitTestKeychain()
        let key = try keychain.store.addKey(tag: "com.trafficlens.test.key", label: "Test Key")
        let loaded = try keychain.store.loadKey(tag: "com.trafficlens.test.key")
        #expect(loaded != nil, "A generated key must be readable from the temporary keychain")
        #expect(SecKeyGetBlockSize(key) > 0, "The generated key must be a usable P-256 key")
    }

    @Test func deleteKeyAndCertificateIgnoreMissingItems() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let info = try authority.ensureCA()
        try keychain.store.deleteCertificate(label: CertificateAuthority.certificateLabel)
        let loaded = try keychain.store.loadCertificate(label: CertificateAuthority.certificateLabel)
        #expect(loaded == nil, "A deleted certificate must no longer be readable")
        #expect(info.derBytes.isEmpty == false, "The generated CA must have DER bytes")
    }

    @Test func loadCertificateReturnsNilForUnknownLabel() throws {
        let keychain = try CertificateKitTestKeychain()
        let certificate = try keychain.store.loadCertificate(label: "Missing")
        #expect(certificate == nil)
    }

    @Test func loadKeyReturnsNilForUnknownTag() throws {
        let keychain = try CertificateKitTestKeychain()
        let key = try keychain.store.loadKey(tag: "com.trafficlens.missing")
        #expect(key == nil)
    }

    @Test func deleteMissingKeyAndCertificateDoesNotThrow() throws {
        let keychain = try CertificateKitTestKeychain()
        try keychain.store.deleteKey(tag: "com.trafficlens.missing")
        try keychain.store.deleteCertificate(label: "Missing")
    }

    @Test(arguments: [
        ("Example.COM", "example.com"),
        ("  example.com  ", "example.com"),
        ("[::1]", "::1"),
        ("[2001:DB8::1]", "2001:db8::1"),
        ("127.0.0.1", "127.0.0.1")
    ])
    func normalizeHostLowercasesAndStripsBrackets(_ input: String, _ expected: String) {
        #expect(CertificateAuthority.normalizeHost(input) == expected)
    }

    @Test func ipAddressBytesParsesIPv4AndIPv6() {
        #expect(CertificateAuthority.ipAddressBytes("127.0.0.1") == [127, 0, 0, 1])
        #expect(CertificateAuthority.ipAddressBytes("::1") == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        #expect(CertificateAuthority.ipAddressBytes("example.com") == nil)
    }

    @Test func hostCertificateUsesIPv6SANForIPv6Literal() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let host = try authority.hostCertificate(for: "[::1]")
        #expect(host.host == "::1")
        let certificate = try Certificate(derEncoded: Array(host.certificateDER))
        let san = try #require(try certificate.extensions.subjectAlternativeNames)
        let hasIPv6 = Array(san).contains { name in
            if case .ipAddress(let octets) = name {
                return Array(octets.bytes) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
            }
            return false
        }
        #expect(hasIPv6, "An IPv6 literal must produce an IP address SAN")
    }
}
