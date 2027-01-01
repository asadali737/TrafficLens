//
//  RulesWarningBanner.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Inline warning banner with an icon and message.
struct RulesWarningBanner: View {
    /// Warning text to display.
    let message: String

    /// The view's content.
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
            Spacer()
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 6))
    }
}
