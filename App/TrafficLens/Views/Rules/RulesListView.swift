//
//  RulesListView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

struct RulesListView: View {
    @Bindable var editor: RulesEditorModel
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $editor.selectedID) {
                ForEach(model.mapLocalRules) { rule in
                    RulesListRow(rule: rule, editor: editor)
                        .tag(rule.id)
                }
            }
            .listStyle(.plain)
            Divider()
            HStack(spacing: 4) {
                Button("Add Rule", systemImage: "plus") {
                    editor.addRule()
                }
                .labelStyle(.iconOnly)
                .help("Add rule")

                Button("Delete Rule", systemImage: "trash") {
                    editor.deleteSelected()
                }
                .labelStyle(.iconOnly)
                .disabled(editor.selectedID == nil)
                .help("Delete rule")

                Spacer()

                Button("Move Up", systemImage: "arrow.up") {
                    editor.moveSelected(by: -1)
                }
                .labelStyle(.iconOnly)
                .disabled(!editor.canMove(by: -1))
                .help("Move up")

                Button("Move Down", systemImage: "arrow.down") {
                    editor.moveSelected(by: 1)
                }
                .labelStyle(.iconOnly)
                .disabled(!editor.canMove(by: 1))
                .help("Move down")
            }
            .buttonStyle(.borderless)
            .padding(8)
        }
    }
}
