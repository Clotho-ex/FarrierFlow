import MessageUI
import SwiftUI
import UIKit

struct AppointmentMessageNavigationGuard: UIViewControllerRepresentable {
    let protectsEdits: Bool
    let onBack: @MainActor () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.update(protectsEdits: protectsEdits, onBack: onBack)
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.restore() }

    final class Controller: UIViewController {
        private var protectsEdits = false
        private var onBack: @MainActor () -> Void = {}
        private weak var guardedHost: UIViewController?
        private var previousAction: UIAction?
        private var installedAction: UIAction?
        private weak var previousItem: UINavigationItem?
        private var previousBackItem: UIBarButtonItem?
        private var installedBackItem: UIBarButtonItem?
        private final class ProtectedBackItem: UIBarButtonItem {
            // UIKit supplies history menus later; edited text must use the guarded back action.
            override var menu: UIMenu? {
                get { nil }
                set { }
            }
        }
        private struct GestureState {
            weak var recognizer: UIGestureRecognizer?
            let wasEnabled: Bool
        }
        private var gestureStates: [GestureState] = []

        func update(protectsEdits: Bool, onBack: @escaping @MainActor () -> Void) {
            self.protectsEdits = protectsEdits
            self.onBack = onBack
            apply()
        }
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }
        override func viewWillDisappear(_ animated: Bool) {
            if guardedHost?.isMovingFromParent == true { restore() }
            super.viewWillDisappear(animated)
        }

        private func apply() {
            guard protectsEdits else { restore(); return }
            var ancestor = parent
            while let candidate = ancestor {
                if let navigation = candidate.navigationController,
                   navigation.viewControllers.contains(where: { $0 === candidate }) {
                    guard navigation.topViewController === candidate else { restore(); return }
                    if guardedHost !== candidate {
                        restore()
                        guardedHost = candidate
                        protectGestures(in: navigation)
                        previousAction = candidate.navigationItem.backAction
                        installedAction = UIAction { [weak self] _ in self?.onBack() }
                        if let index = navigation.viewControllers.firstIndex(where: { $0 === candidate }), index > 0 {
                            let item = navigation.viewControllers[index - 1].navigationItem
                            previousItem = item
                            previousBackItem = item.backBarButtonItem
                            let action = UIAction(title: String(localized: "Back")) { [weak self] _ in self?.onBack() }
                            let backItem = ProtectedBackItem(title: previousBackItem?.title ?? item.backButtonTitle ?? item.title,
                                image: previousBackItem?.image, primaryAction: action, menu: nil)
                            installedBackItem = backItem
                            item.backBarButtonItem = backItem
                        }
                    }
                    candidate.navigationItem.backAction = installedAction
                    protectGestures(in: navigation)
                    return
                }
                ancestor = candidate.parent
            }
        }

        private func protectGestures(in navigation: UINavigationController) {
            var gestures = [navigation.interactivePopGestureRecognizer].compactMap { $0 }
            if #available(iOS 26.0, *), let contentPop = navigation.interactiveContentPopGestureRecognizer {
                gestures.append(contentPop)
            }
            for gesture in gestures {
                if !gestureStates.contains(where: { $0.recognizer === gesture }) {
                    gestureStates.append(GestureState(recognizer: gesture, wasEnabled: gesture.isEnabled))
                }
                gesture.isEnabled = false
            }
        }

        func restore() {
            // UINavigationItem copies UIAction values; ownership follows their stable identifier.
            if let host = guardedHost, let installedAction,
               host.navigationItem.backAction?.identifier == installedAction.identifier {
                host.navigationItem.backAction = previousAction
            }
            if let previousItem, previousItem.backBarButtonItem === installedBackItem {
                previousItem.backBarButtonItem = previousBackItem
            }
            for state in gestureStates { state.recognizer?.isEnabled = state.wasEnabled }
            gestureStates.removeAll()
            guardedHost = nil
            previousAction = nil
            installedAction = nil
            previousItem = nil
            previousBackItem = nil
            installedBackItem = nil
        }
    }
}

struct AppointmentMessageShareSheet: UIViewControllerRepresentable {
    let bodyText: String
    let completion: @MainActor @Sendable (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController { makeController() }

    func makeController() -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [bodyText], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, error in
            let didFail = error != nil
            Task { @MainActor in completion(didFail) }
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
            completion(AppointmentEmailComposer.didFail(result: result, error: error))
        }
    }
}
