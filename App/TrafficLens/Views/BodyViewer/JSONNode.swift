//
//  JSONNode.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

// MARK: - JSON tree

/// A node in the JSON outline tree, holding either a scalar value or children.
struct JSONNode: Identifiable {
    /// JSON path of the node, used as its identity.
    let id: String
    /// Object key or array index label, or `nil` for the root.
    let key: String?
    /// Rendered scalar value, or `nil` for objects and arrays.
    let value: String?
    /// Child nodes for objects and arrays, or `nil` for scalars.
    let children: [JSONNode]?

    /// Parses JSON bytes into a tree of nodes.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: A single-element array holding the root node, or `nil` when the
    ///   data is not valid JSON.
    static func parse(_ data: Data) -> [JSONNode]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return [node(from: object, key: nil, path: "$")]
    }

    /// Builds a node for a decoded JSON value, recursing into containers.
    /// - Parameters:
    ///   - object: Value produced by `JSONSerialization`.
    ///   - key: Object key or array index label for the node.
    ///   - path: JSON path used as the node identity.
    /// - Returns: The node representing the value.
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
