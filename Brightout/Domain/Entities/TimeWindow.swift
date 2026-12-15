import Foundation

struct TimeWindow: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let start: Date
    let end: Date
    /// The time zone of the place this window is about. Its clock times are shown in it, so
    /// "09:00–12:00" in Yakutsk reads as Yakutsk's morning, not the phone's. Nil means the device's zone.
    let timeZoneIdentifier: String?

    init(start: Date, end: Date, id: String? = nil, timeZone: TimeZone? = nil) {
        self.start = start
        self.end = end
        self.id = id ?? "\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))"
        self.timeZoneIdentifier = timeZone.map { Self.identifier(for: $0) }
    }

    var timeZone: TimeZone {
        timeZoneIdentifier.flatMap(Self.zone(from:)) ?? .current
    }

    var shortDisplayText: String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: start))–\(formatter.string(from: end))"
    }

    /// Fixed-offset zones have no IANA name; store them as "GMT+0900" style offsets.
    private static func identifier(for zone: TimeZone) -> String {
        TimeZone(identifier: zone.identifier) != nil ? zone.identifier : "offset:\(zone.secondsFromGMT())"
    }

    private static func zone(from identifier: String) -> TimeZone? {
        if identifier.hasPrefix("offset:"), let seconds = Int(identifier.dropFirst(7)) {
            return TimeZone(secondsFromGMT: seconds)
        }
        return TimeZone(identifier: identifier)
    }

    func containsClockTime(of date: Date, calendar: Calendar) -> Bool {
        let startMinutes = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
        let endMinutes = calendar.component(.hour, from: end) * 60 + calendar.component(.minute, from: end)
        let dateMinutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)

        if startMinutes <= endMinutes {
            return dateMinutes >= startMinutes && dateMinutes < endMinutes
        }

        return dateMinutes >= startMinutes || dateMinutes < endMinutes
    }

    static func previewQuietHours() -> TimeWindow {
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: now) ?? now
        let end = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now
        return TimeWindow(start: start, end: end, id: "quiet-hours-preview")
    }

}
