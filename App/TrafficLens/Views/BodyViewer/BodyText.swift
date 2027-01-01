//
//  BodyText.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

enum BodyText {
    static let displayLimit = 1_000_000

    static func display(_ data: Data) -> String {
        if data.count > displayLimit {
            let prefix = data.prefix(displayLimit)
            return String(decoding: prefix, as: UTF8.self)
                + "\n\n… truncated: showing first \(Formatters.bytes(displayLimit)) of \(Formatters.bytes(data.count))"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
