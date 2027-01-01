//
//  FormDataView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

// MARK: - Form data

struct FormDataView: View {
    let data: Data

    var body: some View {
        KeyValueList(
            rows: parseForm(data).enumerated().map { KeyValueList.Row(id: $0, name: $1.name, value: $1.value) },
            emptyTitle: "No Form Fields",
            emptySymbol: "list.bullet.rectangle",
            nameWidth: 140
        )
    }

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
