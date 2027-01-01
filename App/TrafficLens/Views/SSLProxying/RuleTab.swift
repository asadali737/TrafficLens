//
//  RuleTab.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

enum RuleTab: String, CaseIterable, Identifiable {
    case include
    case exclude

    var id: String { rawValue }
}
