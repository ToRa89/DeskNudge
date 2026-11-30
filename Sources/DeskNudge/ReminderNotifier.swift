import Foundation
import os
import UserNotifications

/// Posts the stand-up reminder as a macOS notification with "Fahren" and "Später" buttons.
@MainActor
final class ReminderNotifier: NSObject, UNUserNotificationCenterDelegate {
    enum Response { case move, later, open }

    private static let categoryID = "desknudge.reminder"
    private static let moveActionID = "desknudge.move"
    private static let laterActionID = "desknudge.later"
    private static let requestID = "desknudge.reminder.current"

    var onResponse: ((Response) -> Void)?

    private let center = UNUserNotificationCenter.current()
    private let log = Logger(subsystem: "local.desknudge", category: "reminder")

    override init() {
        super.init()
        center.delegate = self
        let move = UNNotificationAction(identifier: Self.moveActionID, title: "Fahren", options: [])
        let later = UNNotificationAction(identifier: Self.laterActionID, title: "Später", options: [])
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [move, later],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])
    }

    /// Returns false when notifications are not allowed or posting failed, so the caller can fall back to the panel.
    func post(title: String, body: String) async -> Bool {
        guard await isAllowed() else { return false }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = Self.categoryID
        let request = UNNotificationRequest(identifier: Self.requestID, content: content, trigger: nil)
        do {
            try await center.add(request)
            return true
        } catch {
            log.error("notification failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func remove() {
        center.removeDeliveredNotifications(withIdentifiers: [Self.requestID])
        center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
    }

    private func isAllowed() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                log.error("authorization failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        default:
            return false
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let mapped: Response
        switch response.actionIdentifier {
        case Self.moveActionID: mapped = .move
        case Self.laterActionID, UNNotificationDismissActionIdentifier: mapped = .later
        default: mapped = .open
        }
        Task { @MainActor in
            self.onResponse?(mapped)
            completionHandler()
        }
    }
}
