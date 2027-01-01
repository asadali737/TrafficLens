//
//  EditRepeatParamsEditor.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore
import RequestSender

struct EditRepeatParamsEditor: View {
    @Bindable var editor: EditRepeatEditor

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
