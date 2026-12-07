import Defaults
import KeyboardShortcuts
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  var popover: PopupPopover!

  var statusBarButton: NSStatusBarButton? {
    statusItem.button
  }

  private let statusItemAnimator = StatusItemCopyAnimator()

  @objc
  private lazy var statusItem: NSStatusItem = {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem.button?.action = #selector(performStatusItemClick)
    statusItem.button?.image = Defaults[.menuIcon].image
    statusItem.button?.imagePosition = .imageLeft
    statusItem.button?.target = self
    statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    return statusItem
  }()

  private lazy var statusMenu: NSMenu = {
    let menu = NSMenu()
    menu.delegate = self

    let settingsItem = NSMenuItem(
      title: NSLocalizedString("status_menu_settings", comment: ""),
      action: #selector(openSettingsFromMenu),
      keyEquivalent: ""
    )
    settingsItem.target = self
    menu.addItem(settingsItem)

    let pauseItem = NSMenuItem(
      title: NSLocalizedString("status_menu_pause", comment: ""),
      action: #selector(togglePauseFromMenu),
      keyEquivalent: ""
    )
    pauseItem.target = self
    menu.addItem(pauseItem)

    menu.addItem(.separator())

    let cleanUpItem = NSMenuItem(
      title: NSLocalizedString("status_menu_cleanup", comment: ""),
      action: nil,
      keyEquivalent: ""
    )
    let cleanUpMenu = NSMenu()

    let customRangeItem = NSMenuItem(
      title: NSLocalizedString("status_menu_cleanup_custom_range", comment: ""),
      action: #selector(cleanUpCustomRangeFromMenu),
      keyEquivalent: ""
    )
    customRangeItem.target = self
    cleanUpMenu.addItem(customRangeItem)

    cleanUpMenu.addItem(.separator())

    let allHistoryItem = NSMenuItem(
      title: NSLocalizedString("status_menu_cleanup_all_history", comment: ""),
      action: #selector(clearHistoryFromMenu),
      keyEquivalent: ""
    )
    allHistoryItem.target = self
    cleanUpMenu.addItem(allHistoryItem)

    cleanUpItem.submenu = cleanUpMenu
    menu.addItem(cleanUpItem)

    menu.addItem(.separator())

    let aboutItem = NSMenuItem(
      title: NSLocalizedString("status_menu_about", comment: ""),
      action: #selector(openAboutFromMenu),
      keyEquivalent: ""
    )
    aboutItem.target = self
    menu.addItem(aboutItem)

    let quitItem = NSMenuItem(
      title: NSLocalizedString("status_menu_quit", comment: ""),
      action: #selector(quitFromMenu),
      keyEquivalent: ""
    )
    quitItem.target = self
    menu.addItem(quitItem)

    return menu
  }()

  // Accessibility label for the status item so VoiceOver always announces something
  // meaningful including when clipboard recording is paused.
  private func updateStatusItemAccessibilityLabel() {
    var accessibilityLabel = NSLocalizedString("status_item_accessibility_label", comment: "")
    if isStatusItemDisabled {
      accessibilityLabel += " — \(NSLocalizedString("status_item_disabled_accessibility_suffix", comment: ""))"
    }
    statusItem.button?.setAccessibilityLabel(accessibilityLabel)
  }

  private var isStatusItemDisabled: Bool {
    Clipboard.RecordingState.current != .recording || Defaults[.enabledPasteboardTypes].isEmpty
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    // Bridge PopupPopover via AppDelegate.
    AppState.shared.appDelegate = self

    Clipboard.shared.onNewCopy { [weak self] item in
      let isFromMaccy = item.fromMaccy
      History.shared.add(item)
      if !isFromMaccy {
        self?.statusItemAnimator.trigger(
          on: self?.statusItem.button,
          baseImage: Defaults[.menuIcon].image
        )
      }
    }
    Clipboard.shared.start()

    Task {
      for await _ in Defaults.updates(.clipboardCheckInterval, initial: false) {
        Clipboard.shared.restart()
      }
    }

    Task {
      for await value in Defaults.updates(.menuIcon, initial: false) {
        statusItemAnimator.stop(button: statusItem.button, restoring: value.image)
      }
    }

    updateStatusItemAccessibilityLabel()

    Task {
      for await _ in Defaults.updates(.ignoreEvents) {
        statusItem.button?.appearsDisabled = isStatusItemDisabled
        updateStatusItemAccessibilityLabel()
      }
    }

    Task {
      for await _ in Defaults.updates(.ignoreOnlyNextEvent) {
        statusItem.button?.appearsDisabled = isStatusItemDisabled
        updateStatusItemAccessibilityLabel()
      }
    }

    Task {
      for await _ in Defaults.updates(.enabledPasteboardTypes) {
        statusItem.button?.appearsDisabled = isStatusItemDisabled
        updateStatusItemAccessibilityLabel()
      }
    }
  }

  func applicationDidFinishLaunching(_ aNotification: Notification) {
    disableUnusedGlobalHotkeys()

    popover = PopupPopover(
      statusBarButton: statusItem.button,
      onClose: { AppState.shared.popup.reset() }
    ) {
      ContentView()
    }

    Task {
      try? await AppState.shared.history.load()
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    popover.toggle(height: AppState.shared.popup.height)
    return true
  }

  func applicationWillTerminate(_ notification: Notification) {
    if Defaults[.clearOnQuit] {
      AppState.shared.history.clear()
    }
  }

  @objc
  private func performStatusItemClick() {
    let eventType = NSApp.currentEvent?.type
    let modifierFlags = (NSApp.currentEvent?.modifierFlags ?? [])
      .union(NSEvent.modifierFlags)
      .intersection(.deviceIndependentFlagsMask)

    if eventType == .rightMouseUp || modifierFlags.contains(.control) {
      // Keep Nook active while the menu tracks, otherwise it flashes and closes.
      let wasPresented = popover.isPresented
      popover.close(restoringFocus: false)
      showStatusMenu()
      if wasPresented {
        // Give a menu action (settings, about) a moment to open its window.
        DispatchQueue.main.async {
          if !NSApp.windows.contains(where: { $0.isVisible && $0.level == .normal }) {
            self.popover.restoreFocus()
          }
        }
      }
      return
    }

    if modifierFlags.contains(.option) {
      if modifierFlags.contains(.shift) {
        Clipboard.RecordingState.toggleIgnoreNextEvent()
      } else {
        Clipboard.RecordingState.togglePause()
      }

      return
    }

    popover.toggle(height: AppState.shared.popup.height)
  }

  private func showStatusMenu() {
    if let pauseItem = statusMenu.items.first(where: { $0.action == #selector(togglePauseFromMenu) }) {
      pauseItem.state = Clipboard.RecordingState.current != .recording ? .on : .off
    }
    statusItem.menu = statusMenu
    statusItem.button?.performClick(nil)
    statusItem.menu = nil
  }

  func menuDidClose(_ menu: NSMenu) {
    if menu === statusMenu {
      statusItem.menu = nil
    }
  }

  @objc
  private func openSettingsFromMenu() {
    AppState.shared.openPreferences()
  }

  @objc
  private func togglePauseFromMenu() {
    Clipboard.RecordingState.togglePause()
  }

  @objc
  private func cleanUpCustomRangeFromMenu() {
    AppState.shared.cleanUpHistoryInDateRange()
  }

  @objc
  private func clearHistoryFromMenu() {
    AppState.shared.clearHistory()
  }

  @objc
  private func openAboutFromMenu() {
    AppState.shared.openAbout()
  }

  @objc
  private func quitFromMenu() {
    AppState.shared.quit()
  }

  private func disableUnusedGlobalHotkeys() {
    let names: [KeyboardShortcuts.Name] = [.delete, .pin, .togglePreview]
    KeyboardShortcuts.disable(names)

    NotificationCenter.default.addObserver(
      forName: Notification.Name("KeyboardShortcuts_shortcutByNameDidChange"),
      object: nil,
      queue: nil
    ) { notification in
      guard let name = notification.userInfo?["name"] as? KeyboardShortcuts.Name,
            names.contains(name) else { return }
      MainActor.assumeIsolated {
        KeyboardShortcuts.disable(name)
      }
    }
  }
}
