//
//  SourceGroup.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


struct SourceGroup: Identifiable, Hashable {
    var name: String
    var count: Int
    var id: String { name }
}
