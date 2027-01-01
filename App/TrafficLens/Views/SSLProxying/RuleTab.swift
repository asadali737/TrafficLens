//
//  RuleTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Rule list shown in the SSL proxying window.
enum RuleTab: String, CaseIterable, Identifiable {
    /// Domains or apps that should be decrypted.
    case include
    /// Domains or apps that should never be decrypted.
    case exclude

    /// Stable identifier derived from the raw value.
    var id: String { rawValue }
}
