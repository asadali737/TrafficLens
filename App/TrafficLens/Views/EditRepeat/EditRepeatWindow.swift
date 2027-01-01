//
//  EditRepeatWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore
import RequestSender

struct EditRepeatWindow: View {
    let flowID: Int?
    @Environment(AppModel.self) private var model
    @State private var editor = EditRepeatEditor()
    @State private var tab: EditorTab = .params
    @State private var responseTab: ResponseTab = .header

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
