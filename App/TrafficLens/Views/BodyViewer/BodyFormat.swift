//
//  BodyFormat.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import SwiftUI

/// The payload shape of a message body, used to pick a viewer and pretty printer.
enum BodyFormat: Equatable {
    /// JSON payload.
    case json
    /// XML payload.
    case xml
    /// HTML markup.
    case html
    /// `application/x-www-form-urlencoded` form fields.
    case form
    /// `multipart/form-data` payload split into parts.
    case multipart
    /// Image payload.
    case image
    /// Plain text or other text-like content.
    case text
    /// Unrecognised binary content.
    case binary

    /// Infers the body format from the declared content type, falling back to
    /// inspecting the bytes when the type is missing or generic.
    /// - Parameters:
    ///   - contentType: Value of the `Content-Type` header, if any.
    ///   - data: Decoded body bytes used for the fallback checks.
    /// - Returns: The detected format.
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
    /// - Parameters:
    ///   - data: Body bytes to format.
    ///   - limit: Maximum number of bytes to attempt to format.
    /// - Returns: Formatted text, or the raw display text as a fallback.
    func prettyText(_ data: Data, limit: Int) -> String {
        guard data.count <= limit else { return BodyText.display(data) }
        switch self {
        case .json: return JSONPrettyPrinter.pretty(data) ?? BodyText.display(data)
        case .xml: return XMLPrettyPrinter.pretty(data) ?? BodyText.display(data)
        default: return BodyText.display(data)
        }
    }
}
