//
//  CertificateInfoRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Single labelled certificate detail row.
struct CertificateInfoRow: View {
    /// Caption shown to the left of the value.
    let label: String
    /// Value text shown to the right of the label.
    let value: String
    /// Whether the value is rendered in a monospaced font.
    var monospaced = false

    /// The view's content.
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .font(monospaced ? .system(.caption, design: .monospaced) : .caption)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
