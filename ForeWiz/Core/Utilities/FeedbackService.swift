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
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = trimmedTitle.isEmpty
            ? "Brightout · \(type.displayTitle)"
            : "Brightout · \(type.displayTitle): \(trimmedTitle)"
        let body = """
        \(message.trimmingCharacters(in: .whitespacesAndNewlines))



        ———
        Brightout \(AppInfo.version) (\(AppInfo.build))
        \(AppInfo.deviceName) · iOS \(AppInfo.systemVersion)
        \(type.displayTitle) · \(AppInfo.languageCode)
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

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
    }

    static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return version.patchVersion == 0
            ? "\(version.majorVersion).\(version.minorVersion)"
            : "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    static var languageCode: String {
        L10n.currentLanguageCode
    }

    /// The marketing name when known ("iPhone 16 Pro"), otherwise the hardware identifier ("iPhone17,1").
    static var deviceName: String {
        knownDeviceNames[deviceModel] ?? deviceModel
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

    private static let knownDeviceNames: [String: String] = [
        "iPhone12,8": "iPhone SE (2nd generation)",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE (3rd generation)",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,5": "iPhone 16e",
        "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
        "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max"
    ]
}
