//
//  CertificateFooterView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

struct CertificateFooterView: View {
    @Environment(AppModel.self) private var model
    @Binding var showResetConfirmation: Bool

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
