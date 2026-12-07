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
      ) { _ in
        MainActor.assumeIsolated {
          AppState.shared.preview.scrollViewDidScroll()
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
  @State private var measuredListHeight: CGFloat = 0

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
    let headerHeight = appState.popup.headerHeight > 0 ? appState.popup.headerHeight : Popup.headerHeight
    let availableBody = max(Popup.itemHeight * 3, Popup.maxHeight - headerHeight - appState.popup.categoryHeight)
    if historyEmpty {
      return availableBody
    }
    let separatorOverhead = topPadding + Popup.verticalSeparatorPadding + 1
    let minUnpinnedHeight = 3 * Popup.itemHeight + scrollTopPadding + scrollBottomPadding
    let halfBody = floor((availableBody - separatorOverhead) * 0.5)
    return max(
      Popup.itemHeight * 3,
      min(halfBody, availableBody - separatorOverhead - minUnpinnedHeight)
    )
  }

  private func topSeparator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.top, Popup.verticalSeparatorPadding)
  }

  private func effectiveListHeight(
    measured: CGFloat,
    scrollTopPadding: CGFloat,
    scrollBottomPadding: CGFloat
  ) -> CGFloat {
    let exactHeight = appState.history.estimatedScrollListHeight(
      rowIDs: scrollRowIDs,
      topPadding: scrollTopPadding,
      bottomPadding: scrollBottomPadding,
      maxHeight: Popup.maxHeight
    )
    return max(measured, exactHeight)
  }

  private func syncPopupHeightIfNeeded(
    measured: CGFloat,
    scrollTopPadding: CGFloat,
    scrollBottomPadding: CGFloat,
    force: Bool = false
  ) {
    guard appState.popup.headerHeight > 0 else { return }
    let height = effectiveListHeight(
      measured: measured,
      scrollTopPadding: scrollTopPadding,
      scrollBottomPadding: scrollBottomPadding
    )
    if force || appState.popup.needsResize {
      appState.popup.resize(height: height)
      return
    }
    guard appState.popup.isPresented else { return }
    let targetHeight = appState.popup.preferredHeight(for: appState.popup.suitableHeight(for: height))
    let currentHeight = appState.appDelegate?.popover.contentHeight ?? 0
    if abs(targetHeight - currentHeight) >= 0.5 {
      appState.popup.resize(height: height)
    }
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
    .readHeight(appState, into: \.popup.extraTopHeight)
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
    .onChange(of: appState.popup.extraTopHeight) {
      appState.popup.needsResize = true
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
          measuredListHeight = newHeight
          syncPopupHeightIfNeeded(
            measured: newHeight,
            scrollTopPadding: scrollTopPadding,
            scrollBottomPadding: scrollBottomPadding
          )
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
        .onChange(of: appState.popup.headerHeight) {
          syncPopupHeightIfNeeded(
            measured: measuredListHeight,
            scrollTopPadding: scrollTopPadding,
            scrollBottomPadding: scrollBottomPadding
          )
        }
        .onChange(of: appState.popup.categoryHeight) {
          syncPopupHeightIfNeeded(
            measured: measuredListHeight,
            scrollTopPadding: scrollTopPadding,
            scrollBottomPadding: scrollBottomPadding
          )
        }
        .onChange(of: appState.popup.extraTopHeight) {
          syncPopupHeightIfNeeded(
            measured: measuredListHeight,
            scrollTopPadding: scrollTopPadding,
            scrollBottomPadding: scrollBottomPadding
          )
        }
        .task(id: appState.popup.needsResize) {
          try? await Task.sleep(for: .milliseconds(10))
          guard !Task.isCancelled else { return }

          if appState.popup.needsResize {
            syncPopupHeightIfNeeded(
              measured: measuredListHeight,
              scrollTopPadding: scrollTopPadding,
              scrollBottomPadding: scrollBottomPadding,
              force: true
            )
          }
        }
      }
      .contentMargins(.top, scrollTopPadding, for: .scrollIndicators)
      .contentMargins(.bottom, scrollBottomPadding, for: .scrollIndicators)
    }
    .accessibilityIdentifier("history-scroll-view")
  }
}
