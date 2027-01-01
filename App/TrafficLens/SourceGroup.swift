//
//  SourceGroup.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


/// A sidebar group that counts flows for one client app or host.
struct SourceGroup: Identifiable, Hashable {
    /// Display name of the app or host.
    var name: String
    /// Number of flows captured for the group.
    var count: Int
    /// Stable identifier, equal to the group name.
    var id: String { name }
}
