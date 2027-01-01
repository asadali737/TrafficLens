//
//  CertificateModels.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

public struct CertificateInfo: Sendable, Equatable {
    public var commonName: String
    public var fingerprintSHA256: String
    public var notBefore: Date
    public var notAfter: Date
    public var derBytes: Data
    public var pem: String

    public init(commonName: String, fingerprintSHA256: String, notBefore: Date, notAfter: Date, derBytes: Data, pem: String) {
        self.commonName = commonName
        self.fingerprintSHA256 = fingerprintSHA256
        self.notBefore = notBefore
        self.notAfter = notAfter
        self.derBytes = derBytes
        self.pem = pem
    }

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

public enum CertificateStatus: String, Sendable, Equatable {
    case notCreated
    case notTrusted
    case trusted
    case expired

    public var title: String {
        switch self {
        case .notCreated: return "Not created"
        case .notTrusted: return "Not trusted"
        case .trusted: return "Installed and trusted"
        case .expired: return "Expired"
        }
    }
}

public struct HostCertificate: Sendable {
    public var host: String
    public var certificateDER: Data
    public var certificatePEM: String
    public var privateKeyPEM: String
    public var notAfter: Date

    public init(host: String, certificateDER: Data, certificatePEM: String, privateKeyPEM: String, notAfter: Date) {
        self.host = host
        self.certificateDER = certificateDER
        self.certificatePEM = certificatePEM
        self.privateKeyPEM = privateKeyPEM
        self.notAfter = notAfter
    }
}

public enum CertificateKitError: Error, LocalizedError, Sendable {
    case keychain(OSStatus, String)
    case generationFailed(String)
    case trustCommandFailed(String)
    case userCancelled
    case notCreated
    case invalidCertificate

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
