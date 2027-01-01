//
//  FlowTableFactory.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit

/// Builds the scroll view + table pair used by both flow lists so they stay
/// visually identical.
enum FlowTableFactory {
    static func makeScrollView(
        dataSource: NSTableViewDataSource,
        delegate: NSTableViewDelegate,
        allowsMultipleSelection: Bool
    ) -> NSScrollView {
        let scrollView = NSScrollView()
        let tableView = NSTableView()
        tableView.dataSource = dataSource
        tableView.delegate = delegate
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = allowsMultipleSelection
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.rowHeight = 22
        tableView.intercellSpacing = NSSize(width: 4, height: 2)
        tableView.style = .plain
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.gridStyleMask = []
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        return scrollView
    }

    /// Adds the shared flow columns, optionally followed by extra columns.
    static func addColumns(to tableView: NSTableView, extra: [FlowColumn] = []) {
        for definition in FlowColumn.flowColumns + extra {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(definition.rawValue))
            column.title = definition.title
            column.width = definition.width
            column.minWidth = definition.minWidth
            column.resizingMask = definition == .url ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            tableView.addTableColumn(column)
        }
    }
}
