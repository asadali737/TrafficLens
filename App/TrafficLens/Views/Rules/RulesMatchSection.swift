//
//  RulesMatchSection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// URL pattern, pattern kind, query, and method controls for a rule.
struct RulesMatchSection: View {
    /// Editor model holding the rule draft.
    @Bindable var editor: RulesEditorModel

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Match")
                .font(.headline)
            HStack(spacing: 8) {
                TextField("https://api.example.com/v1/*", text: $editor.draftPattern)
                    .textFieldStyle(.roundedBorder)
                Picker("Pattern", selection: $editor.draftPatternKind) {
                    ForEach(MapLocalPatternKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            HStack(spacing: 16) {
                Toggle("Include query string", isOn: $editor.draftIncludeQuery)
                Picker("Method", selection: $editor.draftMethod) {
                    ForEach(RulesEditorModel.methods, id: \.self) { method in
                        Text(method).tag(method)
                    }
                }
                .frame(width: 180)
            }
            Text("Wildcard uses * for any sequence and ? for one character. The first enabled matching rule wins.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
