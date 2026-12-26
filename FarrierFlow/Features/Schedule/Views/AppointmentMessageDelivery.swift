import MessageUI
import SwiftUI
import UIKit

struct AppointmentMessageShareSheet: UIViewControllerRepresentable {
    let bodyText: String
    let completion: @MainActor @Sendable (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController { makeController() }

    func makeController() -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [bodyText], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            let didFail = error != nil
            Task { @MainActor in
                if completed, !didFail { ActionCompletionFeedback.play() }
                completion(didFail)
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct AppointmentSMSComposer: UIViewControllerRepresentable {
    let payload: AppointmentMessagePayload
    let completion: @MainActor (MessageComposeResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        controller.recipients = payload.phone.map { [$0] } ?? []
        controller.body = payload.body
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let completion: @MainActor (MessageComposeResult) -> Void
        init(completion: @escaping @MainActor (MessageComposeResult) -> Void) { self.completion = completion }
        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            if result == .sent { ActionCompletionFeedback.play() }
            completion(result)
        }
    }
}

struct AppointmentEmailComposer: UIViewControllerRepresentable {
    let payload: AppointmentMessagePayload
    let completion: @MainActor (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients(payload.email.map { [$0] } ?? [])
        controller.setSubject(payload.subject)
        controller.setMessageBody(payload.htmlBody, isHTML: true)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    static func didFail(result: MFMailComposeResult, error: Error?) -> Bool { result == .failed || error != nil }

    @MainActor
    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let completion: @MainActor (Bool) -> Void
        init(completion: @escaping @MainActor (Bool) -> Void) { self.completion = completion }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            let didFail = AppointmentEmailComposer.didFail(result: result, error: error)
            if !didFail, result == .sent || result == .saved { ActionCompletionFeedback.play() }
            completion(didFail)
        }
    }
}
