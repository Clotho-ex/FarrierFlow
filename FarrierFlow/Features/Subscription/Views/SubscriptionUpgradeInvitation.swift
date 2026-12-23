import SwiftUI

struct SubscriptionUpgradeInvitation: View {
    let onUpgrade: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            HStack(alignment: .top, spacing: SpacingTokens.related) {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text("Support FarrierFlow")
                        .font(.headline)
                    Text("Every feature stays free.")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onDismiss) {
                    Label("Dismiss Pro invitation", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .frame(minWidth: SpacingTokens.minimumTouchTarget, minHeight: SpacingTokens.minimumTouchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subscription-upgrade-dismiss")
            }
            Button(action: onUpgrade) {
                Text("View Pro")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .farrierFlowStandardPrimaryActionLabel()
            }
            .farrierFlowBorderedAction()
            .accessibilityIdentifier("subscription-upgrade-invitation")
        }
        .padding(.vertical, SpacingTokens.compact)
    }
}
