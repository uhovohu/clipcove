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

  var pasteStack: PasteStack?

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

  private var isFiltered: Bool {
    !searchQuery.isEmpty || selectedCategory != .all || !filter.isEmpty
  }

  var searchQuery: String = "" {
    didSet(previousSearchQuery) {
      guard searchQuery != previousSearchQuery else { return }
      throttler.throttle { [self] in
        applyFilterChange()
      }
    }
  }

  private func applyFilterChange() {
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

  @ObservationIgnored
  private var sessionLog: [Int: HistoryItem] = [:]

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
  func load() async throws {
    let descriptor = FetchDescriptor<HistoryItem>()
    let results = try Storage.shared.context.fetch(descriptor)
    let decorators = sorter.sort(results).map { HistoryItemDecorator($0) }
    pinManager.load(from: decorators)
    allUnpinnedItems = decorators.filter(\.isUnpinned)
    if isFiltered {
      updateFilteredItems()
    } else {
      filteredPinnedItems = allPinnedItems
      filteredUnpinnedItems = allUnpinnedItems
    }

    limitHistorySize(to: Defaults[.size])

    updateShortcuts()
    // Ensure that panel size is proper *after* loading all items.
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  @MainActor
  private func limitHistorySize(to maxSize: Int) {
    if allUnpinnedItems.count >= maxSize {
      allUnpinnedItems[maxSize...].forEach(delete)
    }
  }

  @MainActor
  func insertIntoStorage(_ item: HistoryItem) throws {
    logger.info("Inserting item with id '\(item.title)'")
    Storage.shared.context.insert(item)
    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()
  }

  @discardableResult
  @MainActor
  func add(_ item: HistoryItem) -> HistoryItemDecorator {
    if #available(macOS 15.0, *) {
      try? History.shared.insertIntoStorage(item)
    } else {
      // On macOS 14 the history item needs to be inserted into storage directly after creating it.
      // It was already inserted after creation in Clipboard.swift
    }

    var replacedPinnedItem: HistoryItemDecorator?
    if let existingHistoryItem = findSimilarItem(item) {
      if isModified(item) == nil {
        transferContents(from: existingHistoryItem, to: item)
      }
      item.firstCopiedAt = existingHistoryItem.firstCopiedAt
      item.numberOfCopies += existingHistoryItem.numberOfCopies
      item.pin = existingHistoryItem.pin
      item.title = existingHistoryItem.title
      if !item.fromMaccy {
        item.application = existingHistoryItem.application
      }
      logger.info("Removing duplicate item '\(item.title)'")
      if let existingDecorator = firstStoredItem(where: { $0.item == existingHistoryItem }) {
        cleanup(existingDecorator)
        allUnpinnedItems.removeAll { $0 == existingDecorator }
        if existingDecorator.isPinned {
          replacedPinnedItem = existingDecorator
        }
      }
      deleteFromStorage(existingHistoryItem)
    } else {
      Task {
        Notifier.notify(body: item.title, sound: .write)
      }
    }

    // Remove exceeding items. Do this after the item is added to avoid removing something
    // if a duplicate was found as then the size already stayed the same.
    limitHistorySize(to: item.pin == nil ? Defaults[.size] - 1 : Defaults[.size])

    sessionLog[Clipboard.shared.changeCount] = item

    let itemDecorator: HistoryItemDecorator
    if let pin = item.pin {
      itemDecorator = HistoryItemDecorator(item, shortcuts: KeyShortcut.create(character: pin))
      if let replacedPinnedItem {
        pinManager.replace(replacedPinnedItem, with: itemDecorator)
      } else {
        pinManager.add(itemDecorator)
      }
    } else {
      itemDecorator = HistoryItemDecorator(item)
      insertUnpinned(itemDecorator)
    }

    if !isFiltered {
      updateUnpinnedShortcuts()
    } else {
      updateFilteredItems()
    }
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
    try? block()
    logger.info("\(msg) After: \(dataCounts())")
  }

  @MainActor
  func clear() {
    withLogging("Clearing history") {
      allUnpinnedItems.forEach(cleanup)
      allUnpinnedItems.removeAll()
      filteredUnpinnedItems.removeAll()
      sessionLog.removeValues { $0.pin == nil }

      try? Storage.shared.context.transaction {
        try? Storage.shared.context.delete(
          model: HistoryItem.self,
          where: #Predicate { $0.pin == nil }
        )
        try? Storage.shared.context.delete(
          model: HistoryItemContent.self,
          where: #Predicate { $0.item?.pin == nil }
        )
      }
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    Clipboard.shared.clear()
    AppState.shared.popup.close()
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  @MainActor
  func clearAll() {
    withLogging("Clearing all history") {
      allPinnedItems.forEach(cleanup)
      allUnpinnedItems.forEach(cleanup)
      allUnpinnedItems.removeAll()
      filteredPinnedItems.removeAll()
      filteredUnpinnedItems.removeAll()
      pinManager.removeAll()
      sessionLog.removeAll()

      do {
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
      } catch {
        logger.error("Failed to clear storage: \(String(reflecting: error))")
      }
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    Clipboard.shared.clear()
    AppState.shared.popup.close()
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  @MainActor
  func delete(_ item: HistoryItemDecorator?) {
    guard let item else { return }

    cleanup(item)
    withLogging("Removing history item") {
      deleteFromStorage(item.item)
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    pinManager.remove(item)
    allUnpinnedItems.removeAll { $0 == item }
    filteredPinnedItems.removeAll { $0 == item }
    filteredUnpinnedItems.removeAll { $0 == item }
    sessionLog.removeValues { $0 == item.item }

    updateUnpinnedShortcuts()
    Task {
      AppState.shared.popup.needsResize = true
    }
  }

  @MainActor
  private func transferContents(from existingItem: HistoryItem, to newItem: HistoryItem) {
    deleteContents(of: newItem)
    newItem.contents = existingItem.contents
    existingItem.contents = []
  }

  @MainActor
  private func deleteFromStorage(_ item: HistoryItem) {
    deleteContents(of: item)
    Storage.shared.context.delete(item)
  }

  @MainActor
  private func deleteContents(of item: HistoryItem) {
    item.contents.forEach(Storage.shared.context.delete)
  }

  @MainActor
  private func cleanup(_ item: HistoryItemDecorator) {
    item.cleanupImages()
  }

  @MainActor
  func select(_ item: HistoryItemDecorator?, flags modifierFlags: NSEvent.ModifierFlags) {
    guard let item else {
      return
    }

    if modifierFlags.isEmpty {
      AppState.shared.popup.close()
      Clipboard.shared.copy(item.item, removeFormatting: Defaults[.removeFormattingByDefault])
      if Defaults[.pasteByDefault] {
        Clipboard.shared.paste()
      }
    } else {
      switch HistoryItemAction(modifierFlags) {
      case .copy:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
      case .paste:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
        Clipboard.shared.paste()
      case .pasteWithoutFormatting:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item, removeFormatting: true)
        Clipboard.shared.paste()
      case .unknown:
        return
      }
    }

    Task {
      searchQuery = ""
    }
  }

  @MainActor
  func startPasteStack(selection: inout Selection<HistoryItemDecorator>, flags modifierFlags: NSEvent.ModifierFlags) {
    guard AppState.shared.multiSelectionEnabled else { return }
    guard let item = selection.first else { return }
    PasteStack.initializeIfNeeded()

    let stack = PasteStack(items: selection.items, modifierFlags: modifierFlags)
    pasteStack = stack

    logger.info("Initialising PasteStack with \(stack.items.count) items")
    logger.info("Copying \(item.item.title) from PasteStack")

    if modifierFlags.isEmpty {
      AppState.shared.popup.close()
      Clipboard.shared.copy(item.item, removeFormatting: Defaults[.removeFormattingByDefault])
    } else {
      switch HistoryItemAction(modifierFlags) {
      case .copy:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
      case .paste:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
      case .pasteWithoutFormatting:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item, removeFormatting: true)
        Clipboard.shared.paste()
      case .unknown:
        return
      }
    }

    Task {
      searchQuery = ""
    }
  }

  func handlePasteStack() {
    guard let stack = pasteStack else {
      return
    }

    guard let pasted = stack.items.first else {
      pasteStack = nil
      logger.info("PasteStack is empty")
      return
    }

    logger.info("PasteStack pasted \(pasted.item.title)")

    stack.items.removeFirst()

    guard let item = stack.items.first else {
      pasteStack = nil
      logger.info("PasteStack is empty")
      return
    }

    logger.info("Copying \(item.item.title) from PasteStack. \(stack.items.count) items remaining in stack.")

    Task {
      if stack.modifierFlags.isEmpty {
        Clipboard.shared.copy(item.item, removeFormatting: Defaults[.removeFormattingByDefault])
      } else {
        switch HistoryItemAction(stack.modifierFlags) {
        case .copy:
          Clipboard.shared.copy(item.item)
        case .paste:
          Clipboard.shared.copy(item.item)
        case .pasteWithoutFormatting:
          Clipboard.shared.copy(item.item, removeFormatting: true)
        case .unknown:
          return
        }
      }
    }
  }

  func interruptPasteStack() {
    guard pasteStack != nil else {
      return
    }
    logger.info("Interrupting PasteStack")
    pasteStack = nil
  }

  @MainActor
  func togglePin(_ item: HistoryItemDecorator?) {
    guard let item else { return }

    let wasPinned = item.isPinned
    pinManager.toggle(item)
    guard item.isPinned != wasPinned else { return }

    if wasPinned {
      insertUnpinned(item)
    } else {
      allUnpinnedItems.removeAll { $0 == item }
    }

    searchQuery = ""
    if isFiltered {
      updateFilteredItems()
    } else {
      updateUnpinnedShortcuts()
    }
    if item.isUnpinned {
      AppState.shared.navigator.scrollTarget = item.id
    }
  }

  @MainActor
  func movePin(from source: IndexSet, to destination: Int) {
    guard searchQuery.isEmpty else { return }
    pinManager.move(from: source, to: destination)
  }

  @MainActor
  func updatePin(_ item: HistoryItem, to pin: String) {
    guard let itemDecorator = firstStoredItem(where: { $0.item.id == item.id }) else { return }

    let wasPinned = itemDecorator.isPinned
    pinManager.updatePin(of: itemDecorator, to: pin)
    if !wasPinned && itemDecorator.isPinned {
      allUnpinnedItems.removeAll { $0 == itemDecorator }
    }
    updateShortcuts()
  }

  @MainActor
  private func findSimilarItem(_ item: HistoryItem) -> HistoryItem? {
    if let duplicate = firstStoredItem(where: { $0.item != item && $0.item.supersedes(item) }) {
      return duplicate.item
    }

    return isModified(item)
  }

  private func isModified(_ item: HistoryItem) -> HistoryItem? {
    if let modified = item.modified, sessionLog.keys.contains(modified) {
      return sessionLog[modified]
    }

    return nil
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
      if let pin = item.item.pin {
        item.shortcuts = KeyShortcut.create(character: pin)
      }
    }

    updateUnpinnedShortcuts()
  }

  @MainActor
  private func updateTitlesForSpecialSymbols() {
    for item in items where item.item.imageData == nil {
      updateTitle(item: item, title: item.item.generateTitle())
    }
  }

  @MainActor
  private func updateTitle(item: HistoryItemDecorator, title: String) {
    item.title = title
    item.item.title = title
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
