// swiftlint:disable file_length
import AppKit.NSRunningApplication
import Darwin
import Defaults
import Foundation
import Logging
import Observation
import os
import Sauce
import Settings
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

nonisolated enum HistoryCategory: String, CaseIterable, Identifiable, Defaults.Serializable, Sendable {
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

  func matches(_ entry: HistoryIndexEntry) -> Bool {
    switch self {
    case .all:
      return true
    case .pinned:
      return entry.isPinnedItem
    case .image:
      return entry.flags.contains(.hasImage)
    case .file:
      return !entry.flags.contains(.hasImage) && entry.flags.contains(.hasFile)
    case .link:
      return entry.flags.contains(.isLink)
    case .text:
      return !entry.flags.contains(.hasImage)
        && !entry.flags.contains(.hasFile)
        && !entry.flags.contains(.isLink)
        && entry.flags.contains(.hasText)
    case .video:
      return entry.flags.contains(.hasVideoFile)
    case .audio:
      return entry.flags.contains(.hasAudioFile)
    case .document:
      return entry.flags.contains(.hasDocumentFile)
    case .archive:
      return entry.flags.contains(.hasArchiveFile)
    case .application:
      return entry.flags.contains(.hasApplicationFile)
    }
  }

  @MainActor
  func matches(_ decorator: HistoryItemDecorator) -> Bool {
    let flags = decorator.kindFlags
    switch self {
    case .all:
      return true
    case .pinned:
      return decorator.isPinned
    case .image:
      return flags.contains(.hasImage)
    case .file:
      return !flags.contains(.hasImage) && flags.contains(.hasFile)
    case .link:
      return flags.contains(.isLink)
    case .text:
      return !flags.contains(.hasImage)
        && !flags.contains(.hasFile)
        && !flags.contains(.isLink)
        && flags.contains(.hasText)
    case .video:
      return flags.contains(.hasVideoFile)
    case .audio:
      return flags.contains(.hasAudioFile)
    case .document:
      return flags.contains(.hasDocumentFile)
    case .archive:
      return flags.contains(.hasArchiveFile)
    case .application:
      return flags.contains(.hasApplicationFile)
    }
  }
}

nonisolated enum HistoryFilterType: String, CaseIterable, Identifiable, Sendable {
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

  func matches(_ entry: HistoryIndexEntry) -> Bool {
    switch self {
    case .text:
      return !entry.flags.contains(.hasImage)
        && !entry.flags.contains(.hasFile)
        && entry.flags.contains(.hasText)
    case .image:
      return entry.flags.contains(.hasImage)
    case .file:
      return entry.flags.contains(.hasFile)
    case .video:
      return entry.flags.contains(.hasVideoFile)
    case .audio:
      return entry.flags.contains(.hasAudioFile)
    case .document:
      return entry.flags.contains(.hasDocumentFile)
    case .archive:
      return entry.flags.contains(.hasArchiveFile)
    case .application:
      return entry.flags.contains(.hasApplicationFile)
    }
  }

  @MainActor
  func matches(_ decorator: HistoryItemDecorator) -> Bool {
    let flags = decorator.kindFlags
    switch self {
    case .text:
      return !flags.contains(.hasImage) && !flags.contains(.hasFile) && flags.contains(.hasText)
    case .image:
      return flags.contains(.hasImage)
    case .file:
      return flags.contains(.hasFile)
    case .video:
      return flags.contains(.hasVideoFile)
    case .audio:
      return flags.contains(.hasAudioFile)
    case .document:
      return flags.contains(.hasDocumentFile)
    case .archive:
      return flags.contains(.hasArchiveFile)
    case .application:
      return flags.contains(.hasApplicationFile)
    }
  }
}

nonisolated enum HistoryDatePreset: String, CaseIterable, Identifiable, Sendable {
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

nonisolated enum HistoryDateFilter: Equatable, Sendable {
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
  nonisolated static let universalClipboardID = "__universal_clipboard__"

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

nonisolated struct HistoryFilter: Equatable, Sendable {
  var type: HistoryFilterType?
  var sourceAppID: String?
  var date: HistoryDateFilter?

  var isEmpty: Bool {
    type == nil && sourceAppID == nil && date == nil
  }

  func matches(_ entry: HistoryIndexEntry, now: Date = .now) -> Bool {
    if let type, !type.matches(entry) {
      return false
    }
    if let sourceAppID, entry.sourceAppID != sourceAppID {
      return false
    }
    if let date, !date.matches(entry.lastCopiedAt, now: now) {
      return false
    }
    return true
  }

  @MainActor
  func matches(_ decorator: HistoryItemDecorator, now: Date = .now) -> Bool {
    if let type, !type.matches(decorator) {
      return false
    }
    if let sourceAppID, decorator.sourceAppID != sourceAppID {
      return false
    }
    if let date, !date.matches(decorator.lastCopiedAt, now: now) {
      return false
    }
    return true
  }
}

@Observable
private final class WindowBucket {
  var revision: UInt64 = 0
}

@Observable
class History: ItemsContainer { // swiftlint:disable:this type_body_length
  static let shared = History()
  static let pageSize = 60
  static let prefetchThreshold = 25
  private static let windowHalfSpan = 50
  private static let windowShiftThreshold = 25
  private static let windowBucketShift = 5 // 32 rows per observation bucket
  private static let fetchChunkSize = 200
  private static let shortcutSlotCount = 9
  private static let maxSessionLogEntries = 100

  nonisolated private static let memoryReliefQueue = DispatchQueue(
    label: "org.p0deje.Maccy.memoryRelief",
    qos: .utility
  )

  let logger = Logger(label: "org.p0deje.Maccy")

  // Thumbnails are released when the popup closes, but rows already on screen
  // don't appear again on reopen, so ask again for the first screenful.
  @MainActor
  func reloadVisibleThumbnails(limit: Int = 24) {
    for item in pinnedItems.prefix(limit) { item.ensureThumbnailImage() }
    for item in unpinnedItems.prefix(limit) { item.ensureThumbnailImage() }
  }

  var items: ConcatenatedCollection<HistoryItemDecorator> {
    ConcatenatedCollection(pinnedItems, unpinnedItems)
  }
  private(set) var pinnedItems: [HistoryItemDecorator] = []
  private(set) var unpinnedRowIDs: [UUID] = []
  private(set) var windowRevision: UInt64 = 0
  private(set) var listAnimationRevision: UInt64 = 0

  var unpinnedItems: [HistoryItemDecorator] {
    _ = windowRevision
    guard !unpinnedRowIDs.isEmpty else { return [] }
    let start = max(0, min(materializedWindowStart, unpinnedRowIDs.count))
    let end = max(start, min(materializedWindowEnd, unpinnedRowIDs.count))
    guard start < end else { return [] }
    return unpinnedRowIDs[start..<end].compactMap { materializedByID[$0] }
  }

  var availablePins: [String] { pinManager.availablePins }

  var firstPinnedItem: HistoryItemDecorator? { pinnedItems.first }
  @MainActor
  var firstUnpinnedItem: HistoryItemDecorator? {
    guard let firstID = unpinnedRowIDs.first else { return nil }
    return materializeItemIfStored(withID: firstID)
  }

  func rowDecorator(for id: UUID) -> HistoryItemDecorator? {
    if let index = unpinnedIndexByID[id] {
      let bucketIdx = index >> Self.windowBucketShift
      if bucketIdx < windowBuckets.count {
        _ = windowBuckets[bucketIdx].revision
      } else {
        _ = windowRevision
      }
    } else {
      _ = windowRevision
    }
    return materializedByID[id]
  }

  func estimatedRowHeight(for id: UUID) -> CGFloat {
    if let entry = indexEntry(forID: id) {
      return entry.flags.contains(.hasImage) ? Popup.imageItemHeight : Popup.itemHeight
    }
    if let decorator = materializedByID[id] {
      return decorator.hasImage ? Popup.imageItemHeight : Popup.itemHeight
    }
    return Popup.itemHeight
  }

  func estimatedScrollListHeight(
    rowIDs: [UUID],
    topPadding: CGFloat,
    bottomPadding: CGFloat,
    maxHeight: CGFloat
  ) -> CGFloat {
    var total = topPadding + bottomPadding
    for id in rowIDs {
      total += estimatedRowHeight(for: id)
      if total >= maxHeight {
        return total
      }
    }
    return total
  }

  func estimatedPinnedHeight(maxHeight: CGFloat) -> CGFloat {
    var total: CGFloat = 0
    for item in pinnedItems {
      total += item.hasImage ? Popup.imageItemHeight : Popup.itemHeight
      if total >= maxHeight {
        return total
      }
    }
    return total
  }

  var selectedCategory: HistoryCategory = .all {
    didSet {
      guard selectedCategory != oldValue else { return }
      scheduleQuery(logPerf: false)
    }
  }

  var filter = HistoryFilter() {
    didSet {
      guard filter != oldValue else { return }
      scheduleQuery(logPerf: false)
    }
  }

  var hasActiveFilters: Bool {
    !filter.isEmpty
  }

  var availableSourceApps: [HistorySourceApp] {
    var seen = Set<String>()
    var apps: [HistorySourceApp] = []
    for entry in allPinnedEntries {
      appendSourceApp(from: entry, seen: &seen, apps: &apps)
    }
    for entry in allUnpinnedEntries {
      appendSourceApp(from: entry, seen: &seen, apps: &apps)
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
  private var appliedPinnedSearchMode: Search.Mode = .exact
  @ObservationIgnored
  private var appliedUnpinnedSearchMode: Search.Mode = .exact
  @ObservationIgnored
  private var hasPendingSearchUpdate = false
  @ObservationIgnored
  private var queryVersion: UInt64 = 0
  @ObservationIgnored
  private var inFlightQueryVersion: UInt64?

  var searchQuery: String = "" {
    didSet(previousSearchQuery) {
      guard searchQuery != previousSearchQuery else { return }
      hasPendingSearchUpdate = true
      if searchQuery.isEmpty {
        scheduleQuery(logPerf: true)
        return
      }
      throttler.throttle { [weak self] in
        self?.scheduleQuery(logPerf: true)
      }
    }
  }

  @MainActor
  func flushSearchIfNeeded() {
    guard hasPendingSearchUpdate
            || appliedSearchQuery != searchQuery
            || inFlightQueryVersion != nil else {
      return
    }

    throttler.cancel()
    hasPendingSearchUpdate = false
    queryVersion &+= 1
    let version = queryVersion
    queryEngine.updateLatestVersion(version)
    inFlightQueryVersion = nil

    let snapshot = makeQuerySnapshot(version: version, logPerf: true)
    let result = queryEngine.execute(snapshot)
    applyQueryResult(result)
  }

  func cancelPendingSearch() {
    throttler.cancel()
    hasPendingSearchUpdate = false
    if inFlightQueryVersion != nil {
      queryVersion &+= 1
      queryEngine.updateLatestVersion(queryVersion)
      inFlightQueryVersion = nil
    }
  }

  @MainActor
  private func scheduleQuery(logPerf: Bool) {
    throttler.cancel()
    hasPendingSearchUpdate = false
    queryVersion &+= 1
    let version = queryVersion
    inFlightQueryVersion = version

    let snapshot = makeQuerySnapshot(version: version, logPerf: logPerf)
    queryEngine.executeAsync(snapshot) { [weak self] result in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, result.version == self.queryVersion else { return }
          self.inFlightQueryVersion = nil
          self.applyQueryResult(result)
        }
      }
    }
  }

  @MainActor
  private func makeQuerySnapshot(version: UInt64, logPerf: Bool) -> HistoryQuerySnapshot {
    HistoryQuerySnapshot(
      version: version,
      indexRevision: indexRevision,
      query: searchQuery,
      category: selectedCategory,
      filter: filter,
      searchMode: Defaults[.searchMode],
      pinnedEntries: allPinnedEntries,
      unpinnedEntries: allUnpinnedEntries,
      highlightLimit: Self.pageSize,
      now: .now,
      startedAt: CFAbsoluteTimeGetCurrent(),
      logPerf: logPerf
    )
  }

  @MainActor
  private func applyQueryResult(_ result: HistoryQueryResult) {
    appliedSearchQuery = result.query
    appliedPinnedSearchMode = result.pinnedEffectiveMode
    appliedUnpinnedSearchMode = result.unpinnedEffectiveMode
    matchedPinnedIDs = result.matchedPinnedIDs
    matchedUnpinnedIDs = result.matchedUnpinnedIDs

    let pageCount = min(Self.pageSize, matchedUnpinnedIDs.count)
    let pageUnpinnedIDs = Array(matchedUnpinnedIDs.prefix(pageCount))

    let nextPinned = materializePinnedDecorators(for: matchedPinnedIDs)
    let nextUnpinned = materializeDecorators(for: pageUnpinnedIDs)

    if result.query.isEmpty {
      for item in nextPinned where item.attributedTitle != nil {
        item.attributedTitle = nil
      }
      for item in nextUnpinned where item.attributedTitle != nil {
        item.attributedTitle = nil
      }
    } else {
      for item in nextPinned {
        item.highlight(result.query, nsRanges: result.pinnedHighlightRanges[item.id] ?? [])
      }
      for item in nextUnpinned {
        item.highlight(result.query, nsRanges: result.firstPageHighlightRanges[item.id] ?? [])
      }
    }

    pinnedItems = nextPinned
    unpinnedRowIDs = pageUnpinnedIDs
    loadedUnpinnedCount = pageUnpinnedIDs.count
    materializedWindowStart = 0
    materializedWindowEnd = pageUnpinnedIDs.count
    materializedWindowAnchor = 0
    rebuildUnpinnedIndexLookup()

    _ = evictUnusedDecorators(keepingInWindow: Set(pageUnpinnedIDs))
    bumpAllWindowRevisions()
    listAnimationRevision &+= 1

    updateUnpinnedShortcuts()
    if !isFiltered {
      AppState.shared.navigator.select(item: firstUnpinnedItem ?? firstPinnedItem)
    } else {
      AppState.shared.navigator.highlightFirst()
    }
    AppState.shared.popup.notifyHistoryLayoutChanged()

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
    if let pinnedMatch = pinnedItems.first(where: { $0.shortcuts.contains(where: { $0.key == key }) }) {
      return pinnedMatch
    }
    for id in unpinnedRowIDs.prefix(Self.shortcutSlotCount) {
      if let decorator = materializedByID[id],
         decorator.shortcuts.contains(where: { $0.key == key }) {
        return decorator
      }
    }
    return nil
  }

  private let queryEngine = HistoryQueryEngine()
  private let throttler = Throttler(minimumDelay: 0.2)
  private let pinManager = PinManager()

  // Lightweight in-memory index of all history items (single copy in arrays + [UUID: Int] lookup).
  // Non-negative values index `allUnpinnedEntries`; negative values (~idx) index `allPinnedEntries`.
  @ObservationIgnored
  private var allPinnedEntries: [HistoryIndexEntry] = []
  @ObservationIgnored
  private var allUnpinnedEntries: [HistoryIndexEntry] = []
  @ObservationIgnored
  private var entryIndexByID: [UUID: Int] = [:]
  @ObservationIgnored
  private var indexRevision: UInt64 = 0

  // Full matched ID lists for the current query; unpinnedRowIDs holds the appended prefix
  // and materializedByID holds only the sliding window around the current scroll anchor.
  @ObservationIgnored
  private var matchedPinnedIDs: [UUID] = []
  @ObservationIgnored
  private var matchedUnpinnedIDs: [UUID] = []
  @ObservationIgnored
  private var loadedUnpinnedCount: Int = 0
  @ObservationIgnored
  private var materializedWindowStart: Int = 0
  @ObservationIgnored
  private var materializedWindowEnd: Int = 0
  @ObservationIgnored
  private var materializedWindowAnchor: Int = 0
  @ObservationIgnored
  private var unpinnedIndexByID: [UUID: Int] = [:]
  @ObservationIgnored
  private var windowBuckets: [WindowBucket] = []

  // Currently materialized decorators (all pinned + active sliding window + protected slots).
  @ObservationIgnored
  private var materializedByID: [UUID: HistoryItemDecorator] = [:]
  @ObservationIgnored
  private var closeCleanupTask: Task<Void, Never>?
  @ObservationIgnored
  private var mallocReliefWorkItem: DispatchWorkItem?
  @ObservationIgnored
  @ObservationIgnored
  @ObservationIgnored
  private let isPopupClosedAtomic = OSAllocatedUnfairLock(initialState: true)

  @ObservationIgnored
  private var isLoading = false
  @ObservationIgnored
  private var addedDuringLoadEntries: [UUID: HistoryIndexEntry] = [:]
  @ObservationIgnored
  private var didToggleSpecialSymbols = false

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
        resortForSortOrderChange()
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
      AppState.shared.popup.updateCategoryHeight(0)
    }
    AppState.shared.popup.notifyHistoryLayoutChanged()
  }

  private func appendSourceApp(
    from entry: HistoryIndexEntry,
    seen: inout Set<String>,
    apps: inout [HistorySourceApp]
  ) {
    guard let id = entry.sourceAppID,
          seen.insert(id).inserted else {
      return
    }
    let isUniversal = entry.flags.contains(.universalClipboard)
    guard let name = ApplicationImageCache.shared.applicationName(
      universalClipboard: isUniversal,
      application: entry.application
    ) else {
      return
    }
    let image = ApplicationImageCache.shared.getImage(
      universalClipboard: isUniversal,
      application: entry.application
    )
    apps.append(HistorySourceApp(id: id, name: name, applicationImage: image))
  }

  @MainActor
  private func normalizeStoredItemsIfNeeded() {
    let missingIDDescriptor = FetchDescriptor<HistoryItem>(
      predicate: #Predicate<HistoryItem> { $0.stableID == nil }
    )
    let pinnedDescriptor = FetchDescriptor<HistoryItem>(
      predicate: #Predicate<HistoryItem> { $0.pin != nil }
    )

    var itemsToNormalize: [HistoryItem] = []
    if let missing = try? Storage.shared.context.fetch(missingIDDescriptor) {
      itemsToNormalize.append(contentsOf: missing)
    }
    if let withPin = try? Storage.shared.context.fetch(pinnedDescriptor) {
      itemsToNormalize.append(contentsOf: withPin)
    }
    guard !itemsToNormalize.isEmpty else {
      return
    }
    normalizeLoadedItems(itemsToNormalize)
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
    isLoading = true
    addedDuringLoadEntries.removeAll()
    defer {
      isLoading = false
      addedDuringLoadEntries.removeAll()
    }

    let sqliteURL = Storage.shared.url
    var loadResult = await Task.detached(priority: .userInitiated) {
      HistoryIndexLoader.loadIndex(sqliteURL: sqliteURL)
    }.value

    if loadResult?.needsNormalization == true {
      normalizeStoredItemsIfNeeded()
      loadResult = await Task.detached(priority: .userInitiated) {
        HistoryIndexLoader.loadIndex(sqliteURL: sqliteURL)
      }.value
    }

    var entries: [HistoryIndexEntry]
    if let loaded = loadResult, !loaded.needsNormalization {
      entries = loaded.entries
    } else {
      // Fallback if SQLite read-only index could not be opened.
      let descriptor = FetchDescriptor<HistoryItem>()
      let results = try Storage.shared.context.fetch(descriptor)
      normalizeLoadedItems(results)
      entries = results.map { HistoryIndexEntry.make(from: $0) }
    }

    // Preserve any items copied while the background index build was in flight.
    if !addedDuringLoadEntries.isEmpty {
      let loadedIDs = Set(entries.map(\.id))
      for (addedID, entry) in addedDuringLoadEntries where !loadedIDs.contains(addedID) {
        entries.append(entry)
      }
    }

    applyLoadedEntries(entries)
  }

  @MainActor
  private func applyLoadedEntries(_ entries: [HistoryIndexEntry]) {
    cancelPendingSearch()
    cancelScheduledPopupCloseCleanup()
    queryVersion &+= 1
    indexRevision &+= 1
    queryEngine.updateLatestVersion(queryVersion)
    queryEngine.invalidateCache()

    let sortBy = Defaults[.sortBy]
    var pinnedEntries: [HistoryIndexEntry] = []
    var unpinnedEntries: [HistoryIndexEntry] = []
    pinnedEntries.reserveCapacity(16)
    unpinnedEntries.reserveCapacity(entries.count)

    for entry in entries {
      if entry.isPinnedItem {
        pinnedEntries.append(entry)
      } else {
        unpinnedEntries.append(entry)
      }
    }

    let sortedUnpinned = Sorter.sortUnpinnedEntries(unpinnedEntries, by: sortBy)

    let previousDecorators = Array(materializedByID.values)
    materializedByID.removeAll()
    previousDecorators.forEach(cleanup)

    allPinnedEntries = pinnedEntries
    allUnpinnedEntries = sortedUnpinned
    rebuildEntryIndexLookup()

    // Materialize all pinned items with SwiftData backing (count is typically small).
    let pinnedDecorators = materializePinnedDecorators(for: pinnedEntries.map(\.id))
    pinManager.load(from: pinnedDecorators)
    allPinnedEntries = pinManager.pinnedItems.compactMap { indexEntry(forID: $0.id) }
    rebuildEntryIndexLookup()

    if isFiltered {
      let snapshot = makeQuerySnapshot(version: queryVersion, logPerf: false)
      let result = queryEngine.execute(snapshot)
      applyQueryResult(result)
    } else {
      appliedSearchQuery = ""
      matchedPinnedIDs = allPinnedEntries.map(\.id)
      matchedUnpinnedIDs = allUnpinnedEntries.map(\.id)

      let initialCount = min(Self.pageSize, matchedUnpinnedIDs.count)
      let initialUnpinnedIDs = Array(matchedUnpinnedIDs.prefix(initialCount))
      pinnedItems = pinManager.pinnedItems
      _ = materializeDecorators(for: initialUnpinnedIDs)
      unpinnedRowIDs = initialUnpinnedIDs
      loadedUnpinnedCount = initialUnpinnedIDs.count
      materializedWindowStart = 0
      materializedWindowEnd = initialUnpinnedIDs.count
      materializedWindowAnchor = 0
      rebuildUnpinnedIndexLookup()
      bumpAllWindowRevisions()
      listAnimationRevision &+= 1
    }

    pruneSessionLog(keeping: storedItemIDs())
    updateShortcuts()
    reconcileActiveTargets()

    Task {
      AppState.shared.popup.notifyHistoryLayoutChanged()
    }
  }

  @MainActor
  private func resortForSortOrderChange() {
    indexRevision &+= 1
    queryEngine.invalidateCache()
    allUnpinnedEntries = Sorter.sortUnpinnedEntries(allUnpinnedEntries, by: Defaults[.sortBy])
    rebuildEntryIndexLookup()
    if isFiltered {
      scheduleQuery(logPerf: false)
      return
    }

    matchedPinnedIDs = allPinnedEntries.map(\.id)
    matchedUnpinnedIDs = allUnpinnedEntries.map(\.id)
    let pageCount = min(Self.pageSize, matchedUnpinnedIDs.count)
    let pageIDs = Array(matchedUnpinnedIDs.prefix(pageCount))
    pinnedItems = pinManager.pinnedItems
    _ = materializeDecorators(for: pageIDs)
    unpinnedRowIDs = pageIDs
    loadedUnpinnedCount = pageIDs.count
    materializedWindowStart = 0
    materializedWindowEnd = pageIDs.count
    materializedWindowAnchor = 0
    rebuildUnpinnedIndexLookup()
    _ = evictUnusedDecorators(keepingInWindow: Set(pageIDs))
    bumpAllWindowRevisions()
    listAnimationRevision &+= 1
    updateShortcuts()
    reconcileActiveTargets()
    AppState.shared.popup.notifyHistoryLayoutChanged()
  }

  @MainActor
  func loadMoreIfNeeded(for itemID: UUID) {
    handleRowAppear(id: itemID)
  }

  @MainActor
  func handleRowAppear(id itemID: UUID) {
    guard let index = unpinnedIndexByID[itemID] else { return }

    // 1. Append next page when scrolling near the bottom of currently loaded rows.
    var didAppendPage = false
    if loadedUnpinnedCount < matchedUnpinnedIDs.count,
       index >= unpinnedRowIDs.count - Self.prefetchThreshold {
      let start = loadedUnpinnedCount
      let end = min(start + Self.pageSize, matchedUnpinnedIDs.count)
      if start < end {
        let nextIDs = Array(matchedUnpinnedIDs[start..<end])
        let oldCount = unpinnedRowIDs.count
        unpinnedRowIDs.append(contentsOf: nextIDs)
        loadedUnpinnedCount = end
        for offset in 0..<nextIDs.count {
          unpinnedIndexByID[nextIDs[offset]] = oldCount + offset
        }
        ensureWindowBucketCapacity(forRowCount: unpinnedRowIDs.count)
        didAppendPage = true
        if oldCount < Self.shortcutSlotCount {
          _ = materializeDecorators(for: Array(unpinnedRowIDs.prefix(Self.shortcutSlotCount)))
          updateUnpinnedShortcuts()
        }
      }
    }

    // 2. Maintain a compact sliding materialized window (~50 rows before + ~50 rows after anchor).
    let needsDirectMaterialization = materializedByID[itemID] == nil
    let nearTopEdge = materializedWindowStart > 0
      && index < materializedWindowStart + Self.prefetchThreshold
    let nearBottomEdge = materializedWindowEnd < unpinnedRowIDs.count
      && index >= materializedWindowEnd - Self.prefetchThreshold
    let movedFarEnough = abs(index - materializedWindowAnchor) >= Self.windowShiftThreshold

    guard needsDirectMaterialization || didAppendPage || nearTopEdge || nearBottomEdge || movedFarEnough else {
      return
    }

    shiftMaterializedWindow(around: index)
  }

  @MainActor
  private func shiftMaterializedWindow(around anchor: Int) {
    guard !unpinnedRowIDs.isEmpty else { return }
    let clampedAnchor = max(0, min(anchor, unpinnedRowIDs.count - 1))
    let targetStart = max(0, clampedAnchor - Self.windowHalfSpan)
    let targetEnd = min(unpinnedRowIDs.count, clampedAnchor + Self.windowHalfSpan)

    let windowIDs = Array(unpinnedRowIDs[targetStart..<targetEnd])
    let newlyMaterialized = materializeMissingDecorators(for: windowIDs)
    if !newlyMaterialized.isEmpty {
      applyCurrentHighlights(to: newlyMaterialized)
    }

    materializedWindowStart = targetStart
    materializedWindowEnd = targetEnd
    materializedWindowAnchor = clampedAnchor

    let evictedIDs = evictUnusedDecorators(keepingInWindow: Set(windowIDs))

    var changedBuckets = Set<Int>()
    for decorator in newlyMaterialized {
      if let idx = unpinnedIndexByID[decorator.id] {
        changedBuckets.insert(idx >> Self.windowBucketShift)
      }
    }
    for id in evictedIDs {
      if let idx = unpinnedIndexByID[id] {
        changedBuckets.insert(idx >> Self.windowBucketShift)
      }
    }
    for bucketIdx in changedBuckets where bucketIdx < windowBuckets.count {
      windowBuckets[bucketIdx].revision &+= 1
    }

  }

  @MainActor
  private func applyCurrentHighlights(to decorators: [HistoryItemDecorator]) {
    if !appliedSearchQuery.isEmpty {
      let query = appliedSearchQuery
      let mode = appliedUnpinnedSearchMode
      for decorator in decorators {
        let ranges = HistoryQueryEngine.highlightRanges(for: decorator.title, query: query, mode: mode)
        decorator.highlight(query, nsRanges: ranges)
      }
    } else {
      for decorator in decorators where decorator.attributedTitle != nil {
        decorator.attributedTitle = nil
      }
    }
  }

  @MainActor
  func trimToFirstPage() {
    let keepCount = min(Self.pageSize, matchedUnpinnedIDs.count)
    let firstPageIDs = Array(matchedUnpinnedIDs.prefix(keepCount))
    let firstPageSet = Set(firstPageIDs)

    if unpinnedRowIDs != firstPageIDs {
      unpinnedRowIDs = firstPageIDs
      loadedUnpinnedCount = firstPageIDs.count
      rebuildUnpinnedIndexLookup()
    }

    _ = materializeDecorators(for: firstPageIDs)
    materializedWindowStart = 0
    materializedWindowEnd = firstPageIDs.count
    materializedWindowAnchor = 0
    _ = evictUnusedDecorators(keepingInWindow: firstPageSet)
    bumpAllWindowRevisions()
    updateUnpinnedShortcuts()
  }

  @MainActor
  func handlePopupDidClose() {
    isPopupClosedAtomic.withLock { $0 = true }
    closeCleanupTask?.cancel()
    closeCleanupTask = nil
    mallocReliefWorkItem?.cancel()
    mallocReliefWorkItem = nil

    trimToFirstPage()

    // Release thumbnails and preview images for all remaining items while closed;
    // thumbnails re-decode lazily on next open without changing row height.
    let editingID = AppState.shared.editingItem?.id
    for (id, decorator) in materializedByID where id != editingID {
      decorator.cleanupImages()
    }
    HistoryItemDecorator.closeIdleImageReader()

    if let lead = AppState.shared.navigator.leadHistoryItem,
       materializedByID[lead.id] == nil {
      AppState.shared.navigator.selectWithoutScrolling(item: firstUnpinnedItem ?? firstPinnedItem)
    }

    scheduleDeferredContextRecycle(delaySeconds: 1.5)
  }

  @MainActor
  func cancelScheduledPopupCloseCleanup() {
    isPopupClosedAtomic.withLock { $0 = false }
    closeCleanupTask?.cancel()
    closeCleanupTask = nil
    mallocReliefWorkItem?.cancel()
    mallocReliefWorkItem = nil
  }

  @MainActor
  private func scheduleDeferredContextRecycle(delaySeconds: Double) {
    closeCleanupTask?.cancel()
    closeCleanupTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(delaySeconds))
      guard !Task.isCancelled, let self else { return }
      self.closeCleanupTask = nil
      self.recycleStorageContextIfSafe()
    }
  }

  @MainActor
  private func recycleStorageContextIfSafe() {
    let appState = AppState.shared
    guard !appState.popup.isPresented,
          !appState.isEditingItem,
          appState.editingItem == nil,
          !appState.preview.isOpen,
          !appState.isMultiSelecting,
          appState.checkedIDs.isEmpty,
          !isLoading,
          !Storage.shared.context.hasChanges else {
      return
    }

    isPopupClosedAtomic.withLock { $0 = true }
    queryEngine.invalidateCache()
    HistoryItemDecorator.closeIdleImageReader()

    let previousLeadID = appState.navigator.leadSelection
    autoreleasepool {
      // Unpinned decorators are pure index-backed; simply detach any on-demand HistoryItem references.
      for decorator in materializedByID.values where !decorator.isPinned {
        decorator.detachStoredItem()
      }

      // Drop pinned decorators temporarily so the old ModelContext and all registered HistoryItem
      // and HistoryItemContent objects can fully deallocate on reset.
      if let lead = appState.navigator.leadHistoryItem, lead.isPinned {
        appState.navigator.selectWithoutScrolling(item: nil)
      }

      var oldPinned = Set(pinnedItems)
      oldPinned.formUnion(pinManager.pinnedItems)
      for pinned in oldPinned {
        materializedByID.removeValue(forKey: pinned.id)
        cleanup(pinned)
      }
      pinnedItems.removeAll()
      pinManager.releaseLoadedItems()
      oldPinned.removeAll()

      _ = Storage.shared.resetContextIfClean()
    }

    autoreleasepool {
      // Re-materialize only pinned items (typically small); unpinned Page 1 stays index-backed.
      let pinnedIDs = allPinnedEntries.map(\.id)
      let freshPinned = materializePinnedDecorators(for: pinnedIDs)
      pinManager.load(from: freshPinned)
      allPinnedEntries = pinManager.pinnedItems.compactMap { indexEntry(forID: $0.id) }
      rebuildEntryIndexLookup()

      pinnedItems = isFiltered
        ? matchedPinnedIDs.compactMap { materializedByID[$0] }
        : pinManager.pinnedItems
      bumpAllWindowRevisions()
      updateShortcuts()

      if let previousLeadID, let current = materializedByID[previousLeadID] {
        appState.navigator.selectWithoutScrolling(item: current)
      } else {
        appState.navigator.selectWithoutScrolling(item: firstUnpinnedItem ?? firstPinnedItem)
      }
    }

    scheduleBackgroundMallocRelief(delaySeconds: 0.15)
  }

  // Built outside the main actor: a closure created in a @MainActor method
  // inherits that isolation and traps when it runs on the relief queue.
  nonisolated private static func makeMallocReliefWorkItem(
    onlyIfClosed closedFlag: OSAllocatedUnfairLock<Bool>?
  ) -> DispatchWorkItem {
    DispatchWorkItem {
      if let closedFlag, !closedFlag.withLock({ $0 }) { return }
      _ = malloc_zone_pressure_relief(nil, 0)
    }
  }

  @MainActor
  private func scheduleBackgroundMallocRelief(delaySeconds: TimeInterval) {
    mallocReliefWorkItem?.cancel()
    let workItem = Self.makeMallocReliefWorkItem(onlyIfClosed: isPopupClosedAtomic)
    mallocReliefWorkItem = workItem
    Self.memoryReliefQueue.asyncAfter(deadline: .now() + delaySeconds, execute: workItem)
  }

  @MainActor
  func applyRecognizedText(_ recognizedText: String, forItemID itemID: UUID) {
    guard hasIndexEntry(forID: itemID) else { return }

    let historyItem: HistoryItem?
    if let decorator = materializedByID[itemID],
       let loaded = decorator.storedItem,
       !loaded.isDeleted,
       loaded.modelContext != nil {
      historyItem = loaded
    } else {
      historyItem = fetchStoredItems(forIDs: [itemID]).first
    }

    guard let historyItem, !historyItem.isDeleted, historyItem.modelContext != nil else {
      return
    }

    historyItem.title = recognizedText
    try? Storage.shared.context.save()
    let displayTitle = recognizedText.sanitizedForDisplayTitle()
    syncIndexEntryTitle(id: itemID, newTitle: displayTitle)
    if let decorator = materializedByID[itemID], let updated = indexEntry(forID: itemID) {
      decorator.syncFromIndexEntry(updated)
    }
  }

  @MainActor
  func syncIndexEntryTitle(id: UUID, newTitle: String) {
    guard var entry = indexEntry(forID: id), entry.title != newTitle else { return }
    entry.updateTitle(newTitle)
    updateEntryInIndex(entry)
  }

  @MainActor
  func multiSelectPlainText(forIDs ids: [UUID]) -> [String] {
    guard !ids.isEmpty else { return [] }

    var resolvedByID: [UUID: String] = [:]
    var missingIDs: [UUID] = []
    for id in ids {
      if let loaded = materializedByID[id]?.storedItem, !loaded.isDeleted {
        if let text = loaded.multiSelectPlainText {
          resolvedByID[id] = text
        }
      } else {
        missingIDs.append(id)
      }
    }

    if !missingIDs.isEmpty {
      // Use a temporary ModelContext so reading off-page multi-select items never retains
      // their HistoryItem / HistoryItemContent objects in Storage.shared.context.
      autoreleasepool {
        let scratchContext = ModelContext(Storage.shared.container)
        let fetched = fetchStoredItems(forIDs: missingIDs, in: scratchContext)
        for item in fetched {
          if let id = item.stableID, let text = item.multiSelectPlainText {
            resolvedByID[id] = text
          }
        }
      }
    }

    return ids.compactMap { resolvedByID[$0] }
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

    if let existingDecorator = findSimilarDecorator(item, modifiedMatch: modifiedExisting),
       let existingItem = existingDecorator.storedItem ?? attachStoredItem(to: existingDecorator) {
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

      let updatedEntry = HistoryIndexEntry.make(from: existingItem)
      indexRevision &+= 1
      queryEngine.invalidateCache()
      existingDecorator.syncFromIndexEntry(updatedEntry)
      materializedByID[updatedEntry.id] = existingDecorator
      if isLoading {
        addedDuringLoadEntries[updatedEntry.id] = updatedEntry
      }

      if existingDecorator.isPinned {
        updateEntryInIndex(updatedEntry)
      } else {
        reinsertUnpinnedEntry(updatedEntry, decorator: existingDecorator)
      }

      recordSessionLog(changeCount: Clipboard.shared.changeCount, itemID: existingDecorator.id)

      if isFiltered {
        scheduleQuery(logPerf: false)
      } else {
        listAnimationRevision &+= 1
        updateUnpinnedShortcuts()
      }
      reconcileActiveTargets()
      AppState.shared.popup.notifyHistoryLayoutChanged()
      if !AppState.shared.popup.isPresented {
        scheduleDeferredContextRecycle(delaySeconds: 2.0)
      }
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

    let newEntry = HistoryIndexEntry.make(from: item)
    indexRevision &+= 1
    queryEngine.invalidateCache()
    let itemDecorator: HistoryItemDecorator
    if item.isPinnedItem {
      let shortcuts = item.pin.flatMap { $0.isEmpty ? nil : KeyShortcut.create(character: $0) } ?? []
      itemDecorator = HistoryItemDecorator(item, indexEntry: newEntry, shortcuts: shortcuts)
      materializedByID[newEntry.id] = itemDecorator
      pinManager.add(itemDecorator)
      var entriesByID = Dictionary(uniqueKeysWithValues: allPinnedEntries.map { ($0.id, $0) })
      entriesByID[newEntry.id] = newEntry
      allPinnedEntries = pinManager.pinnedItems.compactMap { entriesByID[$0.id] }
      rebuildEntryIndexLookup()
      if !isFiltered {
        matchedPinnedIDs = allPinnedEntries.map(\.id)
        pinnedItems = pinManager.pinnedItems
      }
    } else {
      itemDecorator = HistoryItemDecorator(item, indexEntry: newEntry)
      materializedByID[newEntry.id] = itemDecorator
      insertNewUnpinnedEntry(newEntry, decorator: itemDecorator)
    }

    if isLoading {
      addedDuringLoadEntries[newEntry.id] = newEntry
    }

    recordSessionLog(changeCount: Clipboard.shared.changeCount, itemID: itemDecorator.id)

    if isFiltered {
      scheduleQuery(logPerf: false)
    } else {
      listAnimationRevision &+= 1
      updateUnpinnedShortcuts()
    }
    reconcileActiveTargets()
    AppState.shared.popup.notifyHistoryLayoutChanged()
    if !AppState.shared.popup.isPresented {
      scheduleDeferredContextRecycle(delaySeconds: 2.0)
    }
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
      var loadResult = HistoryIndexLoader.loadIndex(sqliteURL: Storage.shared.url)
      if loadResult?.needsNormalization == true {
        normalizeStoredItemsIfNeeded()
        loadResult = HistoryIndexLoader.loadIndex(sqliteURL: Storage.shared.url)
      }

      let entries: [HistoryIndexEntry]
      if let loaded = loadResult, !loaded.needsNormalization {
        entries = loaded.entries
      } else {
        let descriptor = FetchDescriptor<HistoryItem>()
        let results = try Storage.shared.context.fetch(descriptor)
        normalizeLoadedItems(results)
        entries = results.map { HistoryIndexEntry.make(from: $0) }
      }

      clearSessionLog()
      applyLoadedEntries(entries)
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

    cancelPendingSearch()
    indexRevision &+= 1
    queryEngine.invalidateCache()
    let pinnedIDs = Set(allPinnedEntries.map(\.id))
    for (id, decorator) in materializedByID where !pinnedIDs.contains(id) {
      cleanup(decorator)
      materializedByID.removeValue(forKey: id)
    }

    allUnpinnedEntries.removeAll()
    matchedUnpinnedIDs.removeAll()
    unpinnedRowIDs.removeAll()
    loadedUnpinnedCount = 0
    materializedWindowStart = 0
    materializedWindowEnd = 0
    materializedWindowAnchor = 0
    unpinnedIndexByID.removeAll()
    windowBuckets.removeAll()
    rebuildEntryIndexLookup()
    bumpAllWindowRevisions()
    listAnimationRevision &+= 1

    pruneSessionLog(keeping: pinnedIDs)
    reconcileActiveTargets()

    Clipboard.shared.clear()
    AppState.shared.popup.close(reason: .clearHistory)
    Task {
      AppState.shared.popup.notifyHistoryLayoutChanged()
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

    cancelPendingSearch()
    indexRevision &+= 1
    queryEngine.invalidateCache()
    materializedByID.values.forEach(cleanup)
    materializedByID.removeAll()
    allPinnedEntries.removeAll()
    allUnpinnedEntries.removeAll()
    entryIndexByID.removeAll()
    matchedPinnedIDs.removeAll()
    matchedUnpinnedIDs.removeAll()
    pinnedItems.removeAll()
    unpinnedRowIDs.removeAll()
    loadedUnpinnedCount = 0
    materializedWindowStart = 0
    materializedWindowEnd = 0
    materializedWindowAnchor = 0
    unpinnedIndexByID.removeAll()
    windowBuckets.removeAll()
    pinManager.removeAll()
    bumpAllWindowRevisions()
    listAnimationRevision &+= 1
    clearSessionLog()
    reconcileActiveTargets()

    Clipboard.shared.clear()
    AppState.shared.popup.close(reason: .clearHistory)
    Task {
      AppState.shared.popup.notifyHistoryLayoutChanged()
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

    let matches: (HistoryIndexEntry) -> Bool = { entry in
      entry.lastCopiedAt >= bounds.lower && entry.lastCopiedAt < bounds.upperExclusive
    }

    let unpinnedCount = allUnpinnedEntries.reduce(0) { $0 + (matches($1) ? 1 : 0) }
    if keepPinned {
      return unpinnedCount
    }
    return unpinnedCount + allPinnedEntries.reduce(0) { $0 + (matches($1) ? 1 : 0) }
  }

  @discardableResult
  @MainActor
  func deleteItems(from startDate: Date, to endDate: Date, keepPinned: Bool) -> Bool {
    guard let bounds = dateRangeBounds(from: startDate, to: endDate) else {
      return true
    }

    let matches: (HistoryIndexEntry) -> Bool = { entry in
      entry.lastCopiedAt >= bounds.lower && entry.lastCopiedAt < bounds.upperExclusive
    }

    let pinnedTargets = keepPinned ? [] : allPinnedEntries.filter(matches)
    let unpinnedTargets = allUnpinnedEntries.filter(matches)
    guard !pinnedTargets.isEmpty || !unpinnedTargets.isEmpty else {
      return true
    }

    let lower = bounds.lower
    let upper = bounds.upperExclusive
    let pinnedSnapshots: [(HistoryItemDecorator, String?)] = pinnedTargets.compactMap { entry in
      guard let decorator = materializedByID[entry.id] else { return nil }
      return (decorator, decorator.storedItem?.pin ?? decorator.pinKey)
    }

    do {
      try withLogging("Removing history items in date range") {
        let context = Storage.shared.context
        try context.transaction {
          if keepPinned {
            try context.delete(
              model: HistoryItem.self,
              where: #Predicate {
                $0.lastCopiedAt >= lower && $0.lastCopiedAt < upper && !$0.isPinned && $0.pin == nil
              }
            )
          } else {
            try context.delete(
              model: HistoryItem.self,
              where: #Predicate {
                $0.lastCopiedAt >= lower && $0.lastCopiedAt < upper
              }
            )
          }
          try context.delete(
            model: HistoryItemContent.self,
            where: #Predicate { $0.item == nil }
          )
        }
        context.processPendingChanges()
        try context.save()
      }
    } catch {
      logger.error("Failed to delete history items in date range: \(String(reflecting: error))")
      reloadAfterStorageFailure()
      return false
    }

    let removedIDs = Set(pinnedTargets.map(\.id) + unpinnedTargets.map(\.id))
    for id in removedIDs {
      if let decorator = materializedByID.removeValue(forKey: id) {
        cleanup(decorator)
      }
    }
    for (pinnedTarget, pin) in pinnedSnapshots {
      pinManager.remove(pinnedTarget, pin: pin)
    }

    indexRevision &+= 1
    queryEngine.invalidateCache()
    allPinnedEntries.removeAll { removedIDs.contains($0.id) }
    allUnpinnedEntries.removeAll { removedIDs.contains($0.id) }
    rebuildEntryIndexLookup()
    matchedPinnedIDs.removeAll { removedIDs.contains($0) }
    matchedUnpinnedIDs.removeAll { removedIDs.contains($0) }
    pinnedItems.removeAll { removedIDs.contains($0.id) }
    unpinnedRowIDs.removeAll { removedIDs.contains($0) }
    loadedUnpinnedCount = unpinnedRowIDs.count
    topUpFirstPageIfNeeded()
    listAnimationRevision &+= 1

    pruneSessionLog(keeping: storedItemIDs())
    updateShortcuts()
    reconcileActiveTargets()
    Task {
      AppState.shared.popup.notifyHistoryLayoutChanged()
    }
    return true
  }

  @discardableResult
  @MainActor
  func delete(_ item: HistoryItemDecorator?) -> Bool {
    guard let item,
          let currentItem = ensureMaterializedWithStorage(forID: item.id),
          let storedHistoryItem = currentItem.storedItem else { return false }

    let preferredSelectionID: UUID? = if AppState.shared.navigator.leadSelection == currentItem.id {
      nearestVisibleItem(to: currentItem.id) { $0 != currentItem.id }
    } else {
      nil
    }

    let pin = storedHistoryItem.pin
    do {
      try withLogging("Removing history item") {
        let context = Storage.shared.context
        deleteFromStorage(storedHistoryItem)
        context.processPendingChanges()
        try context.save()
      }
    } catch {
      logger.error("Failed to delete history item: \(String(reflecting: error))")
      reloadAfterStorageFailure()
      return false
    }

    let removedID = currentItem.id
    cleanup(currentItem)
    materializedByID.removeValue(forKey: removedID)
    pinManager.remove(currentItem, pin: pin)
    indexRevision &+= 1
    queryEngine.invalidateCache()
    allPinnedEntries.removeAll { $0.id == removedID }
    allUnpinnedEntries.removeAll { $0.id == removedID }
    rebuildEntryIndexLookup()
    matchedPinnedIDs.removeAll { $0 == removedID }
    matchedUnpinnedIDs.removeAll { $0 == removedID }
    pinnedItems.removeAll { $0.id == removedID }
    unpinnedRowIDs.removeAll { $0 == removedID }
    loadedUnpinnedCount = unpinnedRowIDs.count
    topUpFirstPageIfNeeded()
    listAnimationRevision &+= 1

    removeSessionLogEntries(forItemID: removedID)
    AppState.shared.removeCheckedID(removedID)

    updateUnpinnedShortcuts()
    reconcileActiveTargets(preferredSelectionID: preferredSelectionID)
    Task {
      AppState.shared.popup.notifyHistoryLayoutChanged()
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
          let currentItem = ensureMaterializedWithStorage(forID: item.id),
          let storedHistoryItem = currentItem.storedItem,
          !storedHistoryItem.isDeleted,
          storedHistoryItem.modelContext != nil else {
      return
    }

    let targetApplication = AppState.shared.coordinator.previousApplication

    if modifierFlags.isEmpty {
      AppState.shared.popup.close(reason: .itemSelected)
      let copiedChangeCount = Clipboard.shared.copy(
        storedHistoryItem,
        removeFormatting: Defaults[.removeFormattingByDefault]
      )
      if Defaults[.pasteByDefault] {
        Clipboard.shared.paste(to: targetApplication, expectedChangeCount: copiedChangeCount)
      }
    } else {
      switch HistoryItemAction(modifierFlags) {
      case .copy:
        AppState.shared.popup.close(reason: .itemSelected)
        Clipboard.shared.copy(storedHistoryItem)
      case .paste:
        AppState.shared.popup.close(reason: .itemSelected)
        let copiedChangeCount = Clipboard.shared.copy(storedHistoryItem)
        Clipboard.shared.paste(to: targetApplication, expectedChangeCount: copiedChangeCount)
      case .pasteWithoutFormatting:
        AppState.shared.popup.close(reason: .itemSelected)
        let copiedChangeCount = Clipboard.shared.copy(storedHistoryItem, removeFormatting: true)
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
    guard let item,
          let currentItem = ensureMaterializedWithStorage(forID: item.id),
          let storedHistoryItem = currentItem.storedItem else { return }

    let wasPinned = currentItem.isPinned
    pinManager.toggle(currentItem)
    guard currentItem.isPinned != wasPinned else { return }

    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()

    let updatedEntry = HistoryIndexEntry.make(from: storedHistoryItem)
    indexRevision &+= 1
    queryEngine.invalidateCache()

    if wasPinned {
      allPinnedEntries.removeAll { $0.id == updatedEntry.id }
      insertNewUnpinnedEntry(updatedEntry, decorator: currentItem)
      if !isFiltered {
        matchedPinnedIDs = allPinnedEntries.map(\.id)
        pinnedItems = pinManager.pinnedItems
      }
    } else {
      allUnpinnedEntries.removeAll { $0.id == updatedEntry.id }
      matchedUnpinnedIDs.removeAll { $0 == updatedEntry.id }
      unpinnedRowIDs.removeAll { $0 == updatedEntry.id }
      loadedUnpinnedCount = unpinnedRowIDs.count
      clampMaterializedWindow()
      rebuildUnpinnedIndexLookup()
      bumpAllWindowRevisions()

      var pinnedByID = Dictionary(uniqueKeysWithValues: allPinnedEntries.map { ($0.id, $0) })
      pinnedByID[updatedEntry.id] = updatedEntry
      allPinnedEntries = pinManager.pinnedItems.compactMap { pinnedByID[$0.id] }
      rebuildEntryIndexLookup()
      if !isFiltered {
        matchedPinnedIDs = allPinnedEntries.map(\.id)
        pinnedItems = pinManager.pinnedItems
      }
    }

    listAnimationRevision &+= 1
    if !searchQuery.isEmpty {
      searchQuery = ""
      flushSearchIfNeeded()
    } else if isFiltered {
      scheduleQuery(logPerf: false)
    } else {
      topUpFirstPageIfNeeded()
      updateUnpinnedShortcuts()
    }
    reconcileActiveTargets()
    if currentItem.isUnpinned && unpinnedIndexByID[currentItem.id] != nil {
      AppState.shared.navigator.scrollTarget = currentItem.id
    }
  }

  @MainActor
  func movePin(from source: IndexSet, to destination: Int) {
    guard canReorderPins else { return }
    indexRevision &+= 1
    queryEngine.invalidateCache()
    pinManager.move(from: source, to: destination)
    let pinnedByID = Dictionary(uniqueKeysWithValues: allPinnedEntries.map { ($0.id, $0) })
    allPinnedEntries = pinManager.pinnedItems.compactMap { pinnedByID[$0.id] }
    rebuildEntryIndexLookup()
    matchedPinnedIDs = allPinnedEntries.map(\.id)
    pinnedItems = pinManager.pinnedItems
    listAnimationRevision &+= 1
  }

  @MainActor
  func updatePin(_ item: HistoryItem, to pin: String?) {
    guard let itemDecorator = ensureMaterializedWithStorage(forID: item.ensureStableID()),
          let storedHistoryItem = itemDecorator.storedItem else { return }

    let wasPinned = itemDecorator.isPinned
    pinManager.updatePin(of: itemDecorator, to: pin)
    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()

    let updatedEntry = HistoryIndexEntry.make(from: storedHistoryItem)
    indexRevision &+= 1
    queryEngine.invalidateCache()

    if !wasPinned && itemDecorator.isPinned {
      allUnpinnedEntries.removeAll { $0.id == updatedEntry.id }
      matchedUnpinnedIDs.removeAll { $0 == updatedEntry.id }
      unpinnedRowIDs.removeAll { $0 == updatedEntry.id }
      loadedUnpinnedCount = unpinnedRowIDs.count
      clampMaterializedWindow()
      rebuildUnpinnedIndexLookup()
      bumpAllWindowRevisions()
    }

    var pinnedByID = Dictionary(uniqueKeysWithValues: allPinnedEntries.map { ($0.id, $0) })
    pinnedByID[updatedEntry.id] = updatedEntry
    allPinnedEntries = pinManager.pinnedItems.compactMap { pinnedByID[$0.id] }
    rebuildEntryIndexLookup()
    if !isFiltered {
      matchedPinnedIDs = allPinnedEntries.map(\.id)
      pinnedItems = pinManager.pinnedItems
    }
    listAnimationRevision &+= 1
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
    guard let decorator = ensureMaterializedWithStorage(forID: itemID),
          let historyItem = decorator.storedItem,
          !historyItem.isDeleted,
          historyItem.modelContext != nil else {
      return false
    }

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

    if replacementData != nil {
      decorator.invalidateCachedContent()
    }

    if updatePin {
      pinManager.applySavedPinChange(of: decorator, from: oldPin, to: normalizedNewPin)
      updateShortcuts()
    }

    let updatedEntry = HistoryIndexEntry.make(from: historyItem)
    decorator.syncFromIndexEntry(updatedEntry)
    decorator.refreshDisplayTitle()
    updateEntryInIndex(updatedEntry)
    if historyItem.isPinnedItem {
      let pinnedByID = Dictionary(uniqueKeysWithValues: allPinnedEntries.map { ($0.id, $0) })
      allPinnedEntries = pinManager.pinnedItems.compactMap { pinnedByID[$0.id] }
      rebuildEntryIndexLookup()
      if !isFiltered {
        matchedPinnedIDs = allPinnedEntries.map(\.id)
        pinnedItems = pinManager.pinnedItems
      }
    }

    if isFiltered {
      scheduleQuery(logPerf: false)
    }
    reconcileActiveTargets()
    return true
  }

  // MARK: - Materialization & Index Helpers

  private func indexEntry(forID id: UUID) -> HistoryIndexEntry? {
    guard let encoded = entryIndexByID[id] else { return nil }
    if encoded >= 0 {
      return encoded < allUnpinnedEntries.count ? allUnpinnedEntries[encoded] : nil
    } else {
      let pinnedIdx = ~encoded
      return pinnedIdx < allPinnedEntries.count ? allPinnedEntries[pinnedIdx] : nil
    }
  }

  private func hasIndexEntry(forID id: UUID) -> Bool {
    entryIndexByID[id] != nil
  }

  private func rebuildEntryIndexLookup() {
    entryIndexByID.removeAll(keepingCapacity: true)
    entryIndexByID.reserveCapacity(allPinnedEntries.count + allUnpinnedEntries.count)
    for (idx, entry) in allPinnedEntries.enumerated() {
      entryIndexByID[entry.id] = ~idx
    }
    for (idx, entry) in allUnpinnedEntries.enumerated() {
      entryIndexByID[entry.id] = idx
    }
  }

  private func ensureWindowBucketCapacity(forRowCount rowCount: Int) {
    let needed = rowCount > 0 ? ((rowCount - 1) >> Self.windowBucketShift) + 1 : 0
    while windowBuckets.count < needed {
      windowBuckets.append(WindowBucket())
    }
    if windowBuckets.count > needed {
      windowBuckets.removeSubrange(needed..<windowBuckets.count)
    }
  }

  private func bumpAllWindowRevisions() {
    for bucket in windowBuckets {
      bucket.revision &+= 1
    }
    windowRevision &+= 1
  }

  /// Lazily attaches a SwiftData `HistoryItem` to an index-backed decorator when an action
  /// needs storage access (copy, edit, pin, delete, OCR, or special-symbol refresh).
  @discardableResult
  @MainActor
  func attachStoredItem(to decorator: HistoryItemDecorator) -> HistoryItem? {
    if let existing = decorator.storedItem,
       !existing.isDeleted,
       existing.modelContext != nil {
      return existing
    }
    guard let fetched = fetchStoredItems(forIDs: [decorator.id]).first,
          !fetched.isDeleted,
          fetched.modelContext != nil else {
      return nil
    }
    decorator.attachStoredItem(fetched)
    return fetched
  }

  @MainActor
  private func ensureMaterializedWithStorage(forID id: UUID) -> HistoryItemDecorator? {
    guard let decorator = materializeItemIfStored(withID: id) else {
      return nil
    }
    guard attachStoredItem(to: decorator) != nil else {
      return nil
    }
    return decorator
  }

  /// Materializes pinned items with SwiftData `HistoryItem` backing (count is small).
  @MainActor
  private func materializePinnedDecorators(for ids: [UUID]) -> [HistoryItemDecorator] {
    guard !ids.isEmpty else { return [] }

    var missingIDs: [UUID] = []
    var seenMissing = Set<UUID>()
    for id in ids {
      if let existing = materializedByID[id],
         let loaded = existing.storedItem,
         !loaded.isDeleted,
         loaded.modelContext != nil {
        continue
      }
      if seenMissing.insert(id).inserted {
        missingIDs.append(id)
      }
    }

    if !missingIDs.isEmpty {
      let fetched = fetchStoredItems(forIDs: missingIDs)
      for item in fetched {
        let id = item.ensureStableID()
        let entry = indexEntry(forID: id)
        if let existing = materializedByID[id] {
          existing.attachStoredItem(item)
          if let pin = item.pin, !pin.isEmpty {
            existing.syncPinState(isPinned: true, pinKey: pin)
          }
          continue
        }
        let shortcuts: [KeyShortcut] = if item.isPinnedItem, let pin = item.pin, !pin.isEmpty {
          KeyShortcut.create(character: pin)
        } else {
          []
        }
        let decorator = HistoryItemDecorator(item, indexEntry: entry, shortcuts: shortcuts)
        if didToggleSpecialSymbols && !decorator.hasImage && !decorator.kindFlags.contains(.hasCustomTitle) {
          decorator.refreshDisplayTitle()
          syncIndexEntryTitle(id: id, newTitle: decorator.title)
        }
        materializedByID[id] = decorator
      }
    }

    return ids.compactMap { materializedByID[$0] }
  }

  /// Materializes unpinned row decorators purely from the in-memory `HistoryIndexEntry` array
  /// without faulting any SwiftData `HistoryItem` into `ModelContext`.
  @MainActor
  private func materializeMissingDecorators(for ids: [UUID]) -> [HistoryItemDecorator] {
    guard !ids.isEmpty else { return [] }

    var created: [HistoryItemDecorator] = []
    var specialSymbolRefreshTargets: [HistoryItemDecorator] = []

    for id in ids where materializedByID[id] == nil {
      guard let entry = indexEntry(forID: id) else { continue }
      let decorator = HistoryItemDecorator(indexEntry: entry)
      materializedByID[id] = decorator
      created.append(decorator)
      if didToggleSpecialSymbols && !decorator.hasImage && !decorator.kindFlags.contains(.hasCustomTitle) {
        specialSymbolRefreshTargets.append(decorator)
      }
    }

    if !specialSymbolRefreshTargets.isEmpty {
      let fetched = fetchStoredItems(forIDs: specialSymbolRefreshTargets.map(\.id))
      let fetchedByID = Dictionary(
        fetched.compactMap { item -> (UUID, HistoryItem)? in
          guard let id = item.stableID else { return nil }
          return (id, item)
        },
        uniquingKeysWith: { first, _ in first }
      )
      for decorator in specialSymbolRefreshTargets {
        if let item = fetchedByID[decorator.id] {
          decorator.attachStoredItem(item)
          decorator.refreshDisplayTitle()
          syncIndexEntryTitle(id: decorator.id, newTitle: decorator.title)
          decorator.detachStoredItem()
        }
      }
    }

    return created
  }

  @MainActor
  private func materializeDecorators(for ids: [UUID]) -> [HistoryItemDecorator] {
    guard !ids.isEmpty else { return [] }
    _ = materializeMissingDecorators(for: ids)
    return ids.compactMap { materializedByID[$0] }
  }

  @MainActor
  private func materializeItemIfStored(withID id: UUID) -> HistoryItemDecorator? {
    if let existing = materializedByID[id] {
      return existing
    }
    guard hasIndexEntry(forID: id) else {
      return nil
    }
    return materializeDecorators(for: [id]).first
  }

  @MainActor
  private func fetchStoredItems(
    forIDs ids: [UUID],
    in context: ModelContext = Storage.shared.context
  ) -> [HistoryItem] {
    guard !ids.isEmpty else { return [] }
    var results: [HistoryItem] = []
    results.reserveCapacity(ids.count)

    var start = 0
    while start < ids.count {
      let end = min(start + Self.fetchChunkSize, ids.count)
      let optionalIDs: [UUID?] = ids[start..<end].map { Optional($0) }
      let descriptor = FetchDescriptor<HistoryItem>(
        predicate: #Predicate { optionalIDs.contains($0.stableID) }
      )
      if let batch = try? context.fetch(descriptor) {
        results.append(contentsOf: batch)
      }
      start = end
    }
    return results
  }

  @MainActor
  @discardableResult
  private func evictUnusedDecorators(keepingInWindow activeWindowIDs: Set<UUID>) -> [UUID] {
    var keepIDs = activeWindowIDs
    for entry in allPinnedEntries {
      keepIDs.insert(entry.id)
    }
    // Keep the top 9 unpinned decorators alive so numeric Cmd+1..9 shortcuts always work.
    var offWindowShortcutIDs: [UUID] = []
    for id in unpinnedRowIDs.prefix(Self.shortcutSlotCount) {
      keepIDs.insert(id)
      if !activeWindowIDs.contains(id) {
        offWindowShortcutIDs.append(id)
      }
    }
    let leadID = AppState.shared.navigator.leadSelection
    if let leadID {
      keepIDs.insert(leadID)
    }
    let editingID = AppState.shared.editingItem?.id
    if let editingID {
      keepIDs.insert(editingID)
    }

    let evictedIDs = materializedByID.keys.filter { !keepIDs.contains($0) }
    for id in evictedIDs {
      if let decorator = materializedByID.removeValue(forKey: id) {
        cleanup(decorator)
      }
    }

    // Release thumbnails/previews on off-window shortcut slots too so scrolled-away images free memory.
    for id in offWindowShortcutIDs where id != leadID && id != editingID {
      materializedByID[id]?.cleanupImages()
    }

    return evictedIDs
  }

  @MainActor
  private func clampMaterializedWindow() {
    let count = unpinnedRowIDs.count
    materializedWindowStart = max(0, min(materializedWindowStart, count))
    materializedWindowEnd = max(materializedWindowStart, min(materializedWindowEnd, count))
    materializedWindowAnchor = count > 0 ? max(0, min(materializedWindowAnchor, count - 1)) : 0
  }

  @MainActor
  private func rebuildUnpinnedIndexLookup() {
    unpinnedIndexByID.removeAll(keepingCapacity: true)
    for (idx, id) in unpinnedRowIDs.enumerated() {
      unpinnedIndexByID[id] = idx
    }
    ensureWindowBucketCapacity(forRowCount: unpinnedRowIDs.count)
  }

  @MainActor
  private func topUpFirstPageIfNeeded() {
    let targetCount = min(Self.pageSize, matchedUnpinnedIDs.count)
    if unpinnedRowIDs.count < targetCount {
      let existingIDs = Set(unpinnedRowIDs)
      let neededIDs = matchedUnpinnedIDs
        .prefix(targetCount)
        .filter { !existingIDs.contains($0) }
      if !neededIDs.isEmpty {
        let added = materializeMissingDecorators(for: Array(neededIDs))
        if !added.isEmpty {
          applyCurrentHighlights(to: added)
        }
        unpinnedRowIDs = Array(matchedUnpinnedIDs.prefix(targetCount))
        loadedUnpinnedCount = unpinnedRowIDs.count
      }
    }
    clampMaterializedWindow()
    if materializedWindowEnd < min(Self.pageSize, unpinnedRowIDs.count) && materializedWindowStart == 0 {
      materializedWindowEnd = min(Self.pageSize, unpinnedRowIDs.count)
    }
    rebuildUnpinnedIndexLookup()
    bumpAllWindowRevisions()
  }

  @MainActor
  private func updateEntryInIndex(_ entry: HistoryIndexEntry) {
    indexRevision &+= 1
    queryEngine.invalidateCache()
    guard let encoded = entryIndexByID[entry.id] else { return }
    if encoded >= 0 {
      if encoded < allUnpinnedEntries.count {
        allUnpinnedEntries[encoded] = entry
      }
    } else {
      let pinnedIdx = ~encoded
      if pinnedIdx < allPinnedEntries.count {
        allPinnedEntries[pinnedIdx] = entry
      }
    }
  }

  @MainActor
  private func insertNewUnpinnedEntry(_ entry: HistoryIndexEntry, decorator: HistoryItemDecorator) {
    let sortBy = Defaults[.sortBy]
    let insertIdx = Sorter.insertionIndex(for: entry, in: allUnpinnedEntries, by: sortBy)
    allUnpinnedEntries.insert(entry, at: insertIdx)
    rebuildEntryIndexLookup()

    if !isFiltered {
      matchedUnpinnedIDs.insert(entry.id, at: insertIdx)
      if insertIdx <= unpinnedRowIDs.count {
        unpinnedRowIDs.insert(entry.id, at: insertIdx)
        loadedUnpinnedCount = unpinnedRowIDs.count
        if insertIdx <= materializedWindowStart && materializedWindowStart > 0 {
          materializedWindowStart += 1
          materializedWindowEnd += 1
          materializedWindowAnchor += 1
        } else if insertIdx <= materializedWindowEnd {
          materializedWindowEnd = min(unpinnedRowIDs.count, materializedWindowEnd + 1)
        }
        rebuildUnpinnedIndexLookup()
        bumpAllWindowRevisions()
      }
    }
  }

  @MainActor
  private func reinsertUnpinnedEntry(_ entry: HistoryIndexEntry, decorator: HistoryItemDecorator) {
    let sortBy = Defaults[.sortBy]
    allUnpinnedEntries.removeAll { $0.id == entry.id }
    let insertIdx = Sorter.insertionIndex(for: entry, in: allUnpinnedEntries, by: sortBy)
    allUnpinnedEntries.insert(entry, at: insertIdx)
    rebuildEntryIndexLookup()

    if !isFiltered {
      matchedUnpinnedIDs.removeAll { $0 == entry.id }
      matchedUnpinnedIDs.insert(entry.id, at: insertIdx)
      unpinnedRowIDs.removeAll { $0 == entry.id }
      if insertIdx <= unpinnedRowIDs.count || insertIdx < Self.pageSize {
        unpinnedRowIDs.insert(entry.id, at: min(insertIdx, unpinnedRowIDs.count))
      }
      loadedUnpinnedCount = unpinnedRowIDs.count
      clampMaterializedWindow()
      if insertIdx < materializedWindowStart {
        materializedWindowStart = 0
        materializedWindowEnd = min(unpinnedRowIDs.count, max(materializedWindowEnd, Self.pageSize))
      } else if insertIdx >= materializedWindowEnd && insertIdx < unpinnedRowIDs.count {
        materializedWindowEnd = min(unpinnedRowIDs.count, insertIdx + 1)
      }
      rebuildUnpinnedIndexLookup()
      bumpAllWindowRevisions()
    }
  }

  // MARK: - Deduplication

  @MainActor
  private func findSimilarDecorator(
    _ item: HistoryItem,
    modifiedMatch: HistoryItemDecorator?
  ) -> HistoryItemDecorator? {
    if !item.hasImageContent {
      let incomingTitle = item.displayTitle()
      var candidateIDs: [UUID] = []

      for entry in allPinnedEntries where !entry.flags.contains(.hasImage) {
        if entry.title == incomingTitle || entry.flags.contains(.hasCustomTitle) {
          candidateIDs.append(entry.id)
        }
      }
      for entry in allUnpinnedEntries where !entry.flags.contains(.hasImage) {
        if entry.title == incomingTitle || entry.flags.contains(.hasCustomTitle) {
          candidateIDs.append(entry.id)
        }
      }

      if let match = firstSupersedingDecorator(for: item, among: candidateIDs) {
        return match
      }
    } else {
      // Check pinned image items and any unpinned image items already loaded in SwiftData memory
      // without faulting unrelated unloaded image BLOBs.
      var checkedIDs = Set<UUID>()
      for decorator in pinManager.pinnedItems where decorator.hasImage {
        checkedIDs.insert(decorator.id)
        if let existingItem = decorator.storedItem,
           existingItem != item,
           existingItem.supersedes(item) {
          return decorator
        }
      }
      for decorator in materializedByID.values where !decorator.isPinned && decorator.hasImage && decorator.hasLoadedStoredItem {
        if checkedIDs.insert(decorator.id).inserted,
           let existingItem = decorator.storedItem,
           existingItem != item,
           existingItem.supersedes(item) {
          return decorator
        }
      }

      // Narrow remaining images by exact byte length in SQLite (zero BLOB reads).
      if let sig = item.primaryImageContentSignature,
         let candidateIDs = HistoryIndexLoader.findImageCandidateIDs(
          sqliteURL: Storage.shared.url,
          imageType: sig.type,
          byteCount: sig.byteCount
         ) {
        let remainingIDs = candidateIDs.filter { !checkedIDs.contains($0) && hasIndexEntry(forID: $0) }
        if let match = firstSupersedingDecorator(for: item, among: remainingIDs) {
          return match
        }
      } else if item.universalClipboard {
        let universalImageIDs = allUnpinnedEntries
          .filter { $0.flags.contains(.universalClipboard) && $0.flags.contains(.hasImage) && !checkedIDs.contains($0.id) }
          .map(\.id)
        if let match = firstSupersedingDecorator(for: item, among: universalImageIDs) {
          return match
        }
      }
    }

    return modifiedMatch
  }

  @MainActor
  private func firstSupersedingDecorator(
    for incoming: HistoryItem,
    among candidateIDs: [UUID]
  ) -> HistoryItemDecorator? {
    guard !candidateIDs.isEmpty else { return nil }

    var unloadedIDs: [UUID] = []
    for id in candidateIDs {
      if let decorator = materializedByID[id],
         let loadedItem = decorator.storedItem,
         !loadedItem.isDeleted,
         loadedItem.modelContext != nil {
        if loadedItem != incoming && loadedItem.supersedes(incoming) {
          return decorator
        }
      } else {
        unloadedIDs.append(id)
      }
    }

    guard !unloadedIDs.isEmpty else { return nil }
    let fetched = fetchStoredItems(forIDs: unloadedIDs)
    let fetchedByID = Dictionary(
      fetched.compactMap { item -> (UUID, HistoryItem)? in
        guard let id = item.stableID else { return nil }
        return (id, item)
      },
      uniquingKeysWith: { first, _ in first }
    )

    for id in unloadedIDs {
      guard let candidate = fetchedByID[id],
            candidate != incoming,
            candidate.supersedes(incoming) else {
        continue
      }
      if let existing = materializedByID[id] {
        existing.attachStoredItem(candidate)
        return existing
      }
      let entry = indexEntry(forID: id)
      let shortcuts: [KeyShortcut] = if candidate.isPinnedItem, let pin = candidate.pin, !pin.isEmpty {
        KeyShortcut.create(character: pin)
      } else {
        []
      }
      let decorator = HistoryItemDecorator(candidate, indexEntry: entry, shortcuts: shortcuts)
      materializedByID[id] = decorator
      return decorator
    }

    return nil
  }

  @MainActor
  private func isModified(_ item: HistoryItem) -> HistoryItemDecorator? {
    guard let modified = item.modified,
          let id = sessionLog[modified] else {
      return nil
    }
    guard let decorator = ensureMaterializedWithStorage(forID: id),
          let storedHistoryItem = decorator.storedItem,
          !storedHistoryItem.isDeleted,
          storedHistoryItem.modelContext != nil else {
      sessionLog.removeValue(forKey: modified)
      sessionLogOrder.removeAll { $0 == modified }
      return nil
    }
    return decorator
  }

  // MARK: - Session Log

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
    Set(entryIndexByID.keys)
  }

  @MainActor
  var firstVisibleNavItem: HistoryItemDecorator? {
    if let pinned = pinnedItems.first(where: \.isVisible) {
      return pinned
    }
    guard let firstID = unpinnedRowIDs.first else { return nil }
    handleRowAppear(id: firstID)
    return materializeItemIfStored(withID: firstID)
  }

  @MainActor
  var lastVisibleNavItem: HistoryItemDecorator? {
    if let lastID = unpinnedRowIDs.last {
      handleRowAppear(id: lastID)
      return materializeItemIfStored(withID: lastID)
    }
    return pinnedItems.last(where: \.isVisible)
  }

  @MainActor
  func visibleItem(withID id: UUID) -> HistoryItemDecorator? {
    if let pinned = pinnedItems.first(where: { $0.id == id }) {
      return pinned
    }
    guard unpinnedIndexByID[id] != nil else { return nil }
    handleRowAppear(id: id)
    return materializeItemIfStored(withID: id)
  }

  @MainActor
  func visibleItem(beforeID id: UUID) -> HistoryItemDecorator? {
    if let pinnedIdx = pinnedItems.firstIndex(where: { $0.id == id }) {
      guard pinnedIdx > 0 else { return nil }
      return pinnedItems[pinnedIdx - 1]
    }
    guard let unpinnedIdx = unpinnedIndexByID[id] else { return nil }
    if unpinnedIdx > 0 {
      let prevID = unpinnedRowIDs[unpinnedIdx - 1]
      handleRowAppear(id: prevID)
      return materializeItemIfStored(withID: prevID)
    }
    return pinnedItems.last(where: \.isVisible)
  }

  @MainActor
  func visibleItem(afterID id: UUID) -> HistoryItemDecorator? {
    if let pinnedIdx = pinnedItems.firstIndex(where: { $0.id == id }) {
      if pinnedIdx + 1 < pinnedItems.count {
        return pinnedItems[pinnedIdx + 1]
      }
      guard let firstUnpinnedID = unpinnedRowIDs.first else { return nil }
      handleRowAppear(id: firstUnpinnedID)
      return materializeItemIfStored(withID: firstUnpinnedID)
    }
    guard let unpinnedIdx = unpinnedIndexByID[id] else { return nil }
    handleRowAppear(id: id)
    guard unpinnedIdx + 1 < unpinnedRowIDs.count else { return nil }
    let nextID = unpinnedRowIDs[unpinnedIdx + 1]
    handleRowAppear(id: nextID)
    return materializeItemIfStored(withID: nextID)
  }

  @MainActor
  private func nearestVisibleItem(to id: UUID, where predicate: (UUID) -> Bool) -> UUID? {
    let allVisibleIDs = pinnedItems.map(\.id) + unpinnedRowIDs
    guard let index = allVisibleIDs.firstIndex(of: id) else { return nil }
    var offset = 1
    while index + offset < allVisibleIDs.count || index - offset >= 0 {
      if index + offset < allVisibleIDs.count {
        let candidate = allVisibleIDs[index + offset]
        if predicate(candidate) {
          return candidate
        }
      }
      if index - offset >= 0 {
        let candidate = allVisibleIDs[index - offset]
        if predicate(candidate) {
          return candidate
        }
      }
      offset += 1
    }
    return nil
  }

  @MainActor
  private func reconcileActiveTargets(preferredSelectionID: UUID? = nil) {
    let appState = AppState.shared

    if !appState.checkedIDs.isEmpty {
      let validIDs = storedItemIDs()
      appState.checkedIDs.removeAll { !validIDs.contains($0) }
    }

    if let editingItem = appState.editingItem {
      if let current = ensureMaterializedWithStorage(forID: editingItem.id),
         let storedHistoryItem = current.storedItem,
         !storedHistoryItem.isDeleted,
         storedHistoryItem.modelContext != nil {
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

  func storedItem(withID id: UUID) -> HistoryItemDecorator? {
    materializedByID[id]
  }

  private func updateShortcuts() {
    for item in pinManager.pinnedItems {
      if let pin = item.storedItem?.pin ?? item.pinKey, !pin.isEmpty {
        item.shortcuts = KeyShortcut.create(character: pin)
      } else {
        item.shortcuts = []
      }
    }

    updateUnpinnedShortcuts()
  }

  @MainActor
  private func updateTitlesForSpecialSymbols() {
    didToggleSpecialSymbols = true
    let showSpecialSymbols = Defaults[.showSpecialSymbols]
    let targets = materializedByID.values.filter { !$0.hasImage && !$0.kindFlags.contains(.hasCustomTitle) }
    let unloadedIDs = targets.filter { !$0.hasLoadedStoredItem }.map(\.id)
    var fetchedByID: [UUID: HistoryItem] = [:]
    if !unloadedIDs.isEmpty {
      for fetched in fetchStoredItems(forIDs: unloadedIDs) {
        if let id = fetched.stableID {
          fetchedByID[id] = fetched
        }
      }
    }
    for item in targets {
      let wasUnloaded = !item.hasLoadedStoredItem
      if wasUnloaded, let fetched = fetchedByID[item.id] {
        item.attachStoredItem(fetched)
      }
      item.refreshDisplayTitle(showSpecialSymbols: showSpecialSymbols)
      syncIndexEntryTitle(id: item.id, newTitle: item.title)
      if wasUnloaded && !item.isPinned && AppState.shared.editingItem?.id != item.id {
        item.detachStoredItem()
      }
    }
    if isFiltered {
      scheduleQuery(logPerf: false)
    }
  }

  @MainActor
  private func updateUnpinnedShortcuts() {
    let topIDs = Array(unpinnedRowIDs.prefix(Self.shortcutSlotCount))
    let topSet = Set(topIDs)
    for (id, decorator) in materializedByID where !decorator.isPinned && !topSet.contains(id) && !decorator.shortcuts.isEmpty {
      decorator.shortcuts = []
    }

    let topDecorators = materializeDecorators(for: topIDs)
    var index = 1
    for item in topDecorators where item.isVisible {
      item.shortcuts = KeyShortcut.create(character: String(index))
      index += 1
    }
  }
}
