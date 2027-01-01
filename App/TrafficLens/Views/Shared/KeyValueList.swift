//
//  KeyValueList.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Two-column name/value list shared by the header, query and form inspectors.
struct KeyValueList: View {
    struct Row: Identifiable {
        let id: Int
        let name: String
        let value: String
    }

    let rows: [Row]
    let emptyTitle: String
    let emptySymbol: String
    var nameWidth: CGFloat = 130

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
