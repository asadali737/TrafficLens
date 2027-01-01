//
//  JSONPrettyPrinter.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import SyntaxKit

// MARK: - Pretty printers

/// Re-serialises JSON payloads with indentation for display.
enum JSONPrettyPrinter {
    /// Pretty-prints a JSON payload without reordering keys, dropping duplicate
    /// keys or changing number precision.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: Indented JSON text, or `nil` when the data is not valid JSON.
    static func pretty(_ data: Data) -> String? {
        SyntaxKit.JSONPrettyPrinter.prettyLossy(data)
    }
}
