import AppKit
import Defaults
import Sauce
import SwiftUI

struct KeyHandlingView<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
  }
}

enum PopupKeyHandler {
  @MainActor
  static func handleKeyDown(_ event: NSEvent, appState: AppState) -> Bool {
    guard !appState.isEditingItem else { return false }

    switch KeyChord(event) {
    case .clearHistory:
      appState.clearHistory()
      return true
    case .clearHistoryAll:
      appState.clearHistory(all: true)
      return true
    case .clearSearch:
      appState.history.searchQuery = ""
      return true
    case .deleteCurrentItem:
      appState.deleteSelection()
      return true
    case .deleteOneCharFromSearch:
      _ = appState.popup.activateSearchFieldForTyping()
      _ = appState.history.searchQuery.popLast()
      return true
    case .deleteLastWordFromSearch:
      _ = appState.popup.activateSearchFieldForTyping()
      let newQuery = appState.history.searchQuery.split(separator: " ").dropLast().joined(separator: " ")
      if newQuery.isEmpty {
        appState.history.searchQuery = ""
      } else {
        appState.history.searchQuery = "\(newQuery) "
      }
      return true
    case .moveToNext:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      appState.navigator.highlightNext()
      return true
    case .moveToLast:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      appState.navigator.highlightLast()
      return true
    case .moveToPrevious:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      appState.navigator.highlightPrevious()
      return true
    case .moveToFirst:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      appState.navigator.highlightFirst()
      return true
    case .openPreferences:
      appState.openPreferences()
      return true
    case .pinOrUnpin:
      appState.togglePin()
      return true
    case .selectCurrentItem:
      let flags = event.modifierFlags
        .intersection(.deviceIndependentFlagsMask)
        .subtracting([.capsLock, .numericPad, .function])
      appState.select(flags: flags)
      return true
    case .close:
      if appState.isMultiSelecting {
        appState.handledEscapeTimestamp = event.timestamp
        appState.exitMultiSelect()
      } else {
        appState.popup.close(reason: .escapeKey)
      }
      return true
    case .togglePreview:
      appState.preview.togglePreview()
      return true
    default:
      break
    }

    if !appState.isMultiSelecting, let item = appState.history.shortcutItem(for: event) {
      let flags = event.modifierFlags
        .intersection(.deviceIndependentFlagsMask)
        .subtracting([.capsLock, .numericPad, .function])
      appState.navigator.select(item: item)
      appState.history.select(item, flags: flags)
      return true
    }

    return false
  }
}
