//
//  EditableQueryItem.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A query parameter row in the Edit and Repeat editor.
struct EditableQueryItem: Identifiable, Equatable {
    /// Stable identifier used by SwiftUI lists.
    let id = UUID()
    /// Parameter name.
    var name: String
    /// Parameter value.
    var value: String
}
