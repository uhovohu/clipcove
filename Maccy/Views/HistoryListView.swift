import AppKit
import Defaults
import SwiftUI

private final class OverlayScrollerHelperView: NSView {
  private weak var observedScrollView: NSScrollView?
  private var styleObservation: NSKeyValueObservation?
  private var preferenceObserver: NSObjectProtocol?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    attachIfNeeded()
  }

  func attachIfNeeded() {
    guard let scrollView = enclosingScrollView else { return }

    if observedScrollView !== scrollView {
      styleObservation?.invalidate()
      observedScrollView = scrollView
      styleObservation = scrollView.observe(\.scrollerStyle, options: [.new]) { scrollView, _ in
        MainActor.assumeIsolated {
          if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
          }
        }
      }
    }

    if preferenceObserver == nil {
      preferenceObserver = NotificationCenter.default.addObserver(
        forName: NSScroller.preferredScrollerStyleDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            guard let self, let scrollView = self.observedScrollView ?? self.enclosingScrollView else { return }
            self.enforceOverlay(on: scrollView)
          }
        }
      }
    }

    enforceOverlay(on: scrollView)
  }

  private func enforceOverlay(on scrollView: NSScrollView) {
    if scrollView.scrollerStyle != .overlay {
      scrollView.scrollerStyle = .overlay
    }
    scrollView.autohidesScrollers = true
  }

  isolated deinit {
    styleObservation?.invalidate()
    if let preferenceObserver {
      NotificationCenter.default.removeObserver(preferenceObserver)
    }
  }
}

private struct OverlayScrollViewConfigurator: NSViewRepresentable {
  func makeNSView(context: Context) -> OverlayScrollerHelperView {
    OverlayScrollerHelperView()
  }

  func updateNSView(_ nsView: OverlayScrollerHelperView, context: Context) {
    nsView.attachIfNeeded()
  }
}

struct HistoryListView: View {
  @Binding var searchQuery: String
  @FocusState.Binding var searchFocused: Bool

  @Environment(AppState.self) private var appState
  @Environment(ModifierFlags.self) private var modifierFlags
  @Environment(\.scenePhase) private var scenePhase

  @Default(.pinTo) private var pinTo
  @Default(.previewDelay) private var previewDelay
  @Default(.showFooter) private var showFooter

  private var pinnedItems: [HistoryItemDecorator] {
    appState.history.pinnedItems
  }
  private var unpinnedItems: [HistoryItemDecorator] {
    appState.history.unpinnedItems
  }
  private var showPinnedSeparately: Bool {
    appState.history.selectedCategory == .all
  }
  private var scrollItems: [HistoryItemDecorator] {
    showPinnedSeparately ? unpinnedItems : Array(appState.history.items)
  }

  private var pinsVisible: Bool {
    showPinnedSeparately && !pinnedItems.isEmpty
  }

  private var pasteStackVisible: Bool {
    if let stack = appState.history.pasteStack,
       !stack.items.isEmpty {
      return true
    }
    return false
  }

  private var topPadding: CGFloat {
    return Popup.verticalPadding
  }

  private var bottomPadding: CGFloat {
    return showFooter
      ? Popup.verticalSeparatorPadding
      : Popup.verticalPadding
  }

  private func topSeparator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.top, Popup.verticalSeparatorPadding)
  }

  @ViewBuilder
  private func bottomSeparator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.bottom, Popup.verticalSeparatorPadding)
  }

  @ViewBuilder
  private func separator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.vertical, Popup.verticalSeparatorPadding)
  }

  var body: some View {
    let topPinsVisible = pinTo == .top && pinsVisible
    let bottomPinsVisible = pinTo == .bottom && pinsVisible
    let historyEmpty = scrollItems.isEmpty
    let topSeparatorVisible = !historyEmpty && (topPinsVisible || pasteStackVisible)
    let bottomSeparatorVisible = !historyEmpty && bottomPinsVisible
    let scrollTopPadding = topSeparatorVisible ? Popup.verticalSeparatorPadding : topPadding
    let scrollBottomPadding = bottomSeparatorVisible ? Popup.verticalSeparatorPadding : bottomPadding

    VStack(spacing: 0) {
      if let stack = appState.history.pasteStack,
         !stack.items.isEmpty {
        PasteStackView(stack: stack)
          .padding(.horizontal, Popup.horizontalPadding)

        if topPinsVisible {
          separator()
        }
      }

      if topPinsVisible {
        PinsView(items: pinnedItems)
          .padding(.horizontal, Popup.horizontalPadding)
      }

      if topSeparatorVisible {
        topSeparator()
      } else if showFooter && historyEmpty {
        Spacer()
          .frame(height: Popup.verticalSeparatorPadding)
      }
    }
    .padding(.top, topSeparatorVisible ? topPadding : 0)
    .readHeight(appState, into: \.popup.extraTopHeight)

    ScrollView {
      ScrollViewReader { proxy in
        MultipleSelectionListView(items: scrollItems) { previous, item, next, index in
          HistoryItemView(item: item, previous: previous, next: next, index: index)
        }
        .padding(.horizontal, Popup.horizontalPadding)
        .padding(.top, scrollTopPadding)
        .padding(.bottom, scrollBottomPadding)
        .background(OverlayScrollViewConfigurator())
        .task(id: appState.navigator.scrollTarget) {
          guard appState.navigator.scrollTarget != nil else { return }

          try? await Task.sleep(for: .milliseconds(10))
          guard !Task.isCancelled else { return }

          if let selection = appState.navigator.scrollTarget {
            proxy.scrollTo(selection)
            appState.navigator.scrollTarget = nil
          }
        }
        .onChange(of: scenePhase, initial: true) {
          if scenePhase == .active {
            searchFocused = true
            appState.navigator.isKeyboardNavigating = true
            appState.navigator.select(item: appState.history.firstUnpinnedItem ?? appState.history.firstPinnedItem)
            appState.preview.enableAutoOpen()
            appState.preview.resetAutoOpenSuppression()
            appState.preview.startAutoOpen()
          } else {
            modifierFlags.flags = []
            appState.navigator.isKeyboardNavigating = true
            appState.preview.cancelAutoOpen()
          }
        }
        // Calculate the total height inside a scroll view.
        .background {
          GeometryReader { geo in
            Color.clear
              .task(id: appState.popup.needsResize) {
                try? await Task.sleep(for: .milliseconds(10))
                guard !Task.isCancelled else { return }

                if appState.popup.needsResize {
                  appState.popup.resize(height: geo.size.height)
                }
              }
          }
        }
      }
      .contentMargins(.top, scrollTopPadding, for: .scrollIndicators)
      .contentMargins(.bottom, scrollBottomPadding, for: .scrollIndicators)
    }
    .accessibilityIdentifier("history-scroll-view")

    VStack(spacing: 0) {
      if bottomSeparatorVisible {
        bottomSeparator()
      }

      if bottomPinsVisible {
        PinsView(items: pinnedItems)
          .padding(.horizontal, Popup.horizontalPadding)
      }
    }
    .padding(.bottom, bottomPinsVisible ? bottomPadding : 0)
    .readHeight(appState, into: \.popup.extraBottomHeight)
  }
}
