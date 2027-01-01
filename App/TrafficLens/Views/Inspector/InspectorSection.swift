//
//  InspectorSection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Titled group of inspector rows.
struct InspectorSection<Content: View>: View {
    /// Section heading shown above the content.
    let title: String
    /// Rows displayed inside the section.
    @ViewBuilder let content: Content

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
    }
}
