//
//  InspectorLayout.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


enum InspectorLayout: String, CaseIterable, Identifiable {
    case horizontal
    case vertical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: return "Side by Side"
        case .vertical: return "Stacked"
        }
    }

    var symbol: String {
        switch self {
        case .horizontal: return "rectangle.split.2x1"
        case .vertical: return "rectangle.split.1x2"
        }
    }
}
