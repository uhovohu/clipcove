import AppKit
import Defaults

// swiftlint:disable identifier_name
// swiftlint:disable type_name
class Sorter {
  nonisolated enum By: String, CaseIterable, Identifiable, CustomStringConvertible, Defaults.Serializable, Sendable {
    case lastCopiedAt
    case firstCopiedAt
    case numberOfCopies

    var id: Self { self }

    var description: String {
      switch self {
      case .lastCopiedAt:
        return NSLocalizedString("LastCopiedAt", tableName: "StorageSettings", comment: "")
      case .firstCopiedAt:
        return NSLocalizedString("FirstCopiedAt", tableName: "StorageSettings", comment: "")
      case .numberOfCopies:
        return NSLocalizedString("NumberOfCopies", tableName: "StorageSettings", comment: "")
      }
    }
  }

  func sort(_ items: [HistoryItem], by: By = Defaults[.sortBy]) -> [HistoryItem] {
    let sortedUnpinned = items
      .filter { !$0.isPinnedItem }
      .sorted(by: { bySortingAlgorithm($0, $1, by) })

    let pinnedItems = items.filter { $0.isPinnedItem }
    let pinOrder = Defaults[.pinOrder].pins

    var pinnedByPin: [String: HistoryItem] = [:]
    for item in pinnedItems {
      if let pin = item.pin, !pin.isEmpty {
        pinnedByPin[pin] = item
      }
    }

    var orderedPinned: [HistoryItem] = pinOrder.compactMap { pinnedByPin[$0] }
    let orderedPinSet = Set(pinOrder)
    orderedPinned += pinnedItems.filter { item in
      guard let pin = item.pin, !pin.isEmpty else { return true }
      return !orderedPinSet.contains(pin)
    }

    return orderedPinned + sortedUnpinned
  }

  nonisolated static func shouldOrderBefore(
    _ lhs: HistoryIndexEntry,
    _ rhs: HistoryIndexEntry,
    by: By
  ) -> Bool {
    switch by {
    case .firstCopiedAt:
      return lhs.firstCopiedAt > rhs.firstCopiedAt
    case .numberOfCopies:
      return lhs.numberOfCopies > rhs.numberOfCopies
    default:
      return lhs.lastCopiedAt > rhs.lastCopiedAt
    }
  }

  nonisolated static func sortUnpinnedEntries(
    _ entries: [HistoryIndexEntry],
    by: By
  ) -> [HistoryIndexEntry] {
    entries.sorted { shouldOrderBefore($0, $1, by: by) }
  }

  nonisolated static func insertionIndex(
    for entry: HistoryIndexEntry,
    in sortedEntries: [HistoryIndexEntry],
    by: By
  ) -> Int {
    guard !sortedEntries.isEmpty else { return 0 }
    if shouldOrderBefore(entry, sortedEntries[0], by: by) {
      return 0
    }
    var low = 0
    var high = sortedEntries.count
    while low < high {
      let mid = low + (high - low) / 2
      if shouldOrderBefore(sortedEntries[mid], entry, by: by) {
        low = mid + 1
      } else {
        high = mid
      }
    }
    return low
  }

  private func bySortingAlgorithm(_ lhs: HistoryItem, _ rhs: HistoryItem, _ by: By) -> Bool {
    switch by {
    case .firstCopiedAt:
      return lhs.firstCopiedAt > rhs.firstCopiedAt
    case .numberOfCopies:
      return lhs.numberOfCopies > rhs.numberOfCopies
    default:
      return lhs.lastCopiedAt > rhs.lastCopiedAt
    }
  }

}
// swiftlint:enable identifier_name
// swiftlint:enable type_name
