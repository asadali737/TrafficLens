//
//  RulesSourceControls.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RuleEngine

/// Source-specific controls for the message, file, and directory response modes.
struct RulesSourceControls: View {
    /// Editor model holding the rule draft.
    @Bindable var editor: RulesEditorModel

    /// The view's content.
    var body: some View {
        switch editor.draft?.source ?? .message {
        case .message:
            HStack {
                Button("Insert File Reference…") {
                    editor.insertFileReference()
                }
                Text("A <FILE_URL=\"~/path/file.json\"> line serves that file with the status and headers above it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .file:
            HStack {
                Text(editor.draft?.filePath ?? "No file selected")
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Select Local File…") {
                    editor.selectLocalFile()
                }
            }
            if let info = editor.fileInfoText {
                Text(info)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("The file is read at request time, so edits apply without re-saving the rule.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .directory:
            HStack {
                Text(editor.draft?.directoryPath ?? "No folder selected")
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Select Folder…") {
                    editor.selectDirectory()
                }
            }
            Text("The URL path after the pattern prefix maps to files in this folder. Paths that escape the folder are blocked.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
