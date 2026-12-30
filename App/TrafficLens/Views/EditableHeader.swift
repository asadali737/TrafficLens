import Foundation

struct EditableHeader: Identifiable, Equatable {
    let id = UUID()
    var enabled: Bool
    var name: String
    var value: String
}
