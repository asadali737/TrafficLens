//
//  SavedAPICallsView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit
import FlowStore

struct SavedAPICallsView: View {
    @Environment(AppModel.self) private var model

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
    let model: AppModel

    func makeCoordinator() -> SavedAPITableController {
        SavedAPITableController(model: model)
    }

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

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 300)
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        // Only touch the table when the data or selection actually changed;
        // this view is re-evaluated on every captured flow.
        context.coordinator.update(calls: model.savedCalls, selection: model.selectedSavedCallID)
    }
}

@MainActor
private final class SavedAPITableController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private weak var tableView: NSTableView?
    private let model: AppModel
    private var calls: [SavedAPICall] = []
    private var selection: UUID?
    private var isApplyingSelection = false

    init(model: AppModel) {
        self.model = model
    }

    func configure(tableView: NSTableView) {
        self.tableView = tableView
        FlowTableFactory.addColumns(to: tableView, extra: [.savedAt])
        tableView.menu = makeMenu()
    }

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

    func numberOfRows(in tableView: NSTableView) -> Int {
        calls.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < calls.count else { return nil }
        let call = calls[row]
        if column.identifier.rawValue == FlowColumn.savedAt.rawValue {
            return FlowColumnCell.savedDateCell(for: call, column: column, tableView: tableView, owner: self)
        }
        return FlowColumnCell.view(for: call.flow, column: column, tableView: tableView, owner: self)
    }

    // MARK: - Delegate

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tableView, !isApplyingSelection else { return }
        let row = tableView.selectedRow
        let id = row >= 0 && row < calls.count ? calls[row].id : nil
        guard id != selection else { return }
        selection = id
        model.selectedSavedCallID = id
    }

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

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Reveal in Finder", action: #selector(revealInFinder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Delete", action: #selector(deleteSelected), keyEquivalent: "").target = self
        return menu
    }

    private func targetCall() -> SavedAPICall? {
        guard let tableView else { return nil }
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard row >= 0, row < calls.count else { return nil }
        return calls[row]
    }

    @objc private func revealInFinder() {
        guard let call = targetCall() else { return }
        model.revealSavedCallInFinder(id: call.id)
    }

    @objc private func deleteSelected() {
        guard let call = targetCall() else { return }
        model.deleteSavedCall(id: call.id)
    }
}
