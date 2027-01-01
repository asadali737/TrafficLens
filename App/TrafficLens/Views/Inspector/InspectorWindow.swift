//
//  InspectorWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct InspectorWindow: View {
    let flowID: Int?
    @Environment(AppModel.self) private var model
    @State private var flow: Flow?

    var body: some View {
        Group {
            if let flow {
                FlowInspector(flow: flow)
            } else {
                ContentUnavailableView("Flow Not Found", systemImage: "questionmark.circle")
            }
        }
        .frame(minWidth: 700, minHeight: 500)
        .task(id: flowID) {
            guard let flowID else { return }
            flow = model.flow(id: flowID)
            for await event in model.store.events() {
                switch event {
                case .upsert(let updated):
                    if updated.id == flowID {
                        flow = updated
                    }
                case .remove(let ids):
                    if ids.contains(flowID) {
                        flow = nil
                        return
                    }
                case .clear:
                    flow = nil
                    return
                }
            }
        }
    }
}
