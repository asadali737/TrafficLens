//
//  KeyValueList.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Two-column name/value list shared by the header, query and form inspectors.
struct KeyValueList: View {
    /// A single name/value entry.
    struct Row: Identifiable {
        /// Stable identifier for the row.
        let id: Int
        /// Name shown in the left column.
        let name: String
        /// Value shown in the right column.
        let value: String
    }

    /// Entries to display.
    let rows: [Row]
    /// Title shown when there are no entries.
    let emptyTitle: String
    /// SF Symbol shown when there are no entries.
    let emptySymbol: String
    /// Width of the name column.
    var nameWidth: CGFloat = 130

    /// The view's content.
    var body: some View {
        if rows.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: emptySymbol)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows) { row in
                        HStack(alignment: .top, spacing: 8) {
                            Text(row.name)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: nameWidth, alignment: .leading)
                            Text(row.value)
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
