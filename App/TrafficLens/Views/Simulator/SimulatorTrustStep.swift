//
//  SimulatorTrustStep.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// The first step of the Simulator window: confirm the certificate is trusted
/// on this Mac before preparing Simulators.
struct SimulatorTrustStep: View {
    /// Shared app model that reports the certificate trust status.
    @Environment(AppModel.self) private var model
    /// Opens the certificate window when the certificate still needs trusting.
    @Environment(\.openWindow) private var openWindow

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Certificate status:")
                    .font(.callout)
                Text(model.certificateStatus.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(model.certificateStatus == .trusted ? .green : .orange)
            }
            if model.certificateStatus != .trusted {
                Text("The Simulator only trusts the certificate after it is trusted on this Mac. Install and trust it first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    openWindow(id: "certificate")
                } label: {
                    Label("Open Certificate Window", systemImage: "checkmark.shield")
                }
            }
        }
    }
}
