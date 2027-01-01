//
//  MultipartParser.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// Splits `multipart/form-data` payloads into their individual parts.
enum MultipartParser {
    /// Extracts the boundary token from a `Content-Type` header value.
    /// - Parameter contentType: Header value such as
    ///   `multipart/form-data; boundary=abc`.
    /// - Returns: The boundary without surrounding quotes, or `nil` when absent.
    static func boundary(from contentType: String) -> String? {
        for component in contentType.split(separator: ";") {
            let trimmed = component.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("boundary=") {
                var value = String(trimmed.dropFirst("boundary=".count))
                if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                    value = String(value.dropFirst().dropLast())
                }
                return value
            }
        }
        return nil
    }

    /// Parses a multipart payload into its parts.
    /// - Parameters:
    ///   - data: Raw multipart body bytes.
    ///   - boundary: Boundary token from the `Content-Type` header.
    /// - Returns: One part per delimited section, in wire order.
    static func parse(data: Data, boundary: String) -> [MultipartPart] {
        let delimiter = Data("--\(boundary)".utf8)
        let crlf = Data("\r\n".utf8)
        let headerSeparator = Data("\r\n\r\n".utf8)
        var parts: [MultipartPart] = []
        var searchStart = data.startIndex

        while let range = data.range(of: delimiter, options: [], in: searchStart..<data.endIndex) {
            let afterDelimiter = range.upperBound
            if data[afterDelimiter...].starts(with: Data("--".utf8)) {
                break
            }
            var partStart = afterDelimiter
            if data[partStart...].starts(with: crlf) {
                partStart = data.index(partStart, offsetBy: 2)
            }
            guard let nextRange = data.range(of: delimiter, options: [], in: partStart..<data.endIndex) else {
                break
            }
            var partEnd = nextRange.lowerBound
            if partEnd >= data.index(partStart, offsetBy: 2) {
                let before = data.index(partEnd, offsetBy: -2)
                if data[before..<partEnd] == crlf {
                    partEnd = before
                }
            }
            let partData = data[partStart..<partEnd]
            if let headerEnd = partData.range(of: headerSeparator) {
                let headerText = String(decoding: partData[partData.startIndex..<headerEnd.lowerBound], as: UTF8.self)
                let headers = headerText.split(separator: "\r\n").compactMap { line -> HeaderField? in
                    guard let colon = line.firstIndex(of: ":") else { return nil }
                    let name = String(line.prefix(upTo: colon)).trimmingCharacters(in: .whitespaces)
                    let value = String(line.dropFirst(line.distance(from: line.startIndex, to: colon) + 1))
                        .trimmingCharacters(in: .whitespaces)
                    return HeaderField(name: name, value: value)
                }
                let body = Data(partData[headerEnd.upperBound...])
                parts.append(MultipartPart(headers: headers, body: body))
            }
            searchStart = nextRange.lowerBound
        }
        return parts
    }
}
