import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// The Live Activity for a trip in progress. Text arrives already localized by the app,
/// so the widget extension stays free of the app's string catalog.
public struct JourneyActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        /// "go", "wait" or "skip": picks the accent colour.
        public var signal: String
        public var headline: String
        public var detail: String?
        public var symbolName: String
        public var arrival: Date
        public var score: Int

        public init(signal: String, headline: String, detail: String?, symbolName: String, arrival: Date, score: Int) {
            self.signal = signal
            self.headline = headline
            self.detail = detail
            self.symbolName = symbolName
            self.arrival = arrival
            self.score = score
        }
    }

    public var destinationName: String
    public var modeRaw: String
    /// The app's own language ("en", "tr"), so the countdown matches the rest of the text
    /// even when it differs from the phone's language. Absent on trips started by older builds.
    public var languageCode: String?

    public init(destinationName: String, modeRaw: String, languageCode: String? = nil) {
        self.destinationName = destinationName
        self.modeRaw = modeRaw
        self.languageCode = languageCode
    }
}
#endif
