//
//  CertificateModelsTests.swift
//  CertificateKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
@testable import CertificateKit

extension Tag {
    /// Marks tests that exercise boundary or fallback behaviour.
    @Tag static var edgeCase: Self
}

/// Builds certificate metadata with sensible defaults for model tests.
/// - Parameters:
///   - commonName: Subject common name.
///   - fingerprint: Uppercase hexadecimal SHA-256 fingerprint.
///   - notBefore: Start of the validity period.
///   - notAfter: End of the validity period.
///   - derBytes: DER-encoded certificate bytes.
///   - pem: PEM-encoded certificate text.
/// - Returns: Metadata describing a certificate.
private func makeInfo(
    commonName: String = "TrafficLens Root CA",
    fingerprint: String = "AABBCC",
    notBefore: Date = Date().addingTimeInterval(-3600),
    notAfter: Date = Date().addingTimeInterval(3600),
    derBytes: Data = Data([0x30, 0x82, 0x01, 0x00]),
    pem: String = "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n"
) -> CertificateInfo {
    CertificateInfo(
        commonName: commonName,
        fingerprintSHA256: fingerprint,
        notBefore: notBefore,
        notAfter: notAfter,
        derBytes: derBytes,
        pem: pem
    )
}

/// A status paired with its expected display title.
struct CertificateStatusTitleCase: Sendable {
    let status: CertificateStatus
    let title: String
}

/// An error paired with its expected localized description.
struct CertificateErrorDescriptionCase: Sendable {
    let error: CertificateKitError
    let expected: String
}

/// Tests for certificate metadata, status labels, and error descriptions.
struct CertificateModelsTests {
    @Test(arguments: [
        ("AABBCC", "AA:BB:CC"),
        ("00", "00"),
        ("", ""),
        ("AABBCCDDEEFF", "AA:BB:CC:DD:EE:FF")
    ])
    func fingerprintIsGroupedInPairs(_ fingerprint: String, _ expected: String) {
        let info = makeInfo(fingerprint: fingerprint)
        #expect(info.formattedFingerprint == expected, "Unexpected grouping for \(fingerprint)")
    }

    @Test(.tags(.edgeCase))
    func oddLengthFingerprintKeepsTrailingNibble() {
        let info = makeInfo(fingerprint: "AABBC")
        #expect(info.formattedFingerprint == "AA:BB:C", "The final odd character must not be dropped")
    }

    @Test(.tags(.edgeCase))
    func singleCharacterFingerprintIsReturnedUnchanged() {
        let info = makeInfo(fingerprint: "F")
        #expect(info.formattedFingerprint == "F")
    }

    @Test func certificateIsExpiredWhenValidityEnded() {
        let info = makeInfo(notAfter: Date().addingTimeInterval(-60))
        #expect(info.isExpired, "A certificate whose notAfter is in the past must be expired")
    }

    @Test func certificateIsNotExpiredWhenValidityRemains() {
        let info = makeInfo(notAfter: Date().addingTimeInterval(3600))
        #expect(info.isExpired == false, "A certificate whose notAfter is in the future must not be expired")
    }

    @Test(arguments: [
        CertificateStatusTitleCase(status: .notCreated, title: "Not created"),
        CertificateStatusTitleCase(status: .notTrusted, title: "Not trusted"),
        CertificateStatusTitleCase(status: .trusted, title: "Installed and trusted"),
        CertificateStatusTitleCase(status: .expired, title: "Expired")
    ])
    func statusTitlesAreUserFacing(_ testCase: CertificateStatusTitleCase) {
        #expect(testCase.status.title == testCase.title)
    }

    @Test(arguments: [
        CertificateErrorDescriptionCase(error: .keychain(-25300, "denied"), expected: "Keychain error -25300: denied"),
        CertificateErrorDescriptionCase(error: .generationFailed("no entropy"), expected: "Could not create the certificate: no entropy"),
        CertificateErrorDescriptionCase(error: .trustCommandFailed("bad trust"), expected: "Could not update trust settings: bad trust"),
        CertificateErrorDescriptionCase(error: .userCancelled, expected: "The administrator prompt was cancelled. Nothing was changed."),
        CertificateErrorDescriptionCase(error: .notCreated, expected: "No TrafficLens root certificate has been created yet."),
        CertificateErrorDescriptionCase(error: .invalidCertificate, expected: "The certificate data is not valid.")
    ])
    func errorDescriptionsAreUserFacing(_ testCase: CertificateErrorDescriptionCase) {
        #expect(testCase.error.errorDescription == testCase.expected)
    }

    @Test func hostCertificateStoresEveryField() {
        let notAfter = Date().addingTimeInterval(86_400)
        let certificate = HostCertificate(
            host: "example.com",
            certificateDER: Data([0x30, 0x82]),
            certificatePEM: "-----BEGIN CERTIFICATE-----\nLEAF\n-----END CERTIFICATE-----\n",
            privateKeyPEM: "-----BEGIN PRIVATE KEY-----\nKEY\n-----END PRIVATE KEY-----\n",
            notAfter: notAfter
        )
        #expect(certificate.host == "example.com")
        #expect(certificate.certificateDER == Data([0x30, 0x82]))
        #expect(certificate.certificatePEM.contains("LEAF"))
        #expect(certificate.privateKeyPEM.contains("KEY"))
        #expect(certificate.notAfter == notAfter)
    }

    @Test func certificateInfoStoresEveryField() {
        let notBefore = Date().addingTimeInterval(-120)
        let notAfter = Date().addingTimeInterval(120)
        let info = makeInfo(
            commonName: "Custom CA",
            fingerprint: "DEADBEEF",
            notBefore: notBefore,
            notAfter: notAfter,
            derBytes: Data([0x01, 0x02]),
            pem: "PEM"
        )
        #expect(info.commonName == "Custom CA")
        #expect(info.fingerprintSHA256 == "DEADBEEF")
        #expect(info.notBefore == notBefore)
        #expect(info.notAfter == notAfter)
        #expect(info.derBytes == Data([0x01, 0x02]))
        #expect(info.pem == "PEM")
    }
}
