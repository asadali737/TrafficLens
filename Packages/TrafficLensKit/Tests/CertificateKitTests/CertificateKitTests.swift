//
//  CertificateKitTests.swift
//  CertificateKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import Security
import X509
import SwiftASN1
@testable import CertificateKit

final class CertificateKitTests: XCTestCase {
    private var keychainPath: String!
    private var keychain: SecKeychain?

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLensTests-\(UUID().uuidString).keychain")
            .path
        let password = "trafficlens-test"
        var created: SecKeychain?
        let status = password.withCString { pointer in
            SecKeychainCreate(path, UInt32(strlen(pointer)), pointer, false, nil, &created)
        }
        guard status == errSecSuccess, let created else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        keychainPath = path
        keychain = created
    }

    override func tearDownWithError() throws {
        if let keychain {
            SecKeychainDelete(keychain)
        }
        if let keychainPath {
            try? FileManager.default.removeItem(atPath: keychainPath)
        }
    }

    private func makeAuthority() -> CertificateAuthority {
        CertificateAuthority(keychain: KeychainStore(keychainPath: keychainPath))
    }

    private func parse(_ der: Data) throws -> Certificate {
        try Certificate(derEncoded: Array(der))
    }

    func testGenerateCAAndHostCertificate() throws {
        let authority = makeAuthority()
        let info = try authority.ensureCA()
        XCTAssertEqual(info.commonName, "TrafficLens Root CA")
        XCTAssertGreaterThan(info.notAfter, Date())
        XCTAssertFalse(info.derBytes.isEmpty)
        XCTAssertTrue(info.pem.contains("-----BEGIN CERTIFICATE-----"))
        XCTAssertEqual(info.fingerprintSHA256.count, 64)

        let caCert = try parse(info.derBytes)
        XCTAssertEqual(caCert.version, .v3)
        XCTAssertEqual(caCert.issuer, caCert.subject)
        XCTAssertTrue(caCert.publicKey.isValidSignature(caCert.signature, for: caCert))

        let basicConstraints = try XCTUnwrap(caCert.extensions.basicConstraints)
        guard case .isCertificateAuthority(let maxPathLength) = basicConstraints else {
            return XCTFail("CA certificate must have the CA flag")
        }
        XCTAssertEqual(maxPathLength, 0)

        let keyUsage = try XCTUnwrap(caCert.extensions.keyUsage)
        XCTAssertTrue(keyUsage.keyCertSign)
        XCTAssertTrue(keyUsage.cRLSign)
        XCTAssertFalse(keyUsage.digitalSignature)
        XCTAssertFalse(keyUsage.keyEncipherment)
        XCTAssertFalse(keyUsage.dataEncipherment)
        XCTAssertFalse(keyUsage.keyAgreement)

        // Host certificate
        let host = try authority.hostCertificate(for: "example.com")
        let hostCert = try parse(host.certificateDER)
        XCTAssertEqual(hostCert.issuer, caCert.subject)
        XCTAssertTrue(caCert.publicKey.isValidSignature(hostCert.signature, for: hostCert))
        XCTAssertEqual(hostCert.subject.description.contains("example.com"), true)

        let san = try XCTUnwrap(hostCert.extensions.subjectAlternativeNames)
        let names = Array(san)
        XCTAssertTrue(names.contains { name in
            if case .dnsName(let value) = name { return value == "example.com" }
            return false
        })

        let eku = try XCTUnwrap(hostCert.extensions.extendedKeyUsage)
        XCTAssertTrue(Array(eku).contains(.serverAuth))

        let validity = hostCert.notValidAfter.timeIntervalSince(hostCert.notValidBefore)
        XCTAssertLessThan(validity, 825 * 24 * 60 * 60)
        XCTAssertGreaterThan(validity, 800 * 24 * 60 * 60)

        // The host private key matches the host certificate public key.
        let hostKey = try Certificate.PrivateKey(pemEncoded: host.privateKeyPEM)
        XCTAssertEqual(hostKey.publicKey, hostCert.publicKey)

        // Cached on second call.
        let cached = try authority.hostCertificate(for: "example.com")
        XCTAssertEqual(cached.certificateDER, host.certificateDER)

        // IP address SAN.
        let ipHost = try authority.hostCertificate(for: "127.0.0.1")
        let ipCert = try parse(ipHost.certificateDER)
        let ipSAN = try XCTUnwrap(ipCert.extensions.subjectAlternativeNames)
        XCTAssertTrue(Array(ipSAN).contains { name in
            if case .ipAddress(let octets) = name {
                return Array(octets.bytes) == [127, 0, 0, 1]
            }
            return false
        })
    }

    func testKeychainPersistence() throws {
        let first = makeAuthority()
        let info = try first.ensureCA()

        let second = makeAuthority()
        let loaded = try XCTUnwrap(second.loadExisting())
        XCTAssertEqual(loaded.fingerprintSHA256, info.fingerprintSHA256)
        XCTAssertEqual(loaded.derBytes, info.derBytes)

        // A host certificate signed by the reloaded CA verifies against the CA.
        let host = try second.hostCertificate(for: "api.example.com")
        let caCert = try parse(loaded.derBytes)
        let hostCert = try parse(host.certificateDER)
        XCTAssertTrue(caCert.publicKey.isValidSignature(hostCert.signature, for: hostCert))
    }

    func testResetDeletesKeyAndCertificate() throws {
        let authority = makeAuthority()
        _ = try authority.ensureCA()
        XCTAssertNotNil(authority.loadExisting())

        try authority.reset()
        XCTAssertNil(authority.currentInfo())
        XCTAssertNil(authority.loadExisting())

        // A fresh CA can be created after reset.
        let newInfo = try authority.ensureCA()
        XCTAssertEqual(newInfo.commonName, "TrafficLens Root CA")
    }

    func testExportPEMAndDER() throws {
        let authority = makeAuthority()
        let info = try authority.ensureCA()

        let pem = CertificateExporter.pemString(der: info.derBytes)
        XCTAssertTrue(pem.hasPrefix("-----BEGIN CERTIFICATE-----\n"))
        XCTAssertTrue(pem.hasSuffix("-----END CERTIFICATE-----\n"))
        let base64 = pem
            .replacingOccurrences(of: "-----BEGIN CERTIFICATE-----", with: "")
            .replacingOccurrences(of: "-----END CERTIFICATE-----", with: "")
            .replacingOccurrences(of: "\n", with: "")
        XCTAssertEqual(Data(base64Encoded: base64), info.derBytes)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TrafficLensExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let pemURL = directory.appendingPathComponent("ca.pem")
        let derURL = directory.appendingPathComponent("ca.der")
        try CertificateExporter.writePEM(der: info.derBytes, to: pemURL)
        try CertificateExporter.writeDER(der: info.derBytes, to: derURL)
        XCTAssertEqual(try Data(contentsOf: derURL), info.derBytes)
        XCTAssertTrue(try String(contentsOf: pemURL, encoding: .utf8).contains("BEGIN CERTIFICATE"))
    }

    func testKeychainAccessProbe() throws {
        let authority = makeAuthority()
        XCTAssertTrue(authority.hasKeychainAccess())
        _ = try authority.ensureCA()
        XCTAssertTrue(authority.hasKeychainAccess())
        XCTAssertTrue(authority.requestKeychainAccess())
    }

    func testTrustStatus() throws {
        let manager = TrustManager()
        XCTAssertEqual(manager.status(for: nil), .notCreated)

        let authority = makeAuthority()
        let info = try authority.ensureCA()
        // A certificate in a temporary keychain is not trusted by the system.
        XCTAssertEqual(manager.status(for: info), .notTrusted)

        var expired = info
        expired.notAfter = Date().addingTimeInterval(-3600)
        XCTAssertEqual(manager.status(for: expired), .expired)
    }
}
