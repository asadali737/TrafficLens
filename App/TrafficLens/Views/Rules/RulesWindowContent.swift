//
//  RulesWindowContent.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Split layout combining the rule list, editor pane, and footer.
struct RulesWindowContent: View {
    /// Editor model shared by the list and editor panes.
    @Bindable var editor: RulesEditorModel
    /// Shared app model supplying the selected rule identifier.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(spacing: 0) {
            RulesHeaderView()
            Divider()
            HSplitView {
                RulesListView(editor: editor)
                    .frame(minWidth: 260, idealWidth: 300, maxWidth: 380, maxHeight: .infinity)
                RulesEditorPane(editor: editor)
                    .frame(minWidth: 480, maxHeight: .infinity)
            }
            Divider()
            RulesFooterView(editor: editor)
        }
        .frame(minWidth: 880, minHeight: 580)
        .onChange(of: model.mapLocalSelectedRuleID) { _, newValue in
            guard let newValue, model.mapLocalRules.contains(where: { $0.id == newValue }) else { return }
            if editor.selectedID != newValue {
                editor.selectedID = newValue
            }
        }
        .onChange(of: editor.selectedID) { _, newValue in
            editor.selectionChanged(to: newValue)
        }
    }
}
