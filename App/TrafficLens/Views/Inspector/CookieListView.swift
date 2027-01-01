//
//  CookieListView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Lists cookies with their values and any `Set-Cookie` attributes.
struct CookieListView: View {
    /// Cookies to display.
    let cookies: [Cookie]

    /// The view's content.
    var body: some View {
        if cookies.isEmpty {
            ContentUnavailableView("No Cookies", systemImage: "circle.dashed")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    // Cookies have no unique identifier and may repeat a name across
                    // paths, so index identity is correct for this immutable snapshot.
                    ForEach(Array(cookies.enumerated()), id: \.offset) { _, cookie in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .top, spacing: 8) {
                                Text(cookie.name)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 130, alignment: .leading)
                                Text(cookie.value)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                            if !cookie.attributes.isEmpty {
                                HStack(alignment: .top, spacing: 8) {
                                    Spacer().frame(width: 130)
                                    Text(cookie.attributes.keys.sorted().map { key in
                                        let value = cookie.attributes[key] ?? ""
                                        return value.isEmpty ? key : "\(key)=\(value)"
                                    }.joined(separator: "; "))
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}
