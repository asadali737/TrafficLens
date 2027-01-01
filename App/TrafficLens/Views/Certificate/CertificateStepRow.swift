//
//  CertificateStepRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Numbered instruction row used in the manual setup steps.
struct CertificateStepRow: View {
    /// Step number shown before the text.
    let number: Int
    /// Instruction text for the step.
    let text: String

    /// The view's content.
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
            Spacer(minLength: 0)
        }
    }
}
