import MessageUI
import SwiftUI

/// Mail's own compose sheet, prefilled with a feedback draft. The user sends it from their account.
struct MailComposeView: UIViewControllerRepresentable {
    let draft: FeedbackService.Draft
    let onFinish: (MFMailComposeResult) -> Void

    static var canSendMail: Bool { MFMailComposeViewController.canSendMail() }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([FeedbackService.supportAddress])
        controller.setSubject(draft.subject)
        controller.setMessageBody(draft.body, isHTML: false)
        if let screenshot = draft.screenshot {
            let isPNG = screenshot.starts(with: [0x89, 0x50, 0x4E, 0x47])
            controller.addAttachmentData(
                screenshot,
                mimeType: isPNG ? "image/png" : "image/jpeg",
                fileName: isPNG ? "screenshot.png" : "screenshot.jpg"
            )
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (MFMailComposeResult) -> Void

        init(onFinish: @escaping (MFMailComposeResult) -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish(result)
        }
    }
}
