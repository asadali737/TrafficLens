//
//  EditableHeader.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

struct EditableHeader: Identifiable, Equatable {
    let id = UUID()
    var enabled: Bool
    var name: String
    var value: String
}
