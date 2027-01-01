//
//  RulesHeaderView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

struct RulesHeaderView: View {
    @Environment(AppModel.self) private var model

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
