//
//  CertificateExporter.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

public enum CertificateExporter {
    public static func pemString(der: Data) -> String {
        let base64 = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN CERTIFICATE-----\n\(base64)\n-----END CERTIFICATE-----\n"
    }

    public static func writePEM(der: Data, to url: URL) throws {
        try pemString(der: der).write(to: url, atomically: true, encoding: .utf8)
    }

    public static func writeDER(der: Data, to url: URL) throws {
        try der.write(to: url, options: .atomic)
    }
}
