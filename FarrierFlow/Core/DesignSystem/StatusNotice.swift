import SwiftUI

struct StatusNotice: View {
    let title: Text
    let message: Text
    let tone: StatusTone

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                title.font(.subheadline.weight(.semibold))
                    .foregroundStyle(ColorTokens.textPrimary)
                message.font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: tone.systemImage)
                .foregroundStyle(tone.emphasis)
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SpacingTokens.related)
        .background(tone.background, in: .rect(cornerRadius: SpacingTokens.related))
        .accessibilityElement(children: .combine)
    }
}
