import SwiftUI
import AppKit
import FlowStore
import ProxyCore

// MARK: - JSON tree

struct JSONNode: Identifiable {
    let id = UUID()
    let key: String?
    let value: String?
    let children: [JSONNode]?

    static func parse(_ data: Data) -> [JSONNode]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return [node(from: object, key: nil)]
    }

    private static func node(from object: Any, key: String?) -> JSONNode {
        if let dictionary = object as? [String: Any] {
            let children = dictionary.keys.sorted().map { node(from: dictionary[$0]!, key: $0) }
            return JSONNode(key: key, value: nil, children: children)
        }
        if let array = object as? [Any] {
            let children = array.enumerated().map { node(from: $1, key: "[\($0)]") }
            return JSONNode(key: key, value: nil, children: children)
        }
        if let string = object as? String {
            return JSONNode(key: key, value: "\"\(string)\"", children: nil)
        }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return JSONNode(key: key, value: number.boolValue ? "true" : "false", children: nil)
            }
            return JSONNode(key: key, value: number.stringValue, children: nil)
        }
        if object is NSNull {
            return JSONNode(key: key, value: "null", children: nil)
        }
        return JSONNode(key: key, value: "\(object)", children: nil)
    }
}
