import Defaults
import KeyboardShortcuts
import SwiftUI

private struct KeyboardShortcutHelpModifier: ViewModifier {
  // A nil name produces help text without a keyboard shortcut substitution.
  let name: KeyboardShortcuts.Name?
  let key: String
  let tableName: String
  let comment: String = ""
  let replacementKey: String

  // Use the same localized description for visual help and the accessibility label.
  private var resolvedText: Text? {
    let localized = NSLocalizedString(key, tableName: tableName, comment: comment)
    guard let name else {
      return Text(localized)
    }
    guard let shortcut = KeyboardShortcuts.Shortcut(name: name) else {
      return nil
    }
    return Text(localized.replacingOccurrences(of: "{\(replacementKey)}", with: shortcut.description))
  }

  func body(content: Content) -> some View {
    if let resolvedText {
      content
        .help(resolvedText)
        .accessibilityLabel(resolvedText)
    } else {
      content
    }
  }
}

struct ToolbarButton<Label: View>: View {
  let action: @MainActor () -> Void
  let label: () -> Label

  var body: some View {
    Button(action: action) {
      label()
    }
    .buttonStyle(.plain)
    .frame(height: 23)
  }

  func shortcutKeyHelp(
    name: KeyboardShortcuts.Name? = nil,
    key: String,
    tableName: String,
    replacementKey: String = ""
  ) -> some View {
    self.modifier(
      KeyboardShortcutHelpModifier(
        name: name,
        key: key,
        tableName: tableName,
        replacementKey: replacementKey
      )
    )
  }

}

struct ToolbarView: View {
  @State private var appState = AppState.shared

  @Namespace var unionNamespace

  enum Section: Hashable {
    case itemOptions
  }

  private var selectedItem: HistoryItemDecorator? {
    appState.navigator.leadHistoryItem
  }

  private var shouldUnpin: Bool {
    selectedItem?.isPinned == true
  }

  private var selectedImageItem: HistoryItemDecorator? {
    guard let item = selectedItem,
          item.hasImage else {
      return nil
    }

    return item
  }

  private var selectedImageText: String? {
    selectedImageItem?.extractedText
  }

  private var editItemEnabled: Bool {
    guard let item = selectedItem else { return false }
    return item.hasPlainText || item.hasRichText || item.hasImage
  }

  private var editableItem: HistoryItemDecorator? {
    guard editItemEnabled else { return nil }
    return selectedItem
  }

  var body: some View {
    HStack(spacing: Popup.headerActionButtonSpacing) {
      Spacer(minLength: 0)

      if selectedItem != nil {
        // Only for images with recognized text.
        if selectedImageText != nil {
          ToolbarButton {
            if let id = selectedImageItem?.id,
               let current = appState.history.storedItem(withID: id),
               let text = current.extractedText {
              Clipboard.shared.copyInMaccy(text)
            }
          } label: {
            HeaderIcon(name: "text.viewfinder")
          }
          .shortcutKeyHelp(key: "CopyExtractedText", tableName: "PreviewItemView")
        }

        ToolbarButton {
          if let item = editableItem {
            _ = appState.history.attachStoredItem(to: item)
            appState.editingItem = item
          }
        } label: {
          HeaderIcon(name: "square.and.pencil")
        }
        .shortcutKeyHelp(key: "EditItem", tableName: "PreviewItemView")
        .disabled(!editItemEnabled)
        .accessibilityIdentifier("edit-item")

        ToolbarButton {
          withAnimation {
            appState.togglePin()
          }
        } label: {
          if shouldUnpin {
            HeaderIcon(name: "pin.slash")
          } else {
            HeaderIcon(name: "pin")
          }
        }
        .shortcutKeyHelp(
          name: .pin,
          key: shouldUnpin ? "UnpinKey" : "PinKey",
          tableName: "PreviewItemView",
          replacementKey: "pinKey"
        )

        ToolbarButton {
          appState.deleteSelection()
        } label: {
          HeaderIcon(name: "trash")
        }
        .shortcutKeyHelp(
          name: .delete,
          key: "DeleteKey",
          tableName: "PreviewItemView",
          replacementKey: "deleteKey"
        )
      }
    }
    // Buttons follow the selection instantly; no fades while browsing the list.
    .transaction { $0.animation = nil }
    .sheet(item: $appState.editingItem, onDismiss: {
      finishEditingPinnedItem()
    }) { item in
      ItemEditorView(for: item)
    }
  }

  private func finishEditingPinnedItem() {
    appState.editingItem = nil
  }
}

// A header/toolbar symbol sized and nudged by `Popup.iconOptics`.
struct HeaderIcon: View {
  let name: String
  var color: Color = Popup.headerIconColor
  // Second palette layer, e.g. the square of "checkmark.square.fill".
  var secondaryColor: Color?

  var body: some View {
    let optics = Popup.iconOptics[name] ?? (size: 14, dy: 0)
    Image(systemName: name)
      .font(.system(size: optics.size, weight: .regular))
      .symbolRenderingMode(secondaryColor == nil ? .monochrome : .palette)
      .foregroundStyle(color, secondaryColor ?? color)
      .offset(y: optics.dy)
      .frame(width: Popup.headerButtonWidth, height: Popup.headerButtonHeight)
      .contentShape(Rectangle())
  }
}
