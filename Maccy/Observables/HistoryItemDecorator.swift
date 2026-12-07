import AppKit
import Defaults
import Foundation
import ImageIO
import Observation
import os
import Sauce

@Observable
class HistoryItemDecorator: Identifiable, Hashable, HasVisibility {
  private static let previewMaxParagraphSize = 10_000

  static func == (lhs: HistoryItemDecorator, rhs: HistoryItemDecorator) -> Bool {
    return lhs.id == rhs.id
  }

  /// Preview popover is 276 pt wide and at most ~383 pt tall; capping preview decode to the
  /// popover's Retina pixel capacity avoids 12-20 MB full-screen bitmaps while keeping preview crisp.
  static var previewImageSize: NSSize {
    let scale = max(NSScreen.main?.backingScaleFactor ?? 2, 2)
    let maxPoints = max(Popup.previewWidth, Popup.maxHeight * Popup.previewHeightRatio)
    let maxPixels = ceil(maxPoints * scale)
    return NSSize(width: maxPixels, height: maxPixels)
  }

  static var thumbnailImageSize: NSSize {
    let dim = CGFloat(thumbnailPixelDimension)
    return NSSize(width: dim, height: dim)
  }

  /// Target square pixel edge for the 40x40 pt list thumbnail (80 px @2x, 120 px @3x).
  static var thumbnailPixelDimension: Int {
    let scale = max(NSScreen.main?.backingScaleFactor ?? 2, 2)
    return min(160, Int(ceil(Popup.thumbnailSize * scale)))
  }

  let id: UUID

  private(set) var title: String = ""
  var attributedTitle: AttributedString?

  var isVisible: Bool = true
  var isSelected: Bool = false
  var shortcuts: [KeyShortcut] = []
  private(set) var isPinned: Bool = false

  private(set) var firstCopiedAt: Date
  private(set) var lastCopiedAt: Date
  private(set) var numberOfCopies: Int

  @ObservationIgnored
  private(set) var pinKey: String?
  @ObservationIgnored
  private(set) var kindFlags: HistoryItemKindFlags
  @ObservationIgnored
  private(set) var applicationBundleID: String?
  @ObservationIgnored
  private var _storedItem: HistoryItem?

  var storedItem: HistoryItem? { _storedItem }
  var hasLoadedStoredItem: Bool { _storedItem != nil }

  var application: String? {
    ApplicationImageCache.shared.applicationName(
      universalClipboard: kindFlags.contains(.universalClipboard),
      application: applicationBundleID
    )
  }

  var sourceAppID: String? {
    kindFlags.contains(.universalClipboard) ? HistorySourceApp.universalClipboardID : applicationBundleID
  }

  var hasImage: Bool { kindFlags.contains(.hasImage) }
  var hasFileURLs: Bool { kindFlags.contains(.hasFile) }
  var hasPlainText: Bool { kindFlags.contains(.hasPlainText) }
  var hasRichText: Bool { kindFlags.contains(.hasRichText) }

  var canMultiSelect: Bool {
    guard !hasImage, !hasFileURLs, kindFlags.contains(.hasText) else {
      return false
    }
    if !title.isEmpty {
      return true
    }
    return !previewText.string.isEmpty
  }

  var multiSelectPlainText: String? {
    _storedItem?.multiSelectPlainText
  }

  nonisolated private final class CancelFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)
    var isCancelled: Bool { state.withLock { $0 } }
    func cancel() { state.withLock { $0 = true } }
  }

  nonisolated private static let imageDecodeQueue = DispatchQueue(
    label: "org.p0deje.Maccy.imageDecode",
    qos: .utility
  )

  nonisolated private static let pooledImageReader = HistoryIndexLoader.PooledImageReader(
    queue: imageDecodeQueue
  )

  static func closeIdleImageReader() {
    pooledImageReader.closeAsync()
  }

  @ObservationIgnored
  var previewImageGenerationTask: Task<Void, Never>?
  @ObservationIgnored
  private var thumbnailCancelFlag: CancelFlag?
  var previewImage: NSImage?
  var thumbnailImage: NSImage?
  var applicationImage: ApplicationImage

  @ObservationIgnored
  private var isPreviewTextLoaded = false
  private var storedPreviewText = SizedString("")

  var previewText: SizedString {
    if !isPreviewTextLoaded {
      isPreviewTextLoaded = true
      loadPreviewText()
    }
    return storedPreviewText
  }

  @ObservationIgnored
  private var cachedImageSizeString: String?
  @ObservationIgnored
  private var didResolveImageSizeString = false

  var imageSize: String? {
    guard hasImage else { return nil }
    if !didResolveImageSizeString {
      didResolveImageSizeString = true
      let byteCount: Int64?
      if let sqlCount = HistoryIndexLoader.loadImageByteCount(sqliteURL: Storage.shared.url, itemID: id) {
        byteCount = sqlCount
      } else {
        byteCount = _storedItem?.imageData.map { Int64($0.count) }
      }
      cachedImageSizeString = byteCount.map {
        ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)
      }
    }
    return cachedImageSizeString
  }

  @ObservationIgnored
  private var cachedImagePixelSize: NSSize?
  @ObservationIgnored
  private var didResolveImagePixelSize = false

  var imagePixelSize: NSSize? {
    guard hasImage else { return nil }
    if !didResolveImagePixelSize {
      didResolveImagePixelSize = true
      if let sqlSize = HistoryIndexLoader.loadImagePixelSize(sqliteURL: Storage.shared.url, itemID: id) {
        cachedImagePixelSize = sqlSize
      } else if let data = _storedItem?.imageData {
        cachedImagePixelSize = Self.readPixelSize(from: data)
      }
    }
    return cachedImagePixelSize
  }

  // 10k characters seems to be more than enough on large displays
  var text: String { previewText.string.shortened(to: 10_000) }

  /// Full, untruncated OCR text for image items.
  var extractedText: String? {
    guard hasImage else { return nil }
    if let item = _storedItem {
      let raw = item.title
      return raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
    }
    guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    let raw = HistoryIndexLoader.loadRawTitle(sqliteURL: Storage.shared.url, itemID: id) ?? title
    return raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
  }

  var isUnpinned: Bool { !isPinned }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }

  // Describe the complete item independently of its potentially truncated visual content.
  var accessibilityLabel: String {
    var parts: [String] = []
    if hasImage {
      if let size = cachedImagePixelSize {
        parts.append(
          String(
            format: NSLocalizedString("history_item_image_accessibility_label_no_app", comment: ""),
            Int(size.width),
            Int(size.height)
          )
        )
      } else {
        parts.append(NSLocalizedString("history_item_image_accessibility_generic", comment: ""))
      }
    } else {
      parts.append(title)
    }
    if let application = application {
      parts.append(application)
    }
    if isPinned {
      parts.append(NSLocalizedString("history_item_pinned_accessibility_value", comment: ""))
    }
    return parts.joined(separator: ", ")
  }

  /// Lightweight index-backed initializer used during scrolling and page materialization
  /// without faulting any SwiftData `HistoryItem` into `ModelContext`.
  init(indexEntry: HistoryIndexEntry, shortcuts: [KeyShortcut] = []) {
    self.id = indexEntry.id
    self._storedItem = nil
    self.shortcuts = shortcuts
    self.kindFlags = indexEntry.flags
    self.title = indexEntry.title
    self.applicationBundleID = indexEntry.application
    self.firstCopiedAt = indexEntry.firstCopiedAt
    self.lastCopiedAt = indexEntry.lastCopiedAt
    self.numberOfCopies = Int(indexEntry.numberOfCopies)
    self.isPinned = indexEntry.isPinnedItem
    self.pinKey = nil
    self.applicationImage = ApplicationImageCache.shared.getImage(
      universalClipboard: indexEntry.flags.contains(.universalClipboard),
      application: indexEntry.application
    )
  }

  init(_ item: HistoryItem, indexEntry: HistoryIndexEntry? = nil, shortcuts: [KeyShortcut] = []) {
    let entry = indexEntry ?? HistoryIndexEntry.make(from: item)
    self.id = entry.id
    self._storedItem = item
    self.shortcuts = shortcuts
    self.kindFlags = entry.flags
    self.title = entry.title
    self.applicationBundleID = entry.application
    self.firstCopiedAt = entry.firstCopiedAt
    self.lastCopiedAt = entry.lastCopiedAt
    self.numberOfCopies = Int(entry.numberOfCopies)
    self.isPinned = item.isPinnedItem
    self.pinKey = item.pin.flatMap { $0.isEmpty ? nil : $0 }
    self.applicationImage = ApplicationImageCache.shared.getImage(
      universalClipboard: entry.flags.contains(.universalClipboard),
      application: entry.application
    )
  }

  deinit {
    thumbnailCancelFlag?.cancel()
    previewImageGenerationTask?.cancel()
  }

  @MainActor
  func attachStoredItem(_ item: HistoryItem) {
    _storedItem = item
    syncMetadataFromStoredItem(item)
  }

  @MainActor
  func detachStoredItem() {
    _storedItem = nil
  }

  @MainActor
  func syncMetadataFromStoredItem(_ item: HistoryItem) {
    firstCopiedAt = item.firstCopiedAt
    lastCopiedAt = item.lastCopiedAt
    numberOfCopies = item.numberOfCopies
    isPinned = item.isPinnedItem
    pinKey = item.pin.flatMap { $0.isEmpty ? nil : $0 }
    if applicationBundleID != item.application {
      applicationBundleID = item.application
      applicationImage = ApplicationImageCache.shared.getImage(
        universalClipboard: kindFlags.contains(.universalClipboard),
        application: applicationBundleID
      )
    }
  }

  @MainActor
  func syncPinState(isPinned: Bool, pinKey: String?) {
    let normalizedPin = pinKey.flatMap { $0.isEmpty ? nil : $0 }
    self.isPinned = isPinned
    self.pinKey = normalizedPin
    if isPinned {
      kindFlags.insert(.isPinned)
      if let normalizedPin {
        shortcuts = KeyShortcut.create(character: normalizedPin)
      } else {
        shortcuts = []
      }
    } else {
      kindFlags.remove(.isPinned)
    }
  }

  @MainActor
  func syncFromIndexEntry(_ entry: HistoryIndexEntry) {
    if title != entry.title {
      title = entry.title
    }
    kindFlags = entry.flags
    firstCopiedAt = entry.firstCopiedAt
    lastCopiedAt = entry.lastCopiedAt
    numberOfCopies = Int(entry.numberOfCopies)
    isPinned = entry.isPinnedItem
    if applicationBundleID != entry.application {
      applicationBundleID = entry.application
      applicationImage = ApplicationImageCache.shared.getImage(
        universalClipboard: entry.flags.contains(.universalClipboard),
        application: entry.application
      )
    }
  }

  func refreshDisplayTitle(showSpecialSymbols: Bool = Defaults[.showSpecialSymbols]) {
    guard let item = _storedItem else { return }
    let nextTitle = item.displayTitle(showSpecialSymbols: showSpecialSymbols)
    if title != nextTitle {
      title = nextTitle
    }
  }

  func updateKindFlags(_ flags: HistoryItemKindFlags) {
    kindFlags = flags
    isPinned = flags.contains(.isPinned)
  }

  func invalidateCachedContent() {
    isPreviewTextLoaded = false
    storedPreviewText = SizedString("")
    cachedImageSizeString = nil
    didResolveImageSizeString = false
    cachedImagePixelSize = nil
    didResolveImagePixelSize = false
  }

  @MainActor
  func cancelPendingThumbnailLoad() {
    guard thumbnailImage == nil else { return }
    thumbnailCancelFlag?.cancel()
    thumbnailCancelFlag = nil
  }

  @MainActor
  func releasePreviewResources(preservePreviewText: Bool = false) {
    previewImageGenerationTask?.cancel()
    previewImageGenerationTask = nil
    previewImage?.recache()
    previewImage = nil
    _storedItem?.clearDecodedImageCache()
    if !preservePreviewText && isPreviewTextLoaded {
      isPreviewTextLoaded = false
      storedPreviewText = SizedString("")
    }
  }

  @MainActor
  func ensureThumbnailImage() {
    guard hasImage else {
      return
    }
    guard thumbnailImage == nil else {
      return
    }
    guard thumbnailCancelFlag == nil else {
      return
    }

    let itemID = self.id
    let sqliteURL = Storage.shared.url
    let targetPixelDim = Self.thumbnailPixelDimension
    let pointSize = Popup.thumbnailSize
    let isUniversalClipboard = kindFlags.contains(.universalClipboard)
    let cancelFlag = CancelFlag()
    thumbnailCancelFlag = cancelFlag

    Self.imageDecodeQueue.async { [weak self] in
      guard !cancelFlag.isCancelled else { return }

      let decodedFromSQLite: (image: NSImage?, pixelSize: NSSize?)? = autoreleasepool {
        guard let sqlData = Self.pooledImageReader.loadImageData(sqliteURL: sqliteURL, itemID: itemID) else {
          return nil
        }
        guard !cancelFlag.isCancelled else { return nil }
        return Self.decodeThumbnail(
          from: sqlData,
          fileURL: nil,
          targetPixelSize: targetPixelDim,
          pointSize: pointSize
        )
      }

      guard !cancelFlag.isCancelled else { return }

      if let decoded = decodedFromSQLite, decoded.image != nil {
        DispatchQueue.main.async { [weak self] in
          MainActor.assumeIsolated {
            guard let self, self.thumbnailCancelFlag === cancelFlag, !cancelFlag.isCancelled else { return }
            if let pixelSize = decoded.pixelSize {
              self.cachedImagePixelSize = pixelSize
              self.didResolveImagePixelSize = true
            }
            self.thumbnailImage = decoded.image
            self.thumbnailCancelFlag = nil
          }
        }
        return
      }

      // Fallback for universal clipboard JPEG file URLs or newly inserted items not yet flushed to SQLite.
      DispatchQueue.main.async { [weak self] in
        MainActor.assumeIsolated {
          guard let self, self.thumbnailCancelFlag === cancelFlag, !cancelFlag.isCancelled else { return }
          let item = self._storedItem ?? History.shared.attachStoredItem(to: self)
          let fallbackData = item?.pasteboardImageData
          let fallbackURL = (fallbackData == nil && isUniversalClipboard)
            ? item?.universalClipboardImageURL
            : nil
          guard fallbackData != nil || fallbackURL != nil else {
            self.thumbnailCancelFlag = nil
            return
          }
          Self.imageDecodeQueue.async { [weak self] in
            guard !cancelFlag.isCancelled else { return }
            let decoded = autoreleasepool {
              Self.decodeThumbnail(
                from: fallbackData,
                fileURL: fallbackURL,
                targetPixelSize: targetPixelDim,
                pointSize: pointSize
              )
            }
            guard !cancelFlag.isCancelled else { return }
            DispatchQueue.main.async { [weak self] in
              MainActor.assumeIsolated {
                guard let self, self.thumbnailCancelFlag === cancelFlag, !cancelFlag.isCancelled else { return }
                if let pixelSize = decoded.pixelSize {
                  self.cachedImagePixelSize = pixelSize
                  self.didResolveImagePixelSize = true
                }
                self.thumbnailImage = decoded.image
                self.thumbnailCancelFlag = nil
              }
            }
          }
        }
      }
    }
  }

  @MainActor
  func ensurePreviewImage() {
    guard hasImage else {
      return
    }
    guard previewImage == nil else {
      return
    }
    guard previewImageGenerationTask == nil else {
      return
    }

    let itemID = self.id
    let sqliteURL = Storage.shared.url
    let targetSize = Self.previewImageSize
    let isUniversalClipboard = kindFlags.contains(.universalClipboard)

    previewImageGenerationTask = Task { @MainActor [weak self] in
      guard let self else { return }

      var decoded = await Self.decodePreviewFromSQLiteOnQueue(
        sqliteURL: sqliteURL,
        itemID: itemID,
        maxSize: targetSize
      )

      guard !Task.isCancelled else { return }

      if decoded.image == nil {
        let item = self._storedItem ?? History.shared.attachStoredItem(to: self)
        let fallbackData = item?.pasteboardImageData
        let fallbackURL = (fallbackData == nil && isUniversalClipboard)
          ? item?.universalClipboardImageURL
          : nil
        if fallbackData != nil || fallbackURL != nil {
          decoded = await Self.decodePreviewFallbackOnQueue(
            data: fallbackData,
            fileURL: fallbackURL,
            maxSize: targetSize
          )
        }
      }

      guard !Task.isCancelled else { return }
      if let pixelSize = decoded.pixelSize {
        self.cachedImagePixelSize = pixelSize
        self.didResolveImagePixelSize = true
      }
      self.previewImage = decoded.image
      self.previewImageGenerationTask = nil
    }
  }

  @MainActor
  func asyncGetPreviewImage() async -> NSImage? {
    if let image = previewImage {
      return image
    }
    ensurePreviewImage()
    await previewImageGenerationTask?.value
    return previewImage
  }

  @MainActor
  func cleanupImages() {
    thumbnailCancelFlag?.cancel()
    thumbnailCancelFlag = nil
    previewImageGenerationTask?.cancel()
    previewImageGenerationTask = nil
    thumbnailImage?.recache()
    previewImage?.recache()
    thumbnailImage = nil
    previewImage = nil
    _storedItem?.clearDecodedImageCache()
    invalidateCachedContent()
  }

  nonisolated private static func decodePreviewFromSQLiteOnQueue(
    sqliteURL: URL,
    itemID: UUID,
    maxSize: NSSize
  ) async -> (image: NSImage?, pixelSize: NSSize?) {
    let cancelled = OSAllocatedUnfairLock(initialState: false)
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        Self.imageDecodeQueue.async {
          guard !cancelled.withLock({ $0 }) else {
            continuation.resume(returning: (nil, nil))
            return
          }
          let result: (image: NSImage?, pixelSize: NSSize?) = autoreleasepool {
            guard let sqlData = Self.pooledImageReader.loadImageData(sqliteURL: sqliteURL, itemID: itemID) else {
              return (nil, nil)
            }
            guard !cancelled.withLock({ $0 }) else {
              return (nil, nil)
            }
            return Self.decodePreviewImage(from: sqlData, fileURL: nil, maxSize: maxSize)
          }
          continuation.resume(returning: result)
        }
      }
    } onCancel: {
      cancelled.withLock { $0 = true }
    }
  }

  nonisolated private static func decodePreviewFallbackOnQueue(
    data: Data?,
    fileURL: URL?,
    maxSize: NSSize
  ) async -> (image: NSImage?, pixelSize: NSSize?) {
    let cancelled = OSAllocatedUnfairLock(initialState: false)
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        Self.imageDecodeQueue.async {
          guard !cancelled.withLock({ $0 }) else {
            continuation.resume(returning: (nil, nil))
            return
          }
          let result = autoreleasepool {
            Self.decodePreviewImage(from: data, fileURL: fileURL, maxSize: maxSize)
          }
          continuation.resume(returning: result)
        }
      }
    } onCancel: {
      cancelled.withLock { $0 = true }
    }
  }

  @MainActor
  func sizeImages() {
    guard hasImage else { return }
    let rawData = _storedItem?.imageData ?? HistoryIndexLoader.loadImageData(sqliteURL: Storage.shared.url, itemID: id)
    let fallbackFileURL: URL? = rawData == nil ? _storedItem?.fileURLs.first : nil
    let previewDecoded = autoreleasepool {
      Self.decodePreviewImage(from: rawData, fileURL: fallbackFileURL, maxSize: Self.previewImageSize)
    }
    let thumbDecoded = autoreleasepool {
      Self.decodeThumbnail(
        from: rawData,
        fileURL: fallbackFileURL,
        targetPixelSize: Self.thumbnailPixelDimension,
        pointSize: Popup.thumbnailSize
      )
    }
    if let pixelSize = previewDecoded.pixelSize ?? thumbDecoded.pixelSize {
      cachedImagePixelSize = pixelSize
      didResolveImagePixelSize = true
    }
    previewImage = previewDecoded.image
    thumbnailImage = thumbDecoded.image
  }

  func highlight(_ query: String, nsRanges: [NSRange]) {
    guard !query.isEmpty, !title.isEmpty, !nsRanges.isEmpty else {
      if attributedTitle != nil {
        attributedTitle = nil
      }
      return
    }

    let shortened = title.shortened(to: 500)
    let shortenedUTF16Length = (shortened as NSString).length
    let ranges: [Range<String.Index>] = nsRanges.compactMap { nsRange in
      guard nsRange.location != NSNotFound,
            nsRange.location < shortenedUTF16Length else {
        return nil
      }
      let clampedLength = min(nsRange.length, shortenedUTF16Length - nsRange.location)
      guard clampedLength > 0 else { return nil }
      return Range(NSRange(location: nsRange.location, length: clampedLength), in: shortened)
    }
    highlight(query, ranges)
  }

  func highlight(_ query: String, _ ranges: [Range<String.Index>]) {
    guard !query.isEmpty, !title.isEmpty else {
      if attributedTitle != nil {
        attributedTitle = nil
      }
      return
    }

    var attributedString = AttributedString(title.shortened(to: 500))
    for range in ranges {
      if let lowerBound = AttributedString.Index(range.lowerBound, within: attributedString),
         let upperBound = AttributedString.Index(range.upperBound, within: attributedString) {
        switch Defaults[.highlightMatch] {
        case .bold:
          attributedString[lowerBound..<upperBound].font = .bold(.body)()
        case .italic:
          attributedString[lowerBound..<upperBound].font = .italic(.body)()
        case .underline:
          attributedString[lowerBound..<upperBound].underlineStyle = .single
        default:
          attributedString[lowerBound..<upperBound].backgroundColor = .findHighlightColor
          attributedString[lowerBound..<upperBound].foregroundColor = .black
        }
      }
    }

    attributedTitle = attributedString
  }

  @MainActor
  private func loadPreviewText() {
    let rawText: String
    if let item = _storedItem {
      rawText = item.previewableText
    } else {
      rawText = HistoryIndexLoader.loadPreviewableText(
        sqliteURL: Storage.shared.url,
        itemID: id,
        fallbackTitle: title
      ) ?? title
    }
    storedPreviewText = SizedString(rawText, maxParagraphBytes: Self.previewMaxParagraphSize)
  }

  nonisolated private static func makeNonCachingSourceOptions() -> CFDictionary {
    [kCGImageSourceShouldCache: false] as CFDictionary
  }

  nonisolated private static func readPixelSize(from data: Data) -> NSSize? {
    guard let source = CGImageSourceCreateWithData(data as CFData, makeNonCachingSourceOptions()) else {
      return nil
    }
    return readPixelSize(from: source)
  }

  nonisolated private static func readPixelSize(from source: CGImageSource) -> NSSize? {
    guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
          let height = props[kCGImagePropertyPixelHeight] as? CGFloat,
          width > 0, height > 0 else {
      return nil
    }
    if let orientation = props[kCGImagePropertyOrientation] as? UInt32,
       orientation >= 5 && orientation <= 8 {
      return NSSize(width: height, height: width)
    }
    return NSSize(width: width, height: height)
  }

  nonisolated private static func createImageSource(from data: Data?, fileURL: URL?) -> CGImageSource? {
    let options = makeNonCachingSourceOptions()
    if let data {
      return CGImageSourceCreateWithData(data as CFData, options)
    }
    if let fileURL {
      return CGImageSourceCreateWithURL(fileURL as CFURL, options)
    }
    return nil
  }

  /// Renders a CGImage into a fresh, standalone BGRA8888 bitmap so the resulting CGImage
  /// never retains a lazy CGDataProvider reference back to CGImageSource or raw PNG Data.
  nonisolated private static func makeDetachedSquareThumbnail(
    from cgImage: CGImage,
    targetPixelSize: Int
  ) -> CGImage? {
    guard targetPixelSize > 0, cgImage.width > 0, cgImage.height > 0 else {
      return nil
    }
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard let ctx = CGContext(
      data: nil,
      width: targetPixelSize,
      height: targetPixelSize,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: bitmapInfo
    ) else {
      return nil
    }

    let target = CGFloat(targetPixelSize)
    let srcW = CGFloat(cgImage.width)
    let srcH = CGFloat(cgImage.height)
    let scale = max(target / srcW, target / srcH)
    let drawW = srcW * scale
    let drawH = srcH * scale
    let drawRect = CGRect(
      x: (target - drawW) * 0.5,
      y: (target - drawH) * 0.5,
      width: drawW,
      height: drawH
    )

    ctx.interpolationQuality = .medium
    ctx.draw(cgImage, in: drawRect)
    return ctx.makeImage()
  }

  nonisolated private static func makeDetachedBitmap(from cgImage: CGImage) -> CGImage? {
    let width = cgImage.width
    let height = cgImage.height
    guard width > 0, height > 0 else { return nil }
    let colorSpace = (cgImage.colorSpace?.model == .rgb ? cgImage.colorSpace : nil)
      ?? CGColorSpace(name: CGColorSpace.sRGB)
      ?? CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard let ctx = CGContext(
      data: nil,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: bitmapInfo
    ) else {
      return nil
    }
    ctx.interpolationQuality = .high
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()
  }

  /// Decodes a compact, square aspect-filled thumbnail (~25 KB @2x) completely detached from
  /// the source image data and CGImageSource.
  nonisolated private static func decodeThumbnail(
    from data: Data?,
    fileURL: URL?,
    targetPixelSize: Int,
    pointSize: CGFloat
  ) -> (image: NSImage?, pixelSize: NSSize?) {
    if let source = createImageSource(from: data, fileURL: fileURL) {
      let pixelSize = readPixelSize(from: source)
      let maxThumbDim: Int
      if let pixelSize, pixelSize.width > 0, pixelSize.height > 0 {
        let minEdge = min(pixelSize.width, pixelSize.height)
        let maxEdge = max(pixelSize.width, pixelSize.height)
        let neededLongEdge = Int(ceil(Double(targetPixelSize) * Double(maxEdge / minEdge)))
        maxThumbDim = min(max(neededLongEdge, targetPixelSize), targetPixelSize * 3)
      } else {
        maxThumbDim = targetPixelSize * 2
      }

      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCache: false,
        kCGImageSourceShouldCacheImmediately: false,
        kCGImageSourceThumbnailMaxPixelSize: maxThumbDim
      ]
      if let rawThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
        let finalCG = makeDetachedSquareThumbnail(from: rawThumb, targetPixelSize: targetPixelSize) ?? rawThumb
        let nsImage = NSImage(
          cgImage: finalCG,
          size: NSSize(width: pointSize, height: pointSize)
        )
        return (nsImage, pixelSize ?? NSSize(width: rawThumb.width, height: rawThumb.height))
      }
    }

    // Fallback for non-CGImageSource formats (e.g. vector/PDF representations).
    if let imageData = data ?? fileURL.flatMap({ try? Data(contentsOf: $0) }),
       let fallbackImage = NSImage(data: imageData) {
      let pixelSize = fallbackImage.pixelSize
      let targetSize = NSSize(width: targetPixelSize, height: targetPixelSize)
      let resized = fallbackImage.resized(to: targetSize)
      if let cg = resized.cgImage(forProposedRect: nil, context: nil, hints: nil),
         let detached = makeDetachedSquareThumbnail(from: cg, targetPixelSize: targetPixelSize) {
        return (NSImage(cgImage: detached, size: NSSize(width: pointSize, height: pointSize)), pixelSize)
      }
      return (resized, pixelSize)
    }
    return (nil, nil)
  }

  /// Decodes a preview image capped to the preview bubble's Retina pixel size, completely
  /// detached from the source image data and CGImageSource.
  nonisolated private static func decodePreviewImage(
    from data: Data?,
    fileURL: URL?,
    maxSize: NSSize
  ) -> (image: NSImage?, pixelSize: NSSize?) {
    if let source = createImageSource(from: data, fileURL: fileURL) {
      let pixelSize = readPixelSize(from: source)
      let maxTargetDimension = Int(ceil(max(maxSize.width, maxSize.height)))
      let shouldDownsample: Bool
      if let pixelSize {
        shouldDownsample = pixelSize.width > maxSize.width || pixelSize.height > maxSize.height
      } else {
        shouldDownsample = true
      }

      let rawCG: CGImage?
      if shouldDownsample {
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceShouldCache: false,
          kCGImageSourceShouldCacheImmediately: false,
          kCGImageSourceThumbnailMaxPixelSize: maxTargetDimension
        ]
        rawCG = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      } else {
        let options: [CFString: Any] = [
          kCGImageSourceShouldCache: false,
          kCGImageSourceShouldCacheImmediately: false
        ]
        rawCG = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
      }

      if let rawCG {
        let finalCG = makeDetachedBitmap(from: rawCG) ?? rawCG
        let nsImage = NSImage(
          cgImage: finalCG,
          size: NSSize(width: finalCG.width, height: finalCG.height)
        )
        return (nsImage, pixelSize ?? NSSize(width: finalCG.width, height: finalCG.height))
      }
    }

    // Fallback for non-CGImageSource formats (e.g. vector/PDF representations).
    if let imageData = data ?? fileURL.flatMap({ try? Data(contentsOf: $0) }),
       let fallbackImage = NSImage(data: imageData) {
      let pixelSize = fallbackImage.pixelSize
      return (fallbackImage.resized(to: maxSize), pixelSize)
    }
    return (nil, nil)
  }
}
