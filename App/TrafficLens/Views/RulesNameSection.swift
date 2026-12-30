import SwiftUI
import RuleEngine

struct RulesNameSection: View {
    @Bindable var editor: RulesEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Name")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Rule name", text: $editor.draftName)
                .textFieldStyle(.roundedBorder)
        }
    }
}
