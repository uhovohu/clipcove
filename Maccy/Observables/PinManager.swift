import Defaults
import Foundation
import Observation
import SwiftUI

nonisolated struct PinOrder: Codable, Equatable, Defaults.Serializable {
  var pins: [String]
  var itemIDs: [UUID]?

  init(pins: [String] = [], itemIDs: [UUID]? = nil) {
    self.pins = Self.uniquePins(pins)
    self.itemIDs = itemIDs.map(Self.uniqueIDs)
  }

  mutating func reconcile(with assignedPins: [String], itemIDs assignedIDs: [UUID]) {
    let assignedPins = Self.uniquePins(assignedPins)
    let assignedPinSet = Set(assignedPins)
    pins = Self.uniquePins(pins).filter { assignedPinSet.contains($0) }

    for pin in assignedPins where !pins.contains(pin) {
      pins.append(pin)
    }

    if let existingIDs = itemIDs {
      let assignedIDs = Self.uniqueIDs(assignedIDs)
      let assignedIDSet = Set(assignedIDs)
      var nextIDs = Self.uniqueIDs(existingIDs).filter { assignedIDSet.contains($0) }
      for id in assignedIDs where !nextIDs.contains(id) {
        nextIDs.append(id)
      }
      itemIDs = nextIDs
    }
  }

  mutating func append(pin: String?, itemID: UUID) {
    if let pin, !pin.isEmpty, !pins.contains(pin) {
      pins.append(pin)
    }
    if var existingIDs = itemIDs, !existingIDs.contains(itemID) {
      existingIDs.append(itemID)
      itemIDs = existingIDs
    }
  }

  mutating func remove(pin: String?, itemID: UUID) {
    if let pin, !pin.isEmpty {
      pins.removeAll { $0 == pin }
    }
    if var existingIDs = itemIDs {
      existingIDs.removeAll { $0 == itemID }
      itemIDs = existingIDs
    }
  }

  mutating func replace(_ oldPin: String?, with newPin: String?, itemID: UUID) {
    if let newPin, !newPin.isEmpty {
      pins.removeAll { $0 == newPin }
      if let oldPin, !oldPin.isEmpty, let index = pins.firstIndex(of: oldPin) {
        pins[index] = newPin
      } else {
        pins.append(newPin)
      }
    } else if let oldPin, !oldPin.isEmpty {
      pins.removeAll { $0 == oldPin }
    }

    if var existingIDs = itemIDs, !existingIDs.contains(itemID) {
      existingIDs.append(itemID)
      itemIDs = existingIDs
    }
  }

  private static func uniquePins(_ pins: [String]) -> [String] {
    var uniquePins: [String] = []
    for pin in pins where !pin.isEmpty && !uniquePins.contains(pin) {
      uniquePins.append(pin)
    }
    return uniquePins
  }

  private static func uniqueIDs(_ ids: [UUID]) -> [UUID] {
    var uniqueIDs: [UUID] = []
    for id in ids where !uniqueIDs.contains(id) {
      uniqueIDs.append(id)
    }
    return uniqueIDs
  }
}

@Observable
final class PinManager {
  private(set) var pinnedItems: [HistoryItemDecorator] = []

  var availablePins: [String] {
    let assignedPins = Set(pinnedItems.compactMap { $0.storedItem?.pin ?? $0.pinKey }.filter { !$0.isEmpty })
    return HistoryItem.sortedPins(HistoryItem.supportedPins.subtracting(assignedPins))
  }

  func load(from items: [HistoryItemDecorator]) {
    pinnedItems = items.filter(\.isPinned)
    reconcileOrder()
    sortPinnedItems()
  }

  func toggle(_ item: HistoryItemDecorator) {
    if item.isPinned {
      unpin(item)
    } else {
      pin(item)
    }
  }

  func add(_ item: HistoryItemDecorator) {
    guard item.isPinned, !pinnedItems.contains(item) else { return }
    pinnedItems.append(item)
    reconcileOrder()
    sortPinnedItems()
  }

  func replace(_ oldItem: HistoryItemDecorator, with newItem: HistoryItemDecorator) {
    guard newItem.isPinned else { return }
    guard let index = pinnedItems.firstIndex(of: oldItem) else {
      add(newItem)
      return
    }
    pinnedItems[index] = newItem
  }

  func canUpdatePin(of item: HistoryItemDecorator, to pin: String?) -> Bool {
    guard let pin else {
      return item.isPinned
    }
    guard !pin.isEmpty, HistoryItem.supportedPins.contains(pin) else { return false }
    guard !pinnedItems.contains(where: { $0 != item && ($0.storedItem?.pin ?? $0.pinKey) == pin }) else { return false }
    return true
  }

  func applySavedPinChange(of item: HistoryItemDecorator, from oldPin: String?, to newPin: String?) {
    if item.isPinned && !pinnedItems.contains(item) {
      pinnedItems.append(item)
    }
    item.syncPinState(isPinned: item.isPinned, pinKey: newPin)

    var order = Defaults[.pinOrder]
    order.replace(oldPin, with: newPin, itemID: item.id)
    Defaults[.pinOrder] = order
    sortPinnedItems()
  }

  func updatePin(of item: HistoryItemDecorator, to pin: String?) {
    guard canUpdatePin(of: item, to: pin),
          let storedItem = item.storedItem else { return }
    guard storedItem.pin != pin || !storedItem.isPinned else { return }

    let oldPin = storedItem.pin
    storedItem.isPinned = true
    storedItem.pin = pin
    item.syncPinState(isPinned: true, pinKey: pin)
    applySavedPinChange(of: item, from: oldPin, to: pin)
  }

  func remove(_ item: HistoryItemDecorator, pin: String? = nil) {
    let resolvedPin = pin ?? item.storedItem?.pin ?? item.pinKey
    let wasPresent = pinnedItems.contains(item)
    pinnedItems.removeAll { $0 == item }

    guard wasPresent || resolvedPin != nil else { return }
    let pinToRemove: String? = if let resolvedPin, !resolvedPin.isEmpty,
                                  !pinnedItems.contains(where: { ($0.storedItem?.pin ?? $0.pinKey) == resolvedPin }) {
      resolvedPin
    } else {
      nil
    }
    var order = Defaults[.pinOrder]
    order.remove(pin: pinToRemove, itemID: item.id)
    Defaults[.pinOrder] = order
  }

  func removeAll() {
    pinnedItems.removeAll()
    Defaults[.pinOrder] = PinOrder()
  }

  /// Releases in-memory decorator references without modifying persisted pin ordering.
  func releaseLoadedItems() {
    pinnedItems.removeAll()
  }

  func move(from source: IndexSet, to destination: Int) {
    pinnedItems.moveElements(from: source, to: destination)
    Defaults[.pinOrder] = PinOrder(
      pins: pinnedItems.compactMap { $0.storedItem?.pin ?? $0.pinKey },
      itemIDs: pinnedItems.map(\.id)
    )
  }

  private func pin(_ item: HistoryItemDecorator) {
    guard item.isUnpinned, let storedItem = item.storedItem else { return }

    let pin = availablePins.randomElement()
    storedItem.isPinned = true
    storedItem.pin = pin
    item.syncPinState(isPinned: true, pinKey: pin)
    pinnedItems.append(item)

    var order = Defaults[.pinOrder]
    order.append(pin: pin, itemID: item.id)
    Defaults[.pinOrder] = order
    sortPinnedItems()
  }

  private func unpin(_ item: HistoryItemDecorator) {
    guard item.isPinned, let storedItem = item.storedItem else { return }

    let oldPin = storedItem.pin ?? item.pinKey
    storedItem.isPinned = false
    storedItem.pin = nil
    item.syncPinState(isPinned: false, pinKey: nil)
    pinnedItems.removeAll { $0 == item }

    let pinToRemove: String? = if let oldPin, !oldPin.isEmpty,
                                  !pinnedItems.contains(where: { ($0.storedItem?.pin ?? $0.pinKey) == oldPin }) {
      oldPin
    } else {
      nil
    }
    var order = Defaults[.pinOrder]
    order.remove(pin: pinToRemove, itemID: item.id)
    Defaults[.pinOrder] = order
  }

  private func reconcileOrder() {
    var order = Defaults[.pinOrder]
    order.reconcile(
      with: pinnedItems.compactMap { $0.storedItem?.pin ?? $0.pinKey },
      itemIDs: pinnedItems.map(\.id)
    )
    Defaults[.pinOrder] = order
  }

  private func sortPinnedItems() {
    let originalIndexes = Dictionary(
      uniqueKeysWithValues: pinnedItems.enumerated().map {
        ($0.element.id, $0.offset)
      }
    )
    let order = Defaults[.pinOrder]
    let pinOrder = order.pins
    let idOrder = order.itemIDs

    pinnedItems.sort { lhs, rhs in
      if let idOrder {
        let lhsIDIndex = idOrder.firstIndex(of: lhs.id) ?? Int.max
        let rhsIDIndex = idOrder.firstIndex(of: rhs.id) ?? Int.max
        if lhsIDIndex != rhsIDIndex {
          return lhsIDIndex < rhsIDIndex
        }
      }

      let lhsPin = lhs.storedItem?.pin ?? lhs.pinKey
      let rhsPin = rhs.storedItem?.pin ?? rhs.pinKey
      let lhsIndex =
        lhsPin.flatMap { $0.isEmpty ? nil : pinOrder.firstIndex(of: $0) } ?? Int.max
      let rhsIndex =
        rhsPin.flatMap { $0.isEmpty ? nil : pinOrder.firstIndex(of: $0) } ?? Int.max

      if lhsIndex != rhsIndex {
        return lhsIndex < rhsIndex
      }

      return (originalIndexes[lhs.id] ?? 0) < (originalIndexes[rhs.id] ?? 0)
    }
  }
}
