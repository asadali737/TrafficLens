//
//  RulesListRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

struct RulesListRow: View {
    let rule: MapLocalRule
    @Bindable var editor: RulesEditorModel
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Toggle("Enable \(rule.name)", isOn: isEnabled)
                .labelsHidden()
                .toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name.isEmpty ? "Untitled Rule" : rule.name)
                    .lineLimit(1)
                Text(rule.pattern)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(rule.source.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var isEnabled: Binding<Bool> {
        Binding {
            rule.isEnabled
        } set: { enabled in
            model.setMapLocalRuleEnabled(id: rule.id, isEnabled: enabled)
            if editor.draft?.id == rule.id {
                editor.draft?.isEnabled = enabled
            }
        }
    }
}
