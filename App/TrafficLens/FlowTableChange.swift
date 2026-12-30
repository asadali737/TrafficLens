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

enum FlowTableChange {
    case reload
    case insert(row: Int)
    case update(row: Int)
    case remove(row: Int)
    case clear
}
