//
//  BodyFormat.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import SwiftUI

enum BodyFormat: Equatable {
    case json
    case xml
    case html
    case form
    case multipart
    case image
    case text
    case binary

    static func detect(contentType: String?, data: Data) -> BodyFormat {
        let type = (contentType ?? "").lowercased()
        if type.contains("json") { return .json }
        if type.contains("xml") { return .xml }
        if type.contains("html") { return .html }
        if type.contains("x-www-form-urlencoded") { return .form }
        if type.contains("multipart/form-data") { return .multipart }
        if type.hasPrefix("image/") { return .image }
        if type.hasPrefix("text/") || type.contains("javascript") || type.contains("css") || type.contains("graphql") {
            return .text
        }
        if data.isEmpty { return .text }
        if data.contains(0) { return .binary }
        if String(data: data, encoding: .utf8) != nil { return .text }
        return .binary
    }

    /// Pretty-printed text for this format, falling back to the raw display when
    /// the payload is too large or cannot be parsed.
    func prettyText(_ data: Data, limit: Int) -> String {
        guard data.count <= limit else { return BodyText.display(data) }
        switch self {
        case .json: return JSONPrettyPrinter.pretty(data) ?? BodyText.display(data)
        case .xml: return XMLPrettyPrinter.pretty(data) ?? BodyText.display(data)
        default: return BodyText.display(data)
        }
    }
}
