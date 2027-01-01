//
//  MultipartPart.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

// MARK: - Multipart

struct MultipartPart: Identifiable {
    let id = UUID()
    let headers: [HeaderField]
    let body: Data
}
