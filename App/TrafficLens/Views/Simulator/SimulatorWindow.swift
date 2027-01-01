//
//  SimulatorWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import SimulatorKit

struct SimulatorWindow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SimulatorStepHeader(number: 1, title: "Confirm the certificate is trusted on this Mac")
                    SimulatorTrustStep()
                    Divider()
                    SimulatorStepHeader(number: 2, title: "Prepare Simulators")
                    SimulatorPrepareStep()
                    Divider()
                    SimulatorStepHeader(number: 3, title: "Reboot")
                    SimulatorRebootStep()
                    Divider()
                    SimulatorManualFallback()
                }
                .padding(16)
            }
            Divider()
            SimulatorFooterView()
        }
        .frame(minWidth: 700, minHeight: 620)
        .onAppear {
            Task { await model.refreshSimulators() }
        }
    }
}
