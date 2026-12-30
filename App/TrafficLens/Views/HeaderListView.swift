import SwiftUI
import FlowStore

struct HeaderListView: View {
    let headers: [HeaderField]

    var body: some View {
        if headers.isEmpty {
            ContentUnavailableView("No Headers", systemImage: "list.bullet")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        HStack(alignment: .top, spacing: 8) {
                            Text(header.name)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .leading)
                            Text(header.value)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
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
