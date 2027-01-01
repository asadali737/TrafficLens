//
//  JSONPrettyPrinter.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

// MARK: - Pretty printers

enum JSONPrettyPrinter {
    static func pretty(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        guard let pretty = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .fragmentsAllowed, .withoutEscapingSlashes]
        ) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }
}
