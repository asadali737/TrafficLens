//
//  EditableQueryItem.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

struct EditableQueryItem: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var value: String
}
