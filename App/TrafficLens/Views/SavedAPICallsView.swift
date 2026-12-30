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
        let scrollView = NSScrollView()
        let tableView = NSTableView()
        tableView.dataSource = context.coordinator
        tableView.delegate = context.coordinator
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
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
        context.coordinator.configure(tableView: tableView)
        return scrollView
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 300)
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.reload()
    }
}

@MainActor
private final class SavedAPITableController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let model: AppModel
    private weak var tableView: NSTableView?
    private var isApplyingSelection = false

    init(model: AppModel) {
        self.model = model
    }

    func configure(tableView: NSTableView) {
        self.tableView = tableView
        for definition in FlowColumn.allCases {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(definition.rawValue))
            column.title = definition.title
            column.width = definition.width
            column.minWidth = definition.minWidth
            column.resizingMask = definition == .url ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            tableView.addTableColumn(column)
        }
        let saved = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("saved"))
        saved.title = "Saved"
        saved.width = 150
        saved.minWidth = 120
        saved.resizingMask = [.userResizingMask]
        tableView.addTableColumn(saved)
        tableView.menu = makeMenu()
    }

    func reload() {
        guard let tableView else { return }
        tableView.reloadData()
        syncSelection()
    }

    // MARK: - Data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        model.savedCalls.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < model.savedCalls.count else { return nil }
        let call = model.savedCalls[row]
        if column.identifier.rawValue == "saved" {
            return FlowColumnCell.savedDateCell(for: call, column: column, tableView: tableView, owner: self)
        }
        return FlowColumnCell.view(for: call.flow, column: column, tableView: tableView, owner: self)
    }

    // MARK: - Delegate

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tableView, !isApplyingSelection else { return }
        let row = tableView.selectedRow
        let id = row >= 0 && row < model.savedCalls.count ? model.savedCalls[row].id : nil
        if model.selectedSavedCallID != id {
            model.selectedSavedCallID = id
        }
    }

    private func syncSelection() {
        guard let tableView else { return }
        isApplyingSelection = true
        defer { isApplyingSelection = false }
        if let id = model.selectedSavedCallID,
           let row = model.savedCalls.firstIndex(where: { $0.id == id }) {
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
        guard row >= 0, row < model.savedCalls.count else { return nil }
        return model.savedCalls[row]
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
