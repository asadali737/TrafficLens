//
//  SavedAPICallsView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit
import FlowStore

/// Lists saved API calls, or an empty state when none have been saved.
struct SavedAPICallsView: View {
    /// Shared app model supplying the saved calls.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        Group {
            if model.savedCalls.isEmpty {
                ContentUnavailableView(
                    "No Saved API Calls",
                    systemImage: "square.and.arrow.down",
                    description: Text("Right-click a flow and choose Save Request/Response to keep a copy here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SavedAPITableView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// AppKit table so the Saved API list can use the same columns as the flow
/// list plus a trailing "Saved" column. SwiftUI's `Table` builder caps out at
/// ten columns on the macOS 14 deployment target.
private struct SavedAPITableView: NSViewRepresentable {
    /// App model supplying the saved calls and selection.
    let model: AppModel

    /// Creates the table controller used as the table's data source and delegate.
    /// - Returns: A controller bound to the model.
    func makeCoordinator() -> SavedAPITableController {
        SavedAPITableController(model: model)
    }

    /// Creates the scroll view and table, then attaches the coordinator.
    /// - Parameter context: SwiftUI context providing the coordinator.
    /// - Returns: The configured scroll view.
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = FlowTableFactory.makeScrollView(
            dataSource: context.coordinator,
            delegate: context.coordinator,
            allowsMultipleSelection: false
        )
        if let tableView = scrollView.documentView as? NSTableView {
            context.coordinator.configure(tableView: tableView)
        }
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

    /// Pushes the current saved calls and selection into the table controller.
    /// - Parameters:
    ///   - nsView: The wrapped scroll view.
    ///   - context: SwiftUI context providing the coordinator.
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        // Only touch the table when the data or selection actually changed;
        // this view is re-evaluated on every captured flow.
        context.coordinator.update(calls: model.savedCalls, selection: model.selectedSavedCallID)
    }
}

/// Data source, delegate, and context menu provider for the Saved API table.
@MainActor
private final class SavedAPITableController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// Table view this controller is attached to.
    private weak var tableView: NSTableView?
    /// App model supplying the saved calls and handling menu actions.
    private let model: AppModel
    /// Saved calls currently shown in the table.
    private var calls: [SavedAPICall] = []
    /// Identifier of the selected saved call.
    private var selection: UUID?
    /// Whether the controller is programmatically changing the table selection.
    private var isApplyingSelection = false

    /// Creates a controller bound to the given model.
    /// - Parameter model: App model supplying the saved calls.
    init(model: AppModel) {
        self.model = model
    }

    /// Attaches the controller to a table, adding columns and the context menu.
    /// - Parameter tableView: Table view to configure.
    func configure(tableView: NSTableView) {
        self.tableView = tableView
        FlowTableFactory.addColumns(to: tableView, extra: [.savedAt])
        tableView.menu = makeMenu()
    }

    /// Reloads the table and syncs selection when the calls or selection changed.
    /// - Parameters:
    ///   - calls: Saved calls to display.
    ///   - selection: Identifier of the selected saved call.
    func update(calls: [SavedAPICall], selection: UUID?) {
        guard let tableView else { return }
        let callsChanged = calls.map(\.id) != self.calls.map(\.id)
        let selectionChanged = selection != self.selection
        guard callsChanged || selectionChanged else { return }

        self.calls = calls
        self.selection = selection
        if callsChanged {
            tableView.reloadData()
        }
        if selectionChanged {
            syncSelection()
        }
    }

    // MARK: - Data source

    /// Number of rows in the table, taken from the saved calls.
    /// - Parameter tableView: Table requesting the count.
    /// - Returns: Count of saved calls.
    func numberOfRows(in tableView: NSTableView) -> Int {
        calls.count
    }

    /// Builds the cell for a row and column, using the saved date cell for the
    /// trailing column and the shared flow cells otherwise.
    /// - Parameters:
    ///   - tableView: Table requesting the view.
    ///   - tableColumn: Column being filled.
    ///   - row: Row index in the saved calls.
    /// - Returns: A configured cell, or `nil` when the row or column is unavailable.
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < calls.count else { return nil }
        let call = calls[row]
        if column.identifier.rawValue == FlowColumn.savedAt.rawValue {
            return FlowColumnCell.savedDateCell(for: call, column: column, tableView: tableView, owner: self)
        }
        return FlowColumnCell.view(for: call.flow, column: column, tableView: tableView, owner: self)
    }

    // MARK: - Delegate

    /// Mirrors the table's row selection into the model's selected saved call.
    /// - Parameter notification: Selection change notification.
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tableView, !isApplyingSelection else { return }
        let row = tableView.selectedRow
        let id = row >= 0 && row < calls.count ? calls[row].id : nil
        guard id != selection else { return }
        selection = id
        model.selectedSavedCallID = id
    }

    /// Selects the row matching the stored selection, or clears the selection.
    private func syncSelection() {
        guard let tableView else { return }
        isApplyingSelection = true
        defer { isApplyingSelection = false }
        if let selection, let row = calls.firstIndex(where: { $0.id == selection }) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
    }

    // MARK: - Context menu

    /// Builds the row context menu.
    /// - Returns: Menu wired to this controller's actions.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Reveal in Finder", action: #selector(revealInFinder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Delete", action: #selector(deleteSelected), keyEquivalent: "").target = self
        return menu
    }

    /// Saved call the context menu should act on: the clicked row when there is
    /// one, otherwise the selected row.
    /// - Returns: The targeted saved call, or `nil` when no row applies.
    private func targetCall() -> SavedAPICall? {
        guard let tableView else { return nil }
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard row >= 0, row < calls.count else { return nil }
        return calls[row]
    }

    /// Reveals the targeted saved call's files in Finder.
    @objc private func revealInFinder() {
        guard let call = targetCall() else { return }
        model.revealSavedCallInFinder(id: call.id)
    }

    /// Deletes the targeted saved call.
    @objc private func deleteSelected() {
        guard let call = targetCall() else { return }
        model.deleteSavedCall(id: call.id)
    }
}
