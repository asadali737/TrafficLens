//
//  CertificateFooterView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// Footer showing certificate messages and the re-check and reset actions.
struct CertificateFooterView: View {
    /// Shared app model providing certificate status and messages.
    @Environment(AppModel.self) private var model
    /// Controls whether the reset confirmation alert is presented.
    @Binding var showResetConfirmation: Bool

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.certificateMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
            }
            if let error = model.certificateError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Re-check") {
                    model.refreshCertificateStatus()
                }
                Spacer()
                Button("Reset all certificates", role: .destructive) {
                    showResetConfirmation = true
                }
            }
        }
        .padding(12)
    }
}
