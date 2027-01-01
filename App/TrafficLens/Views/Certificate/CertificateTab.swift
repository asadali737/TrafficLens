//
//  CertificateTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Setup mode shown in the certificate window.
enum CertificateTab: String, CaseIterable, Identifiable {
    /// Install and trust the certificate automatically.
    case automatic
    /// Add the certificate to the keychain for manual trust setup.
    case manual

    /// Stable identifier derived from the raw value.
    var id: String { rawValue }
}
