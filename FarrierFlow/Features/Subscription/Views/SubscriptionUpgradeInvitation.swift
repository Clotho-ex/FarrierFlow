import SwiftUI

struct SubscriptionUpgradeInvitation: View {
    let onUpgrade: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            Text("Finding FarrierFlow useful?")
                .font(.headline)
            Text("Pro helps support ongoing development. Every feature stays free, whether you subscribe or not.")
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
            Button(action: onUpgrade) {
                Text("View Pro")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("subscription-upgrade-invitation")
            Button(action: onDismiss) {
                Text("Not Now")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("subscription-upgrade-dismiss")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, SpacingTokens.compact)
    }
}
