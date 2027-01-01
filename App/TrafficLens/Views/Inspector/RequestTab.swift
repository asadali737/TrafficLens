//
//  RequestTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

enum RequestTab: String, CaseIterable, Identifiable, InspectorTab {
    case header
    case query
    case cookies
    case auth
    case body
    case raw
    case summary

    var id: String { rawValue }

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
