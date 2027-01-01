//
//  BodyMode.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

enum BodyMode: String, CaseIterable, Identifiable {
    case pretty
    case tree
    case hex
    case image

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pretty: return "Pretty"
        case .tree: return "Tree"
        case .hex: return "Hex"
        case .image: return "Image"
        }
    }
}
