//
//  JSONNode.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

// MARK: - JSON tree

struct JSONNode: Identifiable {
    let id: String
    let key: String?
    let value: String?
    let children: [JSONNode]?

    static func parse(_ data: Data) -> [JSONNode]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return [node(from: object, key: nil, path: "$")]
    }

    private static func node(from object: Any, key: String?, path: String) -> JSONNode {
        if let dictionary = object as? [String: Any] {
            let children = dictionary.keys.sorted().compactMap { childKey in
                dictionary[childKey].map { node(from: $0, key: childKey, path: "\(path).\(childKey)") }
            }
            return JSONNode(id: path, key: key, value: nil, children: children)
        }
        if let array = object as? [Any] {
            let children = array.enumerated().map { node(from: $1, key: "[\($0)]", path: "\(path)[\($0)]") }
            return JSONNode(id: path, key: key, value: nil, children: children)
        }
        if let string = object as? String {
            return JSONNode(id: path, key: key, value: "\"\(string)\"", children: nil)
        }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return JSONNode(id: path, key: key, value: number.boolValue ? "true" : "false", children: nil)
            }
            return JSONNode(id: path, key: key, value: number.stringValue, children: nil)
        }
        if object is NSNull {
            return JSONNode(id: path, key: key, value: "null", children: nil)
        }
        return JSONNode(id: path, key: key, value: "\(object)", children: nil)
    }
}
