import SwiftUI
import RuleEngine

struct RulesResponseSection: View {
    @Bindable var editor: RulesEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Response")
                .font(.headline)
            Picker("Source", selection: $editor.draftSource) {
                ForEach(MapLocalSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            RulesSourceControls(editor: editor)

            HStack {
                Text("HTTP Message")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if editor.draft?.source == .message {
                    Button("Format JSON") {
                        editor.formatJSON()
                    }
                    .disabled(editor.draft?.body.isEmpty ?? true)
                }
            }
            TextField("HTTP message", text: $editor.rawMessage, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(.body, design: .monospaced))
                .lineLimit(10...)
                .padding(6)
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                }
                .onChange(of: editor.rawMessage) { _, _ in
                    editor.parseRawMessage()
                }
            Text("Write the status line, headers and body as one HTTP message. Leave a blank line between the headers and the body.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let rawError = editor.rawError {
                Label(rawError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let duplicateWarning = editor.duplicateWarning {
                Label(duplicateWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if let jsonWarning = editor.jsonWarning {
                Label(jsonWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}
