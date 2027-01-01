//
//  SimulatorPrepareStep.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

/// The second step of the Simulator window: pick Simulators and install the
/// certificate into each of them.
struct SimulatorPrepareStep: View {
    /// Shared app model that lists Simulators and runs the prepare task.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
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
                            SimulatorDeviceRow(
                                device: device,
                                result: model.simulatorResults[device.udid]
                            )
                        }
                    }
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(.rect(cornerRadius: 6))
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
}
