//
//  AuthView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Displays the parsed `Authorization` header of a request.
struct AuthView: View {
    /// Request headers scanned for an `Authorization` field.
    let headers: [HeaderField]

    /// The view's content.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let auth = headers.first(where: { $0.name.caseInsensitiveCompare("Authorization") == .orderedSame })?.value {
                    let parts = auth.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
                    let scheme = String(parts.first ?? "")
                    let credentials = parts.count > 1 ? String(parts[1]) : ""
                    InspectorRow(label: "Scheme", value: scheme, labelWidth: 90)
                    InspectorRow(label: "Credentials", value: credentials, labelWidth: 90)
                    if scheme.lowercased() == "basic",
                       let data = Data(base64Encoded: credentials),
                       let decoded = String(data: data, encoding: .utf8) {
                        InspectorRow(label: "Decoded", value: decoded, labelWidth: 90)
                    }
                } else {
                    Text("No Authorization header.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        }
    }
}
