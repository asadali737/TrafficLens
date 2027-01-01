//
//  XMLPrettyPrinter.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Re-serialises XML payloads with indentation for display.
enum XMLPrettyPrinter {
    /// Pretty-prints an XML payload.
    /// - Parameter data: Raw XML bytes.
    /// - Returns: Indented XML text, or `nil` when the data cannot be parsed.
    static func pretty(_ data: Data) -> String? {
        guard let document = try? XMLDocument(data: data, options: []) else { return nil }
        let formatted = document.xmlData(options: .nodePrettyPrint)
        return String(data: formatted, encoding: .utf8)
    }
}
