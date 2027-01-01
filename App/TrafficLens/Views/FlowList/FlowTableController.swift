//
//  FlowTableController.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit
import FlowStore

/// Data source, delegate, and context menu provider for the live flow table.
@MainActor
final class FlowTableController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    /// App model supplying the visible flows and handling menu actions.
    private weak var model: AppModel?
    /// Table view this controller is attached to.
    private weak var tableView: NSTableView?
    /// Whether a table update is currently in progress.
    private var isApplying = false
    /// Changes queued while an update was already running.
    private var pendingChanges: [FlowTableChange] = []

    /// Creates a controller bound to the given model.
    /// - Parameter model: App model supplying the flows to display.
    init(model: AppModel) {
        self.model = model
    }

    /// Attaches the controller to a table, adding columns and the context menu.
    /// - Parameter tableView: Table view to configure.
    func configure(tableView: NSTableView) {
        self.tableView = tableView
        FlowTableFactory.addColumns(to: tableView)
        tableView.menu = makeMenu()
    }

    // MARK: - Data source

    /// Number of rows in the table, taken from the visible flows.
    /// - Parameter tableView: Table requesting the count.
    /// - Returns: Count of visible flows.
    func numberOfRows(in tableView: NSTableView) -> Int {
        model?.visibleFlows.count ?? 0
    }

    /// Builds the cell for a row and column.
    /// - Parameters:
    ///   - tableView: Table requesting the view.
    ///   - tableColumn: Column being filled.
    ///   - row: Row index in the visible flows.
    /// - Returns: A configured cell, or `nil` when the row or column is unavailable.
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let model, let column = tableColumn, row < model.visibleFlows.count else { return nil }
        return FlowColumnCell.view(
            for: model.visibleFlows[row],
            column: column,
            tableView: tableView,
            owner: self
        )
    }

    // MARK: - Delegate

    /// Mirrors the table's row selection into the model's selected flow identifiers.
    /// - Parameter notification: Selection change notification.
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tableView, let model else { return }
        var ids = Set<Int>()
        for row in tableView.selectedRowIndexes where row < model.visibleFlows.count {
            ids.insert(model.visibleFlows[row].id)
        }
        if model.selectedFlowIDs != ids {
            model.selectedFlowIDs = ids
        }
    }

    // MARK: - Incremental updates

    /// Applies a single incremental change to the table, queueing nested changes
    /// until the current update finishes.
    /// - Parameter change: Change to apply.
    func apply(_ change: FlowTableChange) {
        guard let tableView else { return }
        // NSTableView warns (and will assert) when a delegate callback triggers
        // another table update. Queue nested changes and run them on the next
        // run loop turn instead.
        if isApplying {
            pendingChanges.append(change)
            return
        }
        isApplying = true
        defer {
            isApplying = false
            if !pendingChanges.isEmpty {
                let changes = pendingChanges
                pendingChanges.removeAll()
                DispatchQueue.main.async { [weak self] in
                    for pending in changes {
                        self?.apply(pending)
                    }
                }
            }
        }
        switch change {
        case .reload:
            tableView.reloadData()
        case .insert(let row):
            guard row >= 0, row <= tableView.numberOfRows else {
                tableView.reloadData()
                return
            }
            // Follow new traffic only when the user is already at the bottom,
            // so inspecting older rows is not interrupted.
            let shouldFollow = isScrolledToBottom
            tableView.insertRows(at: IndexSet(integer: row), withAnimation: [])
            if shouldFollow {
                scrollToBottom()
            }
        case .update(let row):
            guard row >= 0, row < tableView.numberOfRows else { return }
            tableView.reloadData(
                forRowIndexes: IndexSet(integer: row),
                columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns)
            )
        case .remove(let row):
            guard row >= 0, row < tableView.numberOfRows else {
                tableView.reloadData()
                return
            }
            tableView.removeRows(at: IndexSet(integer: row), withAnimation: [])
        case .clear:
            tableView.reloadData()
        }
    }

    // MARK: - Scrolling

    /// Whether the table is scrolled to, or within a row of, the bottom.
    private var isScrolledToBottom: Bool {
        guard let tableView, let scrollView = tableView.enclosingScrollView else { return true }
        let visible = scrollView.contentView.bounds
        let contentHeight = tableView.bounds.height
        // Treat "within a row of the bottom" as the bottom so a partially
        // visible last row still follows new traffic.
        return visible.maxY >= contentHeight - tableView.rowHeight
    }

    /// Scrolls the last row into view.
    private func scrollToBottom() {
        guard let tableView, tableView.numberOfRows > 0 else { return }
        tableView.scrollRowToVisible(tableView.numberOfRows - 1)
    }

    // MARK: - Context menu

    /// Builds the row context menu.
    /// - Returns: Menu wired to this controller's actions.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Copy URL", action: #selector(copyURL), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy as cURL", action: #selector(copyAsCurl), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Save Request/Response", action: #selector(saveRequestResponse), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Repeat", action: #selector(repeatFlow), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Edit and Repeat", action: #selector(editAndRepeat), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Map Local…", action: #selector(mapLocal), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Enable SSL Proxying", action: #selector(toggleSSLProxying), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Delete", action: #selector(deleteSelected), keyEquivalent: "").target = self
        return menu
    }

    /// Refreshes menu item titles and enabled state before the menu opens.
    /// - Parameter menu: Menu about to be displayed.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let flows = targetFlows()
        if let sslItem = menu.item(withTitle: "Enable SSL Proxying") ?? menu.item(withTitle: "Disable SSL Proxying") {
            let host = flows.first?.host ?? ""
            let enabled = !host.isEmpty && (model?.isSSLProxyingEnabled(for: host) ?? false)
            sslItem.title = enabled ? "Disable SSL Proxying" : "Enable SSL Proxying"
            sslItem.isEnabled = !host.isEmpty
        }
        for title in ["Copy URL", "Copy as cURL", "Save Request/Response", "Repeat", "Edit and Repeat", "Map Local…", "Delete"] {
            menu.item(withTitle: title)?.isEnabled = !flows.isEmpty
        }
    }

    /// Flows the context menu should act on: the clicked row when it is not part
    /// of the selection, otherwise the selected rows.
    /// - Returns: Flows targeted by the menu.
    private func targetFlows() -> [Flow] {
        guard let tableView, let model else { return [] }
        let clicked = tableView.clickedRow
        let selected = tableView.selectedRowIndexes
        let rows: IndexSet
        if clicked >= 0 && !selected.contains(clicked) {
            rows = IndexSet(integer: clicked)
        } else {
            rows = selected
        }
        return rows.compactMap { row in
            row < model.visibleFlows.count ? model.visibleFlows[row] : nil
        }
    }

    /// Copies the first targeted flow's URL to the pasteboard.
    @objc private func copyURL() {
        guard let flow = targetFlows().first else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(flow.request.url, forType: .string)
    }

    /// Copies the first targeted flow as a cURL command.
    @objc private func copyAsCurl() {
        guard let flow = targetFlows().first else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(CurlGenerator.command(for: flow), forType: .string)
    }

    /// Saves the first targeted flow's request and response as an API call.
    @objc private func saveRequestResponse() {
        guard let flow = targetFlows().first else { return }
        model?.saveAPICall(flow: flow)
    }

    /// Repeats the first targeted flow.
    @objc private func repeatFlow() {
        guard let flow = targetFlows().first else { return }
        model?.repeatFlow(flow)
    }

    /// Opens the edit-and-repeat window for the first targeted flow.
    @objc private func editAndRepeat() {
        guard let flow = targetFlows().first else { return }
        model?.requestEditRepeat(flowID: flow.id)
    }

    /// Opens the Map Local editor for the first targeted flow.
    @objc private func mapLocal() {
        guard let flow = targetFlows().first else { return }
        model?.requestMapLocal(flowID: flow.id)
    }

    /// Toggles SSL proxying for the first targeted flow's host.
    @objc private func toggleSSLProxying() {
        guard let flow = targetFlows().first else { return }
        let host = flow.host
        guard !host.isEmpty else { return }
        if model?.isSSLProxyingEnabled(for: host) == true {
            model?.disableSSLProxying(for: host)
        } else {
            model?.enableSSLProxying(for: host)
        }
    }

    /// Deletes every targeted flow.
    @objc private func deleteSelected() {
        let flows = targetFlows()
        guard !flows.isEmpty else { return }
        model?.deleteFlows(ids: flows.map(\.id))
    }
}
