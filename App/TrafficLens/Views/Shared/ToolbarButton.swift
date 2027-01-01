//
//  ToolbarButton.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Compact toolbar button with an icon, title and active highlight.
struct ToolbarButton: View {
    /// Button title.
    let title: String
    /// SF Symbol shown next to the title.
    let systemImage: String
    /// Whether the button is shown in its active state.
    var isActive: Bool = false
    /// Tooltip text shown on hover.
    let help: String
    /// Action performed when the button is clicked.
    let action: () -> Void
    /// Whether the button is currently enabled.
    @Environment(\.isEnabled) private var isEnabled

    /// The view's content.
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 8)
                .frame(minHeight: 28)
                .background(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
                .clipShape(.rect(cornerRadius: 6))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
