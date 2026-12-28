import Foundation
import FlowStore

enum Formatters {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func duration(_ seconds: TimeInterval?) -> String {
        guard let seconds else { return "—" }
        if seconds < 1 {
            return String(format: "%.0f ms", seconds * 1000)
        }
        return String(format: "%.2f s", seconds)
    }

    static func bytes(_ count: Int) -> String {
        if count < 1024 {
            return "\(count) B"
        }
        let kb = Double(count) / 1024
        if kb < 1024 {
            return String(format: "%.1f KB", kb)
        }
        return String(format: "%.1f MB", kb / 1024)
    }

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

    static func stateTitle(_ state: FlowState) -> String {
        switch state {
        case .pending: return "Pending"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }

    static func transportTitle(_ transport: FlowTransport) -> String {
        switch transport {
        case .http: return "HTTP"
        case .httpsDecrypted: return "HTTPS (decrypted)"
        case .httpsTunnelled: return "HTTPS (tunnelled)"
        case .httpsDirect: return "HTTPS (direct)"
        }
    }
}
