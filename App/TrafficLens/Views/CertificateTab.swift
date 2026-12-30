import SwiftUI
import AppKit
import CertificateKit

enum CertificateTab: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
}
