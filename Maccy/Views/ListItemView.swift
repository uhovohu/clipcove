import AppKit
import Defaults
import SwiftUI

private final class PreviewRowAnchorView: NSView {
  var selectionId: UUID

  init(selectionId: UUID) {
    self.selectionId = selectionId
    super.init(frame: .zero)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    notifyAnchorChange()
  }

  override func setFrameOrigin(_ newOrigin: NSPoint) {
    super.setFrameOrigin(newOrigin)
    notifyAnchorChange()
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    notifyAnchorChange()
  }

  override func layout() {
    super.layout()
    notifyAnchorChange()
  }

  private func notifyAnchorChange() {
    if window != nil {
      AppState.shared.preview.registerSelectedRowView(self, selectionId: selectionId)
    } else {
      AppState.shared.preview.unregisterSelectedRowView(self)
    }
  }
}

private struct PreviewRowAnchorRepresentable: NSViewRepresentable {
  let selectionId: UUID

  func makeNSView(context: Context) -> PreviewRowAnchorView {
    PreviewRowAnchorView(selectionId: selectionId)
  }

  func updateNSView(_ nsView: PreviewRowAnchorView, context: Context) {
    if nsView.selectionId != selectionId {
      nsView.selectionId = selectionId
    }
    if nsView.window != nil {
      AppState.shared.preview.registerSelectedRowView(nsView, selectionId: selectionId)
    }
  }
}

private struct MultiSelectBadge: View {
  let order: Int?

  var body: some View {
    ZStack {
      if let order {
        Circle()
          .fill(Color.secondary.opacity(0.2))
        Circle()
          .strokeBorder(Color.secondary, lineWidth: 1)
        Text("\(order)")
          .font(.system(size: order >= 10 ? 6.5 : 8, weight: .semibold).monospacedDigit())
          .tracking(order >= 10 ? -0.4 : 0)
          .foregroundStyle(.secondary)
          .minimumScaleFactor(0.5)
          .lineLimit(1)
      } else {
        Circle()
          .strokeBorder(Color.secondary, lineWidth: 1)
      }
    }
    .frame(width: 13, height: 13)
    .accessibilityHidden(true)
  }
}

struct ListItemView<Title: View, ID: Hashable>: View {
  var id: ID
  var selectionId: UUID
  var appIcon: ApplicationImage?
  var image: NSImage?
  var accessoryImage: NSImage?
  var attributedTitle: AttributedString?
  var shortcuts: [KeyShortcut]
  var isSelected: Bool
  var isMultiSelecting: Bool = false
  var canMultiSelect: Bool = true
  var multiSelectOrder: Int?
  var help: LocalizedStringKey?
  // Complete description used when the row's visual content is hidden from accessibility.
  var accessibilityLabel: String = ""
  @ViewBuilder var title: () -> Title

  @Default(.showApplicationIcons) private var showIcons
  @Environment(AppState.self) private var appState
  @Environment(ModifierFlags.self) private var modifierFlags

  private var isPreviewAnchorRow: Bool {
    isSelected && selectionId == appState.navigator.leadSelection
  }

  var body: some View {
    HStack(spacing: 0) {
      if isMultiSelecting {
        MultiSelectBadge(order: multiSelectOrder)
          .padding(.leading, Popup.itemHorizontalPadding)
      }

      if showIcons, let appIcon {
        VStack {
          Spacer(minLength: 0)
          AppImageView(appImage: appIcon, size: NSSize(width: 15, height: 15))
          Spacer(minLength: 0)
        }
        .padding(.leading, 4)
        .padding(.vertical, 5)
      }

      Spacer()
        .frame(width: showIcons ? 5 : Popup.itemHorizontalPadding)

      if let accessoryImage {
        Image(nsImage: accessoryImage)
          .accessibilityIdentifier("copy-history-item")
          .accessibilityHidden(true)
          .padding(.trailing, 5)
          .padding(.vertical, 5)
      }

      if let image {
        Image(nsImage: image)
          .resizable()
          .scaledToFill()
          .frame(width: Popup.thumbnailSize, height: Popup.thumbnailSize)
          .clipShape(RoundedRectangle(cornerRadius: Popup.thumbnailCornerRadius, style: .continuous))
          .accessibilityIdentifier("copy-history-item")
          .accessibilityHidden(true)
          .padding(.trailing, 5)
          .padding(.vertical, Popup.thumbnailVerticalPadding)
      } else {
        ListItemTitleView(attributedTitle: attributedTitle, title: title)
          .accessibilityHidden(true)
          .padding(.trailing, 5)
      }

      Spacer()

      HStack(spacing: 5) {
        if !shortcuts.isEmpty {
          ZStack(alignment: .trailing) {
            ForEach(shortcuts) { shortcut in
              let visible = shortcut.isVisible(shortcuts, modifierFlags.flags)
              KeyboardShortcutView(shortcut: shortcut)
                .opacity(visible ? 1 : 0)
                .accessibilityHidden(true)
                .frame(width: visible ? nil : 0)
            }
          }
        }
      }
      .padding(.trailing, Popup.itemHorizontalPadding)
    }
    .opacity(isMultiSelecting && !canMultiSelect ? 0.4 : 1)
    .frame(minHeight: Popup.itemHeight)
    .id(id)
    .frame(maxWidth: .infinity, alignment: .leading)
    .foregroundStyle(.primary)
    // macOS 26 broke hovering if no background is present.
    // The slight opcaity white background is a workaround
    .background(
      isSelected ? Popup.selectionColor : .white.opacity(0.001),
      in: .rect(cornerRadius: Popup.cornerRadius, style: .continuous)
    )
    .background(alignment: .leading) {
      if isPreviewAnchorRow {
        // Zero-width strip: the preview only needs the row's vertical position,
        // and an NSView over the row would swallow the click on it.
        PreviewRowAnchorRepresentable(selectionId: selectionId)
          .frame(width: 0)
          .allowsHitTesting(false)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(accessibilityLabel))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .hoverSelectionId(selectionId)
    .help(help ?? "")
  }
}
