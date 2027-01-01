//
//  TabBar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// A tab that can be shown in an inspector tab bar.
protocol InspectorTab: Hashable, Identifiable, CaseIterable {
    /// Label shown on the tab button.
    var title: String { get }
}

/// Horizontal bar of selectable inspector tabs.
struct TabBar<Tab: InspectorTab>: View {
    /// Tabs to display, in order.
    let items: [Tab]
    /// Currently selected tab.
    @Binding var selection: Tab

    /// The view's content.
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(items) { item in
                    Button(item.title) {
                        selection = item
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(selection == item ? Color.accentColor.opacity(0.2) : Color.clear)
                    .clipShape(.rect(cornerRadius: 4))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }
}
