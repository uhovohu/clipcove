import SwiftUI

enum AsyncViewState<T> {
  // Nothing shown yet; becomes .loading only if the first load is slow.
  case pending
  case loading
  case failed
  case loaded(T)
}

struct AsyncView<Value, Content: View, Placeholder: View>: View {
  let id: AnyHashable?
  let operation: () async throws -> Value
  @ViewBuilder var content: (Value) -> Content
  @ViewBuilder var placeholder: () -> Placeholder

  @State private var viewState = AsyncViewState<Value>.pending

  init(
    id: AnyHashable? = nil,
    operation: @escaping () async throws -> Value,
    @ViewBuilder content: @escaping (Value) -> Content,
    @ViewBuilder placeholder: @escaping () -> Placeholder
  ) {
    self.id = id
    self.operation = operation
    self.content = content
    self.placeholder = placeholder
  }

  var body: some View {
    Group {
      switch viewState {
      case .pending:
        Color.clear
      case .loading, .failed:
        placeholder()
      case .loaded(let value):
        content(value)
      }
    }
    // Switching to another value keeps showing the previous result until the
    // new one is ready; the placeholder only appears if loading takes longer
    // than 150 ms. Resetting to the placeholder right away made the preview
    // image flash on every selection change.
    .task(id: id) {
      let showPlaceholder = Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(150))
        if !Task.isCancelled {
          viewState = .loading
        }
      }
      defer { showPlaceholder.cancel() }
      do {
        let result = try await operation()
        try Task.checkCancellation()
        viewState = .loaded(result)
      } catch is CancellationError {
      } catch {
        viewState = .failed
      }
    }
  }
}
