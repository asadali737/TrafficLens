//
//  MainWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Root window layout combining the toolbar, sidebar, flow list, inspector, and
/// status bar.
struct MainWindow: View {
    /// Shared app model supplying window state and actions.
    @Environment(AppModel.self) private var model
    /// Action used to open the auxiliary windows.
    @Environment(\.openWindow) private var openWindow
    /// Height of the inspector pane in points.
    @State private var inspectorHeight: CGFloat = 260
    /// Inspector height captured when a drag begins.
    @State private var dragStartHeight: CGFloat?
    /// Height available to the flow list and inspector together.
    @State private var availableHeight: CGFloat = 600

    /// Largest inspector height that still leaves room for the flow list.
    private var maxInspectorHeight: CGFloat {
        max(180, availableHeight - 205)
    }

    /// Inspector height clamped to the allowed range.
    private var clampedInspectorHeight: CGFloat {
        min(max(inspectorHeight, 180), maxInspectorHeight)
    }

    /// The view's content.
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
