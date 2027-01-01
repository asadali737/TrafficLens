//
//  EditRepeatBodySection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RequestSender

/// Body editor for the request, switching between no body, a file, and text formats.
struct EditRepeatBodySection: View {
    /// Editor holding the request being edited.
    @Bindable var editor: EditRepeatEditor

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Body")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Body Type", selection: $editor.bodyMode) {
                    ForEach(RequestBodyMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                .onChange(of: editor.bodyMode) { oldMode, newMode in
                    editor.bodyModeChanged(from: oldMode)
                }
            }
            switch editor.bodyMode {
            case .none:
                Text("No body")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .binary:
                HStack {
                    Text(editor.binaryFileName ?? "No file selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose File…") {
                        editor.chooseBinaryFile()
                    }
                }
            case .json, .form, .multipart, .raw:
                if editor.bodyMode == .json {
                    HStack {
                        Spacer()
                        Button("Format JSON") {
                            editor.formatJSON()
                        }
                        .buttonStyle(.borderless)
                    }
                }
                TextField("Request body", text: $editor.bodyText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(6...)
                    .padding(6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.secondary.opacity(0.3))
                    }
                    .onChange(of: editor.bodyText) { _, _ in
                        editor.bodyEdited = true
                    }
            }
        }
    }
}
