//
//  InspectorView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct InspectorView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let saved = model.selectedSavedCall {
                SavedCallInspector(flow: saved.flow, savedAt: saved.savedAt, savedCallID: saved.id)
            } else if model.sourceSelection == .savedAll {
                ContentUnavailableView(
                    "No Saved API Selected",
                    systemImage: "square.and.arrow.down",
                    description: Text("Select a saved API call to inspect its request and response.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let flow = model.selectedFlow {
                FlowInspector(flow: flow)
            } else {
                ContentUnavailableView(
                    "No Flow Selected",
                    systemImage: "rectangle.dashed",
                    description: Text("Select a flow to inspect its request and response.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
