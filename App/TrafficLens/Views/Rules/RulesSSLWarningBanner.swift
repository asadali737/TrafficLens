//
//  RulesSSLWarningBanner.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Warning banner shown when a rule's host is not decrypted by SSL Proxying.
struct RulesSSLWarningBanner: View {
    /// Warning text to display.
    let message: String
    /// Host that needs SSL Proxying enabled, when known.
    let host: String?
    /// Shared app model used to enable SSL Proxying for the host.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.caption)
                if let host {
                    Button("Enable SSL Proxying for \(host)") {
                        model.enableSSLProxying(for: host)
                    }
                    .controlSize(.small)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 6))
    }
}
