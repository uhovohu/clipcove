import AppKit
import SwiftUI

final class DeferredFocusTextField: NSTextField {
  var allowsBecomingFirstResponder = false

  override var acceptsFirstResponder: Bool {
    allowsBecomingFirstResponder && super.acceptsFirstResponder
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height)
  }

  override func mouseDown(with event: NSEvent) {
    allowsBecomingFirstResponder = true
    super.mouseDown(with: event)
    if currentEditor() == nil {
      window?.makeFirstResponder(self)
    }
  }
}

private struct SearchTextFieldRepresentable: NSViewRepresentable {
  let placeholderKey: String
  @Binding var query: String
  let appState: AppState

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  func makeNSView(context: Context) -> DeferredFocusTextField {
    let textField = DeferredFocusTextField()
    textField.isBordered = false
    textField.drawsBackground = false
    textField.focusRingType = .none
    textField.font = .systemFont(ofSize: Popup.searchFontSize)
    textField.usesSingleLineMode = true
    textField.maximumNumberOfLines = 1
    textField.lineBreakMode = .byTruncatingTail
    textField.cell?.isScrollable = true
    textField.cell?.wraps = false
    textField.placeholderString = NSLocalizedString(placeholderKey, comment: "")
    textField.delegate = context.coordinator
    textField.setContentHuggingPriority(.defaultLow, for: .horizontal)
    textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    appState.popup.searchField = textField
    return textField
  }

  func updateNSView(_ nsView: DeferredFocusTextField, context: Context) {
    context.coordinator.parent = self
    appState.popup.searchField = nsView

    let placeholder = NSLocalizedString(placeholderKey, comment: "")
    if nsView.placeholderString != placeholder {
      nsView.placeholderString = placeholder
    }

    let isComposing = (nsView.currentEditor() as? NSTextInputClient)?.hasMarkedText() == true
    if !isComposing && nsView.stringValue != query {
      nsView.stringValue = query
    }
  }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: SearchTextFieldRepresentable

    init(_ parent: SearchTextFieldRepresentable) {
      self.parent = parent
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
      guard let textField = notification.object as? NSTextField,
            let editor = textField.currentEditor() as? NSTextView else {
        return
      }
      editor.isAutomaticSpellingCorrectionEnabled = false
      editor.isContinuousSpellCheckingEnabled = false
      editor.isAutomaticQuoteSubstitutionEnabled = false
      editor.isAutomaticDashSubstitutionEnabled = false
      editor.isAutomaticTextReplacementEnabled = false
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let textField = notification.object as? NSTextField else { return }
      if let inputClient = textField.currentEditor() as? NSTextInputClient,
         inputClient.hasMarkedText() {
        return
      }
      if parent.query != textField.stringValue {
        parent.query = textField.stringValue
      }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
      if commandSelector == #selector(NSResponder.insertNewline(_:)) {
        if textView.hasMarkedText() {
          return false
        }
        if let textField = control as? NSTextField, parent.query != textField.stringValue {
          parent.query = textField.stringValue
        }
        parent.appState.select(flags: .currentModifierFlags)
        return true
      }
      return false
    }
  }
}

struct SearchFieldView: View {
  var placeholderKey: String
  @Binding var query: String

  @Environment(AppState.self) private var appState

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: Popup.iconOptics["magnifyingglass"]!.size, weight: .regular))
        .foregroundStyle(Popup.headerIconColor)
        .offset(y: Popup.iconOptics["magnifyingglass"]!.dy)
        .accessibilityHidden(true)

      SearchTextFieldRepresentable(
        placeholderKey: placeholderKey,
        query: $query,
        appState: appState
      )
      .frame(maxWidth: .infinity)

      if !query.isEmpty {
        Button {
          clearSearch()
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("search_clear_accessibility_label"))
      }
    }
  }

  private func clearSearch() {
    if let editor = appState.popup.searchField?.currentEditor() as? NSTextView {
      editor.unmarkText()
    }
    appState.popup.searchField?.stringValue = ""
    query = ""
  }
}

#Preview {
  return List {
    SearchFieldView(placeholderKey: "search_placeholder", query: .constant(""))
    SearchFieldView(placeholderKey: "search_placeholder", query: .constant("search"))
  }
  .frame(width: 300)
  .environment(AppState.shared)
  .environment(\.locale, .init(identifier: "en"))
}
