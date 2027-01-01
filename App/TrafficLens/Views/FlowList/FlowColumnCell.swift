//
//  FlowColumnCell.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit
import FlowStore

/// Renders a flow into a table cell. Shared by the live flow list and the
/// Saved API list so both show identical columns.
@MainActor
enum FlowColumnCell {
    /// Builds the cell view for a flow in the given column.
    /// - Parameters:
    ///   - flow: Flow to render.
    ///   - column: Column being filled.
    ///   - tableView: Table that owns the cell.
    ///   - owner: Owner passed to the table's view reuse lookup.
    /// - Returns: A configured cell, or `nil` when the column is unknown or has no flow representation.
    static func view(
        for flow: Flow,
        column: NSTableColumn,
        tableView: NSTableView,
        owner: AnyObject
    ) -> NSView? {
        guard let kind = FlowColumn(rawValue: column.identifier.rawValue) else { return nil }
        let identifier = column.identifier

        switch kind {
        case .id:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = "\(flow.id)"
            return cell
        case .state:
            let cell = stateCell(tableView, identifier: identifier, owner: owner)
            let color: NSColor
            switch flow.state {
            case .pending: color = .systemOrange
            case .completed: color = .systemGreen
            case .failed: color = .systemRed
            }
            cell.imageView?.contentTintColor = color
            return cell
        case .url:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = flow.request.url
            cell.textField?.toolTip = flow.request.url
            return cell
        case .client:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = flow.clientApp
            return cell
        case .method:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = flow.request.method
            return cell
        case .status:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = Formatters.status(flow)
            cell.textField?.textColor = flow.state == .failed ? .systemRed : .labelColor
            return cell
        case .rule:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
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
        case .start:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = Formatters.time(flow.timing.start)
            return cell
        case .duration:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            let duration = flow.timing.duration ?? (flow.state == .pending ? Date.now.timeIntervalSince(flow.timing.start) : nil)
            cell.textField?.stringValue = Formatters.duration(duration)
            return cell
        case .reqSize:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = Formatters.bytes(flow.bytesSent)
            return cell
        case .respSize:
            let cell = textCell(tableView, identifier: identifier, alignment: kind.alignment, owner: owner)
            cell.textField?.stringValue = Formatters.bytes(flow.bytesReceived)
            return cell
        case .savedAt:
            // Only the Saved API list has this column; it renders from the call.
            return nil
        }
    }

    /// Renders the saved date column, which only the Saved API list has.
    /// - Parameters:
    ///   - call: Saved API call whose date is shown.
    ///   - column: Column being filled.
    ///   - tableView: Table that owns the cell.
    ///   - owner: Owner passed to the table's view reuse lookup.
    /// - Returns: A configured text cell showing the saved timestamp.
    static func savedDateCell(
        for call: SavedAPICall,
        column: NSTableColumn,
        tableView: NSTableView,
        owner: AnyObject
    ) -> NSView {
        let cell = textCell(tableView, identifier: column.identifier, alignment: .left, owner: owner)
        cell.textField?.stringValue = Formatters.dateTime(call.savedAt)
        cell.textField?.toolTip = nil
        return cell
    }

    /// Returns a reusable text cell, creating and configuring one when needed.
    /// - Parameters:
    ///   - tableView: Table that owns the cell.
    ///   - identifier: Reuse identifier for the column.
    ///   - alignment: Text alignment inside the cell.
    ///   - owner: Owner passed to the table's view reuse lookup.
    /// - Returns: A cell containing a single label.
    private static func textCell(
        _ tableView: NSTableView,
        identifier: NSUserInterfaceItemIdentifier,
        alignment: NSTextAlignment,
        owner: AnyObject
    ) -> NSTableCellView {
        if let cell = tableView.makeView(withIdentifier: identifier, owner: owner) as? NSTableCellView {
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

    /// Returns a reusable state cell, creating and configuring one when needed.
    /// - Parameters:
    ///   - tableView: Table that owns the cell.
    ///   - identifier: Reuse identifier for the column.
    ///   - owner: Owner passed to the table's view reuse lookup.
    /// - Returns: A cell containing a single status dot image view.
    private static func stateCell(
        _ tableView: NSTableView,
        identifier: NSUserInterfaceItemIdentifier,
        owner: AnyObject
    ) -> NSTableCellView {
        if let cell = tableView.makeView(withIdentifier: identifier, owner: owner) as? NSTableCellView {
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
}
