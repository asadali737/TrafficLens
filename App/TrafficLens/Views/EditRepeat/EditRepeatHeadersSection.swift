//
//  EditRepeatHeadersSection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RequestSender

/// Header editor for the request, with a row table and a bulk text mode.
struct EditRepeatHeadersSection: View {
    /// Editor holding the request being edited.
    @Bindable var editor: EditRepeatEditor

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Headers")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(editor.bulkHeaders ? "Table" : "Bulk Edit") {
                    editor.toggleBulkHeaders()
                }
                .buttonStyle(.borderless)
                if !editor.bulkHeaders {
                    Button("Add") {
                        editor.headers.append(EditableHeader(enabled: true, name: "", value: ""))
                    }
                    .buttonStyle(.borderless)
                }
            }
            if editor.bulkHeaders {
                TextField("Name: Value", text: $editor.bulkHeadersText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(5...)
                    .padding(6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.secondary.opacity(0.3))
                    }
            } else {
                ForEach($editor.headers) { $header in
                    HStack(spacing: 6) {
                        Toggle("Enable \(header.name)", isOn: $header.enabled)
                            .labelsHidden()
                        TextField("Name", text: $header.name)
                            .textFieldStyle(.roundedBorder)
                        TextField("Value", text: $header.value)
                            .textFieldStyle(.roundedBorder)
                        Button("Remove Header", systemImage: "minus.circle") {
                            editor.headers.removeAll { $0.id == header.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}
