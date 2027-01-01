//
//  RequestTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Tabs available in the request pane.
enum RequestTab: String, CaseIterable, Identifiable, InspectorTab {
    /// Request headers.
    case header
    /// URL query parameters.
    case query
    /// Cookies sent with the request.
    case cookies
    /// Parsed `Authorization` header.
    case auth
    /// Request body viewer.
    case body
    /// Raw request text.
    case raw
    /// Timing, size, and connection summary.
    case summary

    /// Stable identifier derived from the raw value.
    var id: String { rawValue }

    /// Tab label shown in the tab bar.
    var title: String {
        switch self {
        case .header: return "Header"
        case .query: return "Query"
        case .cookies: return "Cookies"
        case .auth: return "Auth"
        case .body: return "Body"
        case .raw: return "Raw"
        case .summary: return "Summary"
        }
    }
}
