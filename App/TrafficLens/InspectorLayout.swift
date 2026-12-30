import Foundation
import Observation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FlowStore
import ProxyCore
import CertificateKit
import SimulatorKit
import RequestSender
import RuleEngine

enum InspectorLayout: String, CaseIterable, Identifiable {
    case horizontal
    case vertical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: return "Side by Side"
        case .vertical: return "Stacked"
        }
    }

    var symbol: String {
        switch self {
        case .horizontal: return "rectangle.split.2x1"
        case .vertical: return "rectangle.split.1x2"
        }
    }
}
