import SwiftUI

struct StatusNotice: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: Text
    let message: Text
    let tone: StatusTone

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                noticeText
            } else {
                Label {
                    noticeText
                } icon: {
                    Image(systemName: tone.systemImage)
                        .foregroundStyle(tone.emphasis)
                        .accessibilityHidden(true)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SpacingTokens.related)
        .background(tone.background, in: .rect(cornerRadius: SpacingTokens.related))
        .accessibilityElement(children: .combine)
    }

    private var noticeText: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            title.font(.subheadline.weight(.semibold))
                .foregroundStyle(ColorTokens.textPrimary)
            message.font(.footnote)
                .foregroundStyle(ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
