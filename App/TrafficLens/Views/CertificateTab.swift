import SwiftUI

enum CertificateTab: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
}
