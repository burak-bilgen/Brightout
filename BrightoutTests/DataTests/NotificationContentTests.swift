@testable import Brightout
import Foundation
import Testing
import UserNotifications

struct NotificationContentTests {
    private func plan(priority: Int) -> NotificationPlan {
        NotificationPlan(
            id: "alert.rain.10",
            category: .weatherAlert,
            fireDate: .now,
            title: "Rain",
            body: "Rain from 10:00",
            priority: priority,
            reason: "test"
        )
    }

    @Test("Important alerts break through as .active, never the .timeSensitive the app has no entitlement for")
    func importantAlertsAreActive() {
        let content = UserNotificationRepository.content(for: plan(priority: 90))
        #expect(content.interruptionLevel == .active)
        #expect(content.categoryIdentifier == NotificationCategory.weatherAlert.rawValue)
    }

    @Test("Low-priority notes arrive quietly")
    func lowPriorityIsPassive() {
        #expect(UserNotificationRepository.content(for: plan(priority: 40)).interruptionLevel == .passive)
    }

    @Test("The app's entitlements don't claim time-sensitive notifications")
    func noTimeSensitiveEntitlement() throws {
        let entitlements = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Brightout/Brightout.entitlements")
        let text = try String(contentsOf: entitlements, encoding: .utf8)
        #expect(!text.contains("time-sensitive"))
    }
}
