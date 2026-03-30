import Foundation

nonisolated enum SortOrder: String, CaseIterable, Identifiable, Sendable {
  case cpu = "CPU"
  case memory = "Memory"
  case name = "Name"
  case processes = "Processes"
  case diskPercent = "Disk %"
  case diskRead = "Disk Read"
  case diskWrite = "Disk Write"

  var id: String { rawValue }
}
