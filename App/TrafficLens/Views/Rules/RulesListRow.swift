//
//  RulesListRow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Single row in the Map Local rule list.
struct RulesListRow: View {
    /// Rule displayed by the row.
    let rule: MapLocalRule
    /// Editor model kept in sync when the rule is toggled.
    @Bindable var editor: RulesEditorModel
    /// Shared app model used to persist the enabled state.
    @Environment(AppModel.self) private var model

    /// The view's content.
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

    /// Binding that reads the rule's enabled flag and writes changes to the store.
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
