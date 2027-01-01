//
//  CertificateAutomaticTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// Tab that installs the root certificate into the System keychain and trusts it.
struct CertificateAutomaticTab: View {
    /// Shared app model providing certificate actions and status.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Install the certificate in the System keychain and trust it as a root. macOS asks for an administrator password.")
                .font(.callout)
            Button {
                Task { await model.installAndTrust() }
            } label: {
                Label("Install & Trust", systemImage: "checkmark.shield")
            }
            .keyboardShortcut(.defaultAction)
            .disabled(model.certificateStatus == .trusted)

            Text("Equivalent command:")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("""
            sudo security add-trusted-cert -d -r trustRoot \\
              -k /Library/Keychains/System.keychain /path/to/trafficlens-ca.pem
            """)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(.rect(cornerRadius: 6))

            Text("If you cancel the password prompt, nothing changes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }
}
