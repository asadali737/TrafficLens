//
//  StatusBar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Bottom status bar summarizing proxy, recording, and flow counts.
struct StatusBar: View {
    /// Shared app model supplying the status values.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: model.isProxyRunning ? "circle.fill" : "circle.slash")
                .font(.caption)
                .foregroundStyle(model.isProxyRunning ? .green : .red)
                .accessibilityLabel(model.isProxyRunning ? "Proxy running" : "Proxy stopped")
            Text(model.isProxyRunning ? "Listening on \(model.listenAddress)" : "Proxy stopped")
            if let error = model.proxyError {
                Text(error)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
            if let error = model.systemProxyError {
                Text(error)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
            Spacer()
            if let message = model.savedCallMessage {
                Text(message)
                    .foregroundStyle(.secondary)
            }
            Text(model.isSystemProxyOn ? "System proxy: on" : "System proxy: off")
            if !model.activeTools.isEmpty {
                Text("Tools: \(model.activeTools.joined(separator: ", "))")
            }
            Text("\(model.visibleCount) of \(model.flowCount) flows")
            if model.keychainAccessRequired && !model.isRecording {
                Text("Keychain access required")
                    .foregroundStyle(.orange)
            } else {
                Text(model.isRecording ? "Recording" : "Paused")
            }
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }
}
