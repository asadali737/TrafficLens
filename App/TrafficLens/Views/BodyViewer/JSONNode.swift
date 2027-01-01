//
//  JSONNode.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import SyntaxKit

// MARK: - JSON tree

/// A node in the JSON outline tree, holding either a scalar value or children.
struct JSONNode: Identifiable {
    /// JSON path of the node, used as its identity.
    let id: String
    /// Object key or array index label, or `nil` for the root.
    let key: String?
    /// Token kind used to color `key`.
    let keyKind: SyntaxTokenKind?
    /// Rendered scalar value, or a container opener for objects and arrays.
    let value: String?
    /// Token kind used to color `value`.
    let valueKind: SyntaxTokenKind?
    /// Child nodes for objects and arrays, or `nil` for scalars.
    let children: [JSONNode]?

    /// Parses JSON bytes into a tree of nodes, preserving member order and
    /// duplicate keys.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: A single-element array holding the root node, or `nil` when the
    ///   data is not valid JSON.
    static func parse(_ data: Data) -> [JSONNode]? {
        guard let value = JSONParser.parseLossy(data) else { return nil }
        return [node(from: value, key: nil, keyKind: nil, path: "$")]
    }

    /// Builds a node for a parsed JSON value, recursing into containers.
    /// - Parameters:
    ///   - value: Parsed JSON value.
    ///   - key: Object key or array index label for the node.
    ///   - keyKind: Token kind used to color `key`.
    ///   - path: JSON path used as the node identity.
    /// - Returns: The node representing the value.
    private static func node(from value: JSONValue, key: String?, keyKind: SyntaxTokenKind?, path: String) -> JSONNode {
        switch value {
        case .object(let members):
            let children = members.enumerated().map { index, member in
                node(from: member.value, key: member.key, keyKind: .key, path: "\(path).\(member.key)#\(index)")
            }
            return JSONNode(id: path, key: key, keyKind: keyKind, value: "{", valueKind: .punctuation, children: children)
        case .array(let values):
            let children = values.enumerated().map { index, item in
                node(from: item, key: "[\(index)]", keyKind: .punctuation, path: "\(path)[\(index)]")
            }
            return JSONNode(id: path, key: key, keyKind: keyKind, value: "[", valueKind: .punctuation, children: children)
        case .string(let raw, _):
            return JSONNode(id: path, key: key, keyKind: keyKind, value: raw, valueKind: .string, children: nil)
        case .number(let raw):
            return JSONNode(id: path, key: key, keyKind: keyKind, value: raw, valueKind: .number, children: nil)
        case .bool(let flag):
            return JSONNode(id: path, key: key, keyKind: keyKind, value: flag ? "true" : "false", valueKind: .boolean, children: nil)
        case .null:
            return JSONNode(id: path, key: key, keyKind: keyKind, value: "null", valueKind: .null, children: nil)
        }
    }
}
