//
//  SimulatorRebootStep.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

/// The third step of the Simulator window: restart the selected Simulators so
/// they pick up the installed certificate.
struct SimulatorRebootStep: View {
    /// Shared app model that tracks the selection and runs the reboot task.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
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
}
