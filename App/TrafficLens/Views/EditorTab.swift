import SwiftUI

enum EditorTab: String, CaseIterable, Identifiable {
    case params
    case raw

    var id: String { rawValue }
}
