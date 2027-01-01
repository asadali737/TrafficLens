//
//  FlowInspector.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct FlowInspector: View {
    let flow: Flow
    @Environment(AppModel.self) private var model
    @State private var requestTab: RequestTab = .header
    @State private var responseTab: ResponseTab = .header

    var body: some View {
        VStack(spacing: 0) {
            FlowHeaderView(flow: flow)
            Divider()
            if model.inspectorLayout == .horizontal {
                HSplitView {
                    RequestPane(flow: flow, tab: $requestTab)
                        .frame(minWidth: 240, maxHeight: .infinity)
                    ResponsePane(flow: flow, tab: $responseTab)
                        .frame(minWidth: 240, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VSplitView {
                    RequestPane(flow: flow, tab: $requestTab)
                        .frame(minHeight: 80, maxHeight: .infinity)
                    ResponsePane(flow: flow, tab: $responseTab)
                        .frame(minHeight: 80, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
