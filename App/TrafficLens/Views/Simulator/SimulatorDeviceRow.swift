//
//  SimulatorDeviceRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

struct SimulatorDeviceRow: View {
    let device: SimulatorDevice
    let result: SimulatorResult?
    @Environment(AppModel.self) private var model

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
