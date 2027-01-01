//
//  RulesEditorPane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Editor pane showing the selected rule's form or an empty-state placeholder.
struct RulesEditorPane: View {
    /// Editor model holding the rule draft.
    @Bindable var editor: RulesEditorModel
    /// Shared app model supplying rule warnings.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        if let rule = editor.draft {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let duplicateWarning = editor.duplicateWarning {
                        RulesWarningBanner(message: duplicateWarning)
                    }
                    if let warning = model.mapLocalWarning(for: rule) {
                        RulesSSLWarningBanner(message: warning, host: rule.host)
                    }
                    RulesNameSection(editor: editor)
                    RulesMatchSection(editor: editor)
                    RulesResponseSection(editor: editor)
                    RulesDelaySection(editor: editor)
                    Text("If a request does not appear, the client may be serving a cached response. Disable client caching and try again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            }
        } else {
            ContentUnavailableView(
                "No Rule Selected",
                systemImage: "arrow.triangle.branch",
                description: Text("Add a rule or choose Map Local… from a flow's context menu.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
