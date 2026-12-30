import AppKit
import FlowStore

@MainActor
final class FlowTableController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    private weak var model: AppModel?
    private weak var tableView: NSTableView?
    private var isApplying = false
    private var pendingChanges: [FlowTableChange] = []

    init(model: AppModel) {
        self.model = model
    }

    func configure(tableView: NSTableView) {
        self.tableView = tableView
        let definitions: [(id: String, title: String, width: CGFloat, minWidth: CGFloat, alignment: NSTextAlignment)] = [
            ("id", "ID", 44, 36, .right),
            ("state", "", 24, 24, .center),
            ("url", "URL", 320, 160, .left),
            ("client", "Client", 100, 60, .left),
            ("method", "Method", 64, 50, .left),
            ("status", "Status", 56, 44, .right),
            ("rule", "Rule", 130, 60, .left),
            ("start", "Start", 92, 80, .left),
            ("duration", "Duration", 72, 60, .right),
            ("reqSize", "Req Size", 72, 60, .right),
            ("respSize", "Resp Size", 72, 60, .right)
        ]
        for definition in definitions {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(definition.id))
            column.title = definition.title
            column.width = definition.width
            column.minWidth = definition.minWidth
            column.resizingMask = definition.id == "url" ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            tableView.addTableColumn(column)
        }
        tableView.menu = makeMenu()
    }

    // MARK: - Data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        model?.visibleFlows.count ?? 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let model, let column = tableColumn, row < model.visibleFlows.count else { return nil }
        let flow = model.visibleFlows[row]
        let identifier = column.identifier

        switch identifier.rawValue {
        case "id":
            let cell = textCell(tableView, identifier: identifier, alignment: .right)
            cell.textField?.stringValue = "\(flow.id)"
            return cell
        case "state":
            let cell = stateCell(tableView, identifier: identifier)
            let color: NSColor
            switch flow.state {
            case .pending: color = .systemOrange
            case .completed: color = .systemGreen
            case .failed: color = .systemRed
            }
            cell.imageView?.contentTintColor = color
            return cell
        case "url":
            let cell = textCell(tableView, identifier: identifier, alignment: .left)
            cell.textField?.stringValue = flow.request.url
            cell.textField?.toolTip = flow.request.url
            return cell
        case "client":
            let cell = textCell(tableView, identifier: identifier, alignment: .left)
            cell.textField?.stringValue = flow.clientApp
            return cell
        case "method":
            let cell = textCell(tableView, identifier: identifier, alignment: .left)
            cell.textField?.stringValue = flow.request.method
            return cell
        case "status":
            let cell = textCell(tableView, identifier: identifier, alignment: .right)
            cell.textField?.stringValue = Formatters.status(flow)
            if flow.state == .failed {
                cell.textField?.textColor = .systemRed
            } else {
                cell.textField?.textColor = .labelColor
            }
            return cell
        case "rule":
            let cell = textCell(tableView, identifier: identifier, alignment: .left)
            if let rule = flow.appliedRule {
                cell.textField?.stringValue = "Map Local · \(rule)"
                cell.textField?.textColor = .systemPurple
                cell.textField?.toolTip = "Answered by Map Local rule \"\(rule)\""
            } else {
                cell.textField?.stringValue = ""
                cell.textField?.textColor = .labelColor
                cell.textField?.toolTip = nil
            }
            return cell
        case "start":
            let cell = textCell(tableView, identifier: identifier, alignment: .left)
            cell.textField?.stringValue = Formatters.time(flow.timing.start)
            return cell
        case "duration":
            let cell = textCell(tableView, identifier: identifier, alignment: .right)
            let duration = flow.timing.duration ?? (flow.state == .pending ? Date.now.timeIntervalSince(flow.timing.start) : nil)
            cell.textField?.stringValue = Formatters.duration(duration)
            return cell
        case "reqSize":
            let cell = textCell(tableView, identifier: identifier, alignment: .right)
            cell.textField?.stringValue = Formatters.bytes(flow.bytesSent)
            return cell
        case "respSize":
            let cell = textCell(tableView, identifier: identifier, alignment: .right)
            cell.textField?.stringValue = Formatters.bytes(flow.bytesReceived)
            return cell
        default:
            return nil
        }
    }

    // MARK: - Delegate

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

    private var isScrolledToBottom: Bool {
        guard let tableView, let scrollView = tableView.enclosingScrollView else { return true }
        let visible = scrollView.contentView.bounds
        let contentHeight = tableView.bounds.height
        // Treat "within a row of the bottom" as the bottom so a partially
        // visible last row still follows new traffic.
        return visible.maxY >= contentHeight - tableView.rowHeight
    }

    private func scrollToBottom() {
        guard let tableView, tableView.numberOfRows > 0 else { return }
        tableView.scrollRowToVisible(tableView.numberOfRows - 1)
    }

    // MARK: - Cells
    private func textCell(_ tableView: NSTableView, identifier: NSUserInterfaceItemIdentifier, alignment: NSTextAlignment) -> NSTableCellView {
        if let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            return cell
        }
        let cell = NSTableCellView()
        cell.identifier = identifier
        let textField = NSTextField(labelWithString: "")
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.lineBreakMode = .byTruncatingTail
        textField.alignment = alignment
        textField.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        textField.textColor = .labelColor
        cell.addSubview(textField)
        cell.textField = textField
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    private func stateCell(_ tableView: NSTableView, identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        if let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            return cell
        }
        let cell = NSTableCellView()
        cell.identifier = identifier
        let imageView = NSImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)
        imageView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
        cell.addSubview(imageView)
        cell.imageView = imageView
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    // MARK: - Context menu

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

    @objc private func copyURL() {
        guard let flow = targetFlows().first else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(flow.request.url, forType: .string)
    }

    @objc private func copyAsCurl() {
        guard let flow = targetFlows().first else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(CurlGenerator.command(for: flow), forType: .string)
    }

    @objc private func saveRequestResponse() {
        guard let flow = targetFlows().first else { return }
        model?.saveAPICall(flow: flow)
    }

    @objc private func repeatFlow() {
        guard let flow = targetFlows().first else { return }
        model?.repeatFlow(flow)
    }

    @objc private func editAndRepeat() {
        guard let flow = targetFlows().first else { return }
        model?.requestEditRepeat(flowID: flow.id)
    }

    @objc private func mapLocal() {
        guard let flow = targetFlows().first else { return }
        model?.requestMapLocal(flowID: flow.id)
    }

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

    @objc private func deleteSelected() {
        let flows = targetFlows()
        guard !flows.isEmpty else { return }
        model?.deleteFlows(ids: flows.map(\.id))
    }
}
