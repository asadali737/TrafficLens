//
//  SimulatorRebootStep.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

struct SimulatorRebootStep: View {
    @Environment(AppModel.self) private var model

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
