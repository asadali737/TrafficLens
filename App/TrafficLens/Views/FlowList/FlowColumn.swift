//
//  FlowColumn.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit
import FlowStore

/// Column layout shared by the live flow list and the Saved API list so both
/// stay in step.
enum FlowColumn: String, CaseIterable, Identifiable {
    case id
    case state
    case url
    case client
    case method
    case status
    case rule
    case start
    case duration
    case reqSize
    case respSize
    /// Only the Saved API list shows this column.
    case savedAt

    /// Columns shared by both lists, in display order.
    static let flowColumns: [FlowColumn] = [.id, .state, .url, .client, .method, .status, .rule, .start, .duration, .reqSize, .respSize]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .id: return "ID"
        case .state: return ""
        case .url: return "URL"
        case .client: return "Client"
        case .method: return "Method"
        case .status: return "Status"
        case .rule: return "Rule"
        case .start: return "Start"
        case .duration: return "Duration"
        case .reqSize: return "Req Size"
        case .respSize: return "Resp Size"
        case .savedAt: return "Saved"
        }
    }

    var width: CGFloat {
        switch self {
        case .id: return 44
        case .state: return 24
        case .url: return 320
        case .client: return 100
        case .method: return 64
        case .status: return 56
        case .rule: return 130
        case .start: return 92
        case .duration: return 72
        case .reqSize: return 72
        case .respSize: return 72
        case .savedAt: return 150
        }
    }

    var minWidth: CGFloat {
        switch self {
        case .id: return 36
        case .state: return 24
        case .url: return 160
        case .client: return 60
        case .method: return 50
        case .status: return 44
        case .rule: return 60
        case .start: return 80
        case .duration: return 60
        case .reqSize: return 60
        case .respSize: return 60
        case .savedAt: return 120
        }
    }

    var alignment: NSTextAlignment {
        switch self {
        case .id, .status, .duration, .reqSize, .respSize: return .right
        case .state: return .center
        default: return .left
        }
    }
}
