//
//  BodyFormat.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import SwiftUI
import SyntaxKit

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
        if JSONContentType.isJSON(contentType) { return .json }
        if !data.isEmpty, !data.contains(0), looksLikeJSON(data, containersOnly: data.count > 1_000_000) {
            if data.count > 1_000_000 || JSONParser.parseLossy(data) != nil { return .json }
        }
        if type.hasPrefix("image/") { return .image }
        if data.isEmpty { return .text }
        if data.contains(0) { return .binary }
        if type.contains("xml") { return .xml }
        if type.contains("html") { return .html }
        if type.contains("x-www-form-urlencoded") { return .form }
        if type.contains("multipart/form-data") { return .multipart }
        if type.hasPrefix("text/") || type.contains("javascript") || type.contains("css") || type.contains("graphql") {
            return .text
        }
        if String(data: data, encoding: .utf8) != nil { return .text }
        return .binary
    }

    /// Whether the first non-whitespace byte can start a JSON value.
    /// - Parameters:
    ///   - data: Body bytes to inspect.
    ///   - containersOnly: Whether to accept only object and array openers.
    /// - Returns: `true` when the payload starts like JSON.
    private static func looksLikeJSON(_ data: Data, containersOnly: Bool) -> Bool {
        var bytes = data.prefix(1024)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        for byte in bytes {
            switch byte {
            case 0x20, 0x09, 0x0A, 0x0D:
                continue
            case 0x7B, 0x5B:
                return true
            case 0x22, 0x2D, 0x30...0x39, 0x74, 0x66, 0x6E:
                return !containersOnly
            default:
                return false
            }
        }
        return false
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
