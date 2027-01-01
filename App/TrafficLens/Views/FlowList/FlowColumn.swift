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
    /// Flow identifier column.
    case id
    /// Lifecycle state indicator column.
    case state
    /// Request URL column.
    case url
    /// Client app name column.
    case client
    /// HTTP method column.
    case method
    /// Response status code column.
    case status
    /// Applied Map Local rule column.
    case rule
    /// Request start time column.
    case start
    /// Elapsed duration column.
    case duration
    /// Request body size column.
    case reqSize
    /// Response body size column.
    case respSize
    /// Only the Saved API list shows this column.
    case savedAt

    /// Columns shared by both lists, in display order.
    static let flowColumns: [FlowColumn] = [.id, .state, .url, .client, .method, .status, .rule, .start, .duration, .reqSize, .respSize]

    /// Stable identifier of the column, matching its raw value.
    var id: String { rawValue }

    /// Column header text.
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

    /// Default column width in points.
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

    /// Smallest width the column can be resized to, in points.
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

    /// Text alignment used for the column's cells.
    var alignment: NSTextAlignment {
        switch self {
        case .id, .status, .duration, .reqSize, .respSize: return .right
        case .state: return .center
        default: return .left
        }
    }
}
