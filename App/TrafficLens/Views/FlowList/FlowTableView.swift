//
//  FlowTableView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

struct FlowTableView: NSViewRepresentable {
    let model: AppModel

    func makeCoordinator() -> FlowTableController {
        FlowTableController(model: model)
    }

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

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 300)
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        // The controller applies incremental changes directly.
    }
}
