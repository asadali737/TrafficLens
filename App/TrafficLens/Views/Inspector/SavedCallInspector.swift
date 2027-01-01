//
//  SavedCallInspector.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct SavedCallInspector: View {
    let flow: Flow
    let savedAt: Date
    let savedCallID: UUID
    @Environment(AppModel.self) private var model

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
