//
//  XMLPrettyPrinter.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

enum XMLPrettyPrinter {
    static func pretty(_ data: Data) -> String? {
        guard let document = try? XMLDocument(data: data, options: []) else { return nil }
        let formatted = document.xmlData(options: .nodePrettyPrint)
        return String(data: formatted, encoding: .utf8)
    }
}
