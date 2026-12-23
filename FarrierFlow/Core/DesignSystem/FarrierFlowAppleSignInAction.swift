import AuthenticationServices
import SwiftUI

struct FarrierFlowAppleSignInAction: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isBusy: Bool
    var isEnabled = true
    let signInID: String
    let progressID: String
    let onRequest: (ASAuthorizationAppleIDRequest) -> Void
    let onCompletion: (Result<ASAuthorization, Error>) -> Void

    var body: some View {
        ZStack {
            // Retain the native control through the authorization callback.
            ZStack {
                SignInWithAppleButton(.signIn, onRequest: onRequest, onCompletion: onCompletion)
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .accessibilityIdentifier(signInID)
            }
            .disabled(!isEnabled || isBusy)
            .allowsHitTesting(!isBusy)
            .opacity(isBusy ? 0 : 1)
            .accessibilityHidden(isBusy)

            if isBusy {
                HStack(spacing: SpacingTokens.related) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(LocalizedStringResource("backupSync.signingIn", defaultValue: "Signing in…"))
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(ColorTokens.textPrimary)
                .padding(.horizontal, SpacingTokens.standard)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ColorTokens.surfaceElevated)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(progressID)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .clipShape(.capsule)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isBusy)
    }
}
