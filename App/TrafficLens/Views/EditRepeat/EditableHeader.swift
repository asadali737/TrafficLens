//
//  EditableHeader.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A header row in the Edit and Repeat editor that can be toggled on or off.
struct EditableHeader: Identifiable, Equatable {
    /// Stable identifier used by SwiftUI lists.
    let id = UUID()
    /// Whether the header is included when the request is sent.
    var enabled: Bool
    /// Header name.
    var name: String
    /// Header value.
    var value: String
}
