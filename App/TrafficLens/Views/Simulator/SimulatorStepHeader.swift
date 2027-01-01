//
//  SimulatorStepHeader.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// A numbered heading shown above each step of the Simulator window.
struct SimulatorStepHeader: View {
    /// Step number shown inside the badge.
    let number: Int
    /// Step title shown next to the badge.
    let title: String

    /// The view's content.
    var body: some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.18))
                .clipShape(Circle())
            Text(title)
                .font(.headline)
        }
    }
}
