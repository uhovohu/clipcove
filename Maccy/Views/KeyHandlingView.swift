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
      appState.footer.triggerClear()
      return true
    case .clearHistoryAll:
      if let item = appState.footer.items.first(where: { $0.title == "clear_all" }),
         item.confirmation != nil,
         let suppressConfirmation = item.suppressConfirmation {
        if suppressConfirmation.wrappedValue {
          item.action()
        } else {
          item.showConfirmation = true
        }
        return true
      } else {
        return false
      }
    case .clearSearch:
      appState.history.searchQuery = ""
      return true
    case .deleteCurrentItem:
      if appState.navigator.pasteStackSelected {
        appState.removePasteStack()
      } else {
        appState.deleteSelection()
      }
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
    case .extendToNext:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      guard appState.multiSelectionEnabled else {
        return false
      }
      appState.navigator.extendHighlightToNext()
      return true
    case .extendToLast:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      guard appState.multiSelectionEnabled else {
        return false
      }
      appState.navigator.extendHighlightToLast()
      return true
    case .extendToPrevious:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      guard appState.multiSelectionEnabled else {
        return false
      }
      appState.navigator.extendHighlightToPrevious()
      return true
    case .extendToFirst:
      guard NSApp.characterPickerWindow == nil else {
        return false
      }
      guard appState.multiSelectionEnabled else {
        return false
      }
      appState.navigator.extendHighlightToFirst()
      return true
    case .openPreferences:
      appState.openPreferences()
      return true
    case .pinOrUnpin:
      appState.togglePin()
      return true
    case .selectCurrentItem:
      appState.select(flags: .currentModifierFlags)
      return true
    case .close:
      appState.popup.close()
      return true
    case .togglePreview:
      appState.preview.togglePreview()
      return true
    default:
      break
    }

    if let item = appState.history.shortcutItem(for: event) {
      appState.navigator.select(item: item)
      Task {
        try? await Task.sleep(for: .milliseconds(50))
        appState.history.select(item, flags: .currentModifierFlags)
      }
      return true
    }

    return false
  }
}
