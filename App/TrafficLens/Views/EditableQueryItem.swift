import SwiftUI
import Observation
import AppKit
import FlowStore
import RequestSender

struct EditableQueryItem: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var value: String
}
