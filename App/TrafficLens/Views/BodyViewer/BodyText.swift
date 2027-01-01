//
//  BodyText.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Converts body bytes into displayable text with a size cap.
enum BodyText {
    /// Maximum number of bytes rendered before the output is truncated.
    static let displayLimit = 1_000_000

    /// Decodes the full body as UTF-8 text without truncation.
    /// - Parameter data: Body bytes to decode.
    /// - Returns: The decoded text.
    static func original(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    /// Decodes bytes as UTF-8 text, appending a truncation notice when the data
    /// exceeds `displayLimit`.
    /// - Parameter data: Body bytes to decode.
    /// - Returns: The decoded text, truncated to the display limit.
    static func display(_ data: Data) -> String {
        if data.count > displayLimit {
            let prefix = data.prefix(displayLimit)
            return String(decoding: prefix, as: UTF8.self)
                + "\n\n… truncated: showing first \(Formatters.bytes(displayLimit)) of \(Formatters.bytes(data.count))"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
