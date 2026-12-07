import Defaults
import SwiftUI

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
  func matches(_ decorator: HistoryRowModel) -> Bool {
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
