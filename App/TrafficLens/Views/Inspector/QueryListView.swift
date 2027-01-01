//
//  QueryListView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct QueryListView: View {
    let items: [QueryItem]

    var body: some View {
        KeyValueList(
            rows: items.enumerated().map { KeyValueList.Row(id: $0, name: $1.name, value: $1.value) },
            emptyTitle: "No Query Items",
            emptySymbol: "questionmark.circle"
        )
    }
}
