import AppKit
import UserNotifications

class Notifier {
  nonisolated private static var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

  nonisolated static func authorize() {
    center.requestAuthorization(options: [.alert, .sound]) { _, error in
      if error != nil {
        NSLog("Failed to authorize notifications: \(String(describing: error))")
      }
    }
  }

  static func notify(sound: NSSound?) {
    center.getNotificationSettings { settings in
      if settings.authorizationStatus == .notDetermined {
        authorize()
        return
      }

      guard (settings.authorizationStatus == .authorized) ||
            (settings.authorizationStatus == .provisional) else { return }

      let isAlertEnabled = settings.alertSetting == .enabled
      let isSoundEnabled = settings.soundSetting == .enabled

      let content = UNMutableNotificationContent()
      if isAlertEnabled {
        content.body = NSLocalizedString("notification_copied", comment: "")
      }

      let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
      center.add(request) { error in
        if error != nil {
          NSLog("Failed to deliver notification: \(String(describing: error))")
        } else {
          if isSoundEnabled {
            sound?.play()
          }
        }
      }
    }
  }
}
