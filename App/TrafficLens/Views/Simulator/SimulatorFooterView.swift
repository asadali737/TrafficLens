//
//  SimulatorFooterView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

struct SimulatorFooterView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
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
