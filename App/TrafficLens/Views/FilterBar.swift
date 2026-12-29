import SwiftUI
import FlowStore

struct FilterBar: View {
    @EnvironmentObject var model: AppModel

    // Pickers invoke their selection setter while SwiftUI is updating views.
    // Defer the model mutation so the @Published change happens outside the
    // view update pass.
    private var fieldBinding: Binding<FlowFilter.Field> {
        Binding(
            get: { model.filter.field },
            set: { newValue in
                guard model.filter.field != newValue else { return }
                DispatchQueue.main.async {
                    model.filter.field = newValue
                }
            }
        )
    }

    private var contentKindBinding: Binding<FlowFilter.ContentKind> {
        Binding(
            get: { model.filter.contentKind },
            set: { newValue in
                guard model.filter.contentKind != newValue else { return }
                DispatchQueue.main.async {
                    model.filter.contentKind = newValue
                }
            }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter", text: $model.filter.text)
                .textFieldStyle(.roundedBorder)
            Picker("", selection: fieldBinding) {
                ForEach(FlowFilter.Field.allCases) { field in
                    Text(field.title).tag(field)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            Spacer(minLength: 20)
            Picker("", selection: contentKindBinding) {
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
