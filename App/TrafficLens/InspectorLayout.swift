//
//  InspectorLayout.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


/// Arrangement of the flow list and inspector in the main window.
enum InspectorLayout: String, CaseIterable, Identifiable {
    /// Flow list and inspector side by side.
    case horizontal
    /// Inspector stacked below the flow list.
    case vertical

    /// Stable identifier derived from the raw value.
    var id: String { rawValue }

    /// Menu title describing the arrangement.
    var title: String {
        switch self {
        case .horizontal: return "Side by Side"
        case .vertical: return "Stacked"
        }
    }

    /// SF Symbol name representing the arrangement.
    var symbol: String {
        switch self {
        case .horizontal: return "rectangle.split.2x1"
        case .vertical: return "rectangle.split.1x2"
        }
    }
}
