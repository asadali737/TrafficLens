
struct SourceGroup: Identifiable, Hashable {
    var name: String
    var count: Int
    var id: String { name }
}
