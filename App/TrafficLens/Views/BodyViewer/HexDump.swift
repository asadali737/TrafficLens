//
//  HexDump.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

enum HexDump {
    static func string(from data: Data, limit: Int = 64 * 1024) -> String {
        let bytes = [UInt8](data.prefix(limit))
        var lines: [String] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let paddedHex = hex.padding(toLength: 16 * 3 - 1, withPad: " ", startingAt: 0)
            let ascii = chunk.map { byte -> String in
                if byte >= 32 && byte < 127 {
                    return String(UnicodeScalar(byte))
                }
                return "."
            }.joined()
            lines.append(String(format: "%08x  %@  %@", offset, paddedHex, ascii))
            offset += 16
        }
        if data.count > limit {
            lines.append("")
            lines.append("… truncated: showing first \(Formatters.bytes(limit)) of \(Formatters.bytes(data.count))")
        }
        return lines.joined(separator: "\n")
    }
}
