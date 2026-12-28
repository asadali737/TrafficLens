import SwiftUI
import SimulatorKit

struct SimulatorWindow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    stepHeader(1, "Confirm the certificate is trusted on this Mac")
                    macTrustStep
                    Divider()
                    stepHeader(2, "Prepare Simulators")
                    prepareStep
                    Divider()
                    stepHeader(3, "Reboot")
                    rebootStep
                    Divider()
                    manualFallback
                }
                .padding(16)
            }
            Divider()
            footer
        }
        .frame(minWidth: 700, minHeight: 620)
        .onAppear {
            Task { await model.refreshSimulators() }
        }
    }

    private func stepHeader(_ number: Int, _ title: String) -> some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.18))
                .clipShape(Circle())
            Text(title)
                .font(.headline)
        }
    }

    private var macTrustStep: some View {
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

    private var prepareStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.xcrunAvailable {
                Text("xcrun was not found. Install Xcode and choose it under Xcode > Settings > Locations > Command Line Tools.")
                    .font(.callout)
                    .foregroundStyle(.red)
            } else {
                HStack {
                    Text("Select the Simulators to prepare. Shut-down Simulators are booted first.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh") {
                        Task { await model.refreshSimulators() }
                    }
                }
                if model.simulatorDevices.isEmpty {
                    Text("No Simulators were found.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.simulatorDevices) { device in
                            deviceRow(device)
                        }
                    }
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Button {
                    Task { await model.prepareSimulators() }
                } label: {
                    if model.isPreparingSimulators {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Prepare Simulators", systemImage: "square.and.arrow.down")
                    }
                }
                .disabled(model.isPreparingSimulators || model.selectedSimulatorIDs.isEmpty)
            }
        }
    }

    private func deviceRow(_ device: SimulatorDevice) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { model.selectedSimulatorIDs.contains(device.udid) },
                set: { selected in
                    if selected {
                        model.selectedSimulatorIDs.insert(device.udid)
                    } else {
                        model.selectedSimulatorIDs.remove(device.udid)
                    }
                }
            ))
            .labelsHidden()
            .disabled(!device.isAvailable)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.callout)
                Text("\(device.runtime) · \(device.state)\(device.isAvailable ? "" : " · unavailable")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let result = model.simulatorResults[device.udid] {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(result == "Installed" || result == "Rebooted" ? .green : .red)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 260, alignment: .trailing)
            }
        }
    }

    private var rebootStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Rebooting restarts the selected Simulators so they load the certificate.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                Task { await model.rebootSimulators() }
            } label: {
                if model.isRebootingSimulators {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Reboot Selected Simulators", systemImage: "arrow.clockwise")
                }
            }
            .disabled(model.isRebootingSimulators || model.selectedSimulatorIDs.isEmpty)
        }
    }

    private var manualFallback: some View {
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

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let message = model.simulatorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
            if let error = model.simulatorError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            Text("Erasing a Simulator removes the certificate. Run Prepare Simulators again after an erase.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }
}
