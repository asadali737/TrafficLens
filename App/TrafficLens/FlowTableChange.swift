
enum FlowTableChange {
    case reload
    case insert(row: Int)
    case update(row: Int)
    case remove(row: Int)
    case clear
}
