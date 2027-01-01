//
//  MainWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var inspectorHeight: CGFloat = 260
    @State private var dragStartHeight: CGFloat?
    @State private var availableHeight: CGFloat = 600

    private var maxInspectorHeight: CGFloat {
        max(180, availableHeight - 205)
    }

    private var clampedInspectorHeight: CGFloat {
        min(max(inspectorHeight, 180), maxInspectorHeight)
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            MainToolbar()
            Divider()
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if model.showSidebar {
                        SourceListView()
                            .frame(width: 220)
                        Divider()
                    }
                    FlowListPane()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                InspectorDivider()
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if dragStartHeight == nil { dragStartHeight = clampedInspectorHeight }
                                let proposed = (dragStartHeight ?? clampedInspectorHeight) - value.translation.height
                                inspectorHeight = min(max(proposed, 180), maxInspectorHeight)
                            }
                            .onEnded { _ in
                                dragStartHeight = nil
                            }
                    )
                InspectorView()
                    .frame(height: clampedInspectorHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                availableHeight = newHeight
            }
            Divider()
            StatusBar()
        }
        .frame(minWidth: 1000, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity)
        .sheet(isPresented: $model.showPortError) {
            PortErrorSheet()
                .environment(model)
        }
        .onChange(of: model.editRepeatRequestID) { _, newValue in
            if let id = newValue {
                openWindow(id: "editRepeat", value: id)
                model.editRepeatRequestID = nil
            }
        }
        .onChange(of: model.rulesWindowRequest) { _, _ in
            openWindow(id: "rules")
        }
    }
}
