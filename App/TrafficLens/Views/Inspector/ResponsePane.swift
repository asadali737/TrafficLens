//
//  ResponsePane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Tabbed pane showing the response side of a flow.
struct ResponsePane: View {
    /// Flow whose response is displayed.
    let flow: Flow
    /// Tab currently selected in the pane.
    @Binding var tab: ResponseTab

    /// The view's content.
    var body: some View {
        VStack(spacing: 0) {
            TabBar(items: ResponseTab.allCases, selection: $tab)
            Divider()
            if let response = flow.response {
                switch tab {
                case .header:
                    HeaderListView(headers: response.headers)
                case .setCookie:
                    CookieListView(cookies: response.cookies)
                case .body:
                    BodyViewer(
                        storage: response.body,
                        contentType: response.header("Content-Type"),
                        contentEncoding: response.header("Content-Encoding")
                    )
                case .raw:
                    TextViewRepresentable(text: RawMessage.response(flow), highlighting: .rawHTTP)
                }
            } else if let error = flow.error {
                ContentUnavailableView(
                    "Request Failed",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else {
                ProgressView("Waiting for response…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
