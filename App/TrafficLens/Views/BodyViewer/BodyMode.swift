//
//  BodyMode.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// The presentation mode offered by the body viewer.
enum BodyMode: String, CaseIterable, Identifiable {
    /// Formatted text view.
    case pretty
    /// Expandable JSON outline.
    case tree
    /// Hexadecimal byte dump.
    case hex
    /// Rendered image preview.
    case image

    /// Stable identifier derived from the raw value.
    var id: String { rawValue }

    /// Label shown for the mode in the toolbar picker.
    var title: String {
        switch self {
        case .pretty: return "Pretty"
        case .tree: return "Tree"
        case .hex: return "Hex"
        case .image: return "Image"
        }
    }
}
