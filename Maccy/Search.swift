import AppKit
import Defaults
import Fuse
import os

class Search {
  nonisolated enum Mode: String, CaseIterable, Identifiable, CustomStringConvertible, Defaults.Serializable, Sendable {
    case exact
    case fuzzy
    case regexp
    case mixed

    var id: Self { self }

    var description: String {
      switch self {
      case .exact:
        return NSLocalizedString("Exact", tableName: "GeneralSettings", comment: "")
      case .fuzzy:
        return NSLocalizedString("Fuzzy", tableName: "GeneralSettings", comment: "")
      case .regexp:
        return NSLocalizedString("Regex", tableName: "GeneralSettings", comment: "")
      case .mixed:
        return NSLocalizedString("Mixed", tableName: "GeneralSettings", comment: "")
      }
    }
  }

  struct SearchResult: Equatable {
    var score: Double?
    var object: Searchable
    var ranges: [Range<String.Index>] = []
  }

  typealias Searchable = HistoryItemDecorator

  private let fuse = Fuse(threshold: 0.7) // threshold found by trial-and-error
  private let fuzzySearchLimit = 5_000

  func search(string: String, within: [Searchable]) -> [SearchResult] {
    guard !string.isEmpty else {
      return within.map { SearchResult(object: $0) }
    }

    switch Defaults[.searchMode] {
    case .mixed:
      return mixedSearch(string: string, within: within)
    case .regexp:
      return simpleSearch(string: string, within: within, options: .regularExpression)
    case .fuzzy:
      return fuzzySearch(string: string, within: within)
    default:
      return simpleSearch(string: string, within: within, options: .caseInsensitive)
    }
  }

  private func fuzzySearch(string: String, within: [Searchable]) -> [SearchResult] {
    let pattern = fuse.createPattern(from: string)
    let searchResults: [SearchResult] = within.compactMap { item in
      fuzzySearch(for: pattern, in: item.title, of: item)
    }
    let sortedResults = searchResults.sorted(by: { ($0.score ?? 0) < ($1.score ?? 0) })
    return sortedResults
  }

  private func fuzzySearch(
    for pattern: Fuse.Pattern?,
    in searchString: String,
    of item: Searchable
  ) -> SearchResult? {
    var searchString = searchString
    if searchString.count > fuzzySearchLimit {
      // shortcut to avoid slow search
      let stopIndex = searchString.index(searchString.startIndex, offsetBy: fuzzySearchLimit)
      searchString = "\(searchString[...stopIndex])"
    }

    if let fuzzyResult = fuse.search(pattern, in: searchString) {
      return SearchResult(
        score: fuzzyResult.score,
        object: item,
        ranges: fuzzyResult.ranges.map {
          let startIndex = searchString.startIndex
          let lowerBound = searchString.index(startIndex, offsetBy: $0.lowerBound)
          let upperBound = searchString.index(startIndex, offsetBy: $0.upperBound + 1)

          return lowerBound..<upperBound
        }
      )
    } else {
      return nil
    }
  }

  private func simpleSearch(
    string: String,
    within: [Searchable],
    options: NSString.CompareOptions
  ) -> [SearchResult] {
    return within.compactMap { simpleSearch(for: string, in: $0.title, of: $0, options: options) }
  }

  private func simpleSearch(
    for string: String,
    in searchString: String,
    of item: Searchable,
    options: NSString.CompareOptions
  ) -> SearchResult? {
    if let range = searchString.range(of: string, options: options, range: nil, locale: nil) {
      return SearchResult(object: item, ranges: [range])
    } else {
      return nil
    }
  }

  private func mixedSearch(string: String, within: [Searchable]) -> [SearchResult] {
    var results = simpleSearch(string: string, within: within, options: .caseInsensitive)
    guard results.isEmpty else {
      return results
    }

    results = simpleSearch(string: string, within: within, options: .regularExpression)
    guard results.isEmpty else {
      return results
    }

    results = fuzzySearch(string: string, within: within)
    guard results.isEmpty else {
      return results
    }

    return []
  }
}

nonisolated struct HistoryQuerySnapshot: Sendable {
  let version: UInt64
  let indexRevision: UInt64
  let query: String
  let category: HistoryCategory
  let filter: HistoryFilter
  let searchMode: Search.Mode
  let pinnedEntries: [HistoryIndexEntry]
  let unpinnedEntries: [HistoryIndexEntry]
  let highlightLimit: Int
  let now: Date
  let startedAt: CFAbsoluteTime
  let logPerf: Bool
}

nonisolated struct HistoryQueryResult: Sendable {
  let version: UInt64
  let query: String
  let pinnedEffectiveMode: Search.Mode
  let unpinnedEffectiveMode: Search.Mode
  let matchedPinnedIDs: [UUID]
  let matchedUnpinnedIDs: [UUID]
  let pinnedHighlightRanges: [UUID: [NSRange]]
  let firstPageHighlightRanges: [UUID: [NSRange]]
  let startedAt: CFAbsoluteTime
  let logPerf: Bool
}

nonisolated final class HistoryQueryEngine: Sendable {
  private static let fuzzySearchLimit = 5_000
  private static let fuzzyThreshold = 0.7
  private static let fuzzyDistance = 100
  private static let fuzzyMaxBitapPatternLength = 62
  private static let fuzzyParallelThreshold = 512

  private struct ExactQueryCache: Sendable {
    let indexRevision: UInt64
    let category: HistoryCategory
    let filter: HistoryFilter
    let lowerQuery: String
    let pinnedMatches: [HistoryIndexEntry]
    let unpinnedMatches: [HistoryIndexEntry]
  }

  private let queue = DispatchQueue(
    label: "org.p0deje.Maccy.historyQuery",
    qos: .userInitiated
  )
  private let latestVersion = OSAllocatedUnfairLock(initialState: UInt64(0))
  private let exactCache = OSAllocatedUnfairLock<ExactQueryCache?>(initialState: nil)

  func updateLatestVersion(_ version: UInt64) {
    latestVersion.withLock { current in
      if version > current {
        current = version
      }
    }
  }

  func invalidateCache() {
    exactCache.withLock { $0 = nil }
  }

  func executeAsync(
    _ snapshot: HistoryQuerySnapshot,
    completion: @escaping @Sendable (HistoryQueryResult) -> Void
  ) {
    updateLatestVersion(snapshot.version)
    queue.async { [weak self] in
      guard let self else { return }
      let currentLatest = self.latestVersion.withLock { $0 }
      guard snapshot.version >= currentLatest else { return }

      let result = self.execute(snapshot)

      let postLatest = self.latestVersion.withLock { $0 }
      guard snapshot.version >= postLatest else { return }

      completion(result)
    }
  }

  func execute(_ snapshot: HistoryQuerySnapshot) -> HistoryQueryResult {
    let cached = exactCache.withLock { $0 }
    let (result, nextExactCache) = Self.executeInternal(snapshot, previousExactCache: cached)
    if let nextExactCache {
      exactCache.withLock { $0 = nextExactCache }
    } else if snapshot.query.isEmpty {
      exactCache.withLock { $0 = nil }
    }
    return result
  }

  static func execute(_ snapshot: HistoryQuerySnapshot) -> HistoryQueryResult {
    executeInternal(snapshot, previousExactCache: nil).0
  }

  private static func executeInternal(
    _ snapshot: HistoryQuerySnapshot,
    previousExactCache: ExactQueryCache?
  ) -> (HistoryQueryResult, ExactQueryCache?) {
    let now = snapshot.now
    let activeFilter = snapshot.filter
    let category = snapshot.category
    let lowerQuery = snapshot.query.lowercased()

    // For exact search (and the exact pass of mixed search), extending the previous query
    // is strictly monotonic: every match of the longer query must match the shorter query.
    let canReuseExactCandidates: Bool = {
      guard !snapshot.query.isEmpty,
            snapshot.searchMode == .exact,
            let cache = previousExactCache,
            cache.indexRevision == snapshot.indexRevision,
            cache.category == category,
            cache.filter == activeFilter,
            activeFilter.date == nil,
            !cache.lowerQuery.isEmpty,
            lowerQuery.count >= cache.lowerQuery.count,
            !needsUnicodeExactFallback(snapshot.query),
            !needsUnicodeExactFallback(cache.lowerQuery),
            utf8Contains(lowerQuery, needle: Array(cache.lowerQuery.utf8)) else {
        return false
      }
      return true
    }()

    let pinnedPool: [HistoryIndexEntry]
    let unpinnedPool: [HistoryIndexEntry]

    if canReuseExactCandidates, let cache = previousExactCache {
      pinnedPool = cache.pinnedMatches
      unpinnedPool = cache.unpinnedMatches
    } else if category == .all && activeFilter.isEmpty {
      pinnedPool = snapshot.pinnedEntries
      unpinnedPool = snapshot.unpinnedEntries
    } else {
      let matchesFilter: (HistoryIndexEntry) -> Bool = { entry in
        activeFilter.isEmpty || activeFilter.matches(entry, now: now)
      }
      switch category {
      case .all:
        pinnedPool = snapshot.pinnedEntries.filter(matchesFilter)
        unpinnedPool = snapshot.unpinnedEntries.filter(matchesFilter)
      case .pinned:
        pinnedPool = snapshot.pinnedEntries.filter(matchesFilter)
        unpinnedPool = []
      case .text, .image, .file, .link, .video, .audio, .document, .archive, .application:
        pinnedPool = snapshot.pinnedEntries.filter { category.matches($0) && matchesFilter($0) }
        unpinnedPool = snapshot.unpinnedEntries.filter { category.matches($0) && matchesFilter($0) }
      }
    }

    guard !snapshot.query.isEmpty else {
      return (
        HistoryQueryResult(
          version: snapshot.version,
          query: snapshot.query,
          pinnedEffectiveMode: snapshot.searchMode,
          unpinnedEffectiveMode: snapshot.searchMode,
          matchedPinnedIDs: pinnedPool.map(\.id),
          matchedUnpinnedIDs: unpinnedPool.map(\.id),
          pinnedHighlightRanges: [:],
          firstPageHighlightRanges: [:],
          startedAt: snapshot.startedAt,
          logPerf: snapshot.logPerf
        ),
        nil
      )
    }

    let pinnedMatches = searchPool(
      query: snapshot.query,
      within: pinnedPool,
      mode: snapshot.searchMode,
      highlightLimit: Int.max,
      collectMatchedEntries: snapshot.searchMode == .exact
    )
    let unpinnedMatches = searchPool(
      query: snapshot.query,
      within: unpinnedPool,
      mode: snapshot.searchMode,
      highlightLimit: snapshot.highlightLimit,
      collectMatchedEntries: snapshot.searchMode == .exact
    )

    let nextCache: ExactQueryCache? = if snapshot.searchMode == .exact, activeFilter.date == nil {
      ExactQueryCache(
        indexRevision: snapshot.indexRevision,
        category: category,
        filter: activeFilter,
        lowerQuery: lowerQuery,
        pinnedMatches: pinnedMatches.matchedEntries,
        unpinnedMatches: unpinnedMatches.matchedEntries
      )
    } else {
      nil
    }

    return (
      HistoryQueryResult(
        version: snapshot.version,
        query: snapshot.query,
        pinnedEffectiveMode: pinnedMatches.effectiveMode,
        unpinnedEffectiveMode: unpinnedMatches.effectiveMode,
        matchedPinnedIDs: pinnedMatches.ids,
        matchedUnpinnedIDs: unpinnedMatches.ids,
        pinnedHighlightRanges: pinnedMatches.highlights,
        firstPageHighlightRanges: unpinnedMatches.highlights,
        startedAt: snapshot.startedAt,
        logPerf: snapshot.logPerf
      ),
      nextCache
    )
  }

  /// Computes highlight ranges for a single item title (used for lazy page 2+ materialization).
  static func highlightRanges(for title: String, query: String, mode: Search.Mode) -> [NSRange] {
    guard !query.isEmpty, !title.isEmpty else { return [] }
    switch mode {
    case .exact, .mixed:
      if let range = title.range(of: query, options: .caseInsensitive, range: nil, locale: nil) {
        return [NSRange(range, in: title)]
      }
      return []
    case .regexp:
      guard let regex = try? NSRegularExpression(pattern: query, options: []) else {
        return []
      }
      let nsLength = (title as NSString).length
      let match = regex.rangeOfFirstMatch(in: title, options: [], range: NSRange(location: 0, length: nsLength))
      return match.location != NSNotFound ? [match] : []
    case .fuzzy:
      let fuse = Fuse(threshold: fuzzyThreshold)
      let pattern = fuse.createPattern(from: query)
      let truncated = truncateForFuzzy(title)
      guard let fuzzyResult = fuse.search(pattern, in: truncated) else {
        return []
      }
      return convertFuseRanges(fuzzyResult.ranges, in: truncated)
    }
  }

  private struct PoolSearchOutput {
    let ids: [UUID]
    let matchedEntries: [HistoryIndexEntry]
    let highlights: [UUID: [NSRange]]
    let effectiveMode: Search.Mode
  }

  private static func searchPool(
    query: String,
    within entries: [HistoryIndexEntry],
    mode: Search.Mode,
    highlightLimit: Int,
    collectMatchedEntries: Bool
  ) -> PoolSearchOutput {
    guard !entries.isEmpty else {
      return PoolSearchOutput(ids: [], matchedEntries: [], highlights: [:], effectiveMode: mode)
    }

    switch mode {
    case .exact:
      return exactSearch(
        query: query,
        within: entries,
        highlightLimit: highlightLimit,
        collectMatchedEntries: collectMatchedEntries
      )
    case .regexp:
      return regexpSearch(query: query, within: entries, highlightLimit: highlightLimit)
    case .fuzzy:
      return fuzzySearch(query: query, within: entries, highlightLimit: highlightLimit)
    case .mixed:
      let exact = exactSearch(
        query: query,
        within: entries,
        highlightLimit: highlightLimit,
        collectMatchedEntries: false
      )
      if !exact.ids.isEmpty { return exact }
      let regex = regexpSearch(query: query, within: entries, highlightLimit: highlightLimit)
      if !regex.ids.isEmpty { return regex }
      return fuzzySearch(query: query, within: entries, highlightLimit: highlightLimit)
    }
  }

  private static func needsUnicodeExactFallback(_ query: String) -> Bool {
    query.unicodeScalars.contains { scalar in
      scalar.value >= 0x80
        && !(0x3000...0x9FFF).contains(scalar.value)
        && !(0xF900...0xFAFF).contains(scalar.value)
        && !(0xFF00...0xFFEF).contains(scalar.value)
    }
  }

  private static func exactSearch(
    query: String,
    within entries: [HistoryIndexEntry],
    highlightLimit: Int,
    collectMatchedEntries: Bool
  ) -> PoolSearchOutput {
    let lowerQuery = query.lowercased()
    let needleBytes = Array(lowerQuery.utf8)
    let needsUnicodeFallback = needsUnicodeExactFallback(query)

    var ids: [UUID] = []
    var matchedEntries: [HistoryIndexEntry] = []
    var highlights: [UUID: [NSRange]] = [:]

    for entry in entries {
      var matched = utf8Contains(entry.lowercasedTitle, needle: needleBytes)
      if !matched && needsUnicodeFallback {
        matched = entry.title.range(of: query, options: .caseInsensitive, range: nil, locale: nil) != nil
      }
      guard matched else { continue }

      ids.append(entry.id)
      if collectMatchedEntries {
        matchedEntries.append(entry)
      }
      if ids.count <= highlightLimit {
        if let range = entry.title.range(of: query, options: .caseInsensitive, range: nil, locale: nil) {
          highlights[entry.id] = [NSRange(range, in: entry.title)]
        }
      }
    }

    return PoolSearchOutput(
      ids: ids,
      matchedEntries: matchedEntries,
      highlights: highlights,
      effectiveMode: .exact
    )
  }

  private static func regexpSearch(
    query: String,
    within entries: [HistoryIndexEntry],
    highlightLimit: Int
  ) -> PoolSearchOutput {
    guard let regex = try? NSRegularExpression(pattern: query, options: []) else {
      return PoolSearchOutput(ids: [], matchedEntries: [], highlights: [:], effectiveMode: .regexp)
    }

    var ids: [UUID] = []
    var highlights: [UUID: [NSRange]] = [:]

    for entry in entries {
      let nsLength = (entry.title as NSString).length
      let match = regex.rangeOfFirstMatch(
        in: entry.title,
        options: [],
        range: NSRange(location: 0, length: nsLength)
      )
      guard match.location != NSNotFound else { continue }

      ids.append(entry.id)
      if ids.count <= highlightLimit {
        highlights[entry.id] = [match]
      }
    }

    return PoolSearchOutput(ids: ids, matchedEntries: [], highlights: highlights, effectiveMode: .regexp)
  }

  private final class ParallelScoreBuckets: @unchecked Sendable {
    private let storage: UnsafeMutablePointer<[(entryIndex: Int, score: Double)]>
    let count: Int

    init(count: Int) {
      self.count = count
      self.storage = .allocate(capacity: count)
      self.storage.initialize(repeating: [], count: count)
    }

    deinit {
      storage.deinitialize(count: count)
      storage.deallocate()
    }

    func store(_ items: [(entryIndex: Int, score: Double)], at index: Int) {
      storage[index] = items
    }

    func items(at index: Int) -> [(entryIndex: Int, score: Double)] {
      storage[index]
    }
  }

  private static func fuzzySearch(
    query: String,
    within entries: [HistoryIndexEntry],
    highlightLimit: Int
  ) -> PoolSearchOutput {
    guard let fastPattern = FastFusePattern(query: query) else {
      return PoolSearchOutput(ids: [], matchedEntries: [], highlights: [:], effectiveMode: .fuzzy)
    }

    // Fall back to Fuse directly only for unusually long patterns (> 62 chars).
    guard fastPattern.len <= fuzzyMaxBitapPatternLength else {
      return legacyFuzzySearch(query: query, within: entries, highlightLimit: highlightLimit)
    }

    var scored: [(entryIndex: Int, score: Double)] = []

    if entries.count >= fuzzyParallelThreshold {
      let chunkCount = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount))
      let total = entries.count
      let chunkSize = (total + chunkCount - 1) / chunkCount
      let buckets = ParallelScoreBuckets(count: chunkCount)

      DispatchQueue.concurrentPerform(iterations: chunkCount) { chunkIndex in
        let start = chunkIndex * chunkSize
        let end = min(start + chunkSize, total)
        guard start < end else { return }

        let workspace = FastFuseWorkspace()
        var local: [(entryIndex: Int, score: Double)] = []
        local.reserveCapacity(min(end - start, 256))

        for idx in start..<end {
          if let score = workspace.score(pattern: fastPattern, lowercasedTitle: entries[idx].lowercasedTitle) {
            local.append((idx, score))
          }
        }
        buckets.store(local, at: chunkIndex)
      }

      var totalMatched = 0
      for c in 0..<chunkCount {
        totalMatched += buckets.items(at: c).count
      }
      scored.reserveCapacity(totalMatched)
      for c in 0..<chunkCount {
        scored.append(contentsOf: buckets.items(at: c))
      }
    } else {
      let workspace = FastFuseWorkspace()
      scored.reserveCapacity(min(entries.count, 256))
      for idx in 0..<entries.count {
        if let score = workspace.score(pattern: fastPattern, lowercasedTitle: entries[idx].lowercasedTitle) {
          scored.append((idx, score))
        }
      }
    }

    // Swift's sort is stable, preserving original entry order on equal scores (identical to Fuse).
    scored.sort { $0.score < $1.score }

    var ids: [UUID] = []
    ids.reserveCapacity(scored.count)
    var highlights: [UUID: [NSRange]] = [:]

    let highlightCount = min(scored.count, highlightLimit)
    if highlightCount > 0 {
      highlights.reserveCapacity(highlightCount)
      let fuse = Fuse(threshold: fuzzyThreshold)
      let fusePattern = fuse.createPattern(from: query)
      for index in 0..<highlightCount {
        let entry = entries[scored[index].entryIndex]
        ids.append(entry.id)
        let truncated = truncateForFuzzy(entry.title)
        if let fuzzyResult = fuse.search(fusePattern, in: truncated) {
          highlights[entry.id] = convertFuseRanges(fuzzyResult.ranges, in: truncated)
        }
      }
    }

    if highlightCount < scored.count {
      for index in highlightCount..<scored.count {
        ids.append(entries[scored[index].entryIndex].id)
      }
    }

    return PoolSearchOutput(ids: ids, matchedEntries: [], highlights: highlights, effectiveMode: .fuzzy)
  }

  private static func legacyFuzzySearch(
    query: String,
    within entries: [HistoryIndexEntry],
    highlightLimit: Int
  ) -> PoolSearchOutput {
    let fuse = Fuse(threshold: fuzzyThreshold)
    let pattern = fuse.createPattern(from: query)

    var scored: [(id: UUID, score: Double, title: String, ranges: [CountableClosedRange<Int>])] = []
    scored.reserveCapacity(min(entries.count, 256))

    for entry in entries {
      let truncated = truncateForFuzzy(entry.title)
      if let result = fuse.search(pattern, in: truncated) {
        scored.append((entry.id, result.score, truncated, result.ranges))
      }
    }

    scored.sort { $0.score < $1.score }

    var ids: [UUID] = []
    ids.reserveCapacity(scored.count)
    var highlights: [UUID: [NSRange]] = [:]

    for (index, item) in scored.enumerated() {
      ids.append(item.id)
      if index < highlightLimit {
        highlights[item.id] = convertFuseRanges(item.ranges, in: item.title)
      }
    }

    return PoolSearchOutput(ids: ids, matchedEntries: [], highlights: highlights, effectiveMode: .fuzzy)
  }

  // MARK: - Bit-Exact Fast Fuse Bitap Scorer

  @inline(__always)
  private static func fuseCalculateScore(_ patternLength: Int, e: Int, loc: Int) -> Double {
    (Double(e) / Double(patternLength)) + (Double(loc) / Double(fuzzyDistance))
  }

  @inline(__always)
  private static func isSimpleNonCombiningScalar(_ v: UInt32) -> Bool {
    if v < 0x80 {
      return v != 0x0D
    }
    if v >= 0x4E00 && v <= 0x9FFF {
      return true
    }
    if (v >= 0x00A0 && v <= 0x02FF)
      || (v >= 0x3000 && v <= 0x30FF && v != 0x3099 && v != 0x309A)
      || (v >= 0xAC00 && v <= 0xD7AF)
      || (v >= 0xFF00 && v <= 0xFFEF) {
      return true
    }
    return false
  }

  private struct FastFusePattern: Sendable {
    let len: Int
    let mask: Int
    let isASCII: Bool
    let isSimpleScalar: Bool
    let patternBytes: [UInt8]
    let asciiAlphabet: [Int]
    let patternScalars: [UInt32]
    let uniqueScalars: [UInt32]
    let uniqueScalarMasks: [Int]
    let scalarAlphabet: [UInt32: Int]
    let patternChars: [Character]
    let charAlphabet: [Character: Int]

    init?(query: String) {
      let lower = query.lowercased()
      let chars = Array(lower)
      let len = chars.count
      guard len > 0 else { return nil }

      self.len = len
      self.mask = 1 << (len - 1)
      self.patternChars = chars

      var charAlpha = [Character: Int](minimumCapacity: len)
      for (i, c) in chars.enumerated() {
        charAlpha[c] = (charAlpha[c] ?? 0) | (1 << (len - i - 1))
      }
      self.charAlphabet = charAlpha

      let scalars = lower.unicodeScalars.map(\.value)
      let simpleScalar = scalars.count == len && scalars.allSatisfy(HistoryQueryEngine.isSimpleNonCombiningScalar)
      self.isSimpleScalar = simpleScalar
      if simpleScalar {
        self.patternScalars = scalars
        var sAlpha = [UInt32: Int](minimumCapacity: len)
        for (i, s) in scalars.enumerated() {
          sAlpha[s] = (sAlpha[s] ?? 0) | (1 << (len - i - 1))
        }
        var uScalars: [UInt32] = []
        var uMasks: [Int] = []
        uScalars.reserveCapacity(sAlpha.count)
        uMasks.reserveCapacity(sAlpha.count)
        for (k, v) in sAlpha {
          uScalars.append(k)
          uMasks.append(v)
        }
        self.scalarAlphabet = sAlpha
        self.uniqueScalars = uScalars
        self.uniqueScalarMasks = uMasks
      } else {
        self.patternScalars = []
        self.scalarAlphabet = [:]
        self.uniqueScalars = []
        self.uniqueScalarMasks = []
      }

      let utf8Bytes = Array(lower.utf8)
      let ascii = utf8Bytes.count == len && utf8Bytes.allSatisfy { $0 < 0x80 && $0 != 0x0D }
      self.isASCII = ascii
      if ascii {
        self.patternBytes = utf8Bytes
        var table = [Int](repeating: 0, count: 128)
        for (i, b) in utf8Bytes.enumerated() {
          table[Int(b)] |= (1 << (len - i - 1))
        }
        self.asciiAlphabet = table
      } else {
        self.patternBytes = []
        self.asciiAlphabet = []
      }
    }
  }

  private final class FastFuseWorkspace {
    private static let maxZeroErrorDistance = Int(HistoryQueryEngine.fuzzyThreshold * Double(HistoryQueryEngine.fuzzyDistance))

    private var bitArr = [Int](repeating: 0, count: 256)
    private var lastBitArr = [Int](repeating: 0, count: 256)
    private var scalarBuffer: [UInt32] = []
    private var charBuffer: [Character] = []

    init() {
      scalarBuffer.reserveCapacity(160)
      charBuffer.reserveCapacity(160)
    }

    func score(pattern: FastFusePattern, lowercasedTitle: String) -> Double? {
      if pattern.isASCII,
         let result = scoreASCIIIfPossible(pattern: pattern, lowercasedTitle: lowercasedTitle) {
        return result.matched ? result.score : nil
      }
      if pattern.isSimpleScalar,
         let result = scoreSimpleScalarIfPossible(pattern: pattern, lowercasedTitle: lowercasedTitle) {
        return result.matched ? result.score : nil
      }
      return scoreUnicode(pattern: pattern, lowercasedTitle: lowercasedTitle)
    }

    private func scoreASCIIIfPossible(
      pattern: FastFusePattern,
      lowercasedTitle: String
    ) -> (matched: Bool, score: Double)? {
      let pLen = pattern.len
      let maxInspect = Self.maxZeroErrorDistance + pLen + 1

      return lowercasedTitle.utf8.withContiguousStorageIfAvailable { buf -> (matched: Bool, score: Double)? in
        let totalBytes = buf.count
        let inspectCount = min(totalBytes, maxInspect)
        let asciiCheckCount = min(totalBytes, inspectCount + 1)

        var k = 0
        while k < asciiCheckCount {
          let b = buf[k]
          if b >= 0x80 || b == 0x0D {
            return nil
          }
          k += 1
        }

        if totalBytes == pLen {
          var eq = true
          for idx in 0..<pLen where buf[idx] != pattern.patternBytes[idx] {
            eq = false
            break
          }
          if eq {
            return (true, 0.0)
          }
        }

        var threshold = HistoryQueryEngine.fuzzyThreshold
        let exactMaxStart = min(Self.maxZeroErrorDistance, totalBytes - pLen)
        if exactMaxStart >= 0 {
          let firstByte = pattern.patternBytes[0]
          var pos = 0
          while pos <= exactMaxStart {
            if buf[pos] == firstByte {
              var j = 1
              while j < pLen && buf[pos + j] == pattern.patternBytes[j] {
                j += 1
              }
              if j == pLen {
                if pos == 0 {
                  return (true, 0.0)
                }
                let exactScore = Double(pos) / Double(HistoryQueryEngine.fuzzyDistance)
                if exactScore < threshold {
                  threshold = exactScore
                }
                break
              }
            }
            pos += 1
          }
        }

        let textLength = inspectCount
        ensureBitBuffers(for: pLen)

        let pMask = pattern.mask
        var score = 1.0
        var binMax = pLen + textLength

        pattern.asciiAlphabet.withUnsafeBufferPointer { alpha in
          for i in 0..<pLen {
            var binMin = 0
            var binMid = binMax
            while binMin < binMid {
              if HistoryQueryEngine.fuseCalculateScore(pLen, e: i, loc: binMid) <= threshold {
                binMin = binMid
              } else {
                binMax = binMid
              }
              binMid = ((binMax - binMin) / 2) + binMin
            }

            binMax = binMid
            let finish = min(binMid, textLength) + pLen

            bitArr.withUnsafeMutableBufferPointer { bPtr in
              lastBitArr.withUnsafeMutableBufferPointer { lPtr in
                for idx in 0...finish {
                  bPtr[idx] = 0
                }
                bPtr[finish + 1] = (1 << i) - 1

                var j = finish
                while j >= 1 {
                  let currentLocation = j - 1
                  let charMatch: Int = currentLocation < textLength ? alpha[Int(buf[currentLocation])] : 0

                  var val = ((bPtr[j + 1] << 1) | 1) & charMatch
                  if i > 0 {
                    val |= (((lPtr[j + 1] | lPtr[j]) << 1) | 1) | lPtr[j + 1]
                  }
                  bPtr[j] = val

                  if (val & pMask) != 0 {
                    score = HistoryQueryEngine.fuseCalculateScore(pLen, e: i, loc: currentLocation)
                    if score <= threshold {
                      threshold = score
                      if currentLocation == 0 {
                        break
                      }
                    }
                  }
                  j -= 1
                }
              }
            }

            if HistoryQueryEngine.fuseCalculateScore(pLen, e: i + 1, loc: 0) > threshold {
              break
            }
            swap(&bitArr, &lastBitArr)
          }
        }

        return score == 1.0 ? (false, 1.0) : (true, score)
      } ?? nil
    }

    private func scoreSimpleScalarIfPossible(
      pattern: FastFusePattern,
      lowercasedTitle: String
    ) -> (matched: Bool, score: Double)? {
      let pLen = pattern.len
      let maxInspect = Self.maxZeroErrorDistance + pLen + 1

      scalarBuffer.removeAll(keepingCapacity: true)
      var hasMore = false
      for scalar in lowercasedTitle.unicodeScalars {
        let v = scalar.value
        if !HistoryQueryEngine.isSimpleNonCombiningScalar(v) {
          return nil
        }
        if scalarBuffer.count < maxInspect {
          scalarBuffer.append(v)
        } else {
          hasMore = true
          break
        }
      }

      let textLength = scalarBuffer.count
      if !hasMore && textLength == pLen && scalarBuffer == pattern.patternScalars {
        return (true, 0.0)
      }

      var threshold = HistoryQueryEngine.fuzzyThreshold
      let exactMaxStart = min(Self.maxZeroErrorDistance, textLength - pLen)
      if exactMaxStart >= 0 {
        let firstScalar = pattern.patternScalars[0]
        var pos = 0
        while pos <= exactMaxStart {
          if scalarBuffer[pos] == firstScalar {
            var j = 1
            while j < pLen && scalarBuffer[pos + j] == pattern.patternScalars[j] {
              j += 1
            }
            if j == pLen {
              if pos == 0 {
                return (true, 0.0)
              }
              let exactScore = Double(pos) / Double(HistoryQueryEngine.fuzzyDistance)
              if exactScore < threshold {
                threshold = exactScore
              }
              break
            }
          }
          pos += 1
        }
      }

      ensureBitBuffers(for: pLen)

      let pMask = pattern.mask
      var score = 1.0
      var binMax = pLen + textLength
      let useLinear = pattern.uniqueScalars.count <= 8
      let uScalars = pattern.uniqueScalars
      let uMasks = pattern.uniqueScalarMasks
      let uCount = uScalars.count
      let sAlpha = pattern.scalarAlphabet

      scalarBuffer.withUnsafeBufferPointer { sPtr in
        for i in 0..<pLen {
          var binMin = 0
          var binMid = binMax
          while binMin < binMid {
            if HistoryQueryEngine.fuseCalculateScore(pLen, e: i, loc: binMid) <= threshold {
              binMin = binMid
            } else {
              binMax = binMid
            }
            binMid = ((binMax - binMin) / 2) + binMin
          }

          binMax = binMid
          let finish = min(binMid, textLength) + pLen

          bitArr.withUnsafeMutableBufferPointer { bPtr in
            lastBitArr.withUnsafeMutableBufferPointer { lPtr in
              for idx in 0...finish {
                bPtr[idx] = 0
              }
              bPtr[finish + 1] = (1 << i) - 1

              var j = finish
              while j >= 1 {
                let currentLocation = j - 1
                var charMatch = 0
                if currentLocation < textLength {
                  let sv = sPtr[currentLocation]
                  if useLinear {
                    var u = 0
                    while u < uCount {
                      if uScalars[u] == sv {
                        charMatch = uMasks[u]
                        break
                      }
                      u += 1
                    }
                  } else {
                    charMatch = sAlpha[sv] ?? 0
                  }
                }

                var val = ((bPtr[j + 1] << 1) | 1) & charMatch
                if i > 0 {
                  val |= (((lPtr[j + 1] | lPtr[j]) << 1) | 1) | lPtr[j + 1]
                }
                bPtr[j] = val

                if (val & pMask) != 0 {
                  score = HistoryQueryEngine.fuseCalculateScore(pLen, e: i, loc: currentLocation)
                  if score <= threshold {
                    threshold = score
                    if currentLocation == 0 {
                      break
                    }
                  }
                }
                j -= 1
              }
            }
          }

          if HistoryQueryEngine.fuseCalculateScore(pLen, e: i + 1, loc: 0) > threshold {
            break
          }
          swap(&bitArr, &lastBitArr)
        }
      }

      return score == 1.0 ? (false, 1.0) : (true, score)
    }

    private func scoreUnicode(pattern: FastFusePattern, lowercasedTitle: String) -> Double? {
      let pLen = pattern.len
      let maxInspect = Self.maxZeroErrorDistance + pLen + 1

      charBuffer.removeAll(keepingCapacity: true)
      var hasMore = false
      for c in lowercasedTitle {
        if charBuffer.count < maxInspect {
          charBuffer.append(c)
        } else {
          hasMore = true
          break
        }
      }

      let textLength = charBuffer.count
      if !hasMore && textLength == pLen && charBuffer == pattern.patternChars {
        return 0.0
      }

      var threshold = HistoryQueryEngine.fuzzyThreshold
      let exactMaxStart = min(Self.maxZeroErrorDistance, textLength - pLen)
      if exactMaxStart >= 0 {
        let firstChar = pattern.patternChars[0]
        var pos = 0
        while pos <= exactMaxStart {
          if charBuffer[pos] == firstChar {
            var j = 1
            while j < pLen && charBuffer[pos + j] == pattern.patternChars[j] {
              j += 1
            }
            if j == pLen {
              if pos == 0 {
                return 0.0
              }
              let exactScore = Double(pos) / Double(HistoryQueryEngine.fuzzyDistance)
              if exactScore < threshold {
                threshold = exactScore
              }
              break
            }
          }
          pos += 1
        }
      }

      ensureBitBuffers(for: pLen)

      let pMask = pattern.mask
      var score = 1.0
      var binMax = pLen + textLength
      let alpha = pattern.charAlphabet

      for i in 0..<pLen {
        var binMin = 0
        var binMid = binMax
        while binMin < binMid {
          if HistoryQueryEngine.fuseCalculateScore(pLen, e: i, loc: binMid) <= threshold {
            binMin = binMid
          } else {
            binMax = binMid
          }
          binMid = ((binMax - binMin) / 2) + binMin
        }

        binMax = binMid
        let finish = min(binMid, textLength) + pLen
        for idx in 0...finish {
          bitArr[idx] = 0
        }
        bitArr[finish + 1] = (1 << i) - 1

        var j = finish
        while j >= 1 {
          let currentLocation = j - 1
          let charMatch: Int = currentLocation < textLength ? (alpha[charBuffer[currentLocation]] ?? 0) : 0

          var val = ((bitArr[j + 1] << 1) | 1) & charMatch
          if i > 0 {
            val |= (((lastBitArr[j + 1] | lastBitArr[j]) << 1) | 1) | lastBitArr[j + 1]
          }
          bitArr[j] = val

          if (val & pMask) != 0 {
            score = HistoryQueryEngine.fuseCalculateScore(pLen, e: i, loc: currentLocation)
            if score <= threshold {
              threshold = score
              if currentLocation == 0 {
                break
              }
            }
          }
          j -= 1
        }

        if HistoryQueryEngine.fuseCalculateScore(pLen, e: i + 1, loc: 0) > threshold {
          break
        }
        swap(&bitArr, &lastBitArr)
      }

      return score == 1.0 ? nil : score
    }

    private func ensureBitBuffers(for patternLength: Int) {
      let needed = Self.maxZeroErrorDistance + patternLength * 2 + 4
      if bitArr.count < needed {
        bitArr = [Int](repeating: 0, count: needed)
        lastBitArr = [Int](repeating: 0, count: needed)
      }
    }
  }

  private static func truncateForFuzzy(_ title: String) -> String {
    guard title.count > fuzzySearchLimit else { return title }
    let stopIndex = title.index(title.startIndex, offsetBy: fuzzySearchLimit)
    return "\(title[...stopIndex])"
  }

  private static func convertFuseRanges(
    _ ranges: [CountableClosedRange<Int>],
    in text: String
  ) -> [NSRange] {
    let startIndex = text.startIndex
    return ranges.compactMap { closedRange in
      guard let lower = text.index(startIndex, offsetBy: closedRange.lowerBound, limitedBy: text.endIndex),
            let upper = text.index(startIndex, offsetBy: closedRange.upperBound + 1, limitedBy: text.endIndex),
            lower <= upper else {
        return nil
      }
      return NSRange(lower..<upper, in: text)
    }
  }

  private static func utf8Contains(_ haystack: String, needle: [UInt8]) -> Bool {
    let needleCount = needle.count
    if needleCount == 0 { return true }

    if let result = haystack.utf8.withContiguousStorageIfAvailable({ h -> Bool in
      let limit = h.count - needleCount
      if limit < 0 { return false }
      let first = needle[0]
      return needle.withUnsafeBufferPointer { p in
        var i = 0
        while i <= limit {
          if h[i] == first {
            var j = 1
            while j < needleCount && h[i + j] == p[j] {
              j += 1
            }
            if j == needleCount {
              return true
            }
          }
          i += 1
        }
        return false
      }
    }) {
      return result
    }

    let hBytes = Array(haystack.utf8)
    let limit = hBytes.count - needleCount
    if limit < 0 { return false }
    let first = needle[0]
    for i in 0...limit where hBytes[i] == first {
      var j = 1
      while j < needleCount && hBytes[i + j] == needle[j] {
        j += 1
      }
      if j == needleCount {
        return true
      }
    }
    return false
  }
}
