//
//  EditRepeatQuerySection.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RequestSender

struct EditRepeatQuerySection: View {
    @Bindable var editor: EditRepeatEditor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Query")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add") {
                    editor.queryItems.append(EditableQueryItem(name: "", value: ""))
                    editor.queryChanged()
                }
                .buttonStyle(.borderless)
            }
            ForEach($editor.queryItems) { $item in
                HStack(spacing: 6) {
                    TextField("Name", text: $item.name)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: item.name) { _, _ in editor.queryChanged() }
                    TextField("Value", text: $item.value)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: item.value) { _, _ in editor.queryChanged() }
                    Button("Remove Query Item", systemImage: "minus.circle") {
                        editor.queryItems.removeAll { $0.id == item.id }
                        editor.queryChanged()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}
