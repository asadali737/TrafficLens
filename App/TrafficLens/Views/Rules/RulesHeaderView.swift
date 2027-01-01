//
//  RulesHeaderView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Header bar with the Map Local master switch and rule count.
struct RulesHeaderView: View {
    /// Shared app model supplying the enabled state and rule list.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        @Bindable var model = model
        HStack(spacing: 12) {
            Toggle("Enable Map Local", isOn: $model.mapLocalEnabledBinding)
                .toggleStyle(.switch)
            Spacer()
            Text("\(model.mapLocalRules.count) rule\(model.mapLocalRules.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }
}
