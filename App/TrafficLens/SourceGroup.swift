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

struct SourceGroup: Identifiable, Hashable {
    var name: String
    var count: Int
    var id: String { name }
}
