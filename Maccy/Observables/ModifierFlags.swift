import AppKit.NSEvent
import Defaults
import Observation

@Observable
class ModifierFlags {
  var flags: NSEvent.ModifierFlags = []

  @ObservationIgnored
  private var eventsMonitor: Any?

  init() {
    eventsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      self?.flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
      return event
    }
  }

  isolated deinit {
    if let eventsMonitor {
      NSEvent.removeMonitor(eventsMonitor)
      self.eventsMonitor = nil
    }
  }
}
