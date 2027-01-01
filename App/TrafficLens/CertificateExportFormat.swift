//
//  CertificateExportFormat.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


/// File encoding used when exporting the root certificate.
enum CertificateExportFormat {
    /// Base64 PEM text.
    case pem
    /// Binary DER data.
    case der
}
