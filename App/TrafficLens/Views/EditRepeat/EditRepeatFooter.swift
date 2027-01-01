//
//  EditRepeatFooter.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import RequestSender

/// Footer with validation feedback and the Cancel and Send actions.
struct EditRepeatFooter: View {
    /// Editor holding the request being edited.
    @Bindable var editor: EditRepeatEditor
    /// App model used to send the request.
    @Environment(AppModel.self) private var model
    /// Dismiss action for closing the editor window.
    @Environment(\.dismiss) private var dismiss

    /// The view's content.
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
