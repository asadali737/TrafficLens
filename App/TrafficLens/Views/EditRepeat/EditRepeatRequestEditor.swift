//
//  EditRepeatRequestEditor.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore
import RequestSender

/// Request editor with the method and URL fields, the Params/Raw switch and the footer.
struct EditRepeatRequestEditor: View {
    /// Editor holding the request being edited.
    @Bindable var editor: EditRepeatEditor
    /// Currently selected editing mode.
    @Binding var tab: EditorTab

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Picker("Method", selection: $editor.method) {
                    ForEach(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"], id: \.self) { method in
                        Text(method).tag(method)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
                TextField("https://example.com/path", text: $editor.url)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onChange(of: editor.url) { _, _ in
                        editor.urlChanged()
                    }
            }
            .padding(12)
            Divider()
            Picker("Editor", selection: $tab) {
                Text("Params").tag(EditorTab.params)
                Text("Raw").tag(EditorTab.raw)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            .onChange(of: tab) { _, newTab in
                if newTab == .raw {
                    editor.switchToRaw()
                } else {
                    _ = editor.applyRawIfNeeded()
                }
            }
            Divider()
            if tab == .params {
                EditRepeatParamsEditor(editor: editor)
            } else {
                TextField("Raw request", text: $editor.rawText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(10...)
                    .padding(6)
                    .onChange(of: editor.rawText) { _, _ in
                        editor.rawEdited = true
                    }
            }
            Divider()
            EditRepeatFooter(editor: editor)
        }
    }
}
