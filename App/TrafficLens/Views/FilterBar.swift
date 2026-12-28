import SwiftUI
import FlowStore

struct FilterBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter", text: $model.filter.text)
                .textFieldStyle(.roundedBorder)
            Picker("", selection: $model.filter.field) {
                ForEach(FlowFilter.Field.allCases) { field in
                    Text(field.title).tag(field)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            Spacer(minLength: 20)
            Picker("", selection: $model.filter.contentKind) {
                ForEach(FlowFilter.ContentKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .padding(.trailing, 20)
    }
}
