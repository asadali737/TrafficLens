//
//  CertificateExporter.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Converts and writes certificates in PEM and DER formats.
public enum CertificateExporter {
    /// Wraps DER certificate bytes in a PEM envelope.
    /// - Parameter der: DER-encoded certificate bytes.
    /// - Returns: PEM text with 64-character base64 lines.
    public static func pemString(der: Data) -> String {
        let base64 = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN CERTIFICATE-----\n\(base64)\n-----END CERTIFICATE-----\n"
    }

    /// Writes a certificate to disk in PEM format.
    /// - Parameters:
    ///   - der: DER-encoded certificate bytes.
    ///   - url: Destination file URL.
    /// - Throws: An error when the file cannot be written.
    public static func writePEM(der: Data, to url: URL) throws {
        try pemString(der: der).write(to: url, atomically: true, encoding: .utf8)
    }

    /// Writes a certificate to disk in DER format.
    /// - Parameters:
    ///   - der: DER-encoded certificate bytes.
    ///   - url: Destination file URL.
    /// - Throws: An error when the file cannot be written.
    public static func writeDER(der: Data, to url: URL) throws {
        try der.write(to: url, options: .atomic)
    }
}
