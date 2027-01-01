//
//  ResponseTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Tabs available in the response pane.
enum ResponseTab: String, CaseIterable, Identifiable, InspectorTab {
    /// Response headers.
    case header
    /// Cookies set by the response.
    case setCookie
    /// Response body viewer.
    case body
    /// Raw response text.
    case raw

    /// Stable identifier derived from the raw value.
    var id: String { rawValue }

    /// Tab label shown in the tab bar.
    var title: String {
        switch self {
        case .header: return "Header"
        case .setCookie: return "Set-Cookie"
        case .body: return "Body"
        case .raw: return "Raw"
        }
    }
}
