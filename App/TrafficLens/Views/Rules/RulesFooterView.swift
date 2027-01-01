//
//  RulesFooterView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Footer bar showing the generated files folder and its actions.
struct RulesFooterView: View {
    /// Editor model used to pick a new default folder.
    @Bindable var editor: RulesEditorModel
    /// Shared app model supplying the default folder path.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        HStack(spacing: 8) {
            Text("Generated files folder:")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(model.mapLocalDefaultFolder.path)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Choose…") {
                editor.chooseDefaultFolder()
            }
            .controlSize(.small)
            Button("Reveal in Finder") {
                model.revealMapLocalDefaultFolder()
            }
            .controlSize(.small)
        }
        .padding(10)
    }
}
