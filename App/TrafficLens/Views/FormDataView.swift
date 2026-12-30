import SwiftUI
import AppKit
import FlowStore
import ProxyCore

// MARK: - Form data

struct FormDataView: View {
    let data: Data

    var body: some View {
        let items = parseForm(data)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(item.name)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 140, alignment: .leading)
                        Text(item.value)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(8)
        }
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
