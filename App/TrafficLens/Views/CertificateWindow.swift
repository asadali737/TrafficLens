import SwiftUI
import AppKit
import CertificateKit

enum CertificateTab: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
}

struct CertificateWindow: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: CertificateTab = .automatic
    @State private var showResetConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            Picker("", selection: $tab) {
                Text("Automatic").tag(CertificateTab.automatic)
                Text("Manual").tag(CertificateTab.manual)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            Divider()
            ScrollView {
                switch tab {
                case .automatic:
                    automaticTab
                case .manual:
                    manualTab
                }
            }
            Divider()
            footer
        }
        .frame(minWidth: 640, minHeight: 540)
        .onAppear {
            model.createCertificateIfNeeded()
        }
        .alert("Reset all certificates?", isPresented: $showResetConfirmation) {
            Button("Reset", role: .destructive) {
                Task { await model.resetCertificates() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes trust, deletes the certificate and private key, and requires reinstalling the certificate on every Simulator.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TrafficLens Root CA")
                    .font(.title3.weight(.semibold))
                Spacer()
                statusBadge
            }
            if let info = model.certificateInfo {
                infoRow("Name", info.commonName)
                infoRow("Fingerprint (SHA-256)", info.formattedFingerprint, monospaced: true)
                infoRow("Expires", Formatters.dateTime(info.notAfter))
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

    private var statusBadge: some View {
        let color: Color
        switch model.certificateStatus {
        case .trusted: color = .green
        case .notTrusted: color = .orange
        case .expired: color = .red
        case .notCreated: color = .secondary
        }
        return Text(model.certificateStatus.title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func infoRow(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .font(monospaced ? .system(.caption, design: .monospaced) : .caption)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private var automaticTab: some View {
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
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Text("If you cancel the password prompt, nothing changes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private var manualTab: some View {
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
                step(1, "Open Keychain Access and select the login keychain.")
                step(2, "Find “TrafficLens Root CA” in the Certificates list.")
                step(3, "Double-click it, expand Trust, and set “When using this certificate” to “Always Trust”.")
                step(4, "Close the window and enter your password when asked.")
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Button {
                openKeychainAccess()
            } label: {
                Label("Open Keychain Access", systemImage: "key")
            }
        }
        .padding(16)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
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

    private func openKeychainAccess() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Keychain Access.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
