import Foundation

nonisolated enum ProcessCategory: String, CaseIterable, Identifiable, Sendable {
    case app
    case background
    case system

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .app: return "Apps"
        case .background: return "Background"
        case .system: return "System"
        }
    }
}
