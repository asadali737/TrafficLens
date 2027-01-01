//
//  CertificateModels.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Metadata describing a root CA certificate.
public struct CertificateInfo: Sendable, Equatable {
    /// Subject common name of the certificate.
    public var commonName: String
    /// Uppercase hexadecimal SHA-256 fingerprint of the DER encoding.
    public var fingerprintSHA256: String
    /// Start of the certificate validity period.
    public var notBefore: Date
    /// End of the certificate validity period.
    public var notAfter: Date
    /// DER-encoded certificate bytes.
    public var derBytes: Data
    /// PEM-encoded certificate text.
    public var pem: String

    /// Creates certificate metadata.
    /// - Parameters:
    ///   - commonName: Subject common name.
    ///   - fingerprintSHA256: Uppercase hexadecimal SHA-256 fingerprint.
    ///   - notBefore: Start of the validity period.
    ///   - notAfter: End of the validity period.
    ///   - derBytes: DER-encoded certificate bytes.
    ///   - pem: PEM-encoded certificate text.
    public init(commonName: String, fingerprintSHA256: String, notBefore: Date, notAfter: Date, derBytes: Data, pem: String) {
        self.commonName = commonName
        self.fingerprintSHA256 = fingerprintSHA256
        self.notBefore = notBefore
        self.notAfter = notAfter
        self.derBytes = derBytes
        self.pem = pem
    }

    /// Whether the certificate's validity period has ended.
    public var isExpired: Bool {
        notAfter < Date()
    }

    /// Fingerprint grouped in pairs for display, e.g. `AB:CD:...`.
    public var formattedFingerprint: String {
        stride(from: 0, to: fingerprintSHA256.count, by: 2).map { offset -> String in
            let start = fingerprintSHA256.index(fingerprintSHA256.startIndex, offsetBy: offset)
            let end = fingerprintSHA256.index(start, offsetBy: 2, limitedBy: fingerprintSHA256.endIndex) ?? fingerprintSHA256.endIndex
            return String(fingerprintSHA256[start..<end])
        }.joined(separator: ":")
    }
}

/// Installation and trust state of the root CA certificate.
public enum CertificateStatus: String, Sendable, Equatable {
    /// No root CA has been generated yet.
    case notCreated
    /// The root CA exists but is not trusted.
    case notTrusted
    /// The root CA is installed and trusted.
    case trusted
    /// The root CA exists but its validity period has ended.
    case expired

    /// Human-readable label for the status.
    public var title: String {
        switch self {
        case .notCreated: return "Not created"
        case .notTrusted: return "Not trusted"
        case .trusted: return "Installed and trusted"
        case .expired: return "Expired"
        }
    }
}

/// A generated leaf certificate and private key for a single host.
public struct HostCertificate: Sendable {
    /// Normalized host name the certificate was issued for.
    public var host: String
    /// DER-encoded leaf certificate.
    public var certificateDER: Data
    /// PEM-encoded leaf certificate.
    public var certificatePEM: String
    /// PEM-encoded private key matching the certificate.
    public var privateKeyPEM: String
    /// End of the certificate validity period.
    public var notAfter: Date

    /// Creates a host certificate.
    /// - Parameters:
    ///   - host: Normalized host name.
    ///   - certificateDER: DER-encoded certificate.
    ///   - certificatePEM: PEM-encoded certificate.
    ///   - privateKeyPEM: PEM-encoded private key.
    ///   - notAfter: End of the validity period.
    public init(host: String, certificateDER: Data, certificatePEM: String, privateKeyPEM: String, notAfter: Date) {
        self.host = host
        self.certificateDER = certificateDER
        self.certificatePEM = certificatePEM
        self.privateKeyPEM = privateKeyPEM
        self.notAfter = notAfter
    }
}

/// Errors produced while creating, storing or trusting certificates.
public enum CertificateKitError: Error, LocalizedError, Sendable {
    /// A Security framework call failed with the given status and detail.
    case keychain(OSStatus, String)
    /// Key or certificate generation failed.
    case generationFailed(String)
    /// A `security` command failed.
    case trustCommandFailed(String)
    /// The administrator prompt was dismissed.
    case userCancelled
    /// No root CA has been created yet.
    case notCreated
    /// The supplied certificate data could not be parsed.
    case invalidCertificate

    /// Localized description of the error.
    public var errorDescription: String? {
        switch self {
        case .keychain(let status, let detail):
            return "Keychain error \(status): \(detail)"
        case .generationFailed(let detail):
            return "Could not create the certificate: \(detail)"
        case .trustCommandFailed(let detail):
            return "Could not update trust settings: \(detail)"
        case .userCancelled:
            return "The administrator prompt was cancelled. Nothing was changed."
        case .notCreated:
            return "No TrafficLens root certificate has been created yet."
        case .invalidCertificate:
            return "The certificate data is not valid."
        }
    }
}
