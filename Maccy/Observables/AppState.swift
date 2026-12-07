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
  func cleanUpHistoryInDateRange() {
    let frontmost = NSWorkspace.shared.frontmostApplication
    let previousApp = (frontmost != NSRunningApplication.current) ? frontmost : nil

    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = NSLocalizedString("cleanup_range_title", comment: "")
    let confirmButton = alert.addButton(withTitle: NSLocalizedString("cleanup_range_confirm", comment: ""))
    confirmButton.hasDestructiveAction = true
    alert.addButton(withTitle: NSLocalizedString("cleanup_range_cancel", comment: ""))

    let accessory = DateRangeCleanupAccessory(confirmButton: confirmButton) { [weak self] from, to, keepPinned in
      self?.history.countItems(from: from, to: to, keepPinned: keepPinned) ?? 0
    }
    alert.accessoryView = accessory.view

    NSApp.activate(ignoringOtherApps: true)
    let response = alert.runModal()
    if response == .alertFirstButtonReturn {
      history.deleteItems(
        from: accessory.fromDate,
        to: accessory.toDate,
        keepPinned: accessory.keepPinned
      )
    }

    if appDelegate?.popover.previousApplication == nil {
      DispatchQueue.main.async {
        guard NSApp.isActive,
              !NSApp.windows.contains(where: { $0.isVisible && $0.level == .normal }) else {
          return
        }
        if let previousApp, !previousApp.isTerminated {
          NSApp.yieldActivation(to: previousApp)
          if previousApp.activate() {
            return
          }
        }
        NSApp.hide(nil)
      }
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

@MainActor
private final class DateRangeCleanupAccessory: NSObject {
  private static let contentWidth: CGFloat = 290

  let view: NSView

  private let fromPicker: NSDatePicker
  private let toPicker: NSDatePicker
  private let keepPinnedCheckbox: NSButton
  private let hintLabel: NSTextField
  private weak var confirmButton: NSButton?
  private let countProvider: (Date, Date, Bool) -> Int

  var fromDate: Date { fromPicker.dateValue }
  var toDate: Date { toPicker.dateValue }
  var keepPinned: Bool { keepPinnedCheckbox.state == .on }

  init(confirmButton: NSButton, countProvider: @escaping (Date, Date, Bool) -> Int) {
    self.confirmButton = confirmButton
    self.countProvider = countProvider

    let today = Calendar.current.startOfDay(for: .now)
    let defaultStart = Calendar.current.date(byAdding: .day, value: -30, to: today) ?? today

    let fromLabel = NSTextField(labelWithString: NSLocalizedString("cleanup_range_from", comment: ""))
    let toLabel = NSTextField(labelWithString: NSLocalizedString("cleanup_range_to", comment: ""))
    fromLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true

    self.fromPicker = Self.makeDatePicker(initialDate: defaultStart)
    self.toPicker = Self.makeDatePicker(initialDate: today)

    let dateGrid = NSGridView(views: [
      [fromLabel, fromPicker],
      [toLabel, toPicker]
    ])
    dateGrid.rowSpacing = 8
    dateGrid.columnSpacing = 10
    dateGrid.yPlacement = .center
    dateGrid.column(at: 0).xPlacement = .leading
    dateGrid.column(at: 1).xPlacement = .leading

    self.keepPinnedCheckbox = NSButton(
      checkboxWithTitle: NSLocalizedString("cleanup_range_keep_pinned", comment: ""),
      target: nil,
      action: nil
    )
    self.keepPinnedCheckbox.state = .on

    self.hintLabel = NSTextField(wrappingLabelWithString: "")
    self.hintLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    self.hintLabel.textColor = .secondaryLabelColor
    self.hintLabel.maximumNumberOfLines = 0
    self.hintLabel.preferredMaxLayoutWidth = Self.contentWidth

    let stack = NSStackView(views: [dateGrid, keepPinnedCheckbox, hintLabel])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 12
    stack.setCustomSpacing(6, after: keepPinnedCheckbox)
    stack.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView(frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 120))
    container.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
      stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
    ])

    self.view = container
    super.init()

    fromPicker.target = self
    fromPicker.action = #selector(selectionDidChange)
    toPicker.target = self
    toPicker.action = #selector(selectionDidChange)
    keepPinnedCheckbox.target = self
    keepPinnedCheckbox.action = #selector(selectionDidChange)

    refresh()
    container.layoutSubtreeIfNeeded()
    let fittingHeight = ceil(container.fittingSize.height)
    container.frame = NSRect(x: 0, y: 0, width: Self.contentWidth, height: fittingHeight)
    container.layoutSubtreeIfNeeded()
  }

  private static func makeDatePicker(initialDate: Date) -> NSDatePicker {
    let picker = NSDatePicker()
    picker.datePickerStyle = .textFieldAndStepper
    picker.datePickerMode = .single
    picker.datePickerElements = .yearMonthDay
    picker.calendar = Calendar.current
    picker.timeZone = TimeZone.current
    picker.dateValue = initialDate
    picker.isContinuous = true
    return picker
  }

  @objc private func selectionDidChange() {
    refresh()
  }

  private func refresh() {
    let count = countProvider(fromDate, toDate, keepPinned)
    hintLabel.stringValue = String.localizedStringWithFormat(
      NSLocalizedString("cleanup_range_hint", comment: ""),
      count
    )
    confirmButton?.isEnabled = count > 0
  }
}
