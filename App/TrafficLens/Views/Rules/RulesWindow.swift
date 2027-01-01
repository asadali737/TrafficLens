//
//  RulesWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

struct RulesWindow: View {
    @Environment(AppModel.self) private var model
    @State private var editor: RulesEditorModel?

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
