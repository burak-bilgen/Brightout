import Foundation
import Testing
@testable import Brightout

struct FeedbackDraftTests {
    @Test func draftCarriesTitleMessageAndDeviceLine() {
        let draft = FeedbackService.draft(type: .bugReport, title: "  Widget blank ", message: "It shows nothing.\n")
        #expect(draft.subject.hasPrefix("Brightout · "))
        #expect(draft.subject.hasSuffix(": Widget blank"))
        #expect(draft.body.hasPrefix("It shows nothing.\n"))
        #expect(draft.body.contains("\nBrightout \(AppInfo.version) (\(AppInfo.build))\n"))
        #expect(!draft.body.contains("ForeWiz"))
        #expect(draft.screenshot == nil)
    }

    @Test func emptyTitleLeavesNoDanglingColon() {
        let draft = FeedbackService.draft(type: .generalFeedback, title: "  ", message: "m")
        // Other suites switch the app language while this runs, so don't compare against a second lookup.
        #expect(draft.subject.hasPrefix("Brightout · "))
        #expect(!draft.subject.contains(":"))
        #expect(!draft.subject.hasSuffix(" "))
    }

    @Test func mailtoFallbackAddressesSupportAndEncodesText() throws {
        let draft = FeedbackService.draft(type: .generalFeedback, title: "Hi & bye", message: "a b")
        let url = try #require(draft.mailtoURL)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "mailto")
        #expect(components.path == FeedbackService.supportAddress)
        #expect(components.queryItems?.first { $0.name == "subject" }?.value == draft.subject)
        #expect(components.queryItems?.first { $0.name == "body" }?.value == draft.body)
    }

    @Test func oversizedScreenshotIsLeftOut() {
        let huge = Data(count: 11 * 1024 * 1024)
        let draft = FeedbackService.draft(type: .bugReport, title: "t", message: "m", screenshotData: huge)
        #expect(draft.screenshot == nil)
    }
}
