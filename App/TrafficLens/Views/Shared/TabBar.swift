//
//  TabBar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

protocol InspectorTab: Hashable, Identifiable, CaseIterable {
    var title: String { get }
}

struct TabBar<Tab: InspectorTab>: View {
    let items: [Tab]
    @Binding var selection: Tab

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
