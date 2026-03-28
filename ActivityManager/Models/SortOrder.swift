import Foundation

nonisolated enum SortOrder: String, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU"
    case memory = "Memory"
    case name = "Name"
    case processes = "Processes"

    var id: String { rawValue }
}
