//
//  EditRepeatWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore
import RequestSender

/// Window that edits a captured flow and resends it, showing the new response.
struct EditRepeatWindow: View {
    /// Identifier of the flow to edit, when opened for an existing flow.
    let flowID: Int?
    /// App model used to look up the flow and send the request.
    @Environment(AppModel.self) private var model
    /// Editor holding the request being edited.
    @State private var editor = EditRepeatEditor()
    /// Currently selected editing mode.
    @State private var tab: EditorTab = .params
    /// Currently selected response section.
    @State private var responseTab: ResponseTab = .header

    /// The view's content.
    var body: some View {
        HSplitView {
            EditRepeatRequestEditor(editor: editor, tab: $tab)
                .frame(minWidth: 440, maxHeight: .infinity)
            EditRepeatResponsePane(editor: editor, responseTab: $responseTab)
                .frame(minWidth: 360, maxHeight: .infinity)
        }
        .frame(minWidth: 920, minHeight: 620)
        .onAppear {
            if let flowID, let flow = model.flow(id: flowID) {
                editor.load(flow: flow)
            }
        }
    }
}
