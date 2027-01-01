//
//  MultipartPart.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

// MARK: - Multipart

/// One part of a `multipart/form-data` payload.
struct MultipartPart: Identifiable {
    /// Identifier unique to this parsed part.
    let id = UUID()
    /// Part headers in wire order.
    let headers: [HeaderField]
    /// Raw bytes of the part body.
    let body: Data
}
