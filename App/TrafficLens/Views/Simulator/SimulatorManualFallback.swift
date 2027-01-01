//
//  SimulatorManualFallback.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// Instructions and an export button for installing the certificate in a
/// Simulator by hand when automatic preparation is not possible.
struct SimulatorManualFallback: View {
    /// Shared app model used to export the certificate.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Manual fallback")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Export the certificate, drag it onto the Simulator, install the profile, then enable it under Settings > General > About > Certificate Trust Settings.")
                .font(.caption)
            Button("Export Certificate (PEM)") {
                model.exportCertificate(format: .pem)
            }
        }
    }
}
