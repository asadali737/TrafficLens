//
//  RequestPane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct RequestPane: View {
    let flow: Flow
    @Binding var tab: RequestTab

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
                TextViewRepresentable(text: RawMessage.request(flow))
            case .summary:
                SummaryView(flow: flow)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
