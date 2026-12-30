import SwiftUI

enum RuleTab: String, CaseIterable, Identifiable {
    case include
    case exclude

    var id: String { rawValue }
}
