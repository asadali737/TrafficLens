//
//  ResponseTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

enum ResponseTab: String, CaseIterable, Identifiable, InspectorTab {
    case header
    case setCookie
    case body
    case raw

    var id: String { rawValue }

    var title: String {
        switch self {
        case .header: return "Header"
        case .setCookie: return "Set-Cookie"
        case .body: return "Body"
        case .raw: return "Raw"
        }
    }
}
