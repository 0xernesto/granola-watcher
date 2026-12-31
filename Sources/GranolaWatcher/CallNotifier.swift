/// Sends the call prompt and opens a Granola note when the user requests one.
import AppKit
import UserNotifications
import os

@MainActor
final class CallNotifier: NSObject, UNUserNotificationCenterDelegate {
    private let logger = Logger()
    private let promptID = "signal-call-prompt"
    private let recordActionID = "record"
    private var center: UNUserNotificationCenter?

    func configure() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            logger.warning("Notifications are disabled outside an app bundle. Run GranolaWatcher.app.")
            return
        }

        let center = UNUserNotificationCenter.current()
        self.center = center
        center.delegate = self
        let record = UNNotificationAction(identifier: recordActionID, title: "Record", options: [.foreground])
        let category = UNNotificationCategory(
            identifier: promptID, actions: [record], intentIdentifiers: [], options: []
        )
        center.setNotificationCategories([category])
        center.requestAuthorization(options: [.alert, .sound]) { @Sendable [logger] granted, error in
            if let error {
                logger.error("Notification authorization failed. \(error.localizedDescription, privacy: .public)")
            } else if !granted {
                logger.error("Notifications denied. Enable Granola Watcher in System Settings > Notifications.")
            }
        }
    }

    func promptToRecord() {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = "Signal call active"
        content.body = "Record this call in Granola?"
        content.categoryIdentifier = promptID
        content.sound = .default
        let request = UNNotificationRequest(identifier: promptID, content: content, trigger: nil)
        center.add(request) { @Sendable [logger] error in
            if let error {
                logger.error("Could not send the Signal call prompt. \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func clearPrompt() {
        center?.removeDeliveredNotifications(withIdentifiers: [promptID])
    }

    @objc func startGranolaNote() {
        let url = URL(string: "granola://new-document?creation_source=granola-watcher")!
        if !NSWorkspace.shared.open(url) {
            logger.error("Could not open a new note. Check that Granola is installed.")
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        switch response.actionIdentifier {
        case recordActionID, UNNotificationDefaultActionIdentifier:
            await startGranolaNote()
        default:
            break
        }
    }
}
