import Foundation
import OSLog
import UIKit

enum FeedbackService {

    /// Feedback goes out as an email from the user's own mail app. No server of ours or anyone else's sits in between.
    static let supportAddress = "burakbilgencontact@gmail.com"

    enum FeedbackType: String, CaseIterable, Sendable {
        case bugReport
        case featureRequest
        case generalFeedback

        var displayTitle: String {
            switch self {
            case .bugReport: return L10n.text("feedback_type_bug")
            case .featureRequest: return L10n.text("feedback_type_feature")
            case .generalFeedback: return L10n.text("feedback_type_general")
            }
        }
    }

    struct Draft: Identifiable, Sendable {
        let id = UUID()
        let subject: String
        let body: String
        let screenshot: Data?

        /// A `mailto:` link for when Mail has no account set up. It cannot carry the screenshot.
        var mailtoURL: URL? {
            var components = URLComponents()
            components.scheme = "mailto"
            components.path = FeedbackService.supportAddress
            components.queryItems = [
                URLQueryItem(name: "subject", value: subject),
                URLQueryItem(name: "body", value: body)
            ]
            return components.url
        }
    }

    private static let maxScreenshotSize = 10 * 1024 * 1024

    static func draft(type: FeedbackType, title: String, message: String, screenshotData: Data? = nil) -> Draft {
        let subject = "[Brightout \(type.displayTitle)] \(title.trimmingCharacters(in: .whitespacesAndNewlines))"
        let body = """
        \(message.trimmingCharacters(in: .whitespacesAndNewlines))

        --
        ForeWiz \(AppInfo.version) · \(AppInfo.deviceModel) · \(AppInfo.systemVersion)
        """
        return Draft(subject: subject, body: body, screenshot: fittedScreenshot(screenshotData))
    }

    private static func fittedScreenshot(_ data: Data?) -> Data? {
        guard var data else { return nil }
        if data.count > maxScreenshotSize,
           let compressed = UIImage(data: data)?.jpegData(compressionQuality: 0.6) {
            data = compressed
        }
        guard data.count <= maxScreenshotSize else {
            AppLogger.app.warning("[Feedback] Screenshot too large (\(data.count) bytes), leaving it out")
            return nil
        }
        return data
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    static var deviceModel: String {
        #if targetEnvironment(simulator)
        "Simulator"
        #else
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &machine, &size, nil, 0)
        return String(cString: machine)
        #endif
    }

    static var systemVersion: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }
}
