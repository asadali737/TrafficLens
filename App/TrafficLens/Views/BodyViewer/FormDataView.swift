//
//  FormDataView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

// MARK: - Form data

/// Shows URL-encoded form fields as a name/value list.
struct FormDataView: View {
    /// Raw form body bytes.
    let data: Data

    /// The view's content.
    var body: some View {
        KeyValueList(
            rows: parseForm(data).enumerated().map { KeyValueList.Row(id: $0, name: $1.name, value: $1.value) },
            emptyTitle: "No Form Fields",
            emptySymbol: "list.bullet.rectangle",
            nameWidth: 140
        )
    }

    /// Splits an `a=b&c=d` body into decoded name/value pairs.
    /// - Parameter data: Raw form body bytes.
    /// - Returns: One item per `&`-separated pair, with `+` and percent escapes
    ///   decoded.
    private func parseForm(_ data: Data) -> [QueryItem] {
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "&").map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawName = String(parts.first ?? "")
            let rawValue = parts.count > 1 ? String(parts[1]) : ""
            let name = rawName.replacing("+", with: " ").removingPercentEncoding ?? rawName
            let value = rawValue.replacing("+", with: " ").removingPercentEncoding ?? rawValue
            return QueryItem(name: name, value: value)
        }
    }
}
