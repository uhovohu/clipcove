import AppKit
import Defaults
import Foundation
import Settings
import SwiftUI

enum SettingsLayout {
  static let minimumWidth: CGFloat = 480
  // Settings.Container adds 30pt horizontal padding on each side.
  static let containerContentWidth: Double = Double(minimumWidth - 60)
  static let panePadding: CGFloat = 16
  static let paddedContentWidth: CGFloat = minimumWidth - panePadding * 2
}

@Observable
class AppState: Sendable {
  static let shared = AppState(history: History.shared)

  var appDelegate: AppDelegate?
  var popup: Popup
  var history: History
  var navigator: NavigationManager
  var preview: SlideoutController
  var modifierFlags: ModifierFlags

  var editingItem: HistoryItemDecorator? {
    didSet {
      let isEditing = editingItem != nil
      if isEditingItem != isEditing {
        isEditingItem = isEditing
      }
    }
  }
  var isEditingItem: Bool = false {
    didSet {
      if !isEditingItem && editingItem != nil {
        editingItem = nil
      }
    }
  }
  var isFilterPopoverOpen: Bool = false
  var suppressMainPopoverCloseForFilter: Bool = false
  var isMultiSelecting: Bool = false
  var checkedIDs: [UUID] = []
  var suppressPopupAutoClose: Bool {
    return navigator.isDragAndDropInProgress
      || isEditingItem
      || isFilterPopoverOpen
      || suppressMainPopoverCloseForFilter
  }

  private let about = About()
  private var settingsWindowController: SettingsWindowController?

  init(history: History) {
    self.history = history
    popup = Popup()
    navigator = NavigationManager(history: history)
    preview = SlideoutController()
    modifierFlags = ModifierFlags()
  }

  @MainActor
  func select(flags modifierFlags: NSEvent.ModifierFlags) {
    guard !isMultiSelecting else { return }

    history.flushSearchIfNeeded()

    if let selectedItem = navigator.leadHistoryItem {
      history.select(selectedItem, flags: modifierFlags)
    } else {
      Clipboard.shared.copyInMaccy(history.searchQuery)
      history.searchQuery = ""
    }
  }

  func multiSelectOrder(for id: UUID) -> Int? {
    checkedIDs.firstIndex(of: id).map { $0 + 1 }
  }

  func enterMultiSelect() {
    checkedIDs = []
    isMultiSelecting = true
  }

  func exitMultiSelect() {
    guard isMultiSelecting || !checkedIDs.isEmpty else { return }
    isMultiSelecting = false
    checkedIDs = []
  }

  func toggleMultiSelect(_ item: HistoryItemDecorator) {
    guard isMultiSelecting, item.canMultiSelect else { return }
    if let index = checkedIDs.firstIndex(of: item.id) {
      checkedIDs.remove(at: index)
    } else {
      checkedIDs.append(item.id)
    }
  }

  func removeCheckedID(_ id: UUID) {
    checkedIDs.removeAll { $0 == id }
  }

  @MainActor
  func commitMultiSelect() {
    let texts = checkedIDs.compactMap { id in
      history.storedItem(withID: id)?.multiSelectPlainText
    }
    guard !texts.isEmpty else {
      exitMultiSelect()
      return
    }

    let merged = texts.joined(separator: "\n")
    Clipboard.shared.copyInMaccy(merged)
    exitMultiSelect()
    popup.close()
  }

  @MainActor
  func clearHistory(all: Bool = false) {
    let performClear = {
      if all {
        self.history.clearAll()
      } else {
        self.history.clear()
      }
    }

    if Defaults[.suppressClearAlert] {
      performClear()
      return
    }

    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = NSLocalizedString("clear_alert_message", comment: "")
    alert.informativeText = NSLocalizedString("clear_alert_comment", comment: "")
    let confirmButton = alert.addButton(withTitle: NSLocalizedString("clear_alert_confirm", comment: ""))
    confirmButton.hasDestructiveAction = true
    confirmButton.setAccessibilityIdentifier("confirmation-confirm")
    alert.addButton(withTitle: NSLocalizedString("clear_alert_cancel", comment: ""))
    alert.showsSuppressionButton = true

    NSApp.activate(ignoringOtherApps: true)
    let response = alert.runModal()
    if alert.suppressionButton?.state == .on {
      Defaults[.suppressClearAlert] = true
    }
    if response == .alertFirstButtonReturn {
      performClear()
    }
  }

  @MainActor
  func togglePin() {
    guard let item = navigator.leadHistoryItem else { return }
    withTransaction(Transaction()) {
      history.togglePin(item)
    }
  }

  @MainActor
  func deleteSelection() {
    guard let leadItem = navigator.leadHistoryItem else { return }

    withTransaction(Transaction()) {
      _ = history.delete(leadItem)
    }
  }

  func openAbout() {
    about.openAbout(nil)
  }

  @MainActor
  func openPreferences() { // swiftlint:disable:this function_body_length
    if settingsWindowController == nil {
      let generalTitle = NSLocalizedString("Title", tableName: "GeneralSettings", comment: "")
      let storageTitle = NSLocalizedString("Title", tableName: "StorageSettings", comment: "")
      let appearanceTitle = NSLocalizedString("Title", tableName: "AppearanceSettings", comment: "")
      let ignoreTitle = NSLocalizedString("Title", tableName: "IgnoreSettings", comment: "")
      let advancedTitle = NSLocalizedString("Title", tableName: "AdvancedSettings", comment: "")
      let toolbarTitles = [generalTitle, storageTitle, appearanceTitle, ignoreTitle, advancedTitle]
      let titleAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]
      let titleWidth = toolbarTitles.reduce(CGFloat.zero) {
        $0 + ($1 as NSString).size(withAttributes: titleAttributes).width
      }
      let toolbarItemSpacing: CGFloat = 24
      let toolbarEdgeSpacing: CGFloat = 40
      let toolbarWidth = titleWidth + CGFloat(toolbarTitles.count) * toolbarItemSpacing + toolbarEdgeSpacing
      let minimumWidth = max(SettingsLayout.minimumWidth, ceil(toolbarWidth))
      settingsWindowController = SettingsWindowController(
        panes: [
          Settings.Pane(
            identifier: Settings.PaneIdentifier.general,
            title: generalTitle,
            toolbarIcon: NSImage.gearshape!
          ) {
            GeneralSettingsPane()
              .frame(minWidth: minimumWidth)
          },
          Settings.Pane(
            identifier: Settings.PaneIdentifier.storage,
            title: storageTitle,
            toolbarIcon: NSImage.externaldrive!
          ) {
            StorageSettingsPane()
              .frame(minWidth: minimumWidth)
          },
          Settings.Pane(
            identifier: Settings.PaneIdentifier.appearance,
            title: appearanceTitle,
            toolbarIcon: NSImage.paintpalette!
          ) {
            AppearanceSettingsPane()
              .frame(minWidth: minimumWidth)
          },
          Settings.Pane(
            identifier: Settings.PaneIdentifier.ignore,
            title: ignoreTitle,
            toolbarIcon: NSImage.nosign!
          ) {
            IgnoreSettingsPane()
              .frame(minWidth: minimumWidth)
          },
          Settings.Pane(
            identifier: Settings.PaneIdentifier.advanced,
            title: advancedTitle,
            toolbarIcon: NSImage.gearshape2!
          ) {
            AdvancedSettingsPane()
              .frame(minWidth: minimumWidth)
          }
        ]
      )
    }
    settingsWindowController?.show()
    settingsWindowController?.window?.orderFrontRegardless()
  }

  func quit() {
    NSApp.terminate(self)
  }
}
