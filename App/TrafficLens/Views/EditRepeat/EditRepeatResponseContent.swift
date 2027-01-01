//
//  EditRepeatResponseContent.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Response summary and detail viewer for a resent request.
struct EditRepeatResponseContent: View {
    /// Flow produced by the resent request.
    let flow: Flow
    /// Currently selected response section.
    @Binding var responseTab: ResponseTab

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let response = flow.response {
                    Text("\(response.status) \(response.reason)")
                        .font(.headline)
                        .foregroundStyle(response.status >= 400 ? .red : .primary)
                } else {
                    Text(Formatters.stateTitle(flow.state))
                        .font(.headline)
                        .foregroundStyle(flow.state == .failed ? .red : .secondary)
                }
                if let duration = flow.timing.duration {
                    Text(Formatters.duration(duration))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(Formatters.bytes(flow.bytesReceived))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if flow.isResent {
                    Text("Resent")
                        .font(.caption)
                        .foregroundStyle(.purple)
                }
                Spacer()
            }
            .padding(12)
            if let response = flow.response, response.status == 401 || response.status == 403 {
                Text("A captured token or cookie may have expired.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            if let error = flow.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            if let response = flow.response {
                Divider()
                Picker("Response Section", selection: $responseTab) {
                    Text("Header").tag(ResponseTab.header)
                    Text("Body").tag(ResponseTab.body)
                    Text("Raw").tag(ResponseTab.raw)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(8)
                Divider()
                switch responseTab {
                case .header, .setCookie:
                    HeaderListView(headers: response.headers)
                case .body:
                    BodyViewer(
                        storage: response.body,
                        contentType: response.header("Content-Type"),
                        contentEncoding: response.header("Content-Encoding")
                    )
                case .raw:
                    TextViewRepresentable(text: RawMessage.response(flow), highlighting: .rawHTTP)
                }
            }
        }
    }
}
