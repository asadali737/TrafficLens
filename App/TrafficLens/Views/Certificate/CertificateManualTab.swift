//
//  CertificateManualTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit
import CertificateKit

/// Tab that adds the certificate to the login keychain for manual trust setup.
struct CertificateManualTab: View {
    /// Shared app model providing certificate actions.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add the certificate to your login keychain without trusting it, then set Always Trust in Keychain Access.")
                .font(.callout)
            Button {
                Task { await model.addToKeychainWithoutTrust() }
            } label: {
                Label("Generate and Add", systemImage: "plus.circle")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Steps in Keychain Access")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                CertificateStepRow(number: 1, text: "Open Keychain Access and select the login keychain.")
                CertificateStepRow(number: 2, text: "Find “TrafficLens Root CA” in the Certificates list.")
                CertificateStepRow(number: 3, text: "Double-click it, expand Trust, and set “When using this certificate” to “Always Trust”.")
                CertificateStepRow(number: 4, text: "Close the window and enter your password when asked.")
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(.rect(cornerRadius: 6))

            Button {
                openKeychainAccess()
            } label: {
                Label("Open Keychain Access", systemImage: "key")
            }
        }
        .padding(16)
    }

    /// Opens the system Keychain Access app.
    private func openKeychainAccess() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Keychain Access.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
