//
//  CertificateTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

enum CertificateTab: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
}
