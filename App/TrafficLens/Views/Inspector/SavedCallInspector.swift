//
//  SavedCallInspector.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Inspector for a saved API call, with actions to reveal or delete it.
struct SavedCallInspector: View {
    /// Flow stored with the saved call.
    let flow: Flow
    /// Date the call was saved.
    let savedAt: Date
    /// Identifier of the saved call.
    let savedCallID: UUID
    /// App model providing the saved call actions.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Saved \(savedAt.formatted(date: .abbreviated, time: .shortened))", systemImage: "square.and.arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reveal in Finder") {
                    model.revealSavedCallInFinder(id: savedCallID)
                }
                .controlSize(.small)
                Button("Delete", role: .destructive) {
                    model.deleteSavedCall(id: savedCallID)
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            Divider()
            FlowInspector(flow: flow)
        }
    }
}
