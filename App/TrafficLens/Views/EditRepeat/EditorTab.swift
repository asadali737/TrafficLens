//
//  EditorTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

enum EditorTab: String, CaseIterable, Identifiable {
    case params
    case raw

    var id: String { rawValue }
}
