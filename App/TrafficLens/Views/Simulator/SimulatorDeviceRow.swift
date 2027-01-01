//
//  SimulatorDeviceRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

/// A selectable row for one Simulator device, showing its state and the outcome
/// of the last prepare attempt.
struct SimulatorDeviceRow: View {
    /// The Simulator device shown in the row.
    let device: SimulatorDevice
    /// Outcome of the last prepare attempt for this device, when one has run.
    let result: SimulatorResult?
    /// Shared app model that owns the Simulator selection.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        HStack(spacing: 8) {
            Toggle("Select \(device.name)", isOn: isSelected)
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
            if let result {
                Text(result.message)
                    .font(.caption)
                    .foregroundStyle(result.isSuccess ? .green : .red)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 260, alignment: .trailing)
            }
        }
    }

    /// A binding that reads and writes whether this device is selected for preparation.
    private var isSelected: Binding<Bool> {
        Binding {
            model.selectedSimulatorIDs.contains(device.udid)
        } set: { selected in
            if selected {
                model.selectedSimulatorIDs.insert(device.udid)
            } else {
                model.selectedSimulatorIDs.remove(device.udid)
            }
        }
    }
}
