//
//  EditorTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// The editing mode shown in the request editor.
enum EditorTab: String, CaseIterable, Identifiable {
    /// Structured editing of query items, headers and body.
    case params
    /// Free-form editing of the whole request text.
    case raw

    /// Identifier matching the raw value, used by SwiftUI pickers.
    var id: String { rawValue }
}
