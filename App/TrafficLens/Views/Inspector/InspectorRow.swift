//
//  InspectorRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// A label/value row used by the inspector panes.
struct InspectorRow: View {
    /// Text shown in the leading label column.
    let label: String
    /// Text shown in the trailing value column.
    let value: String
    /// Width of the label column, in points.
    var labelWidth: CGFloat = 100

    /// The view's content.
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .leading)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
