//
//  CurlGenerator.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

enum CurlGenerator {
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

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacing("'", with: "'\\''") + "'"
    }
}
