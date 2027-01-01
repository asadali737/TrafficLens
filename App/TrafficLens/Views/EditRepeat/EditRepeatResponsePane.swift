//
//  EditRepeatResponsePane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Right-hand pane showing the send progress, the response, or an empty state.
struct EditRepeatResponsePane: View {
    /// Editor holding the request being edited.
    @Bindable var editor: EditRepeatEditor
    /// Currently selected response section.
    @Binding var responseTab: ResponseTab

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if editor.isSending {
                ProgressView("Sending…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let flow = editor.responseFlow {
                EditRepeatResponseContent(flow: flow, responseTab: $responseTab)
            } else {
                ContentUnavailableView(
                    "No Response Yet",
                    systemImage: "paperplane",
                    description: Text("Send the request to see the response here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
