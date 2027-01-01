//
//  HeaderListView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Lists HTTP headers as name/value rows.
struct HeaderListView: View {
    /// Headers to display.
    let headers: [HeaderField]

    /// The view's content.
    var body: some View {
        KeyValueList(
            rows: headers.enumerated().map { KeyValueList.Row(id: $0, name: $1.name, value: $1.value) },
            emptyTitle: "No Headers",
            emptySymbol: "list.bullet"
        )
    }
}
