//
//  RequestPane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Tabbed pane showing the request side of a flow.
struct RequestPane: View {
    /// Flow whose request is displayed.
    let flow: Flow
    /// Tab currently selected in the pane.
    @Binding var tab: RequestTab

    /// The view's content.
    var body: some View {
        VStack(spacing: 0) {
            TabBar(items: RequestTab.allCases, selection: $tab)
            Divider()
            switch tab {
            case .header:
                HeaderListView(headers: flow.request.headers)
            case .query:
                QueryListView(items: flow.request.queryItems)
            case .cookies:
                CookieListView(cookies: flow.request.cookies)
            case .auth:
                AuthView(headers: flow.request.headers)
            case .body:
                BodyViewer(
                    storage: flow.request.body,
                    contentType: flow.request.header("Content-Type"),
                    contentEncoding: flow.request.header("Content-Encoding")
                )
            case .raw:
                TextViewRepresentable(text: RawMessage.request(flow), highlighting: .rawHTTP)
            case .summary:
                SummaryView(flow: flow)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
