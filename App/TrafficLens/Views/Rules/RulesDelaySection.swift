//
//  RulesDelaySection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Delay field for the selected Map Local rule.
struct RulesDelaySection: View {
    /// Editor model holding the rule draft.
    @Bindable var editor: RulesEditorModel

    /// The view's content.
    var body: some View {
        HStack(spacing: 8) {
            Text("Delay")
            TextField("0", value: $editor.draftDelayMilliseconds, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
            Text("milliseconds")
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}
