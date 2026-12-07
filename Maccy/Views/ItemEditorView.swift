import AppKit
import SwiftUI

struct ItemEditorView: View {
  @Environment(AppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  let itemID: UUID
  private let initialTitle: String
  private let initialIsImage: Bool

  @State private var editableTitle: String
  @State private var editableContent: LargeTextView.EditorState
  @State private var selectedPin: String?
  @State private var availablePins: [String] = []
  @State private var isTextContent: Bool
  @State private var isRichText: Bool
  @State private var isContentTooLarge: Bool

  private var currentItem: HistoryItemDecorator? {
    appState.history.storedItem(withID: itemID)
  }

  private var isImageItem: Bool {
    currentItem?.hasImage ?? initialIsImage
  }

  private var hasWarning: Bool {
    isContentTooLarge || (isRichText && editableContent.hasChanges)
  }

  private enum Field: Hashable {
    case title
    case pin
  }

  @FocusState private var focusedField: Field?

  init(for item: HistoryItemDecorator) {
    self.itemID = item.id
    let storedItem = item.storedItem ?? History.shared.attachStoredItem(to: item)
    let titleSource = storedItem?.editableTitleSource ?? item.title
    let hasImage = storedItem?.hasImageContent ?? item.hasImage
    let initialPin = (storedItem?.pin ?? item.pinKey).flatMap { $0.isEmpty ? nil : $0 }

    self.initialTitle = titleSource
    self.initialIsImage = hasImage
    self._editableTitle = State(initialValue: titleSource)
    self._editableContent = State(initialValue: LargeTextView.EditorState(text: item.previewText.string))
    self._selectedPin = State(initialValue: initialPin)

    self._isContentTooLarge = State(initialValue: item.previewText.isTruncated)

    // Content can only be edited safely as plain text.
    self._isTextContent = State(
      initialValue: item.hasPlainText && !hasImage && !item.hasFileURLs
    )
    self._isRichText = State(
      initialValue: item.hasRichText && !hasImage && !item.hasFileURLs
    )
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text("Alias", tableName: "PinsSettings")
            .frame(width: 80, alignment: .leading)

          TextField("", text: $editableTitle)
            .accessibilityLabel(Text("Alias", tableName: "PinsSettings"))
            .disabled(isImageItem)
            .focused($focusedField, equals: .title)
            .onSubmit(saveChanges)
        }

        if currentItem?.isPinned == true {
          HStack(alignment: .firstTextBaseline) {
            Text("Key", tableName: "PinsSettings")
              .frame(width: 80, alignment: .leading)

            Picker("", selection: $selectedPin) {
              if currentPin == nil || selectedPin == nil {
                Text("—").tag(nil as String?)
              }
              ForEach(uniquePins, id: \.self) { pin in
                Text(pin).tag(pin as String?)
              }
            }
            .labelsHidden()
            .accessibilityLabel(Text("Key", tableName: "PinsSettings"))
            .focused($focusedField, equals: .pin)
            .frame(maxWidth: 220, alignment: .leading)
          }
        }
      }

      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          Text("Content", tableName: "PinsSettings")
            .font(.headline)

          if hasWarning {
            Label {
              if isContentTooLarge {
                Text(NSLocalizedString(
                  "ParagraphsTooLongToEdit",
                  tableName: "PinsSettings",
                  value: "Text contains paragraphs that are too long to edit.",
                  comment: ""
                ))
              } else {
                Text("RichTextEditWarning", tableName: "PinsSettings")
              }
            } icon: {
              Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            }
          }
        }

        contentEditor
      }

      HStack {
        Spacer()
        Button(Self.cancelButtonTitle, role: .cancel) {
          dismiss()
        }
        .keyboardShortcut(.cancelAction)

        Button(Self.doneButtonTitle, action: saveChanges)
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!hasChangesToApply)
      }
    }
    .padding(16)
    .frame(minWidth: 540, minHeight: 360)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("EditItem", tableName: "PreviewItemView"))
    .onAppear {
      availablePins = appState.history.availablePins
      focusedField = isImageItem ? .pin : .title
    }
    .onExitCommand { dismiss() }
  }

  private static var cancelButtonTitle: String {
    appKitString("Cancel")
  }

  private static var doneButtonTitle: String {
    appKitString("Done")
  }

  private static func appKitString(_ key: String) -> String {
    guard let bundle = Bundle(identifier: "com.apple.AppKit") else {
      return key
    }

    return NSLocalizedString(key, bundle: bundle, value: key, comment: "")
  }

  @ViewBuilder
  private var contentEditor: some View {
    Group {
      if isTextContent || isRichText {
        LargeTextView(
          editorState: editableContent,
          isEditable: !isContentTooLarge,
          accessibilityLabel: NSLocalizedString("Content", tableName: "PinsSettings", comment: ""),
          onCancel: { dismiss() }
        )
          .disabled(isContentTooLarge)
          .padding(.horizontal, 8)
          .padding(.vertical, 6)
      } else {
        Text("ContentIsNotText", tableName: "PinsSettings")
          .foregroundStyle(.secondary)
          .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: .topLeading
          )
          .padding(12)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 180)
    .background {
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(Color(nsColor: .textBackgroundColor))
    }
    .overlay {
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
    }
    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
  }

  private var currentPin: String? {
    (currentItem?.storedItem?.pin ?? currentItem?.pinKey).flatMap { $0.isEmpty ? nil : $0 }
  }

  private var uniquePins: [String] {
    HistoryItem.sortedPins(
      Set(availablePins + [currentPin, selectedPin].compactMap { $0 }.filter { !$0.isEmpty })
    )
  }

  private var hasChangesToApply: Bool {
    guard let currentItem else { return false }
    let titleChanged = !isImageItem && editableTitle != initialTitle
    let pinChanged = currentItem.isPinned && selectedPin != currentPin
    let contentChanged = (isTextContent || isRichText) && editableContent.hasChanges
    return titleChanged || pinChanged || contentChanged
  }

  private func saveChanges() {
    guard let currentItem, hasChangesToApply else { return }

    let titleChanged = !isImageItem && editableTitle != initialTitle
    let pinChanged = currentItem.isPinned && selectedPin != currentPin
    let contentChanged = (isTextContent || isRichText) && editableContent.hasChanges

    let saved = appState.history.saveEdits(
      forItemID: itemID,
      newTitle: titleChanged ? editableTitle : nil,
      newPin: pinChanged ? selectedPin : nil,
      updatePin: pinChanged,
      newPlainTextContent: contentChanged ? editableContent.text : nil
    )

    if saved {
      dismiss()
    } else {
      NSSound.beep()
    }
  }
}
