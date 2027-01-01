//
//  JSONTreeView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

struct JSONTreeView: View {
    let data: Data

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
