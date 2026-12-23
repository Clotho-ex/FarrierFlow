import SwiftUI

struct RecordNoteView: View {
    let title: LocalizedStringKey
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ColorTokens.textPrimary)
            Text(verbatim: note)
                .font(.body)
                .foregroundStyle(ColorTokens.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SpacingTokens.related)
                .background(
                    ColorTokens.noteSurface,
                    in: .rect(cornerRadius: SpacingTokens.related)
                )
                .textSelection(.enabled)
        }
    }
}
