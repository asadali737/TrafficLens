//
//  FlowTableView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

/// SwiftUI wrapper around the AppKit table that shows live captured flows.
struct FlowTableView: NSViewRepresentable {
    /// App model supplying the flows to display.
    let model: AppModel

    /// Creates the table controller used as the table's data source and delegate.
    /// - Returns: A controller bound to the model.
    func makeCoordinator() -> FlowTableController {
        FlowTableController(model: model)
    }

    /// Creates the scroll view and table, then attaches the coordinator.
    /// - Parameter context: SwiftUI context providing the coordinator.
    /// - Returns: The configured scroll view.
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = FlowTableFactory.makeScrollView(
            dataSource: context.coordinator,
            delegate: context.coordinator,
            allowsMultipleSelection: true
        )
        if let tableView = scrollView.documentView as? NSTableView {
            context.coordinator.configure(tableView: tableView)
        }
        model.tableController = context.coordinator
        return scrollView
    }

    /// Reports the size the table should occupy, filling the proposed space.
    /// - Parameters:
    ///   - proposal: Proposed size from SwiftUI.
    ///   - nsView: The wrapped scroll view.
    ///   - context: SwiftUI context.
    /// - Returns: The proposed size, falling back to 400×300 when unspecified.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 300)
    }

    /// Leaves the table untouched; the controller applies incremental changes itself.
    /// - Parameters:
    ///   - nsView: The wrapped scroll view.
    ///   - context: SwiftUI context.
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        // The controller applies incremental changes directly.
    }
}
