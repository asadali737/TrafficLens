import Foundation

struct EditableQueryItem: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var value: String
}
