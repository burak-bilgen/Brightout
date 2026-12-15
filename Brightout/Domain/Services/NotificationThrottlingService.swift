import Foundation

/// Keeps notifications from repeating, without losing ones that are already planned.
///
/// The app replans every time it loads a forecast, and scheduling first removes everything pending.
/// The old throttle counted "scheduled at" times: the second load of the day removed tomorrow's
/// morning notification and then refused to schedule it again, so it never arrived. Now a plan is
/// remembered by its stable id and its fire date:
/// - planning the same id again while it is still pending is always allowed, at its original time;
/// - an id whose time has passed (it was delivered) is not sent again;
/// - other plans of the same category respect a per-day limit and a minimum gap between fire times;
/// - the same words are not sent twice on the same day.
final class NotificationThrottlingService: @unchecked Sendable {
    private let defaults: UserDefaults
    private let lock = NSLock()
    private let calendar: Calendar

    private static let minimumGap: [NotificationCategory: TimeInterval] = [
        .weatherAlert: 4 * 3600
    ]

    private static let dailyLimits: [NotificationCategory: Int] = [
        .morningBriefing: 1,
        .weatherAlert: 3
    ]

    private static let recordKey = "notif_throttle_records_v2"
    /// Records older than this are dropped.
    private static let retention: TimeInterval = 3 * 24 * 3600

    private struct Record: Codable, Equatable {
        let category: String
        let fireDate: Date
        let contentHash: String
    }

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        removeLegacyKeys()
    }

    /// The plans that may be scheduled. A plan already scheduled keeps its first fire date.
    func throttle(_ plans: [NotificationPlan], now: Date = Date()) -> [NotificationPlan] {
        lock.lock()
        defer { lock.unlock() }

        let records = loadRecords(now: now)
        var accepted: [NotificationPlan] = []

        for plan in plans {
            if let existing = records[plan.id] {
                // Already planned. Still pending: keep it, at the time first promised.
                // Already delivered: don't send it again.
                if existing.fireDate > now {
                    accepted.append(plan.firing(at: existing.fireDate))
                }
                continue
            }

            let others = records
                .filter { $0.key != plan.id && $0.value.category == plan.category.rawValue }
                .map(\.value)
                + accepted.filter { $0.category == plan.category }.map(Self.record)

            let sameDay = others.filter { calendar.isDate($0.fireDate, inSameDayAs: plan.fireDate) }
            if let limit = Self.dailyLimits[plan.category], sameDay.count >= limit { continue }
            if let gap = Self.minimumGap[plan.category],
               others.contains(where: { abs($0.fireDate.timeIntervalSince(plan.fireDate)) < gap }) { continue }
            let hash = Self.contentHash(plan)
            if sameDay.contains(where: { $0.contentHash == hash }) { continue }

            accepted.append(plan)
        }
        return accepted
    }

    /// Remembers what was scheduled. Plans already remembered keep their first fire date.
    func didSchedule(_ plans: [NotificationPlan], now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }

        var records = loadRecords(now: now)
        for plan in plans where records[plan.id] == nil {
            records[plan.id] = Self.record(plan)
        }
        save(records)
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.recordKey)
        removeLegacyKeys()
    }

    private func loadRecords(now: Date) -> [String: Record] {
        guard let data = defaults.data(forKey: Self.recordKey),
              let records = try? JSONDecoder().decode([String: Record].self, from: data) else { return [:] }
        return records.filter { now.timeIntervalSince($0.value.fireDate) < Self.retention }
    }

    private func save(_ records: [String: Record]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: Self.recordKey)
    }

    /// The first version kept one key per day and per message and never removed them.
    private func removeLegacyKeys() {
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix("notif_throttle_") && key != Self.recordKey {
            defaults.removeObject(forKey: key)
        }
    }

    /// Stable across launches (FNV-1a). `String.hashValue` changes every launch.
    private static func record(_ plan: NotificationPlan) -> Record {
        Record(category: plan.category.rawValue, fireDate: plan.fireDate, contentHash: contentHash(plan))
    }

    static func contentHash(_ plan: NotificationPlan) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(plan.category.rawValue)|\(plan.title)|\(plan.body)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}

extension NotificationPlan {
    func firing(at date: Date) -> NotificationPlan {
        NotificationPlan(
            id: id,
            category: category,
            fireDate: date,
            title: title,
            body: body,
            priority: priority,
            reason: reason
        )
    }
}
