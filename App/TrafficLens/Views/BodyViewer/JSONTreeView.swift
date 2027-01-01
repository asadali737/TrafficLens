//
//  JSONTreeView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Displays a JSON payload as an expandable outline, or a placeholder when the
/// data cannot be parsed.
struct JSONTreeView: View {
    /// Raw JSON bytes to display.
    let data: Data

    /// The view's content.
    var body: some View {
        if let nodes = JSONNode.parse(data) {
            List {
                OutlineGroup(nodes, children: \.children) { node in
                    HStack(spacing: 6) {
                        if let key = node.key {
                            Text(key).foregroundStyle(.secondary)
                        }
                        if let value = node.value {
                            Text(value).font(.system(.caption, design: .monospaced))
                        }
                    }
                }
            }
            .listStyle(.plain)
        } else {
            ContentUnavailableView("Invalid JSON", systemImage: "exclamationmark.triangle")
        }
    }
}
