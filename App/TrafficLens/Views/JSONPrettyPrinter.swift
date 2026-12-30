import SwiftUI
import AppKit
import FlowStore
import ProxyCore

// MARK: - Pretty printers

enum JSONPrettyPrinter {
    static func pretty(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        guard let pretty = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .fragmentsAllowed, .withoutEscapingSlashes]
        ) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }
}
