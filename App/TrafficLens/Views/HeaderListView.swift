import SwiftUI
import FlowStore

struct HeaderListView: View {
    let headers: [HeaderField]

    var body: some View {
        KeyValueList(
            rows: headers.enumerated().map { KeyValueList.Row(id: $0, name: $1.name, value: $1.value) },
            emptyTitle: "No Headers",
            emptySymbol: "list.bullet"
        )
    }
}
