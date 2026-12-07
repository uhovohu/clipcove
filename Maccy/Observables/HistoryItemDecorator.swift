import AppKit.NSWorkspace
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

  static var previewImageSize: NSSize { NSScreen.main?.visibleFrame.size ?? NSSize(width: 2048, height: 1536) }
  static var thumbnailImageSize: NSSize {
    NSSize(width: Popup.thumbnailRenderSize, height: Popup.thumbnailRenderSize)
  }

  let id: UUID

  private(set) var title: String = ""
  var attributedTitle: AttributedString?

  var isVisible: Bool = true
  var isSelected: Bool = false
  var shortcuts: [KeyShortcut] = []

  @ObservationIgnored
  private(set) var kindFlags: HistoryItemKindFlags

  var application: String? {
    ApplicationImageCache.shared.applicationName(
      universalClipboard: kindFlags.contains(.universalClipboard),
      application: item.application
    )
  }

  var hasImage: Bool { kindFlags.contains(.hasImage) }
  var hasFileURLs: Bool { kindFlags.contains(.hasFile) }
  var hasPlainText: Bool { item.text != nil }
  var hasRichText: Bool { item.rtfData != nil || item.htmlData != nil }

  var canMultiSelect: Bool {
    guard !hasImage, !hasFileURLs, kindFlags.contains(.hasText) else {
      return false
    }
    if !title.isEmpty {
      return true
    }
    if let text = item.text, !text.isEmpty {
      return true
    }
    return !previewText.string.isEmpty
  }

  var multiSelectPlainText: String? {
    item.multiSelectPlainText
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
      synchronizeItemText()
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
        byteCount = item.imageData.map { Int64($0.count) }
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
      if let data = HistoryIndexLoader.loadImageData(sqliteURL: Storage.shared.url, itemID: id) ?? item.imageData {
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
    let raw = item.title
    return raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
  }

  var isPinned: Bool { item.isPinnedItem }
  var isUnpinned: Bool { !item.isPinnedItem }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }

  private(set) var item: HistoryItem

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

  init(_ item: HistoryItem, indexEntry: HistoryIndexEntry? = nil, shortcuts: [KeyShortcut] = []) {
    if let indexEntry {
      self.id = indexEntry.id
      self.item = item
      self.shortcuts = shortcuts
      self.kindFlags = indexEntry.flags
      self.title = indexEntry.title
      self.applicationImage = ApplicationImageCache.shared.getImage(
        universalClipboard: indexEntry.flags.contains(.universalClipboard),
        application: indexEntry.application
      )
    } else {
      let entry = HistoryIndexEntry.make(from: item)
      self.id = entry.id
      self.item = item
      self.shortcuts = shortcuts
      self.kindFlags = entry.flags
      self.title = entry.title
      self.applicationImage = ApplicationImageCache.shared.getImage(
        universalClipboard: entry.flags.contains(.universalClipboard),
        application: entry.application
      )
    }

    synchronizeItemPin()
    synchronizeItemTitle()
  }

  deinit {
    thumbnailCancelFlag?.cancel()
    previewImageGenerationTask?.cancel()
  }

  func refreshDisplayTitle(showSpecialSymbols: Bool = Defaults[.showSpecialSymbols]) {
    let nextTitle = item.displayTitle(showSpecialSymbols: showSpecialSymbols)
    if title != nextTitle {
      title = nextTitle
    }
  }

  func updateKindFlags(_ flags: HistoryItemKindFlags) {
    kindFlags = flags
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
    let targetSize = Self.thumbnailImageSize
    let isUniversalClipboard = kindFlags.contains(.universalClipboard)
    let cancelFlag = CancelFlag()
    thumbnailCancelFlag = cancelFlag

    Self.imageDecodeQueue.async { [weak self] in
      guard !cancelFlag.isCancelled else { return }

      if let sqlData = HistoryIndexLoader.loadImageData(sqliteURL: sqliteURL, itemID: itemID) {
        guard !cancelFlag.isCancelled else { return }
        let decoded = Self.decodeImage(from: sqlData, fileURL: nil, maxSize: targetSize)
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
        return
      }

      // Fallback for universal clipboard JPEG file URLs or newly inserted items not yet flushed to SQLite.
      DispatchQueue.main.async { [weak self] in
        MainActor.assumeIsolated {
          guard let self, self.thumbnailCancelFlag === cancelFlag, !cancelFlag.isCancelled else { return }
          let fallbackData = self.item.pasteboardImageData
          let fallbackURL = (fallbackData == nil && isUniversalClipboard)
            ? self.item.universalClipboardImageURL
            : nil
          guard fallbackData != nil || fallbackURL != nil else {
            self.thumbnailCancelFlag = nil
            return
          }
          Self.imageDecodeQueue.async { [weak self] in
            guard !cancelFlag.isCancelled else { return }
            let decoded = Self.decodeImage(from: fallbackData, fileURL: fallbackURL, maxSize: targetSize)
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

      var decoded = await Self.decodeFromSQLiteOnQueue(
        sqliteURL: sqliteURL,
        itemID: itemID,
        maxSize: targetSize
      )

      guard !Task.isCancelled else { return }

      if decoded.image == nil {
        let fallbackData = self.item.pasteboardImageData
        let fallbackURL = (fallbackData == nil && isUniversalClipboard)
          ? self.item.universalClipboardImageURL
          : nil
        if fallbackData != nil || fallbackURL != nil {
          decoded = await Self.decodeFallbackOnQueue(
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
    item.clearDecodedImageCache()
    invalidateCachedContent()
  }

  nonisolated private static func decodeFromSQLiteOnQueue(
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
          guard let sqlData = HistoryIndexLoader.loadImageData(sqliteURL: sqliteURL, itemID: itemID) else {
            continuation.resume(returning: (nil, nil))
            return
          }
          guard !cancelled.withLock({ $0 }) else {
            continuation.resume(returning: (nil, nil))
            return
          }
          let result = Self.decodeImage(from: sqlData, fileURL: nil, maxSize: maxSize)
          continuation.resume(returning: result)
        }
      }
    } onCancel: {
      cancelled.withLock { $0 = true }
    }
  }

  nonisolated private static func decodeFallbackOnQueue(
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
          let result = Self.decodeImage(from: data, fileURL: fileURL, maxSize: maxSize)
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
    let rawData = item.imageData
    let fallbackFileURL: URL? = rawData == nil ? item.fileURLs.first : nil
    let previewDecoded = Self.decodeImage(from: rawData, fileURL: fallbackFileURL, maxSize: Self.previewImageSize)
    let thumbDecoded = Self.decodeImage(from: rawData, fileURL: fallbackFileURL, maxSize: Self.thumbnailImageSize)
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

  private func synchronizeItemPin() {
    withObservationTracking {
      _ = item.pin
      _ = item.isPinned
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        guard let self else { return }
        if let pin = self.item.pin, !pin.isEmpty {
          self.shortcuts = KeyShortcut.create(character: pin)
        } else if self.item.isPinnedItem {
          self.shortcuts = []
        }
        // History assigns numeric shortcuts when unpinning. Preserve them when
        // this observation callback runs after the history has been updated.
        self.synchronizeItemPin()
      }
    }
  }

  private func synchronizeItemTitle() {
    withObservationTracking {
      _ = item.title
      _ = item.customTitle
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        guard let self else { return }
        self.refreshDisplayTitle()
        History.shared.syncIndexEntryTitle(id: self.id, newTitle: self.title)
        self.synchronizeItemTitle()
      }
    }
  }

  private func synchronizeItemText() {
    storedPreviewText = withObservationTracking {
      SizedString(item.previewableText, maxParagraphBytes: Self.previewMaxParagraphSize)
    } onChange: { [weak self] in
      DispatchQueue.main.async { [weak self] in
        guard let self, self.isPreviewTextLoaded else { return }
        self.synchronizeItemText()
      }
    }
  }

  nonisolated private static func readPixelSize(from data: Data) -> NSSize? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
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

  nonisolated private static func decodeImage(
    from data: Data?,
    fileURL: URL?,
    maxSize: NSSize
  ) -> (image: NSImage?, pixelSize: NSSize?) {
    guard let imageData = data ?? fileURL.flatMap({ try? Data(contentsOf: $0) }) else {
      return (nil, nil)
    }

    if let source = CGImageSourceCreateWithData(imageData as CFData, nil) {
      let pixelSize = readPixelSize(from: source)
      let maxTargetDimension = Int(ceil(max(maxSize.width, maxSize.height)))
      let shouldDownsample: Bool
      if let pixelSize {
        shouldDownsample = pixelSize.width > maxSize.width || pixelSize.height > maxSize.height
      } else {
        shouldDownsample = true
      }

      if shouldDownsample {
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceShouldCacheImmediately: true,
          kCGImageSourceThumbnailMaxPixelSize: maxTargetDimension
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
          let nsImage = NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
          )
          return (nsImage, pixelSize ?? NSSize(width: cgImage.width, height: cgImage.height))
        }
      } else {
        let options: [CFString: Any] = [
          kCGImageSourceShouldCacheImmediately: true
        ]
        if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) {
          let nsImage = NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
          )
          return (nsImage, pixelSize ?? NSSize(width: cgImage.width, height: cgImage.height))
        }
      }
    }

    // Fallback for non-CGImageSource formats (e.g. vector/PDF representations).
    if let fallbackImage = NSImage(data: imageData) {
      let pixelSize = fallbackImage.pixelSize
      return (fallbackImage.resized(to: maxSize), pixelSize)
    }
    return (nil, nil)
  }
}
