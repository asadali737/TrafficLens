import SwiftUI
import AppKit
import FlowStore
import ProxyCore

enum XMLPrettyPrinter {
    static func pretty(_ data: Data) -> String? {
        guard let document = try? XMLDocument(data: data, options: []) else { return nil }
        let formatted = document.xmlData(options: .nodePrettyPrint)
        return String(data: formatted, encoding: .utf8)
    }
}
