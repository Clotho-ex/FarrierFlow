import Foundation
import MessageUI
import SwiftUI
import Testing
import UIKit
@testable import FarrierFlow

@Suite("Appointment message share callback")
@MainActor
struct AppointmentMessageShareSheetTests {
    @Test(arguments: [false, true])
    func dirtyNavigationPreservesNativeBackAndRestoresOriginalGestureState(wasEnabled: Bool) throws {
        let root = UIViewController()
        let host = UIViewController()
        let navigation = UINavigationController(rootViewController: root)
        navigation.loadViewIfNeeded()
        navigation.pushViewController(host, animated: false)
        let guardController = UnsavedChangesNavigationGuard.Controller()
        host.addChild(guardController)
        host.view.addSubview(guardController.view)
        guardController.didMove(toParent: host)
        let gesture = try #require(navigation.interactivePopGestureRecognizer)
        gesture.isEnabled = wasEnabled
        let previousEnabled = gesture.isEnabled
        let previousAction = UIAction { _ in }
        host.navigationItem.backAction = previousAction
        guardController.update(protectsEdits: true, onBack: {})
        #expect(host.navigationItem.backAction?.identifier != previousAction.identifier)
        #expect(!gesture.isEnabled)
        #expect(root.navigationItem.backBarButtonItem != nil)
        #expect(root.navigationItem.backBarButtonItem?.menu == nil)
        if #available(iOS 26.0, *) {
            #expect(navigation.interactiveContentPopGestureRecognizer?.isEnabled != true)
        }
        guardController.update(protectsEdits: false, onBack: {})
        #expect(host.navigationItem.backAction?.identifier == previousAction.identifier)
        #expect(gesture.isEnabled == previousEnabled)
        #expect(root.navigationItem.backBarButtonItem == nil)
        guardController.update(protectsEdits: true, onBack: {})
        UnsavedChangesNavigationGuard.dismantleUIViewController(guardController, coordinator: ())
        #expect(host.navigationItem.backAction?.identifier == previousAction.identifier)
        #expect(gesture.isEnabled == previousEnabled)
        #expect(root.navigationItem.backBarButtonItem == nil)
    }

    @Test
    func navigationGuardDoesNotChangeAnotherDestinationsBackAction() {
        let host = UIViewController()
        let guardController = UnsavedChangesNavigationGuard.Controller()
        host.addChild(guardController)
        host.view.addSubview(guardController.view)
        guardController.didMove(toParent: host)
        let navigation = UINavigationController(rootViewController: host)
        let other = UIViewController()
        navigation.pushViewController(other, animated: false)
        let originalAction = UIAction { _ in }
        other.navigationItem.backAction = originalAction
        guardController.update(protectsEdits: true, onBack: {})
        #expect(other.navigationItem.backAction?.identifier == originalAction.identifier)
        #expect(host.navigationItem.backAction == nil)
    }

    @Test
    func defaultEmailAppReceivesOnlyEncodedRecipientSubjectAndExactEditedBody() throws {
        let body = "Date: Tomorrow + 1\nHorses: Milo & Peanut? #100%\nİyi günler <hello>"
        let payload = AppointmentMessagePayload(body: body, phone: nil, email: "farrier+book@example.test",
            subject: "Appointment & horses? #1", htmlBody: "<strong>Not for mailto</strong>")
        let url = try #require(payload.emailURL)
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "mailto" && parts.path == "farrier+book@example.test")
        #expect(parts.fragment == nil)
        #expect(parts.queryItems == [URLQueryItem(name: "subject", value: "Appointment & horses? #1"),
                                    URLQueryItem(name: "body", value: body)])
        #expect(parts.percentEncodedQuery?.contains("%2B") == true)
    }

    @Test(arguments: ["victim@example.test?bcc=other@example.test", "a@example.test\nbcc:other@example.test"])
    func malformedEmailCannotAddAnotherRecipient(_ address: String) {
        let payload = AppointmentMessagePayload(body: "Reviewed", phone: nil, email: address, subject: "Appointment", htmlBody: "Reviewed")
        #expect(payload.emailURL == nil)
    }

    @Test
    func absentEmailLeavesTheDefaultComposerRecipientBlank() throws {
        let payload = AppointmentMessagePayload(body: "Reviewed", phone: nil, email: nil, subject: "Appointment", htmlBody: "Reviewed")
        let url = try #require(payload.emailURL)
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.path.isEmpty)
        #expect(parts.queryItems?.count == 2)
    }

    @Test
    func htmlFormattingCannotIntroduceMarkupOrExternalContent() throws {
        var body = AttributedString("Date: Tomorrow\nHorses: <img src='https://example.test/tracker'> & Peanut\n<script>alert(1)</script>\n  Keep spacing\n\nLast line")
        let title = try #require(body.range(of: "Date:"))
        body[title].swiftUI.font = .body.bold()
        let html = AppointmentMessageText.emailHTML(body: body)
        if #available(iOS 26, *) { #expect(html.contains("<strong>Date:</strong> Tomorrow")) }
        #expect(html.contains("&lt;img src=&#39;https://example.test/tracker&#39;&gt; &amp; Peanut"))
        #expect(!html.contains("<img") && !html.contains("<script>"))
        let rendered = try NSAttributedString(data: Data(html.utf8), options: [.documentType: NSAttributedString.DocumentType.html],
                                              documentAttributes: nil)
        #expect(rendered.string.contains("<script>alert(1)</script>"))
        #expect(rendered.string.contains("  Keep spacing"))
        let font = try #require(rendered.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        if #available(iOS 26, *) { #expect(font.fontDescriptor.symbolicTraits.contains(.traitBold)) }
    }

    @Test(arguments: [MFMailComposeResult.cancelled, .saved, .sent, .failed])
    func emailCompletionReportsFailureWithoutTreatingCancellationAsAnError(_ result: MFMailComposeResult) {
        #expect(AppointmentEmailComposer.didFail(result: result, error: nil) == (result == .failed))
        #expect(AppointmentEmailComposer.didFail(result: result, error: NSError(domain: "MailTests", code: 1)))
    }

    @Test(arguments: [false, true])
    func nativeCompletionDistinguishesCancellationFromFailure(hasError: Bool) async {
        let failed: Bool = await withCheckedContinuation { continuation in
            let sheet = AppointmentMessageShareSheet(bodyText: "A reviewed draft") { failed in
                continuation.resume(returning: failed)
            }
            let controller = sheet.makeController()
            controller.completionWithItemsHandler?(nil, false, nil,
                hasError ? NSError(domain: "AppointmentMessageTests", code: 1) : nil)
        }
        #expect(failed == hasError)
    }
}
