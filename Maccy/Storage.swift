import AppKit.NSPasteboard
import Foundation
import SQLite3
import SwiftData
import UniformTypeIdentifiers

nonisolated struct HistoryItemKindFlags: OptionSet, Sendable, Equatable {
  let rawValue: UInt16

  static let hasImage           = HistoryItemKindFlags(rawValue: 1 << 0)
  static let hasText            = HistoryItemKindFlags(rawValue: 1 << 1)
  static let isLink             = HistoryItemKindFlags(rawValue: 1 << 2)
  static let hasFile            = HistoryItemKindFlags(rawValue: 1 << 3)
  static let hasVideoFile       = HistoryItemKindFlags(rawValue: 1 << 4)
  static let hasAudioFile       = HistoryItemKindFlags(rawValue: 1 << 5)
  static let hasDocumentFile    = HistoryItemKindFlags(rawValue: 1 << 6)
  static let hasArchiveFile     = HistoryItemKindFlags(rawValue: 1 << 7)
  static let hasApplicationFile = HistoryItemKindFlags(rawValue: 1 << 8)
  static let universalClipboard = HistoryItemKindFlags(rawValue: 1 << 9)
  static let hasCustomTitle     = HistoryItemKindFlags(rawValue: 1 << 10)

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

  static func fileFlags(for urls: [URL]) -> HistoryItemKindFlags {
    guard !urls.isEmpty else { return [] }
    var flags: HistoryItemKindFlags = [.hasFile]

    for url in urls {
      let ext = url.pathExtension.lowercased()
      let resolvedType = (!ext.isEmpty ? UTType(filenameExtension: ext) : nil)
        ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
      guard let resolvedType else { continue }

      if !flags.contains(.hasVideoFile),
         videoTypes.contains(where: { resolvedType.conforms(to: $0) }) {
        flags.insert(.hasVideoFile)
      }
      if !flags.contains(.hasAudioFile),
         audioTypes.contains(where: { resolvedType.conforms(to: $0) }) {
        flags.insert(.hasAudioFile)
      }
      if !flags.contains(.hasDocumentFile),
         !resolvedType.conforms(to: .image),
         documentTypes.contains(where: { resolvedType.conforms(to: $0) }) {
        flags.insert(.hasDocumentFile)
      }
      if !flags.contains(.hasArchiveFile),
         ext == "rar" || archiveTypes.contains(where: { resolvedType.conforms(to: $0) }) {
        flags.insert(.hasArchiveFile)
      }
      if !flags.contains(.hasApplicationFile),
         applicationTypes.contains(where: { resolvedType.conforms(to: $0) }) {
        flags.insert(.hasApplicationFile)
      }
    }

    return flags
  }
}

nonisolated struct HistoryIndexEntry: Sendable, Equatable, Identifiable {
  let id: UUID
  var title: String
  var lowercasedTitle: String
  var firstCopiedAt: Date
  var lastCopiedAt: Date
  var numberOfCopies: Int
  var application: String?
  var isPinned: Bool
  var pin: String?
  var flags: HistoryItemKindFlags

  init(
    id: UUID,
    title: String,
    firstCopiedAt: Date,
    lastCopiedAt: Date,
    numberOfCopies: Int,
    application: String?,
    isPinned: Bool,
    pin: String?,
    flags: HistoryItemKindFlags
  ) {
    self.id = id
    self.title = title
    self.lowercasedTitle = title.lowercased()
    self.firstCopiedAt = firstCopiedAt
    self.lastCopiedAt = lastCopiedAt
    self.numberOfCopies = numberOfCopies
    self.application = application
    self.isPinned = isPinned
    self.pin = pin
    self.flags = flags
  }

  var isPinnedItem: Bool {
    isPinned || pin != nil
  }

  var sourceAppID: String? {
    flags.contains(.universalClipboard) ? HistorySourceApp.universalClipboardID : application
  }

  mutating func updateTitle(_ newTitle: String) {
    title = newTitle
    lowercasedTitle = newTitle.lowercased()
  }

  @MainActor
  static func make(from item: HistoryItem) -> HistoryIndexEntry {
    let id = item.ensureStableID()
    let hasImage = item.hasImageContent
    let hasText = item.hasTextContent
    let urls = item.fileURLs
    var flags = HistoryItemKindFlags.fileFlags(for: urls)
    if hasImage {
      flags.insert(.hasImage)
    }
    if hasText {
      flags.insert(.hasText)
    }
    if !hasImage && urls.isEmpty && item.isLink {
      flags.insert(.isLink)
    }
    if item.universalClipboard {
      flags.insert(.universalClipboard)
    }
    if item.customTitle != nil {
      flags.insert(.hasCustomTitle)
    }

    let normalizedPin: String? = if let pin = item.pin, !pin.isEmpty { pin } else { nil }
    return HistoryIndexEntry(
      id: id,
      title: item.displayTitle(),
      firstCopiedAt: item.firstCopiedAt,
      lastCopiedAt: item.lastCopiedAt,
      numberOfCopies: item.numberOfCopies,
      application: item.application,
      isPinned: item.isPinnedItem,
      pin: normalizedPin,
      flags: flags
    )
  }
}

nonisolated enum HistoryIndexLoader {
  struct LoadResult: Sendable {
    let entries: [HistoryIndexEntry]
    let needsNormalization: Bool
  }

  private struct ContentSummary {
    var hasImageType = false
    var hasTextType = false
    var hasUniversalClipboard = false
    var hasUniversalClipboardTextPayload = false
    var fileURLs: [URL] = []
  }

  private static let imageTypeRawValues: Set<String> = Set(StorageType.images.types.map(\.rawValue))
  private static let textTypeRawValues: Set<String> = Set(StorageType.text.types.map(\.rawValue))
  private static let universalClipboardRawValue = NSPasteboard.PasteboardType.universalClipboard.rawValue
  private static let fileURLRawValue = NSPasteboard.PasteboardType.fileURL.rawValue
  private static let stringRawValue = NSPasteboard.PasteboardType.string.rawValue
  private static let universalClipboardTextPayloadRawValues: Set<String> = Set([
    NSPasteboard.PasteboardType.html,
    .tiff,
    .png,
    .jpeg,
    .rtf,
    .string,
    .heic
  ].map(\.rawValue))
  private static let displayTitleTrimChars = CharacterSet.whitespacesAndNewlines.union(
    CharacterSet(charactersIn: "·⏎⇥")
  )

  /// Reads a lightweight index of all history items directly from SQLite in read-only mode
  /// without touching image/RTF/HTML binary BLOBs. Returns nil if SQLite cannot be read so
  /// the caller can fall back to SwiftData.
  static func loadIndex(sqliteURL: URL) -> LoadResult? {
    var db: OpaquePointer?
    guard sqlite3_open_v2(sqliteURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
          let db else {
      if let db { sqlite3_close(db) }
      return nil
    }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 2000)

    // 1. Check whether any rows still need one-time normalization (missing stableID or legacy pin flags).
    let needsNormSQL = """
      SELECT 1 FROM ZHISTORYITEM
      WHERE ZSTABLEID IS NULL
         OR ZPIN = ''
         OR (ZPIN IS NOT NULL AND (ZISPINNED IS NULL OR ZISPINNED = 0))
      LIMIT 1
      """
    var normStmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, needsNormSQL, -1, &normStmt, nil) == SQLITE_OK else {
      return nil
    }
    let needsNormalization = sqlite3_step(normStmt) == SQLITE_ROW
    sqlite3_finalize(normStmt)
    if needsNormalization {
      return LoadResult(entries: [], needsNormalization: true)
    }

    // 2. Read lightweight content metadata without reading binary BLOBs (except tiny file URLs).
    let contentsSQL = """
      SELECT ZITEM, ZTYPE,
             CASE WHEN ZVALUE IS NOT NULL THEN 1 ELSE 0 END,
             CASE WHEN ZTYPE = 'public.file-url' THEN ZVALUE ELSE NULL END
      FROM ZHISTORYITEMCONTENT
      WHERE ZITEM IS NOT NULL
      """
    var contentStmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, contentsSQL, -1, &contentStmt, nil) == SQLITE_OK else {
      return nil
    }
    defer { sqlite3_finalize(contentStmt) }

    var summaries: [Int64: ContentSummary] = [:]
    summaries.reserveCapacity(512)

    while sqlite3_step(contentStmt) == SQLITE_ROW {
      let itemPK = sqlite3_column_int64(contentStmt, 0)
      guard let typePtr = sqlite3_column_text(contentStmt, 1) else { continue }
      let type = String(cString: typePtr)
      let hasValue = sqlite3_column_int(contentStmt, 2) != 0
      guard hasValue else { continue }

      var summary = summaries[itemPK] ?? ContentSummary()
      if imageTypeRawValues.contains(type) {
        summary.hasImageType = true
      }
      if textTypeRawValues.contains(type) {
        summary.hasTextType = true
      }
      if type == universalClipboardRawValue {
        summary.hasUniversalClipboard = true
      }
      if universalClipboardTextPayloadRawValues.contains(type) {
        summary.hasUniversalClipboardTextPayload = true
      }
      if type == fileURLRawValue,
         let blob = sqlite3_column_blob(contentStmt, 3) {
        let byteCount = Int(sqlite3_column_bytes(contentStmt, 3))
        if byteCount > 0 {
          let data = Data(bytes: blob, count: byteCount)
          if let url = URL(dataRepresentation: data, relativeTo: nil, isAbsolute: true) {
            summary.fileURLs.append(url)
          }
        }
      }
      summaries[itemPK] = summary
    }

    // 3. For the rare items with customTitle, check plain-text content (<= 4KB) so aliased links
    //    are still accurately categorized under Link.
    var customTitleTextByPK: [Int64: String] = [:]
    let customLinkSQL = """
      SELECT c.ZITEM, c.ZVALUE
      FROM ZHISTORYITEMCONTENT c
      JOIN ZHISTORYITEM i ON i.Z_PK = c.ZITEM
      WHERE i.ZCUSTOMTITLE IS NOT NULL
        AND c.ZTYPE = '\(stringRawValue)'
        AND c.ZVALUE IS NOT NULL
        AND length(c.ZVALUE) <= 4096
      """
    var customStmt: OpaquePointer?
    if sqlite3_prepare_v2(db, customLinkSQL, -1, &customStmt, nil) == SQLITE_OK {
      while sqlite3_step(customStmt) == SQLITE_ROW {
        let itemPK = sqlite3_column_int64(customStmt, 0)
        if customTitleTextByPK[itemPK] == nil,
           let blob = sqlite3_column_blob(customStmt, 1) {
          let byteCount = Int(sqlite3_column_bytes(customStmt, 1))
          if byteCount > 0 {
            let data = Data(bytes: blob, count: byteCount)
            if let text = String(data: data, encoding: .utf8) {
              customTitleTextByPK[itemPK] = text
            }
          }
        }
      }
      sqlite3_finalize(customStmt)
    }

    // 4. Read scalar columns of all ZHISTORYITEM rows.
    let itemsSQL = """
      SELECT Z_PK, ZSTABLEID, ZAPPLICATION, ZFIRSTCOPIEDAT, ZLASTCOPIEDAT,
             ZNUMBEROFCOPIES, ZISPINNED, ZPIN, ZTITLE, ZCUSTOMTITLE
      FROM ZHISTORYITEM
      """
    var itemStmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, itemsSQL, -1, &itemStmt, nil) == SQLITE_OK else {
      return nil
    }
    defer { sqlite3_finalize(itemStmt) }

    var entries: [HistoryIndexEntry] = []
    entries.reserveCapacity(summaries.count)

    while sqlite3_step(itemStmt) == SQLITE_ROW {
      let itemPK = sqlite3_column_int64(itemStmt, 0)
      guard let uuid = readUUID(statement: itemStmt, column: 1) else {
        return LoadResult(entries: [], needsNormalization: true)
      }

      let application = readString(statement: itemStmt, column: 2)
      let firstCopiedAt = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(itemStmt, 3))
      let lastCopiedAt = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(itemStmt, 4))
      let numberOfCopies = Int(sqlite3_column_int64(itemStmt, 5))
      let isPinnedColumn = sqlite3_column_int64(itemStmt, 6) != 0
      let rawPin = readString(statement: itemStmt, column: 7)
      let normalizedPin: String? = if let rawPin, !rawPin.isEmpty { rawPin } else { nil }
      let isPinned = isPinnedColumn || normalizedPin != nil
      let rawTitle = readString(statement: itemStmt, column: 8) ?? ""
      let customTitle = readString(statement: itemStmt, column: 9)

      let summary = summaries[itemPK] ?? ContentSummary()
      let universalClipboardText = summary.hasUniversalClipboard && summary.hasUniversalClipboardTextPayload
      let effectiveFileURLs = universalClipboardText ? [] : summary.fileURLs
      let universalClipboardImage = summary.hasUniversalClipboard
        && effectiveFileURLs.first?.pathExtension == "jpeg"
      let hasImage = summary.hasImageType || universalClipboardImage
      let hasFile = !effectiveFileURLs.isEmpty
      let hasText = summary.hasTextType

      var flags = HistoryItemKindFlags.fileFlags(for: effectiveFileURLs)
      if hasImage {
        flags.insert(.hasImage)
      }
      if hasText {
        flags.insert(.hasText)
      }
      if summary.hasUniversalClipboard {
        flags.insert(.universalClipboard)
      }
      if customTitle != nil {
        flags.insert(.hasCustomTitle)
      }

      let displayTitle = (customTitle ?? rawTitle).sanitizedForDisplayTitle()

      if !hasImage && !hasFile && hasText {
        let isLink: Bool
        if let underlyingText = customTitleTextByPK[itemPK] {
          isLink = HistoryItem.isLinkString(underlyingText)
        } else if customTitle == nil {
          isLink = isLinkFromDisplayTitle(rawTitle)
        } else {
          isLink = false
        }
        if isLink {
          flags.insert(.isLink)
        }
      }

      entries.append(
        HistoryIndexEntry(
          id: uuid,
          title: displayTitle,
          firstCopiedAt: firstCopiedAt,
          lastCopiedAt: lastCopiedAt,
          numberOfCopies: numberOfCopies,
          application: application,
          isPinned: isPinned,
          pin: normalizedPin,
          flags: flags
        )
      )
    }

    return LoadResult(entries: entries, needsNormalization: false)
  }

  private static let imageTypeSQLList: String = StorageType.images.types
    .map { "'\($0.rawValue)'" }
    .joined(separator: ", ")

  /// Reads raw image BLOB bytes for a single item directly from SQLite in read-only mode
  /// without faulting `HistoryItemContent` objects into SwiftData's `ModelContext`.
  static func loadImageData(sqliteURL: URL, itemID: UUID) -> Data? {
    var db: OpaquePointer?
    guard sqlite3_open_v2(sqliteURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
          let db else {
      if let db { sqlite3_close(db) }
      return nil
    }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 1000)

    let sql = """
      SELECT c.ZVALUE
      FROM ZHISTORYITEMCONTENT c
      JOIN ZHISTORYITEM i ON i.Z_PK = c.ZITEM
      WHERE i.ZSTABLEID = ?
        AND c.ZTYPE IN (\(imageTypeSQLList))
        AND c.ZVALUE IS NOT NULL
      LIMIT 1
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
      return nil
    }
    defer { sqlite3_finalize(stmt) }

    withUnsafeBytes(of: itemID.uuid) { rawBuffer in
      _ = sqlite3_bind_blob(
        stmt,
        1,
        rawBuffer.baseAddress,
        16,
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      )
    }

    guard sqlite3_step(stmt) == SQLITE_ROW,
          let blob = sqlite3_column_blob(stmt, 0) else {
      return nil
    }
    let byteCount = Int(sqlite3_column_bytes(stmt, 0))
    guard byteCount > 0 else { return nil }
    return Data(bytes: blob, count: byteCount)
  }

  /// Reads image BLOB byte length via SQLite's record header without loading any BLOB bytes.
  static func loadImageByteCount(sqliteURL: URL, itemID: UUID) -> Int64? {
    var db: OpaquePointer?
    guard sqlite3_open_v2(sqliteURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
          let db else {
      if let db { sqlite3_close(db) }
      return nil
    }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 1000)

    let sql = """
      SELECT length(c.ZVALUE)
      FROM ZHISTORYITEMCONTENT c
      JOIN ZHISTORYITEM i ON i.Z_PK = c.ZITEM
      WHERE i.ZSTABLEID = ?
        AND c.ZTYPE IN (\(imageTypeSQLList))
        AND c.ZVALUE IS NOT NULL
      LIMIT 1
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
      return nil
    }
    defer { sqlite3_finalize(stmt) }

    withUnsafeBytes(of: itemID.uuid) { rawBuffer in
      _ = sqlite3_bind_blob(
        stmt,
        1,
        rawBuffer.baseAddress,
        16,
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      )
    }

    guard sqlite3_step(stmt) == SQLITE_ROW,
          sqlite3_column_type(stmt, 0) != SQLITE_NULL else {
      return nil
    }
    return sqlite3_column_int64(stmt, 0)
  }

  /// Finds candidate item UUIDs whose image content matches the given type and byte length,
  /// using SQLite's record-header `length(ZVALUE)` without reading any image BLOB bytes.
  static func findImageCandidateIDs(
    sqliteURL: URL,
    imageType: String,
    byteCount: Int
  ) -> [UUID]? {
    var db: OpaquePointer?
    guard sqlite3_open_v2(sqliteURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
          let db else {
      if let db { sqlite3_close(db) }
      return nil
    }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 1000)

    let sql = """
      SELECT DISTINCT i.ZSTABLEID
      FROM ZHISTORYITEMCONTENT c
      JOIN ZHISTORYITEM i ON i.Z_PK = c.ZITEM
      WHERE c.ZTYPE = ? AND length(c.ZVALUE) = ? AND i.ZSTABLEID IS NOT NULL
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
      return nil
    }
    defer { sqlite3_finalize(stmt) }

    sqlite3_bind_text(stmt, 1, imageType, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    sqlite3_bind_int64(stmt, 2, Int64(byteCount))

    var ids: [UUID] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      if let uuid = readUUID(statement: stmt, column: 0) {
        ids.append(uuid)
      }
    }
    return ids
  }

  private static func isLinkFromDisplayTitle(_ rawTitle: String) -> Bool {
    let trimmed = rawTitle.trimmingCharacters(in: displayTitleTrimChars)
    guard !trimmed.isEmpty,
          !trimmed.contains("⏎"),
          !trimmed.contains("⇥") else {
      return false
    }
    return HistoryItem.isLinkString(trimmed)
  }

  private static func readString(statement: OpaquePointer?, column: Int32) -> String? {
    guard sqlite3_column_type(statement, column) != SQLITE_NULL,
          let cString = sqlite3_column_text(statement, column) else {
      return nil
    }
    return String(cString: cString)
  }

  private static func readUUID(statement: OpaquePointer?, column: Int32) -> UUID? {
    guard sqlite3_column_type(statement, column) == SQLITE_BLOB,
          sqlite3_column_bytes(statement, column) == 16,
          let blob = sqlite3_column_blob(statement, column) else {
      return nil
    }
    let bytes = blob.assumingMemoryBound(to: UInt8.self)
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3],
      bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11],
      bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }
}

@MainActor
class Storage {
  static let shared = Storage()

  var container: ModelContainer
  private(set) var context: ModelContext
  let url = URL.applicationSupportDirectory.appending(path: "Maccy/Storage.sqlite")

  var size: String {
    let urls = [
      url,
      URL(fileURLWithPath: url.path + "-wal"),
      URL(fileURLWithPath: url.path + "-shm")
    ]
    let totalSize = urls.reduce(Int64(0)) { partial, fileURL in
      let bytes = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
      return partial + bytes
    }
    guard totalSize > 1 else {
      return ByteCountFormatter().string(fromByteCount: 0)
    }

    return ByteCountFormatter().string(fromByteCount: totalSize)
  }

  init() {
    let config = ModelConfiguration(url: url)

    do {
      container = try ModelContainer(for: HistoryItem.self, configurations: config)
      context = ModelContext(container)
      context.autosaveEnabled = true
    } catch let error {
      fatalError("Cannot load database: \(error.localizedDescription).")
    }
  }

  /// Replaces the active ModelContext with a fresh one when there are no unsaved changes,
  /// allowing SwiftData/Core Data to release all previously registered HistoryItem and
  /// HistoryItemContent objects and their cached binary data.
  @discardableResult
  func resetContextIfClean() -> Bool {
    guard !context.hasChanges else {
      return false
    }
    let fresh = ModelContext(container)
    fresh.autosaveEnabled = true
    context = fresh
    return true
  }
}
