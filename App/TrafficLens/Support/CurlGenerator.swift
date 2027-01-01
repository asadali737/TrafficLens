//
//  CurlGenerator.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// Builds a copyable `curl` command from a captured flow.
enum CurlGenerator {
    /// Builds a shell-ready `curl` invocation that repeats the flow's request.
    /// - Parameter flow: Flow whose request should be converted.
    /// - Returns: Multi-line command text with quoted arguments.
    static func command(for flow: Flow) -> String {
        var parts: [String] = ["curl"]
        if flow.request.method != "GET" {
            parts.append("-X \(flow.request.method)")
        }
        parts.append(shellQuote(flow.request.url))
        for header in flow.request.headers {
            let lower = header.name.lowercased()
            if lower == "content-length" || lower == "host" || lower == "connection" || lower == "proxy-connection" {
                continue
            }
            parts.append("-H \(shellQuote("\(header.name): \(header.value)"))")
        }
        if let body = flow.request.body?.data(), !body.isEmpty {
            if let text = String(data: body, encoding: .utf8) {
                parts.append("--data-binary \(shellQuote(text))")
            } else {
                parts.append("# body is binary (\(body.count) bytes); export it and use --data-binary @file")
            }
        }
        return parts.joined(separator: " \\\n  ")
    }

    /// Wraps a value in single quotes, escaping embedded quotes for the shell.
    /// - Parameter value: Raw argument text.
    /// - Returns: Single-quoted shell argument.
    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacing("'", with: "'\\''") + "'"
    }
}
