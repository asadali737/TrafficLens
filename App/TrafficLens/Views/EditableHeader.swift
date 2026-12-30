import SwiftUI
import Observation
import AppKit
import FlowStore
import RequestSender

struct EditableHeader: Identifiable, Equatable {
    let id = UUID()
    var enabled: Bool
    var name: String
    var value: String
}
