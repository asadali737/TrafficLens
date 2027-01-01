//
//  EditRepeatFooter.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RequestSender

struct EditRepeatFooter: View {
    @Bindable var editor: EditRepeatEditor
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = editor.validationError {
                Text("\(error.field.rawValue.capitalized): \(error.message)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                Spacer()
                Button {
                    Task { await editor.send(model: model) }
                } label: {
                    if editor.isSending {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Send", systemImage: "paperplane")
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(editor.isSending)
            }
        }
        .padding(12)
    }
}
