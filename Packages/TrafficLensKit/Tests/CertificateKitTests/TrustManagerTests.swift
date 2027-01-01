//
//  TrustManagerTests.swift
//  CertificateKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Security
import Testing
@testable import CertificateKit

/// A temporary keychain file that is deleted when the test finishes.
final class CertificateKitTestKeychain {
    /// Filesystem path of the keychain file.
    let path: String
    /// Handle to the opened keychain.
    private let handle: SecKeychain

    /// Creates a fresh temporary keychain.
    /// - Throws: An error when the keychain cannot be created.
    init() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLensTrustTests-\(UUID().uuidString).keychain")
            .path
        let password = "trafficlens-test"
        var created: SecKeychain?
        let status = password.withCString { pointer in
            SecKeychainCreate(path, UInt32(strlen(pointer)), pointer, false, nil, &created)
        }
        guard status == errSecSuccess, let created else {
            throw CertificateKitError.keychain(status, "Could not create a temporary keychain")
        }
        self.path = path
        self.handle = created
    }

    /// A keychain store backed by this temporary keychain.
    var store: KeychainStore {
        KeychainStore(keychainPath: path)
    }

    /// Deletes the keychain and its file.
    deinit {
        SecKeychainDelete(handle)
        try? FileManager.default.removeItem(atPath: path)
    }
}

/// Tests for trust status reporting.
struct TrustManagerTests {
    @Test func statusIsNotCreatedWhenNoCertificateExists() {
        let manager = TrustManager()
        #expect(manager.status(for: nil) == .notCreated)
    }

    @Test func statusIsExpiredWhenValidityEnded() {
        let manager = TrustManager()
        let info = CertificateInfo(
            commonName: "TrafficLens Root CA",
            fingerprintSHA256: "AABB",
            notBefore: Date().addingTimeInterval(-7200),
            notAfter: Date().addingTimeInterval(-3600),
            derBytes: Data([0x30, 0x82, 0x01, 0x00]),
            pem: "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n"
        )
        #expect(manager.status(for: info) == .expired, "An expired certificate must report .expired")
    }

    @Test func statusIsNotTrustedWhenDERIsInvalid() {
        let manager = TrustManager()
        let info = CertificateInfo(
            commonName: "TrafficLens Root CA",
            fingerprintSHA256: "AABB",
            notBefore: Date().addingTimeInterval(-3600),
            notAfter: Date().addingTimeInterval(3600),
            derBytes: Data("not a certificate".utf8),
            pem: "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n"
        )
        #expect(manager.status(for: info) == .notTrusted, "Unparseable DER must report .notTrusted")
    }

    @Test func statusIsNotTrustedForGeneratedCertificateInTemporaryKeychain() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let info = try authority.ensureCA()
        let manager = TrustManager()
        #expect(manager.status(for: info) == .notTrusted, "A certificate in a temporary keychain is not trusted")
    }

    @Test func isTrustedIsFalseForGeneratedCertificate() throws {
        let keychain = try CertificateKitTestKeychain()
        let authority = CertificateAuthority(keychain: keychain.store)
        let info = try authority.ensureCA()
        let certificate = try #require(
            SecCertificateCreateWithData(nil, info.derBytes as CFData),
            "The generated CA must be parseable by the Security framework"
        )
        #expect(TrustManager().isTrusted(certificate) == false, "A freshly generated CA must not be trusted")
    }
}
