import AppKit
import UserNotifications

/// Permission is asked for with the first notification, when it’s clear what it is for.
enum Notifier {
    private static let responder = NotificationResponder()

    /// `open` gets the container a clicked notification is about.
    static func handleClicks(_ open: @escaping @MainActor (String?) -> Void) {
        responder.open = open
        UNUserNotificationCenter.current().delegate = responder
    }

    static func post(title: String, body: String, containerID: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let containerID { content.userInfo = [NotificationResponder.containerKey: containerID] }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(request)
        }
    }
}

private final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let containerKey = "containerID"
    var open: @MainActor (String?) -> Void = { _ in }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let containerID = response.notification.request.content.userInfo[Self.containerKey] as? String
        await open(containerID)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
