//
//  FlowTableFactory.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit

/// Builds the scroll view + table pair used by both flow lists so they stay
/// visually identical.
@MainActor
enum FlowTableFactory {
    /// Creates a scroll view wrapping a configured table view.
    /// - Parameters:
    ///   - dataSource: Data source for the table.
    ///   - delegate: Delegate for the table.
    ///   - allowsMultipleSelection: Whether more than one row can be selected.
    /// - Returns: A scroll view whose document view is the new table.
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
    /// - Parameters:
    ///   - tableView: Table to add the columns to.
    ///   - extra: Additional columns appended after the shared ones.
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
