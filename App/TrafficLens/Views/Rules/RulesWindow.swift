//
//  RulesWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Window that hosts the Map Local rule editor.
struct RulesWindow: View {
    /// Shared app model passed to the editor model.
    @Environment(AppModel.self) private var model
    /// Editor model created once the window appears.
    @State private var editor: RulesEditorModel?

    /// The view's content.
    var body: some View {
        Group {
            if let editor {
                RulesWindowContent(editor: editor)
            } else {
                ProgressView()
                    .frame(minWidth: 880, minHeight: 580)
            }
        }
        .onAppear {
            if editor == nil {
                editor = RulesEditorModel(model: model)
            }
            editor?.loadInitialSelection()
        }
        .onDisappear {
            editor?.flushPendingCommit()
        }
    }
}
