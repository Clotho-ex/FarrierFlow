import SwiftUI

struct RecordDetailField<Content: View>: View {
    let title: Text
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(Text(title), content: content)
    }

    init(_ title: Text, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    init(_ title: LocalizedStringKey, value: String) where Content == Text {
        self.init(title) { Text(verbatim: value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            title
                .font(.caption)
                .foregroundStyle(ColorTokens.textSecondary)
            content
                .font(.body)
                .foregroundStyle(ColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
