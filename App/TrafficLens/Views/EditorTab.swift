import SwiftUI
import Observation
import AppKit
import FlowStore
import RequestSender

enum EditorTab: String, CaseIterable, Identifiable {
    case params
    case raw

    var id: String { rawValue }
}
