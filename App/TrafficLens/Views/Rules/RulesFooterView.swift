//
//  RulesFooterView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

struct RulesFooterView: View {
    @Bindable var editor: RulesEditorModel
    @Environment(AppModel.self) private var model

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
