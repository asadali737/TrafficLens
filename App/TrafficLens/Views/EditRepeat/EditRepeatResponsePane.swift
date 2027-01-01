//
//  EditRepeatResponsePane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct EditRepeatResponsePane: View {
    @Bindable var editor: EditRepeatEditor
    @Binding var responseTab: ResponseTab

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
