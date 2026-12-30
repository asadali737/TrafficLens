import SwiftUI
import AppKit
import FlowStore
import ProxyCore

// MARK: - Multipart

struct MultipartPart: Identifiable {
    let id = UUID()
    let headers: [HeaderField]
    let body: Data
}
