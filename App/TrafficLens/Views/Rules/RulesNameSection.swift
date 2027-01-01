//
//  RulesNameSection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Name field for the selected Map Local rule.
struct RulesNameSection: View {
    /// Editor model holding the rule draft.
    @Bindable var editor: RulesEditorModel

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Name")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Rule name", text: $editor.draftName)
                .textFieldStyle(.roundedBorder)
        }
    }
}
