import AppKit
import Defaults
import Sauce
import SwiftData
import Vision

@Model
class HistoryItem {
  @MainActor
  static var supportedPins: Set<String> {
    // "a" reserved for select all
    // "q" reserved for quit
    // "v" reserved for paste
    // "w" reserved for close window
    // "z" reserved for undo/redo
    // "," reserved for preferences
    // "`" reserved for cycling through windows
    var keys = Set([
      "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l",
      "m", "n", "o", "p", "r", "s", "t", "u", "x", "y",
      "[", "]", ";", "'", ".", "/", "-", "=", "\\"
    ])

    if let deleteKey = KeyChord.deleteKey,
       let character = Sauce.shared.character(for: Int(deleteKey.QWERTYKeyCode), modifiers: .cocoa([])) {
      keys.remove(character)
    }

    if let pinKey = KeyChord.pinKey,
       let character = Sauce.shared.character(for: Int(pinKey.QWERTYKeyCode), modifiers: .cocoa([])) {
      keys.remove(character)
    }
    if let previewKey = KeyChord.previewKey,
       let character = Sauce.shared.character(for: Int(previewKey.QWERTYKeyCode), modifiers: .cocoa([])) {
      keys.remove(character)
    }

    return keys
  }

  // Letters first, then symbols.
  static func sortedPins(_ pins: some Sequence<String>) -> [String] {
    pins.sorted { lhs, rhs in
      let lhsIsLetter = lhs.first?.isLetter ?? false
      let rhsIsLetter = rhs.first?.isLetter ?? false
      return lhsIsLetter == rhsIsLetter ? lhs < rhs : lhsIsLetter
    }
  }

  @MainActor
  static var availablePins: [String] {
    History.shared.availablePins
  }

  @MainActor
  static func availablePins(in items: [HistoryItem]) -> [String] {
    let assignedPins = Set(items.compactMap(\.pin).filter { !$0.isEmpty })
    return Array(supportedPins.subtracting(assignedPins))
  }

  @MainActor
  static var randomAvailablePin: String? { availablePins.randomElement() }

  private static let transientTypes: [String] = [
    NSPasteboard.PasteboardType.modified.rawValue,
    NSPasteboard.PasteboardType.fromClipcove.rawValue,
    NSPasteboard.PasteboardType.linkPresentationMetadata.rawValue,
    NSPasteboard.PasteboardType.customWebKitPasteboardData.rawValue,
    NSPasteboard.PasteboardType.source.rawValue,
    NSPasteboard.PasteboardType.customChromiumWebData.rawValue,
    NSPasteboard.PasteboardType.chromiumSourceUrl.rawValue,
    NSPasteboard.PasteboardType.chromiumSourceToken.rawValue,
    NSPasteboard.PasteboardType.notesRichText.rawValue
  ]
  private static let imageTypes: [NSPasteboard.PasteboardType] = StorageType.images.types

  var stableID: UUID?
  var application: String?
  var firstCopiedAt: Date = Date.now
  var lastCopiedAt: Date = Date.now
  var numberOfCopies: Int = 1
  var isPinned: Bool = false
  var pin: String?
  var title = ""
  var customTitle: String?

  @Relationship(deleteRule: .cascade, inverse: \HistoryItemContent.item)
  var contents: [HistoryItemContent] = []

  @Transient private var cachedDecodedImage: NSImage?

  init(contents: [HistoryItemContent] = []) {
    self.stableID = UUID()
    self.firstCopiedAt = firstCopiedAt
    self.lastCopiedAt = lastCopiedAt
    self.contents = contents
  }

  func ensureStableID() -> UUID {
    if let stableID {
      return stableID
    }
    let id = UUID()
    stableID = id
    return id
  }

  var isPinnedItem: Bool {
    isPinned || pin != nil
  }

  var hasValidPinKey: Bool {
    guard let pin else { return false }
    return !pin.isEmpty
  }

  func supersedes(_ item: HistoryItem) -> Bool {
    return item.contents
      .filter { content in
        !Self.transientTypes.contains(content.type)
      }
      .allSatisfy { content in
        contents.contains(where: { $0.type == content.type && $0.value == content.value })
      }
  }

  @MainActor
  func generateTitle() -> String {
    let pasteboardImageData = contentData(Self.imageTypes)
    let universalClipboardImageURL = universalClipboardImage ? fileURLs.first : nil
    guard pasteboardImageData == nil && universalClipboardImageURL == nil else {
      let itemID = ensureStableID()
      Task { @MainActor in
        if let recognizedText = await Self.recognizeText(
          imageData: pasteboardImageData,
          fileURL: universalClipboardImageURL
        ) {
          History.shared.applyRecognizedText(recognizedText, forItemID: itemID)
        }
      }
      return ""
    }

    return generatedTextTitle(showSpecialSymbols: Defaults[.showSpecialSymbols])
  }

  @MainActor
  func generatedTextTitle(showSpecialSymbols: Bool) -> String {
    let base = previewableText.sanitizedForDisplayTitle()
    return Self.formatAutoTitle(from: base, showSpecialSymbols: showSpecialSymbols)
  }

  @MainActor
  var editableTitleSource: String {
    if let customTitle {
      return customTitle
    }
    if hasImageContent {
      return title
    }
    if hasLegacyCustomTitle {
      return title
    }
    return displayTitle(showSpecialSymbols: Defaults[.showSpecialSymbols])
  }

  @MainActor
  var hasLegacyCustomTitle: Bool {
    guard customTitle == nil, !hasImageContent, !title.isEmpty else {
      return false
    }
    let base = previewableText.sanitizedForDisplayTitle()
    let withSymbols = Self.formatAutoTitle(from: base, showSpecialSymbols: true)
    let withoutSymbols = Self.formatAutoTitle(from: base, showSpecialSymbols: false)
    return title != withSymbols && title != withoutSymbols
  }

  @MainActor
  func displayTitle(showSpecialSymbols: Bool = Defaults[.showSpecialSymbols]) -> String {
    if let customTitle {
      return customTitle.sanitizedForDisplayTitle()
    }
    if hasImageContent {
      return title.sanitizedForDisplayTitle()
    }
    let base = previewableText.sanitizedForDisplayTitle()
    let withSymbols = Self.formatAutoTitle(from: base, showSpecialSymbols: true)
    let withoutSymbols = Self.formatAutoTitle(from: base, showSpecialSymbols: false)
    if !title.isEmpty && title != withSymbols && title != withoutSymbols {
      return title.sanitizedForDisplayTitle()
    }
    return (showSpecialSymbols ? withSymbols : withoutSymbols).sanitizedForDisplayTitle()
  }

  private static func formatAutoTitle(from base: String, showSpecialSymbols: Bool) -> String {
    if showSpecialSymbols {
      var title = base
      if let range = title.range(of: "^ +", options: .regularExpression) {
        title = title.replacingOccurrences(of: " ", with: "·", range: range)
      }
      if let range = title.range(of: " +$", options: .regularExpression) {
        title = title.replacingOccurrences(of: " ", with: "·", range: range)
      }
      return title
        .replacingOccurrences(of: "\n", with: "⏎")
        .replacingOccurrences(of: "\t", with: "⇥")
    } else {
      return base.trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }

  var previewableText: String {
    if !fileURLs.isEmpty {
      fileURLs
        .compactMap { $0.absoluteString.removingPercentEncoding }
        .joined(separator: "\n")
    } else if let text = text, !text.isEmpty {
      text
    } else if let rtf = rtf, !rtf.string.isEmpty {
      rtf.string
    } else if let html = html, !html.string.isEmpty {
      html.string
    } else {
      title
    }
  }

  var fileURLs: [URL] {
    guard !universalClipboardText else {
      return []
    }

    return allContentData([.fileURL])
      .compactMap { URL(dataRepresentation: $0, relativeTo: nil, isAbsolute: true) }
  }

  var htmlData: Data? { contentData([.html]) }
  var html: NSAttributedString? {
    guard let data = htmlData else {
      return nil
    }

    return NSAttributedString(html: data, documentAttributes: nil)
  }

  var hasImageContent: Bool {
    contentData(Self.imageTypes) != nil || universalClipboardImage
  }

  var hasTextContent: Bool {
    contentData([.string, .rtf, .html]) != nil
  }

  nonisolated static func isLinkString(_ rawText: String) -> Bool {
    let raw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty, raw.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
      return false
    }

    guard let url = URL(string: raw),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let host = url.host(), !host.isEmpty else {
      return false
    }

    return host.contains(".") || host.lowercased() == "localhost"
  }

  var isLink: Bool {
    guard !hasImageContent, fileURLs.isEmpty else {
      return false
    }

    return Self.isLinkString(text ?? previewableText)
  }

  var multiSelectPlainText: String? {
    guard !hasImageContent, fileURLs.isEmpty else {
      return nil
    }
    if let text, !text.isEmpty {
      return text
    }
    if let rtfText = rtf?.string, !rtfText.isEmpty {
      return rtfText
    }
    if let htmlText = html?.string, !htmlText.isEmpty {
      return htmlText
    }
    return nil
  }

  var primaryImageContentSignature: (type: String, byteCount: Int)? {
    for content in contents {
      if Self.imageTypes.contains(NSPasteboard.PasteboardType(content.type)),
         let value = content.value {
        return (content.type, value.count)
      }
    }
    return nil
  }

  var pasteboardImageData: Data? {
    contentData(Self.imageTypes)
  }

  var universalClipboardImageURL: URL? {
    universalClipboardImage ? fileURLs.first : nil
  }

  var imageData: Data? {
    var data: Data?
    data = contentData(Self.imageTypes)
    if data == nil, universalClipboardImage, let url = fileURLs.first {
      data = try? Data(contentsOf: url)
    }

    return data
  }

  var image: NSImage? {
    if let img = cachedDecodedImage {
      return img
    }
    guard let data = imageData else {
      return nil
    }

    cachedDecodedImage = NSImage(data: data)
    return cachedDecodedImage
  }

  var rtfData: Data? { contentData([.rtf]) }
  var rtf: NSAttributedString? {
    guard let data = rtfData else {
      return nil
    }

    return NSAttributedString(rtf: data, documentAttributes: nil)
  }

  func clearDecodedImageCache() {
    cachedDecodedImage?.recache()
    cachedDecodedImage = nil
  }

  var text: String? {
    guard let data = contentData([.string]) else {
      return nil
    }

    return String(data: data, encoding: .utf8)
  }

  var modified: Int? {
    guard let data = contentData([.modified]),
          let modified = String(data: data, encoding: .utf8) else {
      return nil
    }

    return Int(modified)
  }

  var fromClipcove: Bool { contentData([.fromClipcove]) != nil }
  var universalClipboard: Bool { contentData([.universalClipboard]) != nil }

  private var universalClipboardImage: Bool { universalClipboard && fileURLs.first?.pathExtension == "jpeg" }
  private var universalClipboardText: Bool {
    universalClipboard && contentData([.html, .tiff, .png, .jpeg, .rtf, .string, .heic]) != nil
  }

  private func contentData(_ types: [NSPasteboard.PasteboardType]) -> Data? {
    let content = contents.first(where: { content in
      return types.contains(NSPasteboard.PasteboardType(content.type))
    })

    return content?.value
  }

  private func allContentData(_ types: [NSPasteboard.PasteboardType]) -> [Data] {
    return contents
      .filter { types.contains(NSPasteboard.PasteboardType($0.type)) }
      .compactMap { $0.value }
  }

  nonisolated private static let textRecognitionQueue = DispatchQueue(
    label: "com.uhovohu.Clipcove.textRecognition",
    qos: .utility
  )

  /// Runs OCR on a dedicated queue so the blocking Vision call never occupies
  /// a thread of Swift's cooperative pool or the main thread.
  nonisolated private static func recognizeText(imageData: Data?, fileURL: URL?) async -> String? {
    await withCheckedContinuation { continuation in
      textRecognitionQueue.async {
        continuation.resume(returning: performTextRecognition(imageData: imageData, fileURL: fileURL))
      }
    }
  }

  nonisolated private static func performTextRecognition(imageData: Data?, fileURL: URL?) -> String? {
    guard let data = imageData ?? fileURL.flatMap({ try? Data(contentsOf: $0) }) else {
      return nil
    }

    let requestHandler = VNImageRequestHandler(data: data)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true

    do {
      try requestHandler.perform([request])
    } catch {
      print("Unable to perform the request: \(error).")
      return nil
    }

    guard let observations = request.results else {
      return nil
    }

    return observations
      .compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n")
  }
}
