import UIKit

@MainActor
enum ActionCompletionFeedback {
    static func play() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
