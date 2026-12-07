// swiftlint:disable file_length
import AppKit.NSRunningApplication
import Defaults
import Foundation
import Logging
import Observation
import Sauce
import Settings
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

nonisolated enum HistoryCategory: String, CaseIterable, Identifiable, Defaults.Serializable {
  case all
  case pinned
  case text
  case image
  case file
  case link
  case video
  case audio
  case document
  case archive
  case application

  static let configurableCases: [HistoryCategory] = allCases.filter { $0 != .all }

  static func displayedCategories(
    showCategories: Bool,
    visibleCategories: Set<HistoryCategory>
  ) -> [HistoryCategory] {
    guard showCategories else { return [] }
    let selected = configurableCases.filter { visibleCategories.contains($0) }
    guard !selected.isEmpty else { return [] }
    return [.all] + selected
  }

  var id: Self { self }

  var titleLocalizationKey: String {
    switch self {
    case .video, .audio, .document, .archive, .application:
      return "filter_type_\(rawValue)"
    default:
      return "category_\(rawValue)"
    }
  }
  var titleKey: LocalizedStringKey { LocalizedStringKey(titleLocalizationKey) }

  @MainActor
  func matches(_ decorator: HistoryItemDecorator) -> Bool {
    let item = decorator.item
    switch self {
    case .all:
      return true
    case .pinned:
      return decorator.isPinned
    case .image:
      return HistoryFilterType.image.matches(decorator)
    case .file:
      return !item.hasImageContent && !item.fileURLs.isEmpty
    case .link:
      return item.isLink
    case .text:
      return !item.hasImageContent && item.fileURLs.isEmpty && !item.isLink && item.hasTextContent
    case .video:
      return HistoryFilterType.video.matches(decorator)
    case .audio:
      return HistoryFilterType.audio.matches(decorator)
    case .document:
      return HistoryFilterType.document.matches(decorator)
    case .archive:
      return HistoryFilterType.archive.matches(decorator)
    case .application:
      return HistoryFilterType.application.matches(decorator)
    }
  }
}

enum HistoryFilterType: String, CaseIterable, Identifiable {
  case text
  case image
  case file
  case video
  case audio
  case document
  case archive
  case application

  var id: Self { self }

  var titleKey: LocalizedStringKey {
    switch self {
    case .text: return "filter_type_text"
    case .image: return "filter_type_image"
    case .file: return "filter_type_file"
    case .video: return "filter_type_video"
    case .audio: return "filter_type_audio"
    case .document: return "filter_type_document"
    case .archive: return "filter_type_archive"
    case .application: return "filter_type_application"
    }
  }

  var symbolName: String {
    switch self {
    case .text: return "doc.text"
    case .image: return "photo"
    case .file: return "doc"
    case .video: return "video"
    case .audio: return "music.note"
    case .document: return "doc.richtext"
    case .archive: return "archivebox"
    case .application: return "square.stack.3d.up"
    }
  }

  private static let videoTypes: [UTType] = [.movie, .video]
  private static let audioTypes: [UTType] = [.audio]
  private static let documentTypes: [UTType] = [
    .pdf,
    .presentation,
    .spreadsheet,
    .text,
    .rtf,
    .rtfd,
    .epub,
    UTType("com.microsoft.word.doc"),
    UTType("org.openxmlformats.wordprocessingml.document"),
    UTType("com.apple.iwork.pages.pages"),
    UTType("com.apple.iwork.pages.sffpages"),
    UTType("org.oasis-open.opendocument.text")
  ].compactMap { $0 }
  private static let archiveTypes: [UTType] = [
    .archive,
    UTType("com.rarlab.rar-archive")
  ].compactMap { $0 }
  private static let applicationTypes: [UTType] = [.application, .applicationBundle]

  func matches(_ decorator: HistoryItemDecorator) -> Bool {
    let item = decorator.item
    switch self {
    case .text:
      return !item.hasImageContent && item.fileURLs.isEmpty && item.hasTextContent
    case .image:
      return item.hasImageContent
    case .file:
      return !item.fileURLs.isEmpty
    case .video:
      return matchesAnyFileURL(item.fileURLs) { type, _ in
        Self.videoTypes.contains { type.conforms(to: $0) }
      }
    case .audio:
      return matchesAnyFileURL(item.fileURLs) { type, _ in
        Self.audioTypes.contains { type.conforms(to: $0) }
      }
    case .document:
      return matchesAnyFileURL(item.fileURLs) { type, _ in
        !type.conforms(to: .image) && Self.documentTypes.contains { type.conforms(to: $0) }
      }
    case .archive:
      return matchesAnyFileURL(item.fileURLs) { type, ext in
        ext == "rar" || Self.archiveTypes.contains { type.conforms(to: $0) }
      }
    case .application:
      return matchesAnyFileURL(item.fileURLs) { type, _ in
        Self.applicationTypes.contains { type.conforms(to: $0) }
      }
    }
  }

  private func matchesAnyFileURL(_ urls: [URL], predicate: (UTType, String) -> Bool) -> Bool {
    guard !urls.isEmpty else { return false }
    return urls.contains { url in
      let ext = url.pathExtension.lowercased()
      let resolvedType = (!ext.isEmpty ? UTType(filenameExtension: ext) : nil)
        ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
      guard let resolvedType else { return false }
      return predicate(resolvedType, ext)
    }
  }
}

enum HistoryDatePreset: String, CaseIterable, Identifiable {
  case today
  case yesterday
  case thisWeek
  case thisMonth

  var id: Self { self }

  var titleKey: LocalizedStringKey {
    switch self {
    case .today: return "filter_date_today"
    case .yesterday: return "filter_date_yesterday"
    case .thisWeek: return "filter_date_this_week"
    case .thisMonth: return "filter_date_this_month"
    }
  }

  var symbolName: String {
    switch self {
    case .today: return "sun.max"
    case .yesterday: return "sunrise"
    case .thisWeek: return "calendar"
    case .thisMonth: return "calendar.badge.clock"
    }
  }
}

enum HistoryDateFilter: Equatable {
  case preset(HistoryDatePreset)
  case custom(start: Date, end: Date)

  func matches(_ date: Date, calendar: Calendar = .current, now: Date = .now) -> Bool {
    switch self {
    case .preset(.today):
      return calendar.isDate(date, inSameDayAs: now)
    case .preset(.yesterday):
      guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else {
        return false
      }
      return calendar.isDate(date, inSameDayAs: yesterday)
    case .preset(.thisWeek):
      guard let interval = calendar.dateInterval(of: .weekOfYear, for: now) else {
        return false
      }
      return interval.contains(date)
    case .preset(.thisMonth):
      guard let interval = calendar.dateInterval(of: .month, for: now) else {
        return false
      }
      return interval.contains(date)
    case let .custom(start, end):
      let lower = calendar.startOfDay(for: min(start, end))
      let upperDayStart = calendar.startOfDay(for: max(start, end))
      guard let upperExclusive = calendar.date(byAdding: .day, value: 1, to: upperDayStart) else {
        return date >= lower
      }
      return date >= lower && date < upperExclusive
    }
  }
}

struct HistorySourceApp: Identifiable, Equatable {
  static let universalClipboardID = "__universal_clipboard__"

  let id: String
  let name: String
  let applicationImage: ApplicationImage

  static func == (lhs: HistorySourceApp, rhs: HistorySourceApp) -> Bool {
    lhs.id == rhs.id && lhs.name == rhs.name
  }

  static func identifier(for item: HistoryItem) -> String? {
    if item.universalClipboard {
      return universalClipboardID
    }
    return item.application
  }
}

struct HistoryFilter: Equatable {
  var type: HistoryFilterType?
  var sourceAppID: String?
  var date: HistoryDateFilter?

  var isEmpty: Bool {
    type == nil && sourceAppID == nil && date == nil
  }

  func matches(_ decorator: HistoryItemDecorator, now: Date = .now) -> Bool {
    if let type, !type.matches(decorator) {
      return false
    }
    if let sourceAppID, HistorySourceApp.identifier(for: decorator.item) != sourceAppID {
      return false
    }
    if let date, !date.matches(decorator.item.lastCopiedAt, now: now) {
      return false
    }
    return true
  }
}

@Observable
class History: ItemsContainer { // swiftlint:disable:this type_body_length
  static let shared = History()
  let logger = Logger(label: "org.p0deje.Maccy")

  var items: ConcatenatedCollection<HistoryItemDecorator> {
    ConcatenatedCollection(pinnedItems, unpinnedItems)
  }
  var pinnedItems: [HistoryItemDecorator] {
    isFiltered ? filteredPinnedItems : allPinnedItems
  }
  var unpinnedItems: [HistoryItemDecorator] {
    isFiltered ? filteredUnpinnedItems : allUnpinnedItems
  }
  var availablePins: [String] { pinManager.availablePins }

  var firstPinnedItem: HistoryItemDecorator? { pinnedItems.first }
  var firstUnpinnedItem: HistoryItemDecorator? { unpinnedItems.first }

  var selectedCategory: HistoryCategory = .all {
    didSet {
      guard selectedCategory != oldValue else { return }
      applyFilterChange()
    }
  }

  var filter = HistoryFilter() {
    didSet {
      guard filter != oldValue else { return }
      applyFilterChange()
    }
  }

  var hasActiveFilters: Bool {
    !filter.isEmpty
  }

  var availableSourceApps: [HistorySourceApp] {
    var seen = Set<String>()
    var apps: [HistorySourceApp] = []
    for decorator in ConcatenatedCollection(allPinnedItems, allUnpinnedItems) {
      guard let id = HistorySourceApp.identifier(for: decorator.item),
            seen.insert(id).inserted,
            let name = decorator.application else {
        continue
      }
      apps.append(
        HistorySourceApp(
          id: id,
          name: name,
          applicationImage: decorator.applicationImage
        )
      )
    }
    return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  var canReorderPins: Bool {
    selectedCategory == .all && searchQuery.isEmpty && filter.isEmpty
  }

  private var isFiltered: Bool {
    !canReorderPins
  }

  @ObservationIgnored
  private var appliedSearchQuery: String = ""
  @ObservationIgnored
  private var hasPendingSearchUpdate = false

  var searchQuery: String = "" {
    didSet(previousSearchQuery) {
      guard searchQuery != previousSearchQuery else { return }
      hasPendingSearchUpdate = true
      if searchQuery.isEmpty {
        flushSearchIfNeeded()
        return
      }
      throttler.throttle { [weak self] in
        self?.flushSearchIfNeeded()
      }
    }
  }

  @MainActor
  func flushSearchIfNeeded() {
    guard hasPendingSearchUpdate || appliedSearchQuery != searchQuery else { return }
    throttler.cancel()
    hasPendingSearchUpdate = false
    applyFilterChange()
  }

  func cancelPendingSearch() {
    throttler.cancel()
    hasPendingSearchUpdate = false
  }

  private func applyFilterChange() {
    throttler.cancel()
    hasPendingSearchUpdate = false
    appliedSearchQuery = searchQuery
    updateFilteredItems()
    if !isFiltered {
      AppState.shared.navigator.select(item: firstUnpinnedItem ?? firstPinnedItem)
    } else {
      AppState.shared.navigator.highlightFirst()
    }
    AppState.shared.popup.needsResize = true
  }

  var pressedShortcutItem: HistoryItemDecorator? {
    guard let event = NSApp.currentEvent else {
      return nil
    }
    return shortcutItem(for: event)
  }

  func shortcutItem(for event: NSEvent) -> HistoryItemDecorator? {
    let modifierFlags = event.modifierFlags
      .intersection(.deviceIndependentFlagsMask)
      .subtracting(.capsLock)

    guard HistoryItemAction(modifierFlags) != .unknown else {
      return nil
    }

    let key = Sauce.shared.key(for: Int(event.keyCode))
    return items.first { $0.shortcuts.contains(where: { $0.key == key }) }
  }

  private let search = Search()
  private let sorter = Sorter()
  private let throttler = Throttler(minimumDelay: 0.2)
  private let pinManager = PinManager()
  private var allPinnedItems: [HistoryItemDecorator] { pinManager.pinnedItems }
  private var allUnpinnedItems: [HistoryItemDecorator] = []
  private var filteredPinnedItems: [HistoryItemDecorator] = []
  private var filteredUnpinnedItems: [HistoryItemDecorator] = []

  private static let maxSessionLogEntries = 100

  @ObservationIgnored
  private var sessionLog: [Int: UUID] = [:]
  @ObservationIgnored
  private var sessionLogOrder: [Int] = []

#if DEBUG
  static let isRunningUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
#endif

  init() {
    #if DEBUG
    guard !Self.isRunningUnitTests else { return }
    #endif

    Task {
      for await _ in Defaults.updates(.pasteByDefault, initial: false) {
        updateShortcuts()
      }
    }

    Task {
      for await _ in Defaults.updates(.sortBy, initial: false) {
        try? await load()
      }
    }

    Task {
      for await _ in Defaults.updates(.showSpecialSymbols, initial: false) {
        updateTitlesForSpecialSymbols()
      }
    }

    Task {
      for await _ in Defaults.updates(.showCategories, initial: false) {
        syncCategoryVisibility()
      }
    }

    Task {
      for await _ in Defaults.updates(.visibleCategories, initial: false) {
        syncCategoryVisibility()
      }
    }
  }

  private func syncCategoryVisibility() {
    let displayed = HistoryCategory.displayedCategories(
      showCategories: Defaults[.showCategories],
      visibleCategories: Defaults[.visibleCategories]
    )
    if selectedCategory != .all && !displayed.contains(selectedCategory) {
      selectedCategory = .all
    }
    if displayed.isEmpty {
      AppState.shared.popup.categoryHeight = 0
    }
    AppState.shared.popup.needsResize = true
  }

  @MainActor
  private func normalizeLoadedItems(_ items: [HistoryItem]) {
    var needsSave = false
    for item in items {
      if item.stableID == nil {
        item.stableID = UUID()
        needsSave = true
      }
      if let pin = item.pin {
        if pin.isEmpty {
          item.isPinned = true
          item.pin = nil
          needsSave = true
        } else if !item.isPinned {
          item.isPinned = true
          needsSave = true
        }
      }
    }
    if needsSave {
      try? Storage.shared.context.save()
    }
  }

  @MainActor
  func load() async throws {
    let descriptor = FetchDescriptor<HistoryItem>()
    let results = try Storage.shared.context.fetch(descriptor)
    normalizeLoadedItems(results)
    let previousPinned = allPinnedItems
    let previousUnpinned = allUnpinnedItems
    let decorators = sorter.sort(results).map { HistoryItemDecorator($0) }
    previousPinned.forEach(cleanup)
    previousUnpinned.forEach(cleanup)
    pinManager.load(from: decorators)
    allUnpinnedItems = decorators.filter(\.isUnpinned)
    if isFiltered {
      updateFilteredItems()
    } else {
      filteredPinnedItems = allPinnedItems
      filteredUnpinnedItems = allUnpinnedItems
    }

    limitHistorySize(to: Defaults[.size])
    pruneSessionLog(keeping: storedItemIDs())

    updateShortcuts()
    reconcileActiveTargets()
    // Ensure that panel size is proper *after* loading all items.
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  @MainActor
  private func limitHistorySize(to maxSize: Int) {
    let limit = max(0, maxSize)
    if allUnpinnedItems.count > limit {
      Array(allUnpinnedItems[limit...]).forEach { _ = delete($0) }
    }
  }

  @MainActor
  func insertIntoStorage(_ item: HistoryItem) throws {
    logger.info("Inserting history item")
    Storage.shared.context.insert(item)
    Storage.shared.context.processPendingChanges()
    try Storage.shared.context.save()
  }

  @discardableResult
  @MainActor
  func add(_ item: HistoryItem) -> HistoryItemDecorator {
    let isFromMaccy = item.fromMaccy
    let modifiedExisting = isModified(item)

    if let existingDecorator = findSimilarDecorator(item, modifiedMatch: modifiedExisting) {
      let existingItem = existingDecorator.item
      let isModifiedUpdate = modifiedExisting != nil

      if isModifiedUpdate {
        deleteContents(of: existingItem)
        let incomingContents = item.contents
        item.contents = []
        if #available(macOS 15.0, *) {
          incomingContents.forEach(Storage.shared.context.insert)
        }
        existingItem.contents = incomingContents
        existingDecorator.cleanupImages()
      }

      existingItem.lastCopiedAt = item.lastCopiedAt
      existingItem.numberOfCopies += item.numberOfCopies
      if !isFromMaccy, let application = item.application {
        existingItem.application = application
        existingDecorator.applicationImage = ApplicationImageCache.shared.getImage(item: existingItem)
      }

      if #unavailable(macOS 15.0) {
        deleteFromStorage(item)
      }

      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()

      if isModifiedUpdate {
        if existingItem.customTitle == nil {
          existingItem.title = existingItem.generateTitle()
        }
        existingDecorator.refreshDisplayTitle()
      }

      if existingDecorator.isUnpinned {
        allUnpinnedItems.removeAll { $0 == existingDecorator }
        insertUnpinned(existingDecorator)
      }

      limitHistorySize(to: Defaults[.size])
      recordSessionLog(changeCount: Clipboard.shared.changeCount, itemID: existingDecorator.id)

      if !isFiltered {
        updateUnpinnedShortcuts()
      } else {
        updateFilteredItems()
      }
      reconcileActiveTargets()
      AppState.shared.popup.needsResize = true
      return existingDecorator
    }

    if #available(macOS 15.0, *) {
      try? History.shared.insertIntoStorage(item)
    } else {
      // On macOS 14 the history item needs to be inserted into storage directly after creating it.
      // It was already inserted after creation in Clipboard.swift
    }

    Task {
      Notifier.notify(sound: .write)
    }

    // Remove exceeding items. Do this after the item is added to avoid removing something
    // if a duplicate was found as then the size already stayed the same.
    limitHistorySize(to: item.isPinnedItem ? Defaults[.size] : Defaults[.size] - 1)

    let itemDecorator: HistoryItemDecorator
    if item.isPinnedItem {
      let shortcuts = item.pin.flatMap { $0.isEmpty ? nil : KeyShortcut.create(character: $0) } ?? []
      itemDecorator = HistoryItemDecorator(item, shortcuts: shortcuts)
      pinManager.add(itemDecorator)
    } else {
      itemDecorator = HistoryItemDecorator(item)
      insertUnpinned(itemDecorator)
    }

    recordSessionLog(changeCount: Clipboard.shared.changeCount, itemID: itemDecorator.id)

    if !isFiltered {
      updateUnpinnedShortcuts()
    } else {
      updateFilteredItems()
    }
    reconcileActiveTargets()
    AppState.shared.popup.needsResize = true
    return itemDecorator
  }

  @MainActor
  private func withLogging(_ msg: String, _ block: () throws -> Void) rethrows {
    func dataCounts() -> String {
      let historyItemCount = try? Storage.shared.context.fetchCount(FetchDescriptor<HistoryItem>())
      let historyContentCount = try? Storage.shared.context.fetchCount(FetchDescriptor<HistoryItemContent>())
      return "HistoryItem=\(historyItemCount ?? 0) HistoryItemContent=\(historyContentCount ?? 0)"
    }

    logger.info("\(msg) Before: \(dataCounts())")
    defer {
      logger.info("\(msg) After: \(dataCounts())")
    }
    try block()
  }

  @MainActor
  private func reloadAfterStorageFailure() {
    Storage.shared.context.rollback()
    do {
      let descriptor = FetchDescriptor<HistoryItem>()
      let results = try Storage.shared.context.fetch(descriptor)
      normalizeLoadedItems(results)
      let decorators = sorter.sort(results).map { HistoryItemDecorator($0) }
      allPinnedItems.forEach(cleanup)
      allUnpinnedItems.forEach(cleanup)
      pinManager.load(from: decorators)
      allUnpinnedItems = decorators.filter(\.isUnpinned)
      if isFiltered {
        updateFilteredItems()
      } else {
        filteredPinnedItems = allPinnedItems
        filteredUnpinnedItems = allUnpinnedItems
      }
      clearSessionLog()
      updateShortcuts()
      reconcileActiveTargets()
      AppState.shared.popup.needsResize = true
    } catch {
      logger.error("Failed to reload history after storage error: \(String(reflecting: error))")
    }
  }

  @MainActor
  func clear() {
    do {
      try withLogging("Clearing history") {
        let context = Storage.shared.context
        try context.transaction {
          try context.delete(
            model: HistoryItem.self,
            where: #Predicate { !$0.isPinned && $0.pin == nil }
          )
          try context.delete(
            model: HistoryItemContent.self,
            where: #Predicate { $0.item?.isPinned == false && $0.item?.pin == nil }
          )
        }
        context.processPendingChanges()
        try context.save()
      }
    } catch {
      logger.error("Failed to clear history: \(String(reflecting: error))")
      reloadAfterStorageFailure()
      return
    }

    allUnpinnedItems.forEach(cleanup)
    allUnpinnedItems.removeAll()
    filteredUnpinnedItems.removeAll()
    pruneSessionLog(keeping: Set(allPinnedItems.map(\.id)))
    reconcileActiveTargets()

    Clipboard.shared.clear()
    AppState.shared.popup.close()
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  @MainActor
  func clearAll() {
    do {
      try withLogging("Clearing all history") {
        let context = Storage.shared.context
        try context.transaction {
          // Bulk deletion cannot remove children with live inverse relationships.
          try context.delete(
            model: HistoryItemContent.self,
            where: #Predicate { $0.item == nil }
          )
          try context.delete(model: HistoryItem.self)
          try context.delete(model: HistoryItemContent.self)
        }
        context.processPendingChanges()
        try context.save()
      }
    } catch {
      logger.error("Failed to clear storage: \(String(reflecting: error))")
      reloadAfterStorageFailure()
      return
    }

    allPinnedItems.forEach(cleanup)
    allUnpinnedItems.forEach(cleanup)
    allUnpinnedItems.removeAll()
    filteredPinnedItems.removeAll()
    filteredUnpinnedItems.removeAll()
    pinManager.removeAll()
    clearSessionLog()
    reconcileActiveTargets()

    Clipboard.shared.clear()
    AppState.shared.popup.close()
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  private func dateRangeBounds(
    from startDate: Date,
    to endDate: Date,
    calendar: Calendar = .current
  ) -> (lower: Date, upperExclusive: Date)? {
    let lower = calendar.startOfDay(for: startDate)
    let upperDayStart = calendar.startOfDay(for: endDate)
    guard lower <= upperDayStart,
          let upperExclusive = calendar.date(byAdding: .day, value: 1, to: upperDayStart) else {
      return nil
    }
    return (lower, upperExclusive)
  }

  @MainActor
  func countItems(from startDate: Date, to endDate: Date, keepPinned: Bool) -> Int {
    guard let bounds = dateRangeBounds(from: startDate, to: endDate) else {
      return 0
    }

    let matches: (HistoryItemDecorator) -> Bool = { decorator in
      let date = decorator.item.lastCopiedAt
      return date >= bounds.lower && date < bounds.upperExclusive
    }

    let unpinnedCount = allUnpinnedItems.reduce(0) { $0 + (matches($1) ? 1 : 0) }
    if keepPinned {
      return unpinnedCount
    }
    return unpinnedCount + allPinnedItems.reduce(0) { $0 + (matches($1) ? 1 : 0) }
  }

  @discardableResult
  @MainActor
  func deleteItems(from startDate: Date, to endDate: Date, keepPinned: Bool) -> Bool {
    guard let bounds = dateRangeBounds(from: startDate, to: endDate) else {
      return true
    }

    let matches: (HistoryItemDecorator) -> Bool = { decorator in
      let date = decorator.item.lastCopiedAt
      return date >= bounds.lower && date < bounds.upperExclusive
    }

    let pinnedTargets = keepPinned ? [] : allPinnedItems.filter(matches)
    let unpinnedTargets = allUnpinnedItems.filter(matches)
    guard !pinnedTargets.isEmpty || !unpinnedTargets.isEmpty else {
      return true
    }

    let pinnedSnapshots = pinnedTargets.map { ($0, $0.item.pin) }
    let allTargets = pinnedTargets + unpinnedTargets

    do {
      try withLogging("Removing history items in date range") {
        let context = Storage.shared.context
        for target in allTargets {
          deleteFromStorage(target.item)
        }
        context.processPendingChanges()
        try context.save()
      }
    } catch {
      logger.error("Failed to delete history items in date range: \(String(reflecting: error))")
      reloadAfterStorageFailure()
      return false
    }

    let removedIDs = Set(allTargets.map(\.id))
    allTargets.forEach(cleanup)
    for (pinnedTarget, pin) in pinnedSnapshots {
      pinManager.remove(pinnedTarget, pin: pin)
    }
    allUnpinnedItems.removeAll { removedIDs.contains($0.id) }
    filteredPinnedItems.removeAll { removedIDs.contains($0.id) }
    filteredUnpinnedItems.removeAll { removedIDs.contains($0.id) }
    pruneSessionLog(keeping: storedItemIDs())
    updateShortcuts()
    reconcileActiveTargets()
    Task {
      AppState.shared.popup.needsResize = true
    }
    return true
  }

  @discardableResult
  @MainActor
  func delete(_ item: HistoryItemDecorator?) -> Bool {
    guard let item, let currentItem = storedItem(withID: item.id) else { return false }

    let preferredSelectionID: UUID? = if AppState.shared.navigator.leadSelection == currentItem.id {
      nearestVisible(to: currentItem) { $0.id != currentItem.id }?.id
    } else {
      nil
    }

    let pin = currentItem.item.pin
    do {
      try withLogging("Removing history item") {
        let context = Storage.shared.context
        deleteFromStorage(currentItem.item)
        context.processPendingChanges()
        try context.save()
      }
    } catch {
      logger.error("Failed to delete history item: \(String(reflecting: error))")
      reloadAfterStorageFailure()
      return false
    }

    cleanup(currentItem)
    pinManager.remove(currentItem, pin: pin)
    allUnpinnedItems.removeAll { $0 == currentItem }
    filteredPinnedItems.removeAll { $0 == currentItem }
    filteredUnpinnedItems.removeAll { $0 == currentItem }
    removeSessionLogEntries(forItemID: currentItem.id)
    AppState.shared.removeCheckedID(currentItem.id)

    updateUnpinnedShortcuts()
    reconcileActiveTargets(preferredSelectionID: preferredSelectionID)
    Task {
      AppState.shared.popup.needsResize = true
    }
    return true
  }

  @MainActor
  private func deleteFromStorage(_ item: HistoryItem) {
    deleteContents(of: item)
    Storage.shared.context.delete(item)
  }

  @MainActor
  private func deleteContents(of item: HistoryItem) {
    let contents = item.contents
    item.contents = []
    for content in contents {
      content.item = nil
      Storage.shared.context.delete(content)
    }
  }

  @MainActor
  private func cleanup(_ item: HistoryItemDecorator) {
    item.cleanupImages()
  }

  @MainActor
  func select(_ item: HistoryItemDecorator?, flags modifierFlags: NSEvent.ModifierFlags) {
    guard let item,
          let currentItem = storedItem(withID: item.id),
          !currentItem.item.isDeleted,
          currentItem.item.modelContext != nil else {
      return
    }

    let targetApplication = AppState.shared.appDelegate?.popover.previousApplication

    if modifierFlags.isEmpty {
      AppState.shared.popup.close()
      let copiedChangeCount = Clipboard.shared.copy(
        currentItem.item,
        removeFormatting: Defaults[.removeFormattingByDefault]
      )
      if Defaults[.pasteByDefault] {
        Clipboard.shared.paste(to: targetApplication, expectedChangeCount: copiedChangeCount)
      }
    } else {
      switch HistoryItemAction(modifierFlags) {
      case .copy:
        AppState.shared.popup.close()
        Clipboard.shared.copy(currentItem.item)
      case .paste:
        AppState.shared.popup.close()
        let copiedChangeCount = Clipboard.shared.copy(currentItem.item)
        Clipboard.shared.paste(to: targetApplication, expectedChangeCount: copiedChangeCount)
      case .pasteWithoutFormatting:
        AppState.shared.popup.close()
        let copiedChangeCount = Clipboard.shared.copy(currentItem.item, removeFormatting: true)
        Clipboard.shared.paste(to: targetApplication, expectedChangeCount: copiedChangeCount)
      case .unknown:
        return
      }
    }

    Task {
      searchQuery = ""
    }
  }

  @MainActor
  func togglePin(_ item: HistoryItemDecorator?) {
    guard let item, let currentItem = storedItem(withID: item.id) else { return }

    let wasPinned = currentItem.isPinned
    pinManager.toggle(currentItem)
    guard currentItem.isPinned != wasPinned else { return }

    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()

    if wasPinned {
      insertUnpinned(currentItem)
    } else {
      allUnpinnedItems.removeAll { $0 == currentItem }
    }

    searchQuery = ""
    if isFiltered {
      updateFilteredItems()
    } else {
      updateUnpinnedShortcuts()
    }
    reconcileActiveTargets()
    if currentItem.isUnpinned {
      AppState.shared.navigator.scrollTarget = currentItem.id
    }
  }

  @MainActor
  func movePin(from source: IndexSet, to destination: Int) {
    guard canReorderPins else { return }
    pinManager.move(from: source, to: destination)
  }

  @MainActor
  func updatePin(_ item: HistoryItem, to pin: String?) {
    guard let itemDecorator = storedItem(withID: item.ensureStableID()) else { return }

    let wasPinned = itemDecorator.isPinned
    pinManager.updatePin(of: itemDecorator, to: pin)
    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()
    if !wasPinned && itemDecorator.isPinned {
      allUnpinnedItems.removeAll { $0 == itemDecorator }
    }
    updateShortcuts()
  }

  @MainActor
  func saveEdits(
    forItemID itemID: UUID,
    newTitle: String?,
    newPin: String?,
    updatePin: Bool,
    newPlainTextContent: String?
  ) -> Bool {
    guard let decorator = storedItem(withID: itemID),
          !decorator.item.isDeleted,
          decorator.item.modelContext != nil else {
      return false
    }

    let historyItem = decorator.item
    let oldPin = historyItem.pin
    let normalizedNewPin: String? = if let newPin, !newPin.isEmpty { newPin } else { nil }

    if updatePin {
      guard historyItem.isPinnedItem,
            pinManager.canUpdatePin(of: decorator, to: normalizedNewPin) else {
        return false
      }
    }

    var replacementData: Data?
    if let newPlainTextContent {
      guard let data = newPlainTextContent.data(using: .utf8) else {
        return false
      }
      replacementData = data
    }

    let context = Storage.shared.context

    if let newTitle, !historyItem.hasImageContent {
      historyItem.customTitle = newTitle
      historyItem.title = newTitle
    }

    if updatePin {
      historyItem.pin = normalizedNewPin
    }

    if let data = replacementData {
      let stringType = NSPasteboard.PasteboardType.string.rawValue
      let existingStringContent = historyItem.contents.first { $0.type == stringType }
      let removedContents = historyItem.contents.filter { $0 !== existingStringContent }

      if let existingStringContent {
        existingStringContent.value = data
        historyItem.contents = [existingStringContent]
      } else {
        let newContent = HistoryItemContent(type: stringType, value: data)
        context.insert(newContent)
        historyItem.contents = [newContent]
      }

      for content in removedContents {
        content.item = nil
        context.delete(content)
      }
    }

    do {
      context.processPendingChanges()
      try context.save()
    } catch {
      logger.error("Failed to save edits to history item: \(String(reflecting: error))")
      context.rollback()
      decorator.refreshDisplayTitle()
      return false
    }

    if updatePin {
      pinManager.applySavedPinChange(of: decorator, from: oldPin, to: normalizedNewPin)
      updateShortcuts()
    }

    decorator.refreshDisplayTitle()
    if isFiltered {
      updateFilteredItems()
    }
    reconcileActiveTargets()
    return true
  }

  @MainActor
  private func findSimilarDecorator(
    _ item: HistoryItem,
    modifiedMatch: HistoryItemDecorator?
  ) -> HistoryItemDecorator? {
    if let duplicate = firstStoredItem(where: { $0.item != item && $0.item.supersedes(item) }) {
      return duplicate
    }

    return modifiedMatch
  }

  @MainActor
  private func isModified(_ item: HistoryItem) -> HistoryItemDecorator? {
    guard let modified = item.modified,
          let id = sessionLog[modified] else {
      return nil
    }
    guard let decorator = storedItem(withID: id),
          !decorator.item.isDeleted,
          decorator.item.modelContext != nil else {
      sessionLog.removeValue(forKey: modified)
      sessionLogOrder.removeAll { $0 == modified }
      return nil
    }
    return decorator
  }

  private func recordSessionLog(changeCount: Int, itemID: UUID) {
    if sessionLog[changeCount] != nil {
      sessionLogOrder.removeAll { $0 == changeCount }
    }
    sessionLog[changeCount] = itemID
    sessionLogOrder.append(changeCount)

    while sessionLogOrder.count > Self.maxSessionLogEntries {
      let oldestKey = sessionLogOrder.removeFirst()
      sessionLog.removeValue(forKey: oldestKey)
    }
  }

  private func removeSessionLogEntries(forItemID id: UUID) {
    let keysToRemove = sessionLog.compactMap { key, value in
      value == id ? key : nil
    }
    guard !keysToRemove.isEmpty else { return }
    let removedSet = Set(keysToRemove)
    for key in keysToRemove {
      sessionLog.removeValue(forKey: key)
    }
    sessionLogOrder.removeAll { removedSet.contains($0) }
  }

  private func pruneSessionLog(keeping validIDs: Set<UUID>) {
    let keysToRemove = sessionLog.compactMap { key, value in
      validIDs.contains(value) ? nil : key
    }
    guard !keysToRemove.isEmpty else { return }
    let removedSet = Set(keysToRemove)
    for key in keysToRemove {
      sessionLog.removeValue(forKey: key)
    }
    sessionLogOrder.removeAll { removedSet.contains($0) }
  }

  private func clearSessionLog() {
    sessionLog.removeAll()
    sessionLogOrder.removeAll()
  }

  private func storedItemIDs() -> Set<UUID> {
    Set(allPinnedItems.map(\.id) + allUnpinnedItems.map(\.id))
  }

  private func visibleItem(withID id: UUID) -> HistoryItemDecorator? {
    pinnedItems.first { $0.id == id } ?? unpinnedItems.first { $0.id == id }
  }

  @MainActor
  private func reconcileActiveTargets(preferredSelectionID: UUID? = nil) {
    let appState = AppState.shared

    if !appState.checkedIDs.isEmpty {
      let validIDs = storedItemIDs()
      appState.checkedIDs.removeAll { !validIDs.contains($0) }
    }

    if let editingItem = appState.editingItem {
      if let current = storedItem(withID: editingItem.id),
         !current.item.isDeleted,
         current.item.modelContext != nil {
        if current !== editingItem {
          appState.editingItem = current
        }
      } else {
        appState.editingItem = nil
      }
    }

    if let lead = appState.navigator.leadHistoryItem {
      if let current = visibleItem(withID: lead.id) {
        if current !== lead {
          appState.navigator.selectWithoutScrolling(item: current)
        }
      } else if let preferredSelectionID, let preferred = visibleItem(withID: preferredSelectionID) {
        appState.navigator.select(item: preferred)
      } else {
        appState.navigator.select(item: firstUnpinnedItem ?? firstPinnedItem)
      }
    } else if let preferredSelectionID, let preferred = visibleItem(withID: preferredSelectionID) {
      appState.navigator.select(item: preferred)
    }
  }

  private func updateFilteredItems() {
    let now = Date.now
    let activeFilter = filter
    let matchesFilter: (HistoryItemDecorator) -> Bool = { decorator in
      activeFilter.isEmpty || activeFilter.matches(decorator, now: now)
    }

    let pinnedPool: [HistoryItemDecorator]
    let unpinnedPool: [HistoryItemDecorator]

    switch selectedCategory {
    case .all:
      pinnedPool = allPinnedItems.filter(matchesFilter)
      unpinnedPool = allUnpinnedItems.filter(matchesFilter)
    case .pinned:
      pinnedPool = allPinnedItems.filter(matchesFilter)
      unpinnedPool = []
    case .text, .image, .file, .link, .video, .audio, .document, .archive, .application:
      pinnedPool = allPinnedItems.filter { selectedCategory.matches($0) && matchesFilter($0) }
      unpinnedPool = allUnpinnedItems.filter { selectedCategory.matches($0) && matchesFilter($0) }
    }

    filteredPinnedItems = filteredItems(
      from: search.search(string: searchQuery, within: pinnedPool)
    )
    filteredUnpinnedItems = filteredItems(
      from: search.search(string: searchQuery, within: unpinnedPool)
    )

    updateUnpinnedShortcuts()
  }

  private func filteredItems(from results: [Search.SearchResult]) -> [HistoryItemDecorator] {
    results.map { result in
      let item = result.object
      item.highlight(searchQuery, result.ranges)

      return item
    }
  }

  func storedItem(withID id: UUID) -> HistoryItemDecorator? {
    firstStoredItem { $0.id == id }
  }

  private func firstStoredItem(
    where predicate: (HistoryItemDecorator) -> Bool
  ) -> HistoryItemDecorator? {
    allPinnedItems.first(where: predicate) ?? allUnpinnedItems.first(where: predicate)
  }

  private func insertUnpinned(_ item: HistoryItemDecorator) {
    let sortedItems = sorter.sort(allUnpinnedItems.map(\.item) + [item.item])
    guard let index = sortedItems.firstIndex(of: item.item) else { return }
    allUnpinnedItems.insert(item, at: index)
  }

  private func updateShortcuts() {
    for item in pinManager.pinnedItems {
      if let pin = item.item.pin, !pin.isEmpty {
        item.shortcuts = KeyShortcut.create(character: pin)
      } else {
        item.shortcuts = []
      }
    }

    updateUnpinnedShortcuts()
  }

  @MainActor
  private func updateTitlesForSpecialSymbols() {
    let showSpecialSymbols = Defaults[.showSpecialSymbols]
    for item in ConcatenatedCollection(allPinnedItems, allUnpinnedItems)
    where !item.item.hasImageContent {
      item.refreshDisplayTitle(showSpecialSymbols: showSpecialSymbols)
    }
    if isFiltered {
      updateFilteredItems()
    }
  }

  private func updateUnpinnedShortcuts() {
    let shortcutItems = unpinnedItems.filter(\.isVisible)
    for item in shortcutItems {
      item.shortcuts = []
    }

    var index = 1
    for item in shortcutItems.prefix(9) {
      item.shortcuts = KeyShortcut.create(character: String(index))
      index += 1
    }
  }
}
