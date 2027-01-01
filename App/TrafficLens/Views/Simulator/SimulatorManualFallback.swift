//
//  SimulatorManualFallback.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

struct SimulatorManualFallback: View {
    @Environment(AppModel.self) private var model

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
