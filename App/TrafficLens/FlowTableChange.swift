//
//  FlowTableChange.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


/// Incremental update applied to the flow table.
enum FlowTableChange {
    /// Reload every row.
    case reload
    /// Insert a row at the given index.
    case insert(row: Int)
    /// Update the row at the given index.
    case update(row: Int)
    /// Remove the row at the given index.
    case remove(row: Int)
    /// Remove every row.
    case clear
}
