import Foundation
import OSLog
import UserNotifications

final class UserNotificationRepository: NotificationRepository {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> NotificationAuthorizationStatus {
        let settings = await center.notificationSettings()
        return map(settings.authorizationStatus)
    }

    func requestAuthorization() async -> NotificationAuthorizationStatus {
        do {
            let options: UNAuthorizationOptions = [.alert, .sound, .badge]
            let granted = try await center.requestAuthorization(options: options)
            if granted {
                return .authorized
            }

            let settings = await center.notificationSettings()
            return map(settings.authorizationStatus)
        } catch {
            AppLogger.notifications.error("Failed to request notification authorization: \(error.localizedDescription)")
            return .denied
        }
    }

    func schedule(_ plans: [NotificationPlan]) async throws {
        await cancelPendingSmartNotifications()

        for plan in plans {
            let content = Self.content(for: plan)

            let secondsUntilFire = plan.fireDate.timeIntervalSince(Date())
            let trigger: UNNotificationTrigger
            if secondsUntilFire < 60 {
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: false)
            } else {
                let components = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute],
                    from: plan.fireDate
                )
                trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            }
            let request = UNNotificationRequest(
                identifier: NotificationIdentifierFactory.identifier(for: plan),
                content: content,
                trigger: trigger
            )

            try await center.add(request)
        }
    }

    static func content(for plan: NotificationPlan) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let titleAndBody = NotificationContentFactory.titleAndBody(for: plan)
        content.title = titleAndBody.title
        content.body = titleAndBody.body
        content.sound = .default
        content.badge = 0
        content.categoryIdentifier = plan.category.rawValue
        // Not .timeSensitive: that needs an entitlement the app does not have, and iOS ignores it without one.
        content.interruptionLevel = plan.priority >= 70 ? .active : .passive
        return content
    }

    func cancelPendingSmartNotifications() async {
        let requests = await center.pendingNotificationRequests()
        let identifiers = requests
            .map(\.identifier)
            .filter {
                $0.hasPrefix(NotificationIdentifierFactory.smartPrefix)
                    || $0.hasPrefix(NotificationIdentifierFactory.legacySmartPrefix)
            }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func map(_ status: UNAuthorizationStatus) -> NotificationAuthorizationStatus {
        switch status {
        case .authorized, .ephemeral:
            .authorized
        case .provisional:
            .provisional
        case .denied:
            .denied
        case .notDetermined:
            .notDetermined
        @unknown default:
            .denied
        }
    }
}
