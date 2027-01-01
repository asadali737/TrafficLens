//
//  JSONTreeView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SyntaxKit

/// Displays a JSON payload as an expandable outline, or a placeholder when the
/// data cannot be parsed.
struct JSONTreeView: View {
    /// Raw JSON bytes to display.
    let data: Data

    /// The view's content.
    var body: some View {
        if let nodes = JSONNode.parse(data) {
            List {
                ForEach(nodes) { node in
                    JSONTreeRow(node: node)
                }
            }
            .listStyle(.plain)
        } else {
            ContentUnavailableView("Invalid JSON", systemImage: "exclamationmark.triangle")
        }
    }
}

/// A single row in the JSON outline, expanded by default.
private struct JSONTreeRow: View {
    /// Node to render.
    let node: JSONNode
    /// Current appearance, used to pick light or dark syntax colors.
    @Environment(\.colorScheme) private var colorScheme
    /// Whether this node's children are visible.
    @State private var isExpanded = true

    /// The view's content.
    var body: some View {
        if let children = node.children {
            DisclosureGroup(isExpanded: $isExpanded) {
                ForEach(children) { child in
                    JSONTreeRow(node: child)
                }
            } label: {
                label
            }
        } else {
            label
        }
    }

    /// Key, separator, and value text for the node.
    private var label: some View {
        HStack(spacing: 6) {
            if let key = node.key {
                Text(key)
                    .foregroundStyle(theme.swiftUIColor(for: node.keyKind ?? .key, isDark: isDark))
                if node.keyKind == .key {
                    Text(":")
                        .foregroundStyle(theme.swiftUIColor(for: .punctuation, isDark: isDark))
                }
            }
            if let value = node.value {
                Text(value)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(theme.swiftUIColor(for: node.valueKind ?? .string, isDark: isDark))
            }
        }
    }

    /// Shared syntax theme.
    private var theme: SyntaxTheme { .shared }

    /// Whether dark appearance is active.
    private var isDark: Bool { colorScheme == .dark }
}
