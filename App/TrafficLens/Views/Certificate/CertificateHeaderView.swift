//
//  CertificateHeaderView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// Header showing the root certificate status, details and export actions.
struct CertificateHeaderView: View {
    /// Shared app model providing certificate details and export actions.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TrafficLens Root CA")
                    .font(.title3.weight(.semibold))
                Spacer()
                CertificateStatusBadge(status: model.certificateStatus)
            }
            if let info = model.certificateInfo {
                CertificateInfoRow(label: "Name", value: info.commonName)
                CertificateInfoRow(label: "Fingerprint (SHA-256)", value: info.formattedFingerprint, monospaced: true)
                CertificateInfoRow(label: "Expires", value: Formatters.dateTime(info.notAfter))
                HStack(spacing: 8) {
                    Button("Export PEM") {
                        model.exportCertificate(format: .pem)
                    }
                    Button("Export DER") {
                        model.exportCertificate(format: .der)
                    }
                }
                .padding(.top, 4)
            } else {
                Text("No certificate has been created yet. Open this window or click Install & Trust to create one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }
}
