//
//  FlowTableChange.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//


enum FlowTableChange {
    case reload
    case insert(row: Int)
    case update(row: Int)
    case remove(row: Int)
    case clear
}
