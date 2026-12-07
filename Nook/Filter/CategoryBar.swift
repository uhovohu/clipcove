import AppKit
import Defaults
import SwiftUI

private struct CategoryWheelScrollMonitor: NSViewRepresentable {
  let onScroll: (CGFloat, Bool) -> Void

  func makeNSView(context: Context) -> MonitorView {
    let view = MonitorView()
    view.onScroll = onScroll
    return view
  }

  func updateNSView(_ nsView: MonitorView, context: Context) {
    nsView.onScroll = onScroll
  }

  final class MonitorView: NSView {
    var onScroll: ((CGFloat, Bool) -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil {
        installMonitorIfNeeded()
      } else {
        removeMonitor()
      }
    }

    isolated deinit {
      removeMonitor()
    }

    private func installMonitorIfNeeded() {
      guard monitor == nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
        guard let self,
              let window = self.window,
              event.window === window else {
          return event
        }
        let location = self.convert(event.locationInWindow, from: nil)
        guard self.bounds.contains(location) else {
          return event
        }
        let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
          ? event.scrollingDeltaY
          : event.scrollingDeltaX
        if delta != 0 {
          self.onScroll?(delta, event.hasPreciseScrollingDeltas)
        }
        return nil
      }
    }

    private func removeMonitor() {
      guard let monitor else { return }
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
  }
}

struct CategoryBar: View {
  @Binding var selectedCategory: HistoryCategory
  @Default(.showCategories) private var showCategories
  @Default(.visibleCategories) private var visibleCategories
  @Environment(AppState.self) private var appState

  @State private var scrollOffset: CGFloat = 0
  @State private var containerWidth: CGFloat = 0
  @State private var contentWidth: CGFloat = 0

  private var displayedCategories: [HistoryCategory] {
    HistoryCategory.displayedCategories(
      showCategories: showCategories,
      visibleCategories: visibleCategories
    )
  }

  private var maxScrollOffset: CGFloat {
    max(0, contentWidth - containerWidth)
  }

  private func clampScrollOffset() {
    let clamped = min(max(scrollOffset, 0), maxScrollOffset)
    if clamped != scrollOffset {
      scrollOffset = clamped
    }
  }

  private func handleScroll(delta: CGFloat, isPrecise: Bool) {
    guard maxScrollOffset > 0 else { return }
    let step = isPrecise ? delta : delta * Popup.categoryScrollWheelStep
    let nextOffset = min(max(scrollOffset - step, 0), maxScrollOffset)
    guard nextOffset != scrollOffset else { return }
    if isPrecise {
      scrollOffset = nextOffset
    } else {
      withAnimation(.easeOut(duration: Popup.categoryScrollAnimationDuration)) {
        scrollOffset = nextOffset
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      if !displayedCategories.isEmpty {
        Color.clear
          .frame(height: Popup.categoryBarHeight)
          .overlay(alignment: .leading) {
            HStack(spacing: Popup.categoryPillSpacing) {
              ForEach(displayedCategories) { category in
                let isSelected = selectedCategory == category
                Button {
                  selectedCategory = category
                } label: {
                  Text(category.titleKey)
                    .font(.system(size: Popup.categoryFontSize, weight: .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                    .fixedSize()
                    .padding(.horizontal, Popup.categoryPillHorizontalPadding)
                    .frame(height: Popup.categoryPillHeight)
                    .background(
                      Capsule()
                        .fill(isSelected ? Color.primary.opacity(0.09) : Color.clear)
                    )
                    .overlay(
                      Capsule()
                        .strokeBorder(
                          Color.primary.opacity(isSelected ? 0.22 : 0.14),
                          lineWidth: 1
                        )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.horizontal, Popup.categoryHorizontalPadding)
            .fixedSize(horizontal: true, vertical: false)
            .offset(x: -scrollOffset)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
              contentWidth = width
              clampScrollOffset()
            }
          }
          .clipShape(Rectangle())
          .background(
            CategoryWheelScrollMonitor { delta, isPrecise in
              handleScroll(delta: delta, isPrecise: isPrecise)
            }
          )
          .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
            containerWidth = width
            clampScrollOffset()
          }

        Divider()
      }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
      appState.popup.updateCategoryHeight(newHeight)
    }
  }
}
