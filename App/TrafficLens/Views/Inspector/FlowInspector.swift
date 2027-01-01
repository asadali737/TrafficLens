//
//  FlowInspector.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Inspector showing the request and response panes of a single flow.
struct FlowInspector: View {
    /// Flow being inspected.
    let flow: Flow
    /// App model providing the inspector layout preference.
    @Environment(AppModel.self) private var model
    /// Tab currently selected in the request pane.
    @State private var requestTab: RequestTab = .header
    /// Tab currently selected in the response pane.
    @State private var responseTab: ResponseTab = .header

    /// The view's content.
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
