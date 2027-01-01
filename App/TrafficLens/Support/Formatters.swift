//
//  Formatters.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// Shared formatting helpers for flow values shown in the interface.
enum Formatters {
    /// Formatter producing hour, minute, second, and millisecond text.
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    /// Formatter producing localized medium date and time text.
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    /// Formats a clock time including milliseconds.
    /// - Parameter date: Date to format.
    /// - Returns: Time text such as `14:05:09.120`.
    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    /// Formats a date and time with localized medium styles.
    /// - Parameter date: Date to format.
    /// - Returns: Localized date and time text.
    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    /// Formats a duration using milliseconds or seconds.
    /// - Parameter seconds: Elapsed time in seconds, or `nil` when unknown.
    /// - Returns: Duration text, or an em dash when no value is available.
    static func duration(_ seconds: TimeInterval?) -> String {
        guard let seconds else { return "—" }
        if seconds < 1 {
            return "\((seconds * 1000).formatted(.number.precision(.fractionLength(0)).grouping(.never))) ms"
        }
        return "\(seconds.formatted(.number.precision(.fractionLength(2)).grouping(.never))) s"
    }

    /// Formats a byte count in bytes, KB, or MB.
    /// - Parameter count: Number of bytes.
    /// - Returns: Human-readable size text.
    static func bytes(_ count: Int) -> String {
        if count < 1024 {
            return "\(count) B"
        }
        let kb = Double(count) / 1024
        if kb < 1024 {
            return "\(kb.formatted(.number.precision(.fractionLength(1)).grouping(.never))) KB"
        }
        return "\((kb / 1024).formatted(.number.precision(.fractionLength(1)).grouping(.never))) MB"
    }

    /// Status text for a flow, using the response code when available.
    /// - Parameter flow: Flow to describe.
    /// - Returns: Status code, placeholder, or failure text.
    static func status(_ flow: Flow) -> String {
        if let status = flow.response?.status {
            return "\(status)"
        }
        switch flow.state {
        case .pending:
            return "…"
        case .failed:
            return "Failed"
        case .completed:
            return "—"
        }
    }

    /// Display title for a flow lifecycle state.
    /// - Parameter state: State to describe.
    /// - Returns: Capitalized state name.
    static func stateTitle(_ state: FlowState) -> String {
        switch state {
        case .pending: return "Pending"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }

    /// Display title for how a flow reached the proxy.
    /// - Parameter transport: Transport to describe.
    /// - Returns: Transport name shown in the interface.
    static func transportTitle(_ transport: FlowTransport) -> String {
        switch transport {
        case .http: return "HTTP"
        case .httpsDecrypted: return "HTTPS (decrypted)"
        case .httpsTunnelled: return "HTTPS (tunnelled)"
        case .httpsDirect: return "HTTPS (direct)"
        }
    }
}
