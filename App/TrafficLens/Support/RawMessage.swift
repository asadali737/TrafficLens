//
//  RawMessage.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// Renders a flow's request and response as raw HTTP text.
enum RawMessage {
    /// Builds the raw HTTP request text for a flow.
    /// - Parameter flow: Flow whose request should be rendered.
    /// - Returns: Request line, headers, and body separated by CRLF.
    static func request(_ flow: Flow) -> String {
        var lines = ["\(flow.request.method) \(pathAndQuery(flow)) \(flow.request.protocolVersion)"]
        for header in flow.request.headers {
            lines.append("\(header.name): \(header.value)")
        }
        lines.append("")
        if let body = flow.request.body?.data(), !body.isEmpty {
            if let text = String(data: body, encoding: .utf8) {
                lines.append(text)
            } else {
                lines.append("<\(body.count) bytes of binary data>")
            }
        }
        return lines.joined(separator: "\r\n")
    }

    /// Builds the raw HTTP response text for a flow.
    /// - Parameter flow: Flow whose response should be rendered.
    /// - Returns: Status line, headers, and body, or an explanation when no response exists.
    static func response(_ flow: Flow) -> String {
        guard let response = flow.response else {
            return flow.error ?? "No response yet."
        }
        var lines = ["\(response.protocolVersion) \(response.status) \(response.reason)"]
        for header in response.headers {
            lines.append("\(header.name): \(header.value)")
        }
        lines.append("")
        if let body = response.body?.data(), !body.isEmpty {
            if let text = String(data: body, encoding: .utf8) {
                lines.append(text)
            } else {
                lines.append("<\(body.count) bytes of binary data>")
            }
        }
        return lines.joined(separator: "\r\n")
    }

    /// Extracts the path and query portion of a flow's request URL.
    /// - Parameter flow: Flow whose request URL is inspected.
    /// - Returns: Percent-encoded path with its query, or the full URL when it cannot be parsed.
    private static func pathAndQuery(_ flow: Flow) -> String {
        if let components = URLComponents(string: flow.request.url) {
            var path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
            if let query = components.percentEncodedQuery {
                path += "?" + query
            }
            return path
        }
        return flow.request.url
    }
}
