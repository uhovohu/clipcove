import Foundation
import SwiftUI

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
  func matches(_ decorator: HistoryRowModel) -> Bool {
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
  func matches(_ decorator: HistoryRowModel, now: Date = .now) -> Bool {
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
