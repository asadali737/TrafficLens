//
//  SimulatorPrepareStep.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

struct SimulatorPrepareStep: View {
    @Environment(AppModel.self) private var model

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
