import Foundation
import FlowStore

// MARK: - Multipart

struct MultipartPart: Identifiable {
    let id = UUID()
    let headers: [HeaderField]
    let body: Data
}
