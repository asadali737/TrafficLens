//
//  FlowHeaderView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Header strip showing the method, URL, status, timing, and metadata of a flow.
struct FlowHeaderView: View {
    /// Flow whose summary is displayed.
    let flow: Flow

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Text(flow.request.method)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .clipShape(.rect(cornerRadius: 4))
                Text(flow.request.url)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if let response = flow.response {
                    Text("\(response.status) \(response.reason)")
                        .font(.caption)
                        .foregroundStyle(response.status >= 400 ? .red : .primary)
                } else {
                    Text(Formatters.stateTitle(flow.state))
                        .font(.caption)
                        .foregroundStyle(flow.state == .failed ? .red : .secondary)
                }
                if let duration = flow.timing.duration {
                    Text(Formatters.duration(duration))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(flow.clientApp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if flow.transport != .http {
                    Text(Formatters.transportTitle(flow.transport))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let rule = flow.appliedRule {
                    Text("Rule: \(rule)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if flow.isResent {
                    Text("Resent")
                        .font(.caption)
                        .foregroundStyle(.purple)
                }
                Spacer(minLength: 0)
            }
            if let error = flow.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding(8)
    }
}
