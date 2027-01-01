//
//  EditRepeatParamsEditor.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore
import RequestSender

/// Scrollable stack of the query, header and body sections of the request.
struct EditRepeatParamsEditor: View {
    /// Editor holding the request being edited.
    @Bindable var editor: EditRepeatEditor

    /// The view's content.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EditRepeatQuerySection(editor: editor)
                EditRepeatHeadersSection(editor: editor)
                EditRepeatBodySection(editor: editor)
            }
            .padding(12)
        }
    }
}
