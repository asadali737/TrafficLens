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
    /// Current appearance, used to pick light or dark syntax colors.
    @Environment(\.colorScheme) private var colorScheme

    /// The view's content.
    var body: some View {
        if let nodes = JSONNode.parse(data) {
            List {
                OutlineGroup(nodes, children: \.children) { node in
                    HStack(spacing: 6) {
                        if let key = node.key {
                            Text(key)
                                .foregroundStyle(theme.swiftUIColor(for: node.keyKind ?? .key, isDark: isDark))
                            Text(":")
                                .foregroundStyle(theme.swiftUIColor(for: .punctuation, isDark: isDark))
                        }
                        if let value = node.value {
                            Text(value)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(theme.swiftUIColor(for: node.valueKind ?? .string, isDark: isDark))
                        }
                    }
                }
            }
            .listStyle(.plain)
        } else {
            ContentUnavailableView("Invalid JSON", systemImage: "exclamationmark.triangle")
        }
    }

    /// Shared syntax theme.
    private var theme: SyntaxTheme { .shared }

    /// Whether dark appearance is active.
    private var isDark: Bool { colorScheme == .dark }
}
