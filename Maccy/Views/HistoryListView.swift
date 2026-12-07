import AppKit
import Defaults
import SwiftUI

private final class OverlayScrollerHelperView: NSView {
  var registerWithPreview = true
  private weak var observedScrollView: NSScrollView?
  private var styleObservation: NSKeyValueObservation?
  private var preferenceObserver: NSObjectProtocol?
  private var boundsObserver: NSObjectProtocol?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    attachIfNeeded()
  }

  func attachIfNeeded() {
    guard let scrollView = enclosingScrollView else { return }

    if observedScrollView !== scrollView {
      styleObservation?.invalidate()
      if let boundsObserver {
        NotificationCenter.default.removeObserver(boundsObserver)
        self.boundsObserver = nil
      }

      observedScrollView = scrollView
      if registerWithPreview {
        AppState.shared.preview.registerScrollView(scrollView)
      }

      scrollView.contentView.postsBoundsChangedNotifications = true
      boundsObserver = NotificationCenter.default.addObserver(
        forName: NSView.boundsDidChangeNotification,
        object: scrollView.contentView,
        queue: .main
      ) { [weak self, weak scrollView] _ in
        MainActor.assumeIsolated {
          AppState.shared.preview.scrollViewDidScroll()
          if let self, let scrollView {
            self.useSmallScroller(in: scrollView)
          }
        }
      }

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
    useSmallScroller(in: scrollView)
  }

  // Small system scroller (thinner knob). SwiftUI can reset it, so it is
  // re-applied on every scroll.
  fileprivate func useSmallScroller(in scrollView: NSScrollView) {
    if let scroller = scrollView.verticalScroller, scroller.controlSize != .small {
      scroller.controlSize = .small
    }
  }

  isolated deinit {
    styleObservation?.invalidate()
    if let preferenceObserver {
      NotificationCenter.default.removeObserver(preferenceObserver)
    }
    if let boundsObserver {
      NotificationCenter.default.removeObserver(boundsObserver)
    }
  }
}

private struct OverlayScrollViewConfigurator: NSViewRepresentable {
  var registerWithPreview = true

  func makeNSView(context: Context) -> OverlayScrollerHelperView {
    let view = OverlayScrollerHelperView()
    view.registerWithPreview = registerWithPreview
    return view
  }

  func updateNSView(_ nsView: OverlayScrollerHelperView, context: Context) {
    nsView.registerWithPreview = registerWithPreview
    nsView.attachIfNeeded()
  }
}

private struct HistoryRowView: View {
  let id: UUID
  let showHexColorSwatch: Bool
  let showApplicationIcons: Bool

  @Environment(AppState.self) private var appState

  var body: some View {
    if let item = appState.history.rowDecorator(for: id) {
      HistoryItemView(
        item: item,
        showHexColorSwatch: showHexColorSwatch,
        showApplicationIcons: showApplicationIcons
      )
    } else {
      Color.clear
        .frame(maxWidth: .infinity)
        .frame(height: appState.history.estimatedRowHeight(for: id))
        .id(id)
        .onAppear {
          appState.history.handleRowAppear(id: id)
        }
    }
  }
}

struct HistoryListView: View {
  @Binding var searchQuery: String

  @Environment(AppState.self) private var appState
  @Environment(ModifierFlags.self) private var modifierFlags
  @Environment(\.scenePhase) private var scenePhase

  @Default(.showHexColorSwatch) private var showHexColorSwatch
  @Default(.showApplicationIcons) private var showApplicationIcons
  @State private var pinnedContentHeight: CGFloat = 0

  private var pinnedItems: [HistoryItemDecorator] {
    appState.history.pinnedItems
  }
  private var showPinnedSeparately: Bool {
    appState.history.selectedCategory == .all
  }
  private var scrollRowIDs: [UUID] {
    showPinnedSeparately
      ? appState.history.unpinnedRowIDs
      : (pinnedItems.map(\.id) + appState.history.unpinnedRowIDs)
  }

  private var pinsVisible: Bool {
    showPinnedSeparately && !pinnedItems.isEmpty
  }

  private var topPadding: CGFloat {
    return Popup.verticalPadding
  }

  private func maxPinnedHeight(
    historyEmpty: Bool,
    scrollTopPadding: CGFloat,
    scrollBottomPadding: CGFloat
  ) -> CGFloat {
    PopoverLayout.maxPinnedHeight(
      headerHeight: appState.popup.headerHeight,
      categoryHeight: appState.popup.categoryHeight,
      historyEmpty: historyEmpty,
      scrollTopPadding: scrollTopPadding,
      scrollBottomPadding: scrollBottomPadding
    )
  }

  private func topSeparator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.top, Popup.verticalSeparatorPadding)
  }

  var body: some View {
    let topPinsVisible = pinsVisible
    let historyEmpty = scrollRowIDs.isEmpty
    let topSeparatorVisible = !historyEmpty && topPinsVisible
    let scrollTopPadding = topSeparatorVisible ? Popup.verticalSeparatorPadding : topPadding
    let scrollBottomPadding = Popup.verticalPadding
    let pinnedMaxHeight = maxPinnedHeight(
      historyEmpty: historyEmpty,
      scrollTopPadding: scrollTopPadding,
      scrollBottomPadding: scrollBottomPadding
    )
    let estimatedMinPinnedHeight = appState.history.estimatedPinnedHeight(maxHeight: pinnedMaxHeight + 1)
    let shouldScrollPins = topPinsVisible
      && (pinnedContentHeight > pinnedMaxHeight || estimatedMinPinnedHeight > pinnedMaxHeight)

    VStack(spacing: 0) {
      if topPinsVisible {
        if shouldScrollPins {
          ScrollView {
            ScrollViewReader { proxy in
              PinsView(
                items: pinnedItems,
                showHexColorSwatch: showHexColorSwatch,
                showApplicationIcons: showApplicationIcons
              )
              .padding(.horizontal, Popup.horizontalPadding)
              .background(OverlayScrollViewConfigurator(registerWithPreview: false))
              .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                pinnedContentHeight = height
              }
              .task(id: appState.navigator.scrollTarget) {
                guard let target = appState.navigator.scrollTarget,
                      pinnedItems.contains(where: { $0.id == target }) else {
                  return
                }

                try? await Task.sleep(for: .milliseconds(10))
                guard !Task.isCancelled else { return }

                if let selection = appState.navigator.scrollTarget,
                   pinnedItems.contains(where: { $0.id == selection }) {
                  proxy.scrollTo(selection)
                  appState.navigator.scrollTarget = nil
                }
              }
            }
          }
          .frame(height: pinnedMaxHeight)
        } else {
          PinsView(
            items: pinnedItems,
            showHexColorSwatch: showHexColorSwatch,
            showApplicationIcons: showApplicationIcons
          )
          .padding(.horizontal, Popup.horizontalPadding)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            pinnedContentHeight = height
          }
        }
      }

      if topSeparatorVisible {
        topSeparator()
      }
    }
    .padding(.top, topSeparatorVisible ? topPadding : 0)
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
      appState.popup.updateExtraTopHeight(newHeight)
    }
    .onChange(of: topPinsVisible) { _, isVisible in
      if !isVisible {
        pinnedContentHeight = 0
      }
    }
    .onChange(of: pinnedItems.isEmpty) { _, isEmpty in
      if isEmpty {
        pinnedContentHeight = 0
      }
    }

    ScrollView {
      ScrollViewReader { proxy in
        LazyVStack(spacing: 0) {
          ForEach(scrollRowIDs, id: \.self) { rowID in
            HistoryRowView(
              id: rowID,
              showHexColorSwatch: showHexColorSwatch,
              showApplicationIcons: showApplicationIcons
            )
          }
        }
        .padding(.horizontal, Popup.horizontalPadding)
        .padding(.top, scrollTopPadding)
        .padding(.bottom, scrollBottomPadding)
        .background(OverlayScrollViewConfigurator())
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
          appState.popup.updateMeasuredListHeight(newHeight)
        }
        .task(id: appState.navigator.scrollTarget) {
          guard let target = appState.navigator.scrollTarget else { return }
          if shouldScrollPins && pinnedItems.contains(where: { $0.id == target }) {
            return
          }

          try? await Task.sleep(for: .milliseconds(10))
          guard !Task.isCancelled else { return }

          if let selection = appState.navigator.scrollTarget {
            if !shouldScrollPins || !pinnedItems.contains(where: { $0.id == selection }) {
              proxy.scrollTo(selection)
              appState.navigator.scrollTarget = nil
            }
          }
        }
        .onChange(of: scenePhase, initial: true) {
          if scenePhase == .active {
            let initialItem = appState.history.firstUnpinnedItem ?? appState.history.firstPinnedItem
            appState.navigator.isKeyboardNavigating = true
            appState.navigator.select(item: initialItem)
            appState.preview.enableAutoOpen()
            appState.preview.resetAutoOpenSuppression()
            if let initialItem {
              appState.preview.scheduleAutoOpen(for: initialItem.id)
            }
          } else {
            modifierFlags.flags = []
            appState.navigator.isKeyboardNavigating = true
            appState.preview.cancelAutoOpen()
          }
        }
      }
      .contentMargins(.top, scrollTopPadding, for: .scrollIndicators)
      .contentMargins(.bottom, scrollBottomPadding, for: .scrollIndicators)
    }
    .accessibilityIdentifier("history-scroll-view")
  }
}
